"""Feature extraction and LightGBM reranker for LOINC candidate ranking."""

from __future__ import annotations

import math
import re
from pathlib import Path
from typing import Any

import numpy as np

from features.box_features import normalize_unit_token
from loinc_model.index import normalize_clinical_query

RANKER_FEATURE_NAMES: tuple[str, ...] = (
    "embed_sim",
    "embed_rank_rr",
    "embed_gap_top1",
    "embed_zscore",
    "exact_comp_match",
    "exact_short_match",
    "token_jaccard_comp",
    "token_jaccard_short",
    "char3_jaccard",
    "related_hit",
    "query_in_long",
    "unit_exact_hit",
    "unit_family_hit",
    "obs_has_unit",
    "cand_has_unit",
    "obs_is_percent",
    "cand_is_percent",
    "percent_mismatch",
    "specimen_match",
    "specimen_mismatch",
    "section_class_hit",
    "scale_match",
    "log_common_rank",
    "is_top_100",
    "is_top_500",
    "has_common_rank",
)

_UNIT_FAMILIES: dict[str, str] = {
    "g/dl": "mass_vol",
    "gm/dl": "mass_vol",
    "g/l": "mass_vol",
    "mg/dl": "mass_vol",
    "mg/l": "mass_vol",
    "ug/dl": "mass_vol",
    "ug/l": "mass_vol",
    "ng/dl": "mass_vol",
    "ng/ml": "mass_vol",
    "ng/l": "mass_vol",
    "pg/ml": "mass_vol",
    "mmol/l": "molar_vol",
    "umol/l": "molar_vol",
    "nmol/l": "molar_vol",
    "pmol/l": "molar_vol",
    "meq/l": "molar_vol",
    "u/l": "activity",
    "iu/l": "activity",
    "iu/ml": "activity",
    "miu/l": "activity",
    "miu/ml": "activity",
    "uiu/ml": "activity",
    "mu/l": "activity",
    "%": "percent",
    "fl": "volume",
    "pg": "mass",
    "mm/hr": "rate",
    "mm/h": "rate",
    "cells/cumm": "count",
    "cells/cu.mm": "count",
    "cells/ul": "count",
    "/cumm": "count",
    "/ul": "count",
    "10*3/ul": "count",
    "10^3/ul": "count",
    "x10^9/l": "count",
    "10*9/l": "count",
    "10*6/ul": "count",
    "million/cumm": "count",
    "million/cu.mm": "count",
    "x10^12/l": "count",
    "10*12/l": "count",
    "ml/min/1.73m2": "egfr",
    "ml/min/1.73m^2": "egfr",
    "sec": "time",
    "s": "time",
}

_SECTION_CLASS_HINTS: dict[str, tuple[str, ...]] = {
    "HEM/BC": ("cbc", "hematology", "haematology", "blood count", "coag", "esr"),
    "CHEM": ("chem", "metabolic", "liver", "lft", "renal", "kft", "kidney", "lipid", "electrolyte", "sugar", "glucose", "diabetes", "thyroid", "iron", "vitamin", "cardiac"),
    "UA": ("urine", "urinalysis", "uacr"),
    "SERO": ("sero", "immuno", "autoimmune", "viral", "infectious", "hepatitis", "hiv"),
    "MICRO": ("micro", "culture", "stool", "faec"),
    "COAG": ("coag", "pt", "inr", "aptt"),
    "DRUG/TOX": ("drug", "tox"),
    "BLDBK": ("blood bank", "group", "rh", "coombs"),
}


def _norm(text: str | None) -> str:
    if not text:
        return ""
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


def _toks(text: str) -> set[str]:
    return {t for t in _norm(text).split() if len(t) >= 2}


def _char3(text: str) -> set[str]:
    s = _norm(text).replace(" ", "")
    if len(s) < 3:
        return {s} if s else set()
    return {s[i : i + 3] for i in range(len(s) - 2)}


