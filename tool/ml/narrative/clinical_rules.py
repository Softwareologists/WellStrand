"""Deterministic clinical triage rules (CAP/CLIA critical thresholds + polarity table).

Pure Python with zero ML dependencies so it can be ported 1:1 to pure Dart.
"""

from __future__ import annotations

import re
from typing import Any, Literal

TriageTier = Literal["critical", "actionable", "non_actionable_side", "normal", "unknown"]
CriticalSide = Literal["high", "low"]
BoundKind = Literal["eq", "lt", "gt"]

_NUM_BOUND_RE = re.compile(r"^\s*(<=|>=|[<>≤≥])?\s*([-+]?\d+(?:,\d{3})*(?:\.\d+)?)")
_RANGE_RE = re.compile(r"^\s*([-+]?\d+(?:,\d{3})*(?:\.\d+)?)\s*[-–to]+\s*([-+]?\d+(?:,\d{3})*(?:\.\d+)?)\s*$", re.IGNORECASE)

# Consensus CAP/CLIA critical ("panic") value bounds in standard conventional units.
# Each entry maps canonical LOINC code -> (low_critical, high_critical).
CRITICAL_THRESHOLDS: dict[str, tuple[float | None, float | None]] = {
    "2345-7": (50.0, 400.0),    # Fasting Glucose (mg/dL)
    "2339-0": (50.0, 400.0),    # Glucose (blood, mg/dL)
    "1558-6": (50.0, 400.0),    # Fasting Glucose (serum/plasma, mg/dL)
    "718-7": (7.0, 20.0),       # Hemoglobin (g/dL)
    "20509-6": (7.0, 20.0),     # Hemoglobin (alternate, g/dL)
    "6690-2": (2.0, 30.0),      # WBC (10*3/uL)
    "26464-8": (2.0, 30.0),     # WBC (blood, 10*3/uL)
    "777-3": (50.0, 1000.0),    # Platelets (10*3/uL)
    "26515-7": (50.0, 1000.0),  # Platelets (blood, 10*3/uL)
    "33914-3": (15.0, None),    # eGFR (mL/min/1.73m2)
    "98979-8": (15.0, None),    # eGFR
    "62238-1": (15.0, None),    # eGFR
    "2160-0": (None, 5.0),      # Creatinine (mg/dL)
    "1975-2": (None, 12.0),     # Total Bilirubin (mg/dL)
    "2823-3": (2.8, 6.0),       # Potassium (mmol/L)
    "2951-2": (120.0, 160.0),   # Sodium (mmol/L)
    "3016-3": (None, 50.0),     # TSH (mIU/L)
}

CRITICAL_NAME_FALLBACKS: dict[str, tuple[float | None, float | None]] = {
    "fasting glucose": (50.0, 400.0),
    "glucose": (50.0, 400.0),
    "hemoglobin": (7.0, 20.0),
    "white blood cell count": (2.0, 30.0),
    "wbc": (2.0, 30.0),
    "platelet count": (50.0, 1000.0),
    "platelets": (50.0, 1000.0),
    "egfr": (15.0, None),
    "creatinine": (None, 5.0),
    "total bilirubin": (None, 12.0),
    "potassium": (2.8, 6.0),
    "sodium": (120.0, 160.0),
    "tsh": (None, 50.0),
}

_WBC_CONV: dict[str, float] = {
    "10*3/ul": 1.0, "10^3/ul": 1.0, "10*9/l": 1.0, "10^9/l": 1.0,
    "k/ul": 1.0, "/ul": 0.001, "cells/ul": 0.001,
}
_HGB_CONV: dict[str, float] = {"g/dl": 1.0, "g/l": 0.1, "mmol/l": 1.6114}
_GLC_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 18.0182}
_EGFR_CONV: dict[str, float] = {"ml/min": 1.0, "ml/min/1.73m2": 1.0}

