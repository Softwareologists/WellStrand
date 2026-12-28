"""Extra English real-mirrored layout builders (monospace, 3-visit cumulative, EU 2-col, non-lab negative docs)."""

from __future__ import annotations

import random
from typing import Any

from synth.content_sources import QUALITATIVE_TESTS, UCUM_DISPLAY_VARIANTS, CatalogMetric

EXTRA_LAYOUT_MODES = (
    "fixed_width_monospace",
    "cumulative_3visit",
    "compact_two_col_eu",
    "non_lab_negative_doc",
)

SpanTuple = tuple[str, str, str | None, bool, bool, str | None]


def _fmt_num(val: float, decimal_sep: str, decimals: int = 2) -> str:
    s = f"{val:.{decimals}f}".rstrip("0").rstrip(".") if decimals > 0 else f"{val:.0f}"
    return s.replace(".", ",") if decimal_sep == "," else s


def _pick_unit(metric: CatalogMetric, unit_system: str, rng: random.Random) -> str:
    base = (
        metric.si_unit
        if unit_system == "si" and metric.si_unit
        else (metric.conventional_unit or metric.canonical_unit)
    )
    return rng.choice(UCUM_DISPLAY_VARIANTS.get(base, (base,)))


def _make_quant_row(
    metric: CatalogMetric,
    *,
    row_id: str,
    page_num: int,
    section: str,
    decimal_sep: str,
    unit_system: str,
    want_abnormal: bool,
    rng: random.Random,
    with_flag: bool = False,
    with_lab_code: bool = False,
    prior_count: int = 0,
    ref_style: str = "same_line",
) -> tuple[dict[str, Any], dict[str, Any]]:
    name = rng.choice(metric.aliases) if (metric.aliases and rng.random() < 0.35) else metric.canonical_name
    unit = _pick_unit(metric, unit_system, rng)
    low = metric.default_ref_low if metric.default_ref_low is not None else 10.0
    high = metric.default_ref_high if metric.default_ref_high is not None else 100.0
    if high <= low:
        high = low + 20.0
    span = high - low

    flag: str | None = None
    if want_abnormal:
        if rng.random() < 0.5:
            val = round(high + span * rng.uniform(0.1, 0.5), 2)
            flag = rng.choice(("High", "H", "*")) if with_flag else None
            disp = f">{_fmt_num(val, decimal_sep)}" if rng.random() < 0.15 else _fmt_num(val, decimal_sep)
        else:
            val = round(max(0.1, low - span * rng.uniform(0.1, 0.45)), 2)
            flag = rng.choice(("Low", "L", "*")) if with_flag else None
            disp = f"<{_fmt_num(val, decimal_sep)}" if rng.random() < 0.15 else _fmt_num(val, decimal_sep)
    else:
        val = round(low + span * rng.uniform(0.15, 0.85), 2)
        disp = _fmt_num(val, decimal_sep)

    prev1 = _fmt_num(round(max(0.1, val * rng.uniform(0.82, 1.18)), 2), decimal_sep) if prior_count >= 1 else ""
    prev2 = _fmt_num(round(max(0.1, val * rng.uniform(0.80, 1.22)), 2), decimal_sep) if prior_count >= 2 else ""

    if ref_style == "none":
        raw_ref = None
        ref_disp = "Not Estab."
        ref_low_out: float | None = None
        ref_high_out: float | None = None
    else:
        low_s = _fmt_num(low, decimal_sep)
        high_s = _fmt_num(high, decimal_sep)
        raw_ref = f"{low_s}-{high_s}" if decimal_sep == "," else f"{low_s} - {high_s}"
        ref_disp = raw_ref
        ref_low_out = low
        ref_high_out = high

    row_ctx = {
        "lab_code": f"{rng.randint(1, 99):02d}" if with_lab_code else "",
        "name": name,
        "display_val": disp,
        "prev1": prev1,
        "prev2": prev2,
        "flag": flag,
        "unit": unit,
        "raw_ref": ref_disp,
        "has_real_ref": raw_ref is not None,
        "is_abnormal": want_abnormal,
        "is_qual": False,
    }
    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": name,
        "value": val,
        "text_value": None,
        "unit": unit,
        "raw_ref": raw_ref,
        "ref_low": ref_low_out,
        "ref_high": ref_high_out,
        "ref_style": ref_style,
        "flag": flag,
        "section": section,
        "specimen": metric.specimen,
        "loinc_code": metric.loinc_code,
        "is_abnormal": want_abnormal,
        "box_ids": [],
    }
    return row_ctx, obs


