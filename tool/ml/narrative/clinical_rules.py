"""Deterministic clinical triage rules (CAP/CLIA critical thresholds + polarity table).

Pure Python with zero ML dependencies so it can be ported 1:1 to pure Dart.
"""

from __future__ import annotations

import re
from typing import Any, Literal

TriageTier = Literal["critical", "actionable", "non_actionable_side", "normal", "unknown"]
CriticalSide = Literal["high", "low"]
BoundKind = Literal["exact", "lt", "lte", "gt", "gte"]

_NUM_BOUND_RE = re.compile(r"^\s*(<=|>=|[<>≤≥])?\s*([-+]?\d+(?:,\d{3})*(?:\.\d+)?)\s*%?\s*$")
_NUM_TOKEN_PART = r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?"
_RANGE_TAIL = r"(?:%(?:\s+.*)?|\s+.*)?"
_RANGE_PAIR_RE = re.compile(
    rf"^\s*({_NUM_TOKEN_PART})\s*(?:[-–—]|to)\s*({_NUM_TOKEN_PART}){_RANGE_TAIL}$",
    re.IGNORECASE,
)
_RANGE_UPPER_RE = re.compile(rf"^\s*(<=|≤|<)\s*({_NUM_TOKEN_PART}){_RANGE_TAIL}$")
_RANGE_LOWER_RE = re.compile(rf"^\s*(>=|≥|>)\s*({_NUM_TOKEN_PART}){_RANGE_TAIL}$")

# Consensus CAP/CLIA critical ("panic") value bounds in standard conventional units.
# Each entry maps canonical LOINC code -> (low_critical, high_critical).
# Fallback checks use strict `<` / `>` when report status is not already "critical".
CRITICAL_THRESHOLDS: dict[str, tuple[float | None, float | None]] = {
    "2345-7": (50.0, 400.0),    # Fasting Glucose (mg/dL)
    "2339-0": (50.0, 400.0),    # Glucose (blood, mg/dL)
    "1558-6": (50.0, 400.0),    # Fasting Glucose (serum/plasma, mg/dL)
    "41653-7": (50.0, 400.0),   # Glucose (capillary/POC, mg/dL)
    "718-7": (7.0, 20.0),       # Hemoglobin (g/dL)
    "20509-6": (7.0, 20.0),     # Hemoglobin (alternate, g/dL)
    "4544-3": (20.0, 60.0),     # Hematocrit (%)
    "6690-2": (2.0, 30.0),      # WBC (10*3/uL)
    "26464-8": (2.0, 30.0),     # WBC (blood, 10*3/uL)
    "777-3": (50.0, 1000.0),    # Platelets (10*3/uL)
    "26515-7": (50.0, 1000.0),  # Platelets (blood, 10*3/uL)
    "33914-3": (15.0, None),    # eGFR (mL/min/1.73m2)
    "98979-8": (15.0, None),    # eGFR
    "62238-1": (15.0, None),    # eGFR
    "48643-1": (15.0, None),    # eGFR (MDRD non-Black)
    "48642-3": (15.0, None),    # eGFR (MDRD Black)
    "2160-0": (None, 5.0),      # Creatinine (mg/dL)
    "38483-4": (None, 5.0),     # Creatinine (blood, mg/dL)
    "3094-0": (None, 100.0),    # BUN (mg/dL)
    "1742-6": (None, 1000.0),   # ALT (U/L)
    "1743-4": (None, 1000.0),   # ALT (alternate, U/L)
    "1744-2": (None, 1000.0),   # ALT (alternate, U/L)
    "1920-8": (None, 1000.0),   # AST (U/L)
    "30239-8": (None, 1000.0),  # AST (alternate, U/L)
    "1975-2": (None, 12.0),     # Total Bilirubin (mg/dL)
    "2823-3": (2.8, 6.0),       # Potassium (mmol/L)
    "6298-4": (2.8, 6.0),       # Potassium (blood, mmol/L)
    "2951-2": (120.0, 160.0),   # Sodium (mmol/L)
    "2947-0": (120.0, 160.0),   # Sodium (blood, mmol/L)
    "2075-0": (80.0, 120.0),    # Chloride (mmol/L)
    "2028-9": (10.0, 40.0),     # CO2 / Bicarbonate (mmol/L)
    "17861-6": (6.0, 13.0),     # Calcium (mg/dL)
    "19123-9": (1.0, 4.7),      # Magnesium (mg/dL)
    "6301-6": (None, 5.0),      # INR (ratio)
    "34714-6": (None, 5.0),     # INR (alternate, ratio)
    "2524-7": (None, 4.0),      # Lactate (mmol/L)
    "32693-4": (None, 4.0),     # Lactate (alternate, mmol/L)
    "2571-8": (None, 1000.0),   # Triglycerides (mg/dL)
    "3016-3": (None, 50.0),     # TSH (mIU/L)
    "3024-7": (0.3, 4.0),       # Free T4 (ng/dL)
    "10839-9": (None, 0.4),     # Troponin I (ng/mL, conventional acute threshold)
    "30934-4": (None, 400.0),   # BNP (pg/mL)
    "3040-3": (None, 600.0),    # Lipase (U/L)
}

