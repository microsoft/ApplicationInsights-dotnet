# Repo profile: microsoft/ApplicationInsights-dotnet (pilot)

```yaml
# --- machine-readable profile (read by the agents and by the preflight skill) ---
repo: microsoft/ApplicationInsights-dotnet
profile_version: 1
verified_at: 2026-12-04          # first verified 2026-12-02 at 23323cf; re-verified for the pilot install
verified_commit: 05597ac83b541d68250cceeeaf746ddda666c478
ownership: owned
owner_permission: maintain
autonomy_tier: 1
default_branch: main
path_scope:
  include: [BASE/**, NETCORE/**, WEB/**, LOGGING/**, examples/**, docs/**, troubleshooting/**, skills/**,
            CHANGELOG.md, MigrationGuidance.md, BreakingChanges.md, Readme.md, "**/README.md",
            ".publicApi/**/PublicAPI.Unshipped.txt"]
  exclude: [".publicApi/**/PublicAPI.Shipped.txt", .keys/**, .pipelines/**, .config/**, ".scripts/release_*",
            .scripts/sdl_*, .github/workflows/**, .github/dependabot.yml, .props/_GlobalStaticVersion.props,
            .props/_Signing.props, NuGet.config, docs/agents/**, NETCORE/src/Shared/Vendoring/**,
            docs/design.md, docs/meta-design.md]
  loop_records: [work/**, docs/backlog.md]                     # written by the assistant only
  governance: [AGENTS.md, .github/copilot-instructions.md, .github/agents/**, .github/instructions/**,
               .github/skills/**, docs/design.md, docs/meta-design.md]   # retrospective or explicit request, after an approver approves the exact change
toolchain: [".NET SDK 11.0.100 (required: projects target net11.0)", ".NET runtimes 8/9/10/11", ".NET Framework 4.6.2+ (Windows)"]
commands:
  restore: dotnet restore ./Everything.Windows.slnf --source https://packagefeedproxy.microsoft.io/nuget/v3/index.json   # local: internal mirror (docs/design.md, Package source); Windows only; Linux is not a gate platform yet (CI covers Linux)
  build: dotnet build ./Everything.Windows.slnf --configuration Release --no-restore
  test_unit: "dotnet test <unit test project> --framework <tfm> --configuration Release --no-build   # see .github/copilot-instructions.md, test:quick"
  test_full: "dotnet test ./Everything.Windows.slnf --framework <net8.0|net9.0|net10.0|net462> --configuration Release --no-build   # one framework at a time"
  test_other: "pwsh -f ./.scripts/build_RetryTests.ps1 -TestResultsDirectory <dir> -WorkingDirectory <repo>   # CI retry of failed tests"
  format_or_lint: "dotnet build -c Release (StyleCop + NetAnalyzers + PublicApiAnalyzers run in build)"
  api_compat: "PublicApiAnalyzers via build; update .publicApi/<assembly>/**/PublicAPI.Unshipped.txt"
required_checks:
  - build-test-SHIM (ubuntu-latest, net8.0|net9.0|net10.0)
  - build-test-SHIM (windows-latest, net8.0|net9.0|net10.0|net462|net472|net480|net481)
  - sanity-build (./Everything.sln|./ProjectsForSigning.sln|./LOGGING/Logging.sln|./BASE/Microsoft.ApplicationInsights.sln|./WEB/Src/Microsoft.ApplicationInsights.Web.sln)
  - Analyze (csharp) (./Everything.sln)
never_touch: [.keys/**, .pipelines/**, ".scripts/release_*", .config/tsaoptions.json, .github/workflows/**,
              ".publicApi/**/PublicAPI.Shipped.txt", .props/_GlobalStaticVersion.props, .props/_Signing.props,
              NuGet.config, LICENSE, SECURITY.md, "branch 2.x", "repo settings / rulesets / secrets", docs/agents/**]
human_only_actions: [merge, release, version bump, PublicAPI finalize, "approve the first push of an escalated work item", "mark a draft PR ready for review", "R-SEC follow-up", "R8b-x decisions"]   # done by an approver: anyone in the Approvers list in docs/design.md
triage_rubric: docs/agents/triage/triage-rubric.md (v3.1)
```

## 1. Identity and ownership

