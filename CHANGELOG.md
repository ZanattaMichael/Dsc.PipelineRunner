# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

### Security

- **A condition, and a `$(...)` in a property value, may convert only to plain value types.**
  `Assert-SafeConditionExpression` now rejects a type conversion or type literal other than
  `[string]`, `[char]`, `[bool]`, the number types, `[version]`, `[semver]`, `[datetime]`,
  `[timespan]`, `[guid]`, `[array]`, `[object]` and `[hashtable]` (and arrays of them), since a
  conversion runs the type's constructor. `Expand-SafeString` uses the same check.

### Added

- **Reporting: per-resource streaming (#85).** `PipelineRunnerSettings.Report.Stream: true` also
  calls each reporter once per resource, as soon as that resource's outcome is known, so a long
  run can be followed while it is still going; `Report.<Name>.Stream` sets it for one reporter. The
  reporter's context has `Event` set to `Resource` and a resource event document (`SchemaVersion`
  `1.0`, `Sequence`, `TotalResources`, and the resource as `Result`, in the shape of an entry in
  the report document, redacted the same way; `PolicyBypassed` when the run bypassed the
  capability policy). The file's report document is still sent at the end
  and is unchanged. A reporter that fails on a resource event is reported once, receives no more
  events for that file and cannot change a result. That failure is a warning; with
  `Report.OnError: Fail` it is an error and the file is marked `ReportFailed`. `Webhook` gives a resource event one attempt and a 10 second timeout
  (`StreamMaxAttempts`, `StreamTimeoutSeconds`); `JUnit` and `Summary` ignore resource events.
  Off by default, so an existing configuration and an existing reporter behave as before.