CRITICAL_NAME_FALLBACKS: dict[str, tuple[float | None, float | None]] = {
    "fasting glucose": (50.0, 400.0),
    "glucose": (50.0, 400.0),
    "hemoglobin": (7.0, 20.0),
    "hematocrit": (20.0, 60.0),
    "white blood cell count": (2.0, 30.0),
    "wbc": (2.0, 30.0),
    "platelet count": (50.0, 1000.0),
    "platelets": (50.0, 1000.0),
    "egfr": (15.0, None),
    "creatinine": (None, 5.0),
    "bun": (None, 100.0),
    "blood urea nitrogen": (None, 100.0),
    "alt": (None, 1000.0),
    "ast": (None, 1000.0),
    "total bilirubin": (None, 12.0),
    "potassium": (2.8, 6.0),
    "sodium": (120.0, 160.0),
    "chloride": (80.0, 120.0),
    "co2": (10.0, 40.0),
    "bicarbonate": (10.0, 40.0),
    "calcium": (6.0, 13.0),
    "magnesium": (1.0, 4.7),
    "inr": (None, 5.0),
    "lactate": (None, 4.0),
    "lactic acid": (None, 4.0),
    "triglycerides": (None, 1000.0),
    "tsh": (None, 50.0),
    "free t4": (0.3, 4.0),
    "troponin": (None, 0.4),
    "troponin i": (None, 0.4),
    "bnp": (None, 400.0),
    "lipase": (None, 600.0),
}

_WBC_CONV: dict[str, float] = {
    "10*3/ul": 1.0,
    "103/ul": 1.0,
    "10e3/ul": 1.0,
    "10x3/ul": 1.0,
    "10*3/mm3": 1.0,
    "103/mm3": 1.0,
    "10e3/mm3": 1.0,
    "10x3/mm3": 1.0,
    "10*9/l": 1.0,
    "109/l": 1.0,
    "10e9/l": 1.0,
    "10x9/l": 1.0,
    "k/ul": 1.0,
    "k/mm3": 1.0,
    "thou/ul": 1.0,
    "thou/mm3": 1.0,
    "/ul": 0.001,
    "cells/ul": 0.001,
    "/mm3": 0.001,
    "/cumm": 0.001,
}
_HGB_CONV: dict[str, float] = {"g/dl": 1.0, "g/l": 0.1, "mmol/l": 1.6114}
_HCT_CONV: dict[str, float] = {"%": 1.0, "l/l": 100.0}
_GLC_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 18.0182}
_EGFR_CONV: dict[str, float] = {"ml/min": 1.0, "ml/min/1.73m2": 1.0}
_CREAT_CONV: dict[str, float] = {"mg/dl": 1.0, "umol/l": 1.0 / 88.4}
_BUN_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 2.801}
_ELECTROLYTE_CONV: dict[str, float] = {"mmol/l": 1.0, "meq/l": 1.0}
_CA_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 4.008}
_MG_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 2.4305}
_INR_CONV: dict[str, float] = {"ratio": 1.0, "inr": 1.0, "1": 1.0}
_LACTATE_CONV: dict[str, float] = {"mmol/l": 1.0, "mg/dl": 1.0 / 9.008}
_TG_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 88.57}
_CHOL_CONV: dict[str, float] = {"mg/dl": 1.0, "mmol/l": 38.67}
_TSH_CONV: dict[str, float] = {"miu/l": 1.0, "uiu/ml": 1.0, "mu/l": 1.0, "uu/ml": 1.0}
_FT4_CONV: dict[str, float] = {"ng/dl": 1.0, "pmol/l": 1.0 / 12.87}
_ENZYME_U_CONV: dict[str, float] = {"u/l": 1.0, "iu/l": 1.0}
_TROP_CONV: dict[str, float] = {"ng/ml": 1.0, "ug/l": 1.0, "ng/l": 0.001, "pg/ml": 0.001}
_BNP_CONV: dict[str, float] = {"pg/ml": 1.0, "ng/l": 1.0}
_HBA1C_CONV: dict[str, float] = {"%": 1.0}  # mmol/mol handled as affine in to_canonical_value