def _make_qual_row(
    spec: dict[str, Any],
    *,
    row_id: str,
    page_num: int,
    want_positive: bool,
    rng: random.Random,
    with_flag: bool = False,
    with_lab_code: bool = False,
    prior_count: int = 0,
) -> tuple[dict[str, Any], dict[str, Any]]:
    text_val = rng.choice(spec["positive_values"] if want_positive else spec["negative_values"])
    flag = rng.choice(("High", "*")) if (want_positive and with_flag) else None
    unit = spec["unit"] or ""
    prev1 = rng.choice(spec["negative_values"]) if prior_count >= 1 else ""
    prev2 = rng.choice(spec["negative_values"]) if prior_count >= 2 else ""

    row_ctx = {
        "lab_code": f"{rng.randint(1, 99):02d}" if with_lab_code else "",
        "name": spec["name"],
        "display_val": text_val,
        "prev1": prev1,
        "prev2": prev2,
        "flag": flag,
        "unit": unit,
        "raw_ref": spec["normal_ref"],
        "has_real_ref": True,
        "is_abnormal": want_positive,
        "is_qual": True,
    }
    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": spec["name"],
        "value": None,
        "text_value": text_val,
        "unit": unit or None,
        "raw_ref": spec["normal_ref"],
        "ref_low": None,
        "ref_high": None,
        "ref_style": "same_line",
        "flag": flag,
        "section": spec["section"],
        "specimen": spec["specimen"],
        "loinc_code": spec["loinc_code"],
        "is_abnormal": want_positive,
        "box_ids": [],
    }
    return row_ctx, obs


