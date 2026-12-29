"""Stage 1: upgraded geometry-aware deterministic table parser."""

from __future__ import annotations

import math
import re
from typing import Any

import numpy as np

from features.box_features import load_unit_lexicon, normalize_unit_token
from hybrid.range_parser import (
    RefClause,
    collect_below_row_ref_block,
    is_ref_cue_line,
    is_stop_cue_line,
    parse_inline_reference,
    parse_reference_clauses,
    parse_single_range_expr,
    split_inline_text,
)
from hybrid.section_tracker import detect_page_sections_and_specimen, is_likely_non_lab_page, is_table_header_line

_COL_KEYWORDS: dict[str, tuple[str, ...]] = {
    "name": ("test", "tests", "analyte", "parameter", "investigation", "component", "description"),
    "method": ("method", "methodology", "technology", "technique"),
    "value": ("result", "results", "value", "values", "observed"),
    "unit": ("unit", "units", "uom"),
    "ref": ("reference", "ref", "ref.", "bio", "bio.", "biological", "interval", "range", "normal"),
    "flag": ("flag", "flags", "status", "abnormal"),
}

_RE_FLAG = re.compile(r"^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+|[↑↓!]+)$", re.IGNORECASE)
_RE_TRAILING_FLAG = re.compile(r"\s+(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|\*+|[↑↓])$", re.IGNORECASE)
_RE_LEADING_FLAG = re.compile(r"^(?:H|L|HH|LL|HIGH|LOW)\s+", re.IGNORECASE)
_RE_THOUSAND_NUM = re.compile(
    r"^(?P<cmp>[<>]=?|[≤≥])?\s*(?P<num>[+-]?\d{1,3}(?:,\d{3})+(?:\.\d+)?|[+-]?\d+(?:[.,]\d+)?)(?:\s+(?P<rest>.*))?$"
)
_RE_COUNT_RANGE = re.compile(r"^(?P<range>\d+\s*[-–—]\s*\d+)(?:\s+(?P<unit>/\s*[a-zA-Z]+))?$")
_RE_QUAL_VALUE = re.compile(
    r"^(?:negative|positive|reactive|non-?reactive|absent|present|nil|none|trace|detected|not\s+detected|normal|abnormal|clear|slightly\s+cloudy|cloudy|turbid|hazy|pale\s+yellow|light\s+yellow|dark\s+yellow|straw|yellow|amber|colorless|colourless|red|brown|acidic|alkaline|equivocal|indeterminate|borderline|seen|unseen|adequate|inadequate|occasional|few|numerous|plenty|moderate|mild|severe|reactive|[1-4]\+|trace\s+amount)$",
    re.IGNORECASE,
)
_RE_IGNORED_LABEL = re.compile(
    r"^(?:patient(?:\s+name)?|name|dob|date\s+of\s+birth|age|sex|gender|mrn|uhid|order(?:\s+id)?|report(?:\s+id)?|accession|specimen|sample(?:\s+id|\s+type)?|collected|collection\s+date|reported|report\s+date|registered|received|date|doctor|physician|referred\s+by|clinic|hospital|address|phone|tel|fax|email|comment|comments|note|notes|interpretation|status|id|method|methodology|page|barcode|cin|ulr|bio\.?\s*ref\.?|reference\s+range|clinical\s+significance|please\s+correlate|disclaimer|end\s+of\s+report)\b",
    re.IGNORECASE,
)
_RE_INTERP_TIER_LABEL = re.compile(
    r"^(?:pre-?diabetic|pre-?diabetes|diabetic|diabetes|non-?diabetic|normal|borderline|desirable|elevated|extreme\s+risk|very\s+high\s+risk|high\s+risk|low\s+risk|average\s+risk|moderate\s+risk|risk|deficiency|insufficiency|sufficiency|toxicity|optimal|near\s+optimal|borderline\s+high|very\s+high|good\s+control|fair\s+control|poor\s+control|unsatisfactory\s+control|mild\s+decrease|severe\s+decrease|kidney\s+failure|adults?|males?|females?)$",
    re.IGNORECASE,
)
_RE_METHOD_ONLY = re.compile(
    r"^(?:calculated|derived|estimated|photometry|photometric|colorimetric|enzymatic|immunoturbidimetry|turbidimetric|eclia|clia|elisa|hplc|cmia|ise|microscopy|westergren|electrical\s+impedance|flow\s+cytometry|hexokinase|jaffe|biuret|uricase|god-pod|modified|fully\s+automated|automated)$",
    re.IGNORECASE,
)
_RE_COMPOUND_UNIT = re.compile(
    r"^(?:mm\s+at\s+(?:the\s+)?end\s+of\s+1\s+hour|mm\s+at\s+1\s*hr|mm\s*/\s*hr|mm\s*/\s*h|x\s*10\^?[369]\s*/\s*[uµμ]l|10\^?[369]\s*/\s*[uµμ]?l|cells?\s*/\s*cu\.?\s*mm|million\s*/\s*cu\.?\s*mm|mil\s*/\s*[uµμ]l|thou\s*/\s*[uµμ]l|ml\s*/\s*min\s*/\s*1\.73\s*m\^?2|ml\s*/\s*min\s*/\s*1\.73m2|/[hl]pf|[uµμ]iu\s*/\s*ml|miu\s*/\s*[ml]l|ng\s*/\s*ml|pg\s*/\s*ml|mg\s*/\s*dl|g\s*/\s*dl|[uµμ]g\s*/\s*dl|mg\s*/\s*l|u\s*/\s*l|iu\s*/\s*l|mmol\s*/\s*l|[uµμ]mol\s*/\s*l|meq\s*/\s*l|pmol\s*/\s*l|nmol\s*/\s*l|percent|cumm|%|fl|pg)$",
    re.IGNORECASE,
)
_RE_HAS_DIGIT = re.compile(r"\d")


