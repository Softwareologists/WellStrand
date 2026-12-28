"""Multi-page heterogeneous layout builders modeled on real lab report structures.

All names, identifiers, doctors, labs, and values are strictly synthetic/anonymized.
Zero real PHI is stored in code or emitted into generated PDFs.
"""

from __future__ import annotations

import random
from typing import Any

from synth.content_sources import QUALITATIVE_TESTS, CatalogMetric

MULTI_PAGE_MODES = (
    "apollo_multi_page",
    "agilus_srl_multi_page",
    "pharmeasy_thyrocare_multi_page",
)

METHODS = (
    "Spectrophotometry",
    "Calculated",
    "Electrical Impedance",
    "Hexokinase",
    "Enzymatic",
    "IFCC",
    "ECLIA",
    "Immunoturbidimetry",
)


def _fmt(val: float, decimals: int = 2) -> str:
    return f"{val:.{decimals}f}".rstrip("0").rstrip(".") if decimals > 0 else f"{val:.0f}"


def _sample_quant_dict(
    metric: CatalogMetric,
    row_id: str,
    page_num: int,
    section: str,
    ref_style: str,
    want_abnormal: bool,
    rng: random.Random,
    *,
    with_inline_flag: bool = False,
    comma_thousands: bool = False,
) -> tuple[dict[str, Any], dict[str, Any]]:
    low = metric.default_ref_low if metric.default_ref_low is not None else 10.0
    high = metric.default_ref_high if metric.default_ref_high is not None else 100.0
    if high <= low:
        high = low + 20.0
    span = high - low

    flag: str | None = None
    if want_abnormal:
        if rng.random() < 0.5:
            val = round(high + span * rng.uniform(0.1, 0.45), 2)
            flag = "High" if with_inline_flag else None
        else:
            val = round(max(0.1, low - span * rng.uniform(0.1, 0.4)), 2)
            flag = "Low" if with_inline_flag else None
    else:
        val = round(low + span * rng.uniform(0.15, 0.85), 2)

    disp = f"{val:,.0f}" if (comma_thousands and val >= 1000) else _fmt(val)
    unit = metric.conventional_unit or metric.canonical_unit
    low_s = _fmt(low)
    high_s = _fmt(high)
    raw_ref = f"{low_s} - {high_s}" if ref_style != "none" else "*Refer Note below"
    if ref_style == "same_line" and rng.random() < 0.25:
        raw_ref = rng.choice((f"< OR = {high_s}", f"Upto {high_s}", f"Normal <{high_s}", f"Optimal <{high_s}", f"Acceptable <{high_s}"))
    ref_lines = [raw_ref]
    if ref_style == "multi_line":
        variant = rng.randint(0, 3)
        if variant == 0:
            ref_lines = [
                f"Normal: < {high_s}",
                f"Borderline: {low_s} - {high_s}",
                f"High: > {high_s}",
            ]
        elif variant == 1:
            ref_lines = [
                f"Below {high_s} : Normal",
                f"{low_s} - {high_s} : Good Control",
                f">= {high_s} : High Risk",
            ]
        elif variant == 2:
            ref_lines = [
                f"<50 yr : Male: {low_s}-{high_s}",
                f"Female: {low_s}-{high_s}",
            ]
        else:
            ref_lines = [
                f"Male: {low_s} - {high_s}",
                f"Female: {low_s} - {high_s}",
                f"Sufficiency : >= {high_s}",
            ]
        raw_ref = " / ".join(ref_lines)

    row_ctx = {
        "name": metric.canonical_name,
        "display_val": disp,
        "unit": unit,
        "raw_ref": raw_ref,
        "ref_lines": ref_lines,
        "method": rng.choice(METHODS),
        "flag": flag,
        "is_abnormal": want_abnormal,
    }
    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": metric.canonical_name,
        "value": val,
        "text_value": None,
        "unit": unit,
        "raw_ref": raw_ref if ref_style != "none" else None,
        "ref_low": low if ref_style in ("same_line", "next_line") else None,
        "ref_high": high if ref_style in ("same_line", "next_line") else None,
        "ref_style": ref_style,
        "flag": flag,
        "section": section,
        "specimen": metric.specimen,
        "loinc_code": metric.loinc_code,
        "is_abnormal": want_abnormal,
        "box_ids": [],
    }
    return row_ctx, obs


