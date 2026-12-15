# Design

Project facts for the agents. Keep this file current and short. Put planned work in
`docs/backlog.md`. The repo profile
[`docs/agents/profiles/ApplicationInsights-dotnet.md`](agents/profiles/ApplicationInsights-dotnet.md)
has the full evidence (CI, rulesets, release process) and the authoritative path scope.

## Repository operations

- **Trunk:** `main`. Fallback if `git symbolic-ref --short refs/remotes/origin/HEAD` fails: `main`.
  The `2.x` branch is for 2.x servicing. Agents never work on it.
- **Merges:** the human merges. The repository allows squash merges only. Rulesets require a PR,
  one approval, approval of the last push, and 16 status checks (see the repo profile, section 6).
- **CI:** `.github/workflows/build-and-test-SHIM.yml` (build and test matrix), `sanity.yml` (builds 5
  solutions), `codeql-csharp.yml`, and `stale.yml`. The official signed build and the release run in
  an internal pipeline (`.pipelines/`). Agents never change these files.
- **Generated or acquired artifacts (guardrail 5):**
  - `NETCORE/src/Shared/Vendoring/**`: vendored from OpenTelemetry. Synced from upstream; never
    edited by hand.
  - `.publicApi/**/PublicAPI.Shipped.txt`: changed only by `.scripts/tool_FinalizePublicApi.ps1` at
    release time.
  - `bin/`, `obj/`, and `TestResults/`: build output, ignored by git.
- **Root `skills/` folder:** `skills/applicationinsights-setup/` is a product deliverable for
  customers (see `AGENTS.md`). It is not agent governance, and it is not a user-scoped skill.
- **Workflow:** `worktree`. Each work item has a kebab-case `<id>` in the form `<N>-<short-name>`,
  where `<N>` is its GitHub issue. The item has a linked worktree on branch `wi/<id>` and a record
  `work/<id>.md`.
  - **Working root:** `../ApplicationInsights-dotnet-wt/<id>`, relative to the main checkout (the
    sibling `<main-checkout-name>-wt/<id>` directory). Create it with native Git from the main
    checkout: `git worktree add -b wi/<id> ../ApplicationInsights-dotnet-wt/<id> origin/main`.
  - There is no helper script. Never switch the main checkout to an item branch. The main checkout
    often has unrelated uncommitted work.
- **Startup and preflight:** the assistant (JARVIS) owns startup. It runs
  `.github/skills/preflight/SKILL.md`.

## System overview

The Application Insights SDK for .NET. It ships these NuGet packages:

| Package | Folder | Targets |
|---|---|---|
| `Microsoft.ApplicationInsights` | `BASE/` | `net8.0`–`net11.0`, `netstandard2.0`, `net462` |
| `Microsoft.ApplicationInsights.AspNetCore` | `NETCORE/src/Microsoft.ApplicationInsights.AspNetCore` | `net8.0`–`net11.0` |
| `Microsoft.ApplicationInsights.WorkerService` | `NETCORE/src/Microsoft.ApplicationInsights.WorkerService` | `net8.0`–`net11.0` |
| `Microsoft.ApplicationInsights.Web` | `WEB/Src/Web` | `net462` |
| `Microsoft.ApplicationInsights.NLogTarget` | `LOGGING/src/NLogTarget` | `net8.0`, `net462` |

Version 3.x is built on OpenTelemetry and the Azure Monitor exporter. Version 2.x is in maintenance on
the `2.x` branch and gets no new fixes (triage rule R8b).

## Architecture

- `BASE` is the core. It keeps the 2.x `TelemetryClient` API surface as a shim over OpenTelemetry.
- `NETCORE` and `WEB` add host integration (dependency injection, ASP.NET Core, ASP.NET classic
  modules) on top of `BASE`.
- `NETCORE/src/Shared` is shared source for AspNetCore and WorkerService, included through
  `Shared.projitems`.
