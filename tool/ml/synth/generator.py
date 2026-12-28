"""Balanced synthetic lab report generator mirroring real report layout profiles."""

from __future__ import annotations

import json
import os
import random
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import jinja2
import weasyprint

from real_data.pdfium_runner import extract_pdf_boxes_batch
from synth.content_sources import (
    QUALITATIVE_TESTS,
    UCUM_DISPLAY_VARIANTS,
    CatalogMetric,
    load_enriched_english_catalog,
    load_metric_catalog,
)
from synth.extra_modes import build_extra_doc_spec
from synth.multipage_modes import MULTI_PAGE_MODES, build_heterogeneous_doc_spec
from synth.template_profiler import DEFAULT_FALLBACK_PROFILES

TEMPLATES_DIR = Path(__file__).resolve().parent / "templates"
FONTS = (
    "Liberation Sans, DejaVu Sans, Arial, sans-serif",
    "Liberation Serif, DejaVu Serif, Georgia, serif",
    "Liberation Mono, DejaVu Sans Mono, monospace",
)
FLAGS_HIGH = ("H", "High", "↑", "*")
FLAGS_LOW = ("L", "Low", "↓", "*")
NEGATIVE_PAGE_TYPES = ("cover", "summary", "interpretation", "guideline_table", "disclaimer")
REF_STYLES = ("same_line", "next_line", "multi_line", "none")

ENGLISH_LAB_NAMES = (
    "Metro Clinical Diagnostics",
    "Heartland Reference Lab",
    "Pacific BioLabs",
    "PrimeCare Pathology Lab",
    "Apex Diagnostic Centre",
    "Thames Wellness Diagnostics",
    "Northern Biomarker Clinic",
    "Southern Cross Pathology",
    "Harbour Clinical Lab",
    "North Regional Diagnostics",
    "Central Biomedical Laboratory",
    "Continental Clinical Pathology",
)

LAB_NAMES_BY_COUNTRY = {
    "US": ("Metro Clinical Diagnostics", "Heartland Reference Lab", "Pacific BioLabs"),
    "IN": ("PrimeCare Pathology Lab", "Apex Diagnostic Centre", "Surya Clinical Labs"),
    "GB": ("Thames Wellness Diagnostics", "Northern Biomarker Clinic"),
    "MY": ("Selangor Medical Pathology", "Straits Diagnostics Lab"),
    "AU": ("Southern Cross Pathology", "Harbour Clinical Lab"),
    "DE": ("Laborverbund Nord GmbH", "Diagnostikzentrum Süd"),
    "FR": ("Laboratoire Central Biologie", "Biomédical Provence"),
}

COLUMN_HEADERS_BY_LANG = {
    "en": ("TEST NAME", "RESULT", "FLAG", "UNIT", "REFERENCE INTERVAL"),
    "de": ("UNTERSUCHUNG", "ERGEBNIS", "F", "EINHEIT", "REFERENZBEREICH"),
    "fr": ("ANALYSE", "RÉSULTAT", "F", "UNITÉ", "VALEURS DE RÉFÉRENCE"),
}


@dataclass
class SpanLabel:
    text: str
    role: str
    row_id: str | None = None
    is_row_anchor: bool = False
    is_section: bool = False
    section_id: str | None = None


def _render_html_to_pdf(task: tuple[str, str]) -> str:
    """Top-level picklable worker for parallel WeasyPrint PDF rendering."""
    html, pdf_path = task
    weasyprint.HTML(string=html).write_pdf(pdf_path)
    return pdf_path


def _fmt_num(val: float, decimal_sep: str, decimals: int = 2) -> str:
    s = f"{val:.{decimals}f}".rstrip("0").rstrip(".") if decimals > 0 else f"{val:.0f}"
    if decimal_sep == ",":
        return s.replace(".", ",")
    return s


def _fmt_date(rng: random.Random, fmt: str) -> tuple[str, str]:
    year = rng.randint(2023, 2026)
    month = rng.randint(1, 12)
    day = rng.randint(1, 28)
    iso = f"{year:04d}-{month:02d}-{day:02d}"
    if fmt == "MM/DD/YYYY":
        return iso, f"{month:02d}/{day:02d}/{year:04d}"
    if fmt == "DD.MM.YYYY":
        return iso, f"{day:02d}.{month:02d}.{year:04d}"
    return iso, f"{day:02d}/{month:02d}/{year:04d}"


def _pick_metric_name(metric: CatalogMetric, language: str, rng: random.Random) -> str:
    if language != "en" and language in metric.extra_variants and rng.random() < 0.85:
        return rng.choice(metric.extra_variants[language])
    if metric.aliases and rng.random() < 0.45:
        alias = rng.choice(metric.aliases)
        return alias if any(c.isupper() for c in alias) else alias.title()
    return metric.canonical_name


def _pick_unit(metric: CatalogMetric, unit_system: str, rng: random.Random) -> str:
    base = (
        metric.si_unit
        if unit_system == "si" and metric.si_unit
        else (metric.conventional_unit or metric.canonical_unit)
    )
    variants = UCUM_DISPLAY_VARIANTS.get(base, (base,))
    return rng.choice(variants)


