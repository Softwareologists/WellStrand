"""Deterministic content planner and compact prompt serializer for D2T models.

Designed as a 1:1 blueprint for the future pure-Dart planner.
"""

from __future__ import annotations

import re
from collections import defaultdict
from typing import Any

from narrative.clinical_rules import classify_result_triage
from narrative.facts_schema import compute_derived_report_counts

PANEL_ORDER = (
    "Blood Sugar & Metabolic",
    "Lipid Profile",
    "Complete Blood Count",
    "Kidney Function",
    "Liver Function",
    "Thyroid Panel",
    "Urine Analysis",
    "Stool Examination",
    "Serology",
    "Vitals & Cardiovascular",
    "Activity",
)

MAX_VISIT_UNRETESTED = 5
MAX_VISIT_IN_RANGE_TRENDS = 3
MAX_VISIT_HOME_CHANGES = 3
MAX_VISIT_BETWEEN = 4
MAX_VISIT_GAPS = 2

_NUM_RE = re.compile(r"[-+]?\d+(?:\.\d+)?")
_RANGE_RE = re.compile(r"^\s*([-+]?\d+(?:\.\d+)?)\s*[-–to]+\s*([-+]?\d+(?:\.\d+)?)\s*$", re.IGNORECASE)


def _panel_sort_key(panel: str) -> tuple[int, str]:
    if panel == "Other Results":
        return (len(PANEL_ORDER) + 1, panel)
    try:
        return (PANEL_ORDER.index(panel), panel)
    except ValueError:
        return (len(PANEL_ORDER), panel)


def _to_float(value: Any) -> float | None:
    if value is None:
        return None
    m = _NUM_RE.search(str(value).replace(",", ""))
    if not m:
        return None
    try:
        return float(m.group(0))
    except ValueError:
        return None


def _relative_change_score(prev_val: Any, curr_val: Any, range_text: str = "") -> float:
    p = _to_float(prev_val)
    c = _to_float(curr_val)
    if p is None or c is None:
        return 0.5 if str(prev_val) != str(curr_val) else 0.0
    delta = abs(c - p)
    if delta == 0:
        return 0.0
    rm = _RANGE_RE.match(range_text or "")
    if rm:
        low, high = float(rm.group(1)), float(rm.group(2))
        span = high - low
        if span > 0:
            return delta / span
    denom = max(abs(p), 1e-6)
    return delta / denom


def _format_val(value: Any, unit: Any = "") -> str:
    v = str(value).strip()
    u = str(unit or "").strip()
    return f"{v} {u}" if u else v


def _group_by_panel(items: list[dict[str, Any]]) -> dict[str, list[dict[str, Any]]]:
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in items:
        grouped[str(item.get("panel") or "Other Results")].append(item)
    return dict(sorted(grouped.items(), key=lambda kv: _panel_sort_key(kv[0])))


def _is_previous_out_of_range(r: dict[str, Any]) -> bool:
    prev = r.get("previous")
    if not isinstance(prev, dict):
        return False
    prev_status = str(prev.get("status", "")).strip().lower()
    if prev_status in {"low", "high", "abnormal", "criticallow", "criticalhigh", "critical"}:
        return True
    p_val = _to_float(prev.get("value"))
    rng = str(r.get("range", "")).strip()
    if p_val is None or not rng:
        return False
    m = _RANGE_RE.match(rng)
    if m:
        low, high = float(m.group(1)), float(m.group(2))
        return p_val < low or p_val > high
    lt = re.match(r"^<\s*([-+]?\d+(?:\.\d+)?)$", rng)
    if lt:
        return p_val >= float(lt.group(1))
    gt = re.match(r"^>\s*([-+]?\d+(?:\.\d+)?)$", rng)
    if gt:
        return p_val <= float(gt.group(1))
    return False


def plan_report_brief(facts: dict[str, Any]) -> dict[str, Any]:
    results = list(facts.get("results", ()))
    counts = compute_derived_report_counts(facts)

    critical: list[dict[str, Any]] = []
    actionable: list[dict[str, Any]] = []
    non_actionable_side: list[dict[str, Any]] = []
    improved_to_normal: list[dict[str, Any]] = []

    for r in results:
        tier = classify_result_triage(r)
        if tier == "critical":
            critical.append(r)
        elif tier == "actionable":
            actionable.append(r)
        elif tier == "non_actionable_side":
            non_actionable_side.append(r)
        elif tier == "normal" and _is_previous_out_of_range(r):
            improved_to_normal.append(r)

    around = list(facts.get("aroundThisTest", ()))[:4]

    return {
        "report": str(facts.get("report", "Lab Report")),
        "date": str(facts.get("date", "")),
        "resultCount": counts["resultCount"],
        "outOfRangeCount": counts["outOfRangeCount"],
        "inRangeCount": counts["inRangeCount"],
        "unknownCount": counts["unknownCount"],
        "criticalByPanel": _group_by_panel(critical),
        "actionableByPanel": _group_by_panel(actionable),
        "nonActionableSide": non_actionable_side,
        "improvedToNormal": improved_to_normal,
        "aroundThisTest": around,
    }