- See `docs/concepts.md` for the mapping between Application Insights and OpenTelemetry concepts.

## Key components

- `BASE/src/Microsoft.ApplicationInsights`: `TelemetryClient`, `TelemetryConfiguration`, telemetry
  item types, self-diagnostics (`Extensibility/Implementation/Tracing/`), and Statsbeat feature
  metrics (`Internal/`).
- `NETCORE/src/Shared/Extensions`: `AddApplicationInsightsTelemetry` and
  `ApplicationInsightsServiceOptions`.
- `LOGGING/src/NLogTarget`: the NLog adapter.

## Dependency direction

`NETCORE` → `BASE`; `WEB` → `BASE`; `LOGGING` → `BASE`. `BASE` depends on OpenTelemetry and
`Azure.Monitor.OpenTelemetry.Exporter`. Nothing in `BASE` depends on a host package.

## Build and verification

- **Toolchain:** the .NET 11 SDK and the .NET 8, 9, 10, and 11 runtimes. The shipping projects target
  `net11.0`, so an older SDK fails with NETSDK1045. There is no `global.json`. Windows is necessary
  for `net462`.
- **Commands and gates:** the Commands table in `.github/copilot-instructions.md`, and the recipes
  `.github/skills/build-test/SKILL.md` (fast) and `.github/skills/build-test-full/SKILL.md` (full).
