"""Phase 2 tests: Stage 2 content determination, signal-to-noise & typed plans."""

from __future__ import annotations

from datetime import date

from narrative.nlg import generate_report_narrative, generate_visit_narrative
from narrative.nlg.normalizer import (
    _is_abnormal_vital,
    _metric_dedup_key,
    _parse_period_end_date,
    determine_report_content,
    determine_visit_content,
)
from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    TrackingGap,
    TrendPoint,
)
from narrative.verifier import verify_narrative


def _obs(
    name: str,
    code: str,
    value: str,
    unit: str,
    status: str,
    panel: str = "Other Results",
    *,
    range_text: str = "",
    previous: dict | None = None,
    obs_date: str = "12 Jan 2026",
) -> dict:
    item: dict = {
        "test": name,
        "canonicalCode": code,
        "value": value,
        "unit": unit,
        "status": status,
        "panel": panel,
        "date": obs_date,
    }
    if range_text:
        item["range"] = range_text
    if previous is not None:
        item["previous"] = previous
    return item


def test_favorable_in_range_trends_filtered_with_polarity_rules() -> None:
    facts = {
        "period": {"start": "1 Jul 2025", "end": "12 Jan 2026"},
        "changes": [],
        "inRangeTrends": [
            {"test": "Total Bilirubin", "canonicalCode": "1975-2", "direction": "down", "unit": "mg/dL", "points": [{"value": "0.9"}, {"value": "0.5"}]},
            {"test": "LDL Cholesterol", "canonicalCode": "13457-7", "direction": "down", "unit": "mg/dL", "points": [{"value": "95"}, {"value": "70"}]},
            {"test": "Creatinine", "canonicalCode": "2160-0", "direction": "down", "unit": "mg/dL", "points": [{"value": "1.1"}, {"value": "0.8"}]},
            {"test": "ALT", "canonicalCode": "1742-6", "direction": "down", "unit": "U/L", "points": [{"value": "40"}, {"value": "20"}]},
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "unit": "mg/dL", "points": [{"value": "52"}, {"value": "85"}]},
            {"test": "eGFR", "canonicalCode": "33914-3", "direction": "up", "unit": "mL/min/1.73m2", "points": [{"value": "75"}, {"value": "98"}]},
            # Two-sided Fasting Glucose down MUST be kept.
            {"test": "Fasting Glucose", "canonicalCode": "2345-7", "direction": "down", "unit": "mg/dL", "points": [{"value": "96"}, {"value": "74"}]},
            # Extreme HDL > 100 mg/dL MUST be kept.
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "unit": "mg/dL", "points": [{"value": "88"}, {"value": "105"}]},
            # Unfavorable LDL up MUST be kept.
            {"test": "LDL Cholesterol", "canonicalCode": "13457-7", "direction": "up", "unit": "mg/dL", "points": [{"value": "60"}, {"value": "94"}]},
            # Fail-safe HDL cases MUST NOT be dropped.
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "unit": "mg/dL", "points": [{"value": "70"}, {"value": ">100"}]},
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "unit": "mg/dL", "points": [{"value": "70"}, {"value": "<120"}]},
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "points": [{"value": "60"}, {"value": "85"}]},
            {"test": "Cholesterol, HDL", "direction": "up", "unit": "mg/dL", "points": [{"value": "60"}, {"value": "85"}]},
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "direction": "up", "unit": "mg/dL", "points": []},
        ],
    }
    plan = determine_visit_content(facts)
    assert all(isinstance(t, InRangeTrend) for t in plan.in_range_trends)
    assert all(isinstance(p, TrendPoint) for t in plan.in_range_trends for p in t.points)
    kept = [(t.test, t.direction, t.points[-1].value if t.points else None) for t in plan.in_range_trends]
    assert kept == [
        ("Fasting Glucose", "down", "74"),
        ("HDL Cholesterol", "up", "105"),
        ("LDL Cholesterol", "up", "94"),
        ("HDL Cholesterol", "up", ">100"),
        ("HDL Cholesterol", "up", "<120"),
        ("HDL Cholesterol", "up", "85"),
        ("Cholesterol, HDL", "up", "85"),
        ("HDL Cholesterol", "up", None),
    ]


