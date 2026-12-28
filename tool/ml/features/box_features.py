"""Deterministic hashed char n-gram + 2D layout + cross-page box features.

All feature computation is pure Python/NumPy so training, evaluation, and
on-device inference wrappers share the exact same preprocessing contract.
"""

from __future__ import annotations

import gzip
import math
import re
from collections import defaultdict
from functools import lru_cache
from pathlib import Path
from typing import Any

import numpy as np

from real_data.pdfium_runner import REPO_ROOT

ROLES: tuple[str, ...] = (
    "test_name",
    "value",
    "text_value",
    "unit",
    "ref_range",
    "ref_range_cont",
    "ref_condition",
    "flag",
    "section",
    "method",
    "previous_value",
    "column_header",
    "interpretation_table",
    "report_date",
    "report_title",
    "lab_name",
    "patient_meta",
    "header",
    "footer",
    "noise",
)
ROLE_TO_ID: dict[str, int] = {r: i for i, r in enumerate(ROLES)}
NUM_ROLES: int = len(ROLES)

LINK_TYPES: tuple[str, ...] = ("none", "cell_to_row", "row_to_section")
LINK_TYPE_TO_ID: dict[str, int] = {t: i for i, t in enumerate(LINK_TYPES)}
NUM_LINK_TYPES: int = len(LINK_TYPES)

NUM_HASH_BUCKETS: int = 4096
MAX_NGRAMS_PER_BOX: int = 32
NUM_BOX_FEATURES: int = 50

_DEFAULT_LOINC_TSV = REPO_ROOT / "assets" / "loinc" / "loinc_lab_subset.tsv.gz"

_EXTRA_UNITS: frozenset[str] = frozenset(
    {
        "g/dl",
        "gm/dl",
        "mg/dl",
        "mg/l",
        "mg/100ml",
        "ug/dl",
        "ug/l",
        "ug/ml",
        "ng/dl",
        "ng/ml",
        "ng/l",
        "pg/ml",
        "pg/dl",
        "pg",
        "fl",
        "mmol/l",
        "umol/l",
        "nmol/l",
        "pmol/l",
        "meq/l",
        "u/l",
        "iu/l",
        "iu/ml",
        "miu/l",
        "miu/ml",
        "uiu/ml",
        "mu/l",
        "%",
        "ratio",
        "index",
        "mm/hr",
        "mm/h",
        "sec",
        "secs",
        "s",
        "min",
        "cells/cumm",
        "cells/cu.mm",
        "cells/ul",
        "cell/cumm",
        "/cumm",
        "/cu.mm",
        "/ul",
        "/hpf",
        "/lpf",
        "million/cumm",
        "million/cu.mm",
        "mill/cumm",
        "thou/cumm",
        "thou/ul",
        "k/ul",
        "m/ul",
        "10^3/ul",
        "10^6/ul",
        "10^9/l",
        "10^12/l",
        "x10^3/ul",
        "x10^6/ul",
        "x10^9/l",
        "x10^12/l",
        "x10e3/ul",
        "x10e6/ul",
        "10*3/ul",
        "10*6/ul",
        "10*9/l",
        "10*12/l",
        "ml/min/1.73m2",
        "ml/min/1.73m^2",
        "ml/min/1.73",
        "ml/min",
        "g/l",
        "g/24h",
        "mg/24h",
        "mg/g",
        "ug/g",
        "copies/ml",
        "eu/dl",
        "u/ml",
        "au/ml",
        "ru/ml",
        "ph",
        "mosm/kg",
    }
)