# Maps metric LOINC -> {normalized_unit_string: multiplier} to canonical unit.
_UNIT_CONVERTERS_BY_CODE: dict[str, dict[str, float]] = {
    "2345-7": _GLC_CONV,
    "2339-0": _GLC_CONV,
    "1558-6": _GLC_CONV,
    "41653-7": _GLC_CONV,
    "718-7": _HGB_CONV,
    "20509-6": _HGB_CONV,
    "4544-3": _HCT_CONV,
    "6690-2": _WBC_CONV,
    "26464-8": _WBC_CONV,
    "777-3": _WBC_CONV,
    "26515-7": _WBC_CONV,
    "33914-3": _EGFR_CONV,
    "98979-8": _EGFR_CONV,
    "62238-1": _EGFR_CONV,
    "48643-1": _EGFR_CONV,
    "48642-3": _EGFR_CONV,
    "2160-0": _CREAT_CONV,
    "38483-4": _CREAT_CONV,
    "3094-0": _BUN_CONV,
    "1742-6": _ENZYME_U_CONV,
    "1743-4": _ENZYME_U_CONV,
    "1744-2": _ENZYME_U_CONV,
    "1920-8": _ENZYME_U_CONV,
    "30239-8": _ENZYME_U_CONV,
    "6768-6": _ENZYME_U_CONV,
    "3040-3": _ENZYME_U_CONV,
    "1975-2": {"mg/dl": 1.0, "umol/l": 1.0 / 17.1},
    "1968-7": {"mg/dl": 1.0, "umol/l": 1.0 / 17.1},
    "2823-3": _ELECTROLYTE_CONV,
    "6298-4": _ELECTROLYTE_CONV,
    "2951-2": _ELECTROLYTE_CONV,
    "2947-0": _ELECTROLYTE_CONV,
    "2075-0": _ELECTROLYTE_CONV,
    "2028-9": _ELECTROLYTE_CONV,
    "17861-6": _CA_CONV,
    "19123-9": _MG_CONV,
    "6301-6": _INR_CONV,
    "34714-6": _INR_CONV,
    "2524-7": _LACTATE_CONV,
    "32693-4": _LACTATE_CONV,
    "2571-8": _TG_CONV,
    "2093-3": _CHOL_CONV,
    "13457-7": _CHOL_CONV,
    "2089-1": _CHOL_CONV,
    "2085-9": _CHOL_CONV,
    "43396-1": _CHOL_CONV,
    "4548-4": _HBA1C_CONV,
    "17856-6": _HBA1C_CONV,
    "3016-3": _TSH_CONV,
    "3024-7": _FT4_CONV,
    "10839-9": _TROP_CONV,
    "30934-4": _BNP_CONV,
}

_NAME_TO_CONV_CODE: dict[str, str] = {
    "fasting glucose": "2345-7",
    "glucose": "2339-0",
    "hemoglobin": "718-7",
    "hematocrit": "4544-3",
    "white blood cell count": "6690-2",
    "wbc": "6690-2",
    "platelet count": "777-3",
    "platelets": "777-3",
    "egfr": "33914-3",
    "creatinine": "2160-0",
    "bun": "3094-0",
    "blood urea nitrogen": "3094-0",
    "alt": "1742-6",
    "ast": "1920-8",
    "alp": "6768-6",
    "alkaline phosphatase": "6768-6",
    "lipase": "3040-3",
    "total bilirubin": "1975-2",
    "direct bilirubin": "1968-7",
    "potassium": "2823-3",
    "sodium": "2951-2",
    "chloride": "2075-0",
    "co2": "2028-9",
    "bicarbonate": "2028-9",
    "calcium": "17861-6",
    "magnesium": "19123-9",
    "inr": "6301-6",
    "lactate": "2524-7",
    "lactic acid": "2524-7",
    "triglycerides": "2571-8",
    "total cholesterol": "2093-3",
    "ldl cholesterol": "13457-7",
    "ldl": "13457-7",
    "hdl cholesterol": "2085-9",
    "hdl": "2085-9",
    "non-hdl cholesterol": "43396-1",
    "hemoglobin a1c": "4548-4",
    "hba1c": "4548-4",
    "tsh": "3016-3",
    "free t4": "3024-7",
    "troponin": "10839-9",
    "troponin i": "10839-9",
    "bnp": "30934-4",
}

