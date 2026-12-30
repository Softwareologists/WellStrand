"""Synthetic PHI-free ReportFacts and VisitFacts generator using the real metric catalog."""

from __future__ import annotations

import argparse
import json
import random
from collections import Counter
from datetime import date, timedelta
from pathlib import Path
from typing import Any

from narrative.clinical_rules import HIGH_ONLY_CONCERN_CODES, LOW_ONLY_CONCERN_CODES
from narrative.facts_schema import (
    AroundContextLine,
    Hba1cFact,
    HomeMetricChangeFact,
    InRangeTrendFact,
    NarrativeExample,
    ReportFacts,
    ReportResultFact,
    ResultChangeFact,
    ResultPointFact,
    UnretestedResultFact,
    VisitFacts,
    VisitTestChangeFact,
)
from synth.content_sources import CatalogMetric, load_metric_catalog

REPORT_SCENARIOS = (
    "all_normal_first",
    "all_normal_repeat",
    "single_abnormal_new",
    "multi_panel_shift",
    "improving_to_normal",
    "worsening_abnormal",
    "qualitative_change",
    "with_around_context",
)

VISIT_SCENARIOS = (
    "multi_panel_changes",
    "in_range_drift",
    "unretested_abnormal",
    "home_metric_shift",
    "hba1c_mismatch",
    "mixed_comprehensive",
    "quiet_stable_period",
)

_REPORT_TITLES = (
    "Comprehensive Metabolic Panel",
    "Annual Health Check",
    "Complete Blood Count & Lipids",
    "Follow-up Lab Panel",
    "Routine Wellness Labs",
    "Quarterly Blood Work",
)

_QUALITATIVE_TESTS = (
    ("5792-7", "Urine Glucose", "Urine Analysis", "Negative", "Trace"),
    ("5804-0", "Urine Protein", "Urine Analysis", "Negative", "Positive"),
    ("5794-3", "Urine Blood", "Urine Analysis", "Negative", "Small"),
    ("5797-6", "Urine Ketones", "Urine Analysis", "Negative", "Trace"),
    ("5802-4", "Urine Nitrite", "Urine Analysis", "Negative", "Positive"),
)

_HOME_METRICS = (
    ("Resting heart rate", "bpm", 56, 78),
    ("Daily steps", "steps", 3800, 10500),
    ("Weight", "kg", 54.0, 98.0),
    ("Sleep duration", "hrs", 5.5, 8.2),
    ("Systolic blood pressure", "mmHg", 108, 138),
    ("Exercise minutes", "min", 10, 65),
)

_MONTHS = ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")


def _fmt_date(d: date) -> str:
    return f"{d.day} {_MONTHS[d.month - 1]} {d.year}"


def _decimals_for(low: float, high: float) -> int:
    span = abs(high - low)
    if span <= 5.0:
        return 2
    if span <= 30.0:
        return 1
    return 0


def _fmt_num(value: float, decimals: int) -> str:
    if decimals == 0:
        return str(int(round(value)))
    s = f"{value:.{decimals}f}"
    if "." in s:
        s = s.rstrip("0").rstrip(".")
    return s


def _fmt_range(low: float | None, high: float | None, decimals: int) -> str:
    if low is None and high is None:
        return ""
    if low is None:
        return f"<{_fmt_num(high or 0.0, decimals)}"
    if high is None:
        return f">{_fmt_num(low, decimals)}"
    if low == 0.0:
        return f"<{_fmt_num(high, decimals)}"
    return f"{_fmt_num(low, decimals)}–{_fmt_num(high, decimals)}"


def _lab_metrics(catalog: list[CatalogMetric]) -> list[CatalogMetric]:
    excluded_panels = {"Vitals & Cardiovascular", "Activity"}
    return [
        m
        for m in catalog
        if m.panel_name not in excluded_panels
        and m.default_ref_low is not None
        and m.default_ref_high is not None
        and m.default_ref_high > m.default_ref_low
    ]


def _sample_normal_value(rng: random.Random, m: CatalogMetric) -> float:
    low = float(m.default_ref_low or 0.0)
    high = float(m.default_ref_high or 100.0)
    lo = low + 0.15 * (high - low)
    hi = high - 0.15 * (high - low)
    if lo >= hi:
        return (low + high) / 2.0
    return rng.uniform(lo, hi)


_HBA1C_CODES = {"4548-4", "17856-6"}