def _format_report_item(r: dict[str, Any]) -> str:
    unit = str(r.get("unit", ""))
    parts = [f"{r.get('test')}={_format_val(r.get('value'), unit)}"]
    status = str(r.get("status", "unknown")).lower()
    if status != "unknown":
        parts.append(f"[{status}]")
    rng = str(r.get("range", "")).strip()
    if rng:
        parts.append(f"(ref {rng})")
    prev = r.get("previous")
    if isinstance(prev, dict) and prev.get("value") is not None:
        prev_str = _format_val(prev.get("value"), unit) if unit and not str(prev.get("value")).endswith(unit) else str(prev.get("value"))
        parts.append(f"prev {prev_str}")
        chg = r.get("change")
        if isinstance(chg, dict) and chg.get("direction") in {"up", "down"}:
            amt = chg.get("amount", "")
            parts.append(f"{chg['direction']} {amt}".strip())
    return " ".join(parts)


def format_report_prompt(facts: dict[str, Any]) -> str:
    brief = plan_report_brief(facts)
    lines = [
        "summarize report:",
        f"report: {brief['report']} | date: {brief['date']} | total: {brief['resultCount']}",
    ]
    if brief["criticalByPanel"]:
        lines.append("critical:")
        for panel, items in brief["criticalByPanel"].items():
            lines.append(f"  {panel}: {'; '.join(_format_report_item(r) for r in items)}")
    if brief["actionableByPanel"]:
        lines.append("actionable_out_of_range:")
        for panel, items in brief["actionableByPanel"].items():
            lines.append(f"  {panel}: {'; '.join(_format_report_item(r) for r in items)}")
    else:
        if not brief["criticalByPanel"]:
            lines.append("actionable_out_of_range: none")
    if brief["nonActionableSide"]:
        lines.append(
            "non_actionable_side: " + "; ".join(_format_report_item(r) for r in brief["nonActionableSide"])
        )
    if brief["improvedToNormal"]:
        lines.append(
            "improved_to_normal: " + "; ".join(_format_report_item(r) for r in brief["improvedToNormal"])
        )
    if brief["aroundThisTest"]:
        ctx = "; ".join(
            f"{c.get('label')} {c.get('value')} ({c.get('window')})" if c.get("window") else f"{c.get('label')} {c.get('value')}"
            for c in brief["aroundThisTest"]
        )
        lines.append(f"around: {ctx}")
    return "\n".join(lines)


def _visit_change_triage(c: dict[str, Any]) -> str:
    latest = c.get("latest", {})
    probe = {
        "test": c.get("test", ""),
        "canonicalCode": c.get("canonicalCode", ""),
        "value": latest.get("value"),
        "unit": latest.get("unit", ""),
        "status": latest.get("status", c.get("status", "unknown")),
    }
    return classify_result_triage(probe)


