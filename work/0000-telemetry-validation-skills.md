# Work item: 0000-telemetry-validation-skills

**Branch:** wi/0000-telemetry-validation-skills
**Issue:** none (see A1). Replace `0000` with the issue number when an approver creates the issue.
**Status:** Complete; pushed; draft PR open (approver override, see Progress 2026-12-15 10:27)
**Current task:** none
**Blocked on:** human (issue number, review, decision on the 4 product bugs)
**Budget:** round trips n/a (overnight run), verify rounds 0/5 (no verifier run; see A24)

## Summary

**Deliverable.** A reusable skill, `.github/skills/validate-telemetry/`, that any agent can run at any
time to validate the SDK telemetry end to end with a mechanical pass/fail, and a CI design note,
`docs/agents/notes/validation-skills-ci.md`.

**Scenarios built** (all three, on all requested frameworks, against this branch at `8f3bf7bd`):

| Scenario | Host package | What it exercises | Frameworks run |
|---|---|---|---|
| console | `Microsoft.ApplicationInsights` | `TelemetryConfiguration.CreateDefault()`, `TelemetryClient`, `StartOperation<RequestTelemetry>`, `TrackRequest`, `TrackDependency`, `TrackEvent`, `TrackTrace`, `TrackException`, outgoing `HttpClient` | net8.0, net10.0, net11.0, net462 |
| aspnetcore | `Microsoft.ApplicationInsights.AspNetCore` | auto-collected incoming requests (200 and 500), outgoing `HttpClient`, `ILogger` trace with a structured property, unhandled exception, `TelemetryClient.TrackEvent` | net8.0, net10.0, net11.0 |
| workerservice | `Microsoft.ApplicationInsights.WorkerService` | background loop (3 iterations) in `StartOperation<RequestTelemetry>`, outgoing `HttpClient`, `ILogger` traces, `ILogger.LogError` with an exception | net8.0, net10.0, net11.0 |

**Run results** (`run.ps1` exit code; rows from `check.ps1`; one framework at a time):

| Scenario | Framework | Exit | Passed | Failed | Skipped | Envelopes | Failing rules (bug ids below) |
|---|---|---|---|---|---|---|---|
| console | net8.0 | 1 | 152 | 11 | 2 | 16 | B1 (10 rows), B2 (1 row) |
| console | net10.0 | 1 | 152 | 11 | 2 | 16 | B1, B2 |
| console | net11.0 | 1 | 103 | 7 | 2 | 13 | B1 (4 rows), B4 (Event, Message, Exception missing: 3 count rows) |
| console | net462 | 1 | 152 | 11 | 2 | 16 | B1, B2 |
| aspnetcore | net8.0 | 1 | 137 | 9 | 3 | 50 | B1 (8 rows), B3 (1 row) |
| aspnetcore | net10.0 | 1 | 137 | 9 | 3 | 49 | B1, B3 |
| aspnetcore | net11.0 | 1 | 89 | 6 | 3 | 27 | B1 (2 rows), B3 (1 row), B4 (Message, Event, Exception missing: 3 count rows) |
| workerservice | net8.0 | 1 | 198 | 17 | 6 | 38 | B1 (14 rows), B3 (3 rows) |
| workerservice | net10.0 | 1 | 198 | 17 | 6 | 37 | B1, B3 |
| workerservice | net11.0 | 1 | 132 | 11 | 6 | 21 | B1 (6 rows), B3 (3 rows), B4 (Message, Exception missing: 2 count rows) |
| console (released 3.2.0, `-SdkSource package`) | net8.0 | 1 | 152 | 11 | 2 | 16 | B1, B2 (same as this branch: no regression since 3.2.0) |

Every failed row is a product gap (B1 to B4). No run had an environment or infrastructure failure
(exit 2). Proof: when a temporary copy of the manifests and contracts drops only the rules of B1, B2,
and B3, `check.ps1` exits 0 on the net8.0 capture of each scenario (148, 132, and 192 rows passed).
That copy was deleted. It is not committed.