| Field | Value |
|---|---|
| Repo / URL | https://github.com/microsoft/ApplicationInsights-dotnet |
| What it ships | NuGet packages: `Microsoft.ApplicationInsights` (BASE), `Microsoft.ApplicationInsights.AspNetCore` and `.WorkerService` (NETCORE), `Microsoft.ApplicationInsights.Web` (WEB, ASP.NET classic), and `Microsoft.ApplicationInsights.NLogTarget` (LOGGING). 3.x is built on OpenTelemetry and the Azure Monitor exporter. |
| Ownership class | **Owned** by the Azure Monitor .NET team; the approvers decide. |
| Owner permission (`owner_permission`) | `maintain` (from the GitHub API). |
| Governance / decision makers | The approvers: rajkumar-rangaraj, harsimar, and mattsains-msft (see *Approvers* in `docs/design.md`). Wherever a human approval or action is required, "an approver" means anyone on that list. The historical maintainer list in `docs/design.md` is used only by triage rule R0. |
| Primary language and toolchain | C#; .NET SDK 11 (multi-targets net8.0 to net11.0, netstandard2.0, and net462). Windows is needed for .NET Framework targets. |

## 2. Autonomy tier and allowed agent actions

Proposed tier: **Tier 1, full loop.** The Azure Monitor .NET team owns the repo outright, it isn't a monorepo, the 3.x backlog is real, and a repo ruleset already requires a PR, one approval, and last-push approval for every change to `main`. Triage follows the [go-live gate](../triage/go-live-gate.md).

| Action | Allowed? | Notes |
|---|---|---|
| Read code and issues | Yes | |
| Triage recommendation (board only) | Yes | Shadow mode first (go-live gate). |
| Public triage comment or label | After the gate | None in shadow mode, including R-SEC: an approver posts the R-SEC message. R-SEC and R8b-x stay human-only permanently. |
| Open PRs (coder agent) | Yes | From `wi/<id>` branches (worktree workflow), path-scoped (§3), with `Fixes #N`, the PR template, and a CHANGELOG line. The first push is pre-approved after both verifiers pass, except for escalated work items (see `docs/design.md`, *Pushes and PRs*). PRs open as drafts; an approver marks them ready. |
| Review comments (verifier agents) | Yes | Two verifiers on different model families; flag blocking issues only. |
| Push to the default branch | **Never** | Ruleset: PR required, no force-push, no deletion. |
| Merge | **Never** (human-only) | An approver approves and merges. |
| Release or publish | **Never** (human-only) | Internal signing pipeline plus NuGet. |
| Change repo settings, rulesets, or secrets | **Never** | |

## 3. Path scope

- **In scope:**
  - Product code and tests under `BASE/`, `NETCORE/`, `WEB/`, `LOGGING/`
  - `examples/`, `docs/`, `troubleshooting/`, `skills/`
  - `CHANGELOG.md` ("Unreleased" section only), `MigrationGuidance.md`, `BreakingChanges.md`, READMEs
  - `.publicApi/**/PublicAPI.Unshipped.txt` (only alongside an intended, reviewed API change)
- **Read-only context:**
  - `.props/` and `Directory.*.props`. Version bumps in `Directory.Packages.props` need an approver's approval in the design note.
  - `.github/ISSUE_TEMPLATE`, `.github/PULL_REQUEST_TEMPLATE.md`, `.rulesets/`, `AGENTS.md`
- **Out of scope:** everything in the `never_touch` list (§12) and the `2.x` branch.

## 4. Build and test (verified)

**Prerequisites:**
- There is no `global.json`.
- Every shipping project hard-codes `net11.0` among its target frameworks. **The .NET 11 SDK is required.** With SDK 10.0.404, restore fails with `NETSDK1045`.
- CI installs SDKs 3.1, 6, 7, 8, 9, 10, and 11 (`build-and-test-SHIM.yml`).

| Step | Command | Verified? (2026-12-02, `23323cf`) | Duration | Result | Notes |
|---|---|---|---|---|---|
| Restore | `dotnet restore ./Everything.Windows.slnf` | ✅ | 12 s | Pass | |
| Build | `dotnet build ./Everything.Windows.slnf --configuration Release --no-restore` | ✅ | 53 s | **Pass**: 0 errors, 37 warnings | Release build runs the analyzers (StyleCop, NetAnalyzers, PublicApiAnalyzers). |
| Unit + integration tests, net10.0 | `dotnet test ./Everything.Windows.slnf --framework net10.0 -c Release --no-build` | ✅ | 74 s | 376 / 377 | The failure is environment-dependent; see below. |
| Tests, net462 | same with `--framework net462` | ✅ | 51 s | 437 / 438 | Same failure as net10.0. |
| Tests, net11.0 | same with `--framework net11.0` | ✅ | 78 s | 9 failures: the same 1, plus 7 in `IntegrationTests.Tests` (HTTP 500 in the test web app) and 1 in `WorkerIntegrationTests` | net11.0 is **not** a required check. CI passed only after retry. |
| Tests, net472 / net480 / net481 | same with `--framework net481` | ✅ | 1–7 s | **0 tests run** | See the gotchas. |
| Linux path | Not a supported gate platform yet; CI covers Linux. | Not run | | | The gates are Windows-only for now. |