def _sample_abnormal_value(rng: random.Random, m: CatalogMetric, side: str | None = None) -> tuple[float, str]:
    low = float(m.default_ref_low or 0.0)
    high = float(m.default_ref_high or 100.0)
    span = high - low
    if side is None:
        if m.loinc_code in LOW_ONLY_CONCERN_CODES or "egfr" in m.canonical_name.lower() or "hdl" in m.canonical_name.lower():
            side = "low"
        elif m.loinc_code in HIGH_ONLY_CONCERN_CODES or low <= 0.0:
            side = "high"
        else:
            side = rng.choice(("low", "high"))
    if side == "low" and low > 0.0:
        min_floor = 1.0 if _decimals_for(low, high) == 0 else 0.1
        val = max(float(m.plausible_min or min_floor), min_floor, low - rng.uniform(0.08, 0.40) * span)
        if val >= low:
            val = max(min_floor, low * 0.85)
        return (val, "low")
    val = min(float(m.plausible_max or high * 2.0), high + rng.uniform(0.08, 0.45) * span)
    if val <= high:
        val = high * 1.15
    return (val, "high")


def _build_change(prev_val: float, curr_val: float, decimals: int) -> ResultChangeFact:
    p_txt = _fmt_num(prev_val, decimals)
    c_txt = _fmt_num(curr_val, decimals)
    if p_txt == c_txt:
        return ResultChangeFact("same")
    direction = "up" if curr_val > prev_val else "down"
    return ResultChangeFact(direction=direction, amount=_fmt_num(abs(curr_val - prev_val), decimals))


def _make_around_lines(rng: random.Random, *, include_cycle: bool = False) -> tuple[AroundContextLine, ...]:
    candidates = [
        AroundContextLine("Weight", f"{rng.uniform(54, 96):.1f} kg", "nearest within 7 days"),
        AroundContextLine("Average daily steps", f"{rng.randint(3500, 11000):,}", "7 days before"),
        AroundContextLine("Average sleep", f"{rng.uniform(5.2, 8.4):.1f} hrs", "7 days before"),
        AroundContextLine("Resting heart rate", f"{rng.randint(54, 82)} bpm", "30 days before"),
        AroundContextLine("Average blood pressure", f"{rng.randint(108, 136)}/{rng.randint(68, 86)} mmHg", "30 days before"),
        AroundContextLine("Exercise minutes", f"{rng.randint(60, 260)} min", "7 days before"),
    ]
    k = rng.randint(2, 4)
    chosen = rng.sample(candidates, k=min(k, len(candidates)))
    if include_cycle:
        chosen.append(AroundContextLine("Cycle day", f"day {rng.randint(1, 28)}", "at draw date"))
    return tuple(chosen)