def _sample_qual_dict(
    spec: dict[str, Any],
    row_id: str,
    page_num: int,
    want_positive: bool,
    rng: random.Random,
) -> tuple[dict[str, Any], dict[str, Any]]:
    text_val = rng.choice(spec["positive_values"] if want_positive else spec["negative_values"])
    row_ctx = {
        "name": spec["name"],
        "display_val": text_val,
        "unit": spec["unit"] or "",
        "raw_ref": spec["normal_ref"],
        "ref_lines": [spec["normal_ref"]],
        "method": "Microscopy" if spec["unit"] == "/hpf" else "Dipstick",
        "flag": None,
        "is_abnormal": want_positive,
    }
    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": spec["name"],
        "value": None,
        "text_value": text_val,
        "unit": spec["unit"],
        "raw_ref": spec["normal_ref"],
        "ref_low": None,
        "ref_high": None,
        "ref_style": "same_line",
        "flag": None,
        "section": spec["section"],
        "specimen": spec["specimen"],
        "loinc_code": spec["loinc_code"],
        "is_abnormal": want_positive,
        "box_ids": [],
    }
    return row_ctx, obs


def build_heterogeneous_doc_spec(
    *,
    mode: str,
    catalog: list[CatalogMetric],
    rng: random.Random,
    next_quant_abn: Any,
    next_qual_pos: Any,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[int], list[list[tuple[str, str, str | None, bool, bool, str | None]]]]:
    """Build pages context, observations, negative pages, and span labels for one multi-page mode.

    Each span tuple is ``(text, role, row_id, is_row_anchor, is_section, section_id)``.
    """
    pages_ctx: list[dict[str, Any]] = []
    observations: list[dict[str, Any]] = []
    negative_pages: list[int] = []
    page_spans: list[list[tuple[str, str, str | None, bool, bool, str | None]]] = []
    row_counter = 0

    def _pick(k: int) -> list[CatalogMetric]:
        return rng.sample(catalog, k=min(k, len(catalog)))

    def _row_id(pnum: int) -> str:
        nonlocal row_counter
        rid = f"p{pnum}_r{row_counter}"
        row_counter += 1
        return rid

    def _obs_spans(
        row_ctx: dict[str, Any],
        rid: str,
        sec_id: str | None,
        col_order: tuple[str, ...],
    ) -> list[tuple[str, str, str | None, bool, bool, str | None]]:
        out: list[tuple[str, str, str | None, bool, bool, str | None]] = []
        val_role = "text_value" if row_ctx.get("is_qual") else "value"
        for col in col_order:
            if col == "name":
                out.append((row_ctx["name"], "test_name", rid, True, False, sec_id))
            elif col == "value":
                out.append((str(row_ctx["display_val"]), val_role, rid, False, False, None))
            elif col == "value_with_flag":
                out.append((str(row_ctx["display_val"]), val_role, rid, False, False, None))
                if row_ctx.get("flag"):
                    out.append((str(row_ctx["flag"]), "flag", rid, False, False, None))
            elif col == "flag":
                if row_ctx.get("flag"):
                    out.append((str(row_ctx["flag"]), "flag", rid, False, False, None))
            elif col == "unit":
                if row_ctx.get("unit"):
                    out.append((str(row_ctx["unit"]), "unit", rid, False, False, None))
            elif col == "raw_ref":
                raw_ref = row_ctx.get("raw_ref")
                if raw_ref:
                    role = "noise" if str(raw_ref).startswith("*Refer") else "ref_range"
                    out.append((str(raw_ref), role, rid if role == "ref_range" else None, False, False, None))
            elif col == "ref_lines":
                lines = row_ctx.get("ref_lines") or ([row_ctx["raw_ref"]] if row_ctx.get("raw_ref") else [])
                for idx_ln, ln in enumerate(lines):
                    role = "noise" if str(ln).startswith("*Refer") else ("ref_range" if idx_ln == 0 else "ref_range_cont")
                    out.append((str(ln), role, rid if role != "noise" else None, False, False, None))
            elif col == "method":
                if row_ctx.get("method"):
                    out.append((str(row_ctx["method"]), "method", rid, False, False, None))
            elif col == "method_prefixed":
                if row_ctx.get("method"):
                    out.append((f"METHOD : {row_ctx['method']}", "method", rid, False, False, None))
        return out

    apollo_hdr = ("Test Name Result Unit Bio. Ref. Interval Method", "column_header", None, False, False, None)
    apollo_cols = ("name", "value", "unit", "raw_ref", "method")
    agilus_hdr = ("Test Name Results Biological Reference Interval Units", "column_header", None, False, False, None)
    agilus_cols = ("name", "method_prefixed", "value_with_flag", "ref_lines", "unit")
    agilus_cols_single_ref = ("name", "method_prefixed", "value", "raw_ref", "unit")
    pe4_hdr = ("TEST NAME TECHNOLOGY VALUE UNITS", "column_header", None, False, False, None)
    pe4_cols = ("name", "method", "value", "unit")
    pe5_hdr = ("TEST NAME METHODOLOGY VALUE UNITS Bio. Ref. Interval.", "column_header", None, False, False, None)
    pe5_cols = ("name", "method", "value", "unit", "raw_ref")

    if mode == "apollo_multi_page":
        # Page 1: dense 5-col nested table with thousands separator and no Flag column.
        p1_spans: list[tuple[str, str, str | None, bool, bool, str | None]] = [
            ("DEPARTMENT OF HAEMATOLOGY", "section", None, False, True, "p1_dept"),
            apollo_hdr,
        ]
        p1_sections = []
        for s_title in ("COMPLETE BLOOD COUNT (CBC)", "DIFFERENTIAL COUNT"):
            sec_id = f"p1_{s_title.lower().replace(' ', '_')}"
            p1_spans.append((s_title, "section", None, False, True, sec_id))
            rows = []
            for m in _pick(4):
                rid = _row_id(1)
                rc, ob = _sample_quant_dict(m, rid, 1, s_title, "same_line", next_quant_abn(), rng, comma_thousands=True)
                rows.append(rc)
                observations.append(ob)
                p1_spans.extend(_obs_spans(rc, rid, sec_id, apollo_cols))
            p1_sections.append({"title": s_title, "rows": rows})
        pages_ctx.append({"page_number": 1, "archetype": "dense_5col_nested_method", "page_type": "results", "dept_heading": "DEPARTMENT OF HAEMATOLOGY", "sections": p1_sections})
        page_spans.append(p1_spans)

        # Page 2: single-test sparse page with multi-line name and multi-line unit.
        rid2 = _row_id(2)
        abn2 = next_quant_abn()
        val2 = 24 if abn2 else 11
        rc2 = {
            "name_line1": "ERYTHROCYTE SEDIMENTATION",
            "name_line2": "RATE (ESR)",
            "name": "ERYTHROCYTE SEDIMENTATION RATE (ESR)",
            "display_val": str(val2),
            "unit_line1": "mm at the",
            "unit_line2": "end of 1 hour",
            "unit": "mm at the end of 1 hour",
            "raw_ref": "0-15",
            "method": "Modified Westergren",
            "is_abnormal": abn2,
        }
        observations.append(
            {
                "row_id": rid2,
                "source_page": 2,
                "name": rc2["name"],
                "value": float(val2),
                "text_value": None,
                "unit": rc2["unit"],
                "raw_ref": "0-15",
                "ref_low": 0.0,
                "ref_high": 15.0,
                "ref_style": "same_line",
                "flag": None,
                "section": "DEPARTMENT OF HAEMATOLOGY",
                "specimen": "blood",
                "loinc_code": "4537-7",
                "is_abnormal": abn2,
                "box_ids": [],
            }
        )
        p2_spans = [
            ("DEPARTMENT OF HAEMATOLOGY", "section", None, False, True, "p2_dept"),
            apollo_hdr,
            (rc2["name_line1"], "test_name", rid2, True, False, "p2_dept"),
            (rc2["name_line2"], "test_name", rid2, False, False, None),
            (str(val2), "value", rid2, False, False, None),
            (rc2["unit_line1"], "unit", rid2, False, False, None),
            (rc2["unit_line2"], "unit", rid2, False, False, None),
            ("0-15", "ref_range", rid2, False, False, None),
            ("Modified Westergren", "method", rid2, False, False, None),
        ]
        pages_ctx.append({"page_number": 2, "archetype": "single_test_multiline_unit", "page_type": "results", "dept_heading": "DEPARTMENT OF HAEMATOLOGY", "rows": [rc2]})
        page_spans.append(p2_spans)

        # Page 3: panel + 4-col NCEP ATP III guideline matrix (repeated analyte names).
        p3_rows = []
        p3_spans: list[tuple[str, str, str | None, bool, bool, str | None]] = [
            ("DEPARTMENT OF BIOCHEMISTRY", "section", None, False, True, "p3_dept"),
            apollo_hdr,
        ]
        for m in _pick(4):
            rid = _row_id(3)
            rc, ob = _sample_quant_dict(m, rid, 3, "LIPID PROFILE", "same_line", next_quant_abn(), rng)
            p3_rows.append(rc)
            observations.append(ob)
            p3_spans.extend(_obs_spans(rc, rid, "p3_dept", apollo_cols))
        p3_spans.append(("Comment: Reference Interval as per guideline classification (non-patient table).", "noise", None, False, False, None))
        p3_spans.append(("Parameter Desirable Borderline High High Very High", "interpretation_table", None, False, False, None))
        g_rows = [
            {"param": "TOTAL CHOLESTEROL", "c1": "< 200", "c2": "200 - 239", "c3": ">= 240", "c4": ""},
            {"param": "TRIGLYCERIDES", "c1": "< 150", "c2": "150 - 199", "c3": "200 - 499", "c4": ">= 500"},
            {"param": "LDL CHOLESTEROL", "c1": "< 100", "c2": "130 - 159", "c3": "160 - 189", "c4": ">= 190"},
        ]
        for g in g_rows:
            p3_spans.append((f"{g['param']} {g['c1']} {g['c2']} {g['c3']} {g['c4']}", "interpretation_table", None, False, False, None))
        pages_ctx.append({"page_number": 3, "archetype": "panel_plus_4col_ncep_matrix", "page_type": "results", "dept_heading": "DEPARTMENT OF BIOCHEMISTRY", "rows": p3_rows, "guideline_rows": g_rows})
        page_spans.append(p3_spans)

        # Page 4: stacked mini-tables with repeated column headers.
        mini_tables = []
        p4_spans: list[tuple[str, str, str | None, bool, bool, str | None]] = [
            ("DEPARTMENT OF BIOCHEMISTRY", "section", None, False, True, "p4_dept"),
        ]
        for idx in range(3):
            p4_spans.append(apollo_hdr)
            m_rows = []
            for m in _pick(2):
                rid = _row_id(4)
                rc, ob = _sample_quant_dict(m, rid, 4, "BIOCHEMISTRY", "same_line", next_quant_abn(), rng)
                m_rows.append(rc)
                observations.append(ob)
                p4_spans.extend(_obs_spans(rc, rid, "p4_dept", apollo_cols))
            comment = "Clinical correlation advised for serum markers." if idx == 0 else None
            if comment:
                p4_spans.append((f"Comments:- {comment}", "noise", None, False, False, None))
            mini_tables.append({"rows": m_rows, "comment": comment})
        pages_ctx.append({"page_number": 4, "archetype": "stacked_mini_tables_repeated_headers", "page_type": "results", "dept_heading": "DEPARTMENT OF BIOCHEMISTRY", "mini_tables": mini_tables})
        page_spans.append(p4_spans)

        # Page 5: qualitative urinalysis panel.
        q_rows = []
        p5_spans: list[tuple[str, str, str | None, bool, bool, str | None]] = [
            ("DEPARTMENT OF CLINICAL PATHOLOGY", "section", None, False, True, "p5_dept"),
            apollo_hdr,
            ("COMPLETE URINE EXAMINATION", "section", None, False, True, "p5_urine"),
        ]
        for spec in rng.sample(QUALITATIVE_TESTS, k=4):
            rid = _row_id(5)
            rc, ob = _sample_qual_dict(spec, rid, 5, next_qual_pos(), rng)
            rc["is_qual"] = True
            q_rows.append(rc)
            observations.append(ob)
            p5_spans.extend(_obs_spans(rc, rid, "p5_urine", apollo_cols))
        p5_spans.append(("*** End Of Report ***", "noise", None, False, False, None))
        pages_ctx.append({"page_number": 5, "archetype": "qualitative_urinalysis_panel", "page_type": "results", "dept_heading": "DEPARTMENT OF CLINICAL PATHOLOGY", "sections": [{"title": "COMPLETE URINE EXAMINATION", "rows": q_rows}]})
        page_spans.append(p5_spans)

        # Negative pages: 1-line overflow, blank watermark page, legal terms page.
        negative_pages.extend([6, 7, 8])
        p6_body = "4. Associated index tests are interpreted together with clinical history."
        pages_ctx.append({"page_number": 6, "archetype": "comment_overflow_negative", "page_type": "interpretation", "dept_heading": "DEPARTMENT OF BIOCHEMISTRY", "body": p6_body})
        page_spans.append([("DEPARTMENT OF BIOCHEMISTRY", "section", None, False, True, "p6_dept"), (p6_body, "noise", None, False, False, None)])
        pages_ctx.append({"page_number": 7, "archetype": "blank_watermark_negative", "page_type": "disclaimer", "dept_heading": "DEPARTMENT OF BIOCHEMISTRY"})
        page_spans.append([("DEPARTMENT OF BIOCHEMISTRY", "section", None, False, True, "p7_dept"), ("ASSURED QUALITY", "noise", None, False, False, None)])
        p8_body = "1. Results are intended for qualified clinician review. 2. Values may vary across laboratories. 3. Not valid for medico-legal purposes."
        pages_ctx.append({"page_number": 8, "archetype": "terms_and_conditions_negative", "page_type": "disclaimer", "body": p8_body})
        page_spans.append([("TERMS AND CONDITIONS GOVERNING THIS REPORT", "noise", None, False, False, None), (p8_body, "noise", None, False, False, None)])

    elif mode == "agilus_srl_multi_page":
        # Page 1: unit-last column order + per-row METHOD : + inline High/Low flag.
        p1_spans = [agilus_hdr, ("BLOOD COUNTS, EDTA WHOLE BLOOD", "section", None, False, True, "p1_sec")]
        rows1 = []
        for m in _pick(6):
            rid = _row_id(1)
            rc, ob = _sample_quant_dict(m, rid, 1, "HAEMATOLOGY - CBC", "same_line", next_quant_abn(), rng, with_inline_flag=True)
            rows1.append(rc)
            observations.append(ob)
            p1_spans.extend(_obs_spans(rc, rid, "p1_sec", agilus_cols))
        pages_ctx.append({"page_number": 1, "archetype": "unit_last_inline_method_flag", "page_type": "results", "sections": [{"title": "BLOOD COUNTS, EDTA WHOLE BLOOD", "rows": rows1}]})
        page_spans.append(p1_spans)

        # Page 2: orphaned METHOD continuation + qualitative peripheral smear + numeric prose.
        p2_spans = [("METHOD : CALCULATED", "method", None, False, False, None), agilus_hdr]
        rows2 = []
        for spec in rng.sample(QUALITATIVE_TESTS, k=2):
            rid = _row_id(2)
            rc, ob = _sample_qual_dict(spec, rid, 2, next_qual_pos(), rng)
            rc["is_qual"] = True
            rows2.append(rc)
            observations.append(ob)
            p2_spans.extend(_obs_spans(rc, rid, None, agilus_cols_single_ref))
        interp = "Mentzer index >13 and RDW-CV >14 suggest iron deficiency; pregnancy trimester ranges differ (0-48 mm/hr)."
        p2_spans.append(("Interpretation(s)", "noise", None, False, False, None))
        p2_spans.append((interp, "noise", None, False, False, None))
        pages_ctx.append({"page_number": 2, "archetype": "continuation_orphan_method_smear", "page_type": "results", "rows": rows2, "interp_text": interp})
        page_spans.append(p2_spans)

        # Page 3: multi-line stratified ranges inside Bio. Ref. Interval column.
        p3_spans = [agilus_hdr]
        rows3 = []
        for m in _pick(4):
            rid = _row_id(3)
            rc, ob = _sample_quant_dict(m, rid, 3, "BIOCHEMISTRY - LIPID", "multi_line", next_quant_abn(), rng, with_inline_flag=True)
            rows3.append(rc)
            observations.append(ob)
            p3_spans.extend(_obs_spans(rc, rid, None, agilus_cols))
        p3_interp = "Guidelines summarize population risk categories; interpret with patient history."
        p3_spans.append(("Interpretation(s)", "noise", None, False, False, None))
        p3_spans.append((p3_interp, "noise", None, False, False, None))
        pages_ctx.append({"page_number": 3, "archetype": "multiline_stratified_ref_col", "page_type": "results", "rows": rows3, "interp_text": p3_interp})
        page_spans.append(p3_spans)

        # Negative pages: prose interpretation, risk matrix continuation, 2-col legal conditions.
        negative_pages.extend([4, 5, 6])
        p4_paras = [
            "Glycosylated hemoglobin reflects 6-8 week average glucose.",
            "Reference: Clinical Chemistry Textbook, 4th Edition, pp. 879-884.",
        ]
        pages_ctx.append({"page_number": 4, "archetype": "prose_only_interpretation_negative", "page_type": "interpretation", "paragraphs": p4_paras})
        page_spans.append([("Interpretation(s)", "noise", None, False, False, None)] + [(p, "noise", None, False, False, None) for p in p4_paras])
        g_rows = [
            {"c1": "Extreme Risk", "c2": "< 50", "c3": "< 80", "c4": "Consider therapy"},
            {"c1": "High Risk", "c2": "< 70", "c3": "< 100", "c4": "Monitor"},
            {"c1": "Moderate Risk", "c2": "< 100", "c3": "< 130", "c4": "Lifestyle"},
        ]
        pages_ctx.append({"page_number": 5, "archetype": "risk_matrix_continuation_negative", "page_type": "guideline_table", "guideline_rows": g_rows})
        p5_spans = [("Risk Group LDL-C (mg/dL) Non-HDL (mg/dL) Action", "interpretation_table", None, False, False, None)]
        for g in g_rows:
            p5_spans.append((f"{g['c1']} {g['c2']} {g['c3']} {g['c4']}", "interpretation_table", None, False, False, None))
        page_spans.append(p5_spans)
        p6_left = "1. Sample presumed to match requisition form. 2. Turnaround subject to lab schedules."
        p6_right = "3. Not valid for medico-legal purposes. 4. Consult registered physician."
        pages_ctx.append({"page_number": 6, "archetype": "conditions_two_col_negative", "page_type": "disclaimer", "col_left": p6_left, "col_right": p6_right})
        page_spans.append([
            ("CONDITIONS OF LABORATORY TESTING & REPORTING", "noise", None, False, False, None),
            (p6_left, "noise", None, False, False, None),
            (p6_right, "noise", None, False, False, None),
        ])

    else:
        # pharmeasy_thyrocare_multi_page: intra-doc switching between 4-col and 5-col layouts!
        negative_pages.extend([1, 2, 8])
        pages_ctx.append({"page_number": 1, "archetype": "cover_negative", "page_type": "cover"})
        page_spans.append([])

        summary_items = [
            {"panel": "HbA1c", "status": "Ready"},
            {"panel": "LIPID PROFILE", "status": "Ready"},
            {"panel": "LIVER FUNCTION TESTS", "status": "Ready"},
            {"panel": "VITAMIN D TOTAL", "status": "Ready"},
        ]
        pages_ctx.append(
            {
                "page_number": 2,
                "archetype": "availability_summary_negative",
                "page_type": "summary",
                "summary_items": summary_items,
            }
        )
        p2_spans = [
            ("Report Availability Summary", "noise", None, False, False, None),
            ("TEST DETAILS REPORT STATUS", "column_header", None, False, False, None),
        ]
        for item in summary_items:
            p2_spans.append((f"{item['panel']} {item['status']}", "noise", None, False, False, None))
        page_spans.append(p2_spans)

        # Page 3: 4-col with two-box guideline cards under row.
        rid3 = _row_id(3)
        m3 = _pick(1)[0]
        rc3, ob3 = _sample_quant_dict(m3, rid3, 3, "METABOLIC", "multi_line", next_quant_abn(), rng)
        p3_variant = rng.randint(0, 2)
        if p3_variant == 0:
            card_left = ["Below 5.7% : Normal", "5.7% - 6.4% : Prediabetic", ">=6.5% : Diabetic"]
            card_right = ["Below 6.5% : Good Control", "6.5% - 7% : Fair Control", ">8% : Poor Control"]
            card_left_title = "As per ADA Guidelines"
            card_right_title = "Guidance For Known Diabetics"
        elif p3_variant == 1:
            card_left = ["Deficiency : <=20 ng/ml || Insufficiency : 21-29 ng/ml", "Sufficiency : >= 30 ng/ml || Toxicity : >100 ng/ml"]
            card_right = ["Clinical interpretation", "Repeat testing advised"]
            card_left_title = "Reference Interpretation"
            card_right_title = "Monitoring Notes"
        else:
            card_left = ["< 1.00 - Low Risk", "1.00 - 3.00 - Average Risk", "> 3.00 - High Risk"]
            card_right = [">= 90 : Normal", "60 - 89 : Mild Decrease", "<15 : Kidney Failure"]
            card_left_title = "Risk Categories"
            card_right_title = "Stage Classification"
        rc3.update(
            {
                "card_left_title": card_left_title,
                "card_left": card_left,
                "card_right_title": card_right_title,
                "card_right": card_right,
                "method_note": "Fully automated HPLC assay",
            }
        )
        ob3["raw_ref"] = " / ".join(card_left)
        observations.append(ob3)
        pages_ctx.append({"page_number": 3, "archetype": "four_col_two_box_guideline_cards", "page_type": "results", "rows": [rc3]})
        p3_spans = [pe4_hdr] + _obs_spans(rc3, rid3, None, pe4_cols)
        p3_spans.append(("Bio. Ref. Interval. :", "noise", None, False, False, None))
        p3_spans.append((rc3["card_left_title"], "ref_condition", rid3, False, False, None))
        for idx_ln, ln in enumerate(card_left):
            p3_spans.append((ln, "ref_range" if idx_ln == 0 else "ref_range_cont", rid3, False, False, None))
        p3_spans.append((rc3["card_right_title"], "interpretation_table", None, False, False, None))
        for ln in card_right:
            p3_spans.append((ln, "interpretation_table", None, False, False, None))
        p3_spans.append((f"Method : {rc3['method_note']}", "method", rid3, False, False, None))
        page_spans.append(p3_spans)

        # Page 4: 4-col single-test age/sex ref block + Clinical Significance prose.
        rid4 = _row_id(4)
        m4 = _pick(1)[0]
        rc4, ob4 = _sample_quant_dict(m4, rid4, 4, "INFLAMMATION", "multi_line", next_quant_abn(), rng)
        p4_ref_lines = rng.choice(
            (
                ["<50 yr : Male: 0-15 Female: 0-20", ">50 yr : Male: 0-20 Female: 0-30"],
                ["Deficiency : <=20 ng/ml || Insufficiency : 21-29 ng/ml", "Sufficiency : >= 30 ng/ml || Toxicity : >100 ng/ml"],
                ["< 1.00 - Low Risk", "1.00 - 3.00 - Average Risk", "> 3.00 - High Risk"],
                ["> = 90 : Normal", "60 - 89 : Mild Decrease", "45 - 59 : Mild to Moderate Decrease"],
            )
        )
        p4_interp = "Non-specific marker; interpret alongside clinical history and repeat testing."
        p4_method_note = "Automated kinetic method"
        ob4["raw_ref"] = " / ".join(p4_ref_lines)
        observations.append(ob4)
        pages_ctx.append(
            {
                "page_number": 4,
                "archetype": "four_col_single_test_age_sex_ref",
                "page_type": "results",
                "rows": [rc4],
                "ref_lines": p4_ref_lines,
                "interp_text": p4_interp,
                "method_note": p4_method_note,
            }
        )
        p4_spans = [pe4_hdr] + _obs_spans(rc4, rid4, None, pe4_cols)
        p4_spans.append(("Bio. Ref. Interval. :-", "noise", None, False, False, None))
        for idx_ln, ln in enumerate(p4_ref_lines):
            p4_spans.append((ln, "ref_range" if idx_ln == 0 else "ref_range_cont", rid4, False, False, None))
        p4_spans.append((f"Clinical Significance: {p4_interp}", "noise", None, False, False, None))
        p4_spans.append((f"Method:- {p4_method_note}", "method", rid4, False, False, None))
        page_spans.append(p4_spans)

        # Page 5: switches to 5-col inline ref table + bottom 4-panel horizontal NCEP grid!
        rows5 = []
        p5_spans = [pe5_hdr]
        for m in _pick(4):
            rid = _row_id(5)
            rc, ob = _sample_quant_dict(m, rid, 5, "LIPID PROFILE", "same_line", next_quant_abn(), rng)
            rows5.append(rc)
            observations.append(ob)
            p5_spans.extend(_obs_spans(rc, rid, None, pe5_cols))
        four_boxes = [
            {"title": "TOTAL CHOL", "lines": ["DESIRABLE <200", "HIGH >240"]},
            {"title": "HDL", "lines": ["LOW <40", "HIGH >60"]},
            {"title": "LDL", "lines": ["OPTIMAL <100", "HIGH 160-189"]},
            {"title": "TRIGLYCERIDES", "lines": ["NORMAL <150", "HIGH 200-499"]},
        ]
        for bx in four_boxes:
            p5_spans.append((f"{bx['title']} {' '.join(bx['lines'])}", "interpretation_table", None, False, False, None))
        p5_legend = "CHOL - Enzymatic; LDL - Direct measure."
        p5_spans.append((f"Method : {p5_legend}", "method", None, False, False, None))
        pages_ctx.append({"page_number": 5, "archetype": "five_col_inline_ref_ncep_bottom", "page_type": "results", "rows": rows5, "four_boxes": four_boxes, "method_legend": p5_legend})
        page_spans.append(p5_spans)

        # Page 6: switches BACK to 4-col stacked below-row ref sheets!
        rows6 = []
        p6_spans = [pe4_hdr]
        for m in _pick(3):
            rid = _row_id(6)
            rc, ob = _sample_quant_dict(m, rid, 6, "IRON STUDIES", "next_line", next_quant_abn(), rng)
            rc["method_note"] = "Spectrophotometric assay"
            rows6.append(rc)
            observations.append(ob)
            p6_spans.extend(_obs_spans(rc, rid, None, pe4_cols))
            p6_spans.append(("Bio. Ref. Interval. :", "noise", None, False, False, None))
            p6_spans.append((rc["raw_ref"], "ref_range", rid, False, False, None))
            p6_spans.append((f"Method : {rc['method_note']}", "method", rid, False, False, None))
        pages_ctx.append({"page_number": 6, "archetype": "four_col_stacked_below_row_ref", "page_type": "results", "rows": rows6})
        page_spans.append(p6_spans)

        # Page 7: 4-col single-test + bordered 2-col guideline table + end marker.
        rid7 = _row_id(7)
        m7 = _pick(1)[0]
        rc7, ob7 = _sample_quant_dict(m7, rid7, 7, "GLUCOSE", "multi_line", next_quant_abn(), rng)
        g7 = [
            {"category": "Normal", "cutoff": "70 to 100 mg/dL"},
            {"category": "Prediabetes", "cutoff": "100 to 125 mg/dL"},
            {"category": "Diabetes", "cutoff": "126 mg/dL or higher"},
        ]
        ob7["raw_ref"] = " / ".join(f"{g['category']} {g['cutoff']}" for g in g7)
        observations.append(ob7)
        pages_ctx.append({"page_number": 7, "archetype": "four_col_single_test_guideline_table", "page_type": "results", "rows": [rc7], "guideline_rows": g7})
        p7_spans = [pe4_hdr] + _obs_spans(rc7, rid7, None, pe4_cols)
        p7_spans.append(("Bio. Ref. Interval. :-", "noise", None, False, False, None))
        p7_spans.append(("Category Range", "noise", None, False, False, None))
        for idx_g, g in enumerate(g7):
            role_g = "ref_range" if idx_g == 0 else "ref_range_cont"
            p7_spans.append((f"{g['category']} {g['cutoff']}", role_g, rid7, False, False, None))
        p7_spans.append(("~~ End of report ~~", "noise", None, False, False, None))
        page_spans.append(p7_spans)

        # Page 8: rounded-box Conditions / Explanations / Suggestions.
        p8_cond = "Reported results are for referring physician review. Not valid for medico-legal purposes."
        p8_expl = "SCT: Collection Time; SRT: Receiving Time; RRT: Releasing Time; Reference Range: 95% normal interval."
        p8_sugg = "Abnormal values require clinical reconfirmation before treatment."
        pages_ctx.append(
            {
                "page_number": 8,
                "archetype": "conditions_rounded_boxes_negative",
                "page_type": "disclaimer",
                "conditions": p8_cond,
                "explanations": p8_expl,
                "suggestions": p8_sugg,
            }
        )
        page_spans.append([
            ("CONDITIONS OF REPORTING", "noise", None, False, False, None),
            (p8_cond, "noise", None, False, False, None),
            ("EXPLANATIONS", "noise", None, False, False, None),
            (p8_expl, "noise", None, False, False, None),
            ("SUGGESTIONS", "noise", None, False, False, None),
            (p8_sugg, "noise", None, False, False, None),
        ])

    return pages_ctx, observations, negative_pages, page_spans