**Gotchas found while verifying:**
1. **Three required checks run zero tests.** No test project targets net472, net480, or net481. The test csproj files hard-code `net462;net8.0;…;net11.0`, overriding `.props/Test.props`. So the required checks `build-test-SHIM (windows-latest, net472|net480|net481)` pass without testing anything. See §14.
2. **One test depends on the environment.** `FeatureMetricEmissionHelperTests.ReportsFeaturesSeen` expects the resource provider `unknown` and gets `vm` on an Azure VM dev box. Agents running on Azure-hosted runners or dev boxes will see it fail.
3. **CI masks first-run failures.** The Test step has `continue-on-error: true`, and failures are re-run by `.scripts/build_RetryTests.ps1`. On the latest `main` run (same SHA), the retry ran on seven legs, including net11.0, net10.0, and net462, so first-run failures are common. Verifier agents must read the **retry** result, not the Test step's status. The CI test-reporting fix is tracked in [#3267](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3267).
4. `CONTRIBUTING.md` lists outdated prerequisites (.NET Core 3.1, 6, and 7, and Framework 4.5.2 to 4.8.1). `AGENTS.md` gives `dotnet build Everything.sln`; CI uses the `.slnf` files.

**Re-verification for the pilot install** (2026-12-04, `05597ac8`, .NET SDK 11.0.100, Windows). The gates are recorded in `.github/skills/build-test*.md` on the pilot-install branch.

| Step | Result |
|---|---|
| Restore / Release build | Pass in 6 s / 46 s, 0 errors |
| Fast gate: three unit projects, one framework each | 281 + 27 + 131 passed in 65 s |
| Full gate, **one framework at a time**: net8.0, net9.0, net10.0 | All tests passed, about 68 s each |
| Full gate: net462 | 1 failure, `SelfDiagnosticsEventListener_EventSourceSetup_LowerSeverity`. It also failed once on net10.0 and passed on other runs, so it is **flaky**. |
| net11.0 | 8 failures every run (7 in `IntegrationTests.Tests`, 1 in `WorkerIntegrationTests.Tests`), even after #3259. Not a required check; report only. |
| `dotnet test` without `--framework` (all frameworks in parallel) | Extra failures in self-diagnostics and integration tests that pass when each framework runs alone. **Never run the full suite in parallel.** |
| `ReportsFeaturesSeen` | **Passes.** Fixed upstream by #3260 (gotcha 2 is resolved). |

## 5. CI workflows

| Workflow | Trigger | Purpose | Required to merge? |
|---|---|---|---|
| `.github/workflows/build-and-test-SHIM.yml` | Push and PR to `main`, `develop`, `master`; manual dispatch | Restore, build, and test across the matrix: ubuntu net8.0–net11.0 and windows net8.0–net11.0 plus net462–net481. Retries failed tests. | Yes, all legs except net11.0. |
| `.github/workflows/sanity.yml` | Push and PR to `main`; manual dispatch | Builds 5 solutions: Everything, ProjectsForSigning, Logging, BASE, and WEB. | Yes |
| `.github/workflows/codeql-csharp.yml` | Push and PR to `main`, `develop`, `master`; weekly (Saturday 07:22 UTC) | CodeQL C# analysis using `.github/codeql/codeql-config.yml` | Yes (`Analyze (csharp) (./Everything.sln)`) |
| `.github/workflows/stale.yml` | Daily cron (05:37 UTC), manual dispatch | Stale bot (§10) | — |
| Internal: `.pipelines/pipeline.user.windows.official.yml` and `.buddy.yml` | Internal (Azure DevOps or CloudBuild) | Official signed build: restore, build, pack, test via the `.pipelines/0*_*.cmd` scripts. CredScan, BinSkim, and PoliCheck must pass. | Release path; not visible on PRs. |