def _generate_report(
    rng: random.Random,
    metrics: list[CatalogMetric],
    scenario: str,
) -> ReportFacts:
    draw_date = date(2025, 1, 1) + timedelta(days=rng.randint(0, 700))
    prev_date = draw_date - timedelta(days=rng.randint(60, 240))
    title = rng.choice(_REPORT_TITLES)

    panel_size = rng.randint(6, min(14, len(metrics)))
    chosen = rng.sample(metrics, k=panel_size)
    results: list[ReportResultFact] = []

    if scenario == "all_normal_first":
        for m in chosen:
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            val = _sample_normal_value(rng, m)
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(val, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status="normal",
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                )
            )
    elif scenario == "all_normal_repeat":
        for i, m in enumerate(chosen):
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            curr = _sample_normal_value(rng, m)
            prev = _sample_normal_value(rng, m) if i < max(2, panel_size // 2) else None
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(curr, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status="normal",
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                    previous_value=_fmt_num(prev, dec) if prev is not None else None,
                    previous_date=_fmt_date(prev_date) if prev is not None else None,
                    change=_build_change(prev, curr, dec) if prev is not None else None,
                )
            )
    elif scenario in {"single_abnormal_new", "multi_panel_shift", "with_around_context"}:
        if scenario == "single_abnormal_new":
            oor_count = 1
        elif scenario == "multi_panel_shift":
            oor_count = rng.randint(3, min(6, panel_size))
        else:
            oor_count = rng.randint(1, 3)

        for i, m in enumerate(chosen):
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            if i < oor_count:
                curr, status = _sample_abnormal_value(rng, m)
                has_prev = scenario != "single_abnormal_new" and rng.random() < 0.7
            else:
                curr, status = _sample_normal_value(rng, m), "normal"
                has_prev = rng.random() < 0.5
            prev = _sample_normal_value(rng, m) if has_prev else None
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(curr, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status=status,
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                    previous_value=_fmt_num(prev, dec) if prev is not None else None,
                    previous_date=_fmt_date(prev_date) if prev is not None else None,
                    change=_build_change(prev, curr, dec) if prev is not None else None,
                )
            )
    elif scenario == "improving_to_normal":
        improved_n = rng.randint(1, 3)
        for i, m in enumerate(chosen):
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            curr = _sample_normal_value(rng, m)
            if i < improved_n:
                prev, _ = _sample_abnormal_value(rng, m)
            else:
                prev = _sample_normal_value(rng, m) if rng.random() < 0.6 else None
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(curr, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status="normal",
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                    previous_value=_fmt_num(prev, dec) if prev is not None else None,
                    previous_date=_fmt_date(prev_date) if prev is not None else None,
                    change=_build_change(prev, curr, dec) if prev is not None else None,
                )
            )
    elif scenario == "worsening_abnormal":
        worse_n = rng.randint(1, 3)
        for i, m in enumerate(chosen):
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            if i < worse_n:
                prev, side = _sample_abnormal_value(rng, m)
                span = high - low
                delta = rng.uniform(0.08, 0.25) * span
                curr = prev + delta if side == "high" else max(0.1, prev - delta)
                status = side
            else:
                curr, status = _sample_normal_value(rng, m), "normal"
                prev = _sample_normal_value(rng, m) if rng.random() < 0.5 else None
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(curr, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status=status,
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                    previous_value=_fmt_num(prev, dec) if prev is not None else None,
                    previous_date=_fmt_date(prev_date) if prev is not None else None,
                    change=_build_change(prev, curr, dec) if prev is not None else None,
                )
            )
    else:
        for m in chosen[: max(5, panel_size - 2)]:
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            curr = _sample_normal_value(rng, m)
            results.append(
                ReportResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(curr, dec),
                    unit=m.canonical_unit,
                    range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
                    status="normal",
                    date=_fmt_date(draw_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                )
            )
        for code, name, panel, neg_val, pos_val in rng.sample(_QUALITATIVE_TESTS, k=rng.randint(1, 2)):
            flipped = rng.random() < 0.7
            results.append(
                ReportResultFact(
                    test=name,
                    value=pos_val if flipped else neg_val,
                    status="abnormal" if flipped else "normal",
                    date=_fmt_date(draw_date),
                    panel=panel,
                    canonical_code=code,
                    previous_value=neg_val,
                    previous_date=_fmt_date(prev_date),
                    change=ResultChangeFact("same"),
                )
            )

    around: tuple[AroundContextLine, ...] = ()
    if scenario == "with_around_context" or rng.random() < 0.35:
        around = _make_around_lines(rng, include_cycle=(scenario == "with_around_context" and rng.random() < 0.5))

    return ReportFacts(
        report=title,
        date=_fmt_date(draw_date),
        results=tuple(results),
        around_this_test=around,
    )


def _make_visit_change(
    rng: random.Random,
    m: CatalogMetric,
    prev_date: date,
    latest_date: date,
    *,
    force_abnormal: bool = False,
    allow_abnormal: bool = True,
    with_context: bool = False,
) -> VisitTestChangeFact:
    low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
    dec = _decimals_for(low, high)
    prev_val = _sample_normal_value(rng, m)
    prev_status = "normal"
    if force_abnormal or (allow_abnormal and rng.random() < 0.55):
        latest_val, latest_status = _sample_abnormal_value(rng, m)
    else:
        latest_val, latest_status = _sample_normal_value(rng, m), "normal"
    ctx: tuple[str, ...] = ()
    if with_context:
        ctx = (
            f"Weight near {_fmt_date(prev_date)}: {rng.uniform(58, 92):.1f} kg",
            f"Weight near {_fmt_date(latest_date)}: {rng.uniform(58, 92):.1f} kg",
        )
    return VisitTestChangeFact(
        test=m.canonical_name,
        panel=m.panel_name,
        canonical_code=m.loinc_code,
        previous=ResultPointFact(
            value=_fmt_num(prev_val, dec),
            unit=m.canonical_unit,
            date=_fmt_date(prev_date),
            status=prev_status,
            range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
        ),
        latest=ResultPointFact(
            value=_fmt_num(latest_val, dec),
            unit=m.canonical_unit,
            date=_fmt_date(latest_date),
            status=latest_status,
            range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
        ),
        change=_build_change(prev_val, latest_val, dec),
        context=ctx,
    )


