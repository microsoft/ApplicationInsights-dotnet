# Work item: 3272-net11-telemetry

**Branch:** wi/3272-net11-telemetry
**Issue:** #3272 (the PR body starts with `Fixes #3272`)
**Status:** In Progress
**Current task:** T3
**Blocked on:** none
**Budget:** round trips 10+ (approver authorized unlimited), verify rounds 2/5 (work item)

## Definition

**Question.** Why do eight telemetry integration tests fail on .NET 11 on Windows and Ubuntu?
The request tests receive request telemetry but miss expected exception or log telemetry. The
worker test receives request telemetry but no trace. See issue #3272.

**Deliverable.** One PR that re-enables all eight tests, makes them pass on .NET 11, and closes
#3272. The approved fix is test-only; product sampling behavior stays unchanged.

**Design.** T1 isolated the test fixture's default trace-based log sampler. The approved change
disables that sampler in the two integration-test fixtures because these tests verify telemetry
capture, not sampling. Keep all tests active and preserve the product default.

**Tasks.**
- T1: reproduce and identify the cause. Done.
- T2: implement the test-setup fix and focused tests. Done.
- T3: validate the build and required test gates. Done with approved exception to the failed local full gate.

## Progress

- 2026-12-15: Created `wi/3272-net11-telemetry` from `origin/main` at
  `0489e41658ed8197d14fc2199fa2837b9b20f80e`.
- 2026-12-15: Read issue #3272 and its acceptance criteria. The eight tests had net11.0-only skip
  attributes in `origin/main`, but the quarantine table was empty. T1 removes the skips so the
  failures can be reproduced and fixed.
- 2026-12-15: Prior CI logs on `net11.0` show request telemetry arrives, but expected log-derived
  telemetry is missing. In the worker test, one request arrives and no trace arrives.
- 2026-12-15: Reproduced all eight failures on Windows with .NET 11. The OpenTelemetry log
  processor receives the expected application log records with a recorded trace context. The
  test exporter uses its default trace-based log sampler, which suppresses these correlated logs
  on .NET 11. Setting `EnableTraceBasedLogsSampler = false` in both integration-test fixtures
  made all seven request tests and the worker trace test pass. This isolates the failure to the
  test setup; the tests assert telemetry capture, not trace-based sampling. Keep product sampling
  behavior unchanged.
- 2026-12-15: Diagnostic `dotnet test` runs showed existing `NU1903` warnings for `System.Text.Json`
  10.0.10 (and 10.0.2 in the worker app). Do not change package versions as part of this issue.
- 2026-12-15: Raj approved a guardrail 16 override for a test-only fix. The action is to disable
  trace-based log sampling in both integration-test fixtures while keeping all eight tests active.
  This does not change product sampling behavior.
- 2026-12-15: The full gate passed on `net8.0`, `net9.0`, `net10.0`, and report-only `net11.0`.
  `net462` failed the known flaky `SelfDiagnosticsEventListener_EventSourceSetup_LowerSeverity`
  test on the initial run and its one permitted rerun. The verification gate therefore failed.
- 2026-12-15: Second verification round: the Compat verifier passed. The Correctness verifier
  failed because the same known flaky `net462` test failed on both attempts. All eight issue tests
  passed on `net11.0`.
- 2026-12-15: Raj approved a guardrail 18 override to proceed with commit, push, and a draft PR
  despite the failed Correctness gate. This approval does not authorize merge.
- 2026-12-15: The Architect found the approved test-only scope coherent and recommended a draft PR.
  The Architect noted that Ubuntu `net11.0` remains unverified, the net462 gate failed, and the
  sampler override could conceal a future product sampling regression.
- 2026-12-15: Pushed commit `2d0e511f58d2ecab843b1fdd389dd1898d5805e8` and opened draft PR
  [#3285](https://github.com/microsoft/ApplicationInsights-dotnet/pull/3285). CI is pending. The
  PR body records the failed Correctness gate, the Compat pass, and both approver-approved overrides.
- 2026-12-15: Tracker verified that the PR head is `4d8779404bed84500791299bcd308df48e95f5f5`
  and that the body and closing references link #3272. Build/Test, sanity, and CodeQL checks were
  still in progress at the last check; retry logs were not yet available. The PR is behind and
  requires review.
- 2026-12-15: After the normal delegation budget was reached, Raj authorized unlimited further
  delegations for this work item so CI tracking can continue.
- 2026-12-15: Updated the PR #3285 body to name the verified code revision `2d0e511` and state
  that no CHANGELOG entry is needed for this test-only change.

## Learnings

- The issue affects both ASP.NET Core and Worker Service tests, and all eight expectations involve
  trace or exception telemetry in addition to the request telemetry.
- The test payload parser and logger provider are not the cause. The application log records reach
  the OpenTelemetry processor with a valid, recorded trace context. Disabling only the trace-based
  log sampler in the test fixtures makes all eight targeted .NET 11 tests pass.
- The test-only sampler override was approved by Raj on 2026-12-15 under guardrail 16 after
  compatibility review raised the risk that this could hide a .NET 11 product behavior issue.
- The Architect reviewed the staged design and recommends proceeding with a draft PR, with the
  validation limits reported clearly.

## Artifacts

- `work/3272-net11-telemetry.md`
- [PR #3285](https://github.com/microsoft/ApplicationInsights-dotnet/pull/3285)

## Open

- `docs/design.md` still lists the #3267 merge hold as open, although PR #3270 was merged on
  2026-12-15. An approver must update the human-owned hold before an agent PR can be merged
  (guardrails 13 and 15).
- The full gate is blocked by the known flaky net462 test failing twice. Do not retry it again in
  this verification round.
- The approver approved proceeding with a draft PR despite the failed full gate. This does not
  approve merge; guardrail 15 remains active while the #3267 hold is open.
- Ubuntu `net11.0` acceptance remains unverified until CI runs.
- CI for [PR #3285](https://github.com/microsoft/ApplicationInsights-dotnet/pull/3285) is pending.