# Maps metric LOINC -> {normalized_unit_string: multiplier} to canonical unit.
_UNIT_CONVERTERS_BY_CODE: dict[str, dict[str, float]] = {
    "2345-7": _GLC_CONV,
    "2339-0": _GLC_CONV,
    "1558-6": _GLC_CONV,
    "718-7": _HGB_CONV,
    "20509-6": _HGB_CONV,
    "6690-2": _WBC_CONV,
    "26464-8": _WBC_CONV,
    "777-3": _WBC_CONV,
    "26515-7": _WBC_CONV,
    "33914-3": _EGFR_CONV,
    "98979-8": _EGFR_CONV,
    "62238-1": _EGFR_CONV,
    "2160-0": {"mg/dl": 1.0, "umol/l": 1.0 / 88.4},
    "1975-2": {"mg/dl": 1.0, "umol/l": 1.0 / 17.1},
    "2823-3": {"mmol/l": 1.0, "meq/l": 1.0},
    "2951-2": {"mmol/l": 1.0, "meq/l": 1.0},
    "3016-3": {"miu/l": 1.0, "uiu/ml": 1.0},
    "2085-9": {"mg/dl": 1.0, "mmol/l": 38.67},
}

_NAME_TO_CONV_CODE: dict[str, str] = {
    "fasting glucose": "2345-7",
    "glucose": "2339-0",
    "hemoglobin": "718-7",
    "white blood cell count": "6690-2",
    "wbc": "6690-2",
    "platelet count": "777-3",
    "platelets": "777-3",
    "egfr": "33914-3",
    "creatinine": "2160-0",
    "total bilirubin": "1975-2",
    "potassium": "2823-3",
    "sodium": "2951-2",
    "tsh": "3016-3",
    "hdl cholesterol": "2085-9",
    "hdl": "2085-9",
}

HIGH_ONLY_CONCERN_CODES: set[str] = {
    "13457-7",  # LDL Cholesterol (calculated)
    "2089-1",   # LDL Cholesterol (direct)
    "2571-8",   # Triglycerides
    "2093-3",   # Total Cholesterol
    "43396-1",  # Non-HDL Cholesterol
    "4548-4",   # Hemoglobin A1c
    "17856-6",  # Hemoglobin A1c
    "1742-6",   # ALT
    "1743-4",   # ALT (alternate)
    "1744-2",   # ALT (alternate)
    "1920-8",   # AST
    "30239-8",  # AST (alternate)
    "6768-6",   # Alkaline Phosphatase
    "1975-2",   # Total Bilirubin
    "1968-7",   # Direct Bilirubin
    "3084-1",   # Uric Acid
    "30522-7",  # hs-CRP
    "4537-7",   # ESR
}

HIGH_ONLY_CONCERN_NAMES: set[str] = {
    "ldl cholesterol",
    "triglycerides",
    "total cholesterol",
    "non-hdl cholesterol",
    "hemoglobin a1c",
    "hba1c",
    "alt",
    "ast",
    "alp",
    "alkaline phosphatase",
    "total bilirubin",
    "direct bilirubin",
    "uric acid",
    "hs-crp",
    "crp",
    "esr",
}

LOW_ONLY_CONCERN_CODES: set[str] = {
    "33914-3",  # eGFR
    "98979-8",  # eGFR
    "62238-1",  # eGFR
    "2085-9",   # HDL Cholesterol
}

LOW_ONLY_CONCERN_NAMES: set[str] = {
    "egfr",
    "hdl cholesterol",
    "hdl",
}

_KNOWN_TWO_SIDED_CODES: frozenset[str] = frozenset(
    {
        "2345-7", "2339-0", "1558-6",
        "718-7", "20509-6",
        "6690-2", "26464-8",
        "777-3", "26515-7",
        "2160-0", "2823-3", "2951-2",
        "3016-3", "3024-7",
    }
)
_KNOWN_POLARITY_CODES: frozenset[str] = _KNOWN_TWO_SIDED_CODES | frozenset(HIGH_ONLY_CONCERN_CODES) | frozenset(LOW_ONLY_CONCERN_CODES)