def _parse_number(raw: str) -> float | None:
    s = raw.strip().replace(" ", "")
    if not s:
        return None
    if "," in s and "." in s:
        s = s.replace(",", "")
    elif "," in s:
        parts = s.split(",")
        if len(parts) == 2 and len(parts[1]) == 3 and parts[0].lstrip("+-").isdigit():
            s = "".join(parts)
        elif len(parts) == 2 and len(parts[1]) <= 2:
            s = s.replace(",", ".")
        else:
            s = s.replace(",", "")
    try:
        v = float(s)
        return None if (math.isnan(v) or math.isinf(v)) else v
    except ValueError:
        return None


def _group_boxes_into_visual_lines(boxes: list[dict[str, Any]], page_height: float) -> tuple[list[list[dict[str, Any]]], float]:
    if not boxes:
        return [], 10.0

    bottom_up = sum(1 for b in boxes if float(b["top"]) > float(b["bottom"])) > sum(
        1 for b in boxes if float(b["top"]) < float(b["bottom"])
    )
    norm_boxes: list[dict[str, Any]] = []
    for b in boxes:
        txt = str(b.get("text", "")).replace("\x00", "").strip()
        if not txt:
            continue
        t = (page_height - float(b["top"])) if bottom_up else float(b["top"])
        bt = (page_height - float(b["bottom"])) if bottom_up else float(b["bottom"])
        norm_boxes.append(
            {
                **b,
                "text": txt,
                "left": min(float(b["left"]), float(b["right"])),
                "right": max(float(b["left"]), float(b["right"])),
                "top": min(t, bt),
                "bottom": max(t, bt),
            }
        )
    if not norm_boxes:
        return [], 10.0

    heights = [max(b["bottom"] - b["top"], 1.0) for b in norm_boxes]
    median_bh = float(np.median(heights)) if heights else 8.0
    y_tol = max(4.0, 0.45 * median_bh)

    norm_boxes.sort(key=lambda b: ((b["top"] + b["bottom"]) * 0.5, b["left"]))
    lines: list[list[dict[str, Any]]] = []
    for b in norm_boxes:
        mid_y = 0.5 * (b["top"] + b["bottom"])
        if not lines:
            lines.append([b])
            continue
        row_mid = sum(0.5 * (x["top"] + x["bottom"]) for x in lines[-1]) / len(lines[-1])
        if abs(mid_y - row_mid) <= y_tol:
            lines[-1].append(b)
        else:
            lines.append([b])

    for ln in lines:
        ln.sort(key=lambda b: b["left"])

    if len(lines) >= 2:
        dys = [lines[i][0]["top"] - lines[i - 1][0]["top"] for i in range(1, len(lines)) if lines[i][0]["top"] > lines[i - 1][0]["top"]]
        line_h = float(np.median([d for d in dys if d <= 30.0])) if any(d <= 30.0 for d in dys) else max(median_bh * 1.3, 10.0)
    else:
        line_h = max(median_bh * 1.3, 10.0)
    return lines, line_h


