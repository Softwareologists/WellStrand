"""Behavioral tests for scorer fixes and the hybrid extraction + LOINC pipeline."""

from __future__ import annotations

import pytest

from eval.metrics import _labels_match, _norm_unit, compute_metrics
from hybrid.deterministic_parser import parse_page_deterministic
from hybrid.loinc_hybrid import resolve_alias_fast_path
from hybrid.pipeline import deduplicate_summary_pages
from hybrid.range_parser import (
    PatientDemographics,
    RefClause,
    collect_below_row_ref_block,
    parse_inline_reference,
    parse_reference_clauses,
    split_line_clauses,
)
from hybrid.section_tracker import detect_page_sections_and_specimen, filter_repeated_boxes, is_likely_non_lab_page


def _box(text: str, left: float, top: float, right: float, bottom: float) -> dict[str, float | str]:
    return {"text": text, "left": left, "top": top, "right": right, "bottom": bottom}


def test_scorer_unit_aliases_and_short_label_collision() -> None:
    assert _norm_unit("thou/uL") == "10*3/ul"
    assert _norm_unit("X 10^3 / uL") == "10*3/ul"
    assert _norm_unit("X 10^6/uL") == "10*6/ul"
    assert _norm_unit("mil/uL") == "10*6/ul"
    assert _norm_unit("mm / hr") == "mm/h"

    assert not _labels_match("BASOPHILS", "PH")
    assert not _labels_match("PH", "BASOPHILS")
    assert _labels_match("URINE PH", "PH")


def test_scorer_prefers_same_page_and_exact_label() -> None:
    gold = [
        {
            "doc_id": "d1",
            "observations": [
                {"name": "PROTEIN", "source_page": 13, "text_value": "NOT DETECTED", "unit": None, "raw_ref": "NOT DETECTED"},
                {"name": "LDL CHOLESTEROL - DIRECT", "source_page": 12, "value": 87.0, "unit": "mg/dL", "raw_ref": "< 100"},
            ],
        }
    ]
    preds = [
        {
            "doc_id": "d1",
            "observations": [
                {"name": "TOTAL PROTEIN", "source_page": 6, "value": 7.5, "unit": "g/dL", "raw_ref": "6.0 - 8.0", "confidence": 0.9},
                {"name": "PROTEIN", "source_page": 13, "text_value": "NOT DETECTED", "unit": None, "raw_ref": "NOT DETECTED", "confidence": 0.9},
                {"name": "HDL CHOLESTEROL - DIRECT", "source_page": 4, "value": 39.0, "unit": "mg/dL", "raw_ref": "40 - 60", "confidence": 0.9},
                {"name": "LDL CHOLESTEROL - DIRECT", "source_page": 12, "value": 87.0, "unit": "mg/dL", "raw_ref": "< 100", "confidence": 0.9},
            ],
        }
    ]
    m = compute_metrics(gold, preds)["overall"]
    assert m["value_accuracy_on_matched"] == 1.0
    assert m["range_attachment_accuracy"] == 1.0


def test_section_tracker_resets_per_page_and_strips_repeats() -> None:
    p1_lines = ["TEST NAME  VALUE  UNITS", "ABSOLUTE LEUCOCYTE COUNT", "Neutrophils  4.2  10*3/uL"]
    p2_lines = ["ELECTROLYTES", "Sodium  139  mmol/L"]
    s1, sp1 = detect_page_sections_and_specimen(p1_lines)
    s2, sp2 = detect_page_sections_and_specimen(p2_lines)
    assert s1[1] == "Hematology"
    assert sp1 == "blood"
    assert s2[0] == "Electrolytes"
    assert sp2 == "blood"

    assert is_likely_non_lab_page(["Terms and Conditions", "For informational purposes only."])
    assert not is_likely_non_lab_page(["TEST NAME  RESULT  UNIT", "Hemoglobin  14.2  g/dL"])

    pages = [
        {"page_number": i, "height": 800.0, "boxes": [_box("CIN U00000XX2000PLC000001", 40, 20, 220, 32), _box(f"Hemoglobin {i}", 40, 200, 140, 212)]}
        for i in range(1, 5)
    ]
    cleaned = filter_repeated_boxes(pages)
    assert all(len(p["boxes"]) == 1 for p in cleaned)
    assert "Hemoglobin" in cleaned[0]["boxes"][0]["text"]


