"""Comprehensive regression tests for the Dart-portable Reiter & Dale NLG blueprint."""

from __future__ import annotations

import ast
from datetime import date
from pathlib import Path

from narrative.clinical_rules import classify_result_triage, classify_result_triage_detail
from narrative.nlg import (
    generate_narrative,
    generate_report_narrative,
    generate_report_structured,
    generate_visit_narrative,
    generate_visit_structured,
)
from narrative.nlg.cause_registry import (
    MEDLINEPLUS_PAGE_CAUSE_MAP,
    METRIC_LAY_PHRASE_BY_CODE,
    METRIC_LAY_PHRASE_BY_NAME,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.microplanner import cluster_by_severity_and_cause
from narrative.nlg.normalizer import determine_visit_content, normalize_observation
from narrative.nlg.schema import AroundContextGroup, AroundContextItem, CauseId, ReportNarrative, Severity, TrackingGap, VisitNarrative
from narrative.nlg.strings import ENGLISH_STRINGS, format_range_lay, format_value_unit, humanize_unit
from narrative.synth_facts import REPORT_SCENARIOS, VISIT_SCENARIOS, generate_dataset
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


def test_zero_pyrealb_imports_and_clean_reg_phrases() -> None:
    pkg_dir = Path(__file__).resolve().parents[1] / "narrative" / "nlg"
    for py_file in pkg_dir.glob("*.py"):
        tree = ast.parse(py_file.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                assert all(alias.name != "pyrealb" for alias in node.names), py_file
            elif isinstance(node, ast.ImportFrom):
                assert node.module != "pyrealb", py_file

    for phrase, _ in set(METRIC_LAY_PHRASE_BY_CODE.values()) | set(METRIC_LAY_PHRASE_BY_NAME.values()):
        assert not _check_safety(phrase), phrase
        scrubbed = phrase.replace("HbA1c", "").replace("T4", "").replace("T3", "")
        assert not any(ch.isdigit() for ch in scrubbed), phrase


def test_triage_censored_values_unitless_normals_and_alt_loincs() -> None:
    # Hypoglycemia & Non-HDL substring safety
    assert classify_result_triage(_obs("Fasting Glucose", "2345-7", "57.4", "mg/dL", "low", "Blood Sugar & Metabolic")) == "actionable"
    assert classify_result_triage(_obs("Non-HDL Cholesterol", "", "185", "mg/dL", "high", "Lipid Profile")) == "actionable"

    # Censored values must NOT fire false criticals or drop units
    egfr_gt15 = _obs("eGFR", "33914-3", ">15", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150")
    assert classify_result_triage(egfr_gt15) == "actionable"
    assert not normalize_observation(egfr_gt15).is_qualitative

    tsh_lt = _obs("TSH", "3016-3", "<0.01", "uIU/mL", "low", "Thyroid Panel", range_text="0.4–4")
    assert not normalize_observation(tsh_lt).is_qualitative
    rep_tsh = {"report": "Thyroid", "date": "12 Nov 2026", "resultCount": 1, "results": [tsh_lt]}
    tsh_out = generate_report_narrative(rep_tsh)
    assert "<0.01 µIU/mL" in tsh_out
    assert "flagged" not in tsh_out.lower()

    # Unitless readings flagged normal must NOT trigger false-positive criticals
    assert classify_result_triage(_obs("Glucose", "2339-0", "5.2", "", "normal", "Blood Sugar & Metabolic")) == "normal"
    assert classify_result_triage(_obs("Hemoglobin", "718-7", "135", "", "normal", "Complete Blood Count")) == "normal"
    assert classify_result_triage(_obs("Platelets", "777-3", "250000", "", "normal", "Complete Blood Count")) == "normal"

    # Alternate LOINCs and Hemoglobin mmol/L SI converter
    assert classify_result_triage_detail(_obs("Blood Glucose", "2339-0", "42", "mg/dL", "low", "Blood Sugar & Metabolic")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Fasting Glucose", "1558-6", "450", "mg/dL", "high", "Blood Sugar & Metabolic")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("WBC", "26464-8", "1.2", "10*3/uL", "low", "Complete Blood Count")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Hemoglobin", "718-7", "4.0", "mmol/L", "low", "Complete Blood Count")) == ("critical", "low")
    assert classify_result_triage(_obs("ALT", "1744-2", "5", "U/L", "low", "Liver Function")) == "non_actionable_side"


def test_unmapped_critical_polarity_and_partial_improvement_verbs() -> None:
    # Unmapped status="critical" WITH range infers HIGH
    ca_with_rng = _obs("Calcium", "17861-6", "14.5", "mg/dL", "critical", "Other Results", range_text="8.5–10.5")
    rep_ca = generate_report_narrative({"report": "BMP", "date": "12 Nov 2026", "resultCount": 1, "results": [ca_with_rng]})
    assert "critically high" in rep_ca and "critically low" not in rep_ca

    # Unmapped status="critical" WITHOUT threshold/range says "critically outside range" (never "low"!)
    unknown_crit = _obs("Rare Biomarker", "99999-9", "5.2", "ng/mL", "critical", "Other Results")
    rep_unk_nr = generate_report_narrative({"report": "Special", "date": "12 Nov 2026", "resultCount": 1, "results": [unknown_crit]})
    assert "critically outside range" in rep_unk_nr and "critically low" not in rep_unk_nr
    vis_unk_nr = generate_visit_narrative({"period": {"start": "1 Jan 2026", "end": "12 Nov 2026"}, "changes": [{"test": "Rare Biomarker", "canonicalCode": "99999-9", "panel": "Other Results", "previous": {"value": "0.01", "unit": "ng/mL", "date": "1 Jan 2026", "status": "normal"}, "latest": {"value": "5.2", "unit": "ng/mL", "date": "12 Nov 2026", "status": "critical"}, "status": "critical"}]})
    assert "critically outside range" in vis_unk_nr and "critically low" not in vis_unk_nr

    # Partially improved still-critical labs must NEVER say "rose critically low" or "dropped critically high"
    hgb = _obs("Hemoglobin", "718-7", "6.5", "g/dL", "low", "Complete Blood Count", range_text="12–17.5", previous={"value": "5.5", "date": "1 Nov 2026", "status": "low"}, change={"direction": "up", "amount": "1.0"})
    glc = _obs("Fasting Glucose", "2345-7", "420", "mg/dL", "high", "Blood Sugar & Metabolic", range_text="70–99", previous={"value": "500", "date": "1 Nov 2026", "status": "high"}, change={"direction": "down", "amount": "80"})
    rep_imp = generate_report_narrative({"report": "Labs", "date": "12 Nov 2026", "resultCount": 2, "results": [hgb, glc]})
    assert "rose critically low" not in rep_imp
    assert "dropped critically high" not in rep_imp
    assert "improved from 5.5 to 6.5 g/dL, though still critically low" in rep_imp
    assert "improved from 500 to 420 mg/dL, though still critically high" in rep_imp


def test_critical_unretested_bypass_and_multi_and_overflow_urgency() -> None:
    # Critical unretested <= 90 days MUST NOT be dropped when today is passed!
    vis = {
        "period": {"start": "1 Apr 2026", "end": "25 Apr 2026"},
        "changes": [],
        "unretested": [
            _obs("Potassium", "2823-3", "6.5", "mmol/L", "high", "Kidney Function", obs_date="11 Apr 2026"),
        ],
    }
    vplan = determine_visit_content(vis, today=date(2026, 4, 25))
    assert len(vplan.unretested) == 1
    out = generate_visit_narrative(vis, today=date(2026, 4, 25))
    assert "critically high" in out and "right away" in out

    # Multi-metric critical unretested preserves urgency
    vis_multi = {
        "period": {"start": "1 Jan 2025", "end": "1 May 2025"},
        "changes": [],
        "unretested": [
            _obs("Creatinine", "2160-0", "6.2", "mg/dL", "high", "Kidney Function", obs_date="10 Jan 2025"),
            _obs("eGFR", "33914-3", "11", "mL/min/1.73m2", "low", "Kidney Function", obs_date="10 Jan 2025"),
        ],
    }
    multi_out = generate_visit_narrative(vis_multi)
    assert "critically flagged" in multi_out and "right away" in multi_out

    # 6 critical clusters overflow keeps critical urgency in both report & visit
    crit_items = [
        _obs("Creatinine", "2160-0", "6.2", "mg/dL", "high", "Kidney Function"),
        _obs("WBC", "6690-2", "1.2", "10*3/uL", "low", "Complete Blood Count"),
        _obs("Fasting Glucose", "2345-7", "42", "mg/dL", "low", "Blood Sugar & Metabolic"),
        _obs("Total Bilirubin", "1975-2", "14", "mg/dL", "high", "Liver Function"),
        _obs("TSH", "3016-3", "65", "uIU/mL", "high", "Thyroid Panel"),
        _obs("Troponin I", "10839-9", "5.2", "ng/mL", "critical", "Other Results"),
    ]
    rep6 = generate_report_narrative({"report": "ICU", "date": "12 Nov 2026", "resultCount": 6, "results": crit_items})
    assert "Also critically flagged" in rep6

    vis6 = generate_visit_narrative(
        {
            "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
            "changes": [
                {
                    "test": it["test"],
                    "canonicalCode": it["canonicalCode"],
                    "panel": it["panel"],
                    "previous": {"value": "1", "unit": it["unit"], "date": "1 Jan 2026", "status": "normal"},
                    "latest": {"value": it["value"], "unit": it["unit"], "date": "12 Nov 2026", "status": it["status"]},
                    "status": it["status"],
                }
                for it in crit_items
            ],
        }
    )
    assert "urgently check" in vis6.lower()


def test_grammar_agreement_non_hdl_dart_formats_and_structured_outputs() -> None:
    # Dart Unicode range formats with trailing units
    assert format_range_lay("≤ 99 mg/dL") == "normal 99 or below"
    assert format_range_lay("≥ 60 mL/min/1.73m2") == "normal 60 or above"
    assert format_range_lay("70 - 99 mg/dL") == "normal 70–99"
    assert format_range_lay("70 to 99 mg/dL") == "normal 70–99"

    # Dart aroundThisTest labels & windows
    around = ENGLISH_STRINGS.report_around_groups(
        [
            AroundContextGroup(
                window="average over the 7 days before",
                items=(
                    AroundContextItem(label="Sleep duration", value="7.2 hrs", window="average over the 7 days before"),
                    AroundContextItem(label="Steps", value="8,400", window="average over the 7 days before"),
                ),
            ),
            AroundContextGroup(
                window="since the latest period start",
                items=(
                    AroundContextItem(label="Cycle day", value="day 14", window="since the latest period start"),
                ),
            ),
        ]
    )
    assert "sleep 7.2 hrs, steps 8,400 (prior 7 days)" in around
    assert "cycle day 14 (draw day)" in around
    assert "In the since" not in around

    # Single-result report never says "All 1 result"
    one_norm = generate_report_narrative({"report": "Single", "date": "12 Nov 2026", "resultCount": 1, "results": [_obs("TSH", "3016-3", "2.0", "uIU/mL", "normal", "Thyroid Panel")]})
    assert "Your result is within range." in one_norm and "All 1" not in one_norm

    # Non-HDL without code is never called "generally favorable"
    non_hdl_note = ENGLISH_STRINGS.report_non_actionable_bullet(
        normalize_observation(_obs("Non-HDL Cholesterol", "", "155", "mg/dL", "high", "Lipid Profile", range_text="<130"))
    )
    assert "favorable" not in non_hdl_note.lower()

    # Unretested Urine Nitrite uses plain qualitative phrasing + plural pronoun ("them")
    nitrite_q = ENGLISH_STRINGS.visit_single_unretested_question(
        normalize_observation(_obs("Urine Nitrite", "5802-4", "Positive", "", "abnormal", "Urine Analysis")),
        frame_index=0,
        compact=False,
    )
    assert "Nitrites in my urine tested positive — should we recheck them?" == nitrite_q

    # Plural gap metric uses "them"
    gap_q = ENGLISH_STRINGS.visit_gap_question(TrackingGap(metric="Daily steps", last_reading="15 Jan 2025"))
    assert "tracking them again?" in gap_q

    # Structured output contracts (ReportNarrative + VisitNarrative with deterministic IDs)
    rep_struct = generate_report_structured({"report": "CBC", "date": "12 Nov 2026", "resultCount": 1, "results": [_obs("WBC", "6690-2", "13.2", "10*3/uL", "high", "Complete Blood Count", range_text="4–11")]})
    assert isinstance(rep_struct, ReportNarrative)
    assert rep_struct.highlights and "immune white blood cells" in rep_struct.highlights[0].lower()

    vis_struct = generate_visit_structured(
        {
            "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
            "changes": [
                {
                    "test": "Creatinine",
                    "canonicalCode": "2160-0",
                    "panel": "Kidney Function",
                    "previous": {"value": "1.0", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                    "latest": {"value": "1.8", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                    "status": "high",
                }
            ],
            "homeMetricChanges": [
                {"metric": "Daily steps", "unit": "steps", "previousAverage": "9000", "currentAverage": "7000", "previousPeriod": "p1", "currentPeriod": "p2"}
            ],
            "betweenVisits": [
                {"metric": "Daily steps", "average": "10360", "days": 47, "unit": "steps"},
                {"metric": "Sleep duration", "average": "7.1", "days": 47, "unit": "hrs"},
            ],
        }
    )
    assert isinstance(vis_struct, VisitNarrative)
    assert vis_struct.questions[0].id.startswith("labChange:renal_filtration:2160-0")
    assert all(q.kind != "betweenVisits" for q in vis_struct.questions)
    assert "10,360" not in vis_struct.to_wire_text()


def test_medlineplus_curated_map_and_other_singletons() -> None:
    idx = load_medlineplus_index()
    for code, name in [("11268-0", "Strep A"), ("2857-1", "PSA")]:
        assert resolve_candidate_causes(code, name, "Other Results", mp_index=idx) == (CauseId.OTHER_CLINICAL,)
    assert all(isinstance(v, CauseId) for v in MEDLINEPLUS_PAGE_CAUSE_MAP.values())
    bili_cbc = [
        normalize_observation(_obs("Total Bilirubin", "1975-2", "1.6", "mg/dL", "high", "Liver Function")),
        normalize_observation(_obs("Platelet Count", "777-3", "490", "10*3/uL", "high", "Complete Blood Count")),
    ]
    assert {c.cause_id for c in cluster_by_severity_and_cause(bili_cbc, severity=Severity.OUTSIDE, mp_index=idx)} == {
        CauseId.HEPATIC_FUNCTION,
        CauseId.HEMATOLOGIC_CELLS,
    }


def test_end_to_end_all_synthetic_scenarios_pass_verifier() -> None:
    by_split, _ = generate_dataset(report_count=80, visit_count=70, seed=42)
    rows = by_split["train"] + by_split["val"] + by_split["test"]
    assert {r.scenario for r in rows if r.task == "report_summary"} == set(REPORT_SCENARIOS)
    assert {r.scenario for r in rows if r.task == "visit_prep"} == set(VISIT_SCENARIOS)

    failures: list[str] = []
    for row in rows:
        out = generate_narrative(row.task, row.facts)
        assert " am " not in out, row.example_id
        assert " %" not in out, row.example_id
        assert "10*3/uL" not in out, row.example_id
        assert "blood count" not in out.lower(), row.example_id
        assert ",," not in out, row.example_id
        assert "How should we interpret" not in out, row.example_id
        assert "Should we address" not in out, row.example_id
        assert "eAG" not in out, row.example_id
        res = verify_narrative(row.task, row.facts, out)
        if not res.ok:
            failures.append(f"{row.example_id} ({row.task}/{row.scenario}): {res.issues}\n{out}")

    assert not failures, "\n---\n".join(failures[:5])
