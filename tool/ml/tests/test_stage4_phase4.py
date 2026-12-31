"""Phase 4 tests: Stage 4 localization boundary, clinical fidelity, and plain-English polish."""

from __future__ import annotations

import ast
from dataclasses import fields
from pathlib import Path

from narrative.nlg import generate_report_structured, generate_visit_structured
from narrative.nlg.cause_registry import CAUSE_REGISTRY, CauseSpec
from narrative.nlg.normalizer import normalize_observation
from narrative.nlg.schema import (
    AroundContextGroup,
    AroundContextItem,
    CauseId,
    ChangeDirection,
    Direction,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NonActionableReason,
    ObservationCluster,
    OverflowPlan,
    Severity,
    SummaryArea,
    SummaryAreaKey,
    TrendPoint,
)
from narrative.nlg.strings import ENGLISH_STRINGS, format_range_lay, in_sentence_metric_name
from narrative.verifier import _check_safety, verify_narrative


def _obs(
    name: str,
    code: str,
    value: str,
    unit: str,
    status: str,
    panel: str,
    *,
    range_text: str = "",
    previous: dict | None = None,
    change: dict | None = None,
    obs_date: str = "12 Nov 2026",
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
    if change is not None:
        item["change"] = change
    return item


def _chg(
    name: str,
    code: str,
    prev_val: str,
    curr_val: str,
    unit: str,
    curr_status: str,
    panel: str,
    *,
    range_text: str = "",
    prev_status: str = "normal",
    direction: str | None = None,
) -> dict:
    d: dict = {
        "test": name,
        "canonicalCode": code,
        "panel": panel,
        "previous": {"value": prev_val, "unit": unit, "date": "1 Jan 2026", "status": prev_status},
        "latest": {"value": curr_val, "unit": unit, "date": "12 Nov 2026", "status": curr_status},
        "status": curr_status,
    }
    if range_text:
        d["range"] = range_text
        d["latest"]["range"] = range_text
    if direction:
        d["change"] = {"direction": direction}
    return d


def test_localization_boundary_and_dead_symbol_cleanup() -> None:
    area_field_names = {f.name for f in fields(SummaryArea)}
    assert area_field_names == {"cause_id", "key", "analyte_names", "is_other_prefix"}
    assert "label" not in area_field_names
    assert "number" not in area_field_names

    spec_field_names = {f.name for f in fields(CauseSpec)}
    assert spec_field_names == {"cause_id", "priority"}
    assert set(CAUSE_REGISTRY.keys()) == set(CauseId)
    for cid in CauseId:
        assert SummaryAreaKey(cid.value) in SummaryAreaKey

    assert not hasattr(ENGLISH_STRINGS, "visit_merged_overflow_question")

    pkg_dir = Path(__file__).resolve().parents[1] / "narrative" / "nlg"
    realizer_src = (pkg_dir / "realizer.py").read_text(encoding="utf-8")
    assert "_trim_extra_question" not in realizer_src
    assert "on track?" not in realizer_src
    assert "Also critically flagged" not in realizer_src
    assert "Also urgently review" not in realizer_src
    assert "urine blood" not in realizer_src

    micro_src = (pkg_dir / "microplanner.py").read_text(encoding="utf-8")
    assert "_PLURAL_METRIC_TOKENS" not in micro_src
    assert "_in_sentence_label" not in micro_src
    assert "_metric_number_for_label" not in micro_src

    for fname in ("realizer.py", "strings.py"):
        tree = ast.parse((pkg_dir / fname).read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.ImportFrom) and node.module == "typing":
                assert all(alias.name != "Any" for alias in node.names), fname


def test_inclusive_vs_strict_range_bounds() -> None:
    assert format_range_lay("<= 149 mg/dL") == "normal 149 or below"
    assert format_range_lay("≤ 149 mg/dL") == "normal 149 or below"
    assert format_range_lay("< 149 mg/dL") == "normal under 149"
    assert format_range_lay(">= 60 mL/min/1.73m2") == "normal 60 or above"
    assert format_range_lay("≥ 60 mL/min/1.73m2") == "normal 60 or above"
    assert format_range_lay("> 60 mL/min/1.73m2") == "normal over 60"
    assert format_range_lay("70–99 mg/dL") == "normal 70–99"
    assert format_range_lay("<5.7%") == "normal under 5.7%"
    assert format_range_lay("<=5.7%") == "normal 5.7% or below"
    assert format_range_lay(">=60%") == "normal 60% or above"
    assert format_range_lay("4.0–5.6%") == "normal 4.0–5.6%"


def test_non_actionable_reason_dispatch_and_low_creatinine_safety() -> None:
    low_cr = normalize_observation(
        _obs("Creatinine", "2160-0", "0.44", "mg/dL", "low", "Kidney Function", range_text="0.6–1.3")
    )
    assert low_cr.non_actionable_reason == NonActionableReason.LOW_CREATININE
    note = ENGLISH_STRINGS.report_non_actionable_bullet(low_cr)
    assert "0.44 mg/dL" in note
    assert "muscle mass" in note
    assert not _check_safety(note)
    for forbidden in ("caused by", "due to", "reassuring", "usually harmless", "not concerning", "no cause for concern"):
        assert forbidden not in note.lower()

    high_hdl = normalize_observation(
        _obs("HDL Cholesterol", "2085-9", "85", "mg/dL", "high", "Lipid Profile", range_text="40–60")
    )
    assert high_hdl.non_actionable_reason == NonActionableReason.PROTECTIVE_HIGH_HDL
    assert "favorable" in ENGLISH_STRINGS.report_non_actionable_bullet(high_hdl).lower()


def test_report_summary_precedence_keeps_improved_to_normal_visible() -> None:
    # non_actionable + improved_to_normal
    rep_na_imp = {
        "report": "Follow-up",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("Creatinine", "2160-0", "0.44", "mg/dL", "low", "Kidney Function", range_text="0.6–1.3"),
            _obs(
                "LDL Cholesterol",
                "13457-7",
                "85",
                "mg/dL",
                "normal",
                "Lipid Profile",
                range_text="<99",
                previous={"value": "130", "unit": "mg/dL", "date": "1 Jan 2026", "status": "high"},
                change={"direction": "down"},
            ),
        ],
    }
    out_na = generate_report_structured(rep_na_imp)
    assert "non-urgent" in out_na.summary.lower()
    assert "returned to normal" in out_na.summary.lower()
    assert verify_narrative("report_summary", rep_na_imp, out_na.to_wire_text()).ok

    # unknown + improved_to_normal
    rep_unk_imp = {
        "report": "Follow-up",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("Vitamin D", "1989-3", "32", "ng/mL", "unknown", "Other Results"),
            _obs(
                "ALT",
                "1742-6",
                "25",
                "U/L",
                "normal",
                "Liver Function",
                range_text="7–55",
                previous={"value": "70", "unit": "U/L", "date": "1 Jan 2026", "status": "high"},
                change={"direction": "down"},
            ),
        ],
    }
    out_unk = generate_report_structured(rep_unk_imp)
    assert "lacked a range" in out_unk.summary.lower()
    assert "returned to normal" in out_unk.summary.lower()
    assert verify_narrative("report_summary", rep_unk_imp, out_unk.to_wire_text()).ok


