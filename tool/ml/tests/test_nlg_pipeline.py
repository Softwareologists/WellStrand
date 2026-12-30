"""Comprehensive tests for the Dart-portable Reiter & Dale NLG micro-realizer."""

from __future__ import annotations

import ast
from datetime import date
from pathlib import Path

from narrative.clinical_rules import classify_result_triage, classify_result_triage_detail
from narrative.nlg import generate_narrative, generate_report_narrative, generate_visit_narrative
from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MEDLINEPLUS_PAGE_CAUSE_MAP,
    METRIC_GLOSS_BY_CODE,
    METRIC_GLOSS_BY_NAME,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.microplanner import (
    cluster_by_severity_and_cause,
    plan_report_clusters,
    plan_visit_clusters,
)
from narrative.nlg.normalizer import (
    determine_report_content,
    determine_visit_content,
    normalize_observation,
)
from narrative.nlg.schema import CauseId, Direction, Severity
from narrative.nlg.strings import format_range_lay, format_value_unit, humanize_unit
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


def test_zero_pyrealb_imports_in_nlg_package() -> None:
    pkg_dir = Path(__file__).resolve().parents[1] / "narrative" / "nlg"
    for py_file in pkg_dir.glob("*.py"):
        tree = ast.parse(py_file.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                assert all(alias.name != "pyrealb" for alias in node.names), py_file
            elif isinstance(node, ast.ImportFrom):
                assert node.module != "pyrealb", py_file


def test_h1_no_substring_hypoglycemia_or_non_hdl_erasure() -> None:
    # "ast" in "fasting glucose" must NEVER drop hypoglycemia!
    fg_low = _obs("Fasting Glucose", "2345-7", "57.4", "mg/dL", "low", "Blood Sugar & Metabolic", range_text="70–99")
    assert classify_result_triage(fg_low) == "actionable"
    assert normalize_observation(fg_low).severity == Severity.OUTSIDE

    fg_no_code = _obs("Fasting Glucose", "", "59.0", "mg/dL", "low", "Blood Sugar & Metabolic", range_text="70–99")
    assert classify_result_triage(fg_no_code) == "actionable"

    # SI critical hypoglycemia (2.1 mmol/L ~ 38 mg/dL)
    fg_si_crit = _obs("Fasting Glucose", "2345-7", "2.1", "mmol/L", "low", "Blood Sugar & Metabolic", range_text="3.9–5.5")
    tier, side = classify_result_triage_detail(fg_si_crit)
    assert tier == "critical" and side == "low"

    # "hdl" in "non-hdl cholesterol" must NEVER drop high Non-HDL!
    non_hdl = _obs("Non-HDL Cholesterol", "", "185", "mg/dL", "high", "Lipid Profile", range_text="<130")
    assert classify_result_triage(non_hdl) == "actionable"

    # Genuine report with ONLY low fasting glucose must NOT claim all in range
    rep = {"report": "Panel", "date": "12 Nov 2026", "resultCount": 1, "results": [fg_low]}
    out = generate_report_narrative(rep)
    assert "within range" not in out.lower()
    assert "fasting glucose" in out.lower()
    assert verify_narrative("report_summary", rep, out).ok, out


def test_h2_critical_polarity_and_unit_guards() -> None:
    # Numeric Creatinine 5.8 mg/dL with status="abnormal" -> critically HIGH (never low!)
    creat_crit = _obs("Creatinine", "2160-0", "5.8", "mg/dL", "abnormal", "Kidney Function", range_text="0.6–1.3")
    tier, side = classify_result_triage_detail(creat_crit)
    assert tier == "critical" and side == "high"
    out = generate_report_narrative({"report": "Renal", "date": "12 Nov 2026", "resultCount": 1, "results": [creat_crit]})
    assert "critically high" in out
    assert "critically low" not in out

    # Normal Platelets & WBC in /uL must NOT trigger false-positive criticals
    plt_norm = _obs("Platelet Count", "777-3", "250000", "/uL", "normal", "Complete Blood Count", range_text="150000–400000")
    wbc_norm = _obs("White Blood Cell Count", "6690-2", "4500", "/uL", "normal", "Complete Blood Count", range_text="4000–11000")
    assert classify_result_triage(plt_norm) == "normal"
    assert classify_result_triage(wbc_norm) == "normal"

    # SI genuine criticals & extreme HDL must trigger
    assert classify_result_triage_detail(_obs("Creatinine", "2160-0", "500", "umol/L", "high", "Kidney Function")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Hemoglobin", "718-7", "65", "g/L", "low", "Complete Blood Count")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Total Bilirubin", "1975-2", "250", "umol/L", "high", "Liver Function")) == ("critical", "high")
    assert classify_result_triage(_obs("HDL Cholesterol", "2085-9", "3.0", "mmol/L", "high", "Lipid Profile")) == "actionable"