def _generate_quant_row(
    *,
    metric: CatalogMetric,
    row_id: str,
    page_num: int,
    section_id: str,
    section_title: str,
    profile: dict[str, Any],
    language: str,
    ref_style: str,
    want_abnormal: bool,
    include_prev: bool,
    include_method: bool,
    rng: random.Random,
) -> tuple[dict[str, Any], dict[str, Any], list[SpanLabel]]:
    dec = profile["decimal_sep"]
    unit = _pick_unit(metric, profile["unit_system"], rng)
    name = _pick_metric_name(metric, language, rng)

    low = metric.default_ref_low if metric.default_ref_low is not None else 10.0
    high = metric.default_ref_high if metric.default_ref_high is not None else 100.0
    if high <= low:
        high = low + 20.0
    span = high - low

    flag: str | None = None
    value: float | None
    display_val: str
    text_val: str | None = None
    if want_abnormal:
        mode = rng.choice(("low", "high", "censored_high", "censored_low"))
        if mode == "low":
            value = round(max(0.1, low - span * rng.uniform(0.1, 0.45)), 2)
            flag = rng.choice(FLAGS_LOW)
            display_val = _fmt_num(value, dec)
        elif mode == "high":
            value = round(high + span * rng.uniform(0.1, 0.55), 2)
            flag = rng.choice(FLAGS_HIGH)
            display_val = _fmt_num(value, dec)
        elif mode == "censored_high":
            value = round(high + span * rng.uniform(0.2, 0.6), 2)
            flag = rng.choice(FLAGS_HIGH)
            display_val = f">{_fmt_num(value, dec)}"
        else:
            value = round(max(0.05, low * 0.5), 2)
            flag = rng.choice(FLAGS_LOW)
            display_val = f"<{_fmt_num(value, dec)}"
    else:
        value = round(low + span * rng.uniform(0.15, 0.85), 2)
        display_val = _fmt_num(value, dec)

    prev_str: str | None = None
    if include_prev and value is not None:
        prev_val = round(max(0.1, value * rng.uniform(0.85, 1.15)), 2)
        prev_str = _fmt_num(prev_val, dec)

    low_s = _fmt_num(low, dec)
    high_s = _fmt_num(high, dec)
    raw_ref: str | None
    ref_low_out: float | None = low
    ref_high_out: float | None = high
    sub_lines: list[dict[str, str]] = []
    ref_cell_text = ""

    if ref_style == "same_line":
        raw_ref = f"{low_s} - {high_s}"
        ref_cell_text = raw_ref
    elif ref_style == "next_line":
        raw_ref = f"{low_s} - {high_s}"
        sub_lines.append({"text": f"Ref. Range: {raw_ref}"})
    elif ref_style == "multi_line":
        raw_ref = f"{low_s} - {high_s}"
        sub_lines.append({"text": f"Adult Male: {low_s} - {high_s}"})
        alt_low = _fmt_num(max(0.1, low * 0.9), dec)
        alt_high = _fmt_num(high * 0.95, dec)
        sub_lines.append({"text": f"Adult Female: {alt_low} - {alt_high}"})
    else:
        raw_ref = None
        ref_low_out = None
        ref_high_out = None
        ref_cell_text = "Not Estab." if rng.random() < 0.5 else ""

    if include_method:
        sub_lines.append({"text": f"Method: {rng.choice(('Spectrophotometry', 'Immunoassay', 'Enzymatic', 'Photometric'))}"})

    cells = [
        {"text": name, "css_class": ""},
        {"text": display_val, "css_class": "flag-abn" if want_abnormal else ""},
        {"text": flag or "", "css_class": "flag-abn" if flag else ""},
        {"text": unit, "css_class": ""},
        {"text": ref_cell_text, "css_class": ""},
    ]
    if include_prev:
        cells.insert(2, {"text": prev_str or "", "css_class": ""})

    spans = [
        SpanLabel(text=name, role="test_name", row_id=row_id, is_row_anchor=True, section_id=section_id),
        SpanLabel(text=display_val, role="value", row_id=row_id),
    ]
    if prev_str:
        spans.append(SpanLabel(text=prev_str, role="previous_value", row_id=row_id))
    if flag:
        spans.append(SpanLabel(text=flag, role="flag", row_id=row_id))
    spans.append(SpanLabel(text=unit, role="unit", row_id=row_id))
    if ref_cell_text:
        spans.append(
            SpanLabel(
                text=ref_cell_text,
                role="ref_range" if ref_style != "none" else "noise",
                row_id=row_id if ref_style != "none" else None,
            )
        )
    for sub in sub_lines:
        if sub["text"].startswith("Method:"):
            spans.append(SpanLabel(text=sub["text"], role="method", row_id=row_id))
        elif sub["text"].startswith("Adult Female:"):
            spans.append(SpanLabel(text=sub["text"], role="ref_range_cont", row_id=row_id))
        elif sub["text"].startswith("Adult Male:"):
            spans.append(SpanLabel(text=sub["text"], role="ref_condition", row_id=row_id))
        else:
            spans.append(SpanLabel(text=sub["text"], role="ref_range", row_id=row_id))

    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": name,
        "value": value,
        "text_value": text_val,
        "unit": unit,
        "raw_ref": raw_ref,
        "ref_low": ref_low_out,
        "ref_high": ref_high_out,
        "ref_style": ref_style,
        "flag": flag,
        "section": section_title,
        "specimen": metric.specimen,
        "loinc_code": metric.loinc_code,
        "is_abnormal": want_abnormal,
        "box_ids": [],
    }
    return {"cells": cells, "sub_lines": sub_lines}, obs, spans