**Product bugs found** (contracts not loosened; evidence in *Learnings*):

| Id | Bug | Scope | Suspected related issue |
|---|---|---|---|
| B1 | Child items (dependency, trace, event, exception) have no `ai.operation.name` tag. 2.x copied the operation name to every item in the operation (`OperationCorrelationTelemetryInitializer`). | all scenarios, all frameworks, also released 3.2.0 | #3277 (filed 2026-12-15) |
| B2 | `ExceptionTelemetry.ProblemId` that the app sets is lost; the envelope has the exporter-computed value. | console (`TrackException(ExceptionTelemetry)`) | #3278 (filed 2026-12-15); related #3167 |
| B3 | AspNetCore and WorkerService redact the query string of outgoing HTTP dependency URLs (`?order=Redacted` on net8.0, `?*` on net10.0 and net11.0), although the shim intends to turn redaction off. The shim sets config keys `HTTPCLIENT_DISABLE_URL_QUERY_REDACTION` and `ASPNETCORE_DISABLE_URL_QUERY_REDACTION`; OpenTelemetry.Instrumentation.Http and .AspNetCore 1.19.0 read `OTEL_DOTNET_EXPERIMENTAL_HTTPCLIENT_DISABLE_URL_QUERY_REDACTION` and `OTEL_DOTNET_EXPERIMENTAL_ASPNETCORE_DISABLE_URL_QUERY_REDACTION`. On .NET 9+ the runtime `System.Net.Http` also redacts (`?*`). | aspnetcore, workerservice, all frameworks | #3279 (filed 2026-12-15) |
| B4 | On .NET 11, every log record written inside an Activity is dropped: `ILogger` traces and exceptions, and `TelemetryClient.TrackTrace`, `TrackEvent`, `TrackException`. Logs outside an Activity (`Microsoft.Hosting.Lifetime`) arrive. With `EnableTraceBasedLogsSampler = false` (in a VARIATION block) the net11.0 console capture is the same as net8.0. | all scenarios, net11.0 only | #3272 (same symptom; this localizes the cause) |

**Coverage** (scenario × type × field). `covered` = the rule passes on net8.0 and net10.0 (and net462
for console). `failing` = the rule fails because of the bug named. `not yet` = no rule or no item in
this scenario. `n/a` = not possible in 3.x. On net11.0, all Message, Exception, and Event fields of all
scenarios fail (B4).

| Type | Field | console | aspnetcore | workerservice |
|---|---|---|---|---|
| Request | name | covered | covered | covered |
| Request | id | covered | covered | covered |
| Request | duration | covered (exact value) | covered | covered |
| Request | success | covered | covered (true and false) | covered |
| Request | responseCode | covered (200, 201) | covered (200, 500, 202) | covered (present) |
| Request | url | covered | covered | not yet (StartOperation sets no URL) |
| Request | custom properties | covered | covered (Activity tag) | covered |
| Request | custom measurements | n/a on the item (no `Metrics` dictionary in 3.x; values go to metric telemetry, see the last rows) | n/a | n/a |
| Dependency | name, id, duration, success, resultCode, type, target | covered | covered | covered |
| Dependency | data | covered | failing (B3) | failing (B3) |
| Dependency | custom properties | covered | not yet | not yet |
| Dependency | custom measurements | n/a on the item | n/a on the item | n/a on the item |
| Trace (Message) | message | covered | covered | covered |
| Trace (Message) | severityLevel | covered (Warning) | covered (Warning) | covered (Warning) |
| Trace (Message) | custom properties | covered | covered (structured `OrderId`) | covered (structured `Iteration`) |
| Exception | typeName, message, stack | covered | covered | covered |
| Exception | severityLevel | covered (Error) | covered (Error) | covered (Error) |
| Exception | problemId | failing (B2: explicit value lost) | covered (present) | covered (present) |
| Exception | custom properties | covered | not yet | covered |
| Event | name | covered | covered | not yet (no event) |
| Event | custom properties | covered | covered | not yet |
| All types | ai.operation.id | covered | covered | covered |
| All types | ai.operation.parentId and correlation (child of its request or StartOperation) | covered | covered | covered |
| All types | ai.operation.name | Request covered; children failing (B1) | Request covered; children failing (B1) | Request covered; children failing (B1) |
| All types | ai.cloud.role, ai.cloud.roleInstance | covered (present) | covered (present) | covered (present) |
| All types | ai.internal.sdkVersion | covered (`sha` label) | covered (`shc` label) | covered (`shw` label) |
| Metric (`MetricTelemetry`: `TrackMetric`, `GetMetric().TrackValue`) | name, value, namespace, custom properties | not yet | not yet | not yet |
| Availability, PageView | all | not yet | not yet | not yet |