def _make_in_range_trend(rng: random.Random, m: CatalogMetric, end_date: date) -> InRangeTrendFact:
    low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
    span = high - low
    dec = _decimals_for(low, high)
    direction = rng.choice(("up", "down"))
    n_pts = rng.choice((3, 4))
    start = low + (0.20 if direction == "up" else 0.80) * span
    step = (0.55 * span / (n_pts - 1)) * (1.0 if direction == "up" else -1.0)
    pts = []
    for i in range(n_pts):
        pt_date = end_date - timedelta(days=(n_pts - 1 - i) * rng.randint(65, 115))
        val = start + i * step
        pts.append(
            ResultPointFact(
                value=_fmt_num(val, dec),
                unit=m.canonical_unit,
                date=_fmt_date(pt_date),
                status="normal",
            )
        )
    return InRangeTrendFact(
        test=m.canonical_name,
        direction=direction,
        panel=m.panel_name,
        canonical_code=m.loinc_code,
        unit=m.canonical_unit,
        range_text=_fmt_range(m.default_ref_low, m.default_ref_high, dec),
        points=tuple(pts),
    )


def _make_between_visits(rng: random.Random, count: int) -> tuple[dict[str, Any], ...]:
    items = []
    for name, unit, lo, hi in rng.sample(_HOME_METRICS, k=min(count, len(_HOME_METRICS))):
        is_int = isinstance(lo, int) and isinstance(hi, int)
        avg = rng.randint(lo, hi) if is_int else round(rng.uniform(lo, hi), 1)
        mn = max(0, avg - rng.randint(2, 10)) if is_int else round(max(0.1, avg - rng.uniform(0.3, 1.2)), 1)
        mx = (avg + rng.randint(2, 10)) if is_int else round(avg + rng.uniform(0.3, 1.2), 1)
        items.append(
            {
                "metric": name,
                "average": str(avg),
                "min": str(mn),
                "max": str(mx),
                "days": rng.randint(12, 90),
                "unit": unit,
            }
        )
    return tuple(items)


def _make_home_metric_change(rng: random.Random, start_date: date, end_date: date) -> HomeMetricChangeFact:
    name, unit, lo, hi = rng.choice(_HOME_METRICS)
    span_days = max(30, (end_date - start_date).days)
    prev_end = start_date - timedelta(days=1)
    prev_start = prev_end - timedelta(days=span_days)
    is_int = isinstance(lo, int) and isinstance(hi, int)
    base = rng.randint(lo, hi) if is_int else rng.uniform(lo, hi)
    mult = rng.choice((rng.uniform(0.72, 0.88), rng.uniform(1.12, 1.32)))
    curr = base * mult
    return HomeMetricChangeFact(
        metric=name,
        unit=unit,
        previous_average=str(int(round(base))) if is_int else f"{base:.1f}",
        previous_period=f"{_fmt_date(prev_start)} to {_fmt_date(prev_end)}",
        current_average=str(int(round(curr))) if is_int else f"{curr:.1f}",
        current_period=f"{_fmt_date(start_date)} to {_fmt_date(end_date)}",
    )


def _make_hba1c_fact(rng: random.Random, latest_date: date) -> Hba1cFact:
    a1c = round(rng.uniform(5.7, 8.2), 1)
    eag = int(round(28.7 * a1c - 46.7))
    diff = rng.choice((-1, 1)) * rng.randint(22, 42)
    home_avg = max(70, eag + diff)
    return Hba1cFact(
        hba1c_percent=f"{a1c:.1f}",
        date=_fmt_date(latest_date),
        estimated_average_glucose=str(eag),
        home_average_glucose=str(home_avg),
        glucose_unit="mg/dL",
    )


