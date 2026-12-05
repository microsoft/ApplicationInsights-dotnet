# Work item: 3112-docs-unit-testing-3x

**Branch:** wi/3112-docs-unit-testing-3x
**Issue:** #3112 (the PR body starts with `Fixes #3112`)
**Status:** Complete

## Definition

**Question.** In 3.x, `ITelemetryChannel` and `TelemetryConfiguration.TelemetryChannel` are removed.
How does a user capture telemetry for inspection in unit tests? (Issue #3112.)

**Deliverable.** A "Unit testing with 3.x" section in `MigrationGuidance.md` that documents the
OpenTelemetry in-memory exporter pattern, and a real test that runs exactly the documented sample.

**Approvals.** An approver (Raj) pre-approved, on 2026-12-04: the Architect selects the design;
create the worktree and record; the first push, if both verifiers pass the same staged revision;
open the PR as a draft; hands-free assumptions.

### Design options

- **O1: H4 subsection under `### TelemetryChannels` in `MigrationGuidance.md`.**
  - Pros: next to the removed-channel text.
  - Cons: deep in the outline, hard to find; unit testing covers all signals, not only channels.
- **O2 (selected): top-level `## Unit testing with 3.x` in `MigrationGuidance.md`; the
  `### TelemetryChannels` sentence links to it.**
  - Pros: shows in the GitHub outline; in the file that 2.x users read; changes one existing line;
    the `#telemetrychannels` anchor that `BreakingChanges.md` uses stays stable.
  - Cons: one more H2 section, a little away from the channel text (the link fixes this).
- **O3: new `docs/unit-testing.md`.**
  - Pros: standalone topic, also for new 3.x users.
  - Cons: a new file and more links to maintain; not the location the human suggested.

**Reason for O2:** easiest to find, smallest change.

**Test placement:** a new file, `UnitTestingWithInMemoryExporterTests.cs`, in
`BASE/Test/Microsoft.ApplicationInsights.Test/Microsoft.ApplicationInsights.Tests/` (unit test
project). Not a new method in `TelemetryClientTest.cs`, because that class uses a shared constructor
fixture. The test owns its full setup, so its body is the same as the doc code block.

### Design facts (from the Architect)

1. All sample APIs are in `PublicAPI.Shipped.txt`. The test project already references
   `OpenTelemetry.Exporter.InMemory`. No package, public API, or target framework change.
2. `TelemetryConfiguration.CreateDefault()` returns a process-wide instance that builds once. The
   sample uses `new TelemetryConfiguration()`.
3. `DisableTelemetry = true` sets `OTEL_SDK_DISABLED` for the process and stops the in-memory
   exporters too. The doc warns about it.
4. The default sampling is rate-limited. The sample sets `SamplingRatio = 1.0f`.
5. The Azure Monitor exporter is always added. The sample sets `DisableOfflineStorage = true` and
   `EnableLiveMetrics = false`.
6. All configurations use the same `ActivitySource` and `Meter` name. Requests, dependencies, and
   metrics can leak between parallel tests. Logs do not.
7. `TrackTrace`, `TrackEvent`, `TrackException` go to `LogRecord`. `TrackRequest` goes to an
   `Activity` (kind Server). `TrackDependency` (HTTP) goes to an `Activity` (kind Client).
   `TrackMetric` goes to the metrics pipeline.

### Exact locations

- Doc: `MigrationGuidance.md`, new `## Unit testing with 3.x` after `## Metric Name and Namespace
  Conventions` and before `## Appendix`. Anchor `#unit-testing-with-3x`.
- Doc pointer: `### TelemetryChannels` sentence links to `#unit-testing-with-3x`.
- Test: `BASE/Test/Microsoft.ApplicationInsights.Test/Microsoft.ApplicationInsights.Tests/UnitTestingWithInMemoryExporterTests.cs`,
  `[Collection(nameof(StartOperationExportTests))]` (changed from `"TelemetryClientTests"`, see F2), one `[Fact]`
  `InMemoryExportersCaptureTelemetryClientTelemetry`, with a comment that points to the doc.
- `CHANGELOG.md`: one line at the end of `## Unreleased`, prefix "Docs #3112:".

### Slices

- **S1:** the doc section, the pointer edit, the test file, and the CHANGELOG line. One PR.

### Tasks

- [x] **T1 (S1):** Add the test file. Run it on `net10.0` and `net462`.
- [x] **T2 (S1):** Add the doc section with a code block that is the same as the T1 body. Change
  the `### TelemetryChannels` pointer.
- [x] **T3 (S1):** Add the `CHANGELOG.md` line.
- [x] **T4 (S1):** Coder runs the fast gate. Correctness verifier runs the full gate and compares the
  doc block with the test body line by line.

The assistant gives T1 to T3 to the Coder as one task, because the test guards the doc and the doc
must copy the test body. T4 is the gate of that task.

### Risks

- **R1:** The doc and the test can drift apart. No automated check (meta-design forbids source-scan
  tests). Mitigation: comments in both point to each other; the verifier compares them.
- **R2:** Parallel tests interfere (shared source names, `OTEL_SDK_DISABLED`). Mitigation:
  `[Collection("TelemetryClientTests")]`, unique names, `Assert.Contains`.
- **R3:** The Azure Monitor exporter can try a network export on `Flush()` with the dummy key. The
  existing `TelemetryClientTest` has the same behavior.
- **R4:** The doc names exporter mapping details (`microsoft.custom_event.name`). A mapping change
  fails the test, and the doc must change too.
- **R5:** `new TelemetryConfiguration()` has `[EditorBrowsable(Never)]`. It is shipped API.
- **R6:** Merge hold (guardrail 15, #3267).

### Assumptions

- **A1:** `MigrationGuidance.md` is the correct home.
- **A2:** An xUnit sample is acceptable; the doc says the pattern works with any test framework.
- **A3:** Documenting `new TelemetryConfiguration()` for tests is acceptable (non-blocking; tell the
  human at PR time).
- **A4:** A CHANGELOG line is expected (dotnet instructions, repo profile, PR template).
- **A5:** `Fixes #3112` closes an issue that has `keep-open` when the PR merges. Tell the human at
  PR time.
- **A6:** The ASP.NET Core and Worker Service pointer is one sentence that links to the existing
  `TelemetrySinks` code. No new untested code.
- **A7 (assistant):** The worktree and branch existed before this session, clean at `origin/main`
  `904094a2`, with no record. The assistant resumed them under the human's pre-approval and did
  not create a second copy.
- **A8 (assistant):** The .NET 11 SDK was missing (preflight gate 5). With the human's approval, the
  assistant installed SDK 11.0.100 and runtimes 8, 9, 10 (and ASP.NET Core runtimes) user-scoped in
  `~/.dotnet`. No `global.json` or `.gitignore` change. Each command puts `~/.dotnet` first on
  `PATH` and sets `DOTNET_ROOT`.

### Deferrals

- **D1:** A tested sample for ASP.NET Core and Worker Service.
- **D2:** A test mode with no network (a product and public API decision).
- **D3:** Links from `skills/applicationinsights-setup/references/` to the new section.
- **D4:** Unit-testing guidance for NLog and the Web package.
- **D5:** An automated doc-to-test sync check (needs a new tool or dependency).

## Progress

- 2026-12-04: Preflight passed (gate 5 after the local SDK install). Architect design O2 recorded.
  Round trips: 1 (Architect).
- 2026-12-04: Coder did T1 to T3 (round trip 2). Test passes on net10.0 and net462. Fast gate
  `test:quick` passed.
- 2026-12-04: Correctness verifier round 1 (round trip 3): FAIL at `31aba077`. Findings F1 to F4
  (see Learnings). Architect ruling (round trip 4): F2 and F4 agree, F3 not blocking, F1 evidence
  only. Coder fixed F2, F3, F4 (round trip 5).
- 2026-12-04: Correctness verifier round 2 (round trip 6): FAIL at `6504a14f`. F1, F2, F4 resolved.
  F1 A/B evidence (BASE, net462, 10 runs each): #3266 failed 10/10 with the new test and 9/10
  without it, so no clear increase; exemption applies. F3 still blocking: the verifier does not
  accept the assistant and Architect view. A failing verifier blocks, so the assistant applied the
  verifier's fix instead of escalating: the sample reads `APPLICATIONINSIGHTS_CONNECTION_STRING`; the
  test sets a synthetic value in its constructor and restores it in `Dispose` (the collection runs
  alone). Coder fix (round trip 7). Fast gate passed.
- 2026-12-04: Revision `fc9c7f4e`. Compat verifier (round trip 9): **PASS**. Correctness verifier
  (round trip 8): **FAIL**, full gate otherwise green (net8.0 406/406, net9.0 406/406, net10.0
  379/379, net462 439/440 with only #3266, net11.0 report-only 8 known + #3266). Findings:
  (G1) the test fixture still has a literal connection string; build it at runtime from
  `Guid.Empty`. (G2) building the configuration sets `OTEL_SDK_DISABLED=false` for the process;
  the fixture restores only `APPLICATIONINSIGHTS_CONNECTION_STRING`; save and restore both.
  Stop conditions met: the verifiers disagree, and the next fix cycle passes the 10-round-trip
  limit. Escalated to the human.
- 2026-12-04: Raj (approver) approved 3 more round trips (10 to 12): Coder fixes G1 and G2, both
  verifiers re-run on the same revision, then commit, push, and draft PR if both pass.
- 2026-12-04: Coder fixed G1 (placeholder built from `Guid.Empty` at runtime) and G2 (fixture
  saves and restores both `APPLICATIONINSIGHTS_CONNECTION_STRING` and `OTEL_SDK_DISABLED`)
  (round trip 10). Fast gate passed.
- 2026-12-04: Revision `904094a2+8f91d3ea1698a5a75840862e36a4a990249565ad`. Correctness verifier
  (round trip 11): **PASS**. Full gate: net8.0 406/406, net9.0 406/406, net10.0 379/379, net462
  439/440 (only #3266, exempt), net11.0 report-only 371/379 (8 known integration failures).
  Compat verifier (round trip 12): **PASS**. The assistant rechecked the fingerprint, then committed.
- 2026-12-04: The post-verification Architect design review (loop step 2.3) was not run. It would
  be round trip 13, and the approver approved round trips 10 to 12 only, for the sequence fix,
  verify, commit, push, and draft PR. The Architect ruled on the findings in round trip 4.
  Reported to the human.

## Learnings

- **Environment (A9).** This machine cannot reach `api.nuget.org` (TLS handshake failure
  `SEC_E_ILLEGAL_MESSAGE`). The documented `restore` fails with NU1301 on
  `NETCORE/test/IntegrationTests.Tests`, because its floating `VersionOverride` ranges and
  NuGetAudit need the feed. Local gates use
  `dotnet restore ./Everything.Windows.slnf --source C:\.tools\.nuget\packages -p:NuGetAudit=false`.
  No file change. CI runs the normal restore.
- **F1 (#3266).** `SelfDiagnosticsEventListener_EventSourceSetup_LowerSeverity` failed on net462
  (twice) and once on net10.0 (fast gate, passed on rerun). The listener enables all
  `OpenTelemetry-*` and `Microsoft-ApplicationInsights-*` EventSources at Error level for the
  process, so any Error event from a parallel test fails it. Known flaky, exempt. The F2 fix moves the
  new test into a `DisableParallelization` collection, so it cannot overlap this test.
- **F2.** `"TelemetryClientTests"` has no `CollectionDefinition`, so it ran in parallel with other
  provider-building tests. Two live samplers can both add `microsoft.sample_rate` and throw. Fix:
  reuse `[Collection(nameof(StartOperationExportTests))]` (`DisableParallelization = true`). The doc
  note now says to run these tests serially.
- **F3 (round 1 view, superseded).** The verifier cited guardrail 9 for the all-zero placeholder connection
  string. The assistant and the Architect agree that it does not block: it is not a credential, and
  the repo already uses it in 16 places in `MigrationGuidance.md`, READMEs, examples, and tests. Real
  environment injection needs CI changes (`.github/workflows` is never-touch) or a process-wide
  variable set in a test (more interference; an unset variable makes `Build()` throw). The doc now
  says that the value is a placeholder for tests only and that real apps load the connection string
  from configuration or `APPLICATIONINSIGHTS_CONNECTION_STRING`.
- **F3 (final).** In round 2 the verifier kept F3 as blocking (guardrail 9 names connection strings
  separately from secrets). Resolution: the sample reads the connection string from
  `APPLICATIONINSIGHTS_CONNECTION_STRING`. The test supplies a synthetic value through the
  environment and restores it. The new doc section has no literal connection string. This also
  matches the doc advice "never from code".
- **F4.** `SamplingRatio = 1.0f` replaces rate-limited trace sampling with 100% ratio sampling. It
  does not guarantee that all telemetry is captured. Doc wording fixed.

## Artifacts

- `MigrationGuidance.md`: new section `## Unit testing with 3.x`; `### TelemetryChannels` pointer.
- `BASE/Test/Microsoft.ApplicationInsights.Test/Microsoft.ApplicationInsights.Tests/UnitTestingWithInMemoryExporterTests.cs`.
- `CHANGELOG.md`: one line under `## Unreleased`.
- Branch `wi/3112-docs-unit-testing-3x`; draft PR (link reported to the human).

## Open

- A3: the doc recommends `new TelemetryConfiguration()` (`[EditorBrowsable(Never)]`) for tests.
  Tell the human.
- A5: `Fixes #3112` closes an issue that has `keep-open` when the PR merges. Tell the human.
- R6: merge hold (guardrail 15, #3267).
- Non-blocking verifier suggestions: a neutral shared serial collection name instead of reusing
  `StartOperationExportTests`; say in the PR that `Flush()` can still try a network export (R3).
- D1 to D5.