def test_qualitative_urine_and_critical_unretested_phrasing() -> None:
    # Single urine protein positive
    rep_prot = {
        "report": "Urinalysis",
        "date": "11 May 2025",
        "resultCount": 1,
        "results": [
            _obs("Urine Protein", "5804-0", "Positive", "", "abnormal", "Urine Analysis", previous={"value": "Negative", "date": "1 Jan 2025"}),
        ],
    }
    out_p = generate_report_structured(rep_prot)
    assert out_p.highlights[0] == "Protein tested positive in urine (previously negative)."
    assert "prev " not in out_p.to_wire_text()

    # Multi-item qualitative urine cluster
    rep_multi_u = {
        "report": "Urinalysis",
        "date": "11 May 2025",
        "resultCount": 2,
        "results": [
            _obs("Urine Ketones", "5797-6", "Trace", "", "abnormal", "Urine Analysis", previous={"value": "Negative", "date": "1 Jan 2025"}),
            _obs("Urine Protein", "5804-0", "Positive", "", "abnormal", "Urine Analysis", previous={"value": "Negative", "date": "1 Jan 2025"}),
        ],
    }
    out_mu = generate_report_structured(rep_multi_u)
    assert out_mu.highlights[0] == "Urine tests detected trace ketones and tested positive for protein (both previously negative)."
    assert "flagged abnormal" not in out_mu.to_wire_text()
    assert verify_narrative("report_summary", rep_multi_u, out_mu.to_wire_text()).ok

    # Urine Nitrite quantity values keep plural noun/verb agreement ("nitrites were")
    nitrite_trace = normalize_observation(
        _obs("Urine Nitrite", "5802-4", "Trace", "", "abnormal", "Urine Analysis", previous={"value": "Negative", "date": "1 Jan 2025"})
    )
    assert ENGLISH_STRINGS.report_single_observation(nitrite_trace, None, compact=False) == (
        "Trace nitrites were detected in urine (previously negative)."
    )
    nitrite_visit_q = ENGLISH_STRINGS.visit_single_shift_question(nitrite_trace, frame_index=0, compact=False)
    assert "Trace nitrites were detected in my urine" in nitrite_visit_q

    # Qualitative critical unretested must NOT say "critically flagged positive"
    crit_q = normalize_observation(
        _obs("Urine Protein", "5804-0", "Positive", "", "critical", "Urine Analysis", obs_date="1 Oct 2025")
    )
    text = ENGLISH_STRINGS.visit_single_unretested_question(crit_q, frame_index=0, compact=False)
    assert "critically flagged positive" not in text.lower()
    assert "tested positive and was flagged critical" in text.lower()


