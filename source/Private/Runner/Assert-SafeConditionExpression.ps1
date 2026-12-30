<#
.SYNOPSIS
Validates that a resource `condition` expression is a side-effect-free predicate.

.DESCRIPTION
A `condition` on a resource is meant to be a pure predicate — it decides whether the
resource is evaluated, nothing more. Because Start-DscRunner turns the configured string
into a script block and runs it, an unconstrained condition could invoke commands, assign
variables, or call methods that mutate state (see issue #35). Assert-SafeConditionExpression
parses the expression and rejects it if it contains any of:

  - a command invocation whose name is not on the allow-list (CommandAst) e.g. `Stop-TaskProcessing`
  - a variable assignment                          (AssignmentStatementAst)   e.g. `$FailCounter = 0`
  - a method / member call                          (InvokeMemberExpressionAst) e.g. `$reporting.Clear()`

The function-language accessors are permitted command invocations — every one of them is a
pure read, comparison or computation designed to throw on a bad argument rather than mutate
runner state — so a condition may combine them with ordinary operators:

  - lookups:      `parameters()`, `variables()`, `reference()`, `using()`
  - context:      `nodeName()`, `configurationFile()`
  - logic:        `equals()`, `not()`
  - strings:      `concat()`, `empty()`, `coalesce()`, `toLower()`, `toUpper()`,
                  `startsWith()`, `contains()`
  - arithmetic:   `add()`, `sub()`, `mul()`, `div()`, `mod()`, `min()`, `max()`,
                  `int()`, `float()`

Every other command invocation is rejected, including one nested inside an otherwise-allowed
call (e.g. `equals (Get-Item C:\) 'x'`), since `FindAll` walks the whole expression tree rather
than only its top level.

Note that `secret()` is deliberately NOT here. A condition is recorded verbatim in the run's
audit record and in the SKIP message of every resource it gates, so allowing a secret to be
read from one would put the shape of a secret lookup — and, with a careless expression, its
value — into the report. Secrets reach a resource through its `resourceCredential` block.

Comparisons, logical operators, variable reads and property access (for example
`$Node.Project -eq 'X'`) remain permitted, which is all the example configurations rely on.
The check runs before the condition is executed, so a rejected condition never runs.

.PARAMETER Expression
The raw condition string taken from a resource's `condition`/`preCondition` key.

.PARAMETER AllowStopProcessing
Additionally allow-lists the `result` and `stopProcessing` function-language accessors
(#57 §2). Reserved for `postCondition`, which unlike a plain `condition`/`preCondition` is
allowed to read the engine's result and request that the run stop after this resource -
never pass this switch when validating a `condition`/`preCondition`, which must stay a
side-effect-free predicate (#35).

.EXAMPLE
Assert-SafeConditionExpression -Expression "$ProjectEnsure -eq 'Present'"
Passes: a comparison with no side effects.

.EXAMPLE
Assert-SafeConditionExpression -Expression 'Stop-TaskProcessing'
Throws: a condition may not invoke a command outside the allow-list.

.EXAMPLE
Assert-SafeConditionExpression -Expression "equals (variables 'Env') 'Prod'"
Passes: the function-language accessors are allow-listed command invocations.

.EXAMPLE
Assert-SafeConditionExpression -Expression "(mod (variables 'NodeIndex') 2) -eq 0"
Passes: arithmetic accessors composed with an ordinary comparison operator.
#>
function Assert-SafeConditionExpression {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Expression,

        [switch] $AllowStopProcessing
    )

    # The function-language accessors are pure, side-effect-free reads/comparisons/computations
    # (they throw on a missing key or a bad argument rather than mutate state), so they are
    # allowed as command invocations inside a condition. Everything else stays rejected.
    #
    # `using` is on this list even though it reads another resource's Get() output, because the
    # read is gated by that resource's own `notify` declaration and the runner sets
    # $script:currentResourceKey before the preCondition is evaluated - so the same declaration
    # that makes the read legal in `properties` makes it legal here, and the same three errors
    # are thrown when it is not. It must be written nested, e.g. `(using 'Mod/Type/Name').Id`:
    # `using` is a PowerShell reserved word as the first token of a statement.
    $allowedCommands = @(
        # lookups
        'parameters', 'variables', 'reference', 'using'
        # run context
        'nodeName', 'configurationFile'
        # logic
        'equals', 'not'
        # strings and collections
        'concat', 'empty', 'coalesce', 'toLower', 'toUpper', 'startsWith', 'contains'
        # arithmetic
        'add', 'sub', 'mul', 'div', 'mod', 'min', 'max', 'int', 'float'
    )

    # postCondition only (#57 §2): result() is a pure read of the engine outcome, but
    # stopProcessing() is a deliberate, narrowly-scoped side effect - see stopProcessing.ps1.
    if ($AllowStopProcessing) {
        $allowedCommands += @('result', 'stopProcessing')
    }

    # `result()` / `stopProcessing()` (#57 §2) do not parse as written - see
    # ConvertTo-NormalizedConditionExpression for why - so validate the same normalized text
    # that Start-DscRunner will actually turn into a script block.
    $normalizedExpression = ConvertTo-NormalizedConditionExpression -Expression $Expression

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($normalizedExpression, [ref]$tokens, [ref]$parseErrors)

    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "[Dsc.PipelineRunner] Invalid 'condition' expression [$Expression]: $($parseErrors[0].Message)"
    }

    # A condition is a predicate: it may read variables and properties and compare them, and
    # it may call the allow-listed function-language accessors, but it must not invoke any
    # other command, assign variables, or call methods (all of which can mutate the runner's
    # own state and its audit record — see #35).
    #
    # Four further statement shapes carry side effects without any CommandAst, assignment or
    # method call, so they are rejected explicitly:
    #   - a file redirection (`'x' > path`) writes to disk;
    #   - `exit` terminates the runner process itself;
    #   - `break` / `continue` escape the script block and abort or skip the runner's own
    #     resource loop - the exact run-control effect stopProcessing() is scoped to postCondition
    #     for;
    #   - `++` / `--` mutate a variable without an AssignmentStatementAst.
    # A type conversion calls the type's constructor or Parse method on the value, and a type
    # literal names a type a later step could reach. Only value types whose conversion has no
    # effect outside the value are allowed; [System.IO.StreamWriter]'path', for one, opens a
    # file for writing.
    $allowedTypes = @(
        'string', 'char', 'bool', 'boolean', 'byte', 'sbyte',
        'int', 'int16', 'int32', 'int64', 'long', 'uint16', 'uint32', 'uint64',
        'short', 'ushort', 'uint', 'ulong',
        'double', 'float', 'single', 'decimal', 'bigint', 'numerics.biginteger',
        'version', 'semver', 'management.automation.semanticversion',
        'datetime', 'datetimeoffset', 'timespan', 'guid',
        'array', 'object', 'hashtable', 'collections.hashtable', 'ordered'
    )
    $isAllowedType = {
        param($TypeName)
        $name = $TypeName.FullName.ToLowerInvariant()
        while ($name.EndsWith('[]')) { $name = $name.Substring(0, $name.Length - 2) }
        if ($name.StartsWith('system.')) { $name = $name.Substring(7) }
        $allowedTypes -contains $name
    }

    $mutatingUnaryTokens = @(
        [System.Management.Automation.Language.TokenKind]::PlusPlus,
        [System.Management.Automation.Language.TokenKind]::MinusMinus,
        [System.Management.Automation.Language.TokenKind]::PostfixPlusPlus,
        [System.Management.Automation.Language.TokenKind]::PostfixMinusMinus
    )
    $forbidden = $ast.FindAll({
        (
            ($args[0] -is [System.Management.Automation.Language.CommandAst]) -and
            (-not (
                $args[0].GetCommandName() -and
                ($allowedCommands -contains $args[0].GetCommandName())
            ))
        ) -or
        $args[0] -is [System.Management.Automation.Language.AssignmentStatementAst] -or
        $args[0] -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -or
        $args[0] -is [System.Management.Automation.Language.FileRedirectionAst] -or
        $args[0] -is [System.Management.Automation.Language.ExitStatementAst] -or
        $args[0] -is [System.Management.Automation.Language.BreakStatementAst] -or
        $args[0] -is [System.Management.Automation.Language.ContinueStatementAst] -or
        (
            ($args[0] -is [System.Management.Automation.Language.ConvertExpressionAst]) -and
            -not (& $isAllowedType $args[0].Type.TypeName)
        ) -or
        (
            ($args[0] -is [System.Management.Automation.Language.TypeExpressionAst]) -and
            -not (& $isAllowedType $args[0].TypeName)
        ) -or
        (
            ($args[0] -is [System.Management.Automation.Language.UnaryExpressionAst]) -and
            ($mutatingUnaryTokens -contains $args[0].TokenKind)
        )
    }, $true)

    if ($forbidden) {
        $offender = $forbidden[0]
        $kind = switch ($offender) {
            { $_ -is [System.Management.Automation.Language.CommandAst] }             { 'command invocation'; break }
            { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] } { 'variable assignment'; break }
            { $_ -is [System.Management.Automation.Language.FileRedirectionAst] }     { 'file redirection'; break }
            { $_ -is [System.Management.Automation.Language.ExitStatementAst] }       { 'exit statement'; break }
            { $_ -is [System.Management.Automation.Language.BreakStatementAst] }      { 'break statement'; break }
            { $_ -is [System.Management.Automation.Language.ContinueStatementAst] }   { 'continue statement'; break }
            { $_ -is [System.Management.Automation.Language.UnaryExpressionAst] }     { 'increment/decrement'; break }
            { $_ -is [System.Management.Automation.Language.ConvertExpressionAst] }   { 'type conversion'; break }
            { $_ -is [System.Management.Automation.Language.TypeExpressionAst] }      { 'type literal'; break }
            default                                                                  { 'method call' }
        }
        throw "[Dsc.PipelineRunner] A 'condition' must be a side-effect-free predicate. Rejected condition [$Expression] because it contains a $kind [$($offender.Extent.Text)]. Conditions may only call $($allowedCommands -join ', '); they may not invoke other commands, assign or increment variables, call methods, convert to a type other than a plain value type, redirect output to a file, or use exit, break or continue."
    }
}