def plan_visit_brief(facts: dict[str, Any]) -> dict[str, Any]:
    period = facts.get("period", {})
    raw_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))
    tier_order = {"critical": 0, "actionable": 1, "non_actionable_side": 2, "normal": 3, "unknown": 4}

    enriched: list[tuple[tuple[int, int, float, str], dict[str, Any]]] = []
    for c in raw_changes:
        tier = _visit_change_triage(c)
        latest = c.get("latest", {})
        prev = c.get("previous", {})
        status = str(latest.get("status", c.get("status", "unknown"))).lower()
        prev_status = str(prev.get("status", "unknown")).lower()
        status_flipped = 0 if prev_status != status else 1
        score = _relative_change_score(prev.get("value"), latest.get("value"), str(latest.get("range", c.get("range", ""))))
        tagged = dict(c)
        tagged["_triage"] = tier
        enriched.append(((tier_order.get(tier, 4), status_flipped, -score, str(c.get("test", ""))), tagged))

    enriched.sort(key=lambda pair: pair[0])
    # Never drop any critical or actionable change; cap only lower-priority normal changes.
    selected_changes = [
        item for _, item in enriched if item["_triage"] in {"critical", "actionable"}
    ]
    lower = [item for _, item in enriched if item["_triage"] not in {"critical", "actionable"}][:4]
    selected_changes.extend(lower)

    unretested = list(facts.get("unretested", ()))[:MAX_VISIT_UNRETESTED]
    trends = list(facts.get("inRangeTrends", ()))[:MAX_VISIT_IN_RANGE_TRENDS]
    home_changes = list(facts.get("homeMetricChanges", ()))[:MAX_VISIT_HOME_CHANGES]
    hba1c = facts.get("hba1c")
    between = list(facts.get("betweenVisits", ()))[:MAX_VISIT_BETWEEN]
    gaps = list(facts.get("notRecordedRecently", ()))[:MAX_VISIT_GAPS]

    return {
        "periodStart": str(period.get("start", "")),
        "periodEnd": str(period.get("end", "")),
        "changesByPanel": _group_by_panel(selected_changes),
        "totalChangeCount": len(raw_changes),
        "unretested": unretested,
        "inRangeTrends": trends,
        "homeMetricChanges": home_changes,
        "hba1c": hba1c,
        "betweenVisits": between,
        "gaps": gaps,
    }


def _format_visit_change(c: dict[str, Any]) -> str:
    prev = c.get("previous", {})
    latest = c.get("latest", {})
    prev_val = _format_val(prev.get("value"), prev.get("unit", ""))
    lat_val = _format_val(latest.get("value"), latest.get("unit", ""))
    status = str(latest.get("status", c.get("status", "unknown"))).lower()
    tier = str(c.get("_triage", "unknown"))
    chg = c.get("change")
    direction = chg.get("direction", "same") if isinstance(chg, dict) else "same"
    parts = [f"{c.get('test')}: {prev_val} -> {lat_val} [{status}/{tier}]"]
    if direction in {"up", "down"}:
        parts.append(direction)
    if c.get("context"):
        parts.append(f"ctx: {', '.join(c['context'][:2])}")
    return " ".join(parts)


def format_visit_prompt(facts: dict[str, Any]) -> str:
    brief = plan_visit_brief(facts)
    lines = [
        "prepare visit:",
        f"period: {brief['periodStart']} to {brief['periodEnd']}",
    ]
    if brief["changesByPanel"]:
        lines.append("changes:")
        for panel, items in brief["changesByPanel"].items():
            lines.append(f"  {panel}: {'; '.join(_format_visit_change(c) for c in items)}")
    else:
        lines.append("changes: none")

    if brief["inRangeTrends"]:
        t_strs = []
        for t in brief["inRangeTrends"]:
            pts = " -> ".join(f"{_format_val(p.get('value'), p.get('unit', ''))}" for p in t.get("points", ()))
            t_strs.append(f"{t.get('test')} [{t.get('direction')}, in range]: {pts}")
        lines.append("in_range_trends: " + "; ".join(t_strs))

    if brief["unretested"]:
        u_strs = [
            f"{u.get('test')}={_format_val(u.get('value'), u.get('unit', ''))} [{u.get('status')}] last on {u.get('date')}"
            for u in brief["unretested"]
        ]
        lines.append("unretested: " + "; ".join(u_strs))

    if brief["homeMetricChanges"]:
        h_strs = [
            f"{h.get('metric')}: {_format_val(h.get('previousAverage'), h.get('unit', ''))} -> {_format_val(h.get('currentAverage'), h.get('unit', ''))}"
            for h in brief["homeMetricChanges"]
        ]
        lines.append("home_changes: " + "; ".join(h_strs))

    if brief["hba1c"]:
        a = brief["hba1c"]
        unit = a.get("glucoseUnit", "mg/dL")
        lines.append(
            f"hba1c: {a.get('hba1cPercent')}% "
            f"(eAG {a.get('estimatedAverageGlucose')} {unit} vs home avg {a.get('homeAverageGlucose')} {unit}, {a.get('homeReadingsWindow', '90 days before')})"
        )

    if brief["betweenVisits"]:
        b_strs = [
            f"{m.get('metric')} avg {_format_val(m.get('average'), m.get('unit', ''))} ({m.get('days')}d)"
            for m in brief["betweenVisits"]
        ]
        lines.append("between_visits: " + "; ".join(b_strs))

    if brief["gaps"]:
        g_strs = [f"{g.get('metric')} (last {g.get('lastReading')})" for g in brief["gaps"]]
        lines.append("gaps: " + "; ".join(g_strs))

    return "\n".join(lines)