## 6. Branch rules

- **Default branch:** `main`. There is also a `2.x` branch for 2.x servicing, with its own ruleset.
- **Rulesets** (from `GET /repos/.../rules/branches/main`; the classic protection endpoint returns 404, because protection is set through rulesets):
  - **`microsoft-production-ruleset`** (organization level): no deletion, no force-push. PRs require 1 approval, code-owner review, approval of the last push, and extra approval for unattributed changes.
  - **`Application Insights Ruleset`** (repo level; default branch plus `develop`):
    - The same PR rules as the organization ruleset.
    - **Strict required status checks.** All 16 listed in the YAML; the branch must be up to date.
    - **Copilot code review** (not on push, not on drafts).
  - **`Application Insights 2.x Ruleset`** (repo level; `refs/heads/2.x`): no deletion, no force-push, PR required, required checks, and Copilot code review.
  - **Bypass actors:** none listed.
- **Merge methods:** **squash only**. The repo allows merge, squash, and rebase in the ruleset, but the repo settings permit only squash. Auto-merge is enabled, and branches are deleted on merge.
- **Gap:** the rulesets require a code-owner review, but **the repo has no CODEOWNERS file**, so that requirement doesn't take effect.

## 7. Release process

- **Versioning:** `.props/_GlobalStaticVersion.props` holds `SemanticVersionMajor`, `Minor`, and `Patch`, currently 3.2.0, plus `SemanticVersionDate`. Changing the minor version requires updating the date as well. Nightly and prerelease build numbers are derived from the date.
- **Changelog:** `CHANGELOG.md` has a `## Unreleased` section with one line per change linking the issue or PR, which becomes `## Version x.y.z` at release. The PR template requires a CHANGELOG line.
- **How a release is cut:**
  1. The internal official pipeline (`.pipelines/*official.yml`, signing profile `external_distribution`) builds, packs `ProjectsForSigning.sln`, and generates `releaseMetaData.xml` (`.scripts/release_GenerateReleaseMetadata.ps1`).
  2. The packages are signed, then audited with `release_NupkgAudit.ps1`.
  3. They're uploaded to NuGet (`release_UploadToNuGet.ps1` with an API key, or the internal release pipeline; which one is **UNVERIFIED**).
  4. A GitHub release is created from the metadata (`release_MetaDataToReleaseNotes.ps1`).
  5. After a stable release, `.scripts/tool_FinalizePublicApi.ps1` merges `Unshipped` into `Shipped`.
- **Who releases:** approvers. Recent GitHub releases were published by harsimar, mattsains-msft, and rajkumar-rangaraj.
- **Cadence:** 3.0.0-beta1 (2025-12-05), 3.0.0 (2026-02-04), 3.1.0 (04-02), 3.1.1 (05-08), 3.1.2 (05-28), 3.2.0 (10-12). That's roughly a minor release every 2–6 months, with patches as needed. The last 2.x release was 2.23.0 (2025-02-19).

## 8. API compatibility tooling

- **Tool:** `Microsoft.CodeAnalysis.PublicApiAnalyzers` 3.3.4, referenced in `.props/Product.props`. It runs during build and fails on API drift in Release builds.
- **Files:** `.publicApi/<Assembly>.dll/<tfm or Stable>/PublicAPI.{Shipped,Unshipped}.txt`, covering 5 assemblies.
- **To change the API intentionally:** add the entries to `PublicAPI.Unshipped.txt` in the same PR, and tick "Changes in public surface reviewed" in the PR template. `Shipped.txt` changes only via `tool_FinalizePublicApi.ps1` at release time, which is human-only.
- **Breaking-change policy:** breaking changes are documented in the CHANGELOG (prefixed **Breaking change:**), `BreakingChanges.md`, and `MigrationGuidance.md`. 3.x shipped several deliberately. There's no package-validation or ApiCompat baseline against the previous NuGet version, which is a **gap**. Any removal or rename of a public API needs a design note approved by an approver.
- **Strong naming:** `.props/_Signing.props` uses `.keys/*.snk`, and signing is required.

## 9. CODEOWNERS

**None.** There's no `CODEOWNERS` file at the root, in `.github/`, or in `docs/`, and `GET /codeowners/errors` returns 404. The rulesets' `require_code_owner_review: true` therefore has no effect. A planned fix adds a CODEOWNERS file that assigns the approvers (or `@microsoft/<team>`) to `/.github/`, `/.pipelines/`, `/.props/`, `/.publicApi/`, `/.keys/`, and `/.scripts/release_*`.