def _line_text(boxes: list[dict[str, Any]]) -> str:
    return " ".join(b["text"] for b in boxes if b["text"]).strip()


def _split_line_cells(boxes: list[dict[str, Any]], gap_pt: float = 8.0) -> list[tuple[float, float, str]]:
    if not boxes:
        return []
    cells: list[list[dict[str, Any]]] = [[boxes[0]]]
    for b in boxes[1:]:
        if b["left"] - cells[-1][-1]["right"] > gap_pt:
            cells.append([b])
        else:
            cells[-1].append(b)
    return [
        (min(x["left"] for x in c), max(x["right"] for x in c), " ".join(x["text"] for x in c).strip())
        for c in cells
    ]


def _classify_header_cell(text: str) -> str | None:
    words = {w for w in re.split(r"[^a-z.]+", text.lower()) if w}
    if not words:
        return None
    for role in ("ref", "value", "unit", "method", "flag", "name"):
        if words.intersection(_COL_KEYWORDS[role]):
            return role
    return None


def _parse_header_columns(boxes: list[dict[str, Any]]) -> dict[str, tuple[float, float]] | None:
    # Use a tighter gap for multi-word headers like "Test Name   Result   Unit   Bio. Ref. Interval".
    cells = _split_line_cells(boxes, gap_pt=10.0)
    if len(cells) < 2:
        return None
    assigned: list[tuple[str, float, float]] = []
    for l, r, txt in cells:
        role = _classify_header_cell(txt)
        if role:
            assigned.append((role, l, r))
    if len(assigned) < 2:
        return None
    roles_seen = {r for r, _, _ in assigned}
    if "value" not in roles_seen and "name" not in roles_seen:
        return None

    # Expand intervals horizontally to midpoints between adjacent header cells.
    assigned.sort(key=lambda item: item[1])
    col_ranges: dict[str, tuple[float, float]] = {}
    for idx, (role, l, r) in enumerate(assigned):
        if role in col_ranges:
            prev_l, prev_r = col_ranges[role]
            col_ranges[role] = (min(prev_l, l), max(prev_r, r))
            continue
        left_bound = 0.0 if idx == 0 else 0.5 * (assigned[idx - 1][2] + l)
        right_bound = 9999.0 if idx == len(assigned) - 1 else 0.5 * (r + assigned[idx + 1][1])
        # Keep the name column anchored near left margin.
        if role == "name" and idx == 0:
            left_bound = 0.0
        col_ranges[role] = (left_bound, right_bound)
    return col_ranges


def _assign_cells_to_columns(
    boxes: list[dict[str, Any]],
    col_ranges: dict[str, tuple[float, float]],
) -> dict[str, list[dict[str, Any]]]:
    buckets: dict[str, list[dict[str, Any]]] = {k: [] for k in col_ranges}
    for b in boxes:
        cx = 0.5 * (b["left"] + b["right"])
        best_role = None
        best_dist = 1e9
        for role, (l, r) in col_ranges.items():
            if l <= cx <= r:
                best_role = role
                break
            d = min(abs(cx - l), abs(cx - r))
            if d < best_dist:
                best_dist = d
                best_role = role
        if best_role is not None:
            buckets[best_role].append(b)
    return buckets


def _looks_like_unit(text: str, unit_lex: frozenset[str]) -> bool:
    s = (text or "").strip()
    if not s or len(s) > 30:
        return False
    if _RE_FLAG.match(s):
        return False
    if _RE_COMPOUND_UNIT.match(s):
        return True
    norm = normalize_unit_token(s)
    if norm in unit_lex:
        return True
    if "/" in s and len(s) <= 18 and not re.search(r"\d\s*[-–]\s*\d", s):
        return True
    if s == "%":
        return True
    return False


def _strip_flags(text: str) -> tuple[str, str | None]:
    s = (text or "").strip()
    flag = None
    m_t = _RE_TRAILING_FLAG.search(s)
    if m_t:
        flag = m_t.group(0).strip().upper()
        s = s[: m_t.start()].strip()
    m_l = _RE_LEADING_FLAG.search(s)
    if m_l:
        flag = flag or m_l.group(0).strip().upper()
        s = s[m_l.end() :].strip()
    return s, flag