def test_pattern1_wrapped_esr_row() -> None:
    page = {
        "page_number": 2,
        "width": 595.0,
        "height": 842.0,
        "boxes": [
            _box("Test Name", 40, 230, 110, 240),
            _box("Result", 240, 230, 270, 240),
            _box("Unit", 320, 230, 350, 240),
            _box("Bio. Ref. Interval", 390, 230, 460, 240),
            _box("ERYTHROCYTE", 27, 246, 97, 255),
            _box("SEDIMENTATION", 100, 246, 177, 255),
            _box("13", 248, 246, 258, 255),
            _box("mm at the", 314, 246, 355, 255),
            _box("0-15", 407, 246, 426, 255),
            _box("RATE (ESR)", 27, 257, 80, 266),
            _box("end of 1 hour", 306, 257, 363, 266),
        ],
    }
    obs, diags = parse_page_deterministic(page)
    assert not diags["skipped_non_lab"]
    assert len(obs) == 1
    assert "ERYTHROCYTE SEDIMENTATION" in obs[0]["name"]
    assert "ESR" in obs[0]["name"]
    assert obs[0]["value"] == pytest.approx(13.0)
    assert obs[0]["unit"] == "mm at the end of 1 hour"
    assert obs[0]["ref_low"] == pytest.approx(0.0)
    assert obs[0]["ref_high"] == pytest.approx(15.0)


def test_pattern2_vertical_ref_column_vitamin_d() -> None:
    page = {
        "page_number": 18,
        "width": 595.0,
        "height": 842.0,
        "boxes": [
            _box("TEST NAME", 40, 200, 110, 210),
            _box("RESULT", 250, 200, 290, 210),
            _box("REF RANGE", 360, 200, 430, 210),
            _box("UNIT", 500, 200, 535, 210),
            _box("25 - HYDROXYVITAMIN D", 44, 236, 160, 245),
            _box("41.8", 260, 236, 280, 245),
            _box("Deficiency: < 20.0", 360, 236, 433, 245),
            _box("ng/mL", 505, 236, 531, 245),
            _box("Insufficiency: 20.0 - < 30.0", 359, 246, 470, 255),
            _box("Sufficiency: 30.0 -100.0", 359, 256, 456, 265),
            _box("Toxicity > 100.0", 359, 266, 424, 275),
            _box("METHOD : ECLIA", 47, 278, 160, 287),
        ],
    }
    obs, _ = parse_page_deterministic(page)
    assert len(obs) == 1
    assert obs[0]["value"] == pytest.approx(41.8)
    assert obs[0]["ref_low"] == pytest.approx(30.0)
    assert obs[0]["ref_high"] == pytest.approx(100.0)
    assert obs[0]["unit"] == "ng/mL"


def test_pattern3_below_row_two_column_and_double_pipe_clauses() -> None:
    line_boxes = [
        _box("Below 5.7% : Normal", 48, 272, 133, 281),
        _box("Below 6.5% : Good Control", 307, 272, 408, 281),
    ]
    clauses = split_line_clauses(line_boxes, gap_pt=30.0)
    assert len(clauses) == 2
    assert clauses[0].text == "Below 5.7% : Normal"
    assert clauses[1].text == "Below 6.5% : Good Control"

    visual_lines = [
        [_box("HbA1c", 46, 232, 72, 241), _box("H.P.L.C", 267, 232, 296, 241), _box("5.5", 403, 232, 415, 241), _box("%", 467, 232, 475, 241)],
        [_box("Bio. Ref. Interval. :", 46, 247, 124, 256)],
        [_box("As per ADA Guidelines", 46, 259, 139, 268), _box("Guidance For Known Diabetics", 306, 259, 432, 268)],
        [_box("Below 5.7% : Normal", 48, 272, 133, 281), _box("Below 6.5% : Good Control", 307, 272, 408, 281)],
        [_box("5.7% - 6.4% : Prediabetic", 48, 283, 146, 292), _box("6.5% - 7% : Fair Control", 307, 283, 402, 292)],
        [_box("Method : Automated HPLC", 45, 316, 194, 325)],
    ]
    collected, consumed = collect_below_row_ref_block(visual_lines, 0, line_height=12.0)
    assert consumed == 4
    lo, hi, raw, _ = parse_reference_clauses(collected)
    assert lo is None
    assert hi == pytest.approx(5.7)
    assert "Normal" in (raw or "")

    # Inline || delimiter (PharmEasy Vitamin D style)
    pipe_clauses = split_line_clauses(
        [_box("Deficiency : <=20 ng/ml || Insufficiency : 21-29 ng/ml", 47, 267, 254, 276)],
        gap_pt=30.0,
    )
    pipe_clauses += split_line_clauses(
        [_box("Sufficiency : >= 30 ng/ml || Toxicity : >100 ng/ml", 47, 277, 240, 286)],
        gap_pt=30.0,
    )
    lo2, hi2, raw2, _ = parse_reference_clauses(pipe_clauses)
    assert lo2 == pytest.approx(30.0)
    assert hi2 is None
    assert "Sufficiency" in (raw2 or "")


