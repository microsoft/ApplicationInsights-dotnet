# Work item: 3267-ci-test-reporting

**Branch:** wi/3267-ci-test-reporting
**Issue:** #3267 (the PR body starts with `Fixes #3267`)
**Status:** In Progress

## Definition

**Question.** The CI `Test` step passes when tests fail. Retries are not visible. Crashes, missing
`.trx` files, and retries that run no tests pass silently. See issue #3267.

**Deliverable.** One PR that changes only `.github/workflows/build-and-test-SHIM.yml` and
`.scripts/build_RetryTests.ps1`. Added by approver decision (2026-12-14): the net11.0 quarantine of
the eight tests tracked by #3272 (the *Quarantined tests* list and the matching test skips).

**Approvals for the path scope.** Both files are outside the agent path scope.
`.github/workflows/**` is in `never_touch`. `.scripts/build_RetryTests.ps1` is not in
`path_scope.include`. The approver rajkumar-rangaraj explicitly approved changes to these two files
for #3267 (2026-12-04, and again for the artifact-name change on 2026-12-05).

**Requirements (approver).**
- The job fails when tests fail. A test that passes on retry is a warning in `$GITHUB_STEP_SUMMARY`
  and a `::warning` annotation, with the test name and the framework.
- The job fails on a test-host crash with no Failed result, on a test project that wrote no `.trx`
  file, and on a retry that ran zero tests.
- `dotnet test` uses `--blame-crash`. Each test is retried a maximum of one time.
- The `TestResults` directory is uploaded as an artifact, with `retention-days: 7`.
- Each action is pinned to a full commit SHA (organization rule, 2026-12-04).

**Design.**
- O1 (selected): keep `continue-on-error: true` on the `Test` step. A new step, "Check test results
  and retry failed tests", always runs the script after the `Test` step and sets the job result.
  - Pro: one place decides the result, and that place can see the crash, `.trx`, and retry data.
  - Con: the `Test` step itself shows green; the next step shows the failure.
- O2 (not selected): remove the retry step and file an issue for each flaky test.
  - Pro: simpler.
  - Con: CI is less stable until the known flaky tests are fixed.

**Approved decisions.**
1. The missing-`.trx` check compares the `.trx` count with the count of test projects that target
   the framework. A project whose `.trx` has zero tests and no crash is a warning.
2. Crash detection matches the VSTest RunInfo text "test run was aborted" and "Test host process
   crashed". xUnit writes an `Error` RunInfo for each failed test, so all `Error` RunInfos cannot be
   used.
3. A crash fails the job, also when failed tests exist.
4. `--blame-crash-dump-type mini`. On net462 without procdump, VSTest gives only a warning.
5. A theory whose rows share one `testId` gets no retry credit. If a row of that group failed in
   the first run, the job fails. Extension (2026-12-05): this also applies when the `testId` is
   shared only in the retry `.trx`.

**Tasks.**
- T1: rewrite the retry script and change the workflow. Done.
- T2: fix the Correctness findings (theory retry, line breaks, `testId` matching, decision 5). Done.
- T3: artifact name with the run attempt (Architect item 3). Done.

## Progress

- 2026-12-04: T1 implemented. `actionlint` passes. Local scenario checks with a temporary xUnit
  project (net8.0, net462): clean, flaky, always failing, crash, missing `.trx`, zero-test retry,
  no test project for the framework.
- 2026-12-04: Correctness verifier FAIL on `95d6696d` (theory retry, multi-line names). Compat
  verifier PASS.
- 2026-12-04: Correctness verifier FAIL on `33222240` (display name is not test identity). Compat
  verifier PASS.
- 2026-12-04: Correctness verifier FAIL on `0dd5ef24` (shared `testId`). Compat verifier PASS.
  Decision 5 approved.
- 2026-12-04: Correctness verifier FAIL on `38788e28` (`testId` shared only on retry). Compat
  verifier PASS. Decision 5 extension approved.
