"""Synthetic-issue tests for the triage rubric (rubric_rules.py v3.1).

Covers rules that never fired on historical data (R-SEC, R8b, R8b-x, R11, R12, R7 14-day close, DEM modifier),
the v3 additions (R-BOT, R-EMPTY, R1 tightening, R3a, R4-x, R5 intentional 3.x change, R-OLD), and evaluation order.
Run:  python test_rubric.py      (or: python -m pytest test_rubric.py)
"""
import os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rubric_rules as rr  # noqa: E402


def issue(**kw):
    base = dict(issue="0", type="bug", sdk_line="3.x", area="core-api", severity="wrong-telemetry", scope="narrow",
                reporter="customer", has_repro="no", created="2026-06-01", author_is_maintainer="False", demand="0")
    base.update(kw)
    return base


def check(r, rule, action, flags=(), absent=()):
    rid, act, fl = rr.evaluate(r)
    assert (rid, act) == (rule, action), f"expected {rule}/{action}, got {rid}/{act} for {r}"
    for x in flags:
        assert x in fl, f"expected flag {x} in {fl}"
    for x in absent:
        assert x not in fl, f"unexpected flag {x} in {fl}"


# --- R-SEC (evaluated first, human-only) ---------------------------------------------------------------------
def test_rsec_basic_3x():
    check(issue(j_sdk_vuln="yes", has_repro="yes"), "R-SEC", rr.ESCALATE,
          flags=("private", "human-only", "approver-posts-security-message"))


def test_rsec_message_for_approver_is_exact_and_alone():
    # The agent posts nothing; the assistant shows an approver exactly this text to post.
    assert rr.SECURITY_MESSAGE == (
        "Thanks for reporting this. To protect users, please don't share further details here. "
        "Report suspected security vulnerabilities privately as described in "
        "[SECURITY.md](https://github.com/microsoft/ApplicationInsights-dotnet/blob/main/SECURITY.md) (MSRC). "
        "A maintainer has been notified.")
    _, _, fl = rr.evaluate(issue(j_sdk_vuln="yes", sdk_line="2.x", j_related="yes", demand="40"))
    assert "approver-posts-security-message" in fl
    for other_text in ("post-redirect", "link-related", "dem>=20", "agent-suitable"):
        assert other_text not in fl, f"R-SEC must not add {other_text}"


def test_rsec_agent_takes_no_public_action():
    # Shadow mode: no flag on an R-SEC result tells the agent to post anything; an approver posts the message.
    _, _, fl = rr.evaluate(issue(j_sdk_vuln="yes", sdk_line="2.x", j_related="yes", demand="40"))
    assert not any(x.startswith("post-") for x in fl), fl
    assert "post-security-message" not in {t for r in rr.RULES for t in r[3]}


def test_rsec_beats_maintainer_and_security_type():
    # Maintainer-filed and typed as a security/CVE report: R-SEC still wins over R0 and R3/R3a.
    check(issue(j_sdk_vuln="yes", author_is_maintainer="True", type="security", severity="security",
                j_direct_dep_cve="yes"), "R-SEC", rr.ESCALATE)


def test_rsec_beats_2x_redirect_and_demand():
    # A 2.x issue in the 3.x era would otherwise get R8b; high demand must not alter or flag the escalation.
    check(issue(j_sdk_vuln="yes", sdk_line="2.x", demand="50"), "R-SEC", rr.ESCALATE, absent=("dem-upgrade",))


# --- R8b-x / R8b (2.x in the 3.x era) ----------------------------------------------------------------------
def test_r8bx_broad_crash_escalates():
    check(issue(sdk_line="2.x", severity="crash-or-exception", scope="broad-default", has_repro="yes"),
          "R8b-x", rr.ESCALATE, flags=("human-only",))


def test_r8bx_narrow_crash_is_plain_r8b():
    check(issue(sdk_line="2.x", severity="crash-or-exception", scope="narrow", has_repro="yes"),
          "R8b", "decline", flags=("post-redirect",))


def test_r8b_feature_request_declined_with_redirect():
    check(issue(sdk_line="2.x", type="feature", severity="none"), "R8b", "decline", flags=("post-redirect",))


def test_r8b_beats_r7_for_2x_bug_without_repro():
    # Order: R8b is evaluated before R7, so no info request is sent for 2.x reports in the 3.x era.
    check(issue(sdk_line="2.x", has_repro="no", severity="telemetry-lost"), "R8b", "decline")


def test_r8b_not_applied_before_3x_era():
    r = issue(sdk_line="2.x", type="feature", severity="none", created="2024-05-01")
    assert rr.evaluate(r)[0] != "R8b"


def test_r8b_security_report_goes_to_rsec_not_r8b():
    check(issue(sdk_line="2.x", j_sdk_vuln="yes"), "R-SEC", rr.ESCALATE)