- **Evidence:** a verifier reports each command with its result. The Tracker reads CI per job. Until the CI
  test-reporting fix ([#3267](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3267)) is done (see *Agent workflow status*), the `Test` step of CI shows green even when tests fail; read the `Retry tests` log.
- **Strong naming:** `.props/_Signing.props` signs all assemblies with `.keys/*.snk`. Never change it.

## Cross-cutting concerns

- **Configuration and secrets:** the connection string comes from configuration or the
  `APPLICATIONINSIGHTS_CONNECTION_STRING` environment variable. Never commit a connection string.
- **Telemetry:** use OpenTelemetry only for telemetry.
- **Self-diagnostics:** `EventSource` and the file-based self-diagnostics module
  (`troubleshooting/Readme.md`).
- **Security reports:** `SECURITY.md` (MSRC). Triage rule R-SEC.

## Conventions

- C#, `LangVersion` `preview`, central package management (`Directory.Packages.props`).
- Language rules: `.github/instructions/dotnet.instructions.md`.
- Public API tracking: `.publicApi/`. Changelog: `CHANGELOG.md`, `## Unreleased`.
- PRs follow `.github/PULL_REQUEST_TEMPLATE.md`. Agent PRs replace its first line with `Fixes #N`
  (guardrail 14).

## Agent constraints

- **Form of address:** "Raj".
- **Autonomy tier:** Tier 1 (owned repository, full loop). The human approves designs and merges.
- **Path scope and limits:** the YAML block of the repo profile is authoritative:
  `path_scope.include`, `path_scope.exclude`, `never_touch`, and `human_only_actions`
  (guardrail 13).
- **Models:**
  - Only the two verifiers are pinned, so that they always use different model families (approver
    decision, 2026-12-04):
    - Correctness verifier: `GPT-6.2 Sol (copilot)` (OpenAI).
    - Compat verifier: `Claude Opus 5.5 (copilot)` (Anthropic).
  - When a new model ships, update both labels here and in the `model:` line of
    `.github/agents/correctness-verifier.md` and `.github/agents/compat-verifier.md`. Preflight
    gate 6 checks them.
  - JARVIS, Architect, Coder, Tracker, and Triage have no pinned model. They use the model that is
    selected for the session. A change of a verifier model needs an approver.
- **Verifiers:** the Correctness verifier and the Compat verifier (compatibility and risk) must both
  pass the same revision. Each reports only blocking findings. An approver's overrules of a
  verifier are recorded in the work record.
- **Package source (local restores):** local machines cannot reach `api.nuget.org` (TLS fails).
  Every local `restore` uses the internal mirror `https://packagefeedproxy.microsoft.io/nuget/v3/index.json` with
  `--source` (approver decision, 2026-12-05). Verified in run 2 (#3267): restore exit 0. Never edit
  `NuGet.config` for this, and never fall back to `api.nuget.org`. CI is not changed. If the mirror
  fails, stop and report the exact error.
- **Metrics:** `docs/agents/scripts/work_metrics.py` computes the metrics of a work item from the
  Copilot session logs and the PR. The output stays outside the repository
  (`$FACTORY_METRICS_DIR`, else `~/.factory-metrics`). Baseline: runs 1 (#3112) and 2 (#3267).
- **Pushes and PRs:** the first push of a work item is pre-approved when both verifiers passed the
  same revision (approver decision, 2026-12-14). The assistant opens each PR as a **draft**. Only an
  approver marks a PR ready for review and merges.
  - **Escalation list:** if the change touches one of these paths, the assistant asks an approver
    before the first push: `.github/**`, `.pipelines/**`, `.scripts/**`, `.publicApi/**`, `Directory.Build.props`,
  `Directory.Packages.props`, `NuGet.config`, `AGENTS.md`, `docs/design.md`, `docs/meta-design.md`.
- **Approvers:** rajkumar-rangaraj, harsimar, mattsains-msft. Only an approver can approve the first
  push of an escalated work item, mark a PR ready for review, merge, graduate triage from shadow mode, change
  the known flaky tests list or the quarantined tests list, approve an issue that an agent creates
  (guardrail 14), post the R-SEC message, or do the follow-up of R-SEC, R8b-x, and R-BOT-x. The historical
  maintainer list in section *Triage* gives no approval rights.
- **No user-scoped skills:** this project installs no skills in `~/.copilot/skills/` (approver
  decision, 2026-12-04). Preflight gate 3 blocks `sync-repo` and `coding-loop`.
- **No local run or liveness mechanism.** This is a library. Agents do not start or restart an
  application.

## Agent workflow status

The agents read this section. Only the human changes it.

| Hold | Status | Effect |
|---|---|---|
| The CI test-reporting fix: the CI `Test` step must fail when tests fail, and retried failures must be visible. Issue: [#3267](https://github.com/microsoft/ApplicationInsights-dotnet/issues/3267). Today `continue-on-error: true` hides tests that pass on retry, test-host crashes, and missing result files. | **Open** | No agent code PR is merged (guardrail 15). The human records here when it is done. |

## Triage

The agents read this section. Only the human changes it.

- **Mode:** `shadow`. This is stage 0 of the go-live gate
  ([`docs/agents/triage/go-live-gate.md`](agents/triage/go-live-gate.md)).
  Graduation needs 80% or more agreement over 30 live issues, and an approver's decision. R-SEC
  and R8b-x stay human-only permanently.
- **Rubric:** v3.1, [`docs/agents/triage/triage-rubric.md`](agents/triage/triage-rubric.md),
  applied by `docs/agents/triage/rubric_rules.py evaluate`.
- **Maintainers (historical)**, used only by rule R0 and the triage-time view. Being on this list
  gives no approval rights (see *Approvers* in section *Agent constraints*): TimothyMothra, rajkumar-rangaraj,
  cijothomas, harsimar, mattsains-msft, xiang17, pharring, mic-max, Yun-Ting, SergeyKanzhelev,
  reyang, Dmitry-Matveev, verdysh, cartersocha, zakimaksyutov.
- **Project board:** not created yet. Until the human adds the board owner,
  project number, and field IDs here, Triage returns its recommendations to the assistant only.
- **Stale bot:** `stale.yml` closes issues after 20 + 7 days, unless they have a milestone or the
  label `keep-open` or `needs-triage`. In shadow mode, Triage does not add labels. The human decides
  whether to add `needs-triage` to new issues.