_RE_PURE_NUM = re.compile(r"^[+-]?\d{1,3}(?:[,\s]\d{3})*(?:\.\d+)?$|^[+-]?\d+(?:[.,]\d+)?$")
_RE_HAS_DIGIT = re.compile(r"\d")
_RE_COMP_NUM = re.compile(r"^(?:[<>]=?|[≤≥])\s*[+-]?\d+(?:[.,]\d+)?%?$")
_RE_RANGE = re.compile(
    r"^\(?\s*[+-]?\d+(?:[.,]\d+)?\s*(?:-|–|—|~|to)\s*[+-]?\d+(?:[.,]\d+)?\s*\)?$",
    re.IGNORECASE,
)
_RE_RANGE_TOKEN = re.compile(r"^(?:-|–|—|to|below|above|upto)$", re.IGNORECASE)
_RE_FLAG = re.compile(r"^(?:[HL*↑↓!]+|high|low|normal|abnormal|critical|borderline|elevated|decreased)$", re.IGNORECASE)
_RE_DATE = re.compile(
    r"(?:\b\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}\b|\b\d{4}[/\-.]\d{1,2}[/\-.]\d{1,2}\b|\b\d{1,2}[/\-\s](?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[/\-\s,]*\d{2,4}\b)",
    re.IGNORECASE,
)
_RE_TIME = re.compile(r"\b\d{1,2}:\d{2}(?::\d{2})?\s*(?:am|pm)?\b", re.IGNORECASE)
_RE_QUALITATIVE = re.compile(
    r"^(?:negative|positive|reactive|non-?reactive|absent|present|nil|none|trace|detected|not|normal|clear|pale|yellow|amber|straw|cloudy|turbid|acidic|alkaline|yellowish|dark|light|equivocal|indeterminate|borderline|seen|unseen|adequate|inadequate|[1-4]\+)$",
    re.IGNORECASE,
)
_RE_PUNCT_ONLY = re.compile(r"^[^A-Za-z0-9]+$")
_RE_PAGE_X_OF_Y = re.compile(r"^(?:page|pg\.?|p\.?)$|^\d+\s*/\s*\d+$", re.IGNORECASE)

_METHOD_KEYWORDS: frozenset[str] = frozenset(
    {
        "method",
        "calculated",
        "impedance",
        "impedence",
        "spectrophotometer",
        "spectrophotometry",
        "photometry",
        "photometric",
        "colorimetric",
        "enzymatic",
        "elisa",
        "clia",
        "eclia",
        "hplc",
        "immunoassay",
        "chemiluminescence",
        "immunoturbidimetry",
        "turbidimetric",
        "ise",
        "kinetic",
        "hexokinase",
        "god-pod",
        "jaffe",
        "biuret",
        "bcg",
        "westergren",
        "microscopy",
        "automated",
        "flow",
        "cytometry",
        "electronic",
        "pulse",
        "scattering",
        "cmia",
        "fluoro",
        "reagent",
        "assay",
        "derived",
        "friedewald",
        "cg",
        "ckd-epi",
    }
)

_HEADER_KEYWORDS: frozenset[str] = frozenset(
    {
        "test",
        "parameter",
        "investigation",
        "analyte",
        "description",
        "result",
        "results",
        "value",
        "observed",
        "unit",
        "units",
        "ref",
        "ref.",
        "reference",
        "interval",
        "range",
        "bio",
        "bio.",
        "biological",
        "normal",
        "method",
        "flag",
        "status",
        "previous",
        "prior",
        "patient",
        "age",
        "gender",
        "sex",
        "dob",
        "uhid",
        "mrn",
        "collected",
        "received",
        "reported",
        "registered",
        "sample",
        "specimen",
        "accession",
        "referred",
        "physician",
        "doctor",
        "consultant",
        "department",
        "laboratory",
        "diagnostics",
        "accredited",
        "nabl",
        "cap",
        "iso",
        "page",
        "end",
        "report",
    }
)

_CONDITION_KEYWORDS: frozenset[str] = frozenset(
    {
        "male",
        "female",
        "males",
        "females",
        "adult",
        "adults",
        "child",
        "children",
        "infant",
        "newborn",
        "neonate",
        "pediatric",
        "pregnant",
        "pregnancy",
        "trimester",
        "fasting",
        "random",
        "desirable",
        "borderline",
        "optimal",
        "prediabetes",
        "diabetic",
        "diabetes",
        "non-diabetic",
        "acceptable",
        "yrs",
        "yr",
        "years",
        "months",
        "days",
        "follicular",
        "luteal",
        "ovulatory",
        "menopausal",
        "postmenopausal",
    }
)


def normalize_unit_token(text: str) -> str:
    s = text.strip().lower()
    s = (
        s.replace("µ", "u")
        .replace("μ", "u")
        .replace("³", "3")
        .replace("²", "2")
        .replace("⁹", "9")
        .replace("⁶", "6")
        .replace("·", "")
    )
    return re.sub(r"\s+", "", s).strip("()[]{}:;,.")