def _is_valid_label(label: str) -> bool:
    s = (label or "").strip()
    if len(s) < 2 or len(s) > 85:
        return False
    if not re.search(r"[A-Za-z]", s):
        return False
    if _RE_IGNORED_LABEL.match(s):
        return False
    if _RE_INTERP_TIER_LABEL.match(s):
        return False
    if _RE_METHOD_ONLY.match(s):
        return False
    if _RE_FLAG.match(s):
        return False
    if re.match(r"^\d{1,2}[:/\-]\d{1,2}", s):
        return False
    if re.match(r"^[<>]=?\s*\d", s):
        return False
    if re.search(r"\b(?:cin\s*u\d|ulr|pvt\.?\s*ltd|bengaluru|mumbai|kolkata|delhi|chennai|pin\s*code)\b", s, re.IGNORECASE):
        return False
    if s.endswith(":") and len(s.split()) <= 3 and s.lower().startswith(("male", "female", "normal", "adult", "deficiency")):
        return False
    if is_stop_cue_line(s):
        return False
    if is_ref_cue_line(s):
        return False
    return True


def _parse_value_token(raw_val: str, unit_lex: frozenset[str]) -> tuple[float | None, str | None, str | None, str | None, bool]:
    """Return (num_val, text_val, inline_unit, flag, ok)."""
    cleaned, flag = _strip_flags(raw_val)
    if not cleaned:
        return None, None, None, flag, False

    m_cnt = _RE_COUNT_RANGE.match(cleaned)
    if m_cnt:
        unit = m_cnt.group("unit")
        if unit:
            unit = re.sub(r"\s+", "", unit)
        return None, m_cnt.group("range").replace(" ", ""), unit, flag, True

    if _RE_QUAL_VALUE.match(cleaned):
        return None, cleaned.upper(), None, flag, True

    # Reject range expressions like "100-125" or dates "12/05/2026" as values.
    if re.search(r"\d\s*[-–—]\s*\d", cleaned) or re.search(r"\d/\d/\d", cleaned):
        return None, None, None, flag, False

    m_num = _RE_THOUSAND_NUM.match(cleaned)
    if m_num:
        num = _parse_number(m_num.group("num"))
        if num is None:
            return None, None, None, flag, False
        rest = (m_num.group("rest") or "").strip()
        inline_unit = None
        if rest:
            rest_clean, r_flag = _strip_flags(rest)
            flag = flag or r_flag
            if rest_clean and _looks_like_unit(rest_clean, unit_lex):
                inline_unit = rest_clean
            elif rest_clean:
                return None, None, None, flag, False
        return num, None, inline_unit, flag, True

    return None, None, None, flag, False


def _parse_row_from_columns(
    buckets: dict[str, list[dict[str, Any]]],
    unit_lex: frozenset[str],
) -> dict[str, Any] | None:
    name_txt = _line_text(buckets.get("name", []))
    val_txt = _line_text(buckets.get("value", []))
    unit_txt = _line_text(buckets.get("unit", []))
    ref_txt = _line_text(buckets.get("ref", []))
    method_txt = _line_text(buckets.get("method", []))
    flag_txt = _line_text(buckets.get("flag", []))

    if not _is_valid_label(name_txt) or not val_txt:
        return None

    # Guard against column drift where the unit or flag sits in the value cell.
    num_val, text_val, inline_unit, flag, ok = _parse_value_token(val_txt, unit_lex)
    if not ok:
        return None

    unit: str | None = inline_unit
    raw_unit_cell = unit_txt or None
    if unit_txt:
        u_clean, u_flag = _strip_flags(unit_txt)
        flag = flag or u_flag
        if _looks_like_unit(u_clean, unit_lex):
            unit = u_clean
        elif unit is None and parse_single_range_expr(u_clean)[2] and not ref_txt:
            ref_txt = u_clean
            raw_unit_cell = None

    ref_low: float | None = None
    ref_high: float | None = None
    raw_ref: str | None = None
    if ref_txt:
        lo, hi, r_ok = parse_single_range_expr(ref_txt)
        if r_ok:
            ref_low, ref_high, raw_ref = lo, hi, ref_txt
        elif _looks_like_unit(ref_txt, unit_lex) and unit is None:
            unit = ref_txt

    if flag_txt and _RE_FLAG.match(flag_txt):
        flag = flag or flag_txt.upper()

    return {
        "name": name_txt,
        "value": num_val,
        "text_value": text_val,
        "unit": unit,
        "ref_low": ref_low,
        "ref_high": ref_high,
        "raw_ref": raw_ref,
        "method": method_txt or None,
        "flag": flag,
        "col_aligned": True,
        "_raw_unit_cell": raw_unit_cell,
    }