def test_thousand_comma_and_comparator_and_upto_syntax() -> None:
    page = {
        "page_number": 1,
        "width": 595.0,
        "height": 842.0,
        "boxes": [
            _box("Test Name", 40, 100, 120, 110),
            _box("Result", 240, 100, 280, 110),
            _box("Unit", 320, 100, 355, 110),
            _box("Reference", 400, 100, 460, 110),
            _box("TOTAL LEUCOCYTE COUNT", 40, 120, 190, 130),
            _box("6,320", 240, 120, 275, 130),
            _box("cells/cu.mm", 320, 120, 375, 130),
            _box("4000-10000", 400, 120, 455, 130),
            _box("SPECIFIC GRAVITY", 40, 136, 150, 146),
            _box("<=1.005", 240, 136, 280, 146),
            _box("1.005 - 1.030", 400, 136, 465, 146),
            _box("BILIRUBIN, TOTAL", 40, 152, 150, 162),
            _box("0.49", 240, 152, 265, 162),
            _box("mg/dL", 320, 152, 350, 162),
            _box("Upto 1.2", 400, 152, 445, 162),
            _box("BILIRUBIN, DIRECT", 40, 168, 150, 178),
            _box("0.19", 240, 168, 265, 178),
            _box("mg/dL", 320, 168, 350, 178),
            _box("< or = 0.3", 400, 168, 450, 178),
        ],
    }
    obs, diags = parse_page_deterministic(page)
    assert len(obs) == 4
    assert obs[0]["value"] == pytest.approx(6320.0)
    assert obs[1]["value"] == pytest.approx(1.005)
    assert obs[2]["ref_high"] == pytest.approx(1.2)
    assert obs[3]["ref_high"] == pytest.approx(0.3)
    assert not diags["needs_ml_fallback"]


def test_loinc_alias_disambiguation_and_summary_dedup() -> None:
    assert resolve_alias_fast_path("NEUTROPHILS", "%", "blood") == "770-8"
    assert resolve_alias_fast_path("NEUTROPHILS", "Cells/cu.mm", "blood") == "751-8"
    assert resolve_alias_fast_path("ABSOLUTE MONOCYTE COUNT", "thou/uL", "blood") == "742-7"
    assert resolve_alias_fast_path("HAEMOGLOBIN", "g/dL", "blood") == "718-7"
    assert resolve_alias_fast_path("GLUCOSE", None, "urine") == "25428-4"
    assert resolve_alias_fast_path("GLUCOSE", "mg/dL", "blood") == "2345-7"
    assert resolve_alias_fast_path("PROTEIN", None, "urine") == "2888-6"

    obs = [
        {"name": "HEMOGLOBIN", "value": 14.2, "text_value": None, "unit": "g/dL", "raw_ref": None, "source_page": 2},
        {"name": "TOTAL RBC", "value": 4.9, "text_value": None, "unit": "10*6/uL", "raw_ref": None, "source_page": 2},
        {"name": "PLATELET COUNT", "value": 240.0, "text_value": None, "unit": "10*3/uL", "raw_ref": None, "source_page": 2},
        {"name": "HEMOGLOBIN", "value": 14.2, "text_value": None, "unit": "g/dL", "raw_ref": "13.0-17.0", "source_page": 7},
        {"name": "TOTAL RBC", "value": 4.9, "text_value": None, "unit": "10*6/uL", "raw_ref": "4.5-5.5", "source_page": 7},
        {"name": "PLATELET COUNT", "value": 240.0, "text_value": None, "unit": "10*3/uL", "raw_ref": "150-410", "source_page": 7},
    ]
    kept, deduped = deduplicate_summary_pages(obs, page_texts={2: "TEST SUMMARY", 7: "CBC"})
    assert deduped == 3
    assert len(kept) == 3
    assert all(o["source_page"] == 7 and o["raw_ref"] is not None for o in kept)


