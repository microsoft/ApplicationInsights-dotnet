---
name: build-test
description: "Runs the fast build/test gate: restore, Release build (analyzers, StyleCop, and public API checks), and the unit-test projects on one framework each. the Coder's fast done-done gate."
---

**This file is the gate recipe of this repository.**

The recipe resolves names from the Commands table in `.github/copilot-instructions.md`. This file
never hardcodes shell commands.

This recipe is **authoritative for gate membership and order**. The `Gate` column of the Commands
table is only a hint.

## The fast gate

Run these commands in this order. Resolve each name from the Commands table **for your platform**.

**Windows (verified):**

1. `restore`
2. `build`
3. `test:quick`: the three unit-test projects, each on one framework. Run them one at a time.

**Linux (unverified; see the Commands table):**

1. `restore`
2. `build`
3. `build:quick`: builds the two unit-test projects that `Everything.Linux.slnf` does not contain.
4. `test:quick`: the BASE and NLog unit-test projects, each on one framework. `Web.Tests` and
   `net462` are skipped, because they run only on Windows. Report that they were not run.

**Recorded decisions:**

- `format:fix` and `lint` are not separate steps. The Release `build` runs StyleCop, the .NET
  analyzers, and `PublicApiAnalyzers` with `TreatWarningsAsErrors=true`
  (`.props/_AnalyzerSettings.props`, `.props/Product.props`). A style, analyzer, or public API
  problem fails the `build` step.
- `test:quick` selects tests by project, not by a filter. The integration test projects
  (`NETCORE/test/IntegrationTests.Tests`, `NETCORE/test/WorkerIntegrationTests.Tests`) are not part
  of this gate. A namespace filter does not work, because the namespaces of the test classes are
  not consistent.

**Run rules.** `build` and `test:quick` (and `build:quick` on Linux) are **required**. If one of them is `none` or empty, that is
a **misconfiguration**: **stop and report it**. Never skip it silently.

**One implementation per step.** If a step must operate identically in CI and locally, it has
exactly one implementation: a script that both call. Never put one version in the CI YAML and a
different version here.

**Unit-only.** Test categories follow
[`docs/meta-design.md#writing-tests`](../../docs/meta-design.md#writing-tests). The fast gate
intentionally does **not** run integration tests or the other frameworks. Those are in the full gate
of the Correctness verifier (`.github/skills/build-test-full.md`).

**Zero tolerance.** Each warning that the build reports as an error, and each test failure, fails the
gate. The build has existing compiler warnings in test projects (37 on a clean build on 2026-12-04;
for example CS8632) that are not errors. Do not add new warnings. The Coder is not done-done until this gate passes.

**Verified on Windows only** on 2026-12-04 at `05597ac8` (.NET SDK 11.0.100): `restore` 6 s, `build` 46 s
(0 errors), `test:quick` 65 s (281 + 27 + 131 tests passed). Re-run on 2026-12-04 after the review changes:
all passed (110 s for the whole fast gate, incremental build).