def test_trends_opposite_directions_verbs_and_safe_hba1c_question() -> None:
    single = ENGLISH_STRINGS.visit_trends_question(
        [
            InRangeTrend(
                test="Fasting Glucose",
                direction="down",
                unit="mg/dL",
                points=(TrendPoint("93.2", "mg/dL"), TrendPoint("77.2", "mg/dL")),
            )
        ]
    )
    assert "trended down from 93.2 to 77.2 mg/dL while still in range" in single
    assert "  " not in single
    assert len(single.split()) <= 26

    single_odd = ENGLISH_STRINGS.visit_trends_question(
        [
            InRangeTrend(
                test="Fasting Glucose",
                direction="down",
                unit="mg/dL",
                points=(TrendPoint("93.2", "mg/dL"), TrendPoint("77.2", "mg/dL")),
            )
        ],
        frame_index=1,
    )
    assert single_odd == (
        "Could we talk about my fasting glucose, which trended down from 93.2 to 77.2 mg/dL while still in range?"
    )
    single_odd_compact = ENGLISH_STRINGS.visit_trends_question(
        [InRangeTrend(test="Fasting Glucose", direction="down")],
        frame_index=1,
        compact=True,
    )
    assert single_odd_compact == "Could we talk about my fasting glucose, which trended down while still in range?"
    assert "  " not in single_odd_compact

    long_opposite_compact = ENGLISH_STRINGS.visit_trends_question(
        [
            InRangeTrend(
                test="Mean Corpuscular Hemoglobin Concentration",
                direction="down",
                unit="g/dL",
                points=(TrendPoint("35.2", "g/dL"), TrendPoint("32.1", "g/dL")),
            ),
            InRangeTrend(
                test="White Blood Cell Count",
                direction="up",
                unit="10*3/uL",
                points=(TrendPoint("4.8", "10*3/uL"), TrendPoint("9.9", "10*3/uL")),
            ),
        ],
        compact=True,
    )
    assert "dropped" in long_opposite_compact and "rose" in long_opposite_compact
    assert len(long_opposite_compact.split()) <= 28
    assert long_opposite_compact.endswith("?")

    opposite = ENGLISH_STRINGS.visit_trends_question(
        [
            InRangeTrend(
                test="Fasting Glucose",
                direction="down",
                unit="mg/dL",
                points=(TrendPoint("93.2", "mg/dL"), TrendPoint("77.2", "mg/dL")),
            ),
            InRangeTrend(
                test="HDL Cholesterol",
                direction="up",
                unit="mg/dL",
                points=(TrendPoint("52", "mg/dL"), TrendPoint("85", "mg/dL")),
            ),
        ]
    )
    assert ("dropped" in opposite or "moved down" in opposite)
    assert ("rose" in opposite or "moved up" in opposite)
    assert len(opposite.split()) <= 26
    assert opposite.endswith("?")

    hba1c = Hba1cDiscordance(
        hba1c_percent="7.2",
        date="12 Nov 2026",
        estimated_average_glucose="160",
        home_average_glucose="182",
        glucose_unit="mg/dL",
        home_readings_window="90 days before",
    )
    hq = ENGLISH_STRINGS.visit_hba1c_question(hba1c, compact=False)
    assert "est. avg" not in hq
    assert " vs " not in hq
    assert "on track?" not in hq
    assert len(hq.split()) <= 26
    hq_compact = ENGLISH_STRINGS.visit_hba1c_question(hba1c, compact=True)
    assert "on track?" not in hq_compact
    assert "why might" in hq_compact.lower()


