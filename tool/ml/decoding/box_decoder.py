"""Decode box role & biaffine link predictions into structured observations."""

from __future__ import annotations

import math
import re
from collections import defaultdict
from typing import Any

import numpy as np

from features.box_features import LINK_TYPES, ROLES, ROLE_TO_ID, load_unit_lexicon, normalize_unit_token

_ROW_CELL_ROLES = frozenset(
    {
        "test_name",
        "value",
        "text_value",
        "unit",
        "ref_range",
        "ref_range_cont",
        "ref_condition",
        "flag",
        "method",
        "previous_value",
    }
)
_REF_ROLES = ("ref_range", "ref_condition", "ref_range_cont")
_ROLE_TEST_NAME = ROLE_TO_ID["test_name"]
_ROLE_VALUE = ROLE_TO_ID["value"]
_ROLE_TEXT_VALUE = ROLE_TO_ID["text_value"]
_ROLE_SECTION = ROLE_TO_ID["section"]

_LT_CELL = LINK_TYPES.index("cell_to_row")
_LT_SECTION = LINK_TYPES.index("row_to_section")

_RE_NUM_CLEAN = re.compile(r"([<>]=?|[≤≥])?\s*([+-]?\d[\d,\s]*(?:\.\d+)?|\d+,\d+)")
_RE_RANGE_BETWEEN = re.compile(
    r"(?P<lo>[+-]?\d+(?:[.,]\d+)?)\s*(?:-|–|—|~|\bto\b)\s*(?P<hi>[+-]?\d+(?:[.,]\d+)?)",
    re.IGNORECASE,
)
_RE_RANGE_UPPER = re.compile(
    r"(?:<\s*=|≤|<\s*or\s*=|<|\bbelow\b|\bless\s+than\b|\bup\s*to\b|\bupto\b)\s*(?P<hi>[+-]?\d+(?:[.,]\d+)?)",
    re.IGNORECASE,
)
_RE_RANGE_LOWER = re.compile(
    r"(?:>\s*=|≥|>|\babove\b|\bgreater\s+than\b|\bmore\s+than\b)\s*(?P<lo>[+-]?\d+(?:[.,]\d+)?)",
    re.IGNORECASE,
)
_RE_ONLY_PUNCT_NUM = re.compile(r"^[\d\W_]+$")
_INTERPRETATION_TIER_LABELS: frozenset[str] = frozenset(
    {
        "pre-diabetic",
        "prediabetic",
        "prediabetes",
        "diabetic",
        "diabetes",
        "non-diabetic",
        "normal",
        "borderline",
        "desirable",
        "high risk",
        "low risk",
        "average risk",
        "deficiency",
        "insufficiency",
        "sufficiency",
        "toxicity",
        "optimal",
        "near optimal",
        "borderline high",
        "very high",
        "mild decrease",
        "severe decrease",
        "kidney failure",
    }
)
_RE_RANGE_LIKE_VAL = re.compile(r"^\(?\s*[+-]?\d+(?:[.,]\d+)?\s*(?:-|–|—|~|\bto\b)\s*[+-]?\d+(?:[.,]\d+)?\s*\)?$", re.IGNORECASE)


def _softmax_np(logits: np.ndarray, temperature: float = 1.0) -> np.ndarray:
    t = max(float(temperature), 0.05)
    scaled = logits.astype(np.float64) / t
    scaled = scaled - scaled.max(axis=-1, keepdims=True)
    exp = np.exp(scaled)
    return (exp / np.maximum(exp.sum(axis=-1, keepdims=True), 1e-12)).astype(np.float32)


def _parse_number_str(raw: str) -> float | None:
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
        val = float(s)
        if math.isnan(val) or math.isinf(val):
            return None
        return val
    except ValueError:
        return None