# --- R7 request info + 14-day close --------------------------------------------------------------------------
def test_r7_3x_bug_without_repro():
    check(issue(has_repro="no", severity="telemetry-lost"), "R7", "request info")


def test_r7_followup_waits_before_14_days():
    assert rr.r7_followup(13, reporter_replied=False) == "keep open (waiting on reporter)"


def test_r7_followup_closes_at_14_days():
    assert rr.r7_followup(14, reporter_replied=False) == "close politely"
    assert rr.r7_followup(30, reporter_replied=False) == "close politely"


def test_r7_followup_reply_retriages():
    assert rr.r7_followup(20, reporter_replied=True) == "re-triage"


# --- R11 / R12 (fix later, agent-suitable) -------------------------------------------------------------------
def test_r11_3x_docs_gap():
    check(issue(type="docs", severity="none"), "R11", "fix later", flags=("agent-suitable",))


def test_r11_3x_parity_feature():
    check(issue(type="feature", severity="none"), "R11", "fix later", flags=("agent-suitable",))


def test_r11_loses_to_r5_for_intentional_3x_change():
    check(issue(type="feature", severity="none", j_intentional_3x_change="yes"), "R5", "answer and close")


def test_r12_non_3x_docs():
    check(issue(type="docs", sdk_line="unknown", severity="none", created="2024-01-10"), "R12", "fix later",
          flags=("agent-suitable",))


def test_r12_2x_docs_in_3x_era_is_redirected_by_r8b():
    check(issue(type="docs", sdk_line="2.x", severity="none"), "R8b", "decline")


# --- DEM modifier (3.x, demand >= 20) ------------------------------------------------------------------------
def test_dem_upgrades_request_info_to_fix_later():
    check(issue(has_repro="no", severity="telemetry-lost", demand="25"), "R7", "fix later",
          flags=("flag-approver", "dem-upgrade"))


def test_dem_flags_but_does_not_upgrade_answer():
    check(issue(type="question", severity="none", demand="40"), "R4", "answer and close",
          flags=("flag-approver", "dem>=20"), absent=("dem-upgrade",))


def test_dem_threshold_is_20():
    check(issue(has_repro="no", severity="telemetry-lost", demand="19"), "R7", "request info", absent=("flag-approver",))


def test_dem_ignored_for_2x():
    check(issue(sdk_line="2.x", type="feature", severity="none", demand="99"), "R8b", "decline", absent=("flag-approver",))


def test_dem_keeps_fix_now():
    check(issue(has_repro="yes", demand="30"), "R6", "fix now", flags=("flag-approver",), absent=("dem-upgrade",))


# --- v3 additions ------------------------------------------------------------------------------------------
def test_rbot_routes_to_tracker_agent():
    # Fix 2 (v3.1): mechanical compliance findings go to the tracker agent (coder -> verifier loop).
    check(issue(j_bot_compliance="yes", type="other", severity="none"), "R-BOT", rr.TRACKER,
          flags=("no-close-without-fix-or-approver",), absent=("flag-approver",))


def test_rbot_exception_request_waits_on_approver():
    check(issue(j_bot_compliance="yes", j_compliance_exception="yes", type="other", severity="none"),
          "R-BOT-x", rr.WAITING_ON_APPROVER, flags=("flag-approver", "no-close-without-fix-or-approver"))


def test_rbot_never_closes_and_beats_maintainer_rule():
    # A compliance ticket is never routed to a close action, even if a maintainer account filed it.
    rid, act, fl = rr.evaluate(issue(j_bot_compliance="yes", author_is_maintainer="True", type="other", severity="none"))
    assert rid == "R-BOT" and "close" not in act and "no-close-without-fix-or-approver" in fl


def test_rempty_closes():
    check(issue(j_empty_body="yes", type="other", severity="none"), "R-EMPTY", "answer and close")


def test_r1_related_only_links_and_continues():
    check(issue(j_related="yes", has_repro="yes"), "R6", "fix now", flags=("link-related",))


def test_r1_confirmed_duplicate_closes():
    check(issue(j_duplicate="yes", j_related="yes", has_repro="yes"), "R1", "answer and close")


def test_link_related_on_docs_issues_regression():
    # Review fix: a related docs issue kept no link because link-related used a short whitelist of rules.
    check(issue(type="docs", severity="none", j_related="yes"), "R11", "fix later", flags=("link-related", "agent-suitable"))
    check(issue(type="docs", sdk_line="unknown", severity="none", j_related="yes"), "R12", "fix later",
          flags=("link-related",))
    check(issue(type="docs", severity="none"), "R11", "fix later", absent=("link-related",))


