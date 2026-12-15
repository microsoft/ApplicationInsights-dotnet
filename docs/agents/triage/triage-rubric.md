# Triage rubric for microsoft/ApplicationInsights-dotnet

- **Version:** 3.1, approver decision, 2026-12-02. The R-SEC exceptions were confirmed on 2026-12-04.
- **Rule engine:** [`rubric_rules.py`](./rubric_rules.py) applies these rules.
  [`test_rubric.py`](./test_rubric.py) tests them. This document and the engine must agree.
- **Mode:** shadow. See [go-live-gate.md](./go-live-gate.md). The triage agent only recommends. A
  approver decides and acts. "An approver" means anyone in the *Approvers* list in
  `docs/design.md`, section *Triage*.

The rubric is an ordered list. **The first rule that matches decides the action.** The *DEM* modifier
can then raise the action. The triage agent extracts the features and the judgment flags from what
was visible when the issue was filed. The engine applies the rules. The agent never applies them
itself.

## Actions

| Action | Meaning |
|---|---|
| fix now | Accept for the current milestone. Send to the architect. |
| fix later | Accept into the backlog with the area label. There is no milestone commitment. |
| park | Valid, but not scheduled. Say that it is not committed. |
| request info | Ask for a minimal repro, the SDK version, the target framework, and the configuration. If there is no reply in 14 days, close politely and invite the reporter to reopen with details. |
| answer and close | Answer, link the docs or the owning repository, and close. |
| decline | Explain why the request will not be done, give the alternative (usually 3.x or OpenTelemetry), and close. |
| escalate to approver | Stop and notify an approver privately. Used by R-SEC and R8b-x. For R-SEC, the approver posts the exact SECURITY.md message. Every later step is human-only. |
| route to tracker agent | A bot or compliance finding (R-BOT). The tracker opens a work item, and the fix goes through the coder and the two verifiers. |
| waiting on approver | Put the card in *Waiting on approver*, with no other action (R-BOT-x). |
| out of scope | Not a triage decision. Route to the backlog or the architect without a triage label. |

## Tags

| Tag | Meaning |
|---|---|
| `agent-suitable` | A good candidate for the coder agent. |
| `post-redirect` | Post the 3.x redirect message (see R8b). Every 2.x issue in the 3.x era gets this tag, whichever rule matches, except R-SEC. |
| `approver-posts-security-message` | The agent posts nothing. The assistant shows an approver the exact R-SEC message to post. |
| `no-close-without-fix-or-approver` | Never close without a merged fix or an approver's explicit approval. |
| `flag-approver` | Add the card to *Waiting on approver* without changing the action. |
| `link-related` | Post a link to the related issue, then apply the action of the rule that matched. |
| `human-only`, `private` | The agent does only the listed step. An approver does everything else. |

## Judgment flags

The triage agent sets each flag to `yes` or `no` from the triage-time text. If it is not sure, it uses
`no` and says so in the reason.