def _parse_row_from_cells(
    boxes: list[dict[str, Any]],
    unit_lex: frozenset[str],
    *,
    method_before_value: bool = False,
) -> dict[str, Any] | None:
    cells = [txt for _, _, txt in _split_line_cells(boxes, gap_pt=8.0) if txt]
    if len(cells) < 2:
        return None

    label = cells[0]
    if not _is_valid_label(label):
        return None

    rest = cells[1:]
    if method_before_value and len(rest) >= 2:
        if not _parse_value_token(rest[0], unit_lex)[4]:
            rest = rest[1:]

    num_val, text_val, inline_unit, flag, ok = _parse_value_token(rest[0], unit_lex)
    if not ok:
        return None

    unit: str | None = inline_unit
    ref_low: float | None = None
    ref_high: float | None = None
    raw_ref: str | None = None
    method: str | None = None

    for cell in rest[1:]:
        if _RE_FLAG.match(cell):
            flag = flag or cell.upper()
            continue
        c_clean, c_flag = _strip_flags(cell)
        flag = flag or c_flag
        if not c_clean:
            continue
        # Handle inline "Upto 1.2 mg/dL" or "6.0 - 8.0 g/dL" packed into one cell.
        lo, hi, r_ok = parse_single_range_expr(c_clean)
        if r_ok and raw_ref is None:
            ref_low, ref_high, raw_ref = lo, hi, c_clean
            if unit is None:
                m_tail_u = re.search(r"([a-zA-Zµμ/%\^0-9]+)$", c_clean)
                if m_tail_u and _looks_like_unit(m_tail_u.group(1), unit_lex) and not _RE_HAS_DIGIT.fullmatch(m_tail_u.group(1)):
                    unit = m_tail_u.group(1)
            continue
        if unit is None and _looks_like_unit(c_clean, unit_lex):
            unit = c_clean
        elif method is None and _RE_METHOD_ONLY.search(c_clean):
            method = c_clean

    return {
        "name": label,
        "value": num_val,
        "text_value": text_val,
        "unit": unit,
        "ref_low": ref_low,
        "ref_high": ref_high,
        "raw_ref": raw_ref,
        "method": method,
        "flag": flag,
        "col_aligned": False,
    }


def _try_merge_wrapped_continuation(
    row_dict: dict[str, Any],
    next_boxes: list[dict[str, Any]],
    prev_boxes: list[dict[str, Any]],
    col_ranges: dict[str, tuple[float, float]] | None,
    line_height: float,
    unit_lex: frozenset[str],
) -> bool:
    """Pattern 1: merge wrapped Name/Unit continuation lines immediately below a row."""
    if not next_boxes or not prev_boxes or not col_ranges:
        return False
    prev_y = min(b["top"] for b in prev_boxes)
    next_y = min(b["top"] for b in next_boxes)
    if next_y - prev_y > 1.65 * max(line_height, 8.0):
        return False
    txt = _line_text(next_boxes)
    if is_stop_cue_line(txt) or is_ref_cue_line(txt) or is_table_header_line(txt):
        return False

    buckets = _assign_cells_to_columns(next_boxes, col_ranges)
    if buckets.get("value") or buckets.get("ref"):
        return False
    # Never swallow a continuation that contains a range expression.
    if parse_single_range_expr(txt)[2]:
        return False

    name_cont = _line_text(buckets.get("name", []))
    unit_cont = _line_text(buckets.get("unit", []))
    if not name_cont and not unit_cont:
        return False
    if name_cont and (len(name_cont) > 50 or _RE_IGNORED_LABEL.match(name_cont)):
        return False

    if name_cont:
        row_dict["name"] = f"{row_dict['name']} {name_cont}".strip()
    if unit_cont:
        base_u = row_dict.get("unit") or row_dict.get("_raw_unit_cell") or ""
        merged_u = f"{base_u} {unit_cont}".strip()
        if _looks_like_unit(merged_u, unit_lex):
            row_dict["unit"] = merged_u
    return True