def test_fuzzy_summary_dedup_acronym_matching() -> None:
    # True multi-panel summary page spans >= 2 later detail pages (p7 and p10).
    obs = [
        {"name": "MEAN CORP.HEMO.CONC(MCHC)", "value": 30.9, "text_value": None, "unit": "g/dL", "raw_ref": "31.5-34.5", "source_page": 4},
        {"name": "MEAN PLATELET VOLUME(MPV)", "value": 14.2, "text_value": None, "unit": "fL", "raw_ref": "6.5-12", "source_page": 4},
        {"name": "RED CELL DISTRIBUTION WIDTH - SD(RDW-SD) LIPID", "value": 46.4, "text_value": None, "unit": "fL", "raw_ref": "39-46", "source_page": 4},
        {"name": "Mean Corp.Hemo. Conc (MCHC)", "value": 30.9, "text_value": None, "unit": "g/dL", "raw_ref": "31.5-34.5", "method": "Photometry", "source_page": 7},
        {"name": "Mean Platelet Volume (MPV)", "value": 14.2, "text_value": None, "unit": "fL", "raw_ref": "6.5-12", "method": "Impedance", "source_page": 7},
        {"name": "Red Cell Distribution Width - SD (RDW-SD)", "value": 46.4, "text_value": None, "unit": "fL", "raw_ref": "39-46", "method": "Impedance", "source_page": 10},
    ]
    kept, deduped = deduplicate_summary_pages(obs)
    assert deduped == 3
    assert len(kept) == 3
    assert all(o["source_page"] in (7, 10) for o in kept)


def test_demographic_reference_selection_sex_age_pregnancy_and_cycle() -> None:
    male_adult = PatientDemographics(sex="male", age_years=32)
    female_adult = PatientDemographics(sex="female", age_years=32)
    child = PatientDemographics(sex="female", age_years=8)

    # Inline Male/Female without substring tie bug
    lo, hi, raw, amb = parse_inline_reference("Male: 13.0-17.0 / Female: 12.0-15.5", patient=female_adult)
    assert (lo, hi, amb) == (pytest.approx(12.0), pytest.approx(15.5), False)
    assert "Female" in (raw or "")

    lo_m, hi_m, raw_m, amb_m = parse_inline_reference("M: 13.0-17.0 / F: 12.0-15.5", patient=male_adult)
    assert (lo_m, hi_m, amb_m) == (pytest.approx(13.0), pytest.approx(17.0), False)
    assert "M:" in (raw_m or "")

    # Missing sex marks ambiguous
    _, _, _, amb_missing = parse_inline_reference("Male: 13.0-17.0 / Female: 12.0-15.5")
    assert amb_missing is True

    # Bounded age prefix is stripped before parsing lab range
    age_clauses = [
        RefClause(text="0-12 months: 10.0-14.0"),
        RefClause(text="1-12 yrs: 11.5-15.5"),
        RefClause(text="18-60 yrs: 13.0-17.0"),
    ]
    lo_a, hi_a, _, amb_a = parse_reference_clauses(age_clauses, patient=male_adult)
    assert (lo_a, hi_a, amb_a) == (pytest.approx(13.0), pytest.approx(17.0), False)

    lo_c, hi_c, _, amb_c = parse_reference_clauses(age_clauses, patient=child)
    assert (lo_c, hi_c, amb_c) == (pytest.approx(11.5), pytest.approx(15.5), False)

    # Pregnancy vs non-pregnant: female asks for confirmation, male disqualifies pregnancy
    preg_clauses = [
        RefClause(text="Male: 10.0-20.0"),
        RefClause(text="Non-pregnant: 10.0-20.0"),
        RefClause(text="1st Trimester: 15.0-30.0"),
    ]
    lo_pf, hi_pf, _, amb_pf = parse_reference_clauses(preg_clauses, patient=female_adult)
    assert (lo_pf, hi_pf, amb_pf) == (pytest.approx(10.0), pytest.approx(20.0), True)

    lo_pm, hi_pm, _, amb_pm = parse_reference_clauses(preg_clauses, patient=male_adult)
    assert (lo_pm, hi_pm, amb_pm) == (pytest.approx(10.0), pytest.approx(20.0), False)

    # Menstrual cycle phases flag review for female patients
    cycle_clauses = [
        RefClause(text="Follicular: 2.0-12.0"),
        RefClause(text="Luteal: 1.0-11.0"),
        RefClause(text="Postmenopausal: 20.0-100.0"),
    ]
    _, _, _, amb_cy = parse_reference_clauses(cycle_clauses, patient=female_adult)
    assert amb_cy is True


    # Untitled sibling pages sharing rows (only 1 distinct later page) must NOT deduplicate.
    sibling_obs = [
        {"name": "CREATININE", "value": 0.88, "text_value": None, "unit": "mg/dL", "raw_ref": "0.7-1.2", "source_page": 7},
        {"name": "eGFR", "value": 112.07, "text_value": None, "unit": "mL/min/1.73m2", "raw_ref": ">=90", "source_page": 7},
        {"name": "BUN", "value": 13.0, "text_value": None, "unit": "mg/dL", "raw_ref": "7-20", "source_page": 7},
        {"name": "CREATININE", "value": 0.88, "text_value": None, "unit": "mg/dL", "raw_ref": "0.7-1.2", "source_page": 8},
        {"name": "eGFR", "value": 112.07, "text_value": None, "unit": "mL/min/1.73m2", "raw_ref": ">=90", "source_page": 8},
    ]
    kept_sib, deduped_sib = deduplicate_summary_pages(sibling_obs)
    assert deduped_sib == 0
    assert len(kept_sib) == 5


