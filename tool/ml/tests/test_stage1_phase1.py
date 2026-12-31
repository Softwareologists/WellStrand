"""Phase 1 tests: Stage 1 clinical safety, polarity, censored bounds & cause taxonomy."""

from __future__ import annotations

from narrative.clinical_rules import (
    classify_result_triage,
    classify_result_triage_detail,
    compare_value_to_range,
    is_value_in_range,
    parse_numeric_bound,
)
from narrative.nlg.cause_registry import (
    LOINC_PAGE_ALIASES,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.microplanner import cluster_by_severity_and_cause
from narrative.nlg.normalizer import normalize_observation
from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    CauseId,
    ChangeDirection,
    Direction,
    Hba1cDiscordance,
    HomeMetricChange,
    InRangeTrend,
    NonActionableReason,
    Severity,
    TrackingGap,
)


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
    change: dict | None = None,
) -> dict:
    item: dict = {
        "test": name,
        "canonicalCode": code,
        "value": value,
        "unit": unit,
        "status": status,
        "panel": panel,
        "date": "12 Nov 2026",
    }
    if range_text:
        item["range"] = range_text
    if previous is not None:
        item["previous"] = previous
    if change is not None:
        item["change"] = change
    return item


def test_status_precedence_unitless_and_direction_consistency() -> None:
    # status="normal" must never fire a numeric critical override (e.g. newborn bilirubin/Hgb).
    assert classify_result_triage_detail(_obs("Total Bilirubin", "1975-2", "14.5", "mg/dL", "normal")) == ("normal", None)
    assert classify_result_triage_detail(_obs("Hemoglobin", "718-7", "6.2", "g/dL", "normal")) == ("normal", None)

    # Empty unit never assumes conventional US units for numeric critical escalation.
    assert classify_result_triage_detail(_obs("Fasting Glucose", "2345-7", "30", "", "low")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("Potassium", "2823-3", "7.0", "", "high")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("HDL Cholesterol", "2085-9", "120", "", "high")) == ("non_actionable_side", None)

    # status="critical" always returns critical and infers direction when possible.
    assert classify_result_triage_detail(_obs("Calcium", "17861-6", "14.5", "mg/dL", "critical")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Calcium", "17861-6", "5.5", "mg/dL", "critical")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Troponin I", "10839-9", "5.2", "ng/mL", "critical", range_text="<0.04")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Troponin I", "10839-9", "5.2", "ng/mL", "critical")) == ("critical", "high")

    # status="normal" contradicting its own reference range escalates panic values.
    assert classify_result_triage_detail(_obs("eGFR", "33914-3", "12", "mL/min/1.73m2", "normal", range_text="60–150")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Potassium", "2823-3", "6.6", "mmol/L", "normal", range_text="3.5–5.1")) == ("critical", "high")

    # Low HbA1c and low ALP are actionable (two-sided), never non_actionable_side.
    assert classify_result_triage_detail(_obs("Hemoglobin A1c", "4548-4", "3.6", "%", "low", range_text="4–5.6")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("Alkaline Phosphatase", "6768-6", "25", "U/L", "low", range_text="44–147")) == ("actionable", None)

    # Free T4, ALT/AST > 1000, Chloride, Lipase critical bounds + high-only cardiac markers.
    assert classify_result_triage_detail(_obs("Free T4", "3024-7", "0.2", "ng/dL", "low", range_text="0.8–1.8")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("ALT", "1742-6", "1250", "U/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Chloride", "2075-0", "75", "mmol/L", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Lipase", "3040-3", "700", "U/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Troponin I", "10839-9", "0.001", "ng/mL", "low")) == ("non_actionable_side", None)
    assert classify_result_triage_detail(_obs("BNP", "30934-4", "2", "pg/mL", "low")) == ("non_actionable_side", None)

    # Censored HDL >80 stays actionable; eGFR >60 vs 60-150 with unknown status is normal.
    assert classify_result_triage_detail(_obs("HDL Cholesterol", "2085-9", ">80", "mg/dL", "high")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("HDL Cholesterol", "2085-9", "<90", "mg/dL", "high")) == ("non_actionable_side", None)
    assert classify_result_triage_detail(_obs("eGFR", "33914-3", ">60", "mL/min/1.73m2", "unknown", range_text="60–150")) == ("normal", None)

    # Cross-unit comparison: equivalent K/uL vs 10*3/uL preserves improved_to_normal & change_direction.
    wbc_cross = normalize_observation(
        _obs("White Blood Cell Count", "6690-2", "5.7", "10*3/uL", "normal", "Complete Blood Count",
             range_text="4–11", previous={"value": "12.5", "unit": "K/uL", "status": "unknown"})
    )
    assert wbc_cross.improved_to_normal is True
    assert wbc_cross.change_direction == ChangeDirection.IMPROVED_TO_NORMAL

    # Embedded unit in range_text converts canonically when compatible, and returns None when incompatible.
    assert compare_value_to_range("100", "0.6–1.3 mg/dL", unit="umol/L", code="2160-0", name_lower="creatinine") is None
    assert compare_value_to_range("120", "0.6–1.3 mg/dL", unit="umol/L", code="2160-0", name_lower="creatinine") == "high"
    assert compare_value_to_range("120", "0.6–1.3 mg/dL", unit="foo/bar", code="2160-0", name_lower="creatinine") is None

    # Trailing % parses numerically in Stage 1 normalizer.
    a1c_pct = normalize_observation(_obs("Hemoglobin A1c", "4548-4", "5.8%", "%", "high", "Blood Sugar & Metabolic", range_text="4–5.6%"))
    assert a1c_pct.is_qualitative is False and a1c_pct.numeric_value == 5.8

    # Direction consistency: crit_low must not override high; crit_high must not override low.
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "1.5", "10*3/uL", "high")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "35.0", "10*3/uL", "low")) == ("actionable", None)


