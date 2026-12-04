# Triage go-live gate

This gate controls how the triage agent (`.github/agents/triage.md`) moves from recommendations to
public actions on `microsoft/ApplicationInsights-dotnet`. The rules are in
[triage-rubric.md](./triage-rubric.md). The current mode is in `docs/design.md`, section *Triage*.
Only an approver (see *Approvers* in `docs/design.md`) changes the mode.

## Stage 0: shadow mode (current)

1. For each new issue, the agent writes its recommendation **to the GitHub Projects board only**
   (while no board is configured, to the assistant only). R-SEC issues get no recommendation fields.
   It sets these fields: *Triage action*, *Rule* (for example `R6`), *Flags* (for example `flag-approver`,
   `link-related`, `agent-suitable`), and *Reason* (one line).
2. **The agent takes no public action.** It posts no comments and does not label, close, assign, or
   post the redirect message. Every card goes to *Waiting on approver*.
   - **The one exception is R-SEC.** For a suspected vulnerability in the SDK's own code, the agent
     first notifies an approver privately (on the board, or through the assistant when no board is
     configured). As soon as that handoff succeeds, it posts the exact SECURITY.md message, with no
     other text. It does not wait for the approver's decision, because a delay could expose users.
3. **An approver decides** and takes the action. The card records the decision, and the reason when it
   differs from the recommendation. This record is the override log.
4. **Agreement** means that the approver's final action is the same as the recommended action.
   Each issue is scored once, at the approver's decision.

## Graduation

The agent can graduate when agreement is **80% or more over 30 live issues**.

- Count the 30 issues from the start of shadow mode. Each rubric change starts the count again.
- R-SEC and R8b-x issues do not count toward the 30.
- Graduation is an approver's decision. Meeting the number makes the agent eligible. It does not change the
  mode automatically.
- At 30 issues, 80% (24 of 30) has a 95% confidence interval of about 63% to 90%. Also report the
  agreement for each rule, so that one strong rule cannot hide a weak rule.

## Permanently human-only

These limits stay after graduation, in every mode:

- **R-SEC** (a suspected vulnerability in the SDK's own code). The agent notifies an approver
  privately. After that handoff succeeds, it posts the exact SECURITY.md message, with no other text,
  and stops. Every later step belongs to an approver.
- **R8b-x** (a 2.x crash in a broad default configuration, in the 3.x era). The agent only flags
  the issue to an approver privately.
- **R-BOT and R-BOT-x** (bot or compliance tickets). The agent never closes a compliance ticket
  without a merged fix or an approver's approval. Requests for an exception, attestation, or
  suppression go to *Waiting on approver*.

## Tracked during shadow mode

- Disagreement for each rule.
- How often the DEM modifier fires.
- How often `link-related` is used.
- How often the R7 14-day close would fire.

Some rules have no history to test them: R-SEC, R8b, R8b-x, R11, R12, DEM, R3a, R4-x, R-BOT,
R-BOT-x, and R-EMPTY. Their first live data comes from shadow mode. Until then,
[`test_rubric.py`](./test_rubric.py) covers them with synthetic issues.