_HIGH_ONLY_NAME_RE = re.compile(
    r"\b(?:" + "|".join(re.escape(n) for n in sorted(HIGH_ONLY_CONCERN_NAMES, key=len, reverse=True)) + r")\b",
    re.IGNORECASE,
)
_LOW_ONLY_NAME_RE = re.compile(
    r"\b(?:" + "|".join(re.escape(n) for n in sorted(LOW_ONLY_CONCERN_NAMES, key=len, reverse=True)) + r")\b",
    re.IGNORECASE,
)

# U-shaped cardiology risk threshold: HDL > 100 mg/dL flagged high is kept actionable;
# moderately elevated HDL <= 100 mg/dL is favorable / non-actionable.
EXTREME_HIGH_HDL_MG_DL = 100.0

PANEL_KEYWORDS: dict[str, tuple[str, ...]] = {
    "Blood Sugar & Metabolic": ("blood sugar", "glucose", "sugar", "a1c", "hba1c", "metabolic"),
    "Lipid Profile": ("lipid", "cholesterol", "triglyceride", "triglycerides", "ldl", "hdl", "blood fat"),
    "Complete Blood Count": (
        "blood count",
        "cbc",
        "hemoglobin",
        "oxygen",
        "white blood cell",
        "wbc",
        "red blood cell",
        "rbc",
        "platelet",
        "hematocrit",
        "mcv",
    ),
    "Kidney Function": ("kidney", "renal", "filtering", "filtration", "egfr", "creatinine", "bun", "urea"),
    "Liver Function": ("liver", "hepatic", "alt", "ast", "alp", "bilirubin", "enzyme"),
    "Thyroid Panel": ("thyroid", "tsh", "t3", "t4", "hormone"),
    "Urine Analysis": ("urine", "urinalysis", "nitrite", "ketone", "protein"),
    "Stool Examination": ("stool",),
    "Serology": ("serology", "antibody", "antigen"),
}


def parse_numeric_bound(raw: Any) -> tuple[float | None, BoundKind]:
    """Parse numeric value with optional censored comparator (`<`, `>`, `≤`, `≥`)."""
    if raw is None:
        return (None, "eq")
    m = _NUM_BOUND_RE.match(str(raw).strip())
    if not m:
        return (None, "eq")
    op = m.group(1) or ""
    try:
        val = float(m.group(2).replace(",", ""))
    except ValueError:
        return (None, "eq")
    if op in {"<", "<=", "≤"}:
        return (val, "lt")
    if op in {">", ">=", "≥"}:
        return (val, "gt")
    return (val, "eq")


def _parse_float(raw: Any) -> float | None:
    return parse_numeric_bound(raw)[0]


def _normalize_unit(raw: str) -> str:
    return raw.strip().lower().replace(" ", "").replace("µ", "u").replace("²", "2").replace("μ", "u")


def _to_canonical_value(
    code: str,
    name_lower: str,
    value: float,
    unit_lower: str,
) -> tuple[float, bool]:
    """Convert value to canonical conventional unit when supported; return (val, compatible)."""
    conv_code = code if code in _UNIT_CONVERTERS_BY_CODE else _NAME_TO_CONV_CODE.get(name_lower, "")
    unit_norm = _normalize_unit(unit_lower)
    if not conv_code:
        return value, False
    if not unit_norm:
        return value, True
    factor = _UNIT_CONVERTERS_BY_CODE[conv_code].get(unit_norm)
    if factor is None:
        return value, False
    return value * factor, True