def test_h3_no_first_person_am_leak_in_visit_prep() -> None:
    facts = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "Creatinine",
                "canonicalCode": "2160-0",
                "panel": "Kidney Function",
                "previous": {"value": "1.9", "unit": "mg/dL", "date": "1 Jan 2026", "status": "high"},
                "latest": {"value": "1.7", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "down", "amount": "0.2"},
            },
            {
                "test": "Hemoglobin",
                "canonicalCode": "718-7",
                "panel": "Complete Blood Count",
                "previous": {"value": "10.2", "unit": "g/dL", "date": "1 Jan 2026", "status": "low"},
                "latest": {"value": "10.8", "unit": "g/dL", "date": "12 Nov 2026", "status": "low"},
                "status": "low",
                "change": {"direction": "up", "amount": "0.6"},
            },
        ],
    }
    out = generate_visit_narrative(facts)
    assert " am " not in out
    assert "is above range at 1.7 mg/dL" in out or "being above range at 1.7 mg/dL" in out
    assert "is below range at 10.8 g/dL" in out or "being below range at 10.8 g/dL" in out


def test_h4_no_medlineplus_prose_hijacking_and_other_singletons() -> None:
    idx = load_medlineplus_index()
    # None of these non-renal/non-hepatic/non-urinary LOINCs may be hijacked!
    for code, name in [
        ("10839-9", "Troponin I"),
        ("1989-3", "Vitamin D"),
        ("11268-0", "Strep A"),
        ("71773-6", "TB Screening"),
        ("1988-5", "CRP"),
        ("2857-1", "PSA"),
    ]:
        causes = resolve_candidate_causes(code, name, "Other Results", mp_index=idx)
        assert causes == (CauseId.OTHER_CLINICAL,), f"{code} ({name}) wrongly mapped to {causes}"

    # Verify curated page map contains valid CauseIds only
    assert all(isinstance(v, CauseId) for v in MEDLINEPLUS_PAGE_CAUSE_MAP.values())

    # OTHER_CLINICAL observations must stay as singletons (never merged together).
    unmapped = [
        normalize_observation(_obs("Vitamin D", "1989-3", "18", "ng/mL", "low", "Other Results")),
        normalize_observation(_obs("PSA", "2857-1", "5.5", "ng/mL", "high", "Other Results")),
        normalize_observation(_obs("Ferritin", "2276-4", "10", "ng/mL", "low", "Other Results")),
    ]
    clusters = cluster_by_severity_and_cause(unmapped, severity=Severity.OUTSIDE, mp_index=idx)
    assert len(clusters) == 3
    assert all(len(c.all_observations) == 1 for c in clusters)


def test_h5_empty_unknown_and_non_actionable_reports_no_false_reassurance() -> None:
    empty_out = generate_report_narrative({"report": "Empty", "date": "12 Nov 2026", "resultCount": 0, "results": []})
    assert "No lab results were recorded" in empty_out
    assert "All 0" not in empty_out

    unknown_out = generate_report_narrative(
        {
            "report": "No Ref",
            "date": "12 Nov 2026",
            "resultCount": 2,
            "results": [
                _obs("ALT", "1742-6", "32", "U/L", "unknown", "Liver Function"),
                _obs("AST", "1920-8", "28", "U/L", "unknown", "Liver Function"),
            ],
        }
    )
    assert "within range" not in unknown_out.lower()
    assert "Reference ranges were not listed" in unknown_out

    non_act_out = generate_report_narrative(
        {
            "report": "Lipids",
            "date": "12 Nov 2026",
            "resultCount": 2,
            "results": [
                _obs("HDL Cholesterol", "2085-9", "75", "mg/dL", "high", "Lipid Profile", range_text="40–60"),
                _obs("LDL Cholesterol", "13457-7", "85", "mg/dL", "normal", "Lipid Profile", range_text="<99"),
            ],
        }
    )
    assert "All 2 results are within range" not in non_act_out
    assert "non-urgent flag" in non_act_out.lower()
    assert "HDL cholesterol" in non_act_out
    assert "generally favorable" in non_act_out