def test_lay_polish_casing_verbs_around_and_urine_overflow() -> None:
    assert in_sentence_metric_name("Free T4") == "Free T4"
    assert in_sentence_metric_name("Free T3") == "Free T3"

    # Expanded around context labels (no BP / RHR / prior 7d)
    around = ENGLISH_STRINGS.report_around_groups(
        [
            AroundContextGroup(
                window="7 days before",
                items=(AroundContextItem(label="Average sleep", value="7.3 hrs", window="7 days before"),),
            ),
            AroundContextGroup(
                window="30 days before",
                items=(
                    AroundContextItem(label="Average blood pressure", value="110/83 mmHg", window="30 days before"),
                    AroundContextItem(label="Resting heart rate", value="58 bpm", window="30 days before"),
                ),
            ),
        ]
    )
    assert "prior 7 days" in around
    assert "prior 30 days" in around
    assert "blood pressure 110/83 mmHg" in around
    assert "resting heart rate 58 bpm" in around
    assert "BP " not in around
    assert "RHR " not in around
    assert "7d" not in around

    # Home metric verbs: increased/decreased for sleep, exercise, steps (from typed direction)
    sleep_q = ENGLISH_STRINGS.visit_homes_question(
        [HomeMetricChange(metric="Sleep duration", previous_average="7.0", current_average="8.0", unit="hrs", direction=ChangeDirection.UP)],
        has_actionable=True,
    )
    assert "sleep increased" in sleep_q
    assert "sleep rose" not in sleep_q
    assert "worth discussing?" not in sleep_q

    ex_q = ENGLISH_STRINGS.visit_homes_question(
        [HomeMetricChange(metric="Exercise minutes", previous_average="30", current_average="15", unit="min", direction=ChangeDirection.DOWN)],
        has_actionable=True,
    )
    assert "daily exercise decreased" in ex_q
    assert "exercise dropped" not in ex_q

    steps_q = ENGLISH_STRINGS.visit_homes_question(
        [HomeMetricChange(metric="Daily steps", previous_average="8299", current_average="6675", unit="steps", direction=ChangeDirection.DOWN)],
        has_actionable=True,
    )
    assert "daily steps decreased" in steps_q

    # Weight uses gained/lost instead of rose/dropped.
    weight_q = ENGLISH_STRINGS.visit_homes_question(
        [HomeMetricChange(metric="Weight", previous_average="70", current_average="76", unit="kg", direction=ChangeDirection.UP)],
        has_actionable=True,
    )
    assert "I gained weight" in weight_q and "weight rose" not in weight_q

    # format_range_lay preserves % when unit is "%".
    assert format_range_lay("4–5.6", unit="%") == "normal 4–5.6%"

    # Multi-shift high/low uses rose above range / dropped below range + keeps "my" after while
    cluster_lipids = ObservationCluster(
        severity=Severity.OUTSIDE,
        cause_id=CauseId.LIPID_METABOLISM,
        high_bucket=(
            normalize_observation(_obs("LDL Cholesterol", "13457-7", "131", "mg/dL", "high", "Lipid Profile", previous={"value": "36", "date": "1 Jan 2026"}, change={"direction": "up"})),
            normalize_observation(_obs("Total Cholesterol", "2093-3", "217", "mg/dL", "high", "Lipid Profile", previous={"value": "143", "date": "1 Jan 2026"}, change={"direction": "up"})),
        ),
    )
    q_lip = ENGLISH_STRINGS.visit_multi_shift_question(cluster_lipids, frame_index=0, compact=False)
    assert "rose above range" in q_lip
    assert "moved high" not in q_lip

    cluster_opp = ObservationCluster(
        severity=Severity.OUTSIDE,
        cause_id=CauseId.HEMATOLOGIC_CELLS,
        high_bucket=(
            normalize_observation(_obs("Hemoglobin", "718-7", "19.7", "g/dL", "high", "Complete Blood Count", previous={"value": "14", "date": "1 Jan 2026"}, change={"direction": "up"})),
        ),
        low_bucket=(
            normalize_observation(_obs("Platelet Count", "777-3", "56", "10*3/uL", "low", "Complete Blood Count", previous={"value": "200", "date": "1 Jan 2026"}, change={"direction": "down"})),
        ),
    )
    q_opp = ENGLISH_STRINGS.visit_multi_shift_question(cluster_opp, frame_index=0, compact=False)
    assert "while my platelet count fell" in q_opp

    # Urine overflow phrasing (no "my urine blood")
    ov = OverflowPlan(
        severity=Severity.OUTSIDE,
        shift_observations=(
            normalize_observation(_obs("Total Bilirubin", "1975-2", "1.39", "mg/dL", "high", "Liver Function")),
            normalize_observation(_obs("Urine Blood", "5794-3", "Small", "", "abnormal", "Urine Analysis")),
        ),
    )
    ov_q = ENGLISH_STRINGS.visit_overflow_question(ov)
    assert "my urine blood" not in ov_q.lower()
    assert "blood in my urine" in ov_q.lower()

    # Standardized topic frame colon style (no "For liver function," / "In thyroid function,")
    rep_liver = {
        "report": "CMP",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("ALT", "1742-6", "61", "U/L", "high", "Liver Function", range_text="7–55"),
            _obs("Total Bilirubin", "1975-2", "1.55", "mg/dL", "high", "Liver Function", range_text="0.1–1.2"),
        ],
    }
    out_l = generate_report_structured(rep_liver)
    assert out_l.highlights[0].startswith("Liver tests:")
    assert not out_l.highlights[0].startswith("For liver function,")

    # Visit question diversity across 3 shifts (no repeated "My ..." on all 3)
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("Hemoglobin", "718-7", "14.5", "18", "g/dL", "high", "Complete Blood Count", range_text="12–17.5", direction="up"),
            _chg("Hemoglobin A1c", "4548-4", "4.28", "6.25", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6", direction="up"),
            _chg("Free T4", "3024-7", "1.15", "2.13", "ng/dL", "high", "Thyroid Panel", range_text="0.8–1.8", direction="up"),
        ],
    }
    out_v = generate_visit_structured(vis)
    openings = [q.text.split()[0] for q in out_v.questions]
    assert len(set(openings)) >= 2
    assert any("Free T4" in q.text for q in out_v.questions)
    assert verify_narrative("visit_prep", vis, out_v.to_wire_text()).ok