## 10. Stale bot and issue automation

- **Configuration:** `.github/workflows/stale.yml` (actions/stale v11.0.0; since #3127 on 2026-02-20):
  - Issues go stale after **20 days** and close **7 days** later.
  - PRs go stale after 7 days and close 7 days later.
  - Exempt: any milestone, and the labels `keep-open` and `needs-triage` (issues) or `keep-open` (PRs).
  - Up to 400 operations per run.
- **Before 2026-02-20:** 300 days to stale, then 7 days to close.
- **Implication for the agent workflow:** in shadow mode the triage agent adds no labels. An approver decides whether to add `needs-triage` (or a milestone) to new issues; otherwise unanswered new issues can be closed in 27 days.
- **Issue templates:** bug, feature, docs, and auto-instrumentation, plus three that redirect to other teams (Azure Functions, Profiler, Snapshot Debugger). These support rubric rule R2.
- **Other automation:** dependabot covers **GitHub Actions only**, daily with a 7-day cooldown. NuGet dependencies aren't covered, so bumps are manual.

## 11. Security and compliance

- `SECURITY.md` is the standard Microsoft MSRC policy; R-SEC points to it.
- CodeQL runs on PRs and weekly (a required check).
- The internal pipeline runs CredScan, BinSkim, and PoliCheck (fail on error), configured in `.config/tsaoptions.json`.
- Assemblies are strong-name signed and packages are Authenticode-signed (`external_distribution`).
- The Microsoft CLA policy service is assumed, as in all `microsoft/` repos (UNVERIFIED on this repo).

## 12. Never touch (agent hard limits)

These hold even when an issue asks for them.
- **Signing and release:** `.keys/**` (strong-name keys), `.props/_Signing.props`, `.pipelines/**`, `.scripts/release_*`, `.scripts/sdl_*`, `.config/tsaoptions.json`.
- **Versioning:** `.props/_GlobalStaticVersion.props` (version and date), and `.publicApi/**/PublicAPI.Shipped.txt`.
- **CI and security posture:** `.github/workflows/**` and `.github/dependabot.yml`. Changes here need an approver's explicit permission and review.
- **Package sources and policies:** `NuGet.config`, `LICENSE`, `SECURITY.md`.
- **Out-of-repo actions:** the `2.x` branch (2.x gets no fixes under R8b), repo settings, rulesets, secrets, and releases.
- **Agent workflow governance:** `docs/agents/**`. Only an approver changes it or approves a change to it. Coder and verifier agents don't edit their own rubric.
- **Tests:** never delete or skip a test to make CI pass, including `ReportsFeaturesSeen`. Report it instead.

## 13. Triage rubric applicability

**The rubric applies as is:** [triage-rubric.md](../triage/triage-rubric.md) v3.1. The [go-live gate](../triage/go-live-gate.md) (shadow mode, then 80% agreement over 30 live issues) applies here first.

## 14. Gaps and open questions

1. **The net472, net480, and net481 required checks run no tests.** The shipped packages have no net472/net48x build output (checked 2026-12-04), so the proposal is to remove the three legs and their required checks. An approver makes the ruleset change.
2. **CODEOWNERS is missing**, while the rulesets require code-owner review.
3. **CI hides retried tests.** The `Test` step has `continue-on-error: true`; tests that pass on retry, test-host crashes, and missing result files do not fail the job. Tracked in [#3267](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3267). Until this is fixed, no agent code PR is merged (see `docs/design.md`, *Agent workflow status*).
4. **net11.0 integration tests fail on Windows with .NET SDK 11.0.100** (8 tests, every run, at `05597ac8`), and CI needed retries on that leg. net11.0 support is new in "Unreleased" (#3250) and isn't a required check yet.
5. **Flaky test:** `SelfDiagnosticsEventListener_EventSourceSetup_LowerSeverity` (net10.0, net462). It is on the known-flaky list of the full gate. Its tracking issue is [#3266](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3266).
6. **The NuGet publishing step** (internal pipeline versus `release_UploadToNuGet.ps1`) and the internal pipeline's name are UNVERIFIED.
7. **No package-validation or ApiCompat baseline** exists against the last shipped version.
8. **Dependabot covers GitHub Actions only.** NuGet dependency bumps are manual (rule R3a covers vulnerable direct dependencies).
