"""Full hybrid pipeline orchestrator (Stages 0-4)."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import lightgbm as lgb
import numpy as np

from decoding.box_decoder import decode_page_observations
from eval.eval_llm_free import OnnxTier1Runner
from features.box_features import (
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
    normalize_unit_token,
)
from hybrid.deterministic_parser import parse_page_deterministic
from hybrid.loinc_hybrid import HybridLoincMatcher
from hybrid.range_parser import RefClause, parse_reference_clauses, parse_single_range_expr
from hybrid.section_tracker import (
    detect_page_sections_and_specimen,
    filter_repeated_boxes,
)

GATE_FEATURE_NAMES: tuple[str, ...] = (
    "is_deterministic",
    "col_aligned",
    "has_numeric_value",
    "has_text_value",
    "has_unit",
    "unit_in_lexicon",
    "has_ref",
    "ref_is_multiline",
    "ref_ambiguous",
    "loinc_is_alias",
    "loinc_margin",
    "page_ml_fallback",
    "page_row_count",
    "raw_conf",
)

_RE_INTERP_TIER_FP = re.compile(
    r"^(?:pre-?diabetic|pre-?diabetes|diabetic|diabetes|non-?diabetic|normal|borderline|desirable|elevated|extreme\s+risk|very\s+high\s+risk|high\s+risk|low\s+risk|average\s+risk|moderate\s+risk|risk|deficiency|insufficiency|sufficiency|toxicity|optimal|near\s+optimal|borderline\s+high|very\s+high|good\s+control|fair\s+control|poor\s+control|unsatisfactory|mild\s+decrease|severe\s+decrease|kidney\s+failure)\b",
    re.IGNORECASE,
)
_RE_METHOD_FP = re.compile(
    r"^(?:uricase|peroxidase|hexokinase|calculated|derived|method|photometry|colorimetric|immunoturbidimetry|cholesterol\s+oxidase)\b",
    re.IGNORECASE,
)
_RE_ADDR_FP = re.compile(
    r"\b(?:cin\s*u\d|ulr|pvt\.?\s*ltd|bengaluru|mumbai|kolkata|delhi|chennai|pin\s*code)\b",
    re.IGNORECASE,
)


def _norm_label(text: str | None) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).strip()


def _labels_overlap(a: str, b: str) -> bool:
    na, nb = _norm_label(a), _norm_label(b)
    if not na or not nb:
        return False
    if na == nb:
        return True
    short, long = (na, nb) if len(na) <= len(nb) else (nb, na)
    if short in long and (len(short) >= 4 or re.search(rf"\b{re.escape(short)}\b", long)):
        return True
    ta, tb = set(na.split()), set(nb.split())
    return bool(ta and tb and (len(ta & tb) / max(len(ta), len(tb)) >= 0.6))


def _is_obvious_fp_row(obs: dict[str, Any]) -> bool:
    """Stage 2b deterministic row verifier."""
    name = str(obs.get("name", "")).strip()
    if len(name) < 2 or not re.search(r"[A-Za-z]", name):
        return True
    if _RE_ADDR_FP.search(name):
        return True
    if _RE_INTERP_TIER_FP.match(name) and len(name.split()) <= 3:
        return True
    if _RE_METHOD_FP.search(name) and not obs.get("raw_ref") and obs.get("source_stage") != "deterministic":
        return True
    # Reject bare range strings or pure punctuation misread as text values.
    val = obs.get("value")
    tval = str(obs.get("text_value") or "").strip()
    if val is None and tval in ("", "/", "-", ":", "|", "."):
        return True
    return False


def _obs_richness(obs: dict[str, Any]) -> int:
    score = 0
    if obs.get("unit"):
        score += 2
    if obs.get("raw_ref") or obs.get("ref_low") is not None or obs.get("ref_high") is not None:
        score += 3
    if obs.get("method"):
        score += 1
    if obs.get("col_aligned"):
        score += 1
    return score


def _obs_val_key(obs: dict[str, Any]) -> str:
    if obs.get("value") is not None:
        return f"n:{round(float(obs['value']), 3)}"
    return f"t:{_norm_label(obs.get('text_value'))}"


_RE_PAREN_ACRONYM = re.compile(r"\(([A-Za-z][A-Za-z0-9\-]{1,10})\)")


def _extract_paren_acronyms(text: str) -> set[str]:
    return {m.group(1).lower().replace("-", "") for m in _RE_PAREN_ACRONYM.finditer(text or "")}


def _summary_labels_match(a: str, b: str) -> bool:
    if _labels_overlap(a, b):
        return True
    ac_a = _extract_paren_acronyms(a)
    ac_b = _extract_paren_acronyms(b)
    if ac_a and ac_b and (ac_a & ac_b):
        return True
    return False


def deduplicate_summary_pages(
    observations: list[dict[str, Any]],
    page_texts: dict[int, str] | None = None,
) -> tuple[list[dict[str, Any]], int]:
    """Stage 2c: drop duplicate summary-page rows in favor of richer detail-page rows."""
    if not observations:
        return observations, 0

    by_page: dict[int, list[int]] = {}
    for idx, o in enumerate(observations):
        by_page.setdefault(int(o["source_page"]), []).append(idx)

    if len(by_page) <= 1:
        return observations, 0

    page_nums = sorted(by_page.keys())
    # Index exact value key -> list of observation indices for fuzzy cross-page matching.
    by_val: dict[str, list[int]] = {}
    for idx, o in enumerate(observations):
        vk = _obs_val_key(o)
        if vk not in ("n:", "t:"):
            by_val.setdefault(vk, []).append(idx)

    # Detect summary pages: >= 50% of rows match (fuzzy_label, exact_val) on a later page,
    # OR header says SUMMARY/SMART REPORT with >= 2 matches on later pages.
    later_match_map: dict[int, list[int]] = {}
    summary_pages: set[int] = set()
    for pnum in page_nums:
        row_idxs = by_page[pnum]
        if not row_idxs:
            continue
        p_txt = (page_texts.get(pnum, "") if page_texts else "").lower()
        is_titled_summary = any(kw in p_txt[:400] for kw in ("test summary", "smart report", "health summary", "summary report"))
        repeated_on_later = 0
        later_pages_hit: set[int] = set()
        for idx in row_idxs:
            o = observations[idx]
            vk = _obs_val_key(o)
            matches = [
                m_idx
                for m_idx in by_val.get(vk, [])
                if int(observations[m_idx]["source_page"]) > pnum
                and _summary_labels_match(o["name"], observations[m_idx]["name"])
            ]
            if matches:
                repeated_on_later += 1
                later_match_map[idx] = matches
                later_pages_hit.update(int(observations[m_idx]["source_page"]) for m_idx in matches)
        if is_titled_summary and repeated_on_later >= 2:
            summary_pages.add(pnum)
        elif len(row_idxs) >= 3 and (repeated_on_later / len(row_idxs)) >= 0.5 and len(later_pages_hit) >= 2:
            summary_pages.add(pnum)

    drop_indices: set[int] = set()
    for pnum in summary_pages:
        for idx in by_page[pnum]:
            matches = later_match_map.get(idx)
            if not matches:
                continue
            detail_matches = [m_idx for m_idx in matches if int(observations[m_idx]["source_page"]) not in summary_pages]
            candidates = detail_matches or matches
            best_later = max(
                candidates,
                key=lambda m_idx: (_obs_richness(observations[m_idx]), int(observations[m_idx]["source_page"])),
            )
            # Drop the summary row unless it is strictly richer than every later match.
            if _obs_richness(observations[best_later]) >= _obs_richness(observations[idx]):
                drop_indices.add(idx)

    if not drop_indices:
        return observations, 0
    kept = [o for idx, o in enumerate(observations) if idx not in drop_indices]
    return kept, len(drop_indices)


def extract_gate_features(
    obs: dict[str, Any],
    unit_lexicon: frozenset[str],
    *,
    page_ml_fallback: bool = False,
    page_row_count: int = 1,
) -> np.ndarray:
    unit = obs.get("unit")
    norm_u = normalize_unit_token(str(unit)) if unit else ""
    has_ref = obs.get("raw_ref") is not None or obs.get("ref_low") is not None or obs.get("ref_high") is not None
    return np.array(
        [
            1.0 if obs.get("source_stage") == "deterministic" else 0.0,
            1.0 if obs.get("col_aligned") else 0.0,
            1.0 if obs.get("value") is not None else 0.0,
            1.0 if obs.get("text_value") else 0.0,
            1.0 if unit else 0.0,
            1.0 if (norm_u and norm_u in unit_lexicon) else 0.0,
            1.0 if has_ref else 0.0,
            1.0 if obs.get("ref_style_pred") == "multi_line" else 0.0,
            1.0 if obs.get("ref_ambiguous") else 0.0,
            1.0 if obs.get("loinc_tier") == "alias" else 0.0,
            float(obs.get("loinc_margin", 0.0)),
            1.0 if page_ml_fallback else 0.0,
            float(page_row_count),
            float(obs.get("confidence", 0.75)),
        ],
        dtype=np.float32,
    )


class HybridExtractorPipeline:
    """Stages 0-4 hybrid extraction + LOINC + calibrated accept/review gate."""

    def __init__(
        self,
        export_dir: Path,
        *,
        dedup_summary: bool = True,
        enable_ml_fallback: bool = True,
        enable_gate: bool = True,
    ) -> None:
        self.export_dir = export_dir
        self.dedup_summary = dedup_summary
        self.enable_ml_fallback = enable_ml_fallback
        self.enable_gate = enable_gate
        self.unit_lex = load_unit_lexicon()

        t1_path = export_dir / "tier1_tagger_int8.onnx"
        self.t1_runner = (
            OnnxTier1Runner(t1_path, export_dir / "tier1_calibration.json")
            if (enable_ml_fallback and t1_path.exists())
            else None
        )
        self.loinc_matcher = HybridLoincMatcher(export_dir)

        gate_path = export_dir / "accept_gate.txt"
        gate_cal_path = export_dir / "accept_gate_cal.json"
        self.gate_model = lgb.Booster(model_file=str(gate_path)) if (enable_gate and gate_path.exists()) else None
        self.gate_cal = (
            json.loads(gate_cal_path.read_text(encoding="utf-8"))
            if (enable_gate and gate_cal_path.exists())
            else {"threshold": 0.90, "platt_a": 1.0, "platt_b": 0.0}
        )

    @property
    def accept_threshold(self) -> float:
        return float(self.gate_cal.get("threshold", 0.90)) if self.gate_model is not None else 0.75

    def _run_ml_fallback_page(
        self,
        page: dict[str, Any],
        rep_idx: dict[str, list[tuple[int, float]]],
        page_count: int,
        page_section: str | None,
        page_specimen: str,
    ) -> list[dict[str, Any]]:
        if self.t1_runner is None:
            return []
        feat = extract_page_features(
            page,
            repeat_index=rep_idx,
            page_count=page_count,
            unit_lexicon=self.unit_lex,
            include_labels=False,
        )
        if feat["coords"].shape[0] == 0:
            return []
        ordered_boxes = [page["boxes"][int(i)] for i in feat["visual_order"]]
        ordered_page = {**page, "boxes": ordered_boxes}
        r_log, a_log, l_log = self.t1_runner.run_page(feat)
        # Pass prev_section=None so Tier 1 never inherits stale sections across page breaks.
        obs_list, _, _ = decode_page_observations(
            ordered_page,
            r_log,
            a_log,
            l_log,
            role_temperature=float(self.t1_runner.cal["role_temperature"]),
            arc_temperature=float(self.t1_runner.cal["arc_temperature"]),
            auto_accept_threshold=float(self.t1_runner.cal["auto_accept_threshold"]),
            prev_section=None,
            repeat_fracs=feat["box_feats"][:, 28],
            page_count=page_count,
            unit_lexicon=self.unit_lex,
        )
        for o in obs_list:
            o["source_stage"] = "ml_fallback"
            o["col_aligned"] = False
            # Override noisy Tier 1 section strings with Stage 0 clean clinical section/specimen.
            o["section"] = page_section
            o["specimen"] = page_specimen
            o["ref_ambiguous"] = False
            o["ref_style_pred"] = "same_line" if o.get("raw_ref") else "none"
            # Re-parse fragmented multi-line ML ranges via clause parser when present.
            raw_ref = o.get("raw_ref")
            if raw_ref and ("\n" in str(raw_ref) or "||" in str(raw_ref)):
                clauses = [RefClause(text=ln.strip()) for ln in str(raw_ref).splitlines() if ln.strip()]
                lo, hi, best_raw, is_amb = parse_reference_clauses(clauses)
                if best_raw is not None:
                    o["ref_low"] = lo
                    o["ref_high"] = hi
                    o["raw_ref"] = best_raw
                    o["ref_ambiguous"] = is_amb
                    o["ref_style_pred"] = "multi_line"
            elif raw_ref and o.get("ref_low") is None and o.get("ref_high") is None:
                lo, hi, r_ok = parse_single_range_expr(str(raw_ref))
                if r_ok:
                    o["ref_low"] = lo
                    o["ref_high"] = hi
        return obs_list

    def _apply_gate(self, obs_list: list[dict[str, Any]], fallback_pages: set[int]) -> None:
        if not obs_list:
            return
        if self.gate_model is None:
            for o in obs_list:
                o["needs_review"] = bool(o.get("ref_ambiguous", False)) or float(o.get("confidence", 0.0)) < 0.75
            return

        by_page_cnt: dict[int, int] = {}
        for o in obs_list:
            p = int(o["source_page"])
            by_page_cnt[p] = by_page_cnt.get(p, 0) + 1

        mat = np.stack(
            [
                extract_gate_features(
                    o,
                    self.unit_lex,
                    page_ml_fallback=int(o["source_page"]) in fallback_pages,
                    page_row_count=by_page_cnt.get(int(o["source_page"]), 1),
                )
                for o in obs_list
            ],
            axis=0,
        )
        raw_probs = self.gate_model.predict(mat).astype(np.float64)
        # Apply Platt calibration in logit space.
        eps = 1e-6
        clipped = np.clip(raw_probs, eps, 1.0 - eps)
        logits = np.log(clipped / (1.0 - clipped))
        a = float(self.gate_cal.get("platt_a", 1.0))
        b = float(self.gate_cal.get("platt_b", 0.0))
        cal_probs = 1.0 / (1.0 + np.exp(-(a * logits + b)))
        thresh = self.accept_threshold
        for o, p in zip(obs_list, cal_probs.tolist()):
            o["confidence"] = round(float(p), 4)
            o["needs_review"] = float(p) < thresh

    def extract_document(self, pages: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], dict[str, Any]]:
        ordered_pages = sorted(pages, key=lambda x: int(x["page_number"]))
        rep_idx = build_doc_repeat_index(ordered_pages)
        clean_pages = filter_repeated_boxes(ordered_pages, repeat_index=rep_idx)
        page_texts = {int(p["page_number"]): str(p.get("full_text", "")) for p in ordered_pages}

        doc_obs: list[dict[str, Any]] = []
        fallback_pages: set[int] = set()
        stats = {
            "det_only_pages": 0,
            "ml_fallback_pages": 0,
            "skipped_non_lab_pages": 0,
            "fp_filtered_rows": 0,
            "deduped_summary_rows": 0,
            "loinc_alias_hits": 0,
            "loinc_ml_hits": 0,
        }

        for orig_page, clean_page in zip(ordered_pages, clean_pages):
            pnum = int(clean_page["page_number"])
            det_obs, diags = parse_page_deterministic(clean_page, unit_lexicon=self.unit_lex)
            if diags["skipped_non_lab"]:
                stats["skipped_non_lab_pages"] += 1
                continue

            if diags["needs_ml_fallback"] and self.t1_runner is not None:
                stats["ml_fallback_pages"] += 1
                fallback_pages.add(pnum)
                lines = [ln for ln in str(orig_page.get("full_text", "")).splitlines() if ln.strip()]
                line_secs, page_sp = detect_page_sections_and_specimen(lines)
                clean_sec = next((s for s in reversed(line_secs) if s), None)
                ml_obs = self._run_ml_fallback_page(
                    orig_page,
                    rep_idx,
                    len(ordered_pages),
                    clean_sec,
                    page_sp if page_sp != "unknown" else diags["specimen"],
                )
                ml_clean: list[dict[str, Any]] = []
                for m_row in ml_obs:
                    if _is_obvious_fp_row(m_row):
                        stats["fp_filtered_rows"] += 1
                        continue
                    ml_clean.append(m_row)

                ml_owns_page = (not diags["has_table_header"]) or (diags.get("det_aligned_ratio", 0.0) < 0.5)
                if ml_owns_page and ml_clean:
                    # On unaligned/headerless pages, let Tier 1 v6 own the page and add non-overlapping det rows.
                    merged = list(ml_clean)
                    for d_row in det_obs:
                        if _is_obvious_fp_row(d_row):
                            continue
                        if not any(_labels_overlap(d_row["name"], m_row["name"]) for m_row in ml_clean):
                            merged.append(d_row)
                    det_obs = merged
                else:
                    # Aligned table page: keep deterministic values/same-line ranges; fill gaps & add missed rows.
                    for m_row in ml_clean:
                        overlap_idx = -1
                        for idx, d_row in enumerate(det_obs):
                            if _labels_overlap(d_row["name"], m_row["name"]):
                                overlap_idx = idx
                                break
                        if overlap_idx >= 0:
                            d_row = det_obs[overlap_idx]
                            if not d_row.get("unit") and m_row.get("unit"):
                                d_row["unit"] = m_row["unit"]
                            if d_row.get("raw_ref") is None and m_row.get("raw_ref") is not None:
                                d_row["ref_low"] = m_row.get("ref_low")
                                d_row["ref_high"] = m_row.get("ref_high")
                                d_row["raw_ref"] = m_row.get("raw_ref")
                                d_row["ref_style_pred"] = m_row.get("ref_style_pred", "same_line")
                        else:
                            det_obs.append(m_row)
            else:
                stats["det_only_pages"] += 1

            kept_page: list[dict[str, Any]] = []
            for o in det_obs:
                if _is_obvious_fp_row(o):
                    stats["fp_filtered_rows"] += 1
                    continue
                kept_page.append(o)
            doc_obs.extend(kept_page)

        if self.dedup_summary:
            doc_obs, deduped = deduplicate_summary_pages(doc_obs, page_texts=page_texts)
            stats["deduped_summary_rows"] = deduped

        top3_list, l_stats = self.loinc_matcher.match_batch(doc_obs)
        for o, top3 in zip(doc_obs, top3_list):
            o["loinc_top3"] = top3
        stats["loinc_alias_hits"] = l_stats["alias_hits"]
        stats["loinc_ml_hits"] = l_stats["ml_hits"]

        self._apply_gate(doc_obs, fallback_pages)
        return doc_obs, stats
