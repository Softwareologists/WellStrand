"""Deterministic clinical triage rules (CAP/CLIA critical thresholds + polarity table).

Pure Python with zero ML dependencies so it can be ported 1:1 to pure Dart.
"""

from __future__ import annotations

import re
from typing import Any, Literal

TriageTier = Literal["critical", "actionable", "non_actionable_side", "normal", "unknown"]

_NUM_RE = re.compile(r"[-+]?\d+(?:\.\d+)?")
_RANGE_RE = re.compile(r"^\s*([-+]?\d+(?:\.\d+)?)\s*[-–to]+\s*([-+]?\d+(?:\.\d+)?)\s*$", re.IGNORECASE)

# Consensus CAP/CLIA critical ("panic") value bounds in standard conventional units.
# Each entry maps canonical LOINC code -> (low_critical, high_critical).
CRITICAL_THRESHOLDS: dict[str, tuple[float | None, float | None]] = {
    "2345-7": (50.0, 400.0),    # Fasting Glucose (mg/dL)
    "718-7": (7.0, 20.0),       # Hemoglobin (g/dL)
    "6690-2": (2.0, 30.0),      # WBC (10*3/uL)
    "777-3": (50.0, 1000.0),    # Platelets (10*3/uL)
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

HIGH_ONLY_CONCERN_CODES: set[str] = {
    "13457-7",  # LDL Cholesterol (calculated)
    "2089-1",   # LDL Cholesterol (direct)
    "2571-8",   # Triglycerides
    "2093-3",   # Total Cholesterol
    "43396-1",  # Non-HDL Cholesterol
    "4548-4",   # Hemoglobin A1c
    "17856-6",  # Hemoglobin A1c
    "1742-6",   # ALT
    "1920-8",   # AST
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


def _parse_float(raw: Any) -> float | None:
    if raw is None:
        return None
    m = _NUM_RE.search(str(raw).replace(",", ""))
    if not m:
        return None
    try:
        return float(m.group(0))
    except ValueError:
        return None


def _is_high_only(code: str, name_lower: str) -> bool:
    if code in HIGH_ONLY_CONCERN_CODES:
        return True
    return any(k == name_lower or k in name_lower for k in HIGH_ONLY_CONCERN_NAMES)


def _is_low_only(code: str, name_lower: str) -> bool:
    if code in LOW_ONLY_CONCERN_CODES:
        return True
    return any(k == name_lower or k in name_lower for k in LOW_ONLY_CONCERN_NAMES)


def _is_hdl(code: str, name_lower: str) -> bool:
    return code == "2085-9" or "hdl" in name_lower and "non-hdl" not in name_lower


def is_value_in_range(value: Any, range_text: str) -> bool | None:
    v = _parse_float(value)
    if v is None or not range_text:
        return None
    m = _RANGE_RE.match(range_text.strip())
    if not m:
        return None
    return float(m.group(1)) <= v <= float(m.group(2))


def classify_result_triage(item: dict[str, Any]) -> TriageTier:
    """Classifies one result fact into a deterministic clinical triage tier."""
    status = str(item.get("status", "unknown")).strip().lower()
    if status in {"criticallow", "criticalhigh", "critical_low", "critical_high", "critical"}:
        return "critical"

    code = str(item.get("canonicalCode", "")).strip()
    name_lower = str(item.get("test", "")).strip().lower()
    unit_lower = str(item.get("unit", "")).strip().lower()
    value = _parse_float(item.get("value"))

    if value is not None:
        bounds = CRITICAL_THRESHOLDS.get(code)
        if bounds is None and not code:
            bounds = CRITICAL_NAME_FALLBACKS.get(name_lower)
        if bounds is not None:
            crit_low, crit_high = bounds
            # Guard against SI unit mismatches (e.g. mmol/L glucose vs mg/dL threshold).
            unit_compatible = True
            if code == "2345-7" or name_lower == "fasting glucose":
                unit_compatible = "mg/dl" in unit_lower or not unit_lower
            elif code == "718-7" or name_lower == "hemoglobin":
                unit_compatible = "g/dl" in unit_lower or not unit_lower
            elif code == "2160-0" or name_lower == "creatinine":
                unit_compatible = "mg/dl" in unit_lower or not unit_lower
            elif code == "1975-2" or name_lower == "total bilirubin":
                unit_compatible = "mg/dl" in unit_lower or not unit_lower
            if unit_compatible:
                if crit_low is not None and value <= crit_low:
                    return "critical"
                if crit_high is not None and value >= crit_high:
                    return "critical"

    if status == "normal":
        return "normal"
    if status == "unknown" or not status:
        return "unknown"
    if status == "abnormal":
        return "actionable"

    if status == "low":
        if _is_high_only(code, name_lower):
            return "non_actionable_side"
        return "actionable"

    if status == "high":
        if _is_low_only(code, name_lower):
            if _is_hdl(code, name_lower) and value is not None and ("mg/dl" in unit_lower or not unit_lower):
                if value > EXTREME_HIGH_HDL_MG_DL:
                    return "actionable"
            return "non_actionable_side"
        return "actionable"

    return "unknown"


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