HIGH_ONLY_CONCERN_CODES: set[str] = {
    "2160-0",   # Creatinine
    "38483-4",  # Creatinine (blood)
    "3094-0",   # BUN
    "13457-7",  # LDL Cholesterol (calculated)
    "2089-1",   # LDL Cholesterol (direct)
    "2571-8",   # Triglycerides
    "2093-3",   # Total Cholesterol
    "43396-1",  # Non-HDL Cholesterol
    "9830-1",   # Total Cholesterol/HDL Ratio
    "1742-6",   # ALT
    "1743-4",   # ALT (alternate)
    "1744-2",   # ALT (alternate)
    "1920-8",   # AST
    "30239-8",  # AST (alternate)
    "1975-2",   # Total Bilirubin
    "1968-7",   # Direct Bilirubin
    "3084-1",   # Uric Acid
    "1988-5",   # CRP
    "30522-7",  # hs-CRP
    "4537-7",   # ESR
    "2524-7",   # Lactate
    "32693-4",  # Lactate (alternate)
    "10839-9",  # Troponin I
    "30934-4",  # BNP / NT-proBNP
    "3040-3",   # Lipase
}

HIGH_ONLY_CONCERN_NAMES: set[str] = {
    "creatinine",
    "bun",
    "blood urea nitrogen",
    "ldl cholesterol",
    "triglycerides",
    "total cholesterol",
    "non-hdl cholesterol",
    "total cholesterol/hdl ratio",
    "ldl/hdl ratio",
    "alt",
    "ast",
    "total bilirubin",
    "direct bilirubin",
    "uric acid",
    "c-reactive protein",
    "hs-crp",
    "crp",
    "esr",
    "lactate",
    "lactic acid",
    "troponin",
    "troponin i",
    "bnp",
    "nt-probnp",
    "lipase",
}

LOW_ONLY_CONCERN_CODES: set[str] = {
    "33914-3",  # eGFR
    "98979-8",  # eGFR
    "62238-1",  # eGFR
    "48643-1",  # eGFR (MDRD non-Black)
    "48642-3",  # eGFR (MDRD Black)
    "2085-9",   # HDL Cholesterol
}

LOW_ONLY_CONCERN_NAMES: set[str] = {
    "egfr",
    "hdl cholesterol",
    "hdl",
}

