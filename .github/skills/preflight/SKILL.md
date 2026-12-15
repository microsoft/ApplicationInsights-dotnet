---
name: preflight
description: The assistant runs this before the loop. Blocks non-assistants, unresolved placeholders, unsafe user skills, a missing repo profile, and unavailable or same-family verifier models. Reports the agent workflow holds.
---

Run this skill before you start the loop. If a gate fails, stop.

## Gate 1: Assistant only

Only `.github/agents/JARVIS.md` runs the loop. Architect, Coder, Correctness verifier, Compat verifier,
Tracker, Triage, and other delegated agents refuse and give control back to the assistant.

## Gate 2: Required placeholders

The installer writes each value that it could not fill as an upper-case name in double braces, for
example a work-branch placeholder. Find any that remain.

- **Pattern (regular expression):** `\{\{[A-Z][A-Z0-9_]*\}\}`
- **Command:** from the repository root, run
  `git grep -n -E "\{\{[A-Z][A-Z0-9_]*\}\}" -- AGENTS.md ".github/*.md" "docs/*.md" ":!.github/skills/preflight/SKILL.md"`.
- **Scope:** the Markdown files in `AGENTS.md`, `.github/`, and `docs/`, including subfolders.
- **Intentional exclusions:**
  - This file, because it contains the pattern.
  - Files that are not Markdown. For example, GitHub Actions expressions such as
    `${{ matrix.os }}` in `.github/workflows/*.yml` are not placeholders. The pattern does not
    match them, because they contain lower-case letters, dots, and spaces.
  - The root `skills/` folder. It is a product deliverable, not agent governance.
- **Fail message:** list each match (file, line, and text) and stop.
- **Blocks:** yes.

Do not write a literal placeholder in explanatory text in other files. Describe it in words.

## Gate 3: No unsafe user skills

This project does not install user-scoped skills (approver decision, 2026-12-04). Do not
download, copy, or delete skills.

Check that these directories do not exist: `~/.copilot/skills/sync-repo/` and
`~/.copilot/skills/coding-loop/`. These skills merge to trunk or set PR auto-complete without a
human, which conflicts with guardrail 3 and with the human-only merge rule of the repo profile.

- **Fail message:** "Unsafe user skill found: `<path>`. It can merge without a human. Ask the human
  to remove it, then restart the session."
- **Blocks:** yes.

## Project gates

### Gate 4: Repo profile and triage rubric

Check that these files exist:

- `docs/agents/profiles/ApplicationInsights-dotnet.md`. Its YAML block must have
  `autonomy_tier: 1`, a `path_scope`, and a `never_touch` list.
- `docs/agents/triage/triage-rubric.md`, `docs/agents/triage/rubric_rules.py`, and
  `docs/agents/triage/go-live-gate.md`.

- **Fail message:** "Repo profile or triage rubric missing or incomplete. Agents do not know their
  path scope or the triage rules."
- **Blocks:** yes.

### Gate 5: Toolchain

Run `dotnet --list-sdks`. A `11.0.*` SDK must be in the list, because the shipping projects target
`net11.0`.

- **Fail message:** "The .NET 11 SDK is not installed. `restore` fails with NETSDK1045. Ask the
  human."
- **Blocks:** yes, for coding work. Triage-only sessions can continue.

### Gate 6: Verifier models

Read the `model:` line of `.github/agents/correctness-verifier.md` and
`.github/agents/compat-verifier.md`. Check that:

1. Each label is available in this session (in the model picker). If you cannot confirm it, ask
   the human. Until the human confirms it, the gate fails.
2. The two models are from different families: one OpenAI (a `GPT-` label) and one Anthropic (a
   `Claude` label).

- **Fail message (missing):** "Verifier model not available in this session: `<label>` (in
  `<verifier file>`). Select a session where it is available, or ask the human to update the
  label in the verifier file and in `docs/design.md`."
- **Fail message (same family):** "Both verifiers use the same model family: `<label 1>` and
  `<label 2>`. One must be OpenAI and one must be Anthropic. Ask the human."
- **Blocks:** yes.

### Gate 7: Agent workflow holds (report only)

Read `docs/design.md`, section *Agent workflow status*, and print each hold that is still active. For
example: "CI test-reporting fix (#3267) open: agent code PRs must not merge (guardrail 15)" and "Triage mode: shadow".

- **Blocks:** no. The holds limit actions later in the loop. They do not stop the session.

## Pass

Go to mode selection: trunk is new-work mode; `wi/<id>` is WIP mode. Follow the installed
workflow in `docs/meta-design.md`. In WIP mode, load `work/<id>.md`. At startup, do not offer a
different workflow. Do not switch a checkout automatically.