def test_around_this_test_relevance_and_abnormal_vitals() -> None:
    around = [
        {"label": "Exercise minutes", "value": "68 min", "window": "7 days before"},
        {"label": "Weight", "value": "80.4 kg", "window": "nearest within 7 days"},
        {"label": "Average daily steps", "value": "8,576", "window": "7 days before"},
        {"label": "Average blood pressure", "value": "112/75 mmHg", "window": "30 days before"},
        {"label": "Cycle day", "value": "day 15", "window": "at draw date"},
    ]

    # Glycemic flag drops routine normal vitals AND cycle day 15.
    glycemic = {
        "resultCount": 1,
        "results": [_obs("Hemoglobin A1c", "4548-4", "5.9", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6")],
        "aroundThisTest": around,
    }
    g_plan = determine_report_content(glycemic)
    assert all(isinstance(a, AroundContextItem) for a in g_plan.around_context)
    assert g_plan.around_context == ()

    # Abnormal vital IS kept on non-critical abnormal report.
    glycemic_abn = {
        "resultCount": 1,
        "results": [_obs("Hemoglobin A1c", "4548-4", "5.9", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6")],
        "aroundThisTest": [
            *around,
            {"label": "Average blood pressure", "value": "148/92 mmHg", "window": "7 days before"},
        ],
    }
    assert [(a.label, a.value) for a in determine_report_content(glycemic_abn).around_context] == [
        ("Average blood pressure", "148/92 mmHg"),
    ]

    # Hematology keeps cycle day, drops exercise/steps/weight/normal BP.
    cbc = {
        "resultCount": 1,
        "results": [_obs("Hemoglobin", "718-7", "10.8", "g/dL", "low", "Complete Blood Count", range_text="12–17.5")],
        "aroundThisTest": around,
    }
    assert [a.label for a in determine_report_content(cbc).around_context] == ["Cycle day"]

    # Urine blood specifically allows cycle day (dropping normal weight and normal BP).
    urine_blood = {
        "resultCount": 1,
        "results": [_obs("Urine Blood", "5794-3", "Small", "", "abnormal", "Urine Analysis")],
        "aroundThisTest": around,
    }
    assert [a.label for a in determine_report_content(urine_blood).around_context] == ["Cycle day"]

    # All-normal report suppresses aroundThisTest completely (no abnormal lab for context to elaborate on).
    all_normal = {
        "resultCount": 1,
        "results": [_obs("TSH", "3016-3", "2.0", "uIU/mL", "normal", "Thyroid Panel", range_text="0.4–4")],
        "aroundThisTest": [
            {"label": "Average blood pressure", "value": "118/76 mmHg", "window": "30 days before"},
            {"label": "Average blood pressure", "value": "148/92 mmHg", "window": "7 days before"},
            {"label": "Average sleep", "value": "5.4 hrs", "window": "7 days before"},
            {"label": "Resting heart rate", "value": "104 bpm", "window": "7 days before"},
            {"label": "Average daily steps", "value": "2,400", "window": "7 days before"},
            {"label": "Cycle day", "value": "day 15", "window": "at draw date"},
        ],
    }
    assert determine_report_content(all_normal).around_context == ()


def test_home_metric_polarity_suppression_and_salience() -> None:
    # Actionable visit suppresses benign sleep improvement while keeping adverse BP spike.
    vis_act = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [
            {
                "test": "AST",
                "canonicalCode": "1920-8",
                "panel": "Liver Function",
                "previous": {"value": "16", "unit": "U/L", "status": "normal", "date": "1 Jan 2026"},
                "latest": {"value": "59", "unit": "U/L", "status": "high", "date": "12 Jun 2026"},
                "status": "high",
            }
        ],
        "homeMetricChanges": [
            {"metric": "Sleep duration", "previousAverage": "5.5", "currentAverage": "6.5", "unit": "hrs"},
            {"metric": "Systolic blood pressure", "previousAverage": "152", "currentAverage": "132", "unit": "mmHg"},
            {"metric": "Systolic blood pressure", "previousAverage": "125", "currentAverage": "154", "unit": "mmHg"},
            {"metric": "Resting heart rate", "previousAverage": "60", "currentAverage": "78", "unit": "bpm"},
            {"metric": "Daily steps", "previousAverage": "8000", "currentAverage": "5000", "unit": "steps"},
            {"metric": "Weight", "previousAverage": "70.0", "currentAverage": "78.0", "unit": "kg"},
        ],
    }
    plan_act = determine_visit_content(vis_act)
    assert all(isinstance(h, HomeMetricChange) for h in plan_act.home_metric_changes)
    kept = [(h.metric, h.current_average, h.polarity, h.is_clinically_salient) for h in plan_act.home_metric_changes]
    assert kept == [
        ("Systolic blood pressure", "154", HomeMetricPolarity.ADVERSE, True),
        ("Resting heart rate", "78", HomeMetricPolarity.ADVERSE, True),
        ("Daily steps", "5000", HomeMetricPolarity.ADVERSE, True),
        ("Weight", "78.0", HomeMetricPolarity.ADVERSE, True),
    ]
    out_act = generate_visit_narrative(vis_act)
    assert "sleep" not in out_act.lower()
    assert verify_narrative("visit_prep", vis_act, out_act).ok

    # Quiet visit keeps healthy-up improvement.
    vis_quiet = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "homeMetricChanges": [
            {"metric": "Sleep duration", "previousAverage": "5.5", "currentAverage": "6.5", "unit": "hrs"},
            {"metric": "Systolic blood pressure", "previousAverage": "152", "currentAverage": "132", "unit": "mmHg"},
        ],
    }
    plan_quiet = determine_visit_content(vis_quiet)
    assert [(h.metric, h.polarity) for h in plan_quiet.home_metric_changes] == [
        ("Sleep duration", HomeMetricPolarity.BENIGN_IMPROVEMENT),
        ("Systolic blood pressure", HomeMetricPolarity.BENIGN_IMPROVEMENT),
    ]

    # Sleep 9.0 -> 12.0 hrs (hypersomnia) is flagged ADVERSE and clinically salient.
    vis_hypersomnia = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "homeMetricChanges": [
            {"metric": "Sleep duration", "previousAverage": "9.0", "currentAverage": "12.0", "unit": "hrs"},
        ],
    }
    plan_hyper = determine_visit_content(vis_hypersomnia)
    assert plan_hyper.home_metric_changes[0].polarity == HomeMetricPolarity.ADVERSE
    assert plan_hyper.home_metric_changes[0].is_clinically_salient is True
    out_hyper = generate_visit_narrative(vis_hypersomnia)
    assert "does that look good" not in out_hyper.lower()
    assert "should we talk about that?" in out_hyper
    assert verify_narrative("visit_prep", vis_hypersomnia, out_hyper).ok

    # Steep normotensive BP/RHR plunges are flagged ADVERSE and clinically salient; weight loss is NEUTRAL & salient.
    vis_plunges = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "homeMetricChanges": [
            {"metric": "Systolic blood pressure", "previousAverage": "120", "currentAverage": "91", "unit": "mmHg"},
            {"metric": "Resting heart rate", "previousAverage": "72", "currentAverage": "53", "unit": "bpm"},
            {"metric": "Weight", "previousAverage": "80.0", "currentAverage": "72.0", "unit": "kg"},
        ],
    }
    pl_plan = determine_visit_content(vis_plunges)
    assert [(h.metric, h.polarity, h.is_clinically_salient) for h in pl_plan.home_metric_changes] == [
        ("Systolic blood pressure", HomeMetricPolarity.ADVERSE, True),
        ("Resting heart rate", HomeMetricPolarity.ADVERSE, True),
        ("Weight", HomeMetricPolarity.NEUTRAL, True),
    ]

    # "sys/dia" BP pairs check both systolic & diastolic thresholds and deltas.
    vis_bp_pairs = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "homeMetricChanges": [
            {"metric": "Blood pressure", "previousAverage": "120/80", "currentAverage": "125/55", "unit": "mmHg"},
            {"metric": "Blood pressure", "previousAverage": "115/60", "currentAverage": "125/85", "unit": "mmHg"},
            {"metric": "Blood pressure", "previousAverage": "152/96", "currentAverage": "128/78", "unit": "mmHg"},
        ],
    }
    bp_plan = determine_visit_content(vis_bp_pairs)
    assert [(h.current_average, h.polarity, h.is_clinically_salient) for h in bp_plan.home_metric_changes] == [
        ("125/55", HomeMetricPolarity.ADVERSE, True),
        ("125/85", HomeMetricPolarity.ADVERSE, True),
        ("128/78", HomeMetricPolarity.BENIGN_IMPROVEMENT, False),
    ]