def _generate_visit(
    rng: random.Random,
    metrics: list[CatalogMetric],
    scenario: str,
) -> VisitFacts:
    period_end = date(2025, 6, 1) + timedelta(days=rng.randint(0, 560))
    period_start = period_end - timedelta(days=rng.randint(90, 210))
    prev_draw = period_start - timedelta(days=rng.randint(10, 90))
    latest_draw = period_end - timedelta(days=rng.randint(3, 35))

    changes: list[VisitTestChangeFact] = []
    qual_changes: list[VisitTestChangeFact] = []
    unretested: list[UnretestedResultFact] = []
    trends: list[InRangeTrendFact] = []
    home_changes: list[HomeMetricChangeFact] = []
    hba1c: Hba1cFact | None = None
    between: tuple[dict[str, Any], ...] = ()
    gaps: list[dict[str, Any]] = []

    if scenario == "multi_panel_changes":
        sampled = rng.sample(metrics, k=min(len(metrics), rng.randint(3, 6)))
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=(i < 3), with_context=(i == 0)) for i, m in enumerate(sampled)]
        between = _make_between_visits(rng, 2)
    elif scenario == "in_range_drift":
        sampled = rng.sample(metrics, k=min(len(metrics), 3))
        trends = [_make_in_range_trend(rng, m, latest_draw) for m in sampled[: rng.randint(1, 2)]]
        changes = [_make_visit_change(rng, sampled[-1], prev_draw, latest_draw, force_abnormal=False, allow_abnormal=False)]
    elif scenario == "unretested_abnormal":
        sampled = rng.sample(metrics, k=min(len(metrics), 4))
        old_date = period_end - timedelta(days=rng.randint(110, 260))
        for m in sampled[: rng.randint(1, 2)]:
            low, high = float(m.default_ref_low or 0.0), float(m.default_ref_high or 100.0)
            dec = _decimals_for(low, high)
            val, status = _sample_abnormal_value(rng, m)
            unretested.append(
                UnretestedResultFact(
                    test=m.canonical_name,
                    value=_fmt_num(val, dec),
                    unit=m.canonical_unit,
                    status=status,
                    date=_fmt_date(old_date),
                    panel=m.panel_name,
                    canonical_code=m.loinc_code,
                )
            )
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=(i == 0)) for i, m in enumerate(sampled[2:])]
    elif scenario == "home_metric_shift":
        sampled = rng.sample(metrics, k=2)
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=(i == 0)) for i, m in enumerate(sampled)]
        home_changes = [_make_home_metric_change(rng, period_start, period_end) for _ in range(rng.randint(1, 2))]
        between = _make_between_visits(rng, 3)
    elif scenario == "hba1c_mismatch":
        hba1c = _make_hba1c_fact(rng, latest_draw)
        non_a1c = [m for m in metrics if m.loinc_code not in _HBA1C_CODES]
        sampled = rng.sample(non_a1c, k=2)
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=(i == 0)) for i, m in enumerate(sampled)]
        between = _make_between_visits(rng, 2)
    elif scenario == "mixed_comprehensive":
        include_a1c = rng.random() < 0.5
        if include_a1c:
            hba1c = _make_hba1c_fact(rng, latest_draw)
        pool = [m for m in metrics if m.loinc_code not in _HBA1C_CODES] if include_a1c else metrics
        sampled = rng.sample(pool, k=min(len(pool), 6))
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=(i < 2), with_context=(i == 0)) for i, m in enumerate(sampled[:4])]
        trends = [_make_in_range_trend(rng, sampled[4], latest_draw)]
        low, high = float(sampled[5].default_ref_low or 0.0), float(sampled[5].default_ref_high or 100.0)
        dec = _decimals_for(low, high)
        u_val, u_status = _sample_abnormal_value(rng, sampled[5])
        unretested = [
            UnretestedResultFact(
                test=sampled[5].canonical_name,
                value=_fmt_num(u_val, dec),
                unit=sampled[5].canonical_unit,
                status=u_status,
                date=_fmt_date(period_end - timedelta(days=rng.randint(120, 220))),
                panel=sampled[5].panel_name,
                canonical_code=sampled[5].loinc_code,
            )
        ]
        home_changes = [_make_home_metric_change(rng, period_start, period_end)]
        if rng.random() < 0.4:
            q_code, q_name, q_panel, neg_val, pos_val = rng.choice(_QUALITATIVE_TESTS)
            qual_changes = [
                VisitTestChangeFact(
                    test=q_name,
                    panel=q_panel,
                    canonical_code=q_code,
                    previous=ResultPointFact(value=neg_val, date=_fmt_date(prev_draw), status="normal"),
                    latest=ResultPointFact(value=pos_val, date=_fmt_date(latest_draw), status="abnormal"),
                    change=ResultChangeFact("same"),
                )
            ]
        between = _make_between_visits(rng, 3)
        gap_metric, _, _, _ = rng.choice(_HOME_METRICS)
        gaps = [{"metric": gap_metric, "lastReading": _fmt_date(period_end - timedelta(days=rng.randint(40, 120)))}]
    else:
        sampled = rng.sample(metrics, k=2)
        changes = [_make_visit_change(rng, m, prev_draw, latest_draw, force_abnormal=False, allow_abnormal=False) for m in sampled]
        between = _make_between_visits(rng, 2)

    return VisitFacts(
        period_start=_fmt_date(period_start),
        period_end=_fmt_date(period_end),
        changes=tuple(changes),
        qualitative_changes=tuple(qual_changes),
        unretested=tuple(unretested),
        in_range_trends=tuple(trends),
        home_metric_changes=tuple(home_changes),
        hba1c=hba1c,
        between_visits=between,
        not_recorded_recently=tuple(gaps),
    )