@lru_cache(maxsize=2)
def load_unit_lexicon(tsv_path: str | None = None) -> frozenset[str]:
    units = set(_EXTRA_UNITS)
    path = Path(tsv_path) if tsv_path else _DEFAULT_LOINC_TSV
    if path.exists():
        with gzip.open(path, "rt", encoding="utf-8", errors="ignore") as fh:
            header_cols: list[str] | None = None
            unit_idx = -1
            for line in fh:
                if line.startswith("#"):
                    continue
                cols = line.rstrip("\n").split("\t")
                if header_cols is None:
                    header_cols = cols
                    if "EXAMPLE_UCUM_UNITS" in header_cols:
                        unit_idx = header_cols.index("EXAMPLE_UCUM_UNITS")
                    continue
                if unit_idx >= 0 and unit_idx < len(cols) and cols[unit_idx]:
                    for tok in cols[unit_idx].split(";"):
                        norm = normalize_unit_token(tok)
                        if norm:
                            units.add(norm)
    return frozenset(units)


def _fnv1a_32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h ^= b
        h = (h * 0x01000193) & 0xFFFFFFFF
    return h


def hash_text_ngrams(
    text: str,
    *,
    num_buckets: int = NUM_HASH_BUCKETS,
    max_ngrams: int = MAX_NGRAMS_PER_BOX,
) -> np.ndarray:
    """Hash word + char 3/4/5-grams deterministically into [1, num_buckets-1].

    Slot 0 is strictly reserved for padding so ONNX exports can use standard
    masked mean pooling over nn.Embedding(..., padding_idx=0).
    """
    out = np.zeros(max_ngrams, dtype=np.int64)
    norm = re.sub(r"\s+", " ", text.strip().lower())
    if not norm:
        return out

    # Replace digits with '0' in a secondary shape token so numeric magnitudes share buckets.
    shape = re.sub(r"\d", "0", norm)
    tokens: list[str] = [f"w:{norm}", f"s:{shape}"]
    padded = f"<{norm}>"
    n_len = len(padded)
    for n in (3, 4, 5):
        if n_len < n:
            continue
        for i in range(n_len - n + 1):
            tokens.append(f"c{n}:{padded[i : i + n]}")
            if len(tokens) >= max_ngrams:
                break
        if len(tokens) >= max_ngrams:
            break

    usable = num_buckets - 1
    for i, tok in enumerate(tokens[:max_ngrams]):
        out[i] = 1 + (_fnv1a_32(tok.encode("utf-8", errors="ignore")) % usable)
    return out


def _norm_repeat_text(text: str) -> str:
    return re.sub(r"\s+", " ", text.strip().lower())


def build_doc_repeat_index(pages: list[dict[str, Any]]) -> dict[str, list[tuple[int, float]]]:
    """Map normalized box text -> list of (page_number, top/height) across a document."""
    index: dict[str, list[tuple[int, float]]] = defaultdict(list)
    for p in pages:
        h = max(float(p.get("height", 1.0)), 1.0)
        pnum = int(p.get("page_number", 1))
        for b in p.get("boxes") or ():
            key = _norm_repeat_text(b.get("text", ""))
            if not key or len(key) < 2:
                continue
            index[key].append((pnum, float(b["top"]) / h))
    return index


def _safe_clip(val: float, lo: float = -10.0, hi: float = 10.0) -> float:
    if math.isnan(val) or math.isinf(val):
        return 0.0
    return max(lo, min(hi, val))


def sort_boxes_visual_order(boxes: list[dict[str, Any]]) -> list[int]:
    """Return original indices ordered top-to-bottom by visual line, left-to-right."""
    n = len(boxes)
    if n <= 1:
        return list(range(n))
    heights = [max(float(b["bottom"]) - float(b["top"]), 1e-4) for b in boxes]
    median_bh = max(float(np.median(heights)), 1e-4)
    line_tol = max(0.6 * median_bh, 2.0)

    cys = [0.5 * (float(b["top"]) + float(b["bottom"])) for b in boxes]
    lefts = [float(b["left"]) for b in boxes]
    by_y = sorted(range(n), key=lambda i: (cys[i], lefts[i], i))

    lines: list[list[int]] = []
    cur_line = [by_y[0]]
    cur_y_sum = cys[by_y[0]]
    for idx in by_y[1:]:
        line_y = cur_y_sum / len(cur_line)
        if abs(cys[idx] - line_y) <= line_tol:
            cur_line.append(idx)
            cur_y_sum += cys[idx]
        else:
            lines.append(sorted(cur_line, key=lambda k: (lefts[k], cys[k], k)))
            cur_line = [idx]
            cur_y_sum = cys[idx]
    lines.append(sorted(cur_line, key=lambda k: (lefts[k], cys[k], k)))
    return [idx for ln in lines for idx in ln]