| Flag | Meaning |
|---|---|
| `j_sdk_vuln` | A suspected vulnerability in this repository's own code. |
| `j_bot_compliance` | A bot or a compliance or policy service filed the issue. |
| `j_compliance_exception` | The bot or compliance ticket asks for an exception, attestation, or suppression, not a fix. |
| `j_empty_body` | The body is empty or deleted. |
| `j_duplicate` | The same root cause as a tracked issue, **confirmed**. "Related to #N" is not enough. |
| `j_related` | The issue refers to a related issue that should be linked. |
| `j_external` | The root cause is outside this repository. |
| `j_direct_dep_cve` | A CVE in a package that the SDK references directly, or a CVE that blocks restore or build. This flag fires R3a on its own. |
| `j_default_surprise` | A 3.x question that shows unexpected default behavior, cost, or data volume. |
| `j_by_design` | A documented default, an existing option, or the reporter's own code or configuration. |
| `j_intentional_3x_change` | An intentional 3.x change in the [appendix](#appendix-intentional-3x-changes). |
| `j_old_version` | A 2.x report against a 2.x version that is years out of date. |
| `j_upstream`, `j_large_change` | For 3.x bugs: the root cause is upstream, or the fix needs a large change or a design change. |

## Rules

| Order | ID | Condition | Action |
|---|---|---|---|
| 1 | **R-SEC** | Suspected vulnerability in the SDK's own code | Return the issue number and rule ID to the assistant; an approver posts the exact SECURITY.md message; stop (**human-only**) |
| 2 | R-BOT-x | Bot or compliance ticket that asks for an exception, attestation, or suppression without a fix | waiting on approver |
| 3 | R-BOT | Bot, compliance, or policy-service finding | route to tracker agent; never close without a merged fix or an approver's approval |
| 4 | R0 | Filed by a maintainer | out of scope |
| 5 | R-EMPTY | Empty or deleted body | answer and close |
| 6 | R1 | Confirmed duplicate (same root cause) | answer and close |
| 7 | R2 | Root cause outside this repository, except a direct-dependency CVE (R3a) or a reproduced 3.x upstream bug (R6b) | answer and close, with a redirect |
| 8 | R3a | CVE in a direct dependency, or a CVE that blocks restore or build | fix now + `flag-approver` |
| 9 | R3 | Transitive dependency CVE, or scanner report | answer and close |
| 10 | R4-x | 3.x question that shows unexpected default behavior, cost, or volume | fix later + `flag-approver` |
| 11 | R4 | How-to or usage question | answer and close |
| 12 | R5 | By design, an existing option, user configuration, or an intentional 3.x change | answer and close |
| 13 | R6b | 3.x bug with a repro, and an upstream root cause or a large change | fix later |
| 14 | R6 | 3.x bug with a repro | fix now |
| 15 | R-OLD | 2.x report against a very old 2.x version, before the 3.x era | answer and close (ask to upgrade) |
| 16 | R8b-x | 2.x crash in a broad default configuration, in the 3.x era | escalate to approver (**human-only**) |
| 17 | R8b | 2.x issue of any type, in the 3.x era | decline + `post-redirect` |
| 18 | R7 | Bug without a repro or enough detail | request info (close after 14 days) |
| 19 | R11 | 3.x docs, migration, packaging, or parity gap | fix later + `agent-suitable` |
| 20 | R12 | Docs or sample issue, not 3.x | fix later + `agent-suitable` |
| after | DEM | 3.x issue with demand of 20 or more | at least fix later + `flag-approver` |

If no rule matches, the engine returns `unmatched (human triage)`, and an approver decides.

**Eras** come from the issue creation date: before 2023-01-01, 2023-01-01 to 2025-11-30, and the 3.x
era from 2025-12-01 (3.0.0-beta1 shipped on 2025-12-05).

## Rule details

### R-SEC: suspected vulnerability in the SDK's own code

- **Condition:** the reporter describes, or the agent suspects, a vulnerability in code that this
  repository ships. Examples are injection, a credential or PII leak in telemetry, and unsafe
  deserialization. A CVE in a third-party dependency is R3 or R3a.
- **Action:**
  1. Take no public action, and write nothing to any board: no *Reason*, no *Features*, and no
     other fields.
  2. Return the issue number and the rule ID to the assistant at once.
  3. The assistant shows an approver this exact message. The approver posts it, with no other
     text:

     > Thanks for reporting this. To protect users, please don't share further details here. Report suspected security vulnerabilities privately as described in [SECURITY.md](https://github.com/microsoft/ApplicationInsights-dotnet/blob/main/SECURITY.md) (MSRC). A maintainer has been notified.

  4. Stop. Labels, investigation, linked PRs, redirects, and closing are human-only. R-SEC never
     gets the `post-redirect` tag.

### R-BOT-x and R-BOT: bot, compliance, or policy-service tickets

- **R-BOT:** for a mechanical finding (a missing file, a license header, a package bump, or a
  pipeline setting in the repository), the tracker opens a work item. The fix goes through the coder
  and the two verifiers, and reaches an approver as a PR.
- **R-BOT-x:** a request for an exception, attestation, sign-off, or suppression without a code fix
  goes to *Waiting on approver*. The agent takes no other action.
- Never close a compliance ticket without a merged fix or an approver's approval.

### R0 and R-EMPTY

- **R0:** an issue that a maintainer filed is planned work, not incoming demand. Route it to the
  backlog or the architect. The maintainers are in the historical list in `docs/design.md`, section *Triage*.
- **R-EMPTY:** if the body is empty, deleted, or says "disregard", invite the reporter to reopen with
  details, and close.

### R1: confirmed duplicate

- **Condition:** the same root cause or request is already tracked, and that is **confirmed**. For
  example, the same stack trace, the same API and version range, or a maintainer-confirmed duplicate.
- **"Related to #N" is not a duplicate.** Set `j_related`. The agent links the related issue and
  continues down the list.
- **Action:** close as a duplicate and link the original.

### R2: root cause outside this repository

- **Condition:** another product or repository owns the behavior. Common owners:
  - The Azure Functions host or worker.
  - The Application Insights JavaScript SDK or snippet.
  - The Azure portal, alerts, or the ingestion service.
  - The Azure Monitor OpenTelemetry exporter (`Azure/azure-sdk-for-net`) or upstream OpenTelemetry.
  - Third-party libraries, for example Serilog sinks.
- **Not R2,** even when another owner is involved:
  - `j_direct_dep_cve` is `yes`. R3a applies: the SDK must bump its own direct reference.
  - A 3.x bug with a repro and `j_upstream` is `yes`. R6b applies: track it as fix later until
    the upstream fix ships.
- **Action:** explain briefly, link the owning repository or support channel, and close.

### R3a and R3: dependency CVEs

- **R3a, fix now + `flag-approver`:** a package that the SDK references directly is vulnerable, or the CVE
  blocks restore or build for consumers (for example, NuGet audit as an error). R3a fires on
  `j_direct_dep_cve`, whatever the issue type or severity. Bump the package and ship in the next
  patch.
- **R3, answer and close:** the CVE is in a transitive dependency, or the report is scanner noise.
  If the SDK is not affected, or the fix is a runtime update, explain and close. If the fix is
  already merged, point to the PR and the next release.

### R4-x and R4: questions

- **R4-x:** a 3.x question whose answer shows that a default surprises users in a costly way, for
  example unexpected billable telemetry, a jump in data volume, or a default that drops data. Answer
  the question. Accept a follow-up (a default change, an opt-out, or docs) as fix later, and flag
  an approver.
- **R4:** a how-to or a "why does it behave like this" question with no defect claim. Answer with a
  docs link or a code snippet, and close.

### R5: by design, existing option, user configuration, or intentional 3.x change

- **Condition:** the reported behavior is a documented default or an existing option, the reporter's
  own code or configuration causes it, or it is an intentional 3.x change in the
  [appendix](#appendix-intentional-3x-changes). Typical causes are sampling, the default log level
  (Warning), Live Metrics filters, the fixed backend schema, and a wrong connection string.
- **Action:** explain the default or the option, link the docs or the migration guide, and close.

### R6b and R6: 3.x bugs with a repro

- **Condition:** a non-maintainer reports a 3.x defect with a repro, a code pointer, or clear steps.
- **R6, fix now:** accept for the next 3.x patch or minor release.
- **R6b, fix later:** the root cause is upstream (OpenTelemetry, the Azure Monitor exporter, or the
  runtime), or the fix is a large change (about 500 lines or more, or a design change). Track and
  link the upstream issue.

### R-OLD, R8b-x, and R8b: 2.x issues

- **R-OLD:** before the 3.x era, a report against a 2.x version that is years out of date. Ask the
  reporter to upgrade, and close. In the 3.x era, R8b applies instead.
- **R8b-x:** a 2.x crash in a broad default configuration, in the 3.x era. Do not decline.
  Acknowledge it, say that a maintainer will review it, and escalate to an approver, who decides between a
  2.x servicing fix and the redirect.
- **R8b:** any other 2.x issue in the 3.x era. Decline and close, and always post the redirect
  message. Add a specific 3.x pointer if one is obvious:

  > Thanks for the report. Application Insights .NET SDK 2.x no longer receives fixes or new features; all development is on 3.x, which is built on OpenTelemetry and the Azure Monitor exporter. Please try 3.x using the [migration guidance](https://github.com/microsoft/ApplicationInsights-dotnet/blob/main/MigrationGuidance.md). If the problem still reproduces on 3.x, please open a new issue with a 3.x repro and we'll triage it.

- Every 2.x issue in the 3.x era gets `post-redirect`, whichever rule matches. The redirect is
  posted with the answer of that rule. R-SEC is the exception. For R8b-x, the approver posts the
  redirect if they decline a servicing fix.

### R7: bug without a repro or enough detail

- **Condition:** a defect claim with no repro, no configuration, or no versions, where the cause is
  not obvious. R8b is evaluated first, so 2.x reports in the 3.x era get the redirect instead.
- **Action:** ask for a minimal repro, the SDK and target framework versions, and the configuration.
  If there is no reply in 14 days, close with: "Closing for now since we couldn't reproduce this
  without more details. Please reopen or comment with a repro and we'll take another look." Use a
  label such as `needs-info`, so that the stale bot does not close the issue first.
- **Scope note:** R7 skips 2.x issues filed from 2023-01-01 to 2025-11-30. New issues are in the 3.x
  era, so this does not affect live triage.

### R11 and R12: docs and gaps

- **R11:** a 3.x issue about a missing migration path, a docs gap, a packaging problem, or a 2.x
  feature that is not yet in 3.x. Fix later, `agent-suitable`. Acknowledge it and link the migration
  guidance.
- **R12:** a broken link, a wrong sample, or a missing note in this repository's docs, not about 3.x.
  Fix later, `agent-suitable`.

### DEM: demand modifier

- **When:** after the first rule that matches, for 3.x issues, except R-SEC, R-BOT-x, R-BOT, R0, and
  R-EMPTY. Demand is reactions plus "+1"-style comments plus other commenters, and it must be 20 or
  more.
- **Effect:** raise park, decline, or request info to fix later, and always flag an approver. An answer and
  close is not raised, only flagged.
- **Re-check:** demand grows after triage, so re-check it on new reactions or comments.

## Appendix: intentional 3.x changes

A report about one of these changes is **R5** (answer and close, with a pointer to the relevant
section of [MigrationGuidance.md](../../../MigrationGuidance.md)). It is not R6, R6b, or R11. This
list summarizes MigrationGuidance.md on `main` as of 2026-12-02. **Update it when the guide changes.**

| Area | Intentional 3.x change |
|---|---|
| Packages | Not supported in 3.x: `WindowsServer.TelemetryChannel`, `DependencyCollector`, `EventCounterCollector`, `PerfCounterCollector`, `WindowsServer`, `Microsoft.Extensions.Logging.ApplicationInsights`, `Log4NetAppender`, `TraceListener`, `DiagnosticSourceListener`, `EtwCollector`, and `EventSourceListener`. Built-in collection or ILogger replaces some of them; the others are discontinued. |
| Telemetry modules | Removed: `DeveloperModeWithDebuggerAttached`, `FirstChanceExceptionStatistics`, `UnhandledException`, and `UnobservedException`. Resource detectors that emit `_APPRESOURCEPREVIEW_` replace the heartbeat and Azure metadata modules. |
| Extensibility | Removed: `TelemetryInitializers`, `TelemetryProcessors`, `TelemetryProcessorChainBuilder`, `TelemetrySinks`, `TelemetryChannels`, and `ApplicationIdProvider`. Use OpenTelemetry processors, or the "familiar API" alternative in the guide. |
| Configuration | `InstrumentationKey` is removed, and a connection string is **required**. `CreateDefault()` replaces `TelemetryConfiguration.Active`. `DeveloperMode` is removed. |
| Logging | ILogger scopes (`BeginScope`) are **off by default**. They need `IncludeScopes`. |
| Diagnostics | `EnableDebugLogger` is removed. Self-diagnostics writes to a file. It is **not connected to the Visual Studio output window or Diagnostic Tools**. |
| Sampling | The adaptive and fixed sampling processors and `EnableAdaptiveSampling` are removed. **Rate-limited sampling (`TracesPerSecond`) is on by default.** Set `SamplingRatio=1.0` to turn sampling off. Per-telemetry-type sampling is not supported. Logs follow the sampling decision of their trace (`EnableTraceBasedLogsSampler`). |
| Context | Some `TelemetryContext` and `ApplicationInsightsServiceOptions` members are removed or moved. See the "Telemetry Context" and "Changes to ApplicationInsightsServiceOptions" sections of the guide. |

**Exception:** if an intentional change causes unexpected cost or volume, R4-x applies (fix later
and flag an approver). An example is the `_APPRESOURCEPREVIEW_` metric.

## Change history

- **v3.1 review fixes, round 2 (2026-12-04):** R2 no longer matches a direct-dependency CVE
  (`j_direct_dep_cve`) or a reproduced 3.x upstream bug (`j_upstream`), so R3a and R6b apply.
- **v3.1 review fixes (2026-12-04):** in shadow mode, R-SEC takes no public action. The agent
  writes nothing to any board and returns only the issue number and rule ID to the assistant, which
  shows an approver the exact SECURITY.md message. R-SEC message is posted by an approver while
  triage is attended; revisit if triage is automated. The engine runs for maintainer-filed issues
  too, so R-SEC and R-BOT keep their precedence over R0. `link-related` now applies to every rule
  except R-SEC, R-BOT-x, R-BOT, R0, R-EMPTY, and R8b-x, as the *R1* section already says. The
  engine rejects a `created` value that is not a valid `YYYY-MM-DD` date.
- **v3.1 wording update (2026-12-04):** human approvals and actions go to "an approver" (anyone in
  the *Approvers* list in `docs/design.md`). Rule R0 keeps the historical maintainer list. Renamed:
  the action `escalate to Raj` to `escalate to approver`, `waiting on Raj` to `waiting on approver`,
  the flag `flag-raj` to `flag-approver`, `no-close-without-fix-or-raj` to
  `no-close-without-fix-or-approver`, and the board column to *Waiting on approver*. The rules, their
  order, and their conditions are unchanged, so the go-live count does not restart.
- **v3.1 (2026-12-02; confirmed 2026-12-04):** R-SEC posts the exact SECURITY.md message, also in
  shadow mode, and then stops. R-BOT goes to the tracker agent, and R-BOT-x goes to *Waiting on
  approver*. R3a fires on `j_direct_dep_cve` alone. Every 2.x issue in the 3.x era gets `post-redirect`,
  except R-SEC.
- **v3 (2026-12-02):** added R3a, R4-x, R-BOT, R-EMPTY, and R-OLD. R1 needs a confirmed root cause.
  R5 covers intentional 3.x changes. Three rules that described pre-3.x eras were retired.
- **v2 (2026-12-02):** added R-SEC. R8b is policy and is evaluated before R7. R8b-x escalates
  broad-default 2.x crashes. R6b covers upstream or large fixes. R11 and R12 are fix later. R7 closes
  after 14 days. Added the DEM modifier.