def parse_page_deterministic(
    page: dict[str, Any],
    *,
    unit_lexicon: frozenset[str] | None = None,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Parse one page with upgraded 2D geometry, returning (observations, diagnostics)."""
    boxes = page.get("boxes") or []
    page_num = int(page.get("page_number", 1))
    page_h = max(float(page.get("height", 842.0)), 1.0)
    if unit_lexicon is None:
        unit_lexicon = load_unit_lexicon()

    visual_lines, line_h = _group_boxes_into_visual_lines(boxes, page_h)
    line_texts = [_line_text(ln) for ln in visual_lines]

    if is_likely_non_lab_page(line_texts):
        return [], {
            "page_number": page_num,
            "skipped_non_lab": True,
            "parsed_rows": 0,
            "unparsed_numeric_lines": 0,
            "has_table_header": False,
            "det_aligned_ratio": 0.0,
            "needs_ml_fallback": False,
            "specimen": "unknown",
        }

    line_sections, page_specimen = detect_page_sections_and_specimen(line_texts)
    col_ranges: dict[str, tuple[float, float]] | None = None
    method_before_value = False
    has_table_header = False
    unparsed_numeric_lines = 0
    observations: list[dict[str, Any]] = []

    def _looks_like_analyte_row(ln_boxes: list[dict[str, Any]]) -> bool:
        if col_ranges:
            b = _assign_cells_to_columns(ln_boxes, col_ranges)
            if _parse_row_from_columns(b, unit_lexicon) is not None:
                return True
        return _parse_row_from_cells(ln_boxes, unit_lexicon, method_before_value=method_before_value) is not None

    i = 0
    while i < len(visual_lines):
        ln_boxes = visual_lines[i]
        txt = line_texts[i]
        if not txt:
            i += 1
            continue

        if is_table_header_line(txt):
            parsed_cols = _parse_header_columns(ln_boxes)
            if parsed_cols:
                col_ranges = parsed_cols
                has_table_header = True
                if "method" in col_ranges and "value" in col_ranges:
                    method_before_value = col_ranges["method"][0] < col_ranges["value"][0]
            i += 1
            continue

        if is_stop_cue_line(txt) or is_ref_cue_line(txt):
            i += 1
            continue

        row: dict[str, Any] | None = None
        if col_ranges and "name" in col_ranges and "value" in col_ranges:
            buckets = _assign_cells_to_columns(ln_boxes, col_ranges)
            row = _parse_row_from_columns(buckets, unit_lexicon)
        if row is None:
            row = _parse_row_from_cells(ln_boxes, unit_lexicon, method_before_value=method_before_value)
            # On headerless pages, reject bare "label + number" lines lacking unit or ref range.
            if row is not None and not has_table_header and not row.get("unit") and not row.get("raw_ref"):
                row = None

        if row is None:
            # Track table-like body lines with digits so header/footer/prose chrome doesn't trigger Tier 1.
            line_y = min(b["top"] for b in ln_boxes)
            in_body = 0.12 * page_h <= line_y <= 0.88 * page_h
            if (
                in_body
                and len(_split_line_cells(ln_boxes, gap_pt=8.0)) >= 2
                and len(txt) <= 110
                and _RE_HAS_DIGIT.search(txt)
                and not _RE_IGNORED_LABEL.match(txt)
                and not parse_single_range_expr(txt)[2]
                and re.search(r"[A-Za-z]{2,}", txt)
                and not re.match(r"^(?:page\s+\d|cin\s|ulr|tel|phone|fax|age|sex|dob)", txt, re.IGNORECASE)
            ):
                unparsed_numeric_lines += 1
            i += 1
            continue

        row_y_top = min(b["top"] for b in ln_boxes)
        row_y_bot = max(b["bottom"] for b in ln_boxes)

        # Pattern 1: wrapped name/unit continuation line immediately below the row.
        consumed = 0
        if i + 1 < len(visual_lines) and _try_merge_wrapped_continuation(
            row, visual_lines[i + 1], ln_boxes, col_ranges, line_h, unit_lexicon
        ):
            consumed = 1

        # Patterns 2 & 3: same-column vertical ref block or full-width below-row guideline block.
        ref_ambiguous = False
        ref_style = "same_line" if row.get("raw_ref") else "none"
        if row.get("raw_ref") is None:
            ref_col = col_ranges.get("ref") if col_ranges else None
            clauses, ref_consumed = collect_below_row_ref_block(
                visual_lines,
                i + consumed,
                ref_col_x_range=ref_col,
                line_height=line_h,
                is_next_analyte_fn=_looks_like_analyte_row,
            )
            if clauses:
                lo, hi, best_raw, ref_ambiguous = parse_reference_clauses(clauses)
                if best_raw is not None:
                    row["ref_low"] = lo
                    row["ref_high"] = hi
                    row["raw_ref"] = best_raw
                    ref_style = "multi_line" if len(clauses) > 1 else "next_line"
                consumed += ref_consumed
        elif col_ranges and col_ranges.get("ref"):
            # Pattern 2 continuation: row already has a first-tier same-line ref (e.g. Agilus Vit D "Deficiency: < 20.0").
            ref_col = col_ranges["ref"]
            clauses, ref_consumed = collect_below_row_ref_block(
                visual_lines,
                i + consumed,
                ref_col_x_range=ref_col,
                line_height=line_h,
                is_next_analyte_fn=_looks_like_analyte_row,
            )
            if clauses:
                inline_clauses = [
                    RefClause(text=ic.text, x_left=ref_col[0], x_right=ref_col[1])
                    for ic in split_inline_text(str(row["raw_ref"]))
                ]
                combined = inline_clauses + clauses
                lo, hi, best_raw, ref_ambiguous = parse_reference_clauses(combined)
                if best_raw is not None:
                    row["ref_low"] = lo
                    row["ref_high"] = hi
                    row["raw_ref"] = best_raw
                    ref_style = "multi_line"
                consumed += ref_consumed
            else:
                lo, hi, best_raw, ref_ambiguous = parse_inline_reference(str(row["raw_ref"]))
                if best_raw is not None:
                    row["ref_low"] = lo
                    row["ref_high"] = hi
                    row["raw_ref"] = best_raw
        else:
            lo, hi, best_raw, ref_ambiguous = parse_inline_reference(str(row["raw_ref"]))
            if best_raw is not None:
                row["ref_low"] = lo
                row["ref_high"] = hi
                row["raw_ref"] = best_raw

        sec = line_sections[i] if i < len(line_sections) else None
        obs = {
            "name": row["name"],
            "value": row["value"],
            "text_value": row["text_value"],
            "unit": row["unit"],
            "ref_low": row["ref_low"],
            "ref_high": row["ref_high"],
            "raw_ref": row["raw_ref"],
            "ref_style_pred": ref_style,
            "ref_ambiguous": ref_ambiguous,
            "flag": row["flag"],
            "method": row["method"],
            "section": sec,
            "specimen": page_specimen,
            "source_page": page_num,
            "source_stage": "deterministic",
            "col_aligned": row["col_aligned"],
            "y_top": row_y_top,
            "y_bottom": row_y_bot,
            "confidence": 0.90 if row["col_aligned"] else 0.78,
            "needs_review": False,
        }
        observations.append(obs)
        i += 1 + consumed

    n_obs = len(observations)
    det_aligned_ratio = (sum(1 for o in observations if o["col_aligned"]) / n_obs) if n_obs else 0.0
    if n_obs >= 2:
        total_lines = n_obs + unparsed_numeric_lines
        needs_fallback = (
            unparsed_numeric_lines >= 3 and (unparsed_numeric_lines / total_lines) >= 0.35
        ) or (not has_table_header and det_aligned_ratio == 0.0)
    else:
        # Requiring >= 2 unparsed multi-cell digit lines avoids firing Tier 1 on stray chrome.
        needs_fallback = unparsed_numeric_lines >= 2
    diags = {
        "page_number": page_num,
        "skipped_non_lab": False,
        "parsed_rows": n_obs,
        "unparsed_numeric_lines": unparsed_numeric_lines,
        "has_table_header": has_table_header,
        "det_aligned_ratio": round(det_aligned_ratio, 4),
        "needs_ml_fallback": needs_fallback,
        "specimen": page_specimen,
    }
    return observations, diags