def test_h6_three_bucket_visit_cluster_and_bilirubin_stays_hepatic() -> None:
    facts = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "Creatinine",
                "canonicalCode": "2160-0",
                "panel": "Kidney Function",
                "previous": {"value": "1.0", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "1.9", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "up", "amount": "0.9"},
            },
            {
                "test": "eGFR",
                "canonicalCode": "33914-3",
                "panel": "Kidney Function",
                "previous": {"value": "82", "unit": "mL/min/1.73m2", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "42", "unit": "mL/min/1.73m2", "date": "12 Nov 2026", "status": "low"},
                "status": "low",
                "change": {"direction": "down", "amount": "40"},
            },
            {
                "test": "Urine Protein",
                "canonicalCode": "5804-0",
                "panel": "Urine Analysis",
                "previous": {"value": "Negative", "unit": "", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "2+", "unit": "", "date": "12 Nov 2026", "status": "abnormal"},
                "status": "abnormal",
            },
        ],
    }
    out = generate_visit_narrative(facts)
    assert "creatinine" in out.lower()
    assert "egfr" in out.lower()
    assert "protein in urine" in out.lower()

    # Total Bilirubin must stay in HEPATIC_FUNCTION even alongside high Platelets/WBC/Hemoglobin.
    bili_cbc = [
        normalize_observation(_obs("Total Bilirubin", "1975-2", "1.6", "mg/dL", "high", "Liver Function")),
        normalize_observation(_obs("Platelet Count", "777-3", "490", "10*3/uL", "high", "Complete Blood Count")),
    ]
    clusters = cluster_by_severity_and_cause(bili_cbc, severity=Severity.OUTSIDE)
    assert {c.cause_id for c in clusters} == {CauseId.HEPATIC_FUNCTION, CauseId.HEMATOLOGIC_CELLS}


def test_previous_unit_mismatch_and_dart_visit_contracts() -> None:
    # Different previous vs current unit must NEVER fabricate "prev 5.2 mg/dL".
    rep = {
        "report": "Glucose",
        "date": "12 Nov 2026",
        "resultCount": 1,
        "results": [
            _obs(
                "Fasting Glucose",
                "2345-7",
                "140",
                "mg/dL",
                "high",
                "Blood Sugar & Metabolic",
                range_text="70–99",
                previous={"value": "5.2", "unit": "mmol/L", "date": "1 Jun 2026"},
            )
        ],
    }
    out = generate_report_narrative(rep)
    assert "5.2 mg/dL" not in out
    assert "from 5.2 to 140" not in out

    # Dart contract parity: exceedsMargin=False suppresses hba1c; unretested dedups against changes & enforces 90d window.
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "LDL Cholesterol",
                "canonicalCode": "13457-7",
                "panel": "Lipid Profile",
                "previous": {"value": "90", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "140", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            }
        ],
        "unretested": [
            _obs("LDL Cholesterol", "13457-7", "140", "mg/dL", "high", "Lipid Profile", obs_date="12 Nov 2026"),
            _obs("ALT", "1742-6", "72", "U/L", "high", "Liver Function", obs_date="1 Nov 2026"),
            _obs("TSH", "3016-3", "6.2", "uIU/mL", "high", "Thyroid Panel", obs_date="1 Jan 2026"),
        ],
        "hba1c": {
            "hba1cPercent": "5.6",
            "date": "12 Nov 2026",
            "estimatedAverageGlucose": "114",
            "homeAverageGlucose": "116",
            "glucoseUnit": "mg/dL",
            "exceedsMargin": False,
        },
    }
    vplan = determine_visit_content(vis, today=date(2026, 11, 15))
    assert vplan.hba1c is None
    assert [u.name for u in vplan.unretested] == ["TSH"]