def test_gaps_and_between_visits_dedup_and_no_stage2_preslicing() -> None:
    facts = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "hba1c": {"hba1cPercent": "6.8", "date": "12 Jun 2026", "estimatedAverageGlucose": "148", "homeAverageGlucose": "118", "glucoseUnit": "mg/dL"},
        "homeMetricChanges": [
            {"metric": "Daily steps", "previousAverage": "9000", "currentAverage": "6000", "unit": "steps"},
            {"metric": "Sleep duration", "previousAverage": "7.5", "currentAverage": "5.8", "unit": "hrs"},
            {"metric": "Resting heart rate", "previousAverage": "60", "currentAverage": "76", "unit": "bpm"},
            {"metric": "Exercise minutes", "previousAverage": "45", "currentAverage": "25", "unit": "min"},
        ],
        "betweenVisits": [
            {"metric": "Daily steps", "average": "6000", "days": 30, "unit": "steps"},
            {"metric": "Weight", "average": "75.0", "days": 30, "unit": "kg"},
            {"metric": "Systolic blood pressure", "average": "118", "days": 30, "unit": "mmHg"},
        ],
        "notRecordedRecently": [
            {"metric": "Daily steps", "lastReading": "1 Jan 2026"},
            {"metric": "Weight", "lastReading": "1 Jan 2026"},
            {"metric": "Mood", "lastReading": "1 Jan 2026"},
            {"metric": "Hydration", "lastReading": "2 Jan 2026"},
            {"metric": "Caffeine", "lastReading": "3 Jan 2026"},
        ],
    }
    plan = determine_visit_content(facts)
    assert isinstance(plan.hba1c, Hba1cDiscordance)
    assert len(plan.home_metric_changes) == 4  # no [:3] truncation
    # Quiet-visit gating suppresses betweenVisits when hba1c or homeMetricChanges exist.
    assert plan.between_visits == ()
    assert all(isinstance(g, TrackingGap) for g in plan.gaps)
    assert [g.metric for g in plan.gaps] == ["Weight", "Mood", "Hydration", "Caffeine"]  # no [:2] truncation

    # On a quiet visit with no labs/hba1c/trends/home changes, betweenVisits & gap dedup work.
    quiet_bv = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "betweenVisits": [
            {"metric": "Weight", "average": "75.0", "days": 30, "unit": "kg"},
            {"metric": "Blood pressure", "average": "118/76", "days": 30, "unit": "mmHg"},
        ],
        "notRecordedRecently": [
            {"metric": "Weight", "lastReading": "1 Jan 2026"},
            {"metric": "Diastolic blood pressure", "lastReading": "1 Jan 2026"},
            {"metric": "Mood", "lastReading": "1 Jan 2026"},
        ],
    }
    q_plan = determine_visit_content(quiet_bv)
    assert [b.metric for b in q_plan.between_visits] == ["Weight", "Blood pressure"]
    assert [g.metric for g in q_plan.gaps] == ["Mood"]  # bp covers diastolic_bp