def test_link_related_on_other_ordinary_rules():
    check(issue(type="security", severity="security", j_direct_dep_cve="yes", j_related="yes"), "R3a", "fix now",
          flags=("link-related",))
    check(issue(type="question", severity="none", j_default_surprise="yes", j_related="yes"), "R4-x", "fix later",
          flags=("link-related",))
    check(issue(sdk_line="2.x", type="feature", severity="none", j_related="yes"), "R8b", "decline",
          flags=("link-related", "post-redirect"))


def test_link_related_never_on_excluded_rules():
    rel = dict(j_related="yes")
    check(issue(j_sdk_vuln="yes", **rel), "R-SEC", rr.ESCALATE, absent=("link-related",))
    check(issue(j_bot_compliance="yes", j_compliance_exception="yes", **rel), "R-BOT-x", rr.WAITING_ON_APPROVER,
          absent=("link-related",))
    check(issue(j_bot_compliance="yes", **rel), "R-BOT", rr.TRACKER, absent=("link-related",))
    check(issue(author_is_maintainer="True", **rel), "R0", "out of scope", absent=("link-related",))
    check(issue(j_empty_body="yes", type="other", severity="none", **rel), "R-EMPTY", "answer and close",
          absent=("link-related",))
    check(issue(sdk_line="2.x", severity="crash-or-exception", scope="broad-default", has_repro="yes", **rel),
          "R8b-x", rr.ESCALATE, absent=("link-related",))


def test_r2_yields_to_r3a_for_direct_dependency_cve():
    # Review fix: an external owner must not close a CVE in a package that the SDK references directly.
    check(issue(type="security", severity="security", j_external="yes", j_direct_dep_cve="yes"), "R3a", "fix now",
          flags=("flag-approver",))
    check(issue(type="bug", has_repro="no", j_external="yes", j_direct_dep_cve="yes"), "R3a", "fix now")


def test_r2_yields_to_r6b_for_reproduced_3x_upstream_bug():
    # Review fix: a reproduced 3.x bug with an upstream root cause stays open as fix later.
    check(issue(has_repro="yes", j_external="yes", j_upstream="yes"), "R6b", "fix later")
    check(issue(type="perf", severity="perf-or-memory", has_repro="yes", j_external="yes", j_upstream="yes"),
          "R6b", "fix later")


def test_r2_still_applies_without_those_combinations():
    check(issue(j_external="yes"), "R2", "answer and close")
    check(issue(has_repro="no", j_external="yes", j_upstream="yes"), "R2", "answer and close")
    check(issue(has_repro="yes", j_external="yes"), "R2", "answer and close")
    check(issue(sdk_line="2.x", has_repro="yes", j_external="yes", j_upstream="yes", created="2024-06-01"),
          "R2", "answer and close")


def test_r3a_direct_dependency_cve_fix_now():
    check(issue(type="security", severity="security", j_direct_dep_cve="yes"), "R3a", "fix now", flags=("flag-approver",))


def test_r3a_fires_on_flag_regardless_of_type_or_severity():
    # Fix 3 (v3.1): e.g. a "packaging" report that NuGet audit now fails restore.
    check(issue(type="packaging-compat", severity="build-or-compat", j_direct_dep_cve="yes"), "R3a", "fix now",
          flags=("flag-approver",))
    check(issue(type="bug", severity="none", has_repro="yes", j_direct_dep_cve="yes"), "R3a", "fix now")


def test_r3_transitive_cve_answered():
    check(issue(type="security", severity="security"), "R3", "answer and close")


def test_r4x_default_cost_surprise():
    check(issue(type="question", severity="none", j_default_surprise="yes"), "R4-x", "fix later", flags=("flag-approver",))


def test_r4x_only_for_3x():
    check(issue(type="question", severity="none", j_default_surprise="yes", sdk_line="2.x", created="2024-01-01"),
          "R4", "answer and close")


def test_r5_intentional_3x_change_beats_r6b():
    check(issue(has_repro="yes", j_large_change="yes", j_intentional_3x_change="yes"), "R5", "answer and close")


def test_rold_pre_3x_old_version():
    check(issue(sdk_line="2.x", j_old_version="yes", created="2021-12-17", type="packaging-compat",
                severity="build-or-compat"), "R-OLD", "answer and close")


def test_rold_in_3x_era_falls_to_r8b():
    check(issue(sdk_line="2.x", j_old_version="yes", type="bug", severity="crash-or-exception"), "R8b", "decline")