def build_extra_doc_spec(
    *,
    mode: str,
    catalog: list[CatalogMetric],
    profile: dict[str, Any],
    rng: random.Random,
    next_quant_abn: Any,
    next_qual_pos: Any,
    include_negative_page: bool = True,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[int], list[list[SpanTuple]]]:
    """Build English-only pages, observations, negative pages, and exact DOM-ordered spans."""
    decimal_sep = profile.get("decimal_sep", ".")
    unit_system = profile.get("unit_system", "conventional")
    pages_ctx: list[dict[str, Any]] = []
    observations: list[dict[str, Any]] = []
    negative_pages: list[int] = []
    page_spans: list[list[SpanTuple]] = []
    row_counter = 0

    def _rid(pnum: int) -> str:
        nonlocal row_counter
        rid = f"p{pnum}_r{row_counter}"
        row_counter += 1
        return rid

    if mode == "non_lab_negative_doc":
        neg_kind = rng.choice(("medical_invoice", "patient_registration", "discharge_prescription"))
        if neg_kind == "medical_invoice":
            items = [
                {"code": "80053", "desc": "Comprehensive Metabolic Panel", "qty": "1", "unit_fee": "$42.00", "amount": "$42.00"},
                {"code": "85025", "desc": "Complete Blood Count Automated", "qty": "1", "unit_fee": "$28.50", "amount": "$28.50"},
                {"code": "36415", "desc": "Venipuncture Specimen Collection", "qty": "1", "unit_fee": "$12.00", "amount": "$12.00"},
                {"code": "84443", "desc": "Thyroid Stimulating Assay", "qty": "1", "unit_fee": "$36.00", "amount": "$36.00"},
            ]
            note = "This is an itemized billing invoice and contains no diagnostic patient values."
            ctx = {
                "page_number": 1,
                "page_type": "disclaimer",
                "neg_kind": neg_kind,
                "org_name": "Metro Billing Services",
                "org_subtitle": "Patient Financial Statements",
                "doc_title": "ITEMIZED INVOICE",
                "line_items": items,
                "subtotal": "$118.50",
                "tax": "$0.00",
                "total": "$118.50",
                "note": note,
            }
            sp: list[SpanTuple] = [
                (ctx["org_name"], "lab_name", None, False, False, None),
                (ctx["org_subtitle"], "header", None, False, False, None),
                (ctx["doc_title"], "report_title", None, False, False, None),
                ("Date:", "report_date", None, False, False, None),
                ("Itemized Statement of Services", "noise", None, False, False, None),
                ("Code Description Qty Unit Fee Amount", "column_header", None, False, False, None),
            ]
            for it in items:
                sp.append((f"{it['code']} {it['desc']} {it['qty']} {it['unit_fee']} {it['amount']}", "noise", None, False, False, None))
            sp.extend([
                ("Subtotal: $118.50", "noise", None, False, False, None),
                ("Tax: $0.00", "noise", None, False, False, None),
                ("Amount Due: $118.50", "noise", None, False, False, None),
                (note, "noise", None, False, False, None),
            ])
        elif neg_kind == "patient_registration":
            fields = [
                "Emergency Contact: Authorized Family Representative",
                "Insurance Plan: Standard PPO Group Coverage (ID REDACTED)",
                "Consent: I authorize routine specimen collection and electronic report delivery.",
                "Allergies Reported: None disclosed on intake.",
            ]
            note = "Administrative intake record only; no laboratory test results are included."
            ctx = {
                "page_number": 1,
                "page_type": "cover",
                "neg_kind": neg_kind,
                "org_name": "Harbor Outpatient Clinic",
                "org_subtitle": "Patient Registration Desk",
                "doc_title": "REGISTRATION FORM",
                "fields": fields,
                "note": note,
            }
            sp = [
                (ctx["org_name"], "lab_name", None, False, False, None),
                (ctx["org_subtitle"], "header", None, False, False, None),
                (ctx["doc_title"], "report_title", None, False, False, None),
                ("Date:", "report_date", None, False, False, None),
                ("Patient Intake and Consent Form", "noise", None, False, False, None),
            ] + [(f, "noise", None, False, False, None) for f in fields] + [(note, "noise", None, False, False, None)]
        else:
            meds = [
                {"name": "Metformin Hydrochloride", "dose": "500 mg", "freq": "Twice daily", "days": "30 days"},
                {"name": "Atorvastatin Calcium", "dose": "10 mg", "freq": "Once nightly", "days": "30 days"},
                {"name": "Lisinopril Oral Tablet", "dose": "5 mg", "freq": "Once morning", "days": "30 days"},
            ]
            note = "Follow up in 6 weeks with primary physician. Prescription instructions are not laboratory results."
            ctx = {
                "page_number": 1,
                "page_type": "interpretation",
                "neg_kind": neg_kind,
                "org_name": "Oakridge Medical Center",
                "org_subtitle": "Outpatient Clinic Summary",
                "doc_title": "DISCHARGE PRESCRIPTION",
                "meds": meds,
                "note": note,
            }
            sp = [
                (ctx["org_name"], "lab_name", None, False, False, None),
                (ctx["org_subtitle"], "header", None, False, False, None),
                (ctx["doc_title"], "report_title", None, False, False, None),
                ("Date:", "report_date", None, False, False, None),
                ("Discharge Summary and Prescription", "noise", None, False, False, None),
                ("Medication Dose Frequency Duration", "column_header", None, False, False, None),
            ]
            for rx in meds:
                sp.append((f"{rx['name']} {rx['dose']} {rx['freq']} {rx['days']}", "noise", None, False, False, None))
            sp.append((note, "noise", None, False, False, None))
        pages_ctx.append(ctx)
        negative_pages.append(1)
        page_spans.append(sp)
        return pages_ctx, observations, negative_pages, page_spans

    if mode == "fixed_width_monospace":
        show_prev = rng.random() < 0.5
        selected_q = rng.sample(catalog, k=min(10, len(catalog)))
        selected_ql = rng.sample(QUALITATIVE_TESTS, k=2)
        grouped: dict[str, list[tuple[str, Any]]] = {}
        for m in selected_q:
            grouped.setdefault(m.panel_name, []).append(("quant", m))
        for ql in selected_ql:
            grouped.setdefault(ql["section"], []).append(("qual", ql))

        sections_ctx = []
        p1_spans: list[SpanTuple] = []
        hdr_text = "Code Test Result Previous Flag Units Reference Interval" if show_prev else "Code Test Result Flag Units Reference Interval"
        for s_title, items in grouped.items():
            sec_id = f"p1_{s_title.lower().replace(' ', '_')}"
            p1_spans.append((s_title, "section", None, False, True, sec_id))
            p1_spans.append((hdr_text, "column_header", None, False, False, None))
            rows = []
            for kind, item in items:
                rid = _rid(1)
                if kind == "quant":
                    rc, ob = _make_quant_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        section=s_title,
                        decimal_sep=decimal_sep,
                        unit_system=unit_system,
                        want_abnormal=next_quant_abn(),
                        rng=rng,
                        with_flag=True,
                        with_lab_code=True,
                        prior_count=1 if show_prev else 0,
                        ref_style="none" if rng.random() < 0.15 else "same_line",
                    )
                else:
                    rc, ob = _make_qual_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        want_positive=next_qual_pos(),
                        rng=rng,
                        with_flag=True,
                        with_lab_code=True,
                        prior_count=1 if show_prev else 0,
                    )
                rows.append(rc)
                observations.append(ob)
                p1_spans.append((rc["lab_code"], "noise", None, False, False, None))
                p1_spans.append((rc["name"], "test_name", rid, True, False, sec_id))
                p1_spans.append((rc["display_val"], "text_value" if rc["is_qual"] else "value", rid, False, False, None))
                if show_prev and rc["prev1"]:
                    p1_spans.append((rc["prev1"], "previous_value", rid, False, False, None))
                if rc["flag"]:
                    p1_spans.append((rc["flag"], "flag", rid, False, False, None))
                if rc["unit"]:
                    p1_spans.append((rc["unit"], "unit", rid, False, False, None))
                p1_spans.append((rc["raw_ref"], "ref_range" if rc["has_real_ref"] else "noise", rid if rc["has_real_ref"] else None, False, False, None))
            sections_ctx.append({"title": s_title, "rows": rows})
        fn = "Reference intervals are age and sex adjusted. Flags indicate values outside expected limits."
        p1_spans.append((fn, "noise", None, False, False, None))
        pages_ctx.append({"page_number": 1, "page_type": "results", "show_prev": show_prev, "sections": sections_ctx, "footnote": fn})
        page_spans.append(p1_spans)

    elif mode == "cumulative_3visit":
        prior1_date = "06/15/2025"
        prior2_date = "12/10/2024"
        selected_q = rng.sample(catalog, k=min(10, len(catalog)))
        selected_ql = rng.sample(QUALITATIVE_TESTS, k=2)
        grouped = {}
        for m in selected_q:
            grouped.setdefault(m.panel_name, []).append(("quant", m))
        for ql in selected_ql:
            grouped.setdefault(ql["section"], []).append(("qual", ql))

        sections_ctx = []
        p1_spans = []
        hdr_text = f"Test Name Current {prior1_date} {prior2_date} Unit Reference Range"
        for s_title, items in grouped.items():
            sec_id = f"p1_{s_title.lower().replace(' ', '_')}"
            p1_spans.append((s_title, "section", None, False, True, sec_id))
            p1_spans.append((hdr_text, "column_header", None, False, False, None))
            rows = []
            for kind, item in items:
                rid = _rid(1)
                if kind == "quant":
                    rc, ob = _make_quant_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        section=s_title,
                        decimal_sep=decimal_sep,
                        unit_system=unit_system,
                        want_abnormal=next_quant_abn(),
                        rng=rng,
                        prior_count=2,
                    )
                else:
                    rc, ob = _make_qual_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        want_positive=next_qual_pos(),
                        rng=rng,
                        prior_count=2,
                    )
                rows.append(rc)
                observations.append(ob)
                p1_spans.append((rc["name"], "test_name", rid, True, False, sec_id))
                p1_spans.append((rc["display_val"], "text_value" if rc["is_qual"] else "value", rid, False, False, None))
                p1_spans.append((rc["prev1"], "previous_value", rid, False, False, None))
                p1_spans.append((rc["prev2"], "previous_value", rid, False, False, None))
                if rc["unit"]:
                    p1_spans.append((rc["unit"], "unit", rid, False, False, None))
                p1_spans.append((rc["raw_ref"], "ref_range", rid, False, False, None))
            sections_ctx.append({"title": s_title, "rows": rows})
        fn = "Prior visit columns are historical trends and should not overwrite current observations."
        p1_spans.append((fn, "noise", None, False, False, None))
        pages_ctx.append(
            {
                "page_number": 1,
                "page_type": "results",
                "prior1_date": prior1_date,
                "prior2_date": prior2_date,
                "sections": sections_ctx,
                "footnote": fn,
            }
        )
        page_spans.append(p1_spans)

    else:
        # compact_two_col_eu: mirrors compact EU/RU/ES/DE/AT A4 geometry filled with 100% English content.
        selected_q = rng.sample(catalog, k=min(10, len(catalog)))
        selected_ql = rng.sample(QUALITATIVE_TESTS, k=2)
        grouped = {}
        for m in selected_q:
            grouped.setdefault(m.panel_name, []).append(("quant", m))
        for ql in selected_ql:
            grouped.setdefault(ql["section"], []).append(("qual", ql))

        all_sections = []
        for s_title, items in grouped.items():
            rows = []
            for kind, item in items:
                rid = _rid(1)
                if kind == "quant":
                    rc, ob = _make_quant_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        section=s_title,
                        decimal_sep=decimal_sep,
                        unit_system=unit_system,
                        want_abnormal=next_quant_abn(),
                        rng=rng,
                    )
                else:
                    rc, ob = _make_qual_row(
                        item,
                        row_id=rid,
                        page_num=1,
                        want_positive=next_qual_pos(),
                        rng=rng,
                    )
                rows.append((rid, rc))
                observations.append(ob)
            all_sections.append({"title": s_title, "rows": [r for _, r in rows], "_rids": [rid for rid, _ in rows]})

        mid = max(1, (len(all_sections) + 1) // 2)
        columns = [all_sections[:mid], all_sections[mid:]]
        p1_spans = []
        for col_secs in columns:
            for sec in col_secs:
                sec_id = f"p1_{sec['title'].lower().replace(' ', '_')}"
                p1_spans.append((sec["title"], "section", None, False, True, sec_id))
                p1_spans.append(("Test Value Unit Ref", "column_header", None, False, False, None))
                for rid, rc in zip(sec["_rids"], sec["rows"]):
                    p1_spans.append((rc["name"], "test_name", rid, True, False, sec_id))
                    p1_spans.append((rc["display_val"], "text_value" if rc["is_qual"] else "value", rid, False, False, None))
                    if rc["unit"]:
                        p1_spans.append((rc["unit"], "unit", rid, False, False, None))
                    p1_spans.append((rc["raw_ref"], "ref_range", rid, False, False, None))
        for sec in all_sections:
            sec.pop("_rids", None)
        fn = "International template geometry rendered in English with standardized reference ranges."
        p1_spans.append((fn, "noise", None, False, False, None))
        pages_ctx.append({"page_number": 1, "page_type": "results", "columns": columns, "footnote": fn})
        page_spans.append(p1_spans)

    if include_negative_page:
        negative_pages.append(2)
        if rng.random() < 0.5:
            g_rows = [
                {"category": "Optimal", "cutoff": "< 100 mg/dL", "action": "Routine screening"},
                {"category": "Borderline", "cutoff": "100 - 129 mg/dL", "action": "Lifestyle review"},
                {"category": "Elevated", "cutoff": ">= 160 mg/dL", "action": "Clinical follow-up"},
            ]
            p2_spans: list[SpanTuple] = [
                ("Reference Risk Cutoffs (Non-Patient Data)", "interpretation_table", None, False, False, None),
                ("Category Threshold Action", "interpretation_table", None, False, False, None),
            ]
            for g in g_rows:
                p2_spans.append((f"{g['category']} {g['cutoff']} {g['action']}", "interpretation_table", None, False, False, None))
            pages_ctx.append({"page_number": 2, "page_type": "guideline_table", "heading": "Reference Risk Cutoffs (Non-Patient Data)", "guideline_rows": g_rows})
            page_spans.append(p2_spans)
        else:
            paras = [
                "Quality control checks passed for all analytical runs included in this report.",
                "Interpret laboratory values alongside clinical symptoms and prior diagnostic records.",
            ]
            pages_ctx.append({"page_number": 2, "page_type": "interpretation", "heading": "Laboratory Methodology & Notes", "paragraphs": paras})
            page_spans.append([("Laboratory Methodology & Notes", "noise", None, False, False, None)] + [(p, "noise", None, False, False, None) for p in paras])

    return pages_ctx, observations, negative_pages, page_spans