def test_percent_and_cumm_units_and_coverage_fallback_gate() -> None:
    page = {
        "page_number": 1,
        "width": 595.0,
        "height": 842.0,
        "boxes": [
            _box("Test Name", 40, 120, 120, 130),
            _box("Result", 240, 120, 280, 130),
            _box("Unit", 320, 120, 355, 130),
            _box("Reference", 400, 120, 460, 130),
            _box("Neutrophils", 40, 140, 110, 150),
            _box("62.5", 240, 140, 265, 150),
            _box("percent", 320, 140, 360, 150),
            _box("40 - 70", 400, 140, 445, 150),
            _box("WBC Count", 40, 156, 110, 166),
            _box("7200", 240, 156, 270, 166),
            _box("cumm", 320, 156, 355, 166),
            _box("4000 - 11000", 400, 156, 465, 166),
            # One stray unparsed multi-cell digit line should NOT trigger ML fallback when coverage is high.
            _box("Specimen ID", 40, 175, 110, 185),
            _box("998877", 240, 175, 290, 185),
        ],
    }
    obs, diags = parse_page_deterministic(page)
    assert len(obs) == 2
    assert obs[0]["unit"] == "percent"
    assert obs[1]["unit"] == "cumm"
    assert diags["det_aligned_ratio"] == pytest.approx(1.0)
    assert not diags["needs_ml_fallback"]

    # Zero parsed rows + 1 stray multi-cell digit line -> False; + 2 lines -> True.
    one_stray = {
        "page_number": 2,
        "width": 595.0,
        "height": 842.0,
        "boxes": [_box("RefCode", 40, 200, 90, 210), _box("12345", 200, 200, 240, 210)],
    }
    _, d1 = parse_page_deterministic(one_stray)
    assert not d1["needs_ml_fallback"]

    two_unparsed = {
        "page_number": 3,
        "width": 595.0,
        "height": 842.0,
        "boxes": [
            _box("Analyte A", 40, 200, 100, 210),
            _box("14.2 foo", 200, 200, 260, 210),
            _box("Analyte B", 40, 220, 100, 230),
            _box("99.1 bar", 200, 220, 260, 230),
        ],
    }
    _, d2 = parse_page_deterministic(two_unparsed)
    assert d2["needs_ml_fallback"]