# --- Global ordering -----------------------------------------------------------------------------------------
def test_post_redirect_on_any_rule_for_2x_in_3x_era():
    # Fix 4 (v3.1): every 2.x issue in the 3.x era gets post-redirect, whichever rule fires (R-SEC excepted).
    cases = [
        (issue(sdk_line="2.x", type="question", severity="none"), "R4"),
        (issue(sdk_line="2.x", j_external="yes"), "R2"),
        (issue(sdk_line="2.x", j_by_design="yes"), "R5"),
        (issue(sdk_line="2.x", j_duplicate="yes"), "R1"),
        (issue(sdk_line="2.x", type="security", severity="security"), "R3"),
        (issue(sdk_line="2.x", severity="crash-or-exception", scope="broad-default"), "R8b-x"),
        (issue(sdk_line="2.x", type="feature", severity="none"), "R8b"),
    ]
    for r, rule in cases:
        rid, _, fl = rr.evaluate(r)
        assert rid == rule and "post-redirect" in fl, (rule, rid, fl)


def test_post_redirect_not_added_outside_3x_era_or_for_3x():
    assert "post-redirect" not in rr.evaluate(issue(sdk_line="2.x", type="question", severity="none", created="2024-03-01"))[2]
    assert "post-redirect" not in rr.evaluate(issue(type="question", severity="none"))[2]


def test_production_order_is_stable():
    ids = [r[0] for r in rr.RULES]
    assert ids == ["R-SEC", "R-BOT-x", "R-BOT", "R0", "R-EMPTY", "R1", "R2", "R3a", "R3", "R4-x", "R4", "R5", "R6b", "R6",
                   "R-OLD", "R8b-x", "R8b", "R7", "R11", "R12"], ids
    assert ids.index("R8b") < ids.index("R7")
    assert not {"R8", "R9", "R10"} & set(ids), "retired rules must not be in production"



def test_human_only_rules():
    assert rr.HUMAN_ONLY == {"R-SEC", "R8b-x"}


# --- evaluate CLI (used by the triage agent) -----------------------------------------------------------------
def test_evaluate_issue_returns_exact_security_message_for_rsec():
    out = rr.evaluate_issue(issue(j_sdk_vuln="yes"))
    assert out["rule"] == "R-SEC" and out["security_message"] == rr.SECURITY_MESSAGE


def test_evaluate_issue_rejects_invalid_rows():
    for bad in (dict(issue(), sdk_line="4.x"), dict(issue(), j_external="maybe"), {k: v for k, v in issue().items() if k != "type"}):
        try:
            rr.evaluate_issue(bad)
        except ValueError:
            continue
        raise AssertionError(f"accepted invalid row {bad}")


def test_evaluate_cli_round_trip():
    import json, subprocess
    p = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "rubric_rules.py"), "evaluate", "-"],
                       input=json.dumps(issue(has_repro="yes")), capture_output=True, text=True)
    assert p.returncode == 0, p.stderr
    out = json.loads(p.stdout)
    assert (out["rule"], out["action"], out["security_message"]) == ("R6", "fix now", None)


def test_human_gates_name_an_approver_not_a_person():
    assert rr.ESCALATE == "escalate to approver"
    assert rr.WAITING_ON_APPROVER == "waiting on approver"
    for rid, _title, action, tags, _pred in rr.RULES:
        assert "raj" not in action.lower(), f"{rid} action names a person: {action}"
        assert not any("raj" in t.lower() for t in tags), f"{rid} tags name a person: {tags}"
    _rid, _act, fl = rr.evaluate(issue(has_repro="yes", demand="25"))
    assert "flag-approver" in fl and not any("raj" in x for x in fl), fl


def test_created_must_be_a_canonical_date():
    # Review fix: era() compares dates as strings, so a malformed date could select the wrong era policy.
    for bad in (None, "2025-2-01", "2025-02-30", "2025/02/01", "20250201", "2025-02-01T00:00", 20250201):
        try:
            rr.evaluate_issue(dict(issue(sdk_line="2.x"), created=bad))
        except ValueError as e:
            assert "created" in str(e), e
            continue
        raise AssertionError(f"accepted created={bad!r}")


def test_created_canonical_date_keeps_its_era():
    out = rr.evaluate_issue(dict(issue(sdk_line="2.x", type="feature", severity="none"), created="2025-02-01"))
    assert out["era"] == "2x-2023-2025" and out["rule"] != "R8b", out


def test_evaluate_cli_rejects_null_created():
    import json, subprocess
    p = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "rubric_rules.py"), "evaluate", "-"],
                       input=json.dumps(dict(issue(), created=None)), capture_output=True, text=True)
    assert p.returncode != 0 and "created" in p.stderr, (p.returncode, p.stderr[-300:])


if __name__ == "__main__":
    tests = [(n, fn) for n, fn in sorted(globals().items()) if n.startswith("test_") and callable(fn)]
    failed = 0
    for n, fn in tests:
        try:
            fn()
            print(f"PASS {n}")
        except AssertionError as e:
            failed += 1
            print(f"FAIL {n}: {e}")
    print(f"\n{len(tests) - failed}/{len(tests)} passed")
    sys.exit(1 if failed else 0)