def extract_page_features(
    page: dict[str, Any],
    *,
    repeat_index: dict[str, list[tuple[int, float]]] | None = None,
    page_count: int | None = None,
    unit_lexicon: frozenset[str] | None = None,
    include_labels: bool = False,
) -> dict[str, np.ndarray]:
    """Build feature arrays (and optional supervision targets) for one PDF page."""
    raw_boxes = page.get("boxes") or []
    n = len(raw_boxes)
    if unit_lexicon is None:
        unit_lexicon = load_unit_lexicon()

    if n == 0:
        res: dict[str, np.ndarray] = {
            "ngram_ids": np.zeros((0, MAX_NGRAMS_PER_BOX), dtype=np.int64),
            "box_feats": np.zeros((0, NUM_BOX_FEATURES), dtype=np.float32),
            "coords": np.zeros((0, 4), dtype=np.float32),
            "visual_order": np.zeros((0,), dtype=np.int64),
        }
        if include_labels:
            res["role_ids"] = np.zeros((0,), dtype=np.int64)
            res["arc_heads"] = np.zeros((0,), dtype=np.int64)
            res["link_type_ids"] = np.zeros((0,), dtype=np.int64)
        return res

    # Canonical visual reading order removes PDFium content-stream y-inversions.
    visual_order = sort_boxes_visual_order(raw_boxes)
    boxes = [raw_boxes[i] for i in visual_order]

    w = max(float(page.get("width", 1.0)), 1.0)
    h = max(float(page.get("height", 1.0)), 1.0)
    pnum = int(page.get("page_number", 1))
    total_pages = max(int(page_count or page.get("page_count", 1)), 1)

    left = np.array([float(b["left"]) / w for b in boxes], dtype=np.float32)
    top = np.array([float(b["top"]) / h for b in boxes], dtype=np.float32)
    right = np.array([float(b["right"]) / w for b in boxes], dtype=np.float32)
    bottom = np.array([float(b["bottom"]) / h for b in boxes], dtype=np.float32)

    bw = np.maximum(right - left, 1e-4)
    bh = np.maximum(bottom - top, 1e-4)
    cx = 0.5 * (left + right)
    cy = 0.5 * (top + bottom)
    median_bh = float(np.median(bh)) if n > 0 else 0.01
    median_bh = max(median_bh, 1e-4)

    coords = np.stack([cx, cy, bw, bh], axis=-1).astype(np.float32)
    ngram_ids = np.zeros((n, MAX_NGRAMS_PER_BOX), dtype=np.int64)
    feats = np.zeros((n, NUM_BOX_FEATURES), dtype=np.float32)

    # Reading-order line grouping via cy within 0.6 * median_bh.
    line_tol = max(0.6 * median_bh, 0.004)
    y_order = np.argsort(cy, kind="mergesort")
    line_id = np.zeros(n, dtype=np.int32)
    cur_line = 0
    cur_y = float(cy[y_order[0]])
    for idx in y_order[1:]:
        if abs(float(cy[idx]) - cur_y) <= line_tol:
            line_id[idx] = cur_line
        else:
            cur_line += 1
            cur_y = float(cy[idx])
            line_id[idx] = cur_line

    line_members: dict[int, list[int]] = defaultdict(list)
    for i in range(n):
        line_members[int(line_id[i])].append(i)
    x_rank_in_line = np.zeros(n, dtype=np.float32)
    line_len_norm = np.zeros(n, dtype=np.float32)
    same_line_prev = np.zeros(n, dtype=np.float32)
    same_line_next = np.zeros(n, dtype=np.float32)
    for members in line_members.values():
        members.sort(key=lambda idx: float(left[idx]))
        m = len(members)
        denom = max(m - 1, 1)
        for pos, idx in enumerate(members):
            x_rank_in_line[idx] = pos / denom if m > 1 else 0.0
            line_len_norm[idx] = min(m / 12.0, 1.0)
            if idx > 0 and line_id[idx] == line_id[idx - 1]:
                same_line_prev[idx] = 1.0
            if idx + 1 < n and line_id[idx] == line_id[idx + 1]:
                same_line_next[idx] = 1.0

    # Column alignment counts (vectorized O(N^2) with N<=1024 is sub-millisecond).
    left_diff = np.abs(left[:, None] - left[None, :]) < 0.02
    right_diff = np.abs(right[:, None] - right[None, :]) < 0.02
    cx_diff = np.abs(cx[:, None] - cx[None, :]) < 0.02
    denom_n = float(max(n - 1, 1))
    col_left_frac = (left_diff.sum(axis=1) - 1) / denom_n
    col_right_frac = (right_diff.sum(axis=1) - 1) / denom_n
    col_cx_frac = (cx_diff.sum(axis=1) - 1) / denom_n

    # Nearest box above/below with x-overlap.
    x_overlap = np.minimum(right[:, None], right[None, :]) > np.maximum(left[:, None], left[None, :])
    dy_mat = cy[None, :] - cy[:, None]  # positive if j is below i
    above_mask = x_overlap & (dy_mat < -line_tol * 0.5)
    below_mask = x_overlap & (dy_mat > line_tol * 0.5)
    dist_above = np.where(above_mask, -dy_mat, 1.0).min(axis=1)
    dist_below = np.where(below_mask, dy_mat, 1.0).min(axis=1)

    for i, b in enumerate(boxes):
        text = str(b.get("text", ""))
        stripped = text.strip()
        lower = stripped.lower()
        norm_unit = normalize_unit_token(stripped)

        ngram_ids[i] = hash_text_ngrams(stripped)

        # Neighbor reading-order deltas.
        if i > 0:
            dx_prev = _safe_clip(float(cx[i] - cx[i - 1]), -1.0, 1.0)
            dy_prev = _safe_clip(float(cy[i] - cy[i - 1]), -1.0, 1.0)
        else:
            dx_prev, dy_prev = 0.0, 0.0
        if i + 1 < n:
            dx_next = _safe_clip(float(cx[i + 1] - cx[i]), -1.0, 1.0)
            dy_next = _safe_clip(float(cy[i + 1] - cy[i]), -1.0, 1.0)
        else:
            dx_next, dy_next = 0.0, 0.0

        # Cross-page repetition features.
        repeats = 0.0
        repeat_frac = 0.0
        if repeat_index is not None and total_pages > 1:
            rkey = _norm_repeat_text(stripped)
            hits = repeat_index.get(rkey)
            if hits:
                top_i = float(top[i])
                matched_pages = {pg for pg, t in hits if abs(t - top_i) < 0.03}
                if len(matched_pages) >= 2:
                    repeats = 1.0
                repeat_frac = min(len(matched_pages) / float(total_pages), 1.0)

        # Lexical / regex flags.
        alpha_chars = [c for c in stripped if c.isalpha()]
        is_all_caps = 1.0 if (len(alpha_chars) >= 2 and all(c.isupper() for c in alpha_chars)) else 0.0
        is_title_case = (
            1.0
            if (len(alpha_chars) >= 2 and stripped[0].isupper() and any(c.islower() for c in alpha_chars[1:]))
            else 0.0
        )
        is_num = 1.0 if _RE_PURE_NUM.match(stripped) else 0.0
        has_dig = 1.0 if _RE_HAS_DIGIT.search(stripped) else 0.0
        is_comp = 1.0 if _RE_COMP_NUM.match(stripped) else 0.0
        is_range = 1.0 if (_RE_RANGE.match(stripped) or _RE_RANGE_TOKEN.match(stripped)) else 0.0
        is_unit = 1.0 if (norm_unit in unit_lexicon) else 0.0
        is_flag = 1.0 if _RE_FLAG.match(stripped) else 0.0
        is_date = 1.0 if _RE_DATE.search(stripped) else 0.0
        is_time = 1.0 if _RE_TIME.search(stripped) else 0.0
        is_qual = 1.0 if _RE_QUALITATIVE.match(stripped) else 0.0
        is_punct = 1.0 if _RE_PUNCT_ONLY.match(stripped) else 0.0
        has_colon = 1.0 if ":" in stripped else 0.0
        has_pct = 1.0 if "%" in stripped else 0.0
        has_slash = 1.0 if "/" in stripped else 0.0
        has_paren = 1.0 if ("(" in stripped or ")" in stripped) else 0.0
        is_page = 1.0 if _RE_PAGE_X_OF_Y.match(stripped) else 0.0
        clean_word = re.sub(r"[^a-z0-9\-]", "", lower)
        is_method = 1.0 if clean_word in _METHOD_KEYWORDS else 0.0
        is_hdr = 1.0 if clean_word in _HEADER_KEYWORDS else 0.0
        is_cond = 1.0 if clean_word in _CONDITION_KEYWORDS else 0.0
        char_len_norm = min(len(stripped) / 24.0, 1.0)
        is_top_band = 1.0 if float(cy[i]) < 0.12 else 0.0
        is_bot_band = 1.0 if float(cy[i]) > 0.88 else 0.0
        is_body_band = 1.0 if (0.12 <= float(cy[i]) <= 0.88) else 0.0
        bh_ratio = _safe_clip(float(bh[i]) / median_bh, 0.0, 5.0) / 5.0
        aspect = _safe_clip(math.log((float(bw[i]) + 1e-4) / (float(bh[i]) + 1e-4)), -4.0, 4.0) / 4.0
        order_frac = i / max(n - 1, 1) if n > 1 else 0.0

        feats[i] = (
            float(left[i]),
            float(top[i]),
            float(right[i]),
            float(bottom[i]),
            float(cx[i]),
            float(cy[i]),
            float(bw[i]),
            float(bh[i]),
            bh_ratio,
            aspect,
            order_frac,
            is_top_band,
            is_body_band,
            is_bot_band,
            dx_prev,
            dy_prev,
            dx_next,
            dy_next,
            float(same_line_prev[i]),
            float(same_line_next[i]),
            float(col_left_frac[i]),
            float(col_right_frac[i]),
            float(col_cx_frac[i]),
            float(x_rank_in_line[i]),
            float(line_len_norm[i]),
            _safe_clip(float(dist_above[i]), 0.0, 1.0),
            _safe_clip(float(dist_below[i]), 0.0, 1.0),
            repeats,
            repeat_frac,
            is_num,
            has_dig,
            is_comp,
            is_range,
            is_unit,
            is_flag,
            is_date,
            is_time,
            is_qual,
            is_all_caps,
            is_title_case,
            is_punct,
            has_colon,
            has_pct,
            has_slash,
            has_paren,
            is_page,
            is_method,
            is_hdr,
            is_cond,
            char_len_norm,
        )

    result: dict[str, np.ndarray] = {
        "ngram_ids": ngram_ids,
        "box_feats": feats,
        "coords": coords,
        "visual_order": np.array(visual_order, dtype=np.int64),
    }

    if include_labels:
        id_to_pos = {int(b["id"]): pos for pos, b in enumerate(boxes)}
        role_ids = np.full(n, -100, dtype=np.int64)
        arc_heads = np.full(n, -100, dtype=np.int64)
        link_type_ids = np.full(n, -100, dtype=np.int64)
        for pos, b in enumerate(boxes):
            r = b.get("role")
            if r is not None and r in ROLE_TO_ID:
                role_ids[pos] = ROLE_TO_ID[r]
            h_id = b.get("head_box_id")
            if h_id is None:
                arc_heads[pos] = 0
                link_type_ids[pos] = LINK_TYPE_TO_ID["none"]
            elif int(h_id) in id_to_pos:
                target_pos = id_to_pos[int(h_id)]
                if target_pos == pos:
                    arc_heads[pos] = 0
                    link_type_ids[pos] = LINK_TYPE_TO_ID["none"]
                else:
                    arc_heads[pos] = target_pos + 1
                    lt = b.get("link_type") or "none"
                    link_type_ids[pos] = LINK_TYPE_TO_ID.get(lt, 0)
            else:
                arc_heads[pos] = 0
                link_type_ids[pos] = LINK_TYPE_TO_ID["none"]
        result["role_ids"] = role_ids
        result["arc_heads"] = arc_heads
        result["link_type_ids"] = link_type_ids

    return result