_KNOWN_TWO_SIDED_CODES: frozenset[str] = frozenset(
    {
        "2345-7", "2339-0", "1558-6", "41653-7",
        "4548-4", "17856-6",
        "6768-6",
        "718-7", "20509-6", "4544-3", "789-8",
        "6690-2", "26464-8",
        "777-3", "26515-7",
        "2823-3", "6298-4", "2951-2", "2947-0", "2075-0", "2028-9",
        "17861-6", "19123-9",
        "6301-6", "34714-6",
        "3016-3", "3024-7", "3051-0",
        "2276-4", "2498-4",
        "1989-3", "2132-9",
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


def parse_numeric_bound(raw: Any) -> tuple[float | None, BoundKind]:
    """Parse numeric value with optional censored comparator (`<`, `<=`, `≤`, `>`, `>=`, `≥`)."""
    if raw is None:
        return (None, "exact")
    m = _NUM_BOUND_RE.match(str(raw).strip())
    if not m:
        return (None, "exact")
    op = m.group(1) or ""
    try:
        val = float(m.group(2).replace(",", ""))
    except ValueError:
        return (None, "exact")
    if op == "<":
        return (val, "lt")
    if op in {"<=", "≤"}:
        return (val, "lte")
    if op == ">":
        return (val, "gt")
    if op in {">=", "≥"}:
        return (val, "gte")
    return (val, "exact")


def _parse_float(raw: Any) -> float | None:
    return parse_numeric_bound(raw)[0]


_URINE_OR_QUAL_CODES: frozenset[str] = frozenset(
    {
        "5792-7",  # Urine Glucose
        "5797-6",  # Urine Ketones
        "5804-0",  # Urine Protein
        "5794-3",  # Urine Blood
        "5802-4",  # Urine Nitrite
    }
)


def normalize_unit(raw: str) -> str:
    s = (
        raw.strip()
        .lower()
        .replace(" ", "")
        .replace("µ", "u")
        .replace("μ", "u")
        .replace("²", "2")
        .replace("³", "3")
        .replace("⁹", "9")
        .replace("×", "x")
        .replace("^", "")
    )
    if s.startswith("x10"):
        s = s[1:]
    return s


_normalize_unit = normalize_unit


def to_canonical_value(
    code: str,
    name_lower: str,
    value: float,
    unit_lower: str,
) -> tuple[float, bool]:
    """Convert value to canonical conventional unit when supported; return (val, compatible).

    Never assumes conventional US units when the unit string is empty.
    """
    conv_code = code if code in _UNIT_CONVERTERS_BY_CODE else _NAME_TO_CONV_CODE.get(name_lower, "")
    unit_norm = normalize_unit(unit_lower)
    if not conv_code or not unit_norm:
        return value, False
    # HbA1c IFCC (mmol/mol) -> NGSP (%) is an affine conversion.
    if conv_code in {"4548-4", "17856-6"} and unit_norm == "mmol/mol":
        return 0.09148 * value + 2.152, True
    factor = _UNIT_CONVERTERS_BY_CODE[conv_code].get(unit_norm)
    if factor is None:
        return value, False
    return value * factor, True


_to_canonical_value = to_canonical_value


def _is_high_only(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code in HIGH_ONLY_CONCERN_CODES
    return name_lower in HIGH_ONLY_CONCERN_NAMES or bool(_HIGH_ONLY_NAME_RE.search(name_lower))


def _is_low_only(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code in LOW_ONLY_CONCERN_CODES
    if "non-hdl" in name_lower or "non hdl" in name_lower or "ratio" in name_lower:
        return False
    return name_lower in LOW_ONLY_CONCERN_NAMES or bool(_LOW_ONLY_NAME_RE.search(name_lower))


def is_hdl(code: str, name_lower: str) -> bool:
    if code in _KNOWN_POLARITY_CODES:
        return code == "2085-9"
    return (
        "hdl" in name_lower
        and "non-hdl" not in name_lower
        and "non hdl" not in name_lower
        and "ratio" not in name_lower
    )


_is_hdl = is_hdl


def _crosses_low_strict(value: float, bound_kind: BoundKind, limit: float) -> bool:
    return (bound_kind in {"exact", "lte"} and value < limit) or (bound_kind == "lt" and value <= limit)


def _crosses_high_strict(value: float, bound_kind: BoundKind, limit: float) -> bool:
    return (bound_kind in {"exact", "gte"} and value > limit) or (bound_kind == "gt" and value >= limit)


def from_canonical_value(
    code: str,
    name_lower: str,
    canon_value: float,
    target_unit_lower: str,
) -> tuple[float, bool]:
    """Convert canonical conventional value to target unit; handle affine HbA1c inverse."""
    conv_code = code if code in _UNIT_CONVERTERS_BY_CODE else _NAME_TO_CONV_CODE.get(name_lower, "")
    unit_norm = normalize_unit(target_unit_lower)
    if not conv_code or not unit_norm:
        return canon_value, False
    if conv_code in {"4548-4", "17856-6"} and unit_norm == "mmol/mol":
        return (canon_value - 2.152) / 0.09148, True
    factor = _UNIT_CONVERTERS_BY_CODE[conv_code].get(unit_norm)
    if factor is None or factor == 0.0:
        return canon_value, False
    return canon_value / factor, True


def resolve_clinical_polarity(code: str, name_lower: str) -> Literal["high_only", "low_only", "two_sided"]:
    """Return canonical clinical polarity for an analyte."""
    if _is_high_only(code, name_lower):
        return "high_only"
    if _is_low_only(code, name_lower):
        return "low_only"
    return "two_sided"


def _build_known_unit_tokens() -> frozenset[str]:
    tokens: set[str] = {
        "%",
        "u/l",
        "iu/l",
        "k/ul",
        "m/ul",
        "g/dl",
        "g/l",
        "mg/dl",
        "ug/dl",
        "ug/l",
        "ng/dl",
        "ng/ml",
        "ng/l",
        "pg/ml",
        "uiu/ml",
        "miu/l",
        "mu/l",
        "uu/ml",
        "meq/l",
        "mmol/l",
        "umol/l",
        "pmol/l",
        "mmol/mol",
        "ml/min",
        "ml/min/1.73m2",
        "10*3/ul",
        "103/ul",
        "10e3/ul",
        "10x3/ul",
        "10*6/ul",
        "106/ul",
        "10e6/ul",
        "10x6/ul",
        "10*9/l",
        "109/l",
        "10e9/l",
        "10x9/l",
        "10*12/l",
        "1012/l",
        "10e12/l",
        "fl",
        "pg",
        "mm/hr",
        "sec",
        "s",
        "ratio",
        "inr",
        "l/l",
    }
    for conv_map in _UNIT_CONVERTERS_BY_CODE.values():
        tokens.update(conv_map.keys())
    return frozenset(tokens)


_KNOWN_UNIT_TOKENS: frozenset[str] = _build_known_unit_tokens()


def _extract_range_unit(range_text: str) -> str:
    """Extract only a known leading unit token from range tail; ignore qualifiers like `(fasting)`."""
    rng = range_text.strip()
    m = _RANGE_PAIR_RE.match(rng)
    if m:
        tail = rng[m.end(2) :].strip()
    else:
        m_up = _RANGE_UPPER_RE.match(rng)
        if m_up:
            tail = rng[m_up.end(2) :].strip()
        else:
            m_lo = _RANGE_LOWER_RE.match(rng)
            if m_lo:
                tail = rng[m_lo.end(2) :].strip()
            else:
                return ""
    if not tail or tail.startswith("("):
        return ""
    # Handle leading compound forms like "10*3/uL (adult)" or "mg/dL fasting" or "% optimal".
    if tail.startswith("%"):
        return "%"
    first_tok = tail.split("(", 1)[0].strip().split()[0].rstrip(",;.")
    if not first_tok:
        return ""
    if normalize_unit(first_tok) in _KNOWN_UNIT_TOKENS:
        return first_tok
    # Handle space-separated known unit like "mL/min/1.73 m2"
    parts = tail.split("(", 1)[0].strip().split()
    if len(parts) >= 2:
        joined = "".join(parts[:2]).rstrip(",;.")
        if normalize_unit(joined) in _KNOWN_UNIT_TOKENS:
            return f"{parts[0]} {parts[1]}".rstrip(",;.")
    return ""


def parse_reference_range_raw(
    range_text: str,
) -> tuple[Literal["none", "pair", "upper", "lower"], float | None, float | None, bool, str]:
    """Parse reference range into (kind, low, high, inclusive, unit)."""
    rng = range_text.strip()
    if not rng:
        return ("none", None, None, True, "")
    unit = _extract_range_unit(rng)
    m = _RANGE_PAIR_RE.match(rng)
    if m:
        return (
            "pair",
            float(m.group(1).replace(",", "")),
            float(m.group(2).replace(",", "")),
            True,
            unit,
        )
    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up:
        inclusive = m_up.group(1) in {"<=", "≤"}
        return ("upper", None, float(m_up.group(2).replace(",", "")), inclusive, unit)
    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo:
        inclusive = m_lo.group(1) in {">=", "≥"}
        return ("lower", float(m_lo.group(2).replace(",", "")), None, inclusive, unit)
    return ("none", None, None, True, "")


def _convert_value_to_range_unit(
    v: float,
    item_unit: str,
    range_unit: str,
    *,
    code: str = "",
    name_lower: str = "",
) -> tuple[float, bool]:
    """Ensure value matches embedded range_text unit when both are present."""
    if not range_unit:
        return v, True
    ru_norm = normalize_unit(range_unit)
    if ru_norm == "%":
        if not item_unit:
            return v, True
        if normalize_unit(item_unit) == "%":
            return v, True
        # Allow HbA1c mmol/mol -> % via canonical/inverse conversion.
        v_canon, v_ok = to_canonical_value(code, name_lower, v, item_unit.lower())
        if v_ok:
            converted, r_ok = from_canonical_value(code, name_lower, v_canon, "%")
            if r_ok:
                return converted, True
        return v, False
    if not item_unit:
        return v, True
    iu_norm = normalize_unit(item_unit)
    if iu_norm == ru_norm:
        return v, True
    v_canon, v_ok = to_canonical_value(code, name_lower, v, item_unit.lower())
    if v_ok:
        converted, r_ok = from_canonical_value(code, name_lower, v_canon, range_unit.lower())
        if r_ok:
            return converted, True
    return v, False


def compare_value_to_range(
    value: Any,
    range_text: str,
    *,
    unit: str = "",
    code: str = "",
    name_lower: str = "",
) -> Literal["high", "low"] | None:
    """Compare numeric/censored value against range_text respecting strict vs inclusive bounds."""
    v, bound_kind = parse_numeric_bound(value)
    rng = range_text.strip()
    if v is None or not rng:
        return None
    rng_unit = _extract_range_unit(rng)
    if rng_unit and unit:
        v, compatible = _convert_value_to_range_unit(
            v, unit, rng_unit, code=code, name_lower=name_lower
        )
        if not compatible:
            return None
    m = _RANGE_PAIR_RE.match(rng)
    if m:
        low = float(m.group(1).replace(",", ""))
        high = float(m.group(2).replace(",", ""))
        if _crosses_high_strict(v, bound_kind, high):
            return "high"
        if _crosses_low_strict(v, bound_kind, low):
            return "low"
        return None
    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up:
        inclusive = m_up.group(1) in {"<=", "≤"}
        limit = float(m_up.group(2).replace(",", ""))
        if inclusive:
            if _crosses_high_strict(v, bound_kind, limit):
                return "high"
        elif bound_kind in {"exact", "gt", "gte"} and v >= limit:
            return "high"
        return None
    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo:
        inclusive = m_lo.group(1) in {">=", "≥"}
        limit = float(m_lo.group(2).replace(",", ""))
        if inclusive:
            if _crosses_low_strict(v, bound_kind, limit):
                return "low"
        elif bound_kind in {"exact", "lt", "lte"} and v <= limit:
            return "low"
        return None
    return None


def is_value_in_range(
    value: Any,
    range_text: str,
    *,
    unit: str = "",
    code: str = "",
    name_lower: str = "",
) -> bool | None:
    """Return True if guaranteed in range, False if guaranteed outside, else None."""
    v, bound_kind = parse_numeric_bound(value)
    rng = range_text.strip()
    if v is None or not rng:
        return None
    rng_unit = _extract_range_unit(rng)
    if rng_unit and unit:
        v, compatible = _convert_value_to_range_unit(
            v, unit, rng_unit, code=code, name_lower=name_lower
        )
        if not compatible:
            return None
    side = compare_value_to_range(value, rng, unit=unit, code=code, name_lower=name_lower)
    if side is not None:
        return False
    m = _RANGE_PAIR_RE.match(rng)
    if m:
        low = float(m.group(1).replace(",", ""))
        high = float(m.group(2).replace(",", ""))
        if bound_kind == "exact":
            return low <= v <= high
        return None
    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up:
        inclusive = m_up.group(1) in {"<=", "≤"}
        limit = float(m_up.group(2).replace(",", ""))
        if inclusive:
            return True if (bound_kind in {"exact", "lt", "lte"} and v <= limit) else None
        if (bound_kind == "exact" and v < limit) or (bound_kind == "lt" and v <= limit) or (bound_kind == "lte" and v < limit):
            return True
        return None
    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo:
        inclusive = m_lo.group(1) in {">=", "≥"}
        limit = float(m_lo.group(2).replace(",", ""))
        if inclusive:
            return True if (bound_kind in {"exact", "gt", "gte"} and v >= limit) else None
        if (bound_kind == "exact" and v > limit) or (bound_kind == "gt" and v >= limit) or (bound_kind == "gte" and v > limit):
            return True
        return None
    return None


def _lookup_critical_bounds(code: str, name_lower: str) -> tuple[float | None, float | None] | None:
    bounds = CRITICAL_THRESHOLDS.get(code)
    if (
        bounds is None
        and code not in HIGH_ONLY_CONCERN_CODES
        and code not in LOW_ONLY_CONCERN_CODES
        and code not in _URINE_OR_QUAL_CODES
    ):
        bounds = CRITICAL_NAME_FALLBACKS.get(name_lower)
    return bounds


def classify_result_triage_detail(item: dict[str, Any]) -> tuple[TriageTier, CriticalSide | None]:
    """Classify one result fact into (tier, critical_side).

    `critical_side` is "high" or "low" when a critical flag or bound fired, else None.
    """
    status = str(item.get("status", "unknown")).strip().lower()
    if status in {"criticalhigh", "critical_high"}:
        return ("critical", "high")
    if status in {"criticallow", "critical_low"}:
        return ("critical", "low")

    code = str(item.get("canonicalCode", "")).strip()
    name_lower = str(item.get("test", "")).strip().lower()
    unit_lower = str(item.get("unit", "")).strip().lower()
    range_text = str(item.get("range", "")).strip()
    raw_value, bound_kind = parse_numeric_bound(item.get("value"))

    if status == "normal":
        # Preserve age-specific/lab-approved normals when range_text is absent or includes the value;
        # only escalate if the numeric value explicitly contradicts its own reference range.
        if raw_value is not None and range_text:
            in_rng = is_value_in_range(
                item.get("value"), range_text, unit=unit_lower, code=code, name_lower=name_lower
            )
            if in_rng is False:
                bounds = _lookup_critical_bounds(code, name_lower)
                if bounds is not None:
                    crit_low, crit_high = bounds
                    canon_val, unit_compatible = _to_canonical_value(code, name_lower, raw_value, unit_lower)
                    if unit_compatible:
                        if crit_low is not None and _crosses_low_strict(canon_val, bound_kind, crit_low):
                            return ("critical", "low")
                        if crit_high is not None and _crosses_high_strict(canon_val, bound_kind, crit_high):
                            return ("critical", "high")
        return ("normal", None)

    if status == "critical":
        if raw_value is not None:
            bounds = _lookup_critical_bounds(code, name_lower)
            if bounds is not None:
                crit_low, crit_high = bounds
                canon_val, unit_compatible = _to_canonical_value(code, name_lower, raw_value, unit_lower)
                if unit_compatible:
                    if crit_low is not None and bound_kind in {"exact", "lt", "lte"} and canon_val <= crit_low:
                        return ("critical", "low")
                    if crit_high is not None and bound_kind in {"exact", "gt", "gte"} and canon_val >= crit_high:
                        return ("critical", "high")
            if range_text:
                inferred_side = compare_value_to_range(
                    item.get("value"), range_text, unit=unit_lower, code=code, name_lower=name_lower
                )
                if inferred_side in {"high", "low"}:
                    return ("critical", inferred_side)
        return ("critical", None)

    # Infer status when report status is unknown/empty and numeric value + range are valid.
    if (not status or status == "unknown") and raw_value is not None and range_text:
        in_rng = is_value_in_range(
            item.get("value"), range_text, unit=unit_lower, code=code, name_lower=name_lower
        )
        if in_rng is True:
            return ("normal", None)
        # Low-only concern analytes (e.g., eGFR ">60" against a paired "60–150" range) are normal.
        if in_rng is None and _is_low_only(code, name_lower) and bound_kind in {"gt", "gte"}:
            r_kind, r_low, _r_high, _r_inc, r_unit = parse_reference_range_raw(range_text)
            if r_kind == "pair" and r_low is not None:
                converted_val, compatible = _convert_value_to_range_unit(
                    raw_value, unit_lower, r_unit, code=code, name_lower=name_lower
                )
                if compatible and converted_val >= r_low:
                    return ("normal", None)
        if in_rng is False:
            inferred_side = compare_value_to_range(
                item.get("value"), range_text, unit=unit_lower, code=code, name_lower=name_lower
            )
            if inferred_side in {"high", "low"}:
                status = inferred_side

    if raw_value is not None:
        bounds = _lookup_critical_bounds(code, name_lower)
        if bounds is not None:
            crit_low, crit_high = bounds
            canon_val, unit_compatible = _to_canonical_value(code, name_lower, raw_value, unit_lower)
            if unit_compatible:
                if status != "high" and crit_low is not None and _crosses_low_strict(canon_val, bound_kind, crit_low):
                    return ("critical", "low")
                if status != "low" and crit_high is not None and _crosses_high_strict(canon_val, bound_kind, crit_high):
                    return ("critical", "high")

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
            if _is_hdl(code, name_lower) and raw_value is not None:
                # Only treat HDL as safe/non-actionable when upper-bounded <= 100 mg/dL
                # with a compatible unit. Fail safe to actionable otherwise.
                if bound_kind in {"exact", "lt", "lte"}:
                    canon_hdl, compat = _to_canonical_value(code, name_lower, raw_value, unit_lower)
                    if compat and canon_hdl <= EXTREME_HIGH_HDL_MG_DL:
                        return ("non_actionable_side", None)
                    return ("actionable", None)
                return ("actionable", None)
            return ("non_actionable_side", None)
        return ("actionable", None)

    return ("unknown", None)


def classify_result_triage(item: dict[str, Any]) -> TriageTier:
    """Classifies one result fact into a deterministic clinical triage tier."""
    return classify_result_triage_detail(item)[0]


def has_panel_reference(panel: str, tests: list[str], output_lower: str) -> bool:
    """Compatibility wrapper; canonical implementation lives in `narrative.verifier`."""
    from narrative.verifier import has_panel_reference as _has_panel_reference

    return _has_panel_reference(panel, tests, output_lower)