- 2026-12-05: `89796e64`: Compat verifier PASS. Correctness verifier PASS with the full gate
  (net8.0 405/0/0, net9.0 405/0/0, net10.0 378/0/0, net462 439/0/0; net11.0 report only 370/8/0).
- 2026-12-05: Architect review: approve-with-suggestions. The follow-ups are in Open.
- 2026-12-05: T3 implemented (one line). `actionlint` passes.
- 2026-12-05: `3fe84966f514bae305a89a7845afcebd33686f52`: Compat verifier PASS. Correctness
  verifier FAIL. net8.0 failed 404/1/0 on the first run and on the re-run:
  `SelfDiagnosticsConfigRefresher_OmitAsConfigured`. net9.0 405/0/0, net10.0 378/0/0, net462
  439/0/0, net11.0 report only 369/9/0.
- 2026-12-05: **Approver overrule (rajkumar-rangaraj).** The net8.0 failure is accepted as a known
  test bug that is not related to this change. Evidence:
  - The change between `89796e64` (full gate PASS) and `3fe84966` is one artifact-name line in the
    workflow. Local `dotnet test` does not run the workflow. No C# file changed.
  - The self-diagnostics log file name has the process ID and a time stamp in seconds. The three
    tests in `SelfDiagnosticsConfigRefresherTest` use the same test host process. When
    `CaptureAsConfigured` runs in the same second before `OmitAsConfigured`, both tests open the
    same file. `OmitAsConfigured` then reads the `NoClass` error of the other test. The `'2'` is the
    first character of its time stamp. The log files of the PASS run and the two FAIL runs each have
    this one `NoClass` entry.
  - The approver files an issue for the test. The fix is not in this PR (guardrail 14). The test is
    not deleted, skipped, or weakened (guardrail 16).
- 2026-12-05: Verified revision for the commit: `3fe84966f514bae305a89a7845afcebd33686f52`, with
  the overrule above. Not committed. The approver asks for the commit.
- 2026-12-08: Architect reassessment of the approach (options A: keep, B: re-run the full test run
  once, C: no retry). Evidence: the last 30 `main` runs. The `Test` step failed in 23 runs. 14
  different tests failed. 52 failed jobs had 1 failed test, and no job had more than 4.
  `ReportsFeaturesSeen` failed in 56 jobs. Recommendation: keep A. **Approver decision
  (rajkumar-rangaraj): keep A.** The retry limit (about 10 test methods) is a follow-up issue.
- 2026-12-08: Commit `62306834` (the verified two files plus this record). The approver approved
  the first push. Pushed `wi/3267-ci-test-reporting`. Draft PR #3270 opened against `main`; it
  closes #3267. CHANGELOG: N/A (CI only), approved with the PR text.
- 2026-12-14: Approver rajkumar-rangaraj approved the exact title, body, and empty label list for
  the .NET 11 telemetry tracking issue in this session. Created #3272.
- 2026-12-14: Approver rajkumar-rangaraj approved quarantine of the eight tests listed in
  `.github/skills/build-test-full/SKILL.md` on `net11.0` for #3272.
- 2026-12-14: Merged `origin/main` at `8f3bf7bd` into this branch with `--no-commit`. The approver
  approved the one-time guardrail 13 override to merge upstream governance changes and resolve
  conflicts using upstream content. The approver then chose to preserve the approved #3272
  quarantine entries because `origin/main` has an empty list. No conflicts remain. Merge commit
  `d4c0842f` was created locally and has not been pushed.
- 2026-12-14: Approver rajkumar-rangaraj approved one-time guardrail 14 and 18 overrides: include
  the #3272 net11.0 quarantine in PR #3270 and keep the override record in this local work record,
  excluded from the push. Targeted verification on the merged tree passed: Release build; net10.0
  integration (8 passed) and worker (1 passed); net11.0 integration (7 skipped, 1 passed) and
  worker (1 skipped).
- 2026-12-14: Updated the draft PR description to disclose the #3272 quarantine and both approved
  guardrail overrides. The record remains local and excluded from the push.
