#!/usr/bin/env python3
"""Compute agent-workflow metrics for one work item from Copilot session logs.

Reads every Copilot session whose workspace.yaml names the work item's branch
(~/.copilot/session-state/<id>/events.jsonl), and optionally the PR from GitHub.
Writes <out>/<work item>.json and upserts one row in <out>/runs.csv.

Cost and token data stay outside the public repository: the default output
directory is $FACTORY_METRICS_DIR, else ~/.factory-metrics.

Usage:
  python docs/agents/scripts/work_metrics.py --branch wi/3267-ci-test-reporting --pr 3270
  python docs/agents/scripts/work_metrics.py --session <session id> [--until 2026-12-10T00:00Z]

Standard library only. Event facts (checked against real logs, 2026-12-14):
- A prompt from JARVIS to a subagent is a user.message with a top-level agentId.
  A message from the human has no agentId.
- subagent.started has the agentId and data.agentName of each subagent.
- subagent.completed has data.agentName, model, totalTokens, durationMs (strings).
- session.usage_checkpoint.data.totalPremiumRequests is cumulative per session.
- ask_user is a tool: tool.execution_start/complete with data.toolName / toolCallId.
- assistant.message without agentId has data.outputTokens (JARVIS's own output only;
  the logs give no per-call input tokens for JARVIS).
- A verify round is one staged revision. Each prompt to the Correctness verifier gives one
  round key: the hash labeled "fingerprint", else a labeled "revision" ID (also legacy short or
  "base+fingerprint" IDs), else the prompt itself. Other hashes in the prompt (base commit, HEAD,
  history) are ignored. Distinct keys count rounds, so clarifications and reruns of the same
  revision count once, and prompts without a fingerprint are still counted.
"""

import argparse
import csv
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone

VERIFIER = "Correctness verifier"
FINGERPRINT = re.compile(r"fingerprint[^0-9a-f\n]{0,60}\b([0-9a-f]{40})\b", re.I)
REVISION = re.compile(r"revision[^0-9a-f\n]{0,30}\b([0-9a-f]{7,40}(?:\+[0-9a-f]{7,40})?)\b", re.I)


def round_key(text, fallback):
    """One key per verifier prompt: the staged fingerprint, else a revision ID, else the prompt."""
    m = FINGERPRINT.search(text) or REVISION.search(text)
    return m.group(1).lower() if m else fallback
CSV_FIELDS = [
    "work_item", "branch", "pr", "sessions", "first_event", "last_event",
    "premium_requests", "subagent_tokens", "jarvis_output_tokens", "agent_time_min", "round_trips", "verify_rounds",
    "fresh_verifier_rounds", "human_messages", "human_asks", "asks_unanswered",
    "waiting_on_human_min", "aborts", "model_mismatches",
    "wall_clock_to_draft_h", "pr_created", "pr_merged", "first_review_h", "time_to_merge_h",
]