def _jaccard(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    return len(a & b) / len(a | b)


def compute_ranker_features(
    query: str,
    unit: str | None,
    section_hint: str | None,
    specimen: str,
    is_status: bool,
    cand: dict[str, Any],
    *,
    embed_sim: float,
    embed_rank: int,
    top1_sim: float,
    mean_sim: float,
    std_sim: float,
) -> np.ndarray:
    nq = _norm(normalize_clinical_query(query))
    q_toks = _toks(normalize_clinical_query(query))
    q_c3 = _char3(normalize_clinical_query(query))

    ncp = _norm(cand.get("cp", ""))
    nsn = _norm(cand.get("sn", ""))
    nln = _norm(cand.get("ln", ""))
    cp_toks = _toks(cand.get("cp", ""))
    sn_toks = _toks(cand.get("sn", ""))
    comp_c3 = _char3(cand.get("cp", ""))

    exact_comp = 1.0 if (nq and nq == ncp) else 0.0
    exact_short = 1.0 if (nq and nq == nsn) else 0.0
    tj_comp = _jaccard(q_toks, cp_toks)
    tj_short = _jaccard(q_toks, sn_toks)
    c3_j = _jaccard(q_c3, comp_c3)

    related_hit = 0.0
    if nq:
        for rn in cand.get("rn") or ():
            nrn = _norm(rn)
            if nrn and (nq == nrn or (len(nq) >= 3 and (nq in nrn or nrn in nq))):
                related_hit = 1.0
                break
    q_in_long = 1.0 if (nq and len(nq) >= 3 and nq in nln) else 0.0

    obs_u = normalize_unit_token(unit) if unit else ""
    cand_units = [normalize_unit_token(u) for u in (cand.get("u") or ()) if u]
    obs_has_u = 1.0 if obs_u else 0.0
    cand_has_u = 1.0 if cand_units else 0.0
    unit_exact = 1.0 if (obs_u and obs_u in cand_units) else 0.0
    obs_fam = _UNIT_FAMILIES.get(obs_u, "")
    cand_fams = {_UNIT_FAMILIES.get(u, "") for u in cand_units} - {""}
    unit_fam = 1.0 if (obs_fam and obs_fam in cand_fams) else 0.0

    obs_is_pct = 1.0 if obs_u == "%" else 0.0
    cand_text_low = f"{cand.get('sn', '')} {cand.get('ln', '')}".lower()
    cand_is_pct = 1.0 if ("%" in cand_units or "[fraction]" in cand_text_low or "[number fraction]" in cand_text_low or " % " in f" {cand_text_low} ") else 0.0
    pct_mismatch = 1.0 if (obs_has_u and (cand_has_u or cand_is_pct > 0) and obs_is_pct != cand_is_pct) else 0.0

    cand_spec = cand.get("sp", "unknown")
    spec_match = 1.0 if (specimen != "unknown" and cand_spec == specimen) else 0.0
    spec_mismatch = 1.0 if (specimen != "unknown" and cand_spec != "unknown" and cand_spec != specimen) else 0.0

    sec_low = (section_hint or "").lower()
    cand_cls = cand.get("cl", "")
    sec_hit = 0.0
    if sec_low and cand_cls in _SECTION_CLASS_HINTS:
        if any(k in sec_low for k in _SECTION_CLASS_HINTS[cand_cls]):
            sec_hit = 1.0

    cand_scale = (cand.get("sc") or "").lower()
    if is_status:
        scale_match = 1.0 if cand_scale in ("ord", "nom", "nar", "ordqn", "semiqn") else 0.0
    else:
        scale_match = 1.0 if cand_scale in ("qn", "ordqn", "semiqn") else 0.0

    rank = int(cand.get("r", 99999))
    has_rank = 1.0 if (0 < rank < 20000) else 0.0
    log_rank = math.log1p(min(max(rank, 0), 20000))
    top100 = 1.0 if (0 < rank <= 100) else 0.0
    top500 = 1.0 if (0 < rank <= 500) else 0.0

    return np.array(
        [
            float(embed_sim),
            1.0 / float(embed_rank + 1),
            float(top1_sim - embed_sim),
            float((embed_sim - mean_sim) / (std_sim + 1e-6)),
            exact_comp,
            exact_short,
            tj_comp,
            tj_short,
            c3_j,
            related_hit,
            q_in_long,
            unit_exact,
            unit_fam,
            obs_has_u,
            cand_has_u,
            obs_is_pct,
            cand_is_pct,
            pct_mismatch,
            spec_match,
            spec_mismatch,
            sec_hit,
            scale_match,
            log_rank,
            top100,
            top500,
            has_rank,
        ],
        dtype=np.float32,
    )


def build_candidate_feature_matrix(
    query: str,
    unit: str | None,
    section_hint: str | None,
    specimen: str,
    is_status: bool,
    cand_indices: list[int],
    cand_sims: dict[int, float],
    records: list[dict[str, Any]],
) -> np.ndarray:
    sims_arr = np.array([cand_sims.get(i, 0.0) for i in cand_indices], dtype=np.float32)
    top1_sim = float(sims_arr.max()) if sims_arr.size else 0.0
    mean_sim = float(sims_arr.mean()) if sims_arr.size else 0.0
    std_sim = float(sims_arr.std()) if sims_arr.size else 1.0
    order = np.argsort(-sims_arr)
    rank_of = {cand_indices[pos]: r for r, pos in enumerate(order)}

    rows = [
        compute_ranker_features(
            query,
            unit,
            section_hint,
            specimen,
            is_status,
            records[idx],
            embed_sim=float(cand_sims.get(idx, 0.0)),
            embed_rank=rank_of[idx],
            top1_sim=top1_sim,
            mean_sim=mean_sim,
            std_sim=std_sim,
        )
        for idx in cand_indices
    ]
    return np.stack(rows, axis=0) if rows else np.zeros((0, len(RANKER_FEATURE_NAMES)), dtype=np.float32)