def _split_for_index(idx: int, total: int) -> str:
    train_cut = int(total * 0.8)
    val_cut = int(total * 0.9)
    if idx < train_cut:
        return "train"
    if idx < val_cut:
        return "val"
    return "test"


def generate_dataset(
    *,
    report_count: int = 4000,
    visit_count: int = 4000,
    seed: int = 42,
) -> tuple[dict[str, list[NarrativeExample]], dict[str, Any]]:
    rng = random.Random(seed)
    metrics = _lab_metrics(load_metric_catalog())
    if len(metrics) < 8:
        raise ValueError(f"Expected >= 8 lab metrics from catalog, got {len(metrics)}")

    reports: list[NarrativeExample] = []
    for i in range(report_count):
        scenario = REPORT_SCENARIOS[i % len(REPORT_SCENARIOS)]
        facts = _generate_report(rng, metrics, scenario)
        reports.append(
            NarrativeExample(
                example_id=f"rep_{i:05d}",
                task="report_summary",
                scenario=scenario,
                split="train",
                facts=facts.to_dict(),
            )
        )

    visits: list[NarrativeExample] = []
    for i in range(visit_count):
        scenario = VISIT_SCENARIOS[i % len(VISIT_SCENARIOS)]
        facts = _generate_visit(rng, metrics, scenario)
        visits.append(
            NarrativeExample(
                example_id=f"vis_{i:05d}",
                task="visit_prep",
                scenario=scenario,
                split="train",
                facts=facts.to_dict(),
            )
        )

    rng.shuffle(reports)
    rng.shuffle(visits)

    by_split: dict[str, list[NarrativeExample]] = {"train": [], "val": [], "test": []}
    for group in (reports, visits):
        n = len(group)
        for idx, ex in enumerate(group):
            split = _split_for_index(idx, n)
            by_split[split].append(
                NarrativeExample(
                    example_id=ex.example_id,
                    task=ex.task,
                    scenario=ex.scenario,
                    split=split,
                    facts=ex.facts,
                )
            )

    for split_list in by_split.values():
        split_list.sort(key=lambda e: e.example_id)

    stats = {
        "seed": seed,
        "report_count": report_count,
        "visit_count": visit_count,
        "catalog_lab_metrics": len(metrics),
        "splits": {s: len(v) for s, v in by_split.items()},
        "report_scenarios": dict(sorted(Counter(e.scenario for e in reports).items())),
        "visit_scenarios": dict(sorted(Counter(e.scenario for e in visits).items())),
    }
    return by_split, stats


def write_dataset(out_dir: Path, *, report_count: int = 4000, visit_count: int = 4000, seed: int = 42) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    by_split, stats = generate_dataset(report_count=report_count, visit_count=visit_count, seed=seed)
    for split, rows in by_split.items():
        path = out_dir / f"{split}_facts.jsonl"
        with path.open("w", encoding="utf-8") as f:
            for row in rows:
                f.write(json.dumps(row.to_dict(), ensure_ascii=False) + "\n")
    (out_dir / "stats.json").write_text(json.dumps(stats, indent=2) + "\n", encoding="utf-8")
    return stats


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=Path("data/narrative"))
    parser.add_argument("--report-count", type=int, default=4000)
    parser.add_argument("--visit-count", type=int, default=4000)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    stats = write_dataset(
        args.out_dir,
        report_count=args.report_count,
        visit_count=args.visit_count,
        seed=args.seed,
    )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
