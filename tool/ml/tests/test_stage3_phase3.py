"""Phase 3 tests for Stage 3 microplanning, priority ordering, and slot rebalancing."""

from __future__ import annotations

from dataclasses import fields

from narrative.nlg import generate_report_structured, generate_visit_structured
from narrative.nlg.cause_registry import load_medlineplus_index
from narrative.nlg.microplanner import (
    _apply_report_budgets,
    cluster_by_severity_and_cause,
    plan_report_clusters,
    plan_visit_clusters,
)
from narrative.nlg.normalizer import (
    determine_report_content,
    determine_visit_content,
    normalize_observation,
)
from narrative.nlg.realizer import (
    realize_report_structured,
    realize_visit_structured,
)
from narrative.nlg.schema import (
    AroundContextGroup,
    CauseId,
    LengthBudget,
    OverflowPlan,
    Severity,
    SummaryArea,
    SummaryAreaKey,
    VisitExtraSlot,
    VisitExtraSlotKind,
)
from narrative.nlg.strings import ENGLISH_STRINGS
from narrative.verifier import verify_narrative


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


def test_cluster_sort_orders_by_clinical_priority_over_medlineplus_size() -> None:
    idx = load_medlineplus_index()
    obs = [
        normalize_observation(_obs("LDL Cholesterol", "13457-7", "155", "mg/dL", "high", "Lipid Profile", range_text="<99")),
        normalize_observation(_obs("Triglycerides", "2571-8", "220", "mg/dL", "high", "Lipid Profile", range_text="<149")),
        normalize_observation(_obs("eGFR", "33914-3", "35", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150")),
    ]
    clusters = cluster_by_severity_and_cause(obs, severity=Severity.OUTSIDE, mp_index=idx)
    assert [c.cause_id for c in clusters] == [CauseId.RENAL_FILTRATION, CauseId.LIPID_METABOLISM]
    assert clusters[1].medlineplus_correlated is True


def test_visit_rebalancing_reserves_hba1c_and_salient_bp_without_displacing_criticals() -> None:
    # 4 non-critical lab clusters + HbA1c discordance -> HbA1c keeps a slot, 4th lab folds into overflow.
    vis_hba1c = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("eGFR", "33914-3", "95", "32", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150", direction="down"),
            _chg("White Blood Cell Count", "6690-2", "7.5", "14", "10*3/uL", "high", "Complete Blood Count", range_text="4–11", direction="up"),
            _chg("LDL Cholesterol", "13457-7", "80", "140", "mg/dL", "high", "Lipid Profile", range_text="<99", direction="up"),
        ],
        "unretested": [
            _obs("Triglycerides", "2571-8", "210", "mg/dL", "high", "Lipid Profile", obs_date="1 Oct 2025"),
        ],
        "hba1c": {
            "hba1cPercent": "7.4",
            "date": "12 Nov 2026",
            "estimatedAverageGlucose": "166",
            "homeAverageGlucose": "194",
            "glucoseUnit": "mg/dL",
            "homeReadingsWindow": "90 days before",
        },
        "homeMetricChanges": [
            {"metric": "Sleep duration", "previousAverage": "8.0", "currentAverage": "6.8", "unit": "hrs", "previousPeriod": "p1", "currentPeriod": "p2"}
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis_hba1c))
    assert all(isinstance(s, VisitExtraSlot) for s in vp.extra_slots)
    # With >= 3 actionable labs, reserve at most 1 high-acuity non-lab slot (HBA1C, not sleep).
    assert [s.kind for s in vp.extra_slots] == [VisitExtraSlotKind.HBA1C]
    assert len(vp.merged_overflow_plans) == 1
    ov = vp.merged_overflow_plans[0]
    assert ov.severity == Severity.OUTSIDE
    assert {o.name for o in ov.shift_observations} == {"LDL Cholesterol"}
    assert {o.name for o in ov.unretested_observations} == {"Triglycerides"}
    out = realize_visit_structured(vp)
    assert len(out.questions) == 4
    # Overflow catch-all is emitted LAST, after HbA1c.
    assert out.questions[-1].kind == "mixedOverflow"
    assert "HbA1c" in out.summary
    assert verify_narrative("visit_prep", vis_hba1c, out.to_wire_text()).ok

    # Salient Stage 2 BP >= 140 preserved ahead of 4th non-critical lab (vis_00495 shape).
    vis_bp = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("AST", "1920-8", "19", "59", "U/L", "high", "Liver Function", range_text="10–40", direction="up"),
            _chg("Total Cholesterol", "2093-3", "180", "277", "mg/dL", "high", "Lipid Profile", range_text="<199", direction="up"),
            _chg("Free T4", "3024-7", "1.16", "0.53", "ng/dL", "low", "Thyroid Panel", range_text="0.8–1.8", direction="down"),
        ],
        "unretested": [
            _obs("Creatinine", "2160-0", "1.36", "mg/dL", "high", "Kidney Function", obs_date="21 Feb 2025"),
        ],
        "homeMetricChanges": [
            {"metric": "Systolic blood pressure", "previousAverage": "125", "currentAverage": "154", "unit": "mmHg", "previousPeriod": "p1", "currentPeriod": "p2"}
        ],
    }
    vp_bp = plan_visit_clusters(determine_visit_content(vis_bp))
    assert any(s.kind == VisitExtraSlotKind.HOMES and s.homes[0].metric == "Systolic blood pressure" for s in vp_bp.extra_slots)
    out_bp = realize_visit_structured(vp_bp)
    assert "154 mmHg" in out_bp.to_wire_text()
    # High-priority unretested Creatinine (RENAL_FILTRATION, prio 1) stays standalone ahead of lipids/thyroid.
    assert any(q.kind == "notRetested" and "creatinine" in q.text.lower() and "1.36 mg/dL" in q.text for q in out_bp.questions)
    assert out_bp.questions[-1].kind == "labChange"
    assert verify_narrative("visit_prep", vis_bp, out_bp.to_wire_text()).ok

    # Criticals NEVER displaced by HbA1c or salient BP (3 criticals + 1 non-critical + HbA1c -> 0 reserved non-lab).
    vis_crit = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("Potassium", "2823-3", "4.2", "6.5", "mmol/L", "high", "Kidney Function", range_text="3.5–5.1", direction="up"),
            _chg("WBC", "6690-2", "6.0", "1.2", "10*3/uL", "low", "Complete Blood Count", range_text="4–11", direction="down"),
            _chg("Fasting Glucose", "2345-7", "85", "42", "mg/dL", "low", "Blood Sugar & Metabolic", range_text="70–99", direction="down"),
            _chg("LDL Cholesterol", "13457-7", "80", "150", "mg/dL", "high", "Lipid Profile", range_text="<99", direction="up"),
        ],
        "hba1c": {
            "hba1cPercent": "7.8",
            "date": "12 Nov 2026",
            "estimatedAverageGlucose": "177",
            "homeAverageGlucose": "210",
            "glucoseUnit": "mg/dL",
            "homeReadingsWindow": "90 days before",
        },
        "homeMetricChanges": [
            {"metric": "Systolic blood pressure", "previousAverage": "125", "currentAverage": "160", "unit": "mmHg", "previousPeriod": "p1", "currentPeriod": "p2"}
        ],
    }
    vp_crit = plan_visit_clusters(determine_visit_content(vis_crit))
    assert len(vp_crit.question_clusters) == 4
    assert [c.severity for c in vp_crit.question_clusters] == [
        Severity.CRITICAL,
        Severity.CRITICAL,
        Severity.CRITICAL,
        Severity.OUTSIDE,
    ]
    assert vp_crit.extra_slots == ()
    assert verify_narrative("visit_prep", vis_crit, realize_visit_structured(vp_crit).to_wire_text()).ok