def _generate_qual_row(
    *,
    spec: dict[str, Any],
    row_id: str,
    page_num: int,
    section_id: str,
    want_positive: bool,
    include_prev: bool,
    rng: random.Random,
) -> tuple[dict[str, Any], dict[str, Any], list[SpanLabel]]:
    name = spec["name"]
    text_val = rng.choice(spec["positive_values"] if want_positive else spec["negative_values"])
    flag = rng.choice(FLAGS_HIGH) if want_positive else None
    unit = spec["unit"] or ""
    raw_ref = spec["normal_ref"]

    cells = [
        {"text": name, "css_class": ""},
        {"text": text_val, "css_class": "flag-abn" if want_positive else ""},
        {"text": flag or "", "css_class": "flag-abn" if flag else ""},
        {"text": unit, "css_class": ""},
        {"text": raw_ref, "css_class": ""},
    ]
    if include_prev:
        prev_val = rng.choice(spec["negative_values"])
        cells.insert(2, {"text": prev_val, "css_class": ""})
    else:
        prev_val = None

    spans = [
        SpanLabel(text=name, role="test_name", row_id=row_id, is_row_anchor=True, section_id=section_id),
        SpanLabel(text=text_val, role="text_value", row_id=row_id),
    ]
    if prev_val:
        spans.append(SpanLabel(text=prev_val, role="previous_value", row_id=row_id))
    if flag:
        spans.append(SpanLabel(text=flag, role="flag", row_id=row_id))
    if unit:
        spans.append(SpanLabel(text=unit, role="unit", row_id=row_id))
    spans.append(SpanLabel(text=raw_ref, role="ref_range", row_id=row_id))

    obs = {
        "row_id": row_id,
        "source_page": page_num,
        "name": name,
        "value": None,
        "text_value": text_val,
        "unit": unit or None,
        "raw_ref": raw_ref,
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
    return {"cells": cells, "sub_lines": []}, obs, spans


def _align_boxes_to_spans(
    blocks: list[dict[str, Any]],
    spans: list[SpanLabel],
    page_width: float,
    page_height: float,
) -> tuple[list[dict[str, Any]], dict[str, list[int]], float]:
    """Align PDFium text boxes to ground-truth semantic spans deterministically."""
    token_stream: list[list[Any]] = []
    for sp in spans:
        for tok in sp.text.split():
            norm = tok.strip(".,:;()").lower()
            if norm:
                token_stream.append([norm, sp])

    cursor = 0
    matched_count = 0
    anchor_box_by_row: dict[str, int] = {}
    section_box_by_id: dict[str, int] = {}
    box_ids_by_row: dict[str, list[int]] = {}
    aligned_boxes: list[dict[str, Any]] = []

    for blk in blocks:
        raw_text = str(blk["text"])
        # PDFium emits \x02 for soft-hyphen line breaks inside WeasyPrint cells.
        norm_blk = raw_text.replace("\x02", "-").strip(".,:;()").lower()
        top = float(blk["top"])
        matched_span: SpanLabel | None = None

        if norm_blk:
            # Prefer exact match at cursor, then delimiter-bounded prefix at cursor
            # (prevents '1,' or '%' from skipping forward to a later '1' or '%').
            if cursor < len(token_stream):
                cur_tok, cur_sp = token_stream[cursor]
                if norm_blk == cur_tok:
                    matched_span = cur_sp
                    cursor += 1
                elif (
                    len(norm_blk) < len(cur_tok)
                    and cur_tok.startswith(norm_blk)
                    and (
                        norm_blk.endswith(("/", "-"))
                        or cur_tok[len(norm_blk)] in ",/-{(."
                        or len(norm_blk) >= 2
                    )
                ):
                    matched_span = cur_sp
                    remainder = cur_tok[len(norm_blk) :].lstrip(".,:;()")
                    if remainder:
                        token_stream[cursor][0] = remainder
                    else:
                        cursor += 1

            if matched_span is None:
                window_end = min(len(token_stream), cursor + 18)
                for j in range(cursor + 1, window_end):
                    tok_norm, sp = token_stream[j]
                    if norm_blk == tok_norm:
                        matched_span = sp
                        cursor = j + 1
                        break

            if matched_span is None:
                prefix_end = min(len(token_stream), cursor + 6)
                for j in range(cursor + 1, prefix_end):
                    tok_norm, sp = token_stream[j]
                    allow_prefix = (
                        norm_blk.endswith(("/", "-"))
                        or (len(norm_blk) >= 2 and ("/" in tok_norm or "-" in tok_norm))
                    )
                    if allow_prefix and len(norm_blk) < len(tok_norm) and tok_norm.startswith(norm_blk):
                        matched_span = sp
                        remainder = tok_norm[len(norm_blk) :].lstrip(".,:;()")
                        if remainder:
                            token_stream[j][0] = remainder
                            cursor = j
                        else:
                            cursor = j + 1
                        break

        if matched_span is None:
            role = "header" if top < page_height * 0.14 else ("footer" if top > page_height * 0.90 else "noise")
            row_id = None
        else:
            matched_count += 1
            role = matched_span.role
            row_id = matched_span.row_id
            if matched_span.is_section and matched_span.section_id:
                section_box_by_id.setdefault(matched_span.section_id, int(blk["id"]))
            if matched_span.is_row_anchor and row_id:
                anchor_box_by_row.setdefault(row_id, int(blk["id"]))
            if row_id:
                box_ids_by_row.setdefault(row_id, []).append(int(blk["id"]))

        aligned_boxes.append(
            {
                "id": int(blk["id"]),
                "text": raw_text,
                "left": float(blk["left"]),
                "top": top,
                "right": float(blk["right"]),
                "bottom": float(blk["bottom"]),
                "role": role,
                "row_id": row_id,
                "head_box_id": None,
                "link_type": None,
                "_section_id": matched_span.section_id if matched_span else None,
            }
        )

    for b in aligned_boxes:
        sec_id = b.pop("_section_id", None)
        rid = b["row_id"]
        if rid and rid in anchor_box_by_row:
            anchor_id = anchor_box_by_row[rid]
            if b["id"] == anchor_id and sec_id and sec_id in section_box_by_id:
                b["head_box_id"] = section_box_by_id[sec_id]
                b["link_type"] = "row_to_section"
            elif b["id"] != anchor_id:
                b["head_box_id"] = anchor_id
                b["link_type"] = "cell_to_row"

    coverage = matched_count / len(blocks) if blocks else 1.0
    return aligned_boxes, box_ids_by_row, coverage


def _is_observation_complete(obs: dict[str, Any], box_by_id: dict[int, dict[str, Any]]) -> bool:
    b_ids = obs.get("box_ids") or []
    if not b_ids:
        return False
    roles = {box_by_id[bid]["role"] for bid in b_ids if bid in box_by_id}
    if "test_name" not in roles:
        return False
    expected_val_role = "text_value" if obs.get("value") is None else "value"
    if expected_val_role not in roles:
        return False
    if obs.get("unit") and "unit" not in roles:
        return False
    if obs.get("raw_ref") and not ({"ref_range", "ref_range_cont"} & roles):
        return False
    return True


def _pick_layout_route(doc_idx: int, profile: dict[str, Any]) -> str:
    style = profile["template_style"]
    if doc_idx % 12 == 11:
        return "non_lab_negative_doc"
    if style in MULTI_PAGE_MODES:
        return style
    # Route non-English real templates through English-filled compact 2-col / cumulative / standard layouts.
    if profile.get("language", "en") != "en":
        return ("compact_two_col_eu", "cumulative_3visit", "standard_report")[doc_idx % 3]
    if style == "us_fixed_width":
        return ("fixed_width_monospace", "standard_report", "cumulative_3visit")[doc_idx % 3]
    if style in {"au_compact_cumulative", "eu_comma_cumulative", "apac_bilingual_cumulative"}:
        return ("cumulative_3visit", "standard_report")[doc_idx % 2]
    return ("standard_report", "fixed_width_monospace", "cumulative_3visit", "compact_two_col_eu")[doc_idx % 4]


def _tuple_spans_to_labels(sp_tuples: list[tuple[str, str, str | None, bool, bool, str | None]]) -> list[SpanLabel]:
    return [
        SpanLabel(
            text=t_text,
            role=t_role,
            row_id=t_rid,
            is_row_anchor=t_anchor,
            is_section=t_is_sec,
            section_id=t_sec_id,
        )
        for t_text, t_role, t_rid, t_anchor, t_is_sec, t_sec_id in sp_tuples
    ]


_ADDRESS_STREETS = (
    "Park Road", "Station Layout", "Industrial Estate", "Lakeview Avenue",
    "Hospital Road", "Tech Park Phase 2", "Civic Plaza", "Central Square",
    "Main Boulevard", "University Way", "Harbour Drive", "Ring Road Sector 4",
)
_ADDRESS_BUILDINGS = (
    "Tower A, 3rd Floor", "Block B2, Suite 104", "Diagnostics Annex, Ground Floor",
    "Building 12, Unit 2F", "Plot 48, Wing C", "2nd Floor, Commerce House",
    "Medical Complex, Block D", "Floor 1, Blocks F1-F4",
)
_ADDRESS_CITIES = (
    "Bengaluru", "Kolkata", "Mumbai", "Pune", "Hyderabad", "Chennai", "Delhi",
    "Austin", "Chicago", "Seattle", "Boston", "London", "Manchester", "Sydney", "Melbourne",
)
_GUIDELINE_POOL: tuple[dict[str, Any], ...] = (
    {
        "title": "Lipid Guideline Cutoffs (Reference Only)",
        "rows": [
            {"category": "Desirable", "cutoff": "< 200 mg/dL", "note": "Optimal risk"},
            {"category": "Borderline High", "cutoff": "200 - 239 mg/dL", "note": "Monitor"},
            {"category": "High", "cutoff": ">= 240 mg/dL", "note": "Consult physician"},
        ],
    },
    {
        "title": "HbA1c Clinical Interpretation",
        "rows": [
            {"category": "Normal", "cutoff": "Below 5.7%", "note": "Non-diabetic"},
            {"category": "Prediabetes", "cutoff": "5.7 - 6.4%", "note": "Increased risk"},
            {"category": "Diabetes", "cutoff": ">= 6.5%", "note": "Confirm repeat"},
        ],
    },
    {
        "title": "Fasting Glucose Reference Categories",
        "rows": [
            {"category": "Normal", "cutoff": "< 100 mg/dL", "note": "Standard"},
            {"category": "Impaired Fasting", "cutoff": "100 - 125 mg/dL", "note": "Prediabetes"},
            {"category": "Diabetic Range", "cutoff": ">= 126 mg/dL", "note": "Evaluate clinically"},
        ],
    },
    {
        "title": "LDL Cholesterol Risk Tiers",
        "rows": [
            {"category": "Optimal", "cutoff": "< 100 mg/dL", "note": "Low risk"},
            {"category": "Near Optimal", "cutoff": "100 - 129 mg/dL", "note": "Average"},
            {"category": "Borderline High", "cutoff": "130 - 159 mg/dL", "note": "Lifestyle review"},
            {"category": "High", "cutoff": "160 - 189 mg/dL", "note": "Follow up"},
        ],
    },
    {
        "title": "25-OH Vitamin D Status",
        "rows": [
            {"category": "Deficiency", "cutoff": "< 20 ng/mL", "note": "Low"},
            {"category": "Insufficiency", "cutoff": "20 - 29 ng/mL", "note": "Suboptimal"},
            {"category": "Sufficiency", "cutoff": "30 - 100 ng/mL", "note": "Adequate"},
        ],
    },
    {
        "title": "Average Blood Glucose Control Guide",
        "rows": [
            {"category": "Good Control", "cutoff": "90 - 120 mg/dL", "note": "Target"},
            {"category": "Fair Control", "cutoff": "121 - 150 mg/dL", "note": "Monitor"},
            {"category": "Poor Control", "cutoff": "> 180 mg/dL", "note": "Review therapy"},
        ],
    },
    {
        "title": "ESR Reference Intervals by Age and Sex",
        "rows": [
            {"category": "<50 yr Male", "cutoff": "0 - 15 mm/hr", "note": "Westergren"},
            {"category": "<50 yr Female", "cutoff": "0 - 20 mm/hr", "note": "Westergren"},
            {"category": ">50 yr Male", "cutoff": "0 - 20 mm/hr", "note": "Westergren"},
            {"category": ">50 yr Female", "cutoff": "0 - 30 mm/hr", "note": "Westergren"},
        ],
    },
)


def _random_lab_address(rng: random.Random, country: str) -> str:
    bldg = rng.choice(_ADDRESS_BUILDINGS)
    street_no = rng.randint(10, 999)
    street = rng.choice(_ADDRESS_STREETS)
    city = rng.choice(_ADDRESS_CITIES)
    if country == "IN":
        postal = f"{rng.randint(110001, 799999)}"
    elif country in ("US", "DE", "FR"):
        postal = f"{rng.randint(10001, 98999)}"
    else:
        postal = f"{rng.randint(2000, 9999)}"
    if rng.random() < 0.55:
        phone = f"+{rng.randint(1, 91)}-{rng.randint(200, 999)}-{rng.randint(1000000, 9999999)}"
        return f"{bldg}, {street_no} {street}, {city} {postal} | Tel: {phone}"
    return f"{bldg}, {street_no} {street}, {city} - {postal}"


def _random_meta_rows(
    rng: random.Random,
    *,
    patient_name: str,
    patient_id: str,
    patient_dob: str,
    patient_sex: str,
    patient_age: int,
    physician_name: str,
    date_str: str,
) -> tuple[list[list[str]], list[tuple[str, str]]]:
    variant = rng.randint(0, 2)
    if variant == 0:
        rows = [
            [f"Patient: {patient_name}", f"DOB: {patient_dob}", f"Date Reported: {date_str}"],
            [f"Patient ID: {patient_id}", f"Sex/Age: {patient_sex}/{patient_age}", f"Ordering Physician: {physician_name}"],
        ]
        spans = [
            (rows[0][0], "patient_meta"), (rows[0][1], "patient_meta"), (rows[0][2], "report_date"),
            (rows[1][0], "patient_meta"), (rows[1][1], "patient_meta"), (rows[1][2], "patient_meta"),
        ]
    elif variant == 1:
        rows = [
            [f"Patient Name : {patient_name}", f"Age/Gender : {patient_age} Y 0 M 0 D /{patient_sex}", f"Collected : {date_str} 08:30AM"],
            [f"UHID/MR No : {patient_id}", f"Ref Doctor : {physician_name}", f"Reported : {date_str} 02:15PM"],
            [f"Visit ID : VIS-{rng.randint(100000, 999999)}", f"Center : Main Reference Lab", f"Status : Final Report"],
        ]
        spans = [
            (rows[0][0], "patient_meta"), (rows[0][1], "patient_meta"), (rows[0][2], "report_date"),
            (rows[1][0], "patient_meta"), (rows[1][1], "patient_meta"), (rows[1][2], "report_date"),
            (rows[2][0], "patient_meta"), (rows[2][1], "patient_meta"), (rows[2][2], "header"),
        ]
    else:
        rows = [
            [f"Name: {patient_name}", f"Age / Sex: {patient_age} YRS / {patient_sex}", f"Registered: {date_str} 07:45"],
            [f"Accession No: {patient_id}", f"Referred By: {physician_name}", f"Reported On: {date_str} 16:05"],
        ]
        spans = [
            (rows[0][0], "patient_meta"), (rows[0][1], "patient_meta"), (rows[0][2], "report_date"),
            (rows[1][0], "patient_meta"), (rows[1][1], "patient_meta"), (rows[1][2], "report_date"),
        ]
    return rows, spans


def _build_one_doc(
    *,
    doc_idx: int,
    total_count: int,
    profile: dict[str, Any],
    catalog: list[CatalogMetric],
    rng: random.Random,
    english_only: bool,
    template: jinja2.Template,
    mp_template: jinja2.Template,
    extra_template: jinja2.Template,
    pdf_dir: Path,
    next_q: Any,
    next_ql: Any,
    next_ref_style: Any,
    doc_prefix: str = "syn",
) -> dict[str, Any]:
    doc_id = f"{doc_prefix}_{doc_idx:05d}"
    country = profile["country"]
    language = "en" if english_only else profile["language"]
    style = profile["template_style"]
    route = _pick_layout_route(doc_idx, profile)
    if english_only:
        lab_name = rng.choice(ENGLISH_LAB_NAMES)
    else:
        lab_name = rng.choice(LAB_NAMES_BY_COUNTRY.get(country, ENGLISH_LAB_NAMES))

    report_title = rng.choice(
        (
            "Comprehensive Laboratory Report",
            "Diagnostic Pathology Report",
            "Blood & Biochemistry Panel",
            "Wellness Health Screening Report",
        )
    )
    iso_date, date_str = _fmt_date(rng, profile["date_format"])
    patient_name = f"SYNTH PATIENT {doc_idx + 1:05d}"
    patient_id = f"SYN-{100000 + doc_idx}"
    physician_name = f"Dr. Synth {doc_idx % 9 + 1}"
    patient_sex = "F" if doc_idx % 2 == 0 else "M"
    patient_age = rng.randint(19, 78)
    patient_dob = f"01/01/{2026 - patient_age}"
    accreditation_line = rng.choice(("ISO 15189 Accredited", "CAP/CLIA Certified", "NABL Accredited Lab"))
    footer_note = f"Report ID {patient_id} - Electronically Signed"
    pdf_path = pdf_dir / f"{doc_id}.pdf"
    split = "train" if doc_idx < round(total_count * 0.8) else "val"

    if route in MULTI_PAGE_MODES:
        pages_ctx, observations, negative_pages, raw_page_spans = build_heterogeneous_doc_spec(
            mode=route,
            catalog=catalog,
            rng=rng,
            next_quant_abn=next_q,
            next_qual_pos=next_ql,
        )
        mp_lab_address = _random_lab_address(rng, country)
        mp_footer_address = _random_lab_address(rng, country)
        page_spans: list[list[SpanLabel]] = []
        for p_idx, sp_tuples in enumerate(raw_page_spans):
            pnum = p_idx + 1
            p_ctx = pages_ctx[p_idx]
            if p_ctx["archetype"] == "cover_negative":
                sp_list = [
                    SpanLabel(text=lab_name, role="lab_name"),
                    SpanLabel(text=report_title, role="report_title"),
                    SpanLabel(text=f"Patient: {patient_name} ({patient_age}Y/{patient_sex})", role="patient_meta"),
                    SpanLabel(text=f"Date: {date_str}", role="report_date"),
                    SpanLabel(text="Report Status: Complete Final Report", role="noise"),
                ]
            else:
                sp_list = [
                    SpanLabel(text=lab_name, role="lab_name"),
                    SpanLabel(text=f"{accreditation_line} | {mp_lab_address}", role="header"),
                    SpanLabel(text=report_title, role="report_title"),
                    SpanLabel(text="Status: Final Report", role="header"),
                    SpanLabel(text=f"Patient Name: {patient_name}", role="patient_meta"),
                    SpanLabel(text=f"Age/Gender: {patient_age}Y/{patient_sex}", role="patient_meta"),
                    SpanLabel(text=f"Collected: {date_str} 08:30", role="report_date"),
                    SpanLabel(text=f"Patient ID: {patient_id}", role="patient_meta"),
                    SpanLabel(text=f"Ref. Doctor: {physician_name}", role="patient_meta"),
                    SpanLabel(text=f"Reported: {date_str} 14:20", role="report_date"),
                ]
            sp_list.extend(_tuple_spans_to_labels(sp_tuples))
            sp_list.append(SpanLabel(text=mp_footer_address, role="footer"))
            sp_list.append(SpanLabel(text=f"{lab_name} | Confidential Sample Report", role="footer"))
            sp_list.append(SpanLabel(text=physician_name, role="footer"))
            sp_list.append(SpanLabel(text=f"Page {pnum} of {len(raw_page_spans)}", role="footer"))
            page_spans.append(sp_list)

        render_ctx = {
            "language": language,
            "mode": route,
            "page_width_pt": profile["page_width"],
            "page_height_pt": profile["page_height"],
            "font_family": FONTS[doc_idx % len(FONTS)],
            "lab_name": lab_name,
            "report_title": report_title,
            "accreditation_line": accreditation_line,
            "lab_address": mp_lab_address,
            "footer_address": mp_footer_address,
            "patient_name": patient_name,
            "patient_age": patient_age,
            "patient_sex": patient_sex,
            "patient_id": patient_id,
            "physician_name": physician_name,
            "report_date_str": date_str,
            "pages": pages_ctx,
        }
        return {
            "doc_id": doc_id,
            "pdf_path": pdf_path,
            "profile": profile,
            "language": language,
            "route": route,
            "split": split,
            "lab_name": lab_name,
            "report_title": report_title,
            "iso_date": iso_date,
            "pages_ctx": pages_ctx,
            "page_spans": page_spans,
            "observations": observations,
            "negative_pages": negative_pages,
            "html": mp_template.render(**render_ctx),
            "retry_template": None,
            "render_ctx": None,
        }

    if route in {"fixed_width_monospace", "cumulative_3visit", "compact_two_col_eu", "non_lab_negative_doc"}:
        include_neg = doc_idx % 2 == 0
        pages_ctx, observations, negative_pages, raw_page_spans = build_extra_doc_spec(
            mode=route,
            catalog=catalog,
            profile=profile,
            rng=rng,
            next_quant_abn=next_q,
            next_qual_pos=next_ql,
            include_negative_page=include_neg,
        )
        page_spans = []
        for p_idx, sp_tuples in enumerate(raw_page_spans):
            pnum = p_idx + 1
            if route == "non_lab_negative_doc":
                sp_list = list(_tuple_spans_to_labels(sp_tuples))
                sp_list.insert(4, SpanLabel(text=date_str, role="report_date"))
                sp_list.insert(5, SpanLabel(text=f"Name: {patient_name}", role="patient_meta"))
                sp_list.insert(6, SpanLabel(text=f"Account ID: {patient_id}", role="patient_meta"))
                sp_list.insert(7, SpanLabel(text=f"Ref: {physician_name}", role="patient_meta"))
            else:
                sp_list = [
                    SpanLabel(text=lab_name, role="lab_name"),
                    SpanLabel(text=f"{accreditation_line} | Clinical Reference Laboratory", role="header"),
                    SpanLabel(text=report_title, role="report_title"),
                    SpanLabel(text="Final Report", role="header"),
                    SpanLabel(text=f"Patient: {patient_name}", role="patient_meta"),
                    SpanLabel(text=f"DOB: {patient_dob}", role="patient_meta"),
                    SpanLabel(text=f"Reported: {date_str}", role="report_date"),
                    SpanLabel(text=f"Patient ID: {patient_id}", role="patient_meta"),
                    SpanLabel(text=f"Sex/Age: {patient_sex}/{patient_age}", role="patient_meta"),
                    SpanLabel(text=f"Physician: {physician_name}", role="patient_meta"),
                ]
                sp_list.extend(_tuple_spans_to_labels(sp_tuples))
            sp_list.extend([
                SpanLabel(text=f"{lab_name} Confidential", role="footer"),
                SpanLabel(text=footer_note, role="footer"),
                SpanLabel(text=f"Page {pnum} of {len(raw_page_spans)}", role="footer"),
            ])
            page_spans.append(sp_list)

        render_ctx = {
            "mode": route,
            "page_width_pt": profile["page_width"],
            "page_height_pt": profile["page_height"],
            "font_family": FONTS[doc_idx % len(FONTS)],
            "base_font_pt": round(rng.uniform(6.6, 7.2), 1),
            "lab_name": lab_name,
            "report_title": report_title,
            "accreditation_line": accreditation_line,
            "patient_name": patient_name,
            "patient_dob": patient_dob,
            "report_date_str": date_str,
            "patient_id": patient_id,
            "patient_sex": patient_sex,
            "patient_age": patient_age,
            "physician_name": physician_name,
            "footer_note": footer_note,
            "pages": pages_ctx,
        }
        return {
            "doc_id": doc_id,
            "pdf_path": pdf_path,
            "profile": profile,
            "language": language,
            "route": route,
            "split": split,
            "lab_name": lab_name,
            "report_title": report_title,
            "iso_date": iso_date,
            "pages_ctx": pages_ctx,
            "page_spans": page_spans,
            "observations": observations,
            "negative_pages": negative_pages,
            "html": extra_template.render(**render_ctx),
            "retry_template": "extra",
            "render_ctx": render_ctx,
        }

    # Standard report.html.j2 path (with hardened layout & boilerplate diversity).
    include_prev = doc_idx % 3 == 0
    two_column = style == "eu_comma_two_col" or (doc_idx % 5 == 4)
    meta_at_bottom = rng.random() < 0.35
    lab_address = _random_lab_address(rng, country)
    footer_address = _random_lab_address(rng, country) if rng.random() < 0.70 else ""
    meta_rows, meta_span_pairs = _random_meta_rows(
        rng,
        patient_name=patient_name,
        patient_id=patient_id,
        patient_dob=patient_dob,
        patient_sex=patient_sex,
        patient_age=patient_age,
        physician_name=physician_name,
        date_str=date_str,
    )
    force_all_caps = rng.random() < 0.45
    base_headers = list(COLUMN_HEADERS_BY_LANG.get(language, COLUMN_HEADERS_BY_LANG["en"]))
    if include_prev:
        base_headers.insert(2, "PREVIOUS")

    page_plan: list[str] = []
    if doc_idx % 2 == 0:
        page_plan.append(NEGATIVE_PAGE_TYPES[doc_idx % 2])
    page_plan.append("results")
    if doc_idx % 3 != 0:
        page_plan.append(NEGATIVE_PAGE_TYPES[2 + (doc_idx % 3)])

    pages_ctx = []
    page_spans = []
    observations = []
    negative_pages = []
    row_counter = 0

    for p_idx, ptype in enumerate(page_plan):
        page_num = p_idx + 1
        spans: list[SpanLabel] = [
            SpanLabel(text=lab_name, role="lab_name"),
            SpanLabel(text=report_title, role="report_title"),
            SpanLabel(text=f"{lab_address} | {accreditation_line}", role="header"),
        ]
        if not meta_at_bottom:
            for txt, role in meta_span_pairs:
                spans.append(SpanLabel(text=txt, role=role))

        if ptype == "results":
            selected_quant = rng.sample(catalog, k=min(8, len(catalog)))
            selected_qual = rng.sample(QUALITATIVE_TESTS, k=2)

            sections_map: dict[str, list[tuple[str, Any, str]]] = {}
            for m in selected_quant:
                sec_id = f"p{page_num}_{m.panel_name.lower().replace(' ', '_')}"
                sections_map.setdefault(sec_id, []).append(("quant", m, m.panel_name))
            for q in selected_qual:
                sec_id = f"p{page_num}_qual"
                sections_map.setdefault(sec_id, []).append(("qual", q, q["section"]))

            sections_ctx: list[dict[str, Any]] = []
            for sec_id, items in sections_map.items():
                sec_title = items[0][2]
                spans.append(SpanLabel(text=sec_title, role="section", is_section=True, section_id=sec_id))
                for hdr in base_headers:
                    spans.append(SpanLabel(text=hdr, role="column_header"))
                rows_ctx: list[dict[str, Any]] = []
                for kind, item, s_title in items:
                    rid = f"p{page_num}_r{row_counter}"
                    row_counter += 1
                    if kind == "quant":
                        r_ctx, obs, r_spans = _generate_quant_row(
                            metric=item,
                            row_id=rid,
                            page_num=page_num,
                            section_id=sec_id,
                            section_title=s_title,
                            profile=profile,
                            language=language,
                            ref_style=next_ref_style(),
                            want_abnormal=next_q(),
                            include_prev=include_prev,
                            include_method=(row_counter % 4 == 0),
                            rng=rng,
                        )
                        if force_all_caps and r_ctx["cells"]:
                            r_ctx["cells"][0]["text"] = r_ctx["cells"][0]["text"].upper()
                            obs["name"] = obs["name"].upper()
                            for rs in r_spans:
                                if rs.role == "test_name":
                                    rs.text = rs.text.upper()
                    else:
                        r_ctx, obs, r_spans = _generate_qual_row(
                            spec=item,
                            row_id=rid,
                            page_num=page_num,
                            section_id=sec_id,
                            want_positive=next_ql(),
                            include_prev=include_prev,
                            rng=rng,
                        )
                    rows_ctx.append(r_ctx)
                    observations.append(obs)
                    spans.extend(r_spans)
                sections_ctx.append({"title": sec_title, "headers": base_headers, "rows": rows_ctx})

            guideline_tbl = None
            if doc_idx % 2 == 0:
                guideline_tbl = rng.choice(_GUIDELINE_POOL)
                spans.append(SpanLabel(text=guideline_tbl["title"], role="interpretation_table"))
                spans.append(SpanLabel(text="Category Cutoff", role="interpretation_table"))
                for g in guideline_tbl["rows"]:
                    spans.append(SpanLabel(text=g["category"], role="interpretation_table"))
                    spans.append(SpanLabel(text=g["cutoff"], role="interpretation_table"))

            interp_note = (
                rng.choice(
                    (
                        "Note: Interpret laboratory findings in conjunction with clinical history.",
                        "Assay performed on automated analyzer; critical values communicated immediately.",
                        "Clinical correlation recommended. Reference ranges may vary by age, sex, and pregnancy.",
                        "Please note that partial reproduction of this diagnostic report is strictly prohibited.",
                    )
                )
                if doc_idx % 2 == 1
                else None
            )
            if interp_note:
                spans.append(SpanLabel(text=interp_note, role="noise"))

            mid = max(1, len(sections_ctx) // 2)
            pages_ctx.append(
                {
                    "page_number": page_num,
                    "page_type": "results",
                    "two_column": two_column and len(sections_ctx) >= 2,
                    "columns": [sections_ctx[:mid], sections_ctx[mid:]],
                    "sections": sections_ctx,
                    "guideline_table": guideline_tbl,
                    "interp_note": interp_note,
                }
            )
        else:
            negative_pages.append(page_num)
            if ptype == "cover":
                heading = "Laboratory Report Summary Cover"
                body = "This report contains confidential clinical laboratory results for the patient listed above."
                spans.extend([
                    SpanLabel(text=heading, role="noise"),
                    SpanLabel(text=body, role="noise"),
                    SpanLabel(text="Report Status: Complete Final Report", role="noise"),
                    SpanLabel(text=f"QR VERIFY {patient_id}", role="noise"),
                ])
                pages_ctx.append({"page_number": page_num, "page_type": "cover", "heading": heading, "body": body})
            elif ptype == "summary":
                heading = "Report Availability Summary"
                items = [{"panel": "Hematology", "status": "Ready"}, {"panel": "Biochemistry", "status": "Ready"}]
                spans.append(SpanLabel(text=heading, role="noise"))
                spans.append(SpanLabel(text="Panel Status Reported", role="column_header"))
                for it in items:
                    spans.append(SpanLabel(text=f"{it['panel']} {it['status']} {date_str}", role="noise"))
                pages_ctx.append({"page_number": page_num, "page_type": "summary", "heading": heading, "summary_items": items})
            elif ptype == "guideline_table":
                guideline_tbl = rng.choice(_GUIDELINE_POOL)
                body = "The values below are published population thresholds and are not patient measurements."
                spans.append(SpanLabel(text=guideline_tbl["title"], role="interpretation_table"))
                spans.append(SpanLabel(text=body, role="noise"))
                spans.append(SpanLabel(text="Category Cutoff Interpretation", role="interpretation_table"))
                for g in guideline_tbl["rows"]:
                    spans.append(SpanLabel(text=f"{g['category']} {g['cutoff']} {g['note']}", role="interpretation_table"))
                pages_ctx.append({"page_number": page_num, "page_type": "guideline_table", "guideline_table": guideline_tbl, "body": body})
            elif ptype == "interpretation":
                heading = "Methodology & Clinical Notes"
                paras = [
                    "All assays were calibrated using traceable reference materials with daily internal QC.",
                    "Results outside reference intervals are flagged for physician review.",
                ]
                spans.append(SpanLabel(text=heading, role="noise"))
                for para in paras:
                    spans.append(SpanLabel(text=para, role="noise"))
                pages_ctx.append({"page_number": page_num, "page_type": "interpretation", "heading": heading, "paragraphs": paras})
            else:
                heading = "Conditions of Reporting & Disclaimer"
                body = "Samples were processed under standard laboratory quality procedures. Partial reproduction is prohibited."
                spans.extend([SpanLabel(text=heading, role="noise"), SpanLabel(text=body, role="noise")])
                pages_ctx.append({"page_number": page_num, "page_type": "disclaimer", "heading": heading, "body": body})

        if meta_at_bottom:
            for txt, role in meta_span_pairs:
                spans.append(SpanLabel(text=txt, role=role))
        if footer_address:
            spans.append(SpanLabel(text=footer_address, role="footer"))
        spans.extend(
            [
                SpanLabel(text=f"{lab_name} Confidential Report", role="footer"),
                SpanLabel(text=footer_note, role="footer"),
                SpanLabel(text=f"Page {page_num} of {len(page_plan)}", role="footer"),
            ]
        )
        page_spans.append(spans)

    render_ctx = {
        "language": language,
        "style": style,
        "page_width_pt": profile["page_width"],
        "page_height_pt": profile["page_height"],
        "margin_top_pt": rng.randint(18, 38),
        "margin_right_pt": rng.randint(16, 34),
        "margin_bottom_pt": rng.randint(18, 36),
        "margin_left_pt": rng.randint(16, 34),
        "font_family": FONTS[doc_idx % len(FONTS)],
        "base_font_pt": round(rng.uniform(6.2, 8.0), 1),
        "line_height": round(rng.uniform(1.06, 1.18), 2),
        "row_pad_pt": round(rng.uniform(0.8, 1.8), 1),
        "show_row_borders": doc_idx % 2 == 0,
        "lab_name": lab_name,
        "report_title": report_title,
        "lab_address": lab_address,
        "footer_address": footer_address,
        "meta_at_bottom": meta_at_bottom,
        "meta_rows": meta_rows,
        "accreditation_line": accreditation_line,
        "patient_name": patient_name,
        "patient_dob": patient_dob,
        "report_date_str": date_str,
        "patient_id": patient_id,
        "patient_sex": patient_sex,
        "patient_age": patient_age,
        "physician_name": physician_name,
        "footer_note": footer_note,
        "pages": pages_ctx,
    }
    return {
        "doc_id": doc_id,
        "pdf_path": pdf_path,
        "profile": profile,
        "language": language,
        "route": route,
        "split": split,
        "lab_name": lab_name,
        "report_title": report_title,
        "iso_date": iso_date,
        "pages_ctx": pages_ctx,
        "page_spans": page_spans,
        "observations": observations,
        "negative_pages": negative_pages,
        "html": template.render(**render_ctx),
        "retry_template": "standard",
        "render_ctx": render_ctx,
    }


def generate_synthetic_dataset(
    *,
    count: int = 12,
    seed: int = 42,
    out_dir: Path = Path("data/synthetic"),
    profiles_path: Path | None = None,
    keep_pdfs: bool = False,
    chunk_size: int = 200,
    workers: int | None = None,
    english_only: bool = True,
    max_extra_loinc: int = 1500,
    resume: bool = False,
    doc_prefix: str = "syn",
) -> dict[str, Any]:
    """Generate balanced synthetic lab reports mirroring real layout profiles in resumable chunks."""
    if workers is None:
        workers = min(8, os.cpu_count() or 4)
    if profiles_path and profiles_path.exists():
        profiles = json.loads(profiles_path.read_text(encoding="utf-8"))["profiles"]
    else:
        profiles = list(DEFAULT_FALLBACK_PROFILES)

    if english_only:
        catalog = load_enriched_english_catalog(max_extra_loinc=max_extra_loinc)
    else:
        catalog = [m for m in load_metric_catalog() if m.default_ref_low is not None or m.default_ref_high is not None]
    if not catalog:
        raise RuntimeError("Failed to load numeric metrics from metric catalog")

    env = jinja2.Environment(loader=jinja2.FileSystemLoader(str(TEMPLATES_DIR)), autoescape=True)
    template = env.get_template("report.html.j2")
    mp_template = env.get_template("multipage_heterogeneous.html.j2")
    extra_template = env.get_template("extra_layouts.html.j2")

    out_dir.mkdir(parents=True, exist_ok=True)
    pdf_dir = out_dir / "pdfs"
    pdf_dir.mkdir(parents=True, exist_ok=True)
    pages_out = out_dir / "pages.jsonl"
    reports_out = out_dir / "reports.jsonl"
    stats_out = out_dir / "stats.json"
    ckpt_path = out_dir / ".checkpoint.json"

    start_idx = 0
    role_counts: Counter[str] = Counter()
    page_type_counts: Counter[str] = Counter()
    ref_style_counts: Counter[str] = Counter()
    country_counts: Counter[str] = Counter()
    language_counts: Counter[str] = Counter()
    template_mode_counts: Counter[str] = Counter()
    quant_abn_counts: Counter[str] = Counter()
    qual_pos_counts: Counter[str] = Counter()
    coverage_sum = 0.0
    coverage_n = 0
    overflow_pages = 0
    incomplete_observations = 0
    orphan_row_cells = 0
    non_lab_negative_docs = 0

    if resume and ckpt_path.exists():
        ckpt = json.loads(ckpt_path.read_text(encoding="utf-8"))
        start_idx = int(ckpt["completed_docs"])
        role_counts.update(ckpt["role_counts"])
        page_type_counts.update(ckpt["page_type_counts"])
        ref_style_counts.update(ckpt["ref_style_counts"])
        country_counts.update(ckpt["country_counts"])
        language_counts.update(ckpt["language_counts"])
        template_mode_counts.update(ckpt["template_mode_counts"])
        quant_abn_counts.update(ckpt["quant_abn_counts"])
        qual_pos_counts.update(ckpt["qual_pos_counts"])
        coverage_sum = float(ckpt["coverage_sum"])
        coverage_n = int(ckpt["coverage_n"])
        overflow_pages = int(ckpt["overflow_pages"])
        incomplete_observations = int(ckpt["incomplete_observations"])
        orphan_row_cells = int(ckpt["orphan_row_cells"])
        non_lab_negative_docs = int(ckpt["non_lab_negative_docs"])
        print(f"Resuming synthetic run from doc {start_idx}/{count}", flush=True)
    else:
        pages_out.write_text("", encoding="utf-8")
        reports_out.write_text("", encoding="utf-8")
        if ckpt_path.exists():
            ckpt_path.unlink()

    toggle_q = [start_idx % 2 == 1]
    toggle_ql = [start_idx % 2 == 1]
    ref_cursor = [start_idx]

    def _next_q() -> bool:
        v = toggle_q[0]
        toggle_q[0] = not v
        return v

    def _next_ql() -> bool:
        v = toggle_ql[0]
        toggle_ql[0] = not v
        return v

    def _next_ref() -> str:
        s = REF_STYLES[ref_cursor[0] % len(REF_STYLES)]
        ref_cursor[0] += 1
        return s

    total_chunks = (max(0, count - start_idx) + chunk_size - 1) // chunk_size
    chunk_no = 0
    for c_start in range(start_idx, count, chunk_size):
        chunk_no += 1
        c_end = min(count, c_start + chunk_size)
        chunk_docs: list[dict[str, Any]] = []
        render_tasks: list[tuple[str, str]] = []
        for doc_idx in range(c_start, c_end):
            doc_rng = random.Random(seed * 1000003 + doc_idx)
            doc = _build_one_doc(
                doc_idx=doc_idx,
                total_count=count,
                profile=profiles[doc_idx % len(profiles)],
                catalog=catalog,
                rng=doc_rng,
                english_only=english_only,
                template=template,
                mp_template=mp_template,
                extra_template=extra_template,
                pdf_dir=pdf_dir,
                next_q=_next_q,
                next_ql=_next_ql,
                next_ref_style=_next_ref,
                doc_prefix=doc_prefix,
            )
            chunk_docs.append(doc)
            render_tasks.append((doc["html"], str(doc["pdf_path"])))
            doc.pop("html", None)

        if workers > 1 and len(render_tasks) > 1:
            with ProcessPoolExecutor(max_workers=workers) as pool:
                list(pool.map(_render_html_to_pdf, render_tasks))
        else:
            for task in render_tasks:
                _render_html_to_pdf(task)

        pdf_paths = [d["pdf_path"] for d in chunk_docs]
        extracted = extract_pdf_boxes_batch(pdf_paths)

        retry_tasks: list[tuple[str, str]] = []
        retry_docs: list[dict[str, Any]] = []
        for doc in chunk_docs:
            payload = extracted.get(doc["pdf_path"], {"error": "missing"})
            if "error" in payload:
                raise RuntimeError(f"PDFium extraction failed for {doc['doc_id']}: {payload['error']}")
            if len(payload["pages"]) != len(doc["pages_ctx"]):
                if doc["retry_template"] == "standard":
                    tight_ctx = dict(doc["render_ctx"])
                    tight_ctx.update(
                        margin_top_pt=18,
                        margin_right_pt=16,
                        margin_bottom_pt=18,
                        margin_left_pt=16,
                        base_font_pt=5.9,
                        line_height=1.03,
                        row_pad_pt=0.5,
                    )
                    retry_tasks.append((template.render(**tight_ctx), str(doc["pdf_path"])))
                    retry_docs.append(doc)
                elif doc["retry_template"] == "extra":
                    tight_ctx = dict(doc["render_ctx"])
                    tight_ctx.update(base_font_pt=5.8)
                    retry_tasks.append((extra_template.render(**tight_ctx), str(doc["pdf_path"])))
                    retry_docs.append(doc)
                else:
                    raise RuntimeError(
                        f"Page overflow in {doc['doc_id']} ({doc['route']}): expected {len(doc['pages_ctx'])}, got {len(payload['pages'])}"
                    )

        if retry_tasks:
            for task in retry_tasks:
                _render_html_to_pdf(task)
            retry_extracted = extract_pdf_boxes_batch([d["pdf_path"] for d in retry_docs])
            extracted.update(retry_extracted)
            for doc in retry_docs:
                payload = extracted[doc["pdf_path"]]
                if "error" in payload or len(payload["pages"]) != len(doc["pages_ctx"]):
                    raise RuntimeError(
                        f"Page overflow persisted for {doc['doc_id']} ({doc['route']}): "
                        f"expected {len(doc['pages_ctx'])}, got {len(payload.get('pages', []))}"
                    )

        chunk_cov_sum = 0.0
        chunk_cov_n = 0
        with pages_out.open("a", encoding="utf-8") as p_fh, reports_out.open("a", encoding="utf-8") as r_fh:
            for doc in chunk_docs:
                payload = extracted[doc["pdf_path"]]
                pages = payload["pages"]
                all_box_ids: dict[str, list[int]] = {}
                boxes_by_page: dict[int, dict[int, dict[str, Any]]] = {}
                profile = doc["profile"]
                country_counts[profile["country"]] += 1
                language_counts[doc["language"]] += 1
                template_mode_counts[doc["route"]] += 1
                if doc["route"] == "non_lab_negative_doc":
                    non_lab_negative_docs += 1

                for p_idx, page in enumerate(pages):
                    if p_idx >= len(doc["pages_ctx"]):
                        overflow_pages += 1
                        raise RuntimeError(
                            f"Unexpected overflow page in {doc['doc_id']}: expected {len(doc['pages_ctx'])}, got {len(pages)}"
                        )
                    p_ctx = doc["pages_ctx"][p_idx]
                    spans = doc["page_spans"][p_idx]
                    aligned_boxes, box_ids_by_row, cov = _align_boxes_to_spans(
                        page["blocks"],
                        spans,
                        float(page["width"]),
                        float(page["height"]),
                    )
                    coverage_sum += cov
                    coverage_n += 1
                    chunk_cov_sum += cov
                    chunk_cov_n += 1
                    all_box_ids.update(box_ids_by_row)
                    page_type_counts[p_ctx["page_type"]] += 1
                    pnum = int(page["page_number"])
                    p_map: dict[int, dict[str, Any]] = {}
                    for b in aligned_boxes:
                        role_counts[b["role"]] += 1
                        p_map[b["id"]] = b
                        if b["row_id"] is not None and b["role"] != "test_name" and b["head_box_id"] is None:
                            orphan_row_cells += 1
                    boxes_by_page[pnum] = p_map

                    page_rec = {
                        "doc_id": doc["doc_id"],
                        "pdf_sha256": payload["pdf_sha256"],
                        "source": "synthetic",
                        "split": doc["split"],
                        "country": profile["country"],
                        "lab_family": f"syn_{profile['lab_family']}",
                        "language": doc["language"],
                        "page_number": pnum,
                        "page_count": len(pages),
                        "width": float(page["width"]),
                        "height": float(page["height"]),
                        "is_likely_scanned": bool(page["is_likely_scanned"]),
                        "phi_scrubbed": True,
                        "page_type": p_ctx["page_type"],
                        "layout_tags": [
                            doc["route"],
                            profile["template_style"],
                            "decimal_comma" if profile["decimal_sep"] == "," else "decimal_point",
                        ],
                        "full_text": page["full_text"],
                        "boxes": aligned_boxes,
                    }
                    p_fh.write(json.dumps(page_rec, ensure_ascii=False) + "\n")

                for obs in doc["observations"]:
                    obs["box_ids"] = all_box_ids.get(obs["row_id"], [])
                    if not _is_observation_complete(obs, boxes_by_page.get(int(obs["source_page"]), {})):
                        incomplete_observations += 1
                    ref_style_counts[obs["ref_style"]] += 1
                    if obs["value"] is not None:
                        quant_abn_counts["abnormal" if obs["is_abnormal"] else "normal"] += 1
                    else:
                        qual_pos_counts["positive" if obs["is_abnormal"] else "negative"] += 1

                report_rec = {
                    "doc_id": doc["doc_id"],
                    "pdf_sha256": payload["pdf_sha256"],
                    "source": "synthetic",
                    "lab_family": f"syn_{profile['lab_family']}",
                    "country": profile["country"],
                    "language": doc["language"],
                    "split": doc["split"],
                    "label_status": "verified",
                    "phi_scrubbed": True,
                    "report_title": doc["report_title"],
                    "vendor_name": doc["lab_name"],
                    "report_date": doc["iso_date"],
                    "pages_ref": str(pages_out),
                    "negative_pages": doc["negative_pages"],
                    "observations": doc["observations"],
                }
                r_fh.write(json.dumps(report_rec, ensure_ascii=False) + "\n")

                if not keep_pdfs and doc["pdf_path"].exists():
                    doc["pdf_path"].unlink()

        ckpt = {
            "completed_docs": c_end,
            "role_counts": dict(role_counts),
            "page_type_counts": dict(page_type_counts),
            "ref_style_counts": dict(ref_style_counts),
            "country_counts": dict(country_counts),
            "language_counts": dict(language_counts),
            "template_mode_counts": dict(template_mode_counts),
            "quant_abn_counts": dict(quant_abn_counts),
            "qual_pos_counts": dict(qual_pos_counts),
            "coverage_sum": coverage_sum,
            "coverage_n": coverage_n,
            "overflow_pages": overflow_pages,
            "incomplete_observations": incomplete_observations,
            "orphan_row_cells": orphan_row_cells,
            "non_lab_negative_docs": non_lab_negative_docs,
        }
        ckpt_path.write_text(json.dumps(ckpt), encoding="utf-8")
        mean_chunk_cov = chunk_cov_sum / chunk_cov_n if chunk_cov_n else 0.0
        print(
            f"chunk {chunk_no}/{total_chunks}: docs={c_end}/{count} pages={coverage_n} "
            f"chunk_cov={mean_chunk_cov:.3f} incomplete={incomplete_observations} orphans={orphan_row_cells}",
            flush=True,
        )

    if not keep_pdfs and pdf_dir.exists() and not any(pdf_dir.iterdir()):
        pdf_dir.rmdir()
    if ckpt_path.exists():
        ckpt_path.unlink()

    total_pages = sum(page_type_counts.values())
    neg_pages = total_pages - page_type_counts.get("results", 0)
    stats = {
        "reports": count,
        "catalog_size": len(catalog),
        "english_only": english_only,
        "total_pages": total_pages,
        "result_pages": page_type_counts.get("results", 0),
        "negative_pages": neg_pages,
        "negative_page_ratio": round(neg_pages / total_pages, 3) if total_pages else 0.0,
        "non_lab_negative_docs": non_lab_negative_docs,
        "page_types": dict(page_type_counts),
        "template_modes": dict(template_mode_counts),
        "languages": dict(language_counts),
        "quantitative_balance": dict(quant_abn_counts),
        "qualitative_balance": dict(qual_pos_counts),
        "ref_styles": dict(ref_style_counts),
        "countries": dict(country_counts),
        "role_counts": dict(role_counts),
        "mean_box_alignment_coverage": round(coverage_sum / coverage_n, 3) if coverage_n else 0.0,
        "overflow_pages": overflow_pages,
        "incomplete_observations": incomplete_observations,
        "orphan_row_cells": orphan_row_cells,
    }
    stats_out.write_text(json.dumps(stats, indent=2), encoding="utf-8")
    return stats