def parse_numeric_value(text: str) -> float | None:
    """Parse a numeric result value, handling thousand/decimal commas and comparators."""
    if not text:
        return None
    s = text.strip()
    # Reject strings that look like ratios/ranges or multi-part dates.
    if re.search(r"\d\s*[-–—]\s*\d", s):
        return None
    if re.search(r"\d/\d/\d", s):
        return None
    m = _RE_NUM_CLEAN.search(s)
    if not m:
        return None
    # Make sure there aren't unrelated trailing words indicating text result (e.g. "2-4 /hpf")
    remainder = (s[: m.start()] + " " + s[m.end() :]).strip()
    if remainder and re.search(r"[a-zA-Z]{3,}", remainder):
        return None
    return _parse_number_str(m.group(2))


def parse_reference_range(raw_ref: str | None) -> tuple[float | None, float | None, bool]:
    """Parse (ref_low, ref_high, parsed_ok) from a raw reference interval string.

    For multi-line guideline/condition blocks, prioritizes lines containing
    'normal', 'adult', 'desirable', 'acceptable', 'non-diabetic', 'good', or
    'optimal'; otherwise parses the first matching interval line.
    """
    if not raw_ref or not raw_ref.strip():
        return None, None, True

    lines = [ln.strip() for ln in raw_ref.splitlines() if ln.strip()]
    if not lines:
        return None, None, True

    def _score_line(ln: str) -> int:
        low = ln.lower()
        score = 0
        for kw in (
            "non-diabetic",
            "normal",
            "adult",
            "desirable",
            "optimal",
            "acceptable",
            "good control",
            "sufficiency",
            "low risk",
            "male",
        ):
            if kw in low:
                score += 2
        if any(
            kw in low
            for kw in (
                "deficiency",
                "insufficiency",
                "toxicity",
                "high risk",
                "average risk",
                "borderline",
                "diabetic",
                "prediabetic",
                "prediabetes",
                "critical",
                "poor control",
                "unsatisfactory",
                "mild decrease",
                "severe decrease",
                "kidney failure",
            )
        ):
            score -= 2
        return score

    ordered_lines = sorted(lines, key=_score_line, reverse=True)
    for ln in ordered_lines:
        clean = ln.replace("–", "-").replace("—", "-")
        # Avoid interpreting age prefixes like "<50 yr" as reference high.
        clean_no_age = re.sub(r"[<>]=?\s*\d+\s*(?:yr|yrs|year|years|mo|mos|month|months|d|day|days)\b\s*:?", "", clean, flags=re.IGNORECASE)
        m_btw = _RE_RANGE_BETWEEN.search(clean_no_age)
        if m_btw:
            lo = _parse_number_str(m_btw.group("lo"))
            hi = _parse_number_str(m_btw.group("hi"))
            if lo is not None and hi is not None and lo <= hi:
                return lo, hi, True
        m_up = _RE_RANGE_UPPER.search(clean_no_age)
        if m_up:
            hi = _parse_number_str(m_up.group("hi"))
            if hi is not None:
                return None, hi, True
        m_lo = _RE_RANGE_LOWER.search(clean_no_age)
        if m_lo:
            lo = _parse_number_str(m_lo.group("lo"))
            if lo is not None:
                return lo, None, True

    # Qualitative reference ranges (e.g. "Negative", "Absent") are valid.
    low_all = raw_ref.lower()
    if any(w in low_all for w in ("negative", "absent", "non-reactive", "nonreactive", "nil", "clear", "normal", "not detected")):
        return None, None, True
    return None, None, False


def _join_boxes_reading_order(
    boxes: list[dict[str, Any]],
    indices: list[int],
    median_bh: float,
    *,
    multiline: bool = False,
) -> str:
    if not indices:
        return ""
    line_h = max(0.6 * median_bh, 2.0)
    ordered = sorted(indices, key=lambda idx: (float(boxes[idx]["top"]), float(boxes[idx]["left"])))
    lines: list[list[int]] = []
    cur_y = float(boxes[ordered[0]]["top"])
    cur_line = [ordered[0]]
    for idx in ordered[1:]:
        y = float(boxes[idx]["top"])
        if abs(y - cur_y) <= line_h:
            cur_line.append(idx)
        else:
            lines.append(sorted(cur_line, key=lambda k: float(boxes[k]["left"])))
            cur_line = [idx]
            cur_y = y
    lines.append(sorted(cur_line, key=lambda k: float(boxes[k]["left"])))
    sep = "\n" if multiline else " "
    return sep.join(" ".join(boxes[k]["text"].strip() for k in ln if boxes[k]["text"].strip()) for ln in lines).strip()