- **A capability policy warns when `Datum.yml` declares older `PipelineRunnerSettings` versions.**
  With a `Policy.yml` in force and `ConfigurationVersion` below `0.6` or `PipelineRunnerVersion`
  below `1.2.0`, the run warns and names the fix: update the module, then set both values. The
  policy is still enforced and older configurations still run. The wiki's
  [Upgrading](WikiSource/PipelineRunnerSettings.md#upgrading) section lists the module and
  settings versions the capability policy and bypassing Datum need.

- **The capability policy governs `PipelineRunnerSettings`** (#86). An optional
  `Settings` block in `Policy.yml` lists the values `Datum.yml` may use for
  `AllowExecutionScripts`, `Reboot`, `Target` and `Engine`. A value outside it, or the runner's
  default for a key `Datum.yml` leaves out, stops the run before compile and is reported by
  `Get-DscCapabilityPolicyReport` as `SettingsRefusal`. An engine passed by the pipeline is not
  governed.

- **The capability policy decides what a resource may be, not only what it may use**
  (#86 Part B). Five capabilities join `Targets`, `Engines`, `ExecutionScripts` and
  `DatumScriptBlocks` in `Policy.yml`:
  - `Resources` — a list of `Module/Resource` patterns a layer may declare, so a layer can be
    denied `PSDesiredStateConfiguration/Script` and with it the ability to run arbitrary code
    through the engine. A pattern with no `/` is refused at load, because it would name no
    resource type and so allow nothing while reading as though it allowed a module.
  - `Credentials` — the Credential actions a layer may resolve, covering both
    `target.credential` and `resourceCredential` (a block with no `action` counts as
    `Environment`, as the runner treats it). A team can be allowed the agent's environment
    variables and denied the platform's `SecretManagement` vault and inline `Static` passwords;
    an empty list means no credentials at all.
  - `RemoteTargets` — the computer names a non-`Local` Target may be aimed at. `Targets` says
    which mechanism a layer may use; this says where it may reach. A non-`Local` Target that
    names no computer is refused.
  - `Notify` — whether a layer's resource may `notify` another, which makes the notified resource
    run `Set()` even though its own `Test()` reported it already in the desired state.
    `dependsOn` is deliberately not restricted: it only orders resources that were going to run.
  - `Reboot` — whether the runner may restart a remote target when a resource's `Set()` reports
    `RebootRequired`. Without it the resource fails, the message says the `Set()` has already
    been applied, and the machine is left running.

  Each is enforced before the first resource of a file runs, and the ones whose value the runner
  only holds at the moment of use — the remote computer, the Credential actions, the reboot — are
  checked again immediately before a session is opened, a secret is read or a machine is
  restarted. A Target action written as an expression is still never expanded; the computer name
  beside it is now judged against every layer that contributed to the node, so a machine the
  platform may reach but a team may not is refused there.
- **`Get-DscCapabilityPolicyReport`** — a new exported command that says what a policy permits and
  which layer each file and each resource declaration falls in, without compiling or running
  anything. Every layer with the *effective* rule for every capability (the ones a layer does not
  list shown as what `Default` resolves them to, not left blank), the file-to-layer and
  `ResolutionPrecedence`-to-layer mapping, every resource the files declare with the layers that
  declare it, and findings for the ways a policy ends up quietly ineffective: a layer whose
  `Paths` match no file, a file no layer claims, a layer that may use a remote Target but may
  reach no computer, a layer that may declare no resource type at all, `Default: Allow`, and any
  declaration the policy would refuse. `-AsText` renders it for a person; otherwise it returns an
  object whose `HasError` a pull-request pipeline can gate on. It reads the files rather than
  performing Datum's merge, so it is advisory — the run is authoritative.

### Changed

- **The capability policy is no longer a preview.** The "(preview)" label is gone from the docs,
  the wiki, the help text and the run log. Behaviour and the `Policy.yml` format are unchanged.
- **Bypassing Datum has its own wiki page**, [Bypassing Datum](WikiSource/Bypassing-Datum.md):
  how to run documents with `-BypassDatumPolicy`, why `-RunnerSettings` and not the document
  supplies the settings, and when the run is refused.

- **The documentation site is built with mdBook** (#111), like the Meridian docs: a sidebar,
  full-text search (`S` or `/`), light and dark themes, and an animated background behind every
  page that stays still for `prefers-reduced-motion`. `tools/check-site.js` checks every link and
  anchor in the built site in place of MkDocs' strict mode. The Pages workflow now fails, with the
  setting to change, when GitHub Pages is not set to deploy from GitHub Actions; until then
  GitHub's Jekyll build of the branch replaced the site with the bare README.

- The shipped example configurations and the documentation's `Datum.yml` examples declare
  `ConfigurationVersion: 0.6` and `PipelineRunnerVersion: 1.2.0`.

- **A policy violation names the node, the policy and the files of the layer that refused.** The
  aggregate message that stops a file now reads `Capability policy: N violation(s) in node
  '<node>'; no resource was run. Policy: '<path>' (<fingerprint>)`, and each violation appends the
  configuration paths the denying layer owns in that node, read from the provenance record. A
  pipeline log shows this message on its own, often for one of several nodes.
- **A policy whose path patterns match nothing says so.** Compiling with a policy now warns for
  each layer whose `Paths` match no file in the configuration, and for any file no layer claims.
  Both were silent before: the files land in `(unclaimed)`, which denies everything, so the run
  stopped for a reason that looked nothing like "your `Paths` have a typo".
- **BREAKING for an existing preview policy.** A policy written against v1.3.0 still loads, but
  under `Default: Deny` the five new capabilities resolve to `Deny` for every layer that does not
  list them — and **a layer with no `Resources` rule may declare no resource at all**, so a
  configuration that ran before can stop running until its policy is updated. That is the
  fail-closed behaviour the `Default` key exists for. Run
  `Get-DscCapabilityPolicyReport -ConfigurationPath <config> -AsText` and grant each layer what it
  needs; see
  [Upgrading a policy written for v1.3.0](docs/capability-policy.md#upgrading-a-policy-written-for-v130).
- **The shipped `Example Policy Configuration` demonstrates all nine capabilities**, and its
  platform resource no longer writes `computerName: $(variables('JumpHost'))`: the runner does not
  expand expressions anywhere inside a `target` block, so that was a literal host name rather than
  a lookup. Both the example's README and `docs/capability-policy.md` now say so, and the
  integration suite makes each refusal the README claims.
- **A provenance record must say which node it is for.** The record is found beside the compiled
  file by name, and the runner's node name *is* that file's name, so the two never diverged on
  their own — but a compiled file renamed after the compile, or a record copied in from another
  output directory, would have been accepted as that file's record. The pre-run gate now compares
  the record's `Node` against the compiled file's name and fails closed on a mismatch, so a policy
  can only be enforced on the file its record was written for. Every record the compile has ever
  written carries `Node`, so no existing record is invalidated.
- **Run a configuration you compiled yourself, without a Datum hierarchy** (#106).
  `Invoke-DscRunner -ConfigurationFile <path[]>` and `-ConfigurationDirectory <path>` take
  documents of the shape the compile produces and run them as they are, skipping
  `Build-DatumConfiguration`; both are mutually exclusive with the `Source` parameters. A caller
  that already decides what the desired state is no longer has to write a Datum repository to get
  at the per-resource loop. Everything after the compile is unchanged: the pre-parse Pipeline
  Rules, conditions, `dependsOn`/`notify` ordering, lifecycle scripts, `reference()`/`using()`,
  the report and the exit code. Three things follow from there being no hierarchy. The node name
  is the document's file name without its extension, the same rule the compiled path uses, so two
  documents in one run may not share one; `-NodeName` overrides it for a single document, and is
  validated as a plain file name because the report files are named after it.
  `PipelineRunnerSettings` come from the new
  `-RunnerSettings` hashtable, never from the document — `AllowExecutionScripts` is a decision for
  whoever starts the run, and a document that could grant it to itself would not be a gate; a
  block left in a document is inert and now draws a warning naming the file, because silence let
  it look as though those settings had taken effect. And the capability policy cannot
  apply, because a layer is decided by where a file sits in the hierarchy — so, rather than let
  that be inferred from the absence of layers, **`-BypassDatumPolicy` is required** for a
  passthrough run. A run that takes it warns that the policy is bypassed and records
  `PolicyBypassed` on every node's result and report document, so the step is auditable
  afterwards. It grants no exception: when a `Datum.yml` and a `Policy.yml` sit together above
  the documents the configuration is governed and the run is refused with or without the switch,
  pointing at the Datum path instead; `-PolicyPath` and `-RequirePolicy` stay refused; and the
  switch itself is refused on the Datum path, where the policy applies. A passthrough document is
  code in the same sense a compiled one is ([trust model](docs/trust-model.md)). See
  [Configuration Repository Layout](WikiSource/Configuration-Repository-Layout.md#running-a-configuration-you-compiled-yourself).

## [1.5.0] - 2026-11-19

### Changed

- **A later run reuses the last run's DSC v3 resource list.** The one full discovery each run
  made (`dsc resource list`, about three seconds on a hosted Windows agent) is saved under the
  user's own cache directory, keyed on the `dsc` executable, `PATH`, `PSModulePath` and the
  times of the directories they name. A run with the same key reads it instead, so a pipeline
  that tests, sets and tests again pays for discovery once. A manifest that has changed since,
  or a narrowed call dsc cannot find, makes the next run list again.
  `PIPELINERUNNER_DSC_DISCOVERY_CACHE=0` turns it off. See
  [DSC v3 support](docs/dsc-v3.md#the-resource-list-saved-between-runs).
- **The saved DSC v3 resource list notices more, keeps less, and is trusted less.** Three
  follow-ups to #102: the fingerprint now covers each module directory inside a `PSModulePath`
  directory, so installing a second version of a module already there (which moves
  `Modules/<module>`'s time but not `Modules`') makes the next run list again; writing a list
  removes the ones past the age limit and any temporary file an interrupted write left behind,
  so the cache directory no longer grows as `PATH` and installed modules change; and a list read
  from disk is only acted on when the manifest it names is somewhere dsc searches (a directory
  on `PATH` or `PSModulePath`, or beside `dsc`), because that file decides which manifest is
  copied and a manifest decides which executable dsc runs. A manifest elsewhere is not an error:
  the list is dropped and dsc is asked again.

## [1.4.0] - 2026-11-18

### Changed

- **DSC v3 runs start far fewer processes.** Every `dsc resource` call used to run dsc's full
  resource discovery, which in dsc 3.3 starts a second PowerShell for the
  `Microsoft.PowerShell/Discover` extension, even for a native resource. On a hosted Windows
  agent that was seconds per call, and the runner made two or three calls per resource. Now the
  `DscV3` engine runs the full discovery once per run, and calls dsc for a plain
  command resource with `DSC_RESOURCE_PATH` pointing at that resource's manifest alone
  (`Resolve-DscV3ResourcePath`), copied into an unguessable, owner-only staging directory in the temp
  directory. A narrowed `test` or `get` that dsc reports as not found (its own error line, no result) is
  repeated once with full discovery; a `set` never is. Adapted resources, adapters, groups, remote targets and an
  operator's own `DSC_RESOURCE_PATH` keep full discovery; `PIPELINERUNNER_DSC_FULL_DISCOVERY=1`
  turns the narrowing off. See [DSC v3 support](docs/dsc-v3.md#resource-discovery).
- **No `get` after `test` or `set` when the engine already reported the state.** An engine
  result may carry `CurrentState` (a new, optional `[DscMethodResult]` field); the `DscV3` engine
  fills it from `test`'s `actualState` and `set`'s `afterState`, in the shape `dsc resource get`
  returns, and the runner stores it for `reference()`, `using()` and the report instead of calling
  `get`. A resource with a `postExecutionScript`, a failed `set`, and an engine that reports no
  state (`DscV2` and custom engines today) still get the `get` call.
- **Each returned result record says `Drifted` and `SetInvoked`.** The objects `Start-DscRunner`
  and `Invoke-DscRunner` return now carry the two values the report document has had since #85,
  so a caller that runs `Set` learns what changed from that one run instead of running `Test`
  first. The CSV and JSON files `Start-DscRunner` writes under `-ReportPath` keep their columns.

### Added

- **Documentation site.** The README, the guides under `docs/`, the wiki pages under `WikiSource/`,
  the generated command reference, the example configurations and every other README are published
  as one searchable site at <https://zanattamichael.github.io/Dsc.PipelineRunner/>, built with
  Material for MkDocs from a source that `tools/build-site.js` discovers and assembles: the
  navigation and a Resources page are generated from the files, so a new document gets onto the
  site by adding the file; links are rewritten; the home page has an animated hero and the site
  respects `prefers-reduced-motion`. `.github/workflows/Pages.yml` publishes it on pushes to `main`;
  `.github/workflows/Docs-Site.yml` builds it in strict mode on every pull request, so a broken link
  fails the pull request. The one-time repository setting it needs (Settings > Pages > Source:
  GitHub Actions) is described in `docs/documentation-site.md`. The wiki is still published to the
  GitHub wiki by the Release workflow, unchanged.

## [1.3.1] - 2026-11-17

### Fixed

- **Personal access token sign-in against AzureDevOpsDsc 2.0.** `Actions/Connect/AzureDevOps.ps1`
  and `Invoke-DscPipelineRunner` passed the token to `New-AzDoAuthenticationProvider` as the
  plain-text `-PersonalAccessToken`, which AzureDevOpsDsc 2.0 removed, so PAT sign-in failed with
  a parameter binding error. Both now pass `-SecureStringPersonalAccessToken`, which the 1.x
  provider accepts as well. The `PATToken` key of the `AzureDevOps` Connect action's context now
  also accepts a `[SecureString]`.

## [1.3.0] - 2026-11-17

### Added

- **Capability policy (preview, #86 Part B).** A `Policy.yml` at the root of a configuration, beside
  `Datum.yml`, says what each layer of the configuration may use: Target actions, engines,
  execution scripts and Datum script blocks. It is a file of its own, outside the Datum hierarchy,
  so it is never merged and no layer can override it. It is used when it is there; `-PolicyPath`
  names another file and `-RequirePolicy` fails a run that has none (both on `Invoke-DscRunner` and
  `Invoke-DscPipelineRunner`). A layer is decided by a file's path.
  The compile records which layers contributed to each resource (`<node>.provenance.json`), and a
  resource several layers contributed to is held to the most restricted of them. A file that breaks
  the policy does not start, and every violation is named in one pass; a dry run reports the same.
  Without a policy nothing changes. See [docs/capability-policy.md](docs/capability-policy.md) for
  the design, the limits of the preview and the follow-up work, and
  [`Example Policy Configuration`](Example%20Policy%20Configuration) for a worked, tested example.

- **Dry runs and the resultant configuration (RSOP).** `Invoke-DscRunner -Mode DryRun` (also on
  `Invoke-DscPipelineRunner`) validates a configuration before the real run: it compiles Datum,
  orders the resources, runs the Pre-Parse and Format rules, resolves parameters, and validates
  and evaluates conditions and property expressions, without calling an engine, connecting to a
  target, fetching a credential, running an execution script or running the `Connect` action.
  An expression that reads run-time state (`reference()`, `using()`, `result()`) is validated and
  reported as deferred. Each resource is reported `OK`, `SKIP` or `FAIL` with every problem
  listed, so `-FailOnError` fails a validation stage the usual way. The resultant configuration
  of each node (resources in run order with resolved properties, parameters, variables and
  settings, secrets redacted) is returned as `Rsop`, written to `<node>.rsop.json` with
  `-ReportPath`, and passed to reporters.
- **Reporting: captured state, a versioned report document, and reporters (#85, first part).**
  `PipelineRunnerSettings.Report.State` (`None` by default, `Drift`, `Full`) captures each
  resource's desired properties and its `Get()` output, redacted and bounded, into a report
  document (`SchemaVersion` `1.0`) that also records the mode, the engine and, per resource,
  whether it drifted, whether `Set` ran and whether a `notify` forced it. With `-ReportPath` the
  document is written to `<node>.state.json`. A new `Report` action hook sends the document to
  the reporters named in `Report.Reporters` or to an inline `Invoke-DscRunner -ReportAction`;
  the built-in `Webhook` reporter posts it over https with a token from a `Credential` action.
  A reporter that fails cannot change the run's result. The existing CSV and `*.report.json`
  files are unchanged.
- **Reporting: `JUnit` and `Summary` reporters, `Report.OnError`, and released `Get()` output (#85).**
  `JUnit` writes `<node>.junit.xml` for a CI system's test-results step; `Summary` writes Markdown
  to the GitHub Actions job summary and to `<node>.summary.md`. Both treat resource names and
  messages as untrusted text. `Report.OnError: Fail` gives an otherwise-complete file the status
  `ReportFailed` when a reporter fails, which makes the run summary `Failed`; the default (`Warn`)
  is unchanged. A file's `Get()` output is now released from memory once the file is reported,
  instead of staying until the next run. Not done: per-resource streaming.

### Fixed

- **The runner works end to end on Linux with the DSC v3 engine.** The resource pre-check
  (`Test-ResourcesForIncorrectProperties`) always called `Get-DscResource`. On Linux and macOS that
  cmdlet cannot load (it needs the OMI library), so every run stopped before the first resource;
  and a native DSC v3 resource such as `Microsoft.DSC.Debug/Echo` was reported as not found on any
  platform. Under the DSC v3 engine a resource the pre-check cannot look up is now left for `dsc`
  to validate against its own schema when it runs; a resource PowerShell can describe is checked
  as before, and DSC v2 is unchanged. The pre-parse rules now receive the engine the run resolved
  to as `Settings.ResolvedEngine`.
- **The module builds on Linux.** The `Copy_Pipeline_Rules` and `Copy_Actions` build tasks looked
  for `Output\Dsc.PipelineRunner`, which only resolves on a case-insensitive file system; the build
  writes `output`. They now use the real name and `Join-Path`.

- **DSC v3 engine: a warning from `dsc` no longer breaks a successful result.** `dsc` writes its
  result to standard output and its trace and warning lines to standard error, and it can warn
  while still succeeding. The runner merged the two streams, so a warning line landed in front of
  the JSON and the resource failed with `Could not parse dsc.exe output as JSON`. Standard output
  and standard error are now kept apart: the result is parsed from standard output only, standard
  error is written to the verbose log on success, and both are included (secrets scrubbed) in the
  error when `dsc` fails. `Invoke-DscExecutable` returns the new `ErrorOutput` alongside `Output`.

### Fixed

- **A resource property that is a list with one item now reaches the engine as a list.** It was
  collapsed to its only item (`tags: [ one ]` arrived as the string `one`, a one-entry list of
  mappings as a single mapping), and an empty list arrived as `$null` from a JSON configuration
  and failed the resource from a YAML one. A resource expecting an array could therefore receive
  a scalar, and the DSC v3 engine sent `dsc` an object or a scalar where the resource's schema
  asks for an array. Three places unrolled the list on return and all three are fixed: the JSON
  loader (`ConvertTo-CaseInsensitiveHashtable`), the list expansion used for both formats
  (`Expand-ParameterInArray`, `Expand-StringInArray`), and `<params=Name>` naming a list
  parameter (`Resolve-PipelineParameter`). Lists of two or more items are unchanged. Because the
  JSON loader fix applies to the whole document, other one-item lists in a JSON configuration
  (for example `dependsOn`) are now lists as well, as they already were in YAML. A list nested
  directly inside a list is merged into its parent in both formats, as it was for JSON.

### Documentation

- **Pipeline integrations are referenced.** The README, the wiki (Home, Getting Started) and the
  hosted-agent and Azure DevOps guides now point to
  [Dsc.PipelineRunnerActions](https://github.com/ZanattaMichael/Dsc.PipelineRunnerActions), which packages the runner
  as a GitHub Action, an Azure DevOps task, a GitLab CI/CD component, a CircleCI orb and a Jenkins
  shared-library step.

- **README reordered and shortened (871 to about 590 lines), with a "How it works" animation.**
  Getting Started now comes first instead of last, followed by writing a configuration, how a run
  executes, Actions, commands and security, with a table of contents and a documentation index.
  Nothing was removed: the full per-key resource reference moved to `docs/resource-features.md`
  (the README keeps a summary table), and the Azure DevOps self-hosted agent and pipeline steps
  moved to `docs/azure-devops-self-hosted-agent.md`. `assets/how-it-works.gif` walks through the
  merge, the checks, the test-then-set lifecycle, what a resource can define, `notify`, Actions,
  the guard rails and the report.

## [1.2.1] - 2026-11-16

### Changed

- **A logo, and the PowerShell Gallery icon is no longer the Azure DevOps logo.** The module had
  inherited `icon.png` from the Azure DevOps DSC project, so the Gallery page showed Microsoft's
  Azure DevOps mark on a runner that has no hard Azure DevOps dependency. `icon.png` (the file
  the manifest's `IconUri` points at) is now the project logo: configuration layers merging into one
  pipeline that ends in a check mark, the desired state, on a blue-gradient tile in the same style as
  the AzureDevOpsDscNative icons. The SVG source is `assets/logo.svg` (with a 512px PNG), there is a
  dark-tile variant in `assets/logo-dark.svg`. The README header is now a lockup in the same style (the
  logo, the name with `Runner` in the accent blue, and a tagline), with light and dark versions in
  `assets/header-light.svg` and `assets/header-dark.svg` that GitHub picks between by theme; the
  lettering is outlines, so it does not depend on an installed font.

### Added

- **PowerShell Gallery modules are pinned to exact versions.** CI, the container image and the
  build used to install whatever the Gallery offered at the time (`Install-Module Datum ...`, and
  `latest` for the build tools), so an upstream release or one bad download could change or fail a
  run with no change here (a truncated download failed the `v1.2.0` release gate). Every module is
  now listed once in `scripts/module-versions.json` and installed by `scripts/Install-PinnedModule.ps1`,
  which installs the exact version, skips one already present, retries a failed download with a
  growing pause and checks the version it installed. `RequiredModules.psd1` no longer uses `latest`.
  The **Update module versions** workflow reports the pinned and newest version of each module,
  fails if a pin has left the Gallery, and uploads a proposed lock file to review and commit. A test
  fails if a bare `Install-Module` is added. `AzureDevOpsDscNative` stays on the newest release on
  purpose: the Azure DevOps integration jobs exist to test against it. Not covered: the Gallery
  publishes no checksum to verify against, and a pinned module's own dependencies are resolved by
  PowerShellGet.
- **README: badges, installation, and a supply-chain and releases section.** Build, release, Gallery,
  licence and security badges; `Install-Module Dsc.PipelineRunner`; how the pins, the `dsc` download
  check, the container image and release attestations work; how to update the pins, verify a release
  and cut one. `SECURITY.md` now says the latest release is `1.2.x` and that the Gallery modules are
  pinned.

## [1.2.0] - 2026-11-16

### Added

- **A workflow that creates the release tag.** *Actions > Create release tag* works out the next
  version from the existing tags (`scripts/Get-NextReleaseTag.ps1`: a patch, minor or major bump of
  the latest stable release, or an explicit version; `vX.Y.Z-previewNNNN` for a preview), refuses to
  run unless every check on `main` is passing, creates an annotated tag and starts the Release
  workflow on it. It has a dry-run option, runs from `main` only, and needs no stored token
  (a tag pushed with the built-in token does not trigger other workflows, so it starts Release
  on the tag directly).

### Fixed

- **The hosted-agent image build no longer fails on GitHub API rate limits.** `Install-DscV3.ps1`
  queries the GitHub API during `docker build`, and anonymous calls from a shared build host are
  rate limited. The build now accepts an optional token as a BuildKit secret
  (`--secret id=github_token,env=GITHUB_TOKEN`), mounted for the install step only so it never
  reaches a layer or the image history, and the CI image build passes the workflow's read-only
  token. Without a secret the build behaves as before.

### Security

- **DSC v3 resource credentials no longer appear on the `dsc` command line.** The engine
  serialised a resolved `[PSCredential]`/`[SecureString]` into the instance JSON and passed it
  as `--input <json>`, which put the plaintext into the process's argument vector - readable by
  every local user via `/proc/<pid>/cmdline` or `Win32_Process.CommandLine`, and recorded by
  process-creation auditing (Sysmon, event 4688). The JSON is now piped to `dsc` on standard
  input with `--file -`, locally and over a remote `Invoke-Command` session alike
  (`Invoke-DscExecutable -StandardInput`). The plaintext values are also scrubbed from `dsc`'s
  own output before a failure is thrown, since `dsc` echoes the offending input on a schema
  error.
- **The git `Authorization` header is scoped to the configured remote.** It was injected as the
  global `http.extraHeader`, which git sends to every HTTP host it contacts - including whatever
  a redirect from the configured remote lands on - so a redirect could hand the pipeline token
  to a third party. The header is now `http.<scheme://host[:port]/>.extraHeader` for the https
  remote named on the call, and a call that names no https remote (checkout, rev-parse) sends
  no credential at all. Every line git returns, stderr included, is now scrubbed of both the raw
  token and the encoded Basic credential; previously only an exception message was redacted and
  merged stderr passed through untouched into thrown errors. One consequence: a remote whose
  host *redirects* to a different host (for example an old `*.visualstudio.com` address that
  forwards to `dev.azure.com`) no longer authenticates on the second host - point the
  configuration at the final URL.
- **`-ConfigurationRevision` cannot inject git options.** A revision beginning with `-` was
  passed straight to `git checkout` as a positional argument, where git would parse it as an
  option. Such a value is now rejected before any git call, and the checkout terminates its
  argument list with `--`.
- **`preCondition`/`postCondition` reject four more side-effecting shapes.** The validator
  looked only for command invocations, assignments and method calls, which let through a file
  redirection (`'x' > path` writes a file), `exit` (terminates the runner process), `break` /
  `continue` (escape the script block and abort or skip the runner's own resource loop - the
  effect `stopProcessing()` is deliberately confined to `postCondition`), and `++`/`--`
  (mutate a variable with no assignment statement). All four are now rejected with a message
  naming the construct.
- **Target sessions are cached per credential identity.** The cache key for a remote target
  session was `<action>|<Name>|<UserNameVariable>`, which is identical for two `Static` (or
  two `SecretManagement` with the same secret name but different vaults) credentials on one
  host, so the second resource silently reused the first's session and ran as its identity.
  The key now includes every credential setting except the password value.
- **Action names are validated.** `Invoke-Action` built `Actions/<Hook>/<Name>.ps1` from a
  configuration-supplied `target.action` / `credential.action` without checking it, so a name
  containing `..` or a path separator would have executed a script outside the Actions tree. A
  name must now be a bare file stem (letters, digits, `.`, `_`, `-`).
- **CI: self-hosted jobs no longer run for pull requests from forks, and every workflow
  declares a least-privilege token.** `AzureDevOps-SelfHosted`, `AzureDevOpsV3-SelfHosted` and
  `DscV2-SelfHosted` run on `pull_request` for every branch on a self-hosted runner that holds a
  managed identity into a live Azure DevOps organization; on a public repository that let a
  fork's pull request execute arbitrary code on that machine with that identity. Those jobs
  are now skipped when the PR head repository is not this repository (same-repo PRs, pushes,
  dispatches and reusable calls are unaffected), and the six workflows that had no
  `permissions:` block now request `contents: read` only.

- **Property-string expansion no longer runs arbitrary code.** Resource property values were
  expanded with `ExpandString`, which evaluates any `$(...)` sub-expression as PowerShell - so a
  value such as `$(Remove-Item ...)` ran in the runner even with `AllowExecutionScripts` off and
  even though conditions are restricted. A new private `Expand-SafeString` validates every
  embedded expression with the same allow-list as conditions (`Assert-SafeConditionExpression`:
  the function-language accessors, operators and variable reads; no other commands, assignments
  or method calls) and fails closed. **Behaviour change:** a property that relied on
  `$((Get-Date).ToString(...))` or another command/method call inside `$(...)` is now rejected;
  `$(variables('X'))`, `$(if ...)`, `$env:NAME` and the pure predicates
  `[string]::IsNullOrEmpty` / `[string]::IsNullOrWhiteSpace` (used by the example configurations)
  keep working.

- **Plain-string and list-nested secrets are scrubbed from engine errors.** The `dsc` engine only
  collected `[PSCredential]`/`[SecureString]` values for scrubbing, so a plain-string
  `adminPassword`, or a password inside a list of mappings (`users: [{login, password}]`), came
  back in dsc's echoed error text and reached the log, the CSV and the JSON report (and the
  verbose breadcrumb, for lists). Plain-string values under sensitive names are now collected,
  lists of mappings are walked in both the scrub and the redaction, and secrets are replaced
  longest-first. `Start-DscRunner` additionally scrubs every logged and recorded message of
  each resource's own secrets, so the guarantee no longer depends on one engine.
- **Resource names and engine/remote text can no longer inject CI log commands.** Control
  characters are escaped so one message cannot become several log lines, and `##vso[`, `##[`
  and a leading `::` are defused. Messages recorded in the report are single-line as a result.
- **Report files.** CSV cells that begin with `=`, `+`, `-`, `@` are prefixed so a spreadsheet
  does not execute them (the JSON report keeps the original text). Reports are written with
  `-LiteralPath`, so a node file such as `node[1].yml` no longer loses its report, and a failure
  to write a report is reported without discarding the run result.
- **Malformed input is a recorded failure, not an aborted file.** A resource with a missing or
  non-string `type`, a type that is not `Module/Resource`, or a missing/aggregate `name`, and a
  scalar `target` (which previously fell back to `Local` and applied a resource meant for a
  remote host to the pipeline agent) are each a FAIL for that resource only. Two resources
  sharing a `name` no longer crash the file. A missing `resources` section and a non-mapping
  `variables`/`parameters` fail closed with a message that names the problem.
- **`variables` can no longer overwrite runner state or the agent's environment.**
  Reserved names (`StopTaskProcessing`, `parameters`, `references`, any `*Preference`,
  automatic variables, ...) throw before anything is written. Environment export never
  overwrites an existing variable, never exports a name that steers a child process (`GIT_*`,
  `LD_*`, `PATH`, `SYSTEM_ACCESSTOKEN`, proxy and TLS settings, ...), and exported variables
  are removed when the file finishes. A key that is not a valid variable name (for example
  `my-key`) stays available through `variables()` but gets no script or environment variable.
- **git URLs.** Credentials embedded in a URL (`https://user:token@host`) are masked in every
  message and in git's own echoed output; the URL given to git is unchanged. Option-shaped
  scp-style URLs (`-u@host:path`, `git@-x:y`) and URLs beginning with `-` are rejected, and
  `git clone` ends option parsing with `--`.
- **`-PATToken`** validation no longer quotes the rejected token in its error, and a token with
  a trailing newline is rejected (`\A..\z` instead of `^..$`).
- **Compiled node file names** must be plain file names (no separators, drive or wildcard
  characters, `..` or leading `.`), so a node definition cannot write outside the cache
  directory.
- **Composite expansion is bounded.** `Expand-CompositeResource` gains `-MaxResources` (default
  10000); nesting depth alone did not bound the output (ten composites listing ten members of
  the next describe 10^10 resources).
- **SSH targets** reject host names that `ssh` could read as an option.

**Behaviour changes:** a `variables` key that is a reserved name now throws; configuration
variables are no longer left in the process environment after a file finishes and no longer
overwrite one that already exists; a resource whose `type` is not `Module/Resource` is a
recorded FAIL; error text in reports is single-line with secrets replaced by `[REDACTED]`.

- **Supply chain: downloads are verified and build inputs are pinned.** `Install-DscV3.ps1`
  now checks the SHA-256 of the `dsc` archive *before* extracting it: against
  `scripts/dsc-checksums.json` when the release is pinned there, otherwise against the digest
  GitHub publishes for the asset (with a warning that the release is not pinned), and it refuses
  to install when it has nothing to check against unless `-AllowUnverified` is passed. A
  `-Sha256` parameter overrides both. With no `-Version` it installs the lock file's
  `defaultVersion` instead of whatever is newest. `scripts/Update-DscChecksums.ps1` (and the
  manual *Update DSC checksums* workflow) records the hashes for a release. Every third-party
  GitHub Action is pinned to a commit SHA, the container base image to a digest, and the image
  runs as an unprivileged user; Dependabot proposes updates to the actions and the image. A
  `CODEOWNERS` file marks the security-sensitive paths. **Behaviour change:** the container's
  `POWERSHELL_TAG` build argument is gone (edit the `FROM` line), and `DSC_VERSION` defaults to
  the lock file's version rather than `latest`.
- **Release provenance without a certificate.** The release workflow now records a signed build
  provenance attestation for the `.nupkg` (verify with `gh attestation verify`) and writes the
  package SHA-256 to the run summary. This is not Authenticode signing; see SECURITY.md.

### Performance

- Plain property strings (no `$` or backtick) skip `ExpandString` entirely.
- `Expand-StringInArray` / `Expand-ParameterInArray` build their output in a `List` instead of
  growing an array with `+=` (flattening behaviour is unchanged).
- `Start-DscRunner` reads the configuration with `Get-Content -Raw`, tallies pass/fail/skip in a
  single pass instead of four `Where-Object` pipelines, and splits the resource type once.

- `Test-ResourcesForIncorrectProperties` calls `Get-DscResource` once per distinct
  module/resource pair per file instead of once per resource (a lookup that finds nothing is
  not cached), and finds schema entries with a loop instead of a `Where-Object` pipeline per
  property.
- `Clone-Repository` fetches only the tip commit (`--depth 1`) when no revision is pinned: the
  clone is a throwaway working copy, so history was downloaded and then deleted. A pinned
  revision keeps full history.
- Property strings with nothing to rewrite skip an extra parse in `Expand-SafeString`.

### Removed

- Three never-called test helpers, an orphaned permanently skipped test file, unreachable
  `return`s after `throw`, a no-op `ProgressPreference` save/restore, a repeated session reset,
  duplicate dot-sources, dead locals and a commented-out block in `Resolve-DscDatumProject`, and
  two redundant branches (`empty()` and `Expand-Parameters`).

### Added

- **Composite resources: reusable, parameterised groups of resources**
  ([#65](https://github.com/ZanattaMichael/Dsc.PipelineRunner/issues/65)).
  - **Defining one.** Put a definition in `Composites/<Name>.yml` at the root of the
    configuration repository. It has a `parameters` map (each parameter is required, or has a
    `defaultValue`) and a list of member `resources`. Members use `<composite=Name>` tokens.
  - **Using one.** Declare an instance from any layer with `type: Composite/<Name>`. Its
    `properties` are the parameter values.
  - **What the compile does.** `Resolve-DscDatumProject` expands each instance after the
    hierarchy is merged, so an instance merges and overrides by `name` like any other resource.
    The compiled per-node file, and so the runner, its rules, engines and report, only ever
    contain ordinary resources. Nothing changes at run time.
  - **Names.** Members are named `<instance>::<member>`. References between members are
    rewritten to those names.
  - **Inherited from the instance.** The instance's `dependsOn` and `notify` are added to every
    member. Its `preCondition` is combined with each member's own using `-and`. Its `target`
    and `resourceCredential` apply to members that do not set their own.
  - **Per-instance changes.** An `overrides` block, keyed by member name, adjusts individual
    members.
  - **Nesting and references.** Composites nest, with cycle detection and a depth limit. A
    `dependsOn` or `notify` on `Composite/<Name>/<instance>` resolves to every member.
  - **Errors.** Every mistake fails the compile, writes nothing for that node, and names the
    instance. That covers an unknown composite, a missing or undeclared parameter, an
    undeclared token, `postCondition` or an execution script on an instance, a reference to an
    instance that does not exist, a recursive definition, and a duplicate resource.
  - **Definitions stay out of the hierarchy.** They need no `Datum.yml` change and must not be
    listed in `ResolutionPrecedence`.
  - **New code.** `Get-CompositeDefinition` and `Expand-CompositeResource` are in
    `source/Private/Configuration/`.
  - **New pre-parse rule.** `Test-CompositeResourcesExpanded` stops a run, before any resource
    is evaluated, when a file still contains an unexpanded `Composite/` resource, such as a
    hand-written file or one compiled by an older module.
  - **Tests.** There are unit suites for both functions, the rule and the
    `Resolve-DscDatumProject` wiring. A `HostedIntegration` suite
    (`CompositeResources.Integration.tests.ps1`) runs a real Datum compile of a tree with
    `Composites/`, followed by a real `Start-DscRunner` pass.
  - **Documentation.** There is a new
    [Composite Resources](https://github.com/ZanattaMichael/Dsc.PipelineRunner/wiki/Composite-Resources)
    wiki page, a design record in `docs/composite-resources.md`, and updates to the
    Configuration Repository Layout, Resource Properties, Pipeline Rules and Troubleshooting
    pages and to the README.

- **Explicit security regression suite (`Tests/PipelineRunner/Security/`, tag `Security`).**
  Four suites pin the guarantees restored by the audit entries above so a future change that
  weakens one fails the ordinary unit gate: secrets never reach the `dsc` argument vector, the
  verbose stream or a thrown error, and the git wrapper never exposes or over-shares its token;
  a corpus of every side-effecting PowerShell shape is rejected by the condition validator
  (with end-to-end proofs through the real resource loop in `Start-DscRunner.tests.ps1`:
  a redirection target is never created, `break`/`continue` never escape the loop, `exit`
  never ends the process); insecure or option-shaped URLs and revisions never reach git, an
  action name never resolves outside `Actions/<Hook>/`, cleanup never deletes a caller-owned
  directory; and every workflow declares token permissions, avoids `pull_request_target`,
  guards self-hosted jobs against fork PRs, keeps untrusted event data out of `run:` steps and
  pins its actions. SECURITY.md lists them under "Regression tests for these guarantees".

- **`target: configurationName` — the WinRM endpoint a `PSSession` lands on.** Optional, and
  applied to the `PSSession` only: a `CimSession` is a CIM connection with no PowerShell endpoint
  to choose. It exists because fixing the `-CimSession` defect below moved the remote DSC v2
  evaluation onto the far side, where it then needs an `Invoke-DscResource` to run — and
  `New-PSSession` without `-ConfigurationName` lands on the target's *default* endpoint, Windows
  PowerShell 5.1, which on a current Windows build no longer carries one. The live remoting suite
  reported exactly that on the self-hosted runner (Windows 10.0.26100): *the remote runspace has
  no Invoke-DscResource*. Naming `PowerShell.7` — the endpoint `Enable-PSRemoting` registers when
  run under `pwsh` — lands the session where `PSDesiredStateConfiguration` 2.x is installed.
  Sessions are cached per endpoint as well as per computer. Omitted, the behaviour is unchanged.

  `scripts/Enable-SelfHostedWinRM.ps1` now also makes sure that endpoint is registered, on the
  already-configured path as well, and the remoting suite prefers it — so the remote DSC v2 test
  runs instead of skipping. Both remain non-fatal: an endpoint that cannot be registered is a
  warning and a skip with the reason, not a build break.

- **Live SSH remoting coverage.** `Tests/PipelineRunner/DSCConfiguration/Integration/
  SSHTarget.Integration.tests.ps1` (tag `HostedIntegration`) opens a real session against a real
  `sshd`, closing the last remote path that had no live proof at all — the SSH Target action was
  unit-tested only with `New-PSSession` mocked, which validates dispatch and the `DscV2`
  fail-fast guard but cannot tell whether the parameters it builds are accepted, whether the
  session comes back usable, or whether it carries the engine to the far side. The same gap in
  the WinRM path is what hid two remote DSC v2 defects until the live WinRM suite went in.

  `.github/workflows/Integration-HostedAgent.yml` provisions it on the hosted Ubuntu agent:
  `openssh-server`, a `powershell` subsystem in `sshd_config`, the agent account's own key
  authorised against itself, and `dsc` copied into `/usr/local/bin` so the *remote* account can
  find it (`$GITHUB_PATH` reaches this job's steps, not the shell `sshd` starts). The suite
  connects the agent to itself — a real remote connection, serviced by a separate `pwsh` process,
  needing no second machine — and drives the shipped `Actions/Engine/DscV3.ps1` over the session.

  `Get-SshRemotingSkipReason` (`Tests/TestHelpers`) decides whether it can run, distinguishing no
  `ssh` client, a host that cannot be authenticated to non-interactively, and one reachable by
  `ssh` whose `sshd` has no `powershell` subsystem. Anywhere those do not hold — a workstation
  running the script by hand — the suite skips with the reason instead of failing.

### Changed

- **Azure DevOps integration suites take their organization from the `AZUREDEVOPSORG` repository
  variable.** `AzureDevOps-Lifecycle`, `AzureDevOps-RealLifecycle` and
  `AzureDevOps-RealLifecycle-DscV3` read `$env:AZUREDEVOPSORG` (set from `vars.AZUREDEVOPSORG` in
  the `AzureDevOps-SelfHosted`, `AzureDevOpsV3-SelfHosted` and `Integration-HostedAgent`
  workflows), replacing the former `AZDO_ORGANIZATION_NAME` variable. When set, it is also written
  into the compiled nodes' `Organization_Name`, so resource identities target the same
  organization the suite authenticates to. Unset, the Example Configuration's value is used.
- **The self-hosted Azure DevOps suites always run against the newest AzureDevOpsDscNative.** The
  dependency step previously installed the module only when no version was present, so a runner kept
  whatever it had first. It now installs the gallery's latest release (prereleases included) when
  that exact version is missing, and the suites import the highest installed version.
- **AzureDevOpsDscNative runs from the runner account's CurrentUser scope only.** The self-hosted
  runners are shared with other agents that install their own machine-wide copies, and the
  dependency step and both real-lifecycle suites considered every scope - so another agent's copy
  could be selected. The step now checks and installs the latest release in CurrentUser alone and
  stops if a newer copy elsewhere would be resolved instead; the suites import only the
  CurrentUser copy. Copies in other scopes are left untouched.

### Documentation

- **Security policy and response process.** `SECURITY.md` now carries a full vulnerability
  policy: supported versions, how to report privately, what to include, response targets
  (acknowledge within 5 business days, confirm and rate within 10, updates at least every 14
  days, fixes by severity), severity definitions for this project, scope, coordinated disclosure
  and safe harbor, plus a summary of how the module ensures security and its known limits. The
  maintainers' step-by-step runbook is `docs/security-response-process.md`. A new
  `Security/SecurityPolicy` test keeps the policy's sections in place and requires every
  security test suite to be listed in it.

- **The identity the pipeline runs as is now documented as a requirement, not an assumption.**
  With no `target.credential`, every remote session — and every per-user secret store — is opened
  as the account the runner process runs as. On a self-hosted agent that is the agent service
  account, which installs as `NT AUTHORITY\NETWORK SERVICE` and reaches a target as the computer
  account, so remoting fails unattended even where it worked from an interactive session. A new
  *The identity the runner runs as* section in
  `WikiSource/Remote-Targets-and-Credentials.md` states what that account must hold: local
  `Remote Management Users` on the target to open a session, local `Administrators` to apply DSC
  (`Invoke-DscResource` drives the CIM/DSC subsystem), *Force shutdown from a remote system* for
  the reboot path, elevation on the agent itself to register the WinRM/`PowerShell.7` endpoint,
  and ownership of the SecretStore vault, SSH key and `TrustedHosts` entries the run depends on —
  plus the cross-domain and second-hop cases, and using `target.credential` where the service
  account cannot be granted those rights.

  Carried into `README.md`'s self-hosted agent setup, `WikiSource/Resource-Properties.md`
  (`target`), `WikiSource/Engines.md` (`DscV2`), `WikiSource/Getting-Started.md`,
  `WikiSource/Home.md`, six new `WikiSource/Troubleshooting.md` entries (WinRM `Access is
  denied`, Kerberos/`TrustedHosts`, no `Invoke-DscResource` on the far side, a failed remote
  reboot, a vault that resolves only interactively, and SSH keys under the wrong profile), and
  the comment-based help of both Target actions.

- **The `powershell` subsystem an SSH target needs.** `sshd` refuses the subsystem request
  PowerShell makes once the connection is up unless one is registered, so `New-PSSession` fails
  against a host `ssh` reaches perfectly well. Now stated in the `SSH` section of
  `WikiSource/Remote-Targets-and-Credentials.md`, with a new
  `WikiSource/Troubleshooting.md` entry (*`ssh` works, but the SSH target never opens a
  session*) and the `sshd_config` line to add.

### Fixed

- `Test-DatumConfiguration` printed an empty PSDesiredStateConfiguration version in its
  version-skew warning.

- **Every release gate was cancelled before a runner was assigned.** The seven suites
  `.github/workflows/Release.yml` reuses via `workflow_call` each declared
  `concurrency: group: ${{ github.workflow }}-${{ github.ref }}`. Inside a called workflow
  `github.workflow` resolves to the *caller's* name, so all seven computed the one group
  `Release-refs/tags/<tag>`, and the four carrying `cancel-in-progress: true` cancelled their
  siblings as each entered it. In release run 35149112946 (`v1.1.0-preview3`) all eight gate
  jobs ended `cancelled` roughly a second after starting with no `runner_name` — never
  dispatched, so the tag shipped with nothing linted or tested. Each reusable workflow now
  names its own group (`lint-`, `code-coverage-`, `integration-hosted-`, …), which keeps the
  per-workflow de-duplication on `push` and `pull_request` while letting the gates run
  independently under `workflow_call`.

  The preview publish itself was not a defect: `Release.yml` deliberately lets a prerelease
  publish regardless of the gate results. A *full* release requires every gate to report
  `success`, and a cancelled gate does not, so this would have blocked `vX.Y.Z` outright.

- **Every remote DSC v2 evaluation threw before reaching the resource.**
  `Actions/Engine/DscV2.ps1` added `-CimSession` to its `Invoke-DscResource` call whenever a
  target had resolved a session. That parameter exists only on Windows PowerShell 5.1's in-box
  `Invoke-DscResource`; `PSDesiredStateConfiguration` 2.x — the module PowerShell 7 loads, and
  this module requires PowerShell 7.0 — removed it, and the call fails with `A parameter cannot
  be found that matches parameter name 'CimSession'` before the resource is ever reached. So the
  remote DSC v2 path could not work on any supported PowerShell version. The engine now carries
  the evaluation to the far side over the target's `PSSession` and runs `Invoke-DscResource`
  locally there — the one arrangement both PowerShell versions support, and the same way the DSC
  v3 engine already reached a remote target. `-CimSession` remains a fallback for a target that
  resolves a `CimSession` and no `PSSession`, and is now probed for rather than assumed, so a
  host without it reports which piece is missing instead of a parameter-binding failure.

  The mocked unit suite could not have caught this: its mock *defined* `-CimSession`, so the
  call it asserted was one the real cmdlet cannot bind. `WinRMTarget.Integration.tests.ps1`,
  running against a live WinRM listener on the self-hosted runner, is what surfaced it, and now
  drives the shipped engine action through a real session rather than hand-writing the call.

- **The documented `postCondition: result().InDesiredState -or stopProcessing()` did not
  parse.** `stopProcessing()` was normalized to a bare `stopProcessing`, and PowerShell rejects a
  bare command as an operand ("You must provide a value expression following the '-or'
  operator") — so the one spelling the documentation leads with was the one that could not run.
  Zero-argument accessors now normalize to a parenthesised sub-expression (`(stopProcessing)`,
  `(result)`, `(nodeName)`, `(configurationFile)`), which parses both on its own and as an
  operand.

- **The Datum compile runspace could load a different module build than the caller.**
  `Build-DatumConfiguration` runs the compile step in a fresh runspace, which inherits
  nothing from the caller's session and imported `Dsc.PipelineRunner` *by name* - resolving
  against `PSModulePath` and picking whichever installed copy sorted highest. A session that
  had imported a specific build (a dev build imported by path, or one of several side-by-side
  installs) therefore validated and compiled its configuration with a different version. The
  clearest symptom was `Test-DatumConfiguration` rejecting a valid `Datum.yml` and naming a
  configuration key the caller had never heard of - for example the pre-rename
  `LCMConfigSettings` - surfaced through `Build-DatumConfiguration` as
  `Exception calling "EndInvoke" with "1" argument(s)`. `Build-DatumConfiguration` now
  resolves the manifest of the module it is itself running from and passes it to the
  runspace, which imports that exact file. When the function is dot-sourced rather than
  imported as a module, the by-name import remains as a fallback.
- **`Test-DatumConfiguration` gave no way to act on a missing settings block.** The
  "does not contain the ... property" error named a key but not the file to add it to, and
  not the module that ran the check - which is the piece of information a version mismatch
  turns on. It now names the file, lists the entries the block needs, reports the version and
  path of the `Dsc.PipelineRunner` that ran the validation, and says an older module is being
  loaded when the block is already present in `Datum.yml`.

Every issue in the repository carrying the `bug` label.

- **#9 — Git clone was passing a boolean instead of the repository URL.**
  `Clone-Repository` assigned `[System.Uri]::IsWellFormedUriString(...)` to the URL
  variable, so every clone ran as `git clone True <destination>`. The function also
  returned `$null`, because `New-TemporaryDirectory` emitted a `[DirectoryInfo]` and both
  call sites read a `.Path` property that type does not have. `New-TemporaryDirectory` now
  returns the path as a string, and the clone returns the directory it cloned into.
- **#9 — Authenticated clones were sending a malformed Authorization header.** The `git`
  wrapper placed the raw token into `Authorization: Basic <token>` without base64-encoding
  it. A raw token is now encoded as `x-access-token:<token>`, which Azure DevOps and GitHub
  both accept; a credential that is already base64-encoded is passed through unchanged.
- **#31 — `Invoke-DscPipelineRunner` cloned `http://` URLs.** Configuration is now fetched
  over `https` or `ssh` only (SCP-style `git@host:path` included); any other scheme is
  rejected before git runs. The resolved HEAD commit is logged on the information stream so
  a run records exactly what it applied.
- **#32 — Clone directories were world-readable and never cleaned up.** Temporary
  directories are created owner-only (0700 on Unix, a single-identity DACL on Windows) and
  removed in a `finally` block at both entry points. Only directories the runner itself
  created are removed - a caller-supplied local path is never deleted. Pass
  `-KeepTemporaryDirectory` to leave them in place for debugging.
- **#15 — A missing or empty configuration file reported a successful run.** `Get-Content`
  raised a non-terminating error, the parsed document stayed `$null`, and the run reported
  `Completed` with zero resources. `Start-DscRunner` now rejects an unsupported extension, a
  path that does not exist, and a document that parses to nothing, each with a terminating
  error naming the file.
- **#6 — Valid dependency graphs were rejected as circular.** The depth-first walk pushed
  each resource onto a shared stack and never popped it, so any resource reached by two
  branches - the shared tail of a diamond, for instance - looked like a cycle. The walk now
  backtracks correctly, resolves each resource through an index rather than a per-dependency
  scan, and reports the cycle members in path order.
- **#5 — The `<params=Name>` token was never expanded.** `Expand-Parameters` had no
  production caller, read its list values from the caller's scope, and reported a parameter
  defined as an empty string as missing. Resource properties now resolve parameter tokens
  before string interpolation, so a token keeps the parameter's type. An unresolvable token
  fails that one resource rather than aborting the run. A one-entry list is expanded
  element-wise too, where it was previously routed to the scalar branch and stringified.
- **Array-typed resource properties were flattened into a string.** `Expand-HashTable`
  recognised a collection only by the ``List`1`` type name, so a plain array reached
  `ExpandString` and collapsed into `"System.Collections.Hashtable ..."`. Any array now
  expands element-wise, and a property such as `AzDoGitPermission`'s `Permissions` binds
  again.
- **A parameter declared without a `defaultValue` resolved to `$null` instead of failing.**
  `Get-DefaultValues` added every key in the `parameters` section to the parameter table,
  taking `.defaultValue` even when the declaration had none. The key was then present, so
  the presence check backing `<params=Name>` and `parameters('Name')` succeeded and the
  token resolved to `$null` — indistinguishable from a parameter legitimately defaulted to
  an empty string, and exactly the silent wrong value the throw added for #5 was meant to
  prevent. Such a declaration is now skipped with a warning naming it, so referencing it
  fails the same way an undeclared name does. An empty string or an explicit null is still
  a declared default and still resolves.
- **#16 — The built module exported nothing.** The seven public commands are advanced
  functions but were listed under `CmdletsToExport` with `FunctionsToExport` empty, so no
  entry point was available after `Import-Module`. `VariablesToExport = '*'` also leaked the
  module's internal `$references`, `$variables` and `$parameters` into the caller's session,
  and `IconUri` pointed at a GitHub `/blob/` page rather than the image. All four are fixed.
- **#17 — `Invoke-DscPipelineRunner` ignored `-PATToken`.** `-AuthenticationType` defaulted
  to `ManagedIdentity` independently of the token supplied, so a caller who passed a PAT
  still went down the managed-identity path. See the breaking changes below.

### Added

- **Twenty new function-language accessors, usable in `properties`, `preCondition` and
  `postCondition`.** Strings and collections: `concat()` (string concatenation; use `+` for
  arrays), `empty()`, `coalesce()`, `toLower()`, `toUpper()`, `startsWith()` and `contains()`
  (which dispatches on the container — substring for a string, element for a collection, and
  **key** for a dictionary). Arithmetic: `add()`, `sub()`, `mul()`, `div()`, `mod()`, `min()`,
  `max()`, `int()` and `float()`. Run context: `nodeName()` and `configurationFile()`, which
  report the node and file currently being processed and are cleared when the runner finishes
  the file. Every one is on the condition allow-list.
- **Arithmetic preserves an operand's own integrality.** An operand that is a whole number, or a
  string that parses as one (the `"4"` a YAML file typically yields), stays a whole number
  through the operation; a real number is never silently collapsed back. `div` therefore divides
  as whole numbers only when both operands are whole, so `div 7 2` is `3` and
  `div (float 7) 2` is `3.5`. Strings are parsed with the invariant culture, so a configuration
  behaves identically on an agent in any locale. `$null`, a boolean and a non-numeric string all
  throw, naming the accessor and the value, and fail only the resource whose expression contained
  them.
- **`using()` is now allowed in a `preCondition`,** not only in `properties`, so a resource can be
  gated on what another resource's `Get()` actually returned. The `notify` gate applies exactly as
  it does in a property — the runner sets the current resource key before the `preCondition` is
  evaluated — and the same three errors are thrown when it is not declared. Because `using` is a
  PowerShell reserved word as the first token of a statement, it must be written nested, e.g.
  `equals (using 'Mod/Type/Name').Visibility 'Private'`.
- There is deliberately **no `secret()` accessor**, and one will not be added. A condition is
  recorded verbatim in the run's audit record and in the `SKIP` message of every resource it
  gates, so reading a secret from one would put the lookup — and, with a careless expression, its
  value — into a report that is routinely attached to a pipeline run. Secrets reach a resource
  through its `resourceCredential` block.

- `-ConfigurationRevision` on `Invoke-DscRunner` and `Invoke-DscPipelineRunner`, pinning the
  configuration repository to a branch, tag or commit. A full 40-character SHA is verified
  against the clone's resolved HEAD.
- `-KeepTemporaryDirectory` on both entry points, leaving a cloned configuration in place
  for debugging instead of removing it when the run ends.
- Tag-driven release automation (`.github/workflows/Release.yml`). Pushing a `vX.Y.Z`
  tag (or `vX.Y.Z-preview0001` for a prerelease) validates the tag, runs the full CI
  test suite as a release gate, and publishes the module to the GitHub Release and the
  PowerShell Gallery. A prerelease still runs the full suite but the deployment is not
  stopped by test failures. The version is taken from the tag and baked into the
  manifest at build time. The existing CI workflows gained a `workflow_call` trigger so
  the release reuses them as its gate instead of duplicating them.

### Testing

- **The WinRM remoting suite now has a listener to connect to, and a skip probe that tells the
  truth about it.** The self-hosted workflow ran `WinRMTarget.Integration.tests.ps1` but nothing
  configured a WSMan listener on the runner, so five of the six tests skipped with a warning on a
  green job - the coverage the suite exists to provide silently did not happen. A new
  `scripts/Enable-SelfHostedWinRM.ps1`, wired in as the `Ensure WinRM is enabled` step before the
  suite, configures one. It is deliberately conservative about a long-lived runner: it probes first
  and makes no changes when the listener is already usable, appends this computer to `TrustedHosts`
  rather than replacing the list (and only when the runner is not domain-joined, where NTLM needs
  it), reports a non-elevated runner process as a warning instead of an access error, and always
  exits 0 so an environment problem on the runner cannot turn an unrelated pull request red. The
  outcome - usable, already usable, or not usable and why - is written to the job's step summary so
  a green run cannot hide a skipped suite.

- **`Get-WinRMSkipReason` passed hosts the suite cannot actually connect to.** It probed with a
  bare `Test-WSMan`, which sends an ANONYMOUS WS-Man Identify and answers as soon as a listener
  exists, without authenticating anybody. The suite opens `New-CimSession`/`New-PSSession` as the
  current user, so a host that answers the anonymous probe can still refuse every session with
  "Access is denied" - a skip condition arriving as four test failures. Both the helper and
  `Enable-SelfHostedWinRM.ps1` now add `-Authentication Negotiate`, so the probe goes through the
  same authentication the sessions do and the two cannot disagree. Where the listener is up but
  authentication is refused, the remaining causes are machine-level rather than repository-level
  (NTLM loopback protection when connecting to the host by its own name, the runner's account not
  being in Administrators or Remote Management Users, or a restrictive WinRM `RootSDDL`); the suite
  skips with that message rather than failing, and the step summary says so.

- **The new accessors are unit and integration tested.** `Arithmetic.tests.ps1` covers all nine
  arithmetic accessors and the shared numeric coercion, pinning the whole-number contract and
  `div (float 7) 2 -eq 3.5`; `StringFunctions.tests.ps1` covers the seven string/collection
  accessors and the variadic argument flattening, including that `contains` tests a dictionary's
  keys rather than its values; `RunContext.tests.ps1` covers `nodeName()`/`configurationFile()`
  and asserts the normalizer's rewrite both matches the expected text and actually parses.
  `FunctionLanguage.Integration.tests.ps1` (tag `HostedIntegration`) drives real configuration
  files through `Start-DscRunner`: accessors deciding a `preCondition`, a bad operand failing only
  its own resource, `using()` in a `preCondition` under the `notify` gate, the run-context
  accessors in both a condition and a property plus the clear-on-finish, the fixed
  `stopProcessing()` composition, and `secret()` still being rejected from a file.

- **WinRM remoting, secret vaults, `using()` and the condition keys are now integration tested.** All were
  covered only by mocked unit tests, and `Actions/Target/WinRM.ps1` and
  `Actions/Credential/SecretManagement.ps1` said so in their own headers. Four new suites
  exercise the real thing:
  - `WinRMTarget.Integration.tests.ps1` (tag `RemotingSelfHosted`) opens real `CimSession`
    and `PSSession` objects against a live WinRM listener, proves a CIM query and an
    `Invoke-Command` reach the far side, and proves the resulting `CimSession` is accepted by
    `Invoke-DscResource -CimSession` - the reason the action builds one. It connects to the
    self-hosted Windows runner itself, so no second machine is needed, and skips itself with a
    warning on a host with no listener. Run from `DscV2-SelfHosted.yml`.
  - `SecretManagementCredential.Integration.tests.ps1` (tag `HostedIntegration`) registers a
    real `Microsoft.PowerShell.SecretStore` vault and resolves a `PSCredential` secret, a bare
    `SecureString` secret (with and without an explicit `UserName`), a default-vault lookup,
    an unsupported secret type and a missing secret. Configuring SecretStore for unattended
    use erases the current user's secrets, so the suite refuses to run unless
    `PIPELINERUNNER_ALLOW_SECRETSTORE_RESET` is `true`; only CI sets it.
  - `NotifyUsing.Integration.tests.ps1` (tag `HostedIntegration`) drives a genuine
    `Start-DscRunner` pass over a configuration file on disk and proves a value from one
    resource's `Get()` reaches another resource's properties through
    `$((using 'Type/Name').Property)` - the documented syntax, which only an end-to-end run
    can validate because the accessor is reached through `ExpandString`. Both arms of the
    notify gate (no declaration, and a declaration naming someone else) are asserted to fail
    only the reading resource, not the run.
  - `Conditions.Integration.tests.ps1` (tag `HostedIntegration`) covers `preCondition` and
    `postCondition` as they are actually authored - in a configuration file on disk. It proves
    a `preCondition` reading `variables()` skips its resource without ever reaching the engine
    while the rest of the file runs; that an unsafe predicate and the postCondition-only
    `result()` accessor each fail only their own resource; that a `postCondition` reading
    `result()` fails a resource the engine itself reported in the desired state, and passes
    when its assertion holds; and that `stopProcessing()` skips everything after it in the
    real `Sort-DependsOn` order without leaking into the next run. The unit suites cover these
    semantics with the configuration file and the parser mocked away, so none of them proves a
    condition authored in a file reaches the predicate that decides its resource.
- New `Integration Hosted Agent` workflow running the `HostedIntegration` suites on
  `ubuntu-latest`, added to the release gates in `Release.yml`; a WinRM step added to
  `DscV2-SelfHosted.yml`. `tests.ps1` excludes both new tags so the unit gate stays hermetic.

### Changed

- **The release workflow called a task that does not exist.**
  `.github/workflows/Release.yml` ran `./build.ps1 -Tasks Build_Wiki_Content,
  Publish_GitHub_Wiki_Content`, but nothing in this repository provides
  `Publish_GitHub_Wiki_Content` — it is a `DscResource.DocGenerator` task, and that module is
  not a dependency. `Sampler.GitHubTasks`, which `build.yaml` credited for it, exports only
  `Publish_release_to_GitHub` and `Create_ChangeLog_GitHub_PR`. The step was
  `continue-on-error: true`, so every release since v1.0.0 reported a green check over an
  `exit code 1` and published no wiki at all.

  Publishing is now `Publish_Wiki_Content`, a local task in `.build/wiki.build.ps1`: it clones
  `<owner>/<repo>.wiki.git` (owner and repository read from the checkout's `origin`, so a fork
  publishes to its own wiki), mirrors `output/WikiContent` into it, commits and pushes. It adds
  no new module dependency. The token is passed through git's `http.<host>.extraheader` rather
  than embedded in the remote URL, so it cannot reach `.git/config` or a git error message.

  `continue-on-error` is gone with it. The task itself never throws — no token, wiki not yet
  initialised, nothing to publish, push rejected are all reported to `$GITHUB_STEP_SUMMARY` and
  exit clean — so a wiki problem still cannot fail a release whose Gallery package is already
  published, but it can no longer be invisible.

- **The wiki is published on full releases only.** The publish step is gated on
  `IsPrerelease == 'false'`, the same gate the changelog roll-over already used, so a preview
  tag ships to the Gallery without moving the wiki and the published wiki always describes the
  latest released version. `Build_Wiki_Content` is no longer chained into `build.yaml`'s `build`
  workflow — it runs at release time, next to the publish it feeds. Wiki drift still fails a
  pull request: `.github/workflows/Wiki.yml` runs `scripts/Build-WikiContent.ps1` directly on
  every PR and throws on a page missing from `.pageorder`, a `.pageorder` entry with no page, or
  an exported command with no `.SYNOPSIS`.

- A dead `Generate_Conceptual_Help:` block has been removed from `build.yaml`'s `GitHubConfig:`.
  It configured a `DscResource.DocGenerator` task, was nested under the wrong top-level key, and
  nothing read it.

- `ModuleVersion` in `source/Dsc.PipelineRunner.psd1` bumped to `1.1.0`, matching the
  `PipelineRunnerVersion: 1.1.0` the shipped `Example Configuration/Datum.yml` declares.
  The value stays inside the `1.0`-`1.9` DSC resource module range enforced by
  `source/Public/VersionConfiguration.ps1`, so existing configurations are unaffected.
  A tagged release still overrides this value from the tag at build time.

### Documentation

- `WikiSource/Function-Language.md` now documents the full accessor set grouped by category,
  with examples for each of the new string, collection, arithmetic and run-context accessors,
  the `using()`-in-a-`preCondition` rules, why `secret()` is deliberately absent, and the
  `$(nodeName)` property spelling — property expansion does not go through the condition
  normalizer, so a property uses the bare form while a condition uses `nodeName()`. `README.md`,
  `WikiSource/Resource-Properties.md` and `docs/notify-and-using.md` were reconciled with the
  extended allow-list.

- `Assert-SafeConditionExpression`'s comment-based help showed the accessors being called with
  the comma-in-parens form (`equals(variables('Env'), 'Prod')`), which is exactly the form the
  README warns against: the accessors are ordinary PowerShell commands, so that syntax binds a
  single array argument and mis-binds silently. Both examples now use the space-separated form
  the shipped `Example Configuration` uses. Help text only; the validator is unchanged.
- `README.md`: the execution walkthrough now describes the two-pass property resolution
  (parameter tokens first, then variable interpolation and calculated properties) and refers
  to the selected `Engine` action rather than naming `Invoke-DscResource` as the only path. A
  new **Configuration source security** section covers the enforced clone transport, revision
  pinning, credential handling and temporary-directory lifecycle, and the circular-reference
  rule is described accurately: shared dependencies and diamonds are allowed, only genuine
  cycles are rejected. The parameter-token section now states where parameter values come
  from — a `defaultValue` in the configuration's own `parameters` section, with no
  invocation-time override — and that a declaration carrying no `defaultValue` is ignored,
  so referencing it fails as an undeclared name does.
- `SECURITY.md` and `docs/trust-model.md`: plaintext `http://` interception is no longer
  listed as an open risk to mitigate operationally — it is refused. Both pages gained a
  "what the runner enforces" section covering transport, revision pinning, `HEAD` logging,
  credential handling and owner-only temporary directories, while keeping the point that
  none of it makes an untrusted configuration safe to run.
- `docs/DECOUPLING_PLAN.md`: marked as in progress rather than proposed, with the resolved
  rows of the coupling snapshot annotated and the acceptance criteria that have shipped
  ticked off against what is actually in the repository.

### Breaking Changes — Public Parameter Contract and Parameter Resolution

The next release should be a **major** version bump. The release workflow takes the version
from the git tag, so tag accordingly.

#### `Invoke-DscPipelineRunner`

| Before | After |
|---|---|
| `-exportConfigDir` | `-ExportConfigDir` (no alias; update existing pipelines) |
| `-AuthenticationType 'ManagedIdentity'\|'PAT'` | Removed. Supplying `-PATToken` selects the PAT parameter set; omitting it uses managed identity. |
| `-Mode` mandatory | Optional, defaulting to `Test` |
| `-JITToken` mandatory in the managed-identity path | Optional in both parameter sets |
| `-PATToken` validated as `^[a-zA-Z0-9]{52}$` | Validated as `^[A-Za-z0-9]{20,120}$`, which admits the newer 84-character Azure DevOps tokens |

#### `parameters('Name')`

An undefined parameter now throws a terminating error naming the parameter, where it
previously returned `$null` silently. A configuration that relied on the silent `$null` -
so that the missing value landed in a resource property and the run applied the wrong
configuration - must declare the parameter or stop referencing it.

This now covers a parameter *declared without a `defaultValue`* as well. Such a declaration
used to be added to the parameter table with a `$null` value, which made the presence check
succeed and the reference resolve silently; it is now skipped with a warning, so referencing
it fails like any undeclared name. Give the parameter a `defaultValue` - an empty string is
a legitimate one - or stop referencing it.

### Breaking Changes — Module Renamed to `Dsc.PipelineRunner`

The module has been renamed from `AZDO-DSC-LCM` to `Dsc.PipelineRunner` to better reflect its purpose as a platform-agnostic DSC pipeline runner that works with GitHub Actions, GitLab CI, Jenkins, Azure DevOps, and any other CI/CD environment.

#### What Changed

| Before | After |
|---|---|
| Module name: `azdo-dsc-lcm` | Module name: `Dsc.PipelineRunner` |
| Manifest: `source/azdo-dsc-lcm.psd1` | Manifest: `source/Dsc.PipelineRunner.psd1` |
| Root module: `azdo-dsc-lcm.psm1` | Root module: `Dsc.PipelineRunner.psm1` |
| Command: `Invoke-AZDoLCM` | Command: `Invoke-DscPipelineRunner` |
| Command: `Resolve-AzDoDatumProject` | Command: `Resolve-DscDatumProject` |
| Rules directory: `LCM Rules\` | Rules directory: `Pipeline Rules\` |
| Config key: `LCMConfigSettings` | Config key: `PipelineRunnerSettings` |
| Config key: `AZDOLCMVersion` | Config key: `PipelineRunnerVersion` |

#### Migration Guide

##### 1. Update `Import-Module`

```powershell
# Before
Import-Module azdo-dsc-lcm

# After
Import-Module Dsc.PipelineRunner
```

##### 2. Update Command Calls

```powershell
# Before
Invoke-AZDoLCM -AzureDevopsOrganizationName "MyOrg" ...

# After
Invoke-DscPipelineRunner -AzureDevopsOrganizationName "MyOrg" ...
```

```powershell
# Before
Resolve-AzDoDatumProject -NodeName $node -AllNodes $allNodes

# After
Resolve-DscDatumProject -NodeName $node -AllNodes $allNodes
```

##### 3. Update `Datum.yml`

```yaml
# Before
LCMConfigSettings:
  ConfigurationVersion: 0.1
  AZDOLCMVersion: 0.1
  DSCResourceVersion: 2.0

# After
PipelineRunnerSettings:
  ConfigurationVersion: 0.1
  PipelineRunnerVersion: 0.1
  DSCResourceVersion: 2.0
```

##### 4. Rename Custom Rules Directory

If you have extended the module with custom rules, rename your local copy of `LCM Rules\` to `Pipeline Rules\`. The subdirectory structure (`Custom\`, `Format\`, `PreParse\`) remains unchanged.

#### Motivation

- **Decoupling**: The `AZDO` prefix falsely implied an exclusive dependency on Azure DevOps. The module works with any CI/CD platform.
- **Architectural accuracy**: `LCM` referred to the deprecated Windows DSC Local Configuration Manager (v2). This tool is an external orchestrator aligned with DSC v3's CLI-driven model, making `Runner` the technically correct term.
- **Ecosystem alignment**: The `Dsc.` prefix follows modern community conventions (e.g., `Dsc.ResourceKit`), improving discoverability in the PowerShell Gallery.