def test_notable_in_range_shift_surfacing_and_collapsing() -> None:
    # eGFR 115 -> 62 vs 60–150: 46% drop (>=30%) and 2/90 = 2.2% from lower bound (<=15%).
    egfr_drop = {
        "resultCount": 2,
        "results": [
            _obs(
                "eGFR", "33914-3", "62", "mL/min/1.73m2", "normal", "Kidney Function",
                range_text="60–150", previous={"value": "115", "date": "1 Jan 2025"},
            ),
            _obs("TSH", "3016-3", "2.1", "uIU/mL", "normal", "Thyroid Panel", range_text="0.4–4"),
        ],
    }
    plan = determine_report_content(egfr_drop)
    assert [o.name for o in plan.notable_in_range_shifts] == ["eGFR"]
    out = generate_report_narrative(egfr_drop)
    assert "remained within range" in out
    assert "close to the lower limit" in out
    assert "115 to 62" in out
    assert "30%" not in out and "15%" not in out
    assert verify_narrative("report_summary", egfr_drop, out).ok

    # LDL 18 -> 58 vs <99: steep (222%) but NOT near boundary (41/99 = 41% > 15%) -> collapsed.
    ldl_mid = {
        "resultCount": 1,
        "results": [
            _obs(
                "LDL Cholesterol", "13457-7", "58", "mg/dL", "normal", "Lipid Profile",
                range_text="<99", previous={"value": "18", "date": "1 Jan 2025"},
            ),
        ],
    }
    assert determine_report_content(ldl_mid).notable_in_range_shifts == ()

    # Hemoglobin 16 -> 12.2 vs 12–17.5: 69% of span (>=45% span-fraction threshold) -> surfaced.
    hgb_span = {
        "resultCount": 1,
        "results": [
            _obs(
                "Hemoglobin", "718-7", "12.2", "g/dL", "normal", "Complete Blood Count",
                range_text="12–17.5", previous={"value": "16", "date": "1 Jan 2025"},
            ),
        ],
    }
    assert [o.name for o in determine_report_content(hgb_span).notable_in_range_shifts] == ["Hemoglobin"]

    # Hemoglobin 14.0 -> 12.2 vs 12–17.5: 32.7% of span (<45% span-fraction threshold) -> collapsed.
    hgb_small = {
        "resultCount": 1,
        "results": [
            _obs(
                "Hemoglobin", "718-7", "12.2", "g/dL", "normal", "Complete Blood Count",
                range_text="12–17.5", previous={"value": "14.0", "date": "1 Jan 2025"},
            ),
        ],
    }
    assert determine_report_content(hgb_small).notable_in_range_shifts == ()

    # Favorable ALT 48 -> 12 vs 7–55 (high-only moving down) -> collapsed.
    alt_down = {
        "resultCount": 1,
        "results": [
            _obs(
                "ALT", "1742-6", "12", "U/L", "normal", "Liver Function",
                range_text="7–55", previous={"value": "48", "date": "1 Jan 2025"},
            ),
        ],
    }
    assert determine_report_content(alt_down).notable_in_range_shifts == ()


    # >= 3 notable in-range shifts must not invent "1 more" and must pass verifier.
    three_shifts = {
        "resultCount": 4,
        "results": [
            _obs(
                "eGFR", "33914-3", "62", "mL/min/1.73m2", "normal", "Kidney Function",
                range_text="60–150", previous={"value": "115", "date": "1 Jan 2025"},
            ),
            _obs(
                "AST", "1920-8", "42", "U/L", "normal", "Liver Function",
                range_text="8–48", previous={"value": "22", "date": "1 Jan 2025"},
            ),
            _obs(
                "ALT", "1742-6", "48", "U/L", "normal", "Liver Function",
                range_text="7–55", previous={"value": "24", "date": "1 Jan 2025"},
            ),
            _obs("TSH", "3016-3", "2.1", "uIU/mL", "normal", "Thyroid Panel", range_text="0.4–4"),
        ],
    }
    three_out = generate_report_narrative(three_shifts)
    assert "and other results" in three_out
    assert "and others" in three_out
    assert "1 more" not in three_out
    assert verify_narrative("report_summary", three_shifts, three_out).ok


