"""Triage rubric v3.1 as an ordered decision list (first match wins).

Every predicate reads a *feature row* containing only what a triage agent can know when the issue arrives:
  type, sdk_line, area, severity, scope, reporter, has_repro, created (YYYY-MM-DD), author_is_maintainer,
  demand (reactions + "+1" comments + other commenters seen so far),
  and judgment flags (yes/no):
    j_sdk_vuln            suspected vulnerability in this repo's own code
    j_bot_compliance      filed by a bot / compliance or policy service
    j_compliance_exception  the bot/compliance ticket asks for an exception, attestation, or suppression (no code fix)
    j_empty_body          body empty or deleted, nothing to triage
    j_duplicate           CONFIRMED same root cause as a tracked issue ("related to #N" is NOT enough)
    j_related             references a related issue that should be linked (informational, does not stop the list)
    j_external            root cause outside this repo
    j_direct_dep_cve      CVE in a package the SDK references directly, or a CVE that blocks restore/build (fires R3a on its own)
    j_default_surprise    3.x question exposing unexpected default behavior, cost, or data volume
    j_by_design           documented default, existing option, or reporter's own code/config
    j_intentional_3x_change  behavior is an intentional 3.x removal/change listed in MigrationGuidance.md
    j_old_version         2.x report against a long-unsupported 2.x minor version
    j_upstream, j_large_change  (3.x bugs) root cause upstream / fix needs a large or design change
Missing flags default to "no".

The rules are documented in triage-rubric.md in this folder. That document and this file must agree;
test_rubric.py checks the rule order and the behavior of each rule.

Usage:
  python rubric_rules.py evaluate <features.json | ->   # apply the production rubric to ONE issue
"""
import datetime, json, re, sys

YES = "yes"
ESCALATE = "escalate to approver"
TRACKER = "route to tracker agent"
WAITING_ON_APPROVER = "waiting on approver"
HUMAN_ONLY = {"R-SEC", "R8b-x"}  # beyond the steps listed in the rubric, never automated, even after go-live graduation
R7_CLOSE_AFTER_DAYS = 14
# R-SEC: the agent takes no public action. It returns the issue number and rule ID to the assistant, which shows an
# approver this exact text to post (nothing else).
SECURITY_MESSAGE = ("Thanks for reporting this. To protect users, please don't share further details here. "
                    "Report suspected security vulnerabilities privately as described in "
                    "[SECURITY.md](https://github.com/microsoft/ApplicationInsights-dotnet/blob/main/SECURITY.md) (MSRC). "
                    "A maintainer has been notified.")


def f(r, k):
    return r.get(k) or "no"


def is_bug(r):
    return r["type"] in ("bug", "perf")


def r2_excluded(r):
    """R2 must not close an issue that R3a or R6b keeps: a direct-dependency CVE, or a reproduced 3.x upstream bug."""
    if f(r, "j_direct_dep_cve") == YES:
        return True
    return r["sdk_line"] == "3.x" and is_bug(r) and r["has_repro"] == YES and f(r, "j_upstream") == YES


def era(r):
    c = r["created"]
    return "2x-before-2023" if c < "2023-01-01" else ("2x-2023-2025" if c < "2025-12-01" else "3x")


# (id, title, action, tags, predicate). Tags: judgment | agent-suitable | post-redirect | private | flag-approver | human-only |
# approver-posts-security-message | no-close-without-fix-or-approver
RULES = [
    ("R-SEC", "Suspected vulnerability in the SDK's own code", ESCALATE,
     ("judgment", "private", "human-only", "approver-posts-security-message"),
     lambda r: f(r, "j_sdk_vuln") == YES),
    ("R-BOT-x", "Compliance exception / attestation / suppression request without a fix", WAITING_ON_APPROVER,
     ("flag-approver", "no-close-without-fix-or-approver"),
     lambda r: f(r, "j_bot_compliance") == YES and f(r, "j_compliance_exception") == YES),
    ("R-BOT", "Bot / compliance / policy-service finding", TRACKER, ("no-close-without-fix-or-approver",),
     lambda r: f(r, "j_bot_compliance") == YES),
    ("R0", "Filed by a maintainer", "out of scope", (),
     lambda r: r["author_is_maintainer"] == "True"),
    ("R-EMPTY", "Empty or deleted body", "answer and close", (),
     lambda r: f(r, "j_empty_body") == YES),
    ("R1", "Confirmed duplicate of a tracked issue", "answer and close", ("judgment",),
     lambda r: f(r, "j_duplicate") == YES),
    # R2 yields to R3a (a direct-dependency CVE) and to R6b (a reproduced 3.x upstream bug); both keep the issue open.
    ("R2", "Root cause outside this repo", "answer and close", ("judgment",),
     lambda r: f(r, "j_external") == YES and not r2_excluded(r)),
    ("R3a", "Direct-dependency CVE or restore/build blocker", "fix now", ("flag-approver",),
     lambda r: f(r, "j_direct_dep_cve") == YES),
    ("R3", "Transitive dependency CVE or scanner report", "answer and close", (),
     lambda r: r["type"] == "security" or r["severity"] == "security"),
    ("R4-x", "3.x question exposing unexpected default behavior / cost / volume", "fix later", ("judgment", "flag-approver"),
     lambda r: r["sdk_line"] == "3.x" and r["type"] == "question" and f(r, "j_default_surprise") == YES),
    ("R4", "How-to / usage question", "answer and close", (),
     lambda r: r["type"] == "question"),
    ("R5", "By design, existing option, user config, or intentional 3.x change", "answer and close", ("judgment",),
     lambda r: YES in (f(r, "j_by_design"), f(r, "j_intentional_3x_change"))),
    ("R6b", "3.x bug with repro, upstream root cause or large change", "fix later", ("judgment",),
     lambda r: r["sdk_line"] == "3.x" and is_bug(r) and r["has_repro"] == YES and YES in (f(r, "j_upstream"), f(r, "j_large_change"))),
    ("R6", "3.x bug with a repro", "fix now", (),
     lambda r: r["sdk_line"] == "3.x" and is_bug(r) and r["has_repro"] == YES),
    ("R-OLD", "2.x report against a long-unsupported 2.x version (pre-3.x era)", "answer and close", (),
     lambda r: r["sdk_line"] == "2.x" and f(r, "j_old_version") == YES and era(r) != "3x"),
    ("R8b-x", "2.x broad-default crash in the 3.x era", ESCALATE, ("human-only",),
     lambda r: r["sdk_line"] == "2.x" and era(r) == "3x" and r["severity"] == "crash-or-exception" and r["scope"] == "broad-default"),
    ("R8b", "2.x issue in the 3.x era", "decline", ("post-redirect",),
     lambda r: r["sdk_line"] == "2.x" and era(r) == "3x"),
    ("R7", "Bug without repro or enough detail", "request info", (),
     lambda r: is_bug(r) and r["has_repro"] == "no" and r["severity"] != "none" and era(r) != "2x-2023-2025"),
    ("R11", "3.x docs, migration, packaging, or parity gap", "fix later", ("agent-suitable",),
     lambda r: r["sdk_line"] == "3.x" and r["type"] in ("docs", "feature", "packaging-compat")),
    ("R12", "Docs or sample issue (non-3.x)", "fix later", ("agent-suitable",),
     lambda r: r["type"] == "docs"),
]