- 2026-12-14: Pushed `d97929058784cfa778706b744aae9e29cd0b303b` to
  `wi/3267-ci-test-reporting`; PR #3270 remains a draft. No new work-record changes were pushed.
- 2026-12-14: Approver rajkumar-rangaraj approved rebuilding `wi/3267-ci-test-reporting` on
  `origin/main` (`8f3bf7bd`) and force-pushing it. The merge commit and the earlier copies of the
  governance commits (already in main through #3273) were dropped. The branch is now two commits:
  the CI fix, and the #3272 quarantine with this record. The file contents match the previous head
  `d9792905` plus this record. This record is now pushed: overrides belong in the work record
  (guardrail 18), so the earlier decision to keep it local is reversed.
- 2026-12-14: Approver rajkumar-rangaraj removed the eight #3272 entries from the *Quarantined
  tests* list in `.github/skills/build-test-full/SKILL.md`. The list is back to *(none)*, as in main.

## Learnings

- The old retry filter `ClassName=...&Name=...` does not match xUnit tests. Each old "passed on
  retry" ran zero tests. The new retry filter uses `FullyQualifiedName`.
- An xUnit display name is not a test identity. Arguments are truncated, and names can change
  between runs. Use the TRX `testId`.
- When theory data is not serializable, all rows of the theory share one `testId`.
- A test-host crash writes a `.trx` file with outcome `Failed` and zero failed results. On net462,
  the crash `.trx` has no test definitions.
- `upload-artifact` v4 and later rejects a second upload of the same artifact name in one run.
- Local gate environment: this machine cannot connect to nuget.org. Restore uses an approved
  internal mirror with `dotnet restore --source`. `NuGet.config` is not changed. The .NET 11 SDK is
  installed outside the repository and selected with `DOTNET_ROOT` and `PATH`.

## Artifacts

- `.github/workflows/build-and-test-SHIM.yml`
- `.scripts/build_RetryTests.ps1`

## Open

Architect classification (2026-12-05):

- Before the merge:
  - Guardrail 15 applies to this PR. An approver decides if the #3267 PR is exempt from the merge
    hold. Record the decision here.
  - On the first PR run: confirm that net462 without procdump only warns (item 4). Run the checks
    2 or 3 times and record the retries on the required legs (item 6). Monitor
    `ReportsFeaturesSeen` closely: it was never really retried before. If it also fails when it
    runs alone, the required legs fail in approximately half of the runs, and it needs its own
    issue and fix before the merge.
  - Also on the first PR run: test-project discovery on the Ubuntu legs, the step summary and
    annotations on GitHub.
  - Show the acceptance criteria on CI: a failing test, a flaky test, and a crash, as temporary
    commits that are removed before the squash merge.
  - CHANGELOG: N/A (CI only), if the approver agrees.
  - The approver reviews the workflow.
  - The Tracker reads the step "Check test results and retry failed tests" and the step summary.
    `.github/agents/tracker.md` lines 41 to 43 still name `Retry tests`.
- Follow-ups after the merge:
  - Governance PR: repo profile lines 30, 104, and 207; `docs/design.md` line 82;
    `.github/agents/tracker.md` lines 41 to 43; then the approver records the hold as done.
  - New issue: add `permissions: contents: read` to the workflow.
  - Issue #3272 tracks the 8 net11.0 failures. The net11.0 legs show red (not required).
  - Issue: `SelfDiagnosticsConfigRefresher_OmitAsConfigured` log file shared by tests in the same
    second (approver files it).
  - Issue: net472, net480, and net481 legs run no tests (profile gap 1).
  - Issue: limit the retry to approximately 10 test methods, then fail fast (approver decision,
    2026-12-08).
  - `LIM:` candidates for `docs/backlog.md`: the local gate needs an approved NuGet mirror and a
    local .NET 11 SDK; decision 5 makes a future flaky theory with non-serializable data fail.