def test_unretested_unrelated_causes_not_force_merged_when_slots_free() -> None:
    # vis_00331 shape: 1 shift + 2 unrelated unretested = 3 <= 4 -> keep WBC and Creatinine separate!
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("Free T4", "3024-7", "1.37", "1.92", "ng/dL", "high", "Thyroid Panel", range_text="0.8–1.8", direction="up"),
        ],
        "unretested": [
            _obs("White Blood Cell Count", "6690-2", "12.7", "10*3/uL", "high", "Complete Blood Count", obs_date="3 Oct 2025"),
            _obs("Creatinine", "2160-0", "1.5", "mg/dL", "high", "Kidney Function", obs_date="3 Oct 2025"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    unret_clusters = [c for c in vp.question_clusters if c.source_kind == "visit_unretested"]
    assert len(unret_clusters) == 2
    assert {c.cause_id for c in unret_clusters} == {CauseId.RENAL_FILTRATION, CauseId.HEMATOLOGIC_CELLS}
    out = realize_visit_structured(vp)
    assert len(out.questions) == 3
    assert sum(1 for q in out.questions if q.kind == "notRetested") == 2


def test_same_cause_distinct_unretested_analyte_stays_in_summary() -> None:
    # vis_00418 shape: shifted Fasting Glucose + unretested HbA1c both in GLYCEMIC_CONTROL.
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("Fasting Glucose", "2345-7", "86.9", "103.8", "mg/dL", "high", "Blood Sugar & Metabolic", range_text="70–99", direction="up"),
        ],
        "unretested": [
            _obs("Hemoglobin A1c", "4548-4", "6.07", "%", "high", "Blood Sugar & Metabolic", obs_date="27 Mar 2026"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    assert any(a.key == SummaryAreaKey.GLYCEMIC_CONTROL for a in vp.shift_areas)
    assert any(a.key == SummaryAreaKey.HBA1C for a in vp.unretested_areas)
    out = realize_visit_structured(vp)
    assert "HbA1c" in out.summary
    assert verify_narrative("visit_prep", vis, out.to_wire_text()).ok


def test_overflow_isolates_critical_vs_outside_and_preserves_compact_values() -> None:
    # Report with 5 critical clusters + 1 outside cluster -> 2 separate OverflowPlans (CRITICAL vs OUTSIDE).
    rep = {
        "report": "ICU",
        "date": "12 Nov 2026",
        "resultCount": 6,
        "results": [
            _obs("Troponin I", "10839-9", "5.2", "ng/mL", "critical", "Other Results"),
            _obs("Creatinine", "2160-0", "6.2", "mg/dL", "high", "Kidney Function"),
            _obs("WBC", "6690-2", "1.2", "10*3/uL", "low", "Complete Blood Count"),
            _obs("Fasting Glucose", "2345-7", "42", "mg/dL", "low", "Blood Sugar & Metabolic"),
            _obs("Total Bilirubin", "1975-2", "14", "mg/dL", "high", "Liver Function"),
            _obs("TSH", "3016-3", "5.5", "uIU/mL", "high", "Thyroid Panel"),
        ],
    }
    rp = plan_report_clusters(determine_report_content(rep))
    assert [p.severity for p in rp.overflow_plans] == [Severity.CRITICAL, Severity.OUTSIDE]
    assert all(isinstance(p, OverflowPlan) for p in rp.overflow_plans)
    out_r = realize_report_structured(rp)
    assert len(out_r.highlights) == 5
    assert "Also critically flagged:" in out_r.to_wire_text()
    assert "Also outside range:" in out_r.to_wire_text()
    assert verify_narrative("report_summary", rep, out_r.to_wire_text()).ok

    # Visit with 5 critical clusters + 1 outside shift + 1 outside unretested -> isolated CRITICAL & OUTSIDE overflows.
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("Troponin I", "10839-9", "0.01", "5.2", "ng/mL", "critical", "Other Results", direction="up"),
            _chg("Creatinine", "2160-0", "1.0", "6.2", "mg/dL", "high", "Kidney Function", direction="up"),
            _chg("WBC", "6690-2", "6.0", "1.2", "10*3/uL", "low", "Complete Blood Count", direction="down"),
            _chg("Fasting Glucose", "2345-7", "85", "42", "mg/dL", "low", "Blood Sugar & Metabolic", direction="down"),
            _chg("Total Bilirubin", "1975-2", "0.5", "14", "mg/dL", "high", "Liver Function", direction="up"),
            _chg("TSH", "3016-3", "2.0", "5.5", "uIU/mL", "high", "Thyroid Panel", direction="up"),
        ],
        "unretested": [
            _obs("LDL Cholesterol", "13457-7", "160", "mg/dL", "high", "Lipid Profile", obs_date="1 Jan 2025"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    assert [p.severity for p in vp.merged_overflow_plans] == [Severity.CRITICAL, Severity.OUTSIDE]
    out_ov = vp.merged_overflow_plans[1]
    assert [o.name for o in out_ov.shift_observations] == ["TSH"]
    assert [o.name for o in out_ov.unretested_observations] == ["LDL Cholesterol"]
    out_v = realize_visit_structured(vp)
    mixed_q = next(q for q in out_v.questions if q.kind == "mixedOverflow")
    assert "high TSH (5.5 µIU/mL)" in mixed_q.text
    assert "earlier high LDL cholesterol (160 mg/dL)" in mixed_q.text
    assert verify_narrative("visit_prep", vis, out_v.to_wire_text()).ok


def test_word_budget_keeps_visit_cluster_values_and_report_lay_glosses() -> None:
    # vis_00574 shape: 3-item liver cluster stays STANDARD with values rendered.
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("AST", "1920-8", "25", "62", "U/L", "high", "Liver Function", range_text="10–40", direction="up"),
            _chg("ALT", "1742-6", "30", "76", "U/L", "high", "Liver Function", range_text="7–55", direction="up"),
            _chg("Total Bilirubin", "1975-2", "0.5", "1.32", "mg/dL", "high", "Liver Function", range_text="0.1–1.2", direction="up"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    assert vp.question_clusters[0].include_values is True
    assert vp.question_clusters[0].budget == LengthBudget.STANDARD
    out_v = realize_visit_structured(vp)
    assert "76 U/L" in out_v.questions[0].text and "62 U/L" in out_v.questions[0].text
    assert verify_narrative("visit_prep", vis, out_v.to_wire_text()).ok

    # Busy report compaction omits reference ranges FIRST while keeping layperson glosses.
    obs = [
        normalize_observation(_obs("eGFR", "33914-3", "35", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150", previous={"value": "90", "date": "1 Jan 2026"})),
        normalize_observation(_obs("Hemoglobin", "718-7", "10.2", "g/dL", "low", "Complete Blood Count", range_text="12–17.5", previous={"value": "13.5", "date": "1 Jan 2026"})),
        normalize_observation(_obs("ALT", "1742-6", "75", "U/L", "high", "Liver Function", range_text="7–55", previous={"value": "30", "date": "1 Jan 2026"})),
        normalize_observation(_obs("TSH", "3016-3", "6.2", "uIU/mL", "high", "Thyroid Panel", range_text="0.4–4", previous={"value": "2.1", "date": "1 Jan 2026"})),
    ]
    clusters = cluster_by_severity_and_cause(obs, severity=Severity.OUTSIDE)
    budgeted = _apply_report_budgets(clusters, extra_bullet_words=48)
    assert any(not c.include_reference_range and c.include_lay_gloss for c in budgeted)


def test_opposite_direction_splitting_and_inverse_pair_grouping() -> None:
    # rep_00619 shape: high Hgb + low WBC splits when budget permits.
    rep_split = {
        "report": "Annual",
        "date": "8 Aug 2026",
        "resultCount": 5,
        "results": [
            _obs("White Blood Cell Count", "6690-2", "2.4", "10*3/uL", "low", "Complete Blood Count", range_text="4–11"),
            _obs("Hemoglobin", "718-7", "18.3", "g/dL", "high", "Complete Blood Count", range_text="12–17.5"),
            _obs("Fasting Glucose", "2345-7", "61.6", "mg/dL", "low", "Blood Sugar & Metabolic", range_text="70–99"),
            _obs("Total Cholesterol", "2093-3", "236", "mg/dL", "high", "Lipid Profile", range_text="<199"),
            _obs("TSH", "3016-3", "4.41", "uIU/mL", "high", "Thyroid Panel", range_text="0.4–4"),
        ],
    }
    rp = plan_report_clusters(determine_report_content(rep_split))
    cbc = [c for c in rp.clusters if c.cause_id == CauseId.HEMATOLOGIC_CELLS]
    assert len(cbc) == 2
    assert len(rp.clusters) == 5

    # Discordant high HbA1c + low Fasting Glucose splits when slots permit.
    rep_glyc = {
        "report": "Metabolic",
        "date": "8 Aug 2026",
        "resultCount": 2,
        "results": [
            _obs("Hemoglobin A1c", "4548-4", "7.1", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6"),
            _obs("Fasting Glucose", "2345-7", "58", "mg/dL", "low", "Blood Sugar & Metabolic", range_text="70–99"),
        ],
    }
    rp_g = plan_report_clusters(determine_report_content(rep_glyc))
    assert len(rp_g.clusters) == 2

    # True inverse pairs stay grouped!
    rep_inv = {
        "report": "Inverse",
        "date": "8 Aug 2026",
        "resultCount": 6,
        "results": [
            _obs("Creatinine", "2160-0", "2.1", "mg/dL", "high", "Kidney Function", range_text="0.6–1.3"),
            _obs("eGFR", "33914-3", "38", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150"),
            _obs("LDL Cholesterol", "13457-7", "160", "mg/dL", "high", "Lipid Profile", range_text="<99"),
            _obs("HDL Cholesterol", "2085-9", "32", "mg/dL", "low", "Lipid Profile", range_text="40–100"),
            _obs("TSH", "3016-3", "7.2", "uIU/mL", "high", "Thyroid Panel", range_text="0.4–4"),
            _obs("Free T4", "3024-7", "0.55", "ng/dL", "low", "Thyroid Panel", range_text="0.8–1.8"),
        ],
    }
    rp_i = plan_report_clusters(determine_report_content(rep_inv))
    assert len(rp_i.clusters) == 3
    assert all(len(c.all_observations) == 2 for c in rp_i.clusters)


def test_around_groups_summary_capping_and_schema_cleanup() -> None:
    # SummaryArea.has_conjunction is removed.
    assert all(f.name != "has_conjunction" for f in fields(SummaryArea))

    # Multi-cluster non-critical report shows window-grouped AroundContextGroup.
    rep = {
        "report": "Checkup",
        "date": "26 Aug 2026",
        "resultCount": 3,
        "results": [
            _obs("Total Bilirubin", "1975-2", "1.3", "mg/dL", "high", "Liver Function", range_text="0.1–1.2"),
            _obs("LDL Cholesterol", "13457-7", "113", "mg/dL", "high", "Lipid Profile", range_text="<99"),
            _obs("Free T4", "3024-7", "0.59", "ng/dL", "low", "Thyroid Panel", range_text="0.8–1.8"),
        ],
        "aroundThisTest": [
            {"label": "Average daily steps", "value": "2,400", "window": "7 days before"},
            {"label": "Average sleep", "value": "5.4 hrs", "window": "7 days before"},
            {"label": "Average blood pressure", "value": "148/92 mmHg", "window": "nearest reading within 30 days"},
        ],
    }
    rp = plan_report_clusters(determine_report_content(rep))
    assert len(rp.around_groups) == 2
    assert all(isinstance(g, AroundContextGroup) and g.window for g in rp.around_groups)
    out_r = generate_report_structured(rep)
    assert any(h.startswith("Around this test:") for h in out_r.highlights)

    # Critical areas capped at 3 with has_extra_critical_areas=True.
    rep_crit = {
        "report": "ICU",
        "date": "12 Nov 2026",
        "resultCount": 4,
        "results": [
            _obs("Creatinine", "2160-0", "6.2", "mg/dL", "high", "Kidney Function"),
            _obs("WBC", "6690-2", "1.2", "10*3/uL", "low", "Complete Blood Count"),
            _obs("Fasting Glucose", "2345-7", "42", "mg/dL", "low", "Blood Sugar & Metabolic"),
            _obs("Total Bilirubin", "1975-2", "14", "mg/dL", "high", "Liver Function"),
        ],
    }
    rp_c = plan_report_clusters(determine_report_content(rep_crit))
    assert len(rp_c.critical_areas) == 3
    assert rp_c.has_extra_critical_areas is True
    assert "and other areas" in realize_report_structured(rp_c).summary

    # Stage 3 slices shift_areas + unretested_areas to <= 3 when total > 4.
    vis_many = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("eGFR", "33914-3", "95", "35", "mL/min/1.73m2", "low", "Kidney Function", direction="down"),
            _chg("Hemoglobin", "718-7", "14", "10", "g/dL", "low", "Complete Blood Count", direction="down"),
            _chg("ALT", "1742-6", "25", "75", "U/L", "high", "Liver Function", direction="up"),
            _chg("LDL Cholesterol", "13457-7", "80", "145", "mg/dL", "high", "Lipid Profile", direction="up"),
        ],
        "unretested": [
            _obs("TSH", "3016-3", "6.5", "uIU/mL", "high", "Thyroid Panel", obs_date="1 Jan 2025"),
        ],
    }
    vp_m = plan_visit_clusters(determine_visit_content(vis_many))
    assert vp_m.has_extra_areas is True
    assert len(vp_m.shift_areas) + len(vp_m.unretested_areas) == 3
    assert len(vp_m.unretested_areas) == 1
    assert verify_narrative("visit_prep", vis_many, generate_visit_structured(vis_many).to_wire_text()).ok


def test_overflow_compaction_never_drops_unit_without_value() -> None:
    # 5 quantitative overflow items exceed 26 words with values+units -> must drop BOTH, never emit bare numbers.
    ov = OverflowPlan(
        severity=Severity.OUTSIDE,
        shift_observations=(
            normalize_observation(_obs("White Blood Cell Count", "6690-2", "14.2", "10*3/uL", "high", "Complete Blood Count")),
            normalize_observation(_obs("LDL Cholesterol", "13457-7", "158", "mg/dL", "high", "Lipid Profile")),
            normalize_observation(_obs("Total Bilirubin", "1975-2", "1.9", "mg/dL", "high", "Liver Function")),
        ),
        unretested_observations=(
            normalize_observation(_obs("Triglycerides", "2571-8", "235", "mg/dL", "high", "Lipid Profile", obs_date="1 Oct 2025")),
            normalize_observation(_obs("Creatinine", "2160-0", "1.6", "mg/dL", "high", "Kidney Function", obs_date="1 Oct 2025")),
        ),
    )
    vis_q = ENGLISH_STRINGS.visit_overflow_question(ov)
    for num in ("14.2", "158", "1.9", "235", "1.6"):
        assert num not in vis_q, vis_q
    assert "high white blood cell count" in vis_q

    rep_b = ENGLISH_STRINGS.report_overflow_bullet(
        OverflowPlan(
            severity=Severity.OUTSIDE,
            shift_observations=ov.shift_observations
            + ov.unretested_observations
            + (
                normalize_observation(_obs("Free T4", "3024-7", "0.52", "ng/dL", "low", "Thyroid Panel")),
                normalize_observation(_obs("ALT", "1742-6", "72", "U/L", "high", "Liver Function")),
            ),
        ),
    )
    for num in ("14.2", "158", "1.9", "235", "1.6", "0.52", "72"):
        assert num not in rep_b, rep_b
    assert "high white blood cell count" in rep_b


def test_multi_item_unretested_collision_disambiguates_summary() -> None:
    # ALT shifted + AST & Total Bilirubin unretested -> must NOT repeat "liver markers".
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            _chg("ALT", "1742-6", "25", "72", "U/L", "high", "Liver Function", range_text="7–55", direction="up"),
        ],
        "unretested": [
            _obs("AST", "1920-8", "61", "U/L", "high", "Liver Function", obs_date="1 Oct 2025"),
            _obs("Total Bilirubin", "1975-2", "1.7", "mg/dL", "high", "Liver Function", obs_date="1 Oct 2025"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    shift_keys = {(a.cause_id, a.key, a.analyte_names) for a in vp.shift_areas}
    unret_keys = {(a.cause_id, a.key, a.analyte_names) for a in vp.unretested_areas}
    assert shift_keys.isdisjoint(unret_keys)
    out = realize_visit_structured(vp)
    assert out.summary.lower().count("liver tests") == 1
    assert "AST and total bilirubin" in out.summary
    assert verify_narrative("visit_prep", vis, out.to_wire_text()).ok


def test_unretested_only_five_unrelated_items_uses_overflow_not_other_blob() -> None:
    vis = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [],
        "unretested": [
            _obs("Creatinine", "2160-0", "1.6", "mg/dL", "high", "Kidney Function", obs_date="1 Oct 2025"),
            _obs("White Blood Cell Count", "6690-2", "12.9", "10*3/uL", "high", "Complete Blood Count", obs_date="1 Oct 2025"),
            _obs("Fasting Glucose", "2345-7", "118", "mg/dL", "high", "Blood Sugar & Metabolic", obs_date="1 Oct 2025"),
            _obs("ALT", "1742-6", "68", "U/L", "high", "Liver Function", obs_date="1 Oct 2025"),
            _obs("TSH", "3016-3", "5.8", "uIU/mL", "high", "Thyroid Panel", obs_date="1 Oct 2025"),
        ],
    }
    vp = plan_visit_clusters(determine_visit_content(vis))
    assert len(vp.question_clusters) == 3
    assert [c.cause_id for c in vp.question_clusters] == [
        CauseId.RENAL_FILTRATION,
        CauseId.HEMATOLOGIC_CELLS,
        CauseId.GLYCEMIC_CONTROL,
    ]
    assert len(vp.merged_overflow_plans) == 1
    ov = vp.merged_overflow_plans[0]
    assert ov.severity == Severity.OUTSIDE
    assert ov.shift_observations == ()
    assert {o.name for o in ov.unretested_observations} == {"ALT", "TSH"}
    out = realize_visit_structured(vp)
    assert len(out.questions) == 4
    assert all(q.kind == "notRetested" for q in out.questions)
    assert verify_narrative("visit_prep", vis, out.to_wire_text()).ok
