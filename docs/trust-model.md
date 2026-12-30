# Trust model and security boundary

> This page is the canonical, longer-form version of the "Trust model" section in
> [SECURITY.md](../SECURITY.md). It is intended to be mirrored to the project Wiki
> (issue #37); the repository copy is authoritative.

## The one thing to remember

**`Dsc.PipelineRunner` runs your configuration repository as trusted code.** If you would
not run a script from a source on your build agent as an administrator, do not point the
runner at it.

## Why the configuration is code, not data

Datum merges YAML into per-node configuration, but the runner does not stop at data:

1. `Build-DatumConfiguration` executes a compile step (`DatumConfigurationScriptBlock`)
   that turns the merged configuration into a DSC `Configuration` block and runs it. A
   `Configuration` block is PowerShell — any statement valid in PowerShell is valid inside
   it.
2. Each resource may carry a `preCondition` (formerly `condition`; still accepted as a
   deprecated alias), a `postCondition`, a `preExecutionScript` and a `postExecutionScript`.
   All are compiled to script blocks and evaluated:
   - **`preCondition`** and **`postCondition`** are validated as *side-effect-free
     predicates* before they run (`Assert-SafeConditionExpression`, issue #35). They may
     read variables and properties and compare them, and may call the function-language
     accessors `parameters()`, `variables()`, `reference()`, `equals()` and `not()` (issue
     #57) — an explicit allow-list; every other command invocation, a variable assignment,
     a method call, or a conversion to a type other than a plain value type (`[string]`,
     `[int]`, `[bool]`, `[version]`, `[datetime]` and the like) is still rejected, including a disallowed command nested inside an
     allowed call (e.g. `equals(Get-Item C:\, 'x')`). `postCondition` additionally
     allow-lists `result()` (the `[DscMethodResult]` of the resource just applied) and
     `stopProcessing()` (sets the module-scope flag that stops the rest of the file from
     being processed) — `Assert-SafeConditionExpression -AllowStopProcessing` opts a single
     evaluation into that wider allow-list, and only `postCondition` ever passes that
     switch, so a `preCondition` can never see a result or halt the run.
     `parameters()`/`reference()` are designed to throw on a missing key/reference; a
     condition that throws fails only that resource, the same per-resource try/catch →
     `FAIL` → continue pattern used elsewhere in the resource loop, rather than aborting
     the rest of the file. Both are run with the call operator (`&`) in a child scope, so
     they cannot rewrite the runner's own state other than through the allow-listed
     accessors.
   - **`preExecutionScript`** and **`postExecutionScript`** are imperative by design (they
     exist to call control verbs such as `Stop-TaskProcessing`/`stopProcessing()`) and are
     **not** constrained to a predicate grammar. Because they are unconstrained, a
     configuration may only declare either field when
     `PipelineRunnerSettings.AllowExecutionScripts: true` is set; a pre-parse rule
     (`Test-ExecutionScriptsAllowed`) rejects the whole run, naming every offending
     resource, when the gate is off. This is an explicit, all-or-nothing opt-in for the
     run — it is not a per-resource sandbox, and once enabled these scripts run with the
     same trust as the rest of the configuration. They run in a child scope, so they
     cannot silently rewrite the runner's locals, but they can execute arbitrary code.
3. The resources themselves are applied by the DSC engine (DSC v2 `Invoke-DscResource` or
   DSC v3 `dsc`), which runs whatever the resource implementation does — locally by
   default, or against a `target`'s `CimSession`/`PSSession` when the resource (or the
   run's default) names a non-`Local` target (see "Remote targets and credentials" below).

## The boundary

| Boundary | Trusted side | Untrusted side |
|---|---|---|
| Configuration repository | Everything in it runs as code | — there is no untrusted side |
| Clone transport | HTTPS/SSH to a verified host | Plaintext HTTP — refused, not merely discouraged |
| Runner process | Runs configuration + resources | — |
| Remote target (`WinRM`/`SSH`) | The `ComputerName` and credential named by the configuration | Any host reachable from the build agent — the configuration decides which |

There is deliberately no "untrusted configuration" mode. Treat the configuration
repository as part of the trusted computing base.

## What the runner enforces

The clone is the one edge of this boundary the runner can defend on its own, and it does so
unconditionally — there is no setting that relaxes any of it:

| Control | Behaviour |
|---|---|
| Transport | `https`, `ssh` and SCP-style `git@host:path` only. A plain `http://` URL throws a terminating error naming the scheme. |
| Revision pinning | `-ConfigurationRevision` checks out a branch, tag or commit. A full 40-character SHA is verified against the clone's resolved `HEAD`; a mismatch fails the run. |
| Provenance in the log | The resolved `HEAD` SHA is written to the information stream on every clone, so the pipeline log records the commit that actually ran. |
| Credential handling | Tokens are held as `[SecureString]` and injected as an HTTP `Authorization` header through git's environment-based configuration, never on the process command line. The header is scoped to the configured remote's origin (`http.https://host/.extraHeader`) so a redirect cannot carry it to another host, and every line git prints is scrubbed of the token before it is returned. A `-ConfigurationRevision` beginning with `-` is rejected so it cannot be read as a git option. |
| Temporary directories | Clones and fallback cache directories are created owner-only (`0700` on Unix, a single full-control ACE on Windows) and removed in a `finally`, so they do not survive a failed run. Only directories the runner created are removed — a caller-supplied path is never deleted. `-KeepTemporaryDirectory` opts out for debugging. |

This narrows the *transport*, not the boundary itself: a configuration delivered intact over
a verified channel still runs as fully-trusted code.

## Operational controls

- **Branch protection & required reviews** on the configuration repository, matching (or
  exceeding) the controls on the runner's own source.
- **Signed commits** where your platform supports enforcing them.
- **Scoped pipeline triggers** — restrict who can run the pipeline and from which branches.
- **Verified clone transport** — HTTPS or SSH with known-host verification. The runner
  already refuses anything else; keep host verification configured on the agent so the
  remote's identity is checked as well as its scheme.
- **Pin the revision** — pass `-ConfigurationRevision`, ideally a full commit SHA, so a push
  to the tracked branch cannot change what a run applies between review and execution.
- **Least privilege** on the agent identity and on any managed-node credentials.
- **The saved DSC v3 resource list** (`docs/dsc-v3.md`) names the manifests a later run will
  copy, and a manifest decides which executable `dsc` runs. It is written under the account the
  runner runs as, readable and writable only by that account, and a directory other users can
  write to is refused — so it is worth exactly as much trust as that account's own `PATH`. On a
  self-hosted agent where pipelines of differing trust run as one account, set
  `PIPELINERUNNER_DSC_DISCOVERY_CACHE=0`, as that account can already decide what a later run
  executes by other means.

When the configuration source is a remote URL, `Build-DatumConfiguration` emits a
`Write-Warning` at the start of compilation restating this requirement, so it is visible in
the pipeline log.

## Remote targets and credentials

Two action hooks extend the boundary above from the build agent to the systems it manages:

- **`Target`** (`Local`, `WinRM`, `SSH`) decides where a resource's DSC engine call runs.
  `Local` is a no-op (the resource runs in the runner's own process, as before). `WinRM`
  opens a `New-CimSession`/`New-PSSession` pair against `Context.ComputerName`; `SSH` opens
  a `New-PSSession -SSHTransport` pair and fails fast if paired with the DSC v2 engine
  (SSH remoting requires DSC v3). Either way, a resource's `target.action` (or the run's
  `PipelineRunnerSettings.Target` default) names an arbitrary reachable host, so the
  "configuration repository is trusted code" boundary now extends over the network to
  every host the build agent can reach and has credentials for. Sessions are cached per
  `(target action, computer name, credential)` for the run and always closed in a
  `finally` block, so a failed or interrupted run does not leak an open remote session.
- **`Credential`** (`Environment`, `Static`, `SecretManagement`) resolves the
  `[PSCredential]` used for a `target` connection or injected into a resource's
  `resourceCredential` property:
  - `Environment` (default) reads a username/password pair from two named environment
    variables on the build agent — the secret value itself never appears in the
    configuration repository, only the names of the variables that hold it.
  - `Static` takes a plain-text or securestring password inline in the configuration and
    is intended for local development and testing only; every use emits a `Write-Warning`
    so it is visible in pipeline logs, and a plain-text value committed to the repository
    is exposed to anyone with read access to that repository's history.
  - `SecretManagement` resolves a named secret from a registered
    `Microsoft.PowerShell.SecretManagement` vault via `Get-Secret`, delegating the
    secret's storage, access control and rotation entirely to that vault. The runner
    holds the resolved value only as an in-memory `[PSCredential]` for the duration of
    the connection or resource application; it is not logged, cached to disk, or written
    to the compiled configuration.

None of this narrows the core boundary — a configuration that can name a `target` and a
`Credential` action could always execute code with equivalent effect through the resources
it already declares. It documents where that trust now reaches, so operators can scope
network access and credential availability on the build agent accordingly.

## Capability policy

Everything above treats the configuration repository as one unit of trust. A
[capability policy](capability-policy.md) (a `Policy.yml` beside `Datum.yml`) trusts its layers
differently. It states, per layer, which Targets and engines may be used, which **resource types**
may be declared, which **machines** a remote Target may reach, which **Credential actions** may be
resolved, whether execution scripts and Datum script blocks are allowed, whether a resource may
`notify` another into re-applying itself, and whether the runner may **restart a remote target**.
The runner refuses a file that breaks it. The policy is a file of its own that is never merged, so
no layer can override it, and a capability a layer does not list follows the policy's `Default`,
which is why `Default: Deny` is recommended.

Where this moves the boundary described above:

- **Credentials.** The sections above say a configuration that can name a `Credential` action gets
  whatever that action can reach. With a policy, which actions a layer may name is a decision: a
  layer can be allowed `Environment` and denied `SecretManagement` and `Static`, so a team cannot
  read the platform's vault or commit a password. The policy constrains the *action*, not the
  individual secret; two layers allowed `SecretManagement` can still read each other's secrets, and
  that boundary belongs to the vault's own access control.
- **Remote targets.** Which machines a layer may reach is a decision (`RemoteTargets`), separately
  from which mechanism it may use (`Targets`). This is checked before the run and again
  immediately before the session is opened.
- **Resource types.** `Resources` is the lever for the "a configuration that can declare resources
  can run code" problem: a layer that may not declare `PSDesiredStateConfiguration/Script` cannot
  reach for arbitrary code that way. It restricts *types*, not the properties passed to them, so
  the allowed list should be chosen by what a module can do rather than by what a team writes
  today.
- **Reboots.** Restarting a remote machine is the only thing the runner does on its own
  initiative, and a layer can now be denied it.

What it still does not do: it is not a sandbox for the compile step, it does not constrain resource
properties or which methods a layer may use, and a composite instantiated by a layer is held to
that layer's permissions rather than the definition's. `Get-DscCapabilityPolicyReport` describes
what a given policy permits, and which layer each file and declaration falls in, without compiling
or running anything.

A policy also cannot be applied to a configuration supplied directly with
`Invoke-DscRunner -ConfigurationFile` / `-ConfigurationDirectory` (issue #106): a layer is decided
by where a file sits in the hierarchy, and such a document has none. Because that would make
choosing passthrough a quiet way out of the policy, the runner does not infer it: such a run must
declare it with `-BypassDatumPolicy`, warns that the policy is bypassed, and records
`PolicyBypassed` on every node's result and report document so the step is auditable. The switch
grants no exception — when a `Datum.yml` and a `Policy.yml` sit together above the documents the
configuration is governed and the run is refused with or without it, and the switch is refused
outright on the Datum path. That check finds the configuration by walking up from each document to
the first `Datum.yml`; it cannot tell that a document was copied out of a governed repository and
left elsewhere, so the switch is a declaration by the caller, not a proof. `-PolicyPath` and
`-RequirePolicy` stay refused for those runs rather than appearing to enforce a policy the runner
cannot decide, and the pre-run gate fails closed in any case on a file with no provenance record,
one written under another policy, or one written for another node. A configuration whose layers must be trusted differently has to be compiled through
Datum. Supplying a document directly removes the compile, not the trust boundary above: it runs
as the same fully-trusted code, and must come from somewhere reviewed and protected in the same
way.

## Future hardening (tracked)

- Executing the compile step under
  `[System.Management.Automation.SessionState]::LanguageMode = 'ConstrainedLanguage'`.
- A `Methods` capability (`Test` and `Get` but not `Set`) for a layer that may describe state but
  not apply it.
- Composite definition and instance identities, so a platform composite can hand out a capability
  the instantiating layer does not have.

These would narrow the boundary but cannot remove it: a configuration that is allowed to
declare resources is, by construction, allowed to change the state those resources manage — the
capability policy decides *which* resources, for *which* layer, not whether that is true.