def _resolve_anchor(
    idx: int,
    anchors: set[int],
    pred_heads: np.ndarray,
    pred_links: np.ndarray,
    pred_roles: np.ndarray,
    max_hops: int = 3,
) -> int | None:
    cur = idx
    seen = set()
    for _ in range(max_hops):
        if cur in seen:
            return None
        seen.add(cur)
        head = int(pred_heads[cur])
        if head <= 0:
            return None
        parent = head - 1
        if parent in anchors:
            return parent
        if int(pred_links[cur]) != _LT_CELL and int(pred_roles[parent]) == _ROLE_SECTION:
            return None
        cur = parent
    return None


def decode_page_observations(
    page: dict[str, Any],
    role_logits: np.ndarray,
    arc_logits: np.ndarray,
    link_type_logits: np.ndarray,
    *,
    role_temperature: float = 1.0,
    arc_temperature: float = 1.0,
    auto_accept_threshold: float = 0.75,
    prev_section: str | None = None,
    repeat_fracs: np.ndarray | None = None,
    page_count: int = 1,
    unit_lexicon: frozenset[str] | None = None,
) -> tuple[list[dict[str, Any]], str | None, float]:
    """Decode one page's logits into structured observations.

    Returns:
        (observations, last_section_heading, page_confidence)
    """
    boxes = page.get("boxes") or []
    n = len(boxes)
    if n == 0:
        return [], prev_section, 1.0
    if unit_lexicon is None:
        unit_lexicon = load_unit_lexicon()

    role_probs = _softmax_np(role_logits[:n], temperature=role_temperature)
    arc_probs = _softmax_np(arc_logits[:n, : n + 1], temperature=arc_temperature)
    link_probs = _softmax_np(link_type_logits[:n], temperature=1.0)

    pred_roles = role_probs.argmax(axis=-1)
    pred_heads = arc_probs.argmax(axis=-1)
    pred_links = link_probs.argmax(axis=-1)

    heights = [max(float(b["bottom"]) - float(b["top"]), 1.0) for b in boxes]
    median_bh = float(np.median(heights)) if heights else 8.0

    # Collect section headings in reading order for fallback assignment.
    section_boxes = [i for i in range(n) if int(pred_roles[i]) == _ROLE_SECTION]
    section_groups: list[tuple[float, str]] = []
    if section_boxes:
        sec_sorted = sorted(section_boxes, key=lambda i: (float(boxes[i]["top"]), float(boxes[i]["left"])))
        cur_grp = [sec_sorted[0]]
        cur_y = float(boxes[sec_sorted[0]]["top"])
        for i in sec_sorted[1:]:
            if abs(float(boxes[i]["top"]) - cur_y) <= max(0.8 * median_bh, 3.0):
                cur_grp.append(i)
            else:
                txt = _join_boxes_reading_order(boxes, cur_grp, median_bh)
                if txt:
                    section_groups.append((cur_y, txt))
                cur_grp = [i]
                cur_y = float(boxes[i]["top"])
        txt = _join_boxes_reading_order(boxes, cur_grp, median_bh)
        if txt:
            section_groups.append((cur_y, txt))

    section_anchor_to_text: dict[int, str] = {}
    if section_boxes:
        sec_sorted = sorted(section_boxes, key=lambda i: (float(boxes[i]["top"]), float(boxes[i]["left"])))
        cur_grp = [sec_sorted[0]]
        cur_y = float(boxes[sec_sorted[0]]["top"])
        for i in sec_sorted[1:]:
            if abs(float(boxes[i]["top"]) - cur_y) <= max(0.8 * median_bh, 3.0):
                cur_grp.append(i)
            else:
                txt = _join_boxes_reading_order(boxes, cur_grp, median_bh)
                for member in cur_grp:
                    section_anchor_to_text[member] = txt
                cur_grp = [i]
                cur_y = float(boxes[i]["top"])
        txt = _join_boxes_reading_order(boxes, cur_grp, median_bh)
        for member in cur_grp:
            section_anchor_to_text[member] = txt

    # Identify row anchors: test_name boxes not attached as cell_to_row to another test_name.
    anchors: set[int] = set()
    for i in range(n):
        if int(pred_roles[i]) != _ROLE_TEST_NAME:
            continue
        head = int(pred_heads[i])
        lt = int(pred_links[i])
        if head > 0 and lt == _LT_CELL and int(pred_roles[head - 1]) == _ROLE_TEST_NAME:
            continue
        anchors.add(i)

    # Fallback anchor: any box receiving a direct edge from a value/text_value box.
    for i in range(n):
        r = int(pred_roles[i])
        if r not in (_ROLE_VALUE, _ROLE_TEXT_VALUE):
            continue
        head = int(pred_heads[i])
        if head > 0:
            parent = head - 1
            if int(pred_roles[parent]) == _ROLE_TEST_NAME and parent not in anchors:
                # Only promote if parent itself isn't already linked to a valid anchor.
                if _resolve_anchor(parent, anchors, pred_heads, pred_links, pred_roles) is None:
                    anchors.add(parent)

    # Group row cells by resolved anchor.
    rows: dict[int, list[int]] = {a: [a] for a in anchors}
    for i in range(n):
        if i in anchors:
            continue
        role_name = ROLES[int(pred_roles[i])]
        if role_name not in _ROW_CELL_ROLES:
            continue
        anchor = _resolve_anchor(i, anchors, pred_heads, pred_links, pred_roles)
        if anchor is not None:
            rows[anchor].append(i)

    observations: list[dict[str, Any]] = []
    page_row_confs: list[float] = []
    ordered_anchors = sorted(anchors, key=lambda a: (float(boxes[a]["top"]), float(boxes[a]["left"])))
    anchor_ys = [float(boxes[a]["top"]) for a in ordered_anchors]
    source_page = int(page.get("page_number", 1))

    for row_idx, anchor in enumerate(ordered_anchors):
        members = rows[anchor]
        by_role: dict[str, list[int]] = defaultdict(list)
        for m in members:
            by_role[ROLES[int(pred_roles[m])]].append(m)

        anchor_y = anchor_ys[row_idx]
        next_anchor_y = float("inf")
        for ny in anchor_ys[row_idx + 1 :]:
            if ny > anchor_y + 1.5 * median_bh:
                next_anchor_y = ny
                break
        page_w = max(float(page.get("width", 600.0)), 1.0)

        # Spatial sanity: keep test_name boxes near the anchor line (<= 3.0 * median_bh).
        name_boxes = [idx for idx in by_role["test_name"] if abs(float(boxes[idx]["top"]) - anchor_y) <= 3.0 * median_bh]
        if anchor not in name_boxes:
            name_boxes.append(anchor)
        name = _join_boxes_reading_order(boxes, name_boxes, median_bh)
        if not name or _RE_ONLY_PUNCT_NUM.match(name):
            continue
        if len(name.split()) > 10 or len(name) > 90:
            continue

        # Spatial sanity for value: prefer value boxes near anchor (<= 3.0 * median_bh) and never
        # concatenate separate numbers across different lines or distant columns.
        def _pick_value_boxes(indices: list[int]) -> list[int]:
            near = [idx for idx in indices if abs(float(boxes[idx]["top"]) - anchor_y) <= 3.0 * median_bh]
            pool = near if near else indices
            if not pool:
                return []
            best = max(
                pool,
                key=lambda idx: (
                    float(role_probs[idx, pred_roles[idx]]) - 0.05 * abs(float(boxes[idx]["top"]) - anchor_y) / max(median_bh, 1.0)
                ),
            )
            by = float(boxes[best]["top"])
            bx_r = float(boxes[best]["right"])
            bx_l = float(boxes[best]["left"])
            # Include only immediately adjacent same-line boxes (e.g. "<" + "0.5").
            kept = [best]
            for idx in pool:
                if idx == best:
                    continue
                if abs(float(boxes[idx]["top"]) - by) <= 1.2 * median_bh:
                    gap = max(float(boxes[idx]["left"]) - bx_r, bx_l - float(boxes[idx]["right"]), 0.0)
                    if gap <= 0.08 * page_w:
                        kept.append(idx)
            return kept

        val_boxes = _pick_value_boxes(by_role["value"])
        txt_val_boxes = _pick_value_boxes(by_role["text_value"])
        val_raw = _join_boxes_reading_order(boxes, val_boxes, median_bh)
        txt_val_raw = _join_boxes_reading_order(boxes, txt_val_boxes, median_bh)

        numeric_value: float | None = parse_numeric_value(val_raw) if val_raw else None
        text_value: str | None = None
        primary_val_boxes = val_boxes
        if numeric_value is None:
            if txt_val_raw:
                text_value = txt_val_raw
                primary_val_boxes = txt_val_boxes
            elif val_raw:
                text_value = val_raw

        if numeric_value is None and not text_value:
            continue

        # Cross-page boilerplate rejection: if report has >= 3 pages and both anchor and
        # primary value repeat in the same y-band on >= 40% of pages, reject as header/footer/meta.
        if repeat_fracs is not None and page_count >= 3 and primary_val_boxes:
            anchor_rep = float(repeat_fracs[anchor])
            val_rep = float(max(repeat_fracs[m] for m in primary_val_boxes))
            if anchor_rep >= 0.4 and val_rep >= 0.4:
                continue

        # Spatial sanity for unit: same line as primary value or anchor (<= 1.5 * median_bh).
        # Drop stray non-unit bleed tokens (e.g. "OR", "DPD", "GREEN", ">/=200") when a lexicon hit exists.
        val_y = float(boxes[primary_val_boxes[0]]["top"]) if primary_val_boxes else anchor_y
        unit_boxes = [
            idx
            for idx in by_role["unit"]
            if abs(float(boxes[idx]["top"]) - val_y) <= 1.5 * median_bh
            or abs(float(boxes[idx]["top"]) - anchor_y) <= 1.5 * median_bh
        ]
        if len(unit_boxes) > 1:
            unit_lex_hits = [
                idx
                for idx in unit_boxes
                if normalize_unit_token(boxes[idx]["text"]) in unit_lexicon
                or boxes[idx]["text"].strip() in ("/", "%", "x", "X")
                or bool(re.match(r"^(?:10[\^³]|mm|hr|min|sec|cells?|million|thou)$", boxes[idx]["text"].strip().lower()))
            ]
            if unit_lex_hits:
                unit_boxes = unit_lex_hits
        unit_str = _join_boxes_reading_order(boxes, unit_boxes, median_bh)
        unit = unit_str if (unit_str and len(unit_str.split()) <= 3) else None

        flag = _join_boxes_reading_order(
            boxes,
            [idx for idx in by_role["flag"] if abs(float(boxes[idx]["top"]) - anchor_y) <= 2.0 * median_bh],
            median_bh,
        ) or None

        # Spatial sanity for reference range: keep boxes within [-1.5, +18.0] * median_bh
        # of anchor and strictly above the next analyte row to support below-row blocks.
        ref_indices = [
            idx
            for rk in _REF_ROLES
            for idx in by_role.get(rk, ())
            if -1.5 * median_bh <= (float(boxes[idx]["top"]) - anchor_y) <= 18.0 * median_bh
            and float(boxes[idx]["top"]) < next_anchor_y - 0.5 * median_bh
        ]
        raw_ref = _join_boxes_reading_order(boxes, ref_indices, median_bh, multiline=True) or None
        ref_low, ref_high, ref_ok = parse_reference_range(raw_ref)

        # Reject standalone interpretation-tier rows (e.g. "PRE-DIABETIC  100-125  mg/dl").
        name_norm = re.sub(r"\s+", " ", name.strip().lower()).rstrip(":-")
        if name_norm in _INTERPRETATION_TIER_LABELS and (
            unit is None or (text_value is not None and bool(_RE_RANGE_LIKE_VAL.match(text_value.strip())))
        ):
            continue

        # Stricter cross-page boilerplate suppression for multi-page docs (>= 5 pages) when
        # a row has neither unit nor reference range (typical of repeated address + pincode lines).
        if repeat_fracs is not None and page_count >= 5 and primary_val_boxes and unit is None and raw_ref is None:
            anchor_rep = float(repeat_fracs[anchor])
            val_rep = float(max(repeat_fracs[m] for m in primary_val_boxes))
            if anchor_rep >= 0.25 and val_rep >= 0.25:
                continue

        # Resolve section heading from row_to_section link or nearest preceding section.
        section: str | None = None
        a_head = int(pred_heads[anchor])
        if a_head > 0 and int(pred_links[anchor]) == _LT_SECTION and (a_head - 1) in section_anchor_to_text:
            section = section_anchor_to_text[a_head - 1]
        else:
            ay = float(boxes[anchor]["top"])
            for sy, stxt in section_groups:
                if sy <= ay + 2.0:
                    section = stxt
                else:
                    break
            if section is None:
                section = prev_section

        # Margin-aware calibrated confidence combining anchor/value role probs, arc prob,
        # top1-top2 margins, and mean cell role prob.
        def _top1_margin(probs: np.ndarray) -> float:
            if probs.shape[0] < 2:
                return float(probs[0]) if probs.shape[0] == 1 else 0.0
            top2 = np.partition(probs, -2)[-2:]
            return float(top2[1] - top2[0])

        anchor_p = float(role_probs[anchor, _ROLE_TEST_NAME])
        anchor_margin = _top1_margin(role_probs[anchor])
        val_members = primary_val_boxes if primary_val_boxes else (by_role["value"] + by_role["text_value"])
        val_role_p = float(np.mean([role_probs[m, pred_roles[m]] for m in val_members]))
        val_margin = float(np.mean([_top1_margin(role_probs[m]) for m in val_members]))
        val_arc_p = float(np.mean([arc_probs[m, pred_heads[m]] for m in val_members]))
        cell_role_p = float(np.mean([role_probs[m, pred_roles[m]] for m in members]))
        base_conf = float(min(anchor_p, val_role_p, val_arc_p) * 0.45 + cell_role_p * 0.35 + min(anchor_margin, val_margin) * 0.20)
        if numeric_value is not None and unit is None and raw_ref is None:
            base_conf *= 0.90
        conf = max(0.0, min(1.0, base_conf))

        plausible = True
        if numeric_value is not None and abs(numeric_value) > 1e8:
            plausible = False
        needs_review = (conf < auto_accept_threshold) or (not ref_ok) or (not plausible)

        page_row_confs.append(conf)
        observations.append(
            {
                "row_id": f"p{source_page}_r{row_idx}",
                "source_page": source_page,
                "name": name,
                "value": numeric_value,
                "text_value": text_value,
                "unit": unit,
                "raw_ref": raw_ref,
                "ref_low": ref_low,
                "ref_high": ref_high,
                "flag": flag,
                "section": section,
                "specimen": _infer_specimen(name, section),
                "confidence": round(conf, 4),
                "needs_review": bool(needs_review),
                "box_ids": sorted(int(boxes[m]["id"]) for m in members),
            }
        )

    last_section = section_groups[-1][1] if section_groups else prev_section
    if page_row_confs:
        page_conf = float(np.mean(page_row_confs))
    else:
        # For non-result pages, page confidence is mean role confidence of boxes.
        page_conf = float(np.mean(role_probs.max(axis=-1)))
    return observations, last_section, page_conf


def _infer_specimen(name: str, section: str | None) -> str:
    combined = f"{name} {section or ''}".lower()
    if any(k in combined for k in ("urine", "urinalysis", "uacr", "microalbumin")):
        return "urine"
    if any(k in combined for k in ("stool", "fecal", "faecal", "occult blood")):
        return "stool"
    if any(k in combined for k in ("csf", "cerebrospinal", "saliva", "sputum", "synovial", "pleural", "ascitic")):
        return "other"
    return "blood"
