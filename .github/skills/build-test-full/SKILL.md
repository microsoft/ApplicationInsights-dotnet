---
name: build-test-full
description: "Runs the full build/test gate: restore, Release build, and the complete test suite once for each required target framework, one framework at a time. the Correctness verifier's full done-done gate."
---

**This file is the gate recipe of this repository.**

The recipe resolves names from the Commands table in `.github/copilot-instructions.md`. This file
never hardcodes shell commands.

This recipe is **authoritative for gate membership and order**. The `Gate` column of the Commands
table is only a hint.

## The full gate

Run these commands in this order on Windows. Resolve each name from the Commands table.
Linux: not a supported gate platform yet; CI covers Linux.

1. `restore`
2. `build`
3. `test:full`: the full solution filter, once for each framework in the Commands table, **one
   framework at a time**. This is what CI does (one framework for each job of
   `build-and-test-SHIM.yml`).
4. `rubric:test`: only if the change touches `docs/agents/`.
5. `test:net11`: **report only**. Give its result, but it does not fail the gate (see below).

**Failing test names.** Each test command writes a `.trx` file under `./TestResults/` (git ignores
it), and the console prints `Failed <test name>` for each failure. Keep both. Report each failed
test by name and framework. A result of "N failed" without the test names is a gate failure.

**Recorded decisions:**

- **One framework at a time.** On 2026-12-04, `dotnet test` without `--framework` ran all frameworks
  in parallel and failed tests that pass when each framework runs alone (for example
  `SelfDiagnosticsConfigRefresher_OmitAsConfigured` and integration tests). Never run `test:full`
  without `--framework`.
- **The frameworks are the required CI checks.** `net8.0`, `net9.0`, `net10.0`, and `net462` are
  required checks of the repo ruleset. `net472`, `net480`, and `net481` are required checks but run
  0 tests (a known gap; see the repo profile, section 14), so they are not in this gate.
- **`net11.0` is report-only.** It is not a required check. On 2026-12-04, 8 integration tests failed
  on `net11.0` on every run on Windows with .NET SDK 11.0.100 (`IntegrationTests.Tests` 7,
  `WorkerIntegrationTests.Tests` 1). Report the `test:net11` result in each verification. If the
  change makes the `net11.0` result worse, that is a defect.
- **Format, lint, and API checks** run in the Release `build` (see `.github/skills/build-test/SKILL.md`).

## Known flaky tests

These tests failed on code that the change did not touch, and passed on a second run. An approver
approved this rule (approver decision, 2026-12-04):

1. If only tests in this list fail, run the failed framework again **one time**.
2. If they pass on the second run, the gate passes. Report each flaky test by name and framework in
   the verdict. Never hide it.
3. If a test fails on both runs, or if the change touches the code under test, the gate fails.

| Test | Seen | First seen | Tracking issue |
|---|---|---|---|
| `SelfDiagnosticsEventListenerTest.SelfDiagnosticsEventListener_EventSourceSetup_LowerSeverity` | `net10.0`, `net462` | 2026-12-04 at `05597ac8` | [#3266](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3266) |

- Each test on this list must link a tracking issue.
- **Agents never add a test to this list or remove one.** Only an approver changes the list. If an
  agent sees a new intermittent failure, it reports it as a defect.
- Remove a test from the list when its tracking issue is fixed.

## Quarantined tests

These tests fail on every run for a known reason that has a tracking issue. They are skipped in the
test code on the listed target frameworks only (guardrail 16, exception). The rules:

1. **Approver decides.** A test goes on this list or comes off it only with an approver's approval
   in the session (for example: "quarantine these tests on net11.0 for #N"). With that approval,
   the assistant writes the entry and the skip, and records the approval in `work/<id>.md`. Without
   it, an agent can only propose an entry.
2. **Each entry has a tracking issue.** The skip reason in the test code links that issue.
3. **Skip only the listed frameworks.** The test still runs on all other target frameworks.
4. **Never hide it.** Report each quarantined test by name and framework in each verdict.
5. **Remove on fix.** When the tracking issue is fixed, remove the skip and the entry in the same PR.

| Test | Frameworks skipped | Reason | Tracking issue | Approved by, date |
|---|---|---|---|---|
| `WorkerServiceTelemetryTests.TraceTelemetryIsExportedFromBackgroundWork` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestFailed` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestSuccessActionWithParameter` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestSuccessIgnoresNonConformantRequestIdHeader` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestFailedIgnoresLegacyRequestIdHeader` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestSuccessIgnoresLegacyRequestIdHeader` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.IloggerWarningOrAboveCapturedByDefault` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |
| `RequestCollectionTest.RequestILoggerUserConfigOverRidesDefaultLevel` | `net11.0` | Expected telemetry is missing on .NET 11 | [#3272](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3272) | rajkumar-rangaraj, 2026-12-14 |

**Run rules.** `build` and `test:full` are **required**. If one of them is `none` or empty, that is
a **misconfiguration**: **stop and report it**. Never skip it silently.

**One implementation per step.** If a step must operate identically in CI and locally, it has
exactly one implementation: a script that both call. Never put one version in the CI YAML and a
different version here.

**Test categories** follow
[`docs/meta-design.md#writing-tests`](../../../docs/meta-design.md#writing-tests). This repository
selects test categories by test project (see *This stack's testing mechanism* in that file).

**Zero tolerance.** Each test failure that is not in *Known flaky tests* fails the gate. A skipped
test that is not in *Quarantined tests* also fails the gate. The Correctness
verifier does not pass a change until this gate runs fully.

**Verified** on 2026-12-04 at `05597ac8` (Windows, .NET SDK 11.0.100): `net8.0` 68 s, `net9.0` 70 s,
`net10.0` 67 s, all tests passed. `net462` 47 s: 1 failure of a known flaky test. `net11.0` 68 s:
8 failures (report only).