def ts(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def hours(a, b):
    return round((b - a).total_seconds() / 3600, 2)


def session_root():
    return os.path.join(os.path.expanduser("~"), ".copilot", "session-state")


def find_sessions(branch):
    found = []
    root = session_root()
    if not os.path.isdir(root):
        return found
    for sid in sorted(os.listdir(root)):
        ws = os.path.join(root, sid, "workspace.yaml")
        if not os.path.isfile(ws):
            continue
        with open(ws, encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.strip() == f"branch: {branch}":
                    found.append(sid)
                    break
    return found


def read_events(sid, until):
    path = os.path.join(session_root(), sid, "events.jsonl")
    events = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if until and o.get("timestamp") and ts(o["timestamp"]) > until:
                continue
            events.append(o)
    return events


def norm_model(label):
    label = re.sub(r"\(.*?\)", "", label or "").strip().lower()
    return re.sub(r"\s+", "-", label)


def pinned_models(repo):
    pins = {}
    agents = os.path.join(repo, ".github", "agents")
    if not os.path.isdir(agents):
        return pins
    for name in os.listdir(agents):
        with open(os.path.join(agents, name), encoding="utf-8") as f:
            text = f.read()
        m_name = re.search(r"^name:\s*['\"]?(.+?)['\"]?\s*$", text, re.M)
        m_model = re.search(r"^model:\s*['\"]?(.+?)['\"]?\s*$", text, re.M)
        if m_name and m_model:
            pins[m_name.group(1)] = norm_model(m_model.group(1))
    return pins


def analyze(sessions, until, pins):
    m = defaultdict(int)
    tokens_by_agent = Counter()
    models_used = set()
    mismatches = []
    first = last = None
    waits = []
    round_keys = set()
    for sid in sessions:
        events = read_events(sid, until)
        agent_names = {}
        ask_start = {}
        premium = 0
        for o in events:
            t, d = o.get("type"), o.get("data") or {}
            when = ts(o["timestamp"]) if o.get("timestamp") else None
            if when:
                first = when if first is None or when < first else first
                last = when if last is None or when > last else last
            if t == "subagent.started":
                agent_names[o.get("agentId")] = d.get("agentName")
            elif t == "subagent.completed":
                if str(d.get("cancelled")).lower() == "true":
                    m["aborts"] += 1
                name, model = d.get("agentName"), d.get("model")
                tokens_by_agent[name] += int(d.get("totalTokens") or 0)
                m["agent_time_ms"] += int(d.get("durationMs") or 0)
                models_used.add((name, model))
                pin = pins.get(name)
                if pin and model and norm_model(model) != pin:
                    mismatches.append({"agent": name, "pinned": pin, "actual": model})
            elif t == "session.usage_checkpoint":
                premium = max(premium, int(d.get("totalPremiumRequests") or 0))
            elif t == "abort":
                m["aborts"] += 1
            elif t == "assistant.message" and not o.get("agentId") and "outputTokens" in d:
                m["jarvis_output_tokens"] += int(d.get("outputTokens") or 0)
                m["jarvis_output_seen"] += 1
            elif t == "user.message":
                agent_id = o.get("agentId")
                if agent_id:
                    m["round_trips"] += 1
                    if agent_names.get(agent_id) == VERIFIER:
                        round_keys.add(round_key(d.get("content") or "", ("prompt", sid, o.get("id"))))
                else:
                    m["human_messages"] += 1
            elif t == "tool.execution_start" and d.get("toolName") == "ask_user":
                m["human_asks"] += 1
                ask_start[d.get("toolCallId")] = when
            elif t == "tool.execution_complete" and d.get("toolCallId") in ask_start:
                start = ask_start.pop(d.get("toolCallId"))
                if start and when:
                    waits.append((when - start).total_seconds())
        m["asks_unanswered"] += len(ask_start)
        m["premium_requests"] += premium
        m["fresh_verifier_rounds"] += sum(1 for n in agent_names.values() if n == VERIFIER)
    return {
        "first_event": first.isoformat() if first else None,
        "last_event": last.isoformat() if last else None,
        "premium_requests": m["premium_requests"],
        "subagent_tokens": sum(tokens_by_agent.values()),
        "subagent_tokens_by_agent": dict(tokens_by_agent),
        # Older logs do not record outputTokens: report unknown (None), not zero.
        "jarvis_output_tokens": m["jarvis_output_tokens"] if m["jarvis_output_seen"] else None,
        "models_used": sorted([list(x) for x in models_used], key=str),
        "agent_time_min": round(m["agent_time_ms"] / 60000, 1),
        "round_trips": m["round_trips"],
        # Distinct revisions sent to the Correctness verifier (see round_key).
        "verify_rounds": len(round_keys),
        "fresh_verifier_rounds": m["fresh_verifier_rounds"],
        "human_messages": m["human_messages"],
        "human_asks": m["human_asks"],
        "asks_unanswered": m["asks_unanswered"],
        "waiting_on_human_min": round(sum(waits) / 60, 1),
        "aborts": m["aborts"],
        "model_mismatches": len(mismatches),
        "model_mismatch_detail": mismatches,
    }, first


def pr_metrics(pr, repo_slug, first):
    if not pr:
        return {}
    try:
        out = subprocess.run(
            ["gh", "pr", "view", str(pr), "--repo", repo_slug,
             "--json", "createdAt,mergedAt,reviews,state,isDraft"],
            capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError) as e:
        return {"pr_error": str(e)}
    p = json.loads(out)
    created = ts(p["createdAt"])
    merged = ts(p["mergedAt"]) if p.get("mergedAt") else None
    reviews = sorted(ts(r["submittedAt"]) for r in p.get("reviews") or [] if r.get("submittedAt"))
    return {
        "pr_state": p.get("state"), "pr_is_draft": p.get("isDraft"),
        "pr_created": p["createdAt"], "pr_merged": p.get("mergedAt"),
        "wall_clock_to_draft_h": hours(first, created) if first else None,
        "first_review_h": hours(created, reviews[0]) if reviews else None,
        "time_to_merge_h": hours(created, merged) if merged else None,
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--branch", help="work item branch, for example wi/3267-ci-test-reporting")
    ap.add_argument("--session", action="append", default=[], help="Copilot session id (repeatable)")
    ap.add_argument("--pr", type=int, help="PR number of the work item")
    ap.add_argument("--repo-slug", default="microsoft/ApplicationInsights-dotnet")
    ap.add_argument("--until", help="ignore events after this ISO time (for a baseline)")
    ap.add_argument("--out", default=os.environ.get("FACTORY_METRICS_DIR",
                                                    os.path.join(os.path.expanduser("~"), ".factory-metrics")))
    ap.add_argument("--print", action="store_true", help="print the JSON to stdout")
    args = ap.parse_args()
    if not args.branch and not args.session:
        ap.error("give --branch or --session")

    sessions = list(dict.fromkeys(args.session + (find_sessions(args.branch) if args.branch else [])))
    if not sessions:
        sys.exit(f"No Copilot session found for {args.branch or args.session}.")
    until = ts(args.until) if args.until else None
    repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
    data, first = analyze(sessions, until, pinned_models(repo))
    work_item = (args.branch or sessions[0]).replace("wi/", "")
    result = {"work_item": work_item, "branch": args.branch, "pr": args.pr,
              "sessions": sessions, "until": args.until,
              "computed_at": datetime.now(timezone.utc).isoformat(timespec="seconds")}
    result.update(data)
    result.update(pr_metrics(args.pr, args.repo_slug, first))

    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, f"{work_item}.json"), "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2)
    csv_path = os.path.join(args.out, "runs.csv")
    rows = []
    if os.path.isfile(csv_path):
        with open(csv_path, newline="", encoding="utf-8") as f:
            rows = [r for r in csv.DictReader(f) if r.get("work_item") != work_item]
    row = {k: (";".join(result[k]) if k == "sessions" else result.get(k)) for k in CSV_FIELDS}
    rows.append(row)
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=CSV_FIELDS, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)
    if args.print:
        print(json.dumps(result, indent=2))
    else:
        print(f"Wrote {os.path.join(args.out, work_item + '.json')} and updated {csv_path}")


if __name__ == "__main__":
    main()