def test_strict_fallback_panic_bounds_and_new_criticals() -> None:
    # Strict `<` / `>` for non-critical report statuses.
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "2.0", "10*3/uL", "low")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "1.9", "10*3/uL", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "<2.0", "10*3/uL", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("WBC", "6690-2", "2.0", "10*3/uL", "critical")) == ("critical", "low")

    # Unit aliases.
    for unit in ("x10^3/uL", "x10*3/uL", "x10^9/L", "10e3/uL", "10e9/L", "K/mm3", "Thou/uL"):
        assert classify_result_triage_detail(_obs("WBC", "6690-2", "1.5", unit, "low")) == ("critical", "low"), unit
    for unit in ("/mm3", "/cumm"):
        assert classify_result_triage_detail(_obs("WBC", "6690-2", "1500", unit, "low")) == ("critical", "low"), unit
    assert classify_result_triage_detail(_obs("eGFR", "48643-1", "12", "mL/min/1.73 m^2", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("eGFR", "48642-3", "12", "mL/min/1.73m^2", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("TSH", "3016-3", "55", "mU/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("TSH", "3016-3", "55", "uU/mL", "high")) == ("critical", "high")

    # Missing LOINC variants and CAP/CLIA criticals.
    assert classify_result_triage_detail(_obs("Potassium", "6298-4", "6.2", "mmol/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Sodium", "2947-0", "118", "mmol/L", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Creatinine", "38483-4", "5.5", "mg/dL", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Glucose", "41653-7", "420", "mg/dL", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Calcium", "17861-6", "3.4", "mmol/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Calcium", "17861-6", "5.9", "mg/dL", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("INR", "6301-6", "5.0", "ratio", "high")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("INR", "34714-6", "5.2", "INR", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("BUN", "3094-0", "105", "mg/dL", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Hematocrit", "4544-3", "19", "%", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("CO2", "2028-9", "9", "mmol/L", "low")) == ("critical", "low")
    assert classify_result_triage_detail(_obs("Magnesium", "19123-9", "4.9", "mg/dL", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Lactate", "2524-7", "4.5", "mmol/L", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Lactate", "32693-4", "40", "mg/dL", "high")) == ("critical", "high")
    assert classify_result_triage_detail(_obs("Triglycerides", "2571-8", "1200", "mg/dL", "high")) == ("critical", "high")


def test_polarity_ratio_exclusion_and_non_actionable_reasons() -> None:
    # Creatinine, BUN, and TC/HDL ratio are high-only.
    creat_low = normalize_observation(_obs("Creatinine", "2160-0", "0.46", "mg/dL", "low", "Kidney Function"))
    assert creat_low.severity == Severity.NON_ACTIONABLE
    assert creat_low.non_actionable_reason == NonActionableReason.LOW_CREATININE
    assert classify_result_triage(_obs("Creatinine", "38483-4", "0.46", "mg/dL", "low")) == "non_actionable_side"
    assert classify_result_triage(_obs("BUN", "3094-0", "5", "mg/dL", "low")) == "non_actionable_side"
    assert classify_result_triage(_obs("Total Cholesterol/HDL Ratio", "9830-1", "2.1", "ratio", "low")) == "non_actionable_side"
    assert classify_result_triage(_obs("Total Cholesterol/HDL Ratio", "", "6.2", "ratio", "high")) == "actionable"
    assert classify_result_triage(_obs("LDL/HDL Ratio", "", "4.5", "ratio", "high")) == "actionable"

    hdl_high = normalize_observation(_obs("HDL Cholesterol", "2085-9", "85", "mg/dL", "high", "Lipid Profile"))
    assert hdl_high.severity == Severity.NON_ACTIONABLE
    assert hdl_high.non_actionable_reason == NonActionableReason.PROTECTIVE_HIGH_HDL

    alt_low = normalize_observation(_obs("ALT", "1742-6", "5", "U/L", "low", "Liver Function"))
    assert alt_low.severity == Severity.NON_ACTIONABLE
    assert alt_low.non_actionable_reason == NonActionableReason.NON_ACTIONABLE_SIDE

    # CRP (1988-5) is high-only, and "urine creatinine" must never become LOW_CREATININE.
    assert classify_result_triage(_obs("CRP", "1988-5", "0.1", "mg/L", "low")) == "non_actionable_side"
    assert classify_result_triage(_obs("C-Reactive Protein", "", "0.1", "mg/L", "low")) == "non_actionable_side"
    urine_creat = normalize_observation(_obs("Urine Creatinine", "2161-8", "15", "mg/dL", "low", "Urine Analysis"))
    assert urine_creat.non_actionable_reason != NonActionableReason.LOW_CREATININE

    # Urine glucose (5792-7) must never inherit blood glucose critical panic bounds via name fallback.
    assert classify_result_triage_detail(_obs("Glucose", "5792-7", "5", "mg/dL", "low")) == ("actionable", None)
    assert classify_result_triage_detail(_obs("Glucose", "5792-7", "500", "mg/dL", "high")) == ("actionable", None)

    # Unitless current must not compare against unit-bearing previous.
    unit_mismatch = normalize_observation(
        _obs("Fasting Glucose", "2345-7", "110", "", "high", "Blood Sugar & Metabolic",
             previous={"value": "90", "unit": "mg/dL", "status": "normal"})
    )
    assert unit_mismatch.change_direction == ChangeDirection.SAME

    # non_actionable_side -> normal must never set improved_to_normal.
    hdl_norm = normalize_observation(
        _obs("HDL Cholesterol", "2085-9", "60", "mg/dL", "normal", "Lipid Profile",
             previous={"value": "85", "unit": "mg/dL", "status": "high"})
    )
    assert not hdl_norm.improved_to_normal
    creat_norm = normalize_observation(
        _obs("Creatinine", "2160-0", "0.84", "mg/dL", "normal", "Kidney Function",
             previous={"value": "0.46", "unit": "mg/dL", "status": "low"})
    )
    assert not creat_norm.improved_to_normal


def test_censored_bounds_em_dash_and_unknown_status_inference() -> None:
    assert parse_numeric_bound("5.2") == (5.2, "exact")
    assert parse_numeric_bound("<0.4") == (0.4, "lt")
    assert parse_numeric_bound("<=0.4") == (0.4, "lte")
    assert parse_numeric_bound("≤0.4") == (0.4, "lte")
    assert parse_numeric_bound(">4.0") == (4.0, "gt")
    assert parse_numeric_bound(">=4.0") == (4.0, "gte")
    assert parse_numeric_bound("≥4.0") == (4.0, "gte")
    assert parse_numeric_bound("5.7%") == (5.7, "exact")
    for non_scalar in ("1+ (30 mg/dL)", "5-10 /hpf", "1:80", "2.5e3"):
        assert parse_numeric_bound(non_scalar) == (None, "exact"), non_scalar

    assert compare_value_to_range("<0.4", "0.4–4.0") == "low"
    assert compare_value_to_range("<0.4", "0.4—4.0") == "low"
    assert compare_value_to_range("<=0.4", "0.4–4.0") is None
    assert compare_value_to_range(">4.0", "0.4—4.0") == "high"
    assert compare_value_to_range("5.8%", "4.0–5.6%") == "high"
    assert is_value_in_range("5.2%", "4.0–5.6%") is True
    assert is_value_in_range("5.7%", "<5.7%") is False

    assert is_value_in_range("98", "<99") is True
    assert is_value_in_range("99", "<99") is False
    assert is_value_in_range("149", "<=149") is True
    assert is_value_in_range("150", "<=149") is False
    assert is_value_in_range("60", ">=60") is True
    assert is_value_in_range("59", ">=60") is False

    # Censored change direction.
    up = normalize_observation(
        _obs("TSH", "3016-3", "0.01", "uIU/mL", "low", "Thyroid Panel",
             previous={"value": "<0.01", "unit": "uIU/mL", "status": "low"})
    )
    assert up.change_direction == ChangeDirection.UP
    indet = normalize_observation(
        _obs("TSH", "3016-3", "0.02", "uIU/mL", "low", "Thyroid Panel",
             previous={"value": "<0.05", "unit": "uIU/mL", "status": "low"},
             change={"direction": "down"})
    )
    assert indet.change_direction == ChangeDirection.SAME

    # Unknown status inference with valid numeric + range (respecting polarity).
    inf_hi = normalize_observation(_obs("LDL Cholesterol", "13457-7", "145", "mg/dL", "unknown", "Lipid Profile", range_text="<100"))
    assert inf_hi.severity == Severity.OUTSIDE and inf_hi.direction == Direction.HIGH
    assert inf_hi.numeric_value == 145.0 and inf_hi.value_bound_kind == "exact"

    inf_lo_na = normalize_observation(_obs("ALT", "1742-6", "5", "U/L", "", "Liver Function", range_text="10–40"))
    assert inf_lo_na.severity == Severity.NON_ACTIONABLE and inf_lo_na.direction == Direction.LOW

    inf_norm = normalize_observation(_obs("Fasting Glucose", "2345-7", "88", "mg/dL", "unknown", "Blood Sugar & Metabolic", range_text="70–99"))
    assert inf_norm.severity == Severity.NORMAL and inf_norm.direction == Direction.NORMAL
    assert inf_norm.canonical_value == 88.0 and inf_norm.unit_compatible is True


def test_cause_taxonomy_correlation_and_typed_schema_adapters() -> None:
    idx = load_medlineplus_index()

    # Missing eval LOINC aliases.
    for code, expected_pid in LOINC_PAGE_ALIASES.items():
        assert idx.page_id_for(code) == expected_pid
    assert resolve_candidate_causes("5794-3", "Urine Blood", "Urine Analysis", mp_index=idx) == (CauseId.URINARY_FINDINGS,)
    assert resolve_candidate_causes("5804-0", "Urine Protein", "Urine Analysis", direction=Direction.HIGH, mp_index=idx) == (
        CauseId.URINARY_FINDINGS,
        CauseId.RENAL_FILTRATION,
    )
    assert resolve_candidate_causes("5804-0", "Urine Protein", "Urine Analysis", direction=Direction.LOW, mp_index=idx) == (
        CauseId.URINARY_FINDINGS,
    )
    assert resolve_candidate_causes("5792-7", "Urine Glucose", "Urine Analysis", direction=Direction.LOW, mp_index=idx) == (
        CauseId.URINARY_FINDINGS,
    )

    # Urine glucose must not merge with LOW fasting glucose.
    ug = normalize_observation(_obs("Urine Glucose", "5792-7", "Positive", "", "abnormal", "Urine Analysis"))
    fg_lo = normalize_observation(_obs("Fasting Glucose", "2345-7", "58", "mg/dL", "low", "Blood Sugar & Metabolic"))
    clusters = cluster_by_severity_and_cause([ug, fg_lo], severity=Severity.OUTSIDE, mp_index=idx)
    assert {c.cause_id for c in clusters} == {CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL}

    # No false cross-cause correlations; symmetric same-system correlations hold.
    for a, b in [
        ("4548-4", "718-7"),   # HbA1c <-> Hemoglobin
        ("1742-6", "2093-3"),  # ALT <-> Total Cholesterol
        ("2345-7", "718-7"),   # Fasting Glucose <-> Hemoglobin
        ("2345-7", "2823-3"),  # Fasting Glucose <-> Potassium
        ("5802-4", "6690-2"),  # Urine Nitrite <-> WBC
    ]:
        assert not idx.are_correlated(a, b), (a, b)
        assert not idx.are_correlated(b, a), (b, a)
    assert idx.are_correlated("1742-6", "1920-8") and idx.are_correlated("1920-8", "1742-6")
    assert idx.are_correlated("2160-0", "33914-3")

    # Expanded outpatient MedlinePlus cause mappings.
    assert resolve_candidate_causes("1988-5", "CRP", "Other Results", mp_index=idx) == (CauseId.INFLAMMATION_MARKERS,)
    assert resolve_candidate_causes("4537-7", "ESR", "Other Results", mp_index=idx) == (CauseId.INFLAMMATION_MARKERS,)
    assert resolve_candidate_causes("6301-6", "INR", "Other Results", mp_index=idx) == (CauseId.COAGULATION,)
    assert resolve_candidate_causes("2276-4", "Ferritin", "Other Results", mp_index=idx) == (CauseId.IRON_STUDIES,)
    assert resolve_candidate_causes("2498-4", "Iron", "Other Results", mp_index=idx) == (CauseId.IRON_STUDIES,)
    assert resolve_candidate_causes("1989-3", "Vitamin D", "Other Results", mp_index=idx) == (CauseId.VITAMINS_NUTRIENTS,)
    assert resolve_candidate_causes("2132-9", "Vitamin B12", "Other Results", mp_index=idx) == (CauseId.VITAMINS_NUTRIENTS,)
    assert resolve_candidate_causes("10839-9", "Troponin I", "Other Results", mp_index=idx) == (CauseId.CARDIAC_MARKERS,)
    assert resolve_candidate_causes("30934-4", "BNP", "Other Results", mp_index=idx) == (CauseId.CARDIAC_MARKERS,)
    assert resolve_candidate_causes("3084-1", "Uric Acid", "Other Results", mp_index=idx) == (CauseId.URIC_ACID,)
    assert resolve_candidate_causes("3040-3", "Lipase", "Other Results", mp_index=idx) == (CauseId.PANCREATIC_ENZYMES,)
    assert not idx.are_correlated("3084-1", "2524-7")  # Uric Acid <-> Lactate
    assert not idx.are_correlated("718-7", "6690-2")   # Hemoglobin <-> WBC
    assert not idx.are_correlated("777-3", "718-7")    # Platelets <-> Hemoglobin
    assert not idx.are_correlated("1989-3", "2132-9")  # Vitamin D <-> Vitamin B12
    assert resolve_candidate_causes("2823-3", "Potassium", "Other Results", direction=Direction.LOW, mp_index=idx) == (CauseId.ELECTROLYTE_FLUID,)
    assert resolve_candidate_causes("2823-3", "Potassium", "Other Results", direction=Direction.HIGH, mp_index=idx) == (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION)

    # Typed dataclass adapters round-trip cleanly.
    a_raw = {"label": "Sleep", "value": "7.2 hrs", "window": "prior 7d"}
    assert AroundContextItem.from_dict(a_raw).to_dict() == a_raw
    t_raw = {"test": "Glucose", "direction": "up", "panel": "Blood Sugar & Metabolic", "unit": "mg/dL", "range": "70–99", "points": [{"value": "80"}]}
    assert InRangeTrend.from_dict(t_raw).to_dict() == t_raw
    h_raw = {"metric": "Steps", "previousAverage": "9000", "previousPeriod": "p1", "currentAverage": "7000", "currentPeriod": "p2", "unit": "steps"}
    assert HomeMetricChange.from_dict(h_raw).to_dict() == h_raw
    d_raw = {"hba1cPercent": "6.5", "date": "12 Nov 2026", "estimatedAverageGlucose": "140", "homeAverageGlucose": "115", "glucoseUnit": "mg/dL", "homeReadingsWindow": "90d", "exceedsMargin": True}
    assert Hba1cDiscordance.from_dict(d_raw).to_dict() == d_raw
    b_raw = {"metric": "Steps", "average": "8000", "unit": "steps", "days": 30, "min": "5000", "max": "11000"}
    assert BetweenVisitMetric.from_dict(b_raw).to_dict() == b_raw
    assert BetweenVisitMetric.from_dict({"metric": "Steps", "days": ""}).days is None
    assert BetweenVisitMetric.from_dict({"metric": "Steps", "days": "n/a"}).days is None
    g_raw = {"metric": "Weight", "lastReading": "15 Jan 2026"}
    assert TrackingGap.from_dict(g_raw).to_dict() == g_raw