def test_tier2_glosses_units_formatting_and_extra_slots() -> None:
    # Glosses are digit-free and safety-clean.
    for g in set(METRIC_GLOSS_BY_CODE.values()) | set(METRIC_GLOSS_BY_NAME.values()):
        assert not _check_safety(g), g
        assert not any(ch.isdigit() for ch in g), g

    assert humanize_unit("10*3/uL") == "K/µL"
    assert humanize_unit("uIU/mL") == "µIU/mL"
    assert humanize_unit("mL/min/1.73m2") == "mL/min/1.73m²"
    assert format_value_unit("5.92", "%") == "5.92%"
    assert format_value_unit("4691", "steps") == "4,691 steps"
    assert format_range_lay("<99") == "normal under 99"

    # Worsening abnormal distinguishes "rose further above range"; critical keeps prior value.
    rep = {
        "report": "Labs",
        "date": "12 Nov 2026",
        "resultCount": 3,
        "results": [
            _obs("Platelet Count", "777-3", "28", "10*3/uL", "low", "Complete Blood Count", range_text="150–450", previous={"value": "98", "date": "1 May 2026"}, change={"direction": "down", "amount": "70"}),
            _obs("ALT", "1742-6", "81", "U/L", "high", "Liver Function", range_text="7–55", previous={"value": "74", "date": "1 May 2026", "status": "high"}, change={"direction": "up", "amount": "7"}),
            _obs("Hemoglobin A1c", "4548-4", "5.92", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6"),
        ],
        "aroundThisTest": [{"label": "Cycle day", "value": "day 24", "window": "at draw date"}],
    }
    out = generate_report_narrative(rep)
    assert "dropped critically low from 98 to 28 K/µL" in out
    assert "cells that help blood clot" in out
    assert "rose further above range from 74 to 81 U/L" in out
    assert "5.92%" in out
    assert "5.92 %" not in out
    assert "cycle day 24" in out and "day day" not in out
    assert verify_narrative("report_summary", rep, out).ok, out

    # Both in-range trends and both home metrics fill open visit question slots.
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [],
        "inRangeTrends": [
            {
                "test": "LDL Cholesterol",
                "direction": "up",
                "unit": "mg/dL",
                "points": [{"value": "20", "date": "1 Jan 2026", "status": "normal"}, {"value": "74", "date": "1 Nov 2026", "status": "normal"}],
            },
            {
                "test": "Fasting Glucose",
                "direction": "up",
                "unit": "mg/dL",
                "points": [{"value": "75", "date": "1 Jan 2026", "status": "normal"}, {"value": "92", "date": "1 Nov 2026", "status": "normal"}],
            },
        ],
        "homeMetricChanges": [
            {"metric": "Daily steps", "unit": "steps", "previousAverage": "4691", "previousPeriod": "earlier", "currentAverage": "3641", "currentPeriod": "recent"},
            {"metric": "Weight", "unit": "kg", "previousAverage": "95.0", "previousPeriod": "earlier", "currentAverage": "102.0", "currentPeriod": "recent"},
        ],
    }
    vout = generate_visit_narrative(vis)
    q_lines = [ln for ln in vout.splitlines() if ln.startswith("- ")]
    assert len(q_lines) == 4
    assert "from 20 to 74 mg/dL" in vout
    assert "from 75 to 92 mg/dL" in vout
    assert "4,691 to 3,641 steps" in vout
    assert "95.0 to 102.0 kg" in vout


def test_end_to_end_all_synthetic_scenarios_pass_verifier() -> None:
    by_split, _ = generate_dataset(report_count=80, visit_count=70, seed=42)
    rows = by_split["train"] + by_split["val"] + by_split["test"]
    assert {r.scenario for r in rows if r.task == "report_summary"} == set(REPORT_SCENARIOS)
    assert {r.scenario for r in rows if r.task == "visit_prep"} == set(VISIT_SCENARIOS)

    failures: list[str] = []
    for row in rows:
        out = generate_narrative(row.task, row.facts)
        assert " am " not in out, f"1st-person am bug in {row.example_id}:\n{out}"
        assert " %" not in out, f"Space before % in {row.example_id}:\n{out}"
        assert "10*3/uL" not in out, f"Raw UCUM unit in {row.example_id}:\n{out}"
        assert "blood count" not in out.lower(), f"Opaque label in {row.example_id}:\n{out}"
        res = verify_narrative(row.task, row.facts, out)
        if not res.ok:
            failures.append(f"{row.example_id} ({row.task}/{row.scenario}): {res.issues}\n{out}")

    assert not failures, "\n---\n".join(failures[:5])