**Deliberate-mismatch proof** (net8.0; each plant is in a VARIATION block of a new run copy; the
templates in the repository never changed):

| Scenario | Planted line (VARIATION block) | Baseline failed rows | With plant | New failed rows | Exit |
|---|---|---|---|---|---|
| console | `operation.Telemetry.Properties["validate.scenario"] = "planted-mismatch";` (`inside-operation`) | 11 | 12 | `process-order` `data/baseData/properties/validate.scenario`: expected `console`, actual `planted-mismatch` | 1 |
| aspnetcore | `Activity.Current?.SetTag("validate.scenario", "planted-mismatch");` (`inside-request`) | 9 | 10 | `orders-request`, same field: expected `aspnetcore`, actual `planted-mismatch` | 1 |
| workerservice | `operation.Telemetry.Properties["validate.scenario"] = "planted-mismatch";` (`inside-operation`) | 17 | 20 | `batch-request`, same field, on all 3 requests: expected `workerservice` | 1 |
| console (rule guard) | a fixed line changed (`SeverityLevel.Warning` to `SeverityLevel.Error`) outside a VARIATION block | n/a | n/a | `run.ps1`: "changed outside a VARIATION block: Program.cs" | 2 |

Removal: the plants existed only in the run folders, which are deleted. `git status` shows no template
change. The baseline runs in the run-results table are the state after removal.

**Next scenarios to add** (in order of value):

1. Classic ASP.NET (`WEB/`, net462): requests, dependencies, `TelemetryClient`, and the web processors
   that #3223 fixed.
2. AvailabilityTelemetry (`TrackAvailability`) with correlation: reproduces #3166.
3. Two `TelemetryClient` instances with `StartOperation` (cross-talk): reproduces #3165.
4. Metric envelopes: `TrackMetric`, `GetMetric().TrackValue`, and standard metrics, with
   `contracts/Metric.yml`.
5. `TelemetryClient.Context` (cloud role, user, session, global properties) on every type.
6. Failed dependencies (`/echo/status/500`, connection refused) and an incoming W3C `traceparent`.
7. NLog target (`LOGGING/`).

## Assumptions

Each decision that I made without the human (the overnight instruction says: do not ask).

- **A1. Work item id `0000-telemetry-validation-skills`.** `docs/design.md` wants `<N>-<short-name>`,
  where `<N>` is a GitHub issue. No issue exists, agents do not create issues (guardrail 14), and the
  instruction forbids GitHub actions. I used `0000` as a placeholder for the branch, the worktree, and
  this record. Rename when an approver creates the issue.
- **A2. Base commit.** The worktree is on `origin/main` (`8f3bf7bd`), not on the branch of the main
  checkout (`rajrang/syncResourcesAzure`). Reason: `origin/main` has the agent governance and is the
  current SDK. "Commit locally on this branch" = commit on `wi/0000-telemetry-validation-skills`.
- **A3. Governance paths (guardrails 13 and 18).** `.github/skills/**` is governance, and
  `docs/agents/**` is on the `never_touch` list. The human named both paths in the overnight
  instruction and said not to ask, so I used the instruction as the approver override for these two
  new paths only. I changed no existing governance file. Override record: guardrail 13; action: create
  `.github/skills/validate-telemetry/**` and `docs/agents/notes/validation-skills-ci.md`; approver: Raj
  (overnight instruction); date: 2026-12-14. An approver must confirm this at review.