def test_diastolic_bp_dedup_and_abnormal_vital_thresholds() -> None:
    assert _metric_dedup_key("BP") == "bp"
    assert _metric_dedup_key("Average BP") == "bp"
    assert _metric_dedup_key("Diastolic BP") == "diastolic_bp"
    assert _metric_dedup_key("Diastolic blood pressure") == "diastolic_bp"
    assert _is_abnormal_vital(AroundContextItem(label="Average blood pressure", value="85/62 mmHg"))
    assert _is_abnormal_vital(AroundContextItem(label="Average blood pressure", value="118/55 mmHg"))
    assert _is_abnormal_vital(AroundContextItem(label="Diastolic BP", value="54 mmHg"))
    assert _is_abnormal_vital(AroundContextItem(label="Sleep duration", value="300 min"))
    assert not _is_abnormal_vital(AroundContextItem(label="Sleep duration", value="420 min"))

    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Jun 2026"},
        "changes": [],
        "betweenVisits": [
            {"metric": "Diastolic blood pressure", "average": "76", "days": 30, "unit": "mmHg"},
        ],
        "notRecordedRecently": [
            {"metric": "Diastolic BP", "lastReading": "1 Jan 2026"},
        ],
    }
    assert determine_visit_content(vis).gaps == ()


def test_today_none_period_end_date_fallback() -> None:
    assert _parse_period_end_date({"start": "1 Jan 2026", "end": "12 Apr 2026"}) == date(2026, 4, 12)
    assert _parse_period_end_date("2025-10-01 - 2026-01-12") == date(2026, 1, 12)
    assert _parse_period_end_date("1 Oct 2025 – 12 Jan 2026") == date(2026, 1, 12)
    assert _parse_period_end_date("Oct 1, 2025 — Jan 12, 2026") == date(2026, 1, 12)
    assert _parse_period_end_date("Oct 1, 2025 to Jan 12, 2026") == date(2026, 1, 12)
    assert _parse_period_end_date("2026-01-12") == date(2026, 1, 12)

    vis = {
        "period": "Oct 1, 2025 – Jan 12, 2026",
        "changes": [],
        "unretested": [
            # Non-critical within 90 days of Jan 12, 2026 -> filtered out when today=None.
            _obs("LDL Cholesterol", "13457-7", "140", "mg/dL", "high", "Lipid Profile", obs_date="15 Nov 2025"),
            # Non-critical > 90 days before Jan 12, 2026 -> kept.
            _obs("TSH", "3016-3", "6.2", "uIU/mL", "high", "Thyroid Panel", obs_date="1 Oct 2025"),
            # Critical within 90 days -> ALWAYS kept.
            _obs("Potassium", "2823-3", "6.5", "mmol/L", "high", "Kidney Function", obs_date="5 Jan 2026"),
        ],
    }
    plan = determine_visit_content(vis)
    assert [u.name for u in plan.unretested] == ["TSH", "Potassium"]