WEAKER_THAN_FIX_LATER = {"park", "decline", "request info"}
# Rules that never get link-related: security, compliance, out-of-scope, empty-body, and human-only outcomes.
NO_LINK_RELATED = {"R-SEC", "R-BOT-x", "R-BOT", "R0", "R-EMPTY", "R8b-x"}



def evaluate(r, rules=None):
    """Return (rule_id, action, flags). Applies the 3.x demand modifier (DEM) after the first matching rule.

    `rules` defaults to the production list RULES. Offline analysis can pass a different list.
    """
    for rid, _title, action, tags, pred in (RULES if rules is None else rules):
        if pred(r):
            flags = set(tags)
            if rid not in NO_LINK_RELATED and f(r, "j_related") == YES:
                flags.add("link-related")
            # Every 2.x issue in the 3.x era carries the redirect message, whichever rule fires -- except R-SEC,
            # whose only message is the SECURITY.md text that an approver posts.
            if r["sdk_line"] == "2.x" and era(r) == "3x" and rid != "R-SEC":
                flags.add("post-redirect")
            if r["sdk_line"] == "3.x" and int(r.get("demand") or 0) >= 20 and rid not in ("R-SEC", "R-BOT-x", "R-BOT", "R0", "R-EMPTY"):
                flags.add("flag-approver")
                flags.add("dem>=20")
                if action in WEAKER_THAN_FIX_LATER:
                    action = "fix later"
                    flags.add("dem-upgrade")
            return rid, action, flags
    return "none", "unmatched (human triage)", set()


def r7_followup(days_since_request, reporter_replied):
    """Follow-up for an R7 'request info' issue: re-triage on reply; close politely after 14 days of silence."""
    if reporter_replied:
        return "re-triage"
    return "close politely" if days_since_request >= R7_CLOSE_AFTER_DAYS else "keep open (waiting on reporter)"



REQUIRED_FIELDS = ("type", "sdk_line", "severity", "scope", "has_repro", "created", "author_is_maintainer")
ALLOWED = dict(
    type={"bug", "feature", "question", "docs", "perf", "packaging-compat", "security", "tracking", "other"},
    sdk_line={"2.x", "3.x", "unknown"},
    severity={"crash-or-exception", "telemetry-lost", "wrong-telemetry", "perf-or-memory", "security", "build-or-compat", "none"},
    scope={"broad-default", "narrow", "unknown"},
    has_repro={"yes", "no", "n/a"},
    author_is_maintainer={"True", "False"},
)


def is_canonical_date(v):
    """True only for a real calendar date written exactly as YYYY-MM-DD (era() compares dates as strings)."""
    if not isinstance(v, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        return False
    try:
        return datetime.date.fromisoformat(v).isoformat() == v
    except ValueError:
        return False


def evaluate_issue(row):
    """Validate one triage-time feature row and apply the production rubric. Used by the triage agent."""
    missing = [k for k in REQUIRED_FIELDS if row.get(k) is None or not str(row.get(k)).strip()]
    bad = [f"{k}={row[k]!r}" for k, allowed in ALLOWED.items() if k in row and str(row[k]) not in allowed]
    bad += [f"{k}={v!r}" for k, v in row.items() if k.startswith("j_") and v not in (YES, "no")]
    if "created" not in missing and not is_canonical_date(row.get("created")):
        bad.append(f"created={row.get('created')!r} (must be a valid YYYY-MM-DD date)")
    if missing or bad:
        raise ValueError(f"invalid feature row: missing={missing} bad={bad}")
    row = {k: str(v) for k, v in row.items()}
    row.setdefault("demand", "0")
    rid, action, flags = evaluate(row)
    return dict(rule=rid, action=action, flags=sorted(flags), era=era(row),
                security_message=SECURITY_MESSAGE if "approver-posts-security-message" in flags else None)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "evaluate":
        sys.exit("usage: python rubric_rules.py evaluate <features.json | ->")
    src = sys.stdin if sys.argv[2] == "-" else open(sys.argv[2], encoding="utf-8")
    print(json.dumps(evaluate_issue(json.load(src)), indent=1))
