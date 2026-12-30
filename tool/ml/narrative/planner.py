"""Deterministic content planner and compact prompt serializer for D2T models.

Designed as a 1:1 blueprint for the future pure-Dart planner.
"""

from __future__ import annotations

import re
from collections import defaultdict
from typing import Any

from narrative.facts_schema import compute_derived_report_counts

OUT_OF_RANGE_STATUSES = {"low", "high", "abnormal"}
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

MAX_REPORT_OUT_OF_RANGE = 8
MAX_REPORT_NOTABLE_IN_RANGE = 3
MAX_VISIT_CHANGES = 8
MAX_VISIT_UNRETESTED = 3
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


def plan_report_brief(facts: dict[str, Any]) -> dict[str, Any]:
    results = list(facts.get("results", ()))
    counts = compute_derived_report_counts(facts)

    out_of_range = [r for r in results if str(r.get("status", "")).lower() in OUT_OF_RANGE_STATUSES]
    out_of_range.sort(
        key=lambda r: (
            0 if r.get("previous") else 1,
            -_relative_change_score(
                (r.get("previous") or {}).get("value"),
                r.get("value"),
                str(r.get("range", "")),
            ),
            str(r.get("test", "")),
        )
    )
    selected_oor = out_of_range[:MAX_REPORT_OUT_OF_RANGE]
    omitted_oor = max(0, len(out_of_range) - len(selected_oor))

    in_range_changed = []
    for r in results:
        status = str(r.get("status", "")).lower()
        if status in OUT_OF_RANGE_STATUSES:
            continue
        prev = r.get("previous")
        chg = r.get("change")
        if prev and (
            str(prev.get("value")) != str(r.get("value"))
            or (isinstance(chg, dict) and chg.get("direction") in {"up", "down"})
        ):
            score = _relative_change_score(prev.get("value"), r.get("value"), str(r.get("range", "")))
            in_range_changed.append((score, r))
    in_range_changed.sort(key=lambda pair: (-pair[0], str(pair[1].get("test", ""))))
    selected_in_range = [r for score, r in in_range_changed[:MAX_REPORT_NOTABLE_IN_RANGE] if score >= 0.05]

    other_normal_count = max(0, counts["inRangeCount"] - len(selected_in_range))
    around = list(facts.get("aroundThisTest", ()))[:4]

    return {
        "report": str(facts.get("report", "Lab Report")),
        "date": str(facts.get("date", "")),
        "resultCount": counts["resultCount"],
        "outOfRangeCount": counts["outOfRangeCount"],
        "inRangeCount": counts["inRangeCount"],
        "unknownCount": counts["unknownCount"],
        "outOfRangeByPanel": _group_by_panel(selected_oor),
        "omittedOutOfRangeCount": omitted_oor,
        "notableInRangeChanges": selected_in_range,
        "otherInRangeCount": other_normal_count,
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
        parts.append(f"prev {prev_str} on {prev.get('date')}")
        chg = r.get("change")
        if isinstance(chg, dict) and chg.get("direction") in {"up", "down"}:
            amt = chg.get("amount", "")
            parts.append(f"{chg['direction']} {amt}".strip())
    return " ".join(parts)


def format_report_prompt(facts: dict[str, Any]) -> str:
    brief = plan_report_brief(facts)
    lines = [
        "summarize report:",
        f"report: {brief['report']} | date: {brief['date']} | total: {brief['resultCount']} | out_of_range: {brief['outOfRangeCount']} | in_range: {brief['inRangeCount']}",
    ]
    if brief["outOfRangeByPanel"]:
        lines.append("out_of_range:")
        for panel, items in brief["outOfRangeByPanel"].items():
            joined = "; ".join(_format_report_item(r) for r in items)
            lines.append(f"  {panel}: {joined}")
        if brief["omittedOutOfRangeCount"] > 0:
            lines.append(f"  (+{brief['omittedOutOfRangeCount']} more out of range)")
    else:
        lines.append("out_of_range: none")

    if brief["notableInRangeChanges"]:
        joined = "; ".join(_format_report_item(r) for r in brief["notableInRangeChanges"])
        lines.append(f"notable_in_range: {joined}")
    if brief["otherInRangeCount"] > 0:
        lines.append(f"other_in_range_count: {brief['otherInRangeCount']}")

    if brief["aroundThisTest"]:
        ctx = "; ".join(
            f"{c.get('label')} {c.get('value')} ({c.get('window')})" if c.get("window") else f"{c.get('label')} {c.get('value')}"
            for c in brief["aroundThisTest"]
        )
        lines.append(f"around: {ctx}")
    return "\n".join(lines)


def plan_visit_brief(facts: dict[str, Any]) -> dict[str, Any]:
    period = facts.get("period", {})
    raw_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))

    def _change_rank(c: dict[str, Any]) -> tuple[int, int, float, str]:
        latest = c.get("latest", {})
        prev = c.get("previous", {})
        status = str(latest.get("status", c.get("status", "unknown"))).lower()
        prev_status = str(prev.get("status", "unknown")).lower()
        is_oor = 0 if status in OUT_OF_RANGE_STATUSES else 1
        status_flipped = 0 if prev_status != status else 1
        score = _relative_change_score(prev.get("value"), latest.get("value"), str(latest.get("range", c.get("range", ""))))
        return (is_oor, status_flipped, -score, str(c.get("test", "")))

    raw_changes.sort(key=_change_rank)
    selected_changes = raw_changes[:MAX_VISIT_CHANGES]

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
        "omittedChangeCount": max(0, len(raw_changes) - len(selected_changes)),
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
    chg = c.get("change")
    direction = chg.get("direction", "same") if isinstance(chg, dict) else "same"
    parts = [
        f"{c.get('test')}: {prev_val} ({prev.get('date')}) -> {lat_val} ({latest.get('date')}) [{status}]"
    ]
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
        if brief["omittedChangeCount"] > 0:
            lines.append(f"  (+{brief['omittedChangeCount']} more changes)")
    else:
        lines.append("changes: none")

    if brief["inRangeTrends"]:
        t_strs = []
        for t in brief["inRangeTrends"]:
            pts = " -> ".join(f"{_format_val(p.get('value'), p.get('unit', ''))} ({p.get('date')})" for p in t.get("points", ()))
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
            f"{h.get('metric')}: {_format_val(h.get('previousAverage'), h.get('unit', ''))} ({h.get('previousPeriod')}) -> {_format_val(h.get('currentAverage'), h.get('unit', ''))} ({h.get('currentPeriod')})"
            for h in brief["homeMetricChanges"]
        ]
        lines.append("home_changes: " + "; ".join(h_strs))

    if brief["hba1c"]:
        a = brief["hba1c"]
        unit = a.get("glucoseUnit", "mg/dL")
        lines.append(
            f"hba1c: {a.get('hba1cPercent')}% on {a.get('date')} "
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