def _is_high_only(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code in HIGH_ONLY_CONCERN_CODES
    return name_lower in HIGH_ONLY_CONCERN_NAMES or bool(_HIGH_ONLY_NAME_RE.search(name_lower))


def _is_low_only(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code in LOW_ONLY_CONCERN_CODES
    if "non-hdl" in name_lower or "non hdl" in name_lower:
        return False
    return name_lower in LOW_ONLY_CONCERN_NAMES or bool(_LOW_ONLY_NAME_RE.search(name_lower))


def _is_hdl(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code == "2085-9"
    return "hdl" in name_lower and "non-hdl" not in name_lower and "non hdl" not in name_lower


def is_value_in_range(value: Any, range_text: str) -> bool | None:
    v = _parse_float(value)
    if v is None or not range_text:
        return None
    m = _RANGE_RE.match(range_text.strip())
    if not m:
        return None
    return float(m.group(1).replace(",", "")) <= v <= float(m.group(2).replace(",", ""))


def classify_result_triage_detail(item: dict[str, Any]) -> tuple[TriageTier, CriticalSide | None]:
    """Classify one result fact into (tier, critical_side).

    `critical_side` is "high" or "low" when a critical flag or bound fired, else None.
    """
    status = str(item.get("status", "unknown")).strip().lower()
    if status in {"criticalhigh", "critical_high"}:
        return ("critical", "high")
    if status in {"criticallow", "critical_low"}:
        return ("critical", "low")
    if status == "critical":
        return ("critical", None)

    code = str(item.get("canonicalCode", "")).strip()
    name_lower = str(item.get("test", "")).strip().lower()
    unit_lower = str(item.get("unit", "")).strip().lower()
    raw_value, bound_kind = parse_numeric_bound(item.get("value"))

    # Do not run numeric critical checks on unitless readings flagged normal
    # (prevents false criticals on unitless SI values like Glucose=5.2 or Platelets=250000).
    skip_unitless_normal = not unit_lower and status == "normal"

    if raw_value is not None and not skip_unitless_normal:
        bounds = CRITICAL_THRESHOLDS.get(code)
        if bounds is None and code not in HIGH_ONLY_CONCERN_CODES and code not in LOW_ONLY_CONCERN_CODES:
            bounds = CRITICAL_NAME_FALLBACKS.get(name_lower)
        if bounds is not None:
            crit_low, crit_high = bounds
            canon_val, unit_compatible = _to_canonical_value(code, name_lower, raw_value, unit_lower)
            if unit_compatible:
                if crit_low is not None and bound_kind in {"eq", "lt"} and canon_val <= crit_low:
                    return ("critical", "low")
                if crit_high is not None and bound_kind in {"eq", "gt"} and canon_val >= crit_high:
                    return ("critical", "high")

    if status == "normal":
        return ("normal", None)
    if status == "unknown" or not status:
        return ("unknown", None)
    if status == "abnormal":
        return ("actionable", None)

    if status == "low":
        if _is_high_only(code, name_lower):
            return ("non_actionable_side", None)
        return ("actionable", None)

    if status == "high":
        if _is_low_only(code, name_lower):
            if _is_hdl(code, name_lower) and raw_value is not None and bound_kind in {"eq", "gt"}:
                canon_hdl, compat = _to_canonical_value(code, name_lower, raw_value, unit_lower)
                if compat and canon_hdl > EXTREME_HIGH_HDL_MG_DL:
                    return ("actionable", None)
            return ("non_actionable_side", None)
        return ("actionable", None)

    return ("unknown", None)


def classify_result_triage(item: dict[str, Any]) -> TriageTier:
    """Classifies one result fact into a deterministic clinical triage tier."""
    return classify_result_triage_detail(item)[0]


def has_panel_reference(panel: str, tests: list[str], output_lower: str) -> bool:
    """Returns True if output references the panel (via plain-English keyword) or any of its test names."""
    keywords = PANEL_KEYWORDS.get(panel, ())
    if any(kw in output_lower for kw in keywords):
        return True
    if panel and panel.lower() != "other results" and panel.lower() in output_lower:
        return True
    for t in tests:
        tl = t.strip().lower()
        if tl and tl in output_lower:
            return True
    return False