- **A4. Contract file names** are the envelope `name` values (`Request`, `RemoteDependency`,
  `Message`, `Exception`, `Event`) plus `common.yml`, so that `check.ps1` finds the contract of an
  envelope without a mapping table. Each file names its 2.x type (dependency, trace) in a comment.
- **A5. Rule set.** The requested rules (present, equals, pattern, parent of) plus `absent`, an
  `optional` flag, and `anyOf` for `present` (the exception stack can be parsed frames or a raw
  stack). The "parent of" rule has the name `parent`.
- **A6. Contracts are type-wide; manifests are item-specific.** A contract applies to every item that
  an expectation selects. Items that no expectation selects are not checked, except through
  `forbidUnmatched`. Reason: hosts write unparented startup logs, which is correct behavior.
- **A7. Custom measurements on an item** are not checked. In 3.x, `RequestTelemetry`,
  `DependencyTelemetry`, `EventTelemetry`, and `ExceptionTelemetry` have no `Metrics` dictionary
  (public API; my first template used it and did not compile), and `TrackEvent`,
  `TrackAvailability`, and `TrackException` have no `metrics` parameter (`BreakingChanges.md`).
  Metric telemetry itself still exists in 3.x (`MetricTelemetry`, `TrackMetric`, `GetMetric`), and
  `BreakingChanges.md` recommends `TrackMetric()` for these values. No scenario covers metric
  telemetry yet (Coverage: `not yet`). Corrected on 2026-12-15 after review: the first text said
  "3.x removed `Metrics` from the item types", which could be read as "metric telemetry is gone".
- **A8. Exception `problemId`.** The type contract requires `present`. The console manifest also
  requires the exact value that the app sets, because 2.x sent it unchanged. That rule fails (B2).
- **A9. Correlation rule on Event** is in the manifests only, not in `Event.yml`, because `TrackEvent`
  outside an operation is valid. The request listed dependency, trace, and exception for the
  type-wide rule.
- **A10. `ai.operation.name` on every type** is in `common.yml` as requested, and the manifests also
  require the exact operation name (2.x parity). So each B1 gap shows as 2 rows. I kept both rules:
  the first states the type contract, the second states the expected value.
- **A11. Envelope `ver`.** I removed a top-level `ver` rule that I had added myself: the exporter does
  not send it, and the request did not ask for it. This does not loosen a requested rule.
- **A12. SDK under test.** Default `-SdkSource repo`: a `ProjectReference` to the source of this
  branch. A local `pack` gives version 3.2.0, the same as the released package, and the NuGet cache
  would then serve the wrong bits. `-SdkSource package -SdkVersion x.y.z` uses a released package
  (verified with 3.2.0). Third-party packages are pinned with exact versions (`[x.y.z]`).
- **A13. Run folder outside the repository** (temp folder), so that the repository
  `Directory.Build.props` and `Directory.Packages.props` (central package management) do not apply.
  No test project, solution file, `Directory.Packages.props`, workflow, or pipeline file changed.
- **A14. NuGet audit off for the sample restore** (`-p:NuGetAudit=false`). On 2026-12-14 the restore of
  `BASE/src/Microsoft.ApplicationInsights` fails on `main` with NU1903 (warning as error) for the
  transitive `System.Text.Json` 10.0.10 (GHSA-jhxf-6qff-p2jg, GHSA-mr7c-36pq-2g89). This also breaks
  the `restore` step of the fast gate. The skill validates telemetry, not the supply chain. See Open.
- **A15. Package source.** Local runs use the internal mirror of `docs/design.md` through
  `-NuGetSource`. The skill does not hardcode it: it reads `-NuGetSource` or
  `VALIDATE_TELEMETRY_NUGET_SOURCE`, so that CI on hosted runners can use nuget.org.
