"""Stage 3: clean-context hybrid LOINC matcher (unit/specimen-aware alias fast path + ONNX bi-encoder + LambdaRank)."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

import numpy as np

from eval.eval_llm_free import OnnxLoincMatcher
from features.box_features import normalize_unit_token
from loinc_model.index import format_query_text, normalize_clinical_query
from loinc_model.ranker import build_candidate_feature_matrix

_COUNT_UNITS: frozenset[str] = frozenset(
    {
        "10*3/ul",
        "10^3/ul",
        "x10^3/ul",
        "x10e3/ul",
        "x103/ul",
        "thou/ul",
        "thou/cumm",
        "k/ul",
        "10*9/l",
        "10^9/l",
        "x10^9/l",
        "cells/cumm",
        "cells/cu.mm",
        "cell/cumm",
        "cells/ul",
        "/cumm",
        "/cu.mm",
        "/ul",
        "10*6/ul",
        "10^6/ul",
        "x10^6/ul",
        "x10e6/ul",
        "x106/ul",
        "mil/ul",
        "mill/cumm",
        "million/cumm",
        "million/cu.mm",
        "m/ul",
        "10*12/l",
        "10^12/l",
        "x10^12/l",
    }
)

# WBC differential entries: (pct_loinc, abs_count_loinc)
_WBC_DIFF_CODES: dict[str, tuple[str, str]] = {
    "neutrophil": ("770-8", "751-8"),
    "neutrophils": ("770-8", "751-8"),
    "lymphocyte": ("736-9", "731-0"),
    "lymphocytes": ("736-9", "731-0"),
    "monocyte": ("5905-5", "742-7"),
    "monocytes": ("5905-5", "742-7"),
    "eosinophil": ("713-8", "711-2"),
    "eosinophils": ("713-8", "711-2"),
    "basophil": ("706-2", "704-7"),
    "basophils": ("706-2", "704-7"),
}

_URINE_EXACT_ALIASES: dict[str, str] = {
    "glucose": "25428-4",
    "urine glucose": "25428-4",
    "sugar": "25428-4",
    "protein": "2888-6",
    "urine protein": "2888-6",
    "ketone": "2514-8",
    "ketones": "2514-8",
    "urine ketones": "2514-8",
    "urine ketones random": "2514-8",
    "ph": "5803-2",
    "urine ph": "5803-2",
    "specific gravity": "5811-5",
    "sp gravity": "5811-5",
    "urobilinogen": "5818-0",
    "bilirubin": "5770-3",
    "nitrite": "5802-4",
    "nitrites": "5802-4",
    "leukocyte esterase": "5799-2",
    "leucocyte esterase": "5799-2",
    "blood": "5794-3",
    "color": "5778-6",
    "colour": "5778-6",
    "appearance": "5767-9",
    "transparency": "5767-9",
    "clarity": "5767-9",
    "pus cells": "5821-4",
    "epithelial cells": "5787-7",
    "rbc": "5808-1",
    "red blood cells": "5808-1",
    "casts": "5772-9",
    "crystals": "5782-8",
}

_BLOOD_CORE_ALIASES: dict[str, str] = {
    "hemoglobin": "718-7",
    "hemoglobin hb": "718-7",
    "hb": "718-7",
    "hgb": "718-7",
    "red blood cell count": "789-8",
    "red blood cell rbc count": "789-8",
    "rbc count": "789-8",
    "total rbc": "789-8",
    "hematocrit": "4544-3",
    "hematocrit pcv": "4544-3",
    "pcv": "4544-3",
    "hct": "4544-3",
    "packed cell volume": "4544-3",
    "mean corpuscular volume": "787-2",
    "mean corpuscular volume mcv": "787-2",
    "mcv": "787-2",
    "mean corpuscular hemoglobin": "785-6",
    "mean corpuscular hemoglobin mch": "785-6",
    "mch": "785-6",
    "mean corpuscular hemoglobin concentration": "786-4",
    "mean corpuscular hemoglobin concentration mchc": "786-4",
    "mchc": "786-4",
    "mean corp hemo conc mchc": "786-4",
    "red cell distribution width": "788-0",
    "red cell distribution width rdw": "788-0",
    "red cell distribution width rdw cv": "788-0",
    "rdw": "788-0",
    "rdw cv": "788-0",
    "rdw sd": "21000-5",
    "red cell distribution width sd rdw sd": "21000-5",
    "mean platelet volume": "32623-1",
    "mean platelet volume mpv": "32623-1",
    "mpv": "32623-1",
    "white blood cell count": "6690-2",
    "white blood cell wbc count": "6690-2",
    "total leucocyte count": "6690-2",
    "total leukocyte count": "6690-2",
    "total leucocyte count tlc": "6690-2",
    "total leukocyte count tlc": "6690-2",
    "total leucocyte count wbc": "6690-2",
    "total leukocyte count wbc": "6690-2",
    "wbc": "6690-2",
    "wbc count": "6690-2",
    "tlc": "6690-2",
    "corrected tlc": "6690-2",
    "platelet count": "777-3",
    "platelets": "777-3",
    "plt": "777-3",
    "erythrocyte sedimentation rate": "4537-7",
    "erythrocyte sedimentation rate esr": "4537-7",
    "esr": "4537-7",
    "hba1c": "4548-4",
    "hemoglobin a1c": "4548-4",
    "glycosylated hemoglobin": "4548-4",
    "fasting blood sugar": "2345-7",
    "fasting blood sugar glucose": "2345-7",
    "fbs fasting blood sugar glucose": "2345-7",
    "glucose fasting": "2345-7",
    "fasting glucose": "2345-7",
    "fbs": "2345-7",
    "glucose": "2345-7",
    "average blood glucose": "27353-2",
    "average blood glucose abg": "27353-2",
    "estimated average glucose": "27353-2",
    "total cholesterol": "2093-3",
    "cholesterol total": "2093-3",
    "triglycerides": "2571-8",
    "triglyceride": "2571-8",
    "hdl cholesterol": "2085-9",
    "hdl cholesterol direct": "2085-9",
    "cholesterol hdl": "2085-9",
    "ldl cholesterol": "13457-7",
    "ldl cholesterol direct": "13457-7",
    "cholesterol ldl": "13457-7",
    "vldl cholesterol": "13458-5",
    "very low density lipoprotein": "13458-5",
    "non hdl cholesterol": "43396-1",
    "total bilirubin": "1975-2",
    "bilirubin total": "1975-2",
    "direct bilirubin": "1968-7",
    "bilirubin direct": "1968-7",
    "indirect bilirubin": "1971-1",
    "bilirubin indirect": "1971-1",
    "aspartate aminotransferase ast sgot": "1920-8",
    "aspartate aminotransferase": "1920-8",
    "ast sgot": "1920-8",
    "sgot": "1920-8",
    "ast": "1920-8",
    "alanine aminotransferase alt sgpt": "1742-6",
    "alanine aminotransferase": "1742-6",
    "alt sgpt": "1742-6",
    "sgpt": "1742-6",
    "alt": "1742-6",
    "alkaline phosphatase": "6768-6",
    "alp": "6768-6",
    "gamma glutamyl transferase": "2324-2",
    "ggt": "2324-2",
    "total protein": "2885-2",
    "protein total": "2885-2",
    "albumin": "1751-7",
    "globulin": "10834-0",
    "albumin globulin ratio": "1759-0",
    "lactate dehydrogenase": "2532-0",
    "ldh": "2532-0",
    "blood urea nitrogen": "3094-0",
    "blood urea nitrogen bun": "3094-0",
    "bun": "3094-0",
    "urea": "3091-6",
    "creatinine": "2160-0",
    "creatinine serum": "2160-0",
    "serum creatinine": "2160-0",
    "uric acid": "3084-1",
    "egfr": "33914-3",
    "egfr estimated glomerular filtration rate": "33914-3",
    "est glomerular filtration rate egfr": "33914-3",
    "estimated glomerular filtration rate": "33914-3",
    "sodium": "2951-2",
    "sodium serum": "2951-2",
    "potassium": "2823-3",
    "potassium serum": "2823-3",
    "chloride": "2075-0",
    "chloride serum": "2075-0",
    "calcium": "17861-6",
    "calcium serum": "17861-6",
    "tsh": "3016-3",
    "tsh ultrasensitive": "3016-3",
    "thyroid stimulating hormone": "3016-3",
    "total thyroxine t4": "3024-7",
    "thyroxine t4": "3024-7",
    "t4": "3024-7",
    "total triiodothyronine t3": "3053-6",
    "triiodothyronine t3": "3053-6",
    "t3": "3053-6",
    "free thyroxine ft4": "3024-7",
    "25 hydroxyvitamin d": "1989-3",
    "25 oh vitamin d total": "1989-3",
    "25 oh vitamin d": "1989-3",
    "vitamin d total": "1989-3",
    "vitamin b12": "2132-9",
    "vitamin b 12": "2132-9",
    "high sensitivity crp": "30522-7",
    "high sensitivity c reactive protein hs crp": "30522-7",
    "hs crp": "30522-7",
    "c reactive protein": "1988-5",
    "total iron binding capacity": "2500-7",
    "total iron binding capacity tibc": "2500-7",
    "tibc": "2500-7",
    "iron": "2498-4",
    "ferritin": "2276-4",
}


def _clean_key(name: str) -> str:
    s = (name or "").strip().lower()
    s = s.replace("haemoglobin", "hemoglobin").replace("haematocrit", "hematocrit").replace("leucocyte", "leukocyte").replace("colour", "color")
    s = re.sub(r"\b(?:[a-z]\.){2,}[a-z]?\b", lambda m: m.group(0).replace(".", ""), s)
    s = re.sub(r"[^a-z0-9]+", " ", s).strip()
    return s


def _is_percent_unit(unit: str | None) -> bool:
    return normalize_unit_token(unit or "") == "%"


def _is_count_unit(unit: str | None) -> bool:
    norm = normalize_unit_token(unit or "")
    return norm in _COUNT_UNITS or ("/cu" in norm) or ("10*3" in norm) or ("10^3" in norm) or ("thou/" in norm)


def resolve_alias_fast_path(name: str, unit: str | None, specimen: str) -> str | None:
    """Resolve high-confidence exact aliases with unit-family & specimen disambiguation."""
    key = _clean_key(name)
    if not key:
        return None
    norm_u = normalize_unit_token(unit or "")

    # Urine specimen (or explicit "urine ..." test name on mixed pages) takes precedence.
    if specimen == "urine" or norm_u in ("/hpf", "/lpf") or key.startswith("urine "):
        code = _URINE_EXACT_ALIASES.get(key)
        if code:
            return code
        for uk, ucode in _URINE_EXACT_ALIASES.items():
            if len(uk) >= 4 and re.search(rf"\b{re.escape(uk)}\b", key):
                return ucode

    # Explicit WBC differential % vs absolute count disambiguation.
    is_abs_label = "absolute" in key or key.startswith("abs ")
    for stem, (pct_code, abs_code) in _WBC_DIFF_CODES.items():
        if stem in key.split():
            if _is_percent_unit(unit) and not is_abs_label:
                return pct_code
            if _is_count_unit(unit) or is_abs_label:
                return abs_code

    # Exact blood/chemistry lookup (never route urine specimen to blood aliases).
    if specimen != "urine":
        if key in _BLOOD_CORE_ALIASES:
            return _BLOOD_CORE_ALIASES[key]
        nq = normalize_clinical_query(name)
        nq_key = _clean_key(nq)
        if nq_key in _BLOOD_CORE_ALIASES:
            return _BLOOD_CORE_ALIASES[nq_key]
    return None


class HybridLoincMatcher:
    """Tier A deterministic alias fast path + Tier B int8 bi-encoder + LightGBM ranker."""

    def __init__(self, export_dir: Path) -> None:
        self._onnx = OnnxLoincMatcher(export_dir)

    def match_batch(self, obs_list: list[dict[str, Any]]) -> tuple[list[list[str]], dict[str, int]]:
        stats = {"alias_hits": 0, "ml_hits": 0}
        if not obs_list:
            return [], stats

        results: list[list[str] | None] = [None] * len(obs_list)
        margins: list[float] = [0.0] * len(obs_list)
        tiers: list[str] = ["none"] * len(obs_list)
        ml_indices: list[int] = []

        for i, o in enumerate(obs_list):
            code = resolve_alias_fast_path(o["name"], o.get("unit"), o.get("specimen", "unknown"))
            if code and code in self._onnx.index.code_to_idx:
                results[i] = [code]
                margins[i] = 1.0
                tiers[i] = "alias"
                stats["alias_hits"] += 1
            else:
                ml_indices.append(i)

        if ml_indices:
            ml_obs = [obs_list[i] for i in ml_indices]
            q_texts = [
                format_query_text(o["name"], o.get("unit"), o.get("section"))
                for o in ml_obs
            ]
            encs = self._onnx.tok.encode_batch(q_texts)
            ids = np.array([e.ids for e in encs], dtype=np.int64)
            mask = np.array([e.attention_mask for e in encs], dtype=np.int64)
            q_vecs = self._onnx.sess.run(None, {"input_ids": ids, "attention_mask": mask})[0]
            top_idx_mat, top_sim_mat = self._onnx.index.search_batch(q_vecs, top_k=30)

            for local_i, global_i in enumerate(ml_indices):
                o = obs_list[global_i]
                cand_sims: dict[int, float] = {}
                cand_list: list[int] = []
                for idx, sim in zip(top_idx_mat[local_i].tolist(), top_sim_mat[local_i].tolist()):
                    if idx not in cand_sims:
                        cand_sims[idx] = float(sim)
                        cand_list.append(idx)
                for idx in self._onnx.index.lexical_candidates(o["name"], max_candidates=10):
                    if idx not in cand_sims:
                        cand_sims[idx] = float(self._onnx.index.vectors_f32[idx] @ q_vecs[local_i])
                        cand_list.append(idx)
                alias_idxs = self._onnx._alias_matches(o["name"])
                for idx in alias_idxs:
                    if idx not in cand_sims:
                        cand_sims[idx] = float(self._onnx.index.vectors_f32[idx] @ q_vecs[local_i])
                        cand_list.append(idx)

                obs_pct = _is_percent_unit(o.get("unit"))
                obs_cnt = _is_count_unit(o.get("unit"))
                obs_sp = o.get("specimen", "unknown")

                if self._onnx.ranker is not None and cand_list:
                    is_status = o.get("value") is None and bool(o.get("text_value"))
                    mat = build_candidate_feature_matrix(
                        o["name"],
                        o.get("unit"),
                        o.get("section"),
                        obs_sp,
                        is_status,
                        cand_list,
                        cand_sims,
                        self._onnx.index.records,
                    )
                    scores = self._onnx.ranker.predict(mat).astype(np.float64)
                    # Demote hard % vs count and specimen mismatches.
                    for k, idx in enumerate(cand_list):
                        rec = self._onnx.index.records[idx]
                        cand_units = [normalize_unit_token(u) for u in (rec.get("u") or ()) if u]
                        cand_text = f"{rec.get('sn', '')} {rec.get('ln', '')}".lower()
                        cand_pct = "%" in cand_units or "[fraction]" in cand_text or "[number fraction]" in cand_text
                        if obs_pct and not cand_pct and cand_units:
                            scores[k] -= 3.0
                        if obs_cnt and cand_pct:
                            scores[k] -= 3.0
                        cand_sp = rec.get("sp", "unknown")
                        if obs_sp != "unknown" and cand_sp not in ("unknown", "other") and cand_sp != obs_sp:
                            scores[k] -= 1.0
                    order = np.argsort(-scores)
                    ranked_idxs = [cand_list[k] for k in order]
                    margin = float(scores[order[0]] - scores[order[1]]) if len(order) >= 2 else 1.0
                else:
                    ranked_idxs = list(cand_list)
                    margin = 0.0

                promoted = [
                    idx
                    for idx in alias_idxs
                    if self._onnx._alias_consistent(idx, obs_sp, o.get("unit"))
                ]
                merged: list[int] = []
                for idx in promoted + ranked_idxs:
                    if idx not in merged:
                        merged.append(idx)
                    if len(merged) >= 3:
                        break
                results[global_i] = [self._onnx.index.records[idx]["c"] for idx in merged]
                margins[global_i] = round(margin, 4)
                tiers[global_i] = "ml"
                stats["ml_hits"] += 1

        final_out: list[list[str]] = []
        for i, o in enumerate(obs_list):
            o["loinc_tier"] = tiers[i]
            o["loinc_margin"] = margins[i]
            final_out.append(results[i] or [])
        return final_out, stats