- **A16. Mock technology.** PowerShell 7 with `System.Net.HttpListener` (part of .NET), so that the
  mock needs no project, no package, and no build. `HttpListener` on `http://localhost:<port>/` needs
  no administrator rights (verified).
- **A17. `check.ps1` in PowerShell** with a strict YAML-subset loader (`lib/yaml.ps1`), because
  PowerShell has no built-in YAML parser and a module would be a new dependency. The loader stops on
  unsupported YAML; it does not guess. JSON is read with `System.Text.Json`, so values compare as the
  exporter wrote them (no date conversion).
- **A18. Determinism settings** in every template and in `run.ps1`: sampling ratio 1.0, Live Metrics
  off, a new instrumentation key per run (isolates offline storage of earlier runs), Statsbeat off
  (`APPLICATIONINSIGHTS_STATSBEAT_DISABLED`), and `LiveEndpoint` set to the mock. No traffic leaves
  `localhost`.
- **A19. Console HTTP instrumentation.** The console template adds `OpenTelemetry.Instrumentation.Http`
  1.19.0 with `AddHttpClientInstrumentation()`, because by design the base package does not collect
  outgoing HTTP (documented in `skills/applicationinsights-setup/references/http-instrumentation.md`).
- **A20. aspnetcore unhandled exception count** is `minCount: 1`, because more than one component can
  report it. The runs showed exactly 1.
- **A21. Message is not in `forbidUnmatched`** for aspnetcore and workerservice: with no `Logging`
  section in the configuration, the host exports Information logs (25 and 19 items). That follows the
  host configuration (the integration test app sets `Default: Warning`). I did not treat it as a bug.
- **A22. Exit code 2 = no verdict** in `run.ps1` (build failure, crash, timeout, template change
  outside a VARIATION block). `check.ps1` exits only 0 or 1, as requested. A gate fails on any
  non-zero code.
- **A23. Mismatch plants** went into VARIATION blocks of run copies (the documented way to explore),
  not into the committed templates, so "remove" needs no revert.
- **A24. No verifiers.** I did not run the Correctness and Compat verifiers: the change adds no
  product code, and the instruction asked for a local commit only.

## Definition

**Question.** Can any agent validate the SDK telemetry end to end, at any time, with a pass/fail that
does not depend on model judgment?

**Deliverable.** `.github/skills/validate-telemetry/` (SKILL.md, templates with manifests,
mock-ingestion, contracts, `check.ps1`, `run.ps1`) and `docs/agents/notes/validation-skills-ci.md`.

**Design.** create, exercise, collect, validate, report, clean up (see SKILL.md). The AI builds and
explores; only `check.ps1` decides.

## Progress

- 2026-12-14 21:55: Created worktree `wi/0000-telemetry-validation-skills` from `origin/main`
  (`8f3bf7bd`). Read governance, design, and the repo profile.
- 22:00: mock-ingestion written and smoke-tested (gzip batch, echo, shutdown).
- 22:02: Console spike: the exporter accepts an `http://localhost` ingestion endpoint; 16 envelopes.
  Found the NU1903 restore failure (A14) and that the item types have no `Metrics` dictionary (A7).
- 22:05: `check.ps1`, contracts, console manifest, `run.ps1`. Console net8.0 end to end: exit 1 (B1, B2).
- 22:08: Console net10.0, net11.0, net462. net11.0 lost all log-based items (B4).
- 22:10: B4 probe through a VARIATION block: logger enabled;
  `Microsoft.Extensions.Logging.Abstractions` 11.0.0.0 on net11.0.
- 22:11: aspnetcore template and manifest; net8.0: exit 1 (B1, B3). Root cause of B3 found in the
  binaries.
- 22:12: aspnetcore net10.0 and net11.0. net11.0: only logs outside an Activity arrive.
- 22:13: B4 confirmed: `EnableTraceBasedLogsSampler = false` restores all logs on net11.0.
- 22:13: workerservice template and manifest; net8.0, net10.0, net11.0.
- 22:14: Deliberate mismatches (3 scenarios) and the rule guard (exit 2).
- 22:15: Released 3.2.0 in package mode: same result as this branch. Bad-input tests of `check.ps1`
  (missing file, bad indentation, empty capture: exit 1).
- 22:16: SKILL.md, CI note, this record. Temporary run folders deleted. Local commit.
- 2026-12-15 10:25: Review correction (Raj): 3.x still has `MetricTelemetry`. Changed the wording of
  A7, the coverage rows, SKILL.md *Known gaps*, and the contract comments: only the per-item
  `Metrics` dictionary is gone; metric telemetry is a `not yet` gap, not "removed". No rule changed.
- 2026-12-15 10:27: Approver override (guardrail 18), confirmed by Raj in the session: guardrail 14
  (draft PR with no linked issue; branch keeps the `0000` placeholder), guardrail 13 (new files in
  `.github/skills/**` and `docs/agents/**`; first push of an escalated path), and first push without a
  verifier run. Action: push `wi/0000-telemetry-validation-skills` and open a draft PR. Date:
  2026-12-15. The PR body has one line for this override. Merge hold (#3267) still applies.
- 2026-12-15 10:55: Exporter check (Azure.Monitor.OpenTelemetry.Exporter 1.10.0 and `main`):
  - B1: the exporter computes `ai.operation.name` only for request spans. For dependency spans and log
    records it reads only the `microsoft.operation_name` override attribute (added for the shim in
    Azure/azure-sdk-for-net#54023). It does not inherit from the parent. So B1 is a shim gap.
  - B2: the exporter always computes `ProblemId` (`TelemetryExceptionData`) and has no override
    attribute. Also, the shim writes metadata into the caller's own `Exception.Data`. Genuine.
- 2026-12-15 10:58: Raj approved the exact title, body, and labels of three issues (guardrail 14).
  Created #3277 (B1), #3278 (B2), #3279 (B3). Raj decided: no issue in Azure/azure-sdk-for-net.

## Learnings

**B1 evidence** (console net8.0, `envelopes.json`): the request has
`"ai.operation.id":"4a39…b1","ai.operation.name":"ProcessOrder"`. Its child dependency has
`"ai.operation.parentId":"f10550812c401fba","ai.operation.id":"4a39…b1"` and no `ai.operation.name`.
The same is true for Event, Message, and Exception, and for the auto-collected children in aspnetcore
(`GET /api/orders/{id}`) and workerservice (`ProcessBatch`). Correlation (operation id and parent id)
is correct everywhere. Portal impact: the Performance view groups dependencies by `operation_Name`,
and failure investigation filters traces by it.

**B2 evidence:** `TrackException(new ExceptionTelemetry(ex) { ProblemId = "validate-telemetry-problem" })`
gives `"problemId":"System.InvalidOperationException at ValidateConsole.Program.Main:404"`. The shim
stores `ProblemId` in `Exception.Data["ProblemId"]` (`TelemetryClient.EnrichExceptionWithMetadata`), and
the exporter does not read it. `TelemetryClient.TrackException` has the comment
`// TODO investigate how problem id, custom message, etc should appear in portal`.

**B3 evidence:** dependency `data` = `http://localhost:61178/echo/aspnetcore?order=Redacted` (net8.0)
and `...?*` (net10.0, net11.0); workerservice is the same. Binary strings:
`OpenTelemetry.Instrumentation.Http.dll` 1.19.0 contains only
`OTEL_DOTNET_EXPERIMENTAL_HTTPCLIENT_DISABLE_URL_QUERY_REDACTION`, and `.AspNetCore.dll` 1.19.0 contains
only `OTEL_DOTNET_EXPERIMENTAL_ASPNETCORE_DISABLE_URL_QUERY_REDACTION`. The shim sets the unprefixed
keys in `NETCORE/src/Microsoft.ApplicationInsights.AspNetCore/Extensions/ApplicationInsightsExtensions.cs`
(lines 185 to 192) and `NETCORE/src/Microsoft.ApplicationInsights.WorkerService/ApplicationInsightsExtensions.cs`
(lines 180 to 187). On .NET 9+, a fix must also turn off the runtime redaction of `System.Net.Http`
(`?*`). The console scenario does not require unredacted URLs (the base package has no such intent),
so its rule checks only the prefix.

**B4 evidence:** net11.0 console: 13 envelopes (no Event, Message, Exception). OpenTelemetry
self-diagnostics show that the logger provider builds and that no `AzureMonitorLogExporter`
transmission occurs. Probe (VARIATION `after-operation`): the `TelemetryClient` logger is
`Logger<TelemetryClient>` and `IsEnabled(Warning)` is true; `Microsoft.Extensions.Logging.Abstractions`
is 11.0.0.0 (shared framework) on net11.0 and 10.0.0.0 on net10.0. aspnetcore net11.0: the 5 Messages
that arrive are all `Microsoft.Hosting.Lifetime` logs with no parent; all logs inside a request are
missing. With `configuration.EnableTraceBasedLogsSampler = false`: 16 envelopes, the same 11 failed
rows as net8.0, and the logs have the correct parent. Suspected cause: on .NET 11 the log record does
not carry the "recorded" trace flag of the current Activity, so the trace-based log filter of the
exporter drops it. This matches the missing traces and request-scoped logs in #3272.

**Other observations (not bugs, not checked):**

- Message, Event, and Exception items carry `CategoryName` (and `OriginalFormat` on exceptions) in
  their custom properties; 2.x did not.
- The console default cloud role is `unknown_service:dotnet` when the app starts as `dotnet app.dll`.
- OpenTelemetry resolves to 1.18.0 in the sample output (through the exporter), and the sdkVersion tag
  says `otel1.18.0`, although `Directory.Packages.props` lists 1.20.1.

**Dead ends and corrections:**

- `RequestTelemetry.Metrics` and the similar properties do not exist in 3.x (A7).
- A first `ver` rule in `common.yml` was my error (A11).
- PowerShell variable names are not case-sensitive: a loop variable `$s` overwrote `$S` in a helper
  command (not in the skill).
- String replacement on CRLF files did not match patterns with a bare line feed; use `\r?\n`.

## Artifacts

- `.github/skills/validate-telemetry/SKILL.md`
- `.github/skills/validate-telemetry/run.ps1`
- `.github/skills/validate-telemetry/check.ps1`
- `.github/skills/validate-telemetry/lib/yaml.ps1`
- `.github/skills/validate-telemetry/mock-ingestion/mock-ingestion.ps1`
- `.github/skills/validate-telemetry/contracts/` (`common`, `Request`, `RemoteDependency`, `Message`,
  `Exception`, `Event`)
- `.github/skills/validate-telemetry/templates/console/` (`ValidateConsole.csproj`, `Program.cs`,
  `scenario.yml`)
- `.github/skills/validate-telemetry/templates/aspnetcore/` (`ValidateAspNetCore.csproj`, `Program.cs`,
  `scenario.yml`)
- `.github/skills/validate-telemetry/templates/workerservice/` (`ValidateWorker.csproj`, `Program.cs`,
  `scenario.yml`)
- `docs/agents/notes/validation-skills-ci.md`
- `work/0000-telemetry-validation-skills.md` (this record)

## Open

- **Issue number** (A1) and approver confirmation of the governance-path override (A3).
- **Issues for B1, B2, B3:** filed as #3277, #3278, #3279 (approved 2026-12-15). Still open: the B4
  evidence for #3272 (an approver decides).
- **NU1903 on `main`** (A14): the `restore` step of the fast gate fails today because of the
  transitive `System.Text.Json` 10.0.10. A dependency update in `Directory.Packages.props` needs an
  approver.
- **Baseline-gating script** for CI (see the CI note), so that a nightly gate fails only on new
  failures until B1 to B4 are fixed.
- **No Linux run.** The scripts use only cross-platform APIs, but I did not run them on Linux.
- **The pass path of `run.ps1`** (delete the run folder) was not exercised, because no real run passes
  today.
- **Next scenarios:** see *Summary*.
