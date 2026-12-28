"""Evaluation metrics matching Stage 0/1 criteria in fine_tuning_brainstorm.md."""

from __future__ import annotations

import math
import re
from collections import defaultdict
from typing import Any


def _norm_label(text: str | None) -> str:
    if not text:
        return ""
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


def _norm_unit(unit: str | None) -> str:
    if not unit:
        return ""
    s = unit.strip().lower()
    s = s.replace("µ", "u").replace("μ", "u").replace("³", "3").replace("²", "2").replace("⁹", "9").replace("⁶", "6")
    s = re.sub(r"\s+", "", s)
    aliases = {
        "x10e3/ul": "10*3/ul",
        "10^3/ul": "10*3/ul",
        "x10^3/ul": "10*3/ul",
        "x103/ul": "10*3/ul",
        "103/ul": "10*3/ul",
        "thou/ul": "10*3/ul",
        "k/ul": "10*3/ul",
        "x10e6/ul": "10*6/ul",
        "10^6/ul": "10*6/ul",
        "x10^6/ul": "10*6/ul",
        "x106/ul": "10*6/ul",
        "mil/ul": "10*6/ul",
        "m/ul": "10*6/ul",
        "mill/cumm": "10*6/ul",
        "x10^9/l": "10*9/l",
        "10^9/l": "10*9/l",
        "x10^12/l": "10*12/l",
        "10^12/l": "10*12/l",
        "ml/min/1.73": "ml/min/1.73m2",
        "ml/min/1.73m^2": "ml/min/1.73m2",
        "mm/hr": "mm/h",
        "mm/1sthr": "mm/h",
        "iu/l": "u/l",
        "gm/dl": "g/dl",
        "mg/100ml": "mg/dl",
    }
    return aliases.get(s, s)


def _norm_ref(raw_ref: str | None) -> str:
    if not raw_ref:
        return ""
    s = raw_ref.strip().lower()
    s = s.replace("–", "-").replace("—", "-").replace(",", ".")
    return re.sub(r"\s+", "", s)


def _values_match(gold: dict[str, Any], pred: dict[str, Any]) -> bool:
    gv = gold.get("value")
    pv = pred.get("value")
    if gv is not None and pv is not None:
        return abs(float(gv) - float(pv)) <= 1e-2
    gt = _norm_label(gold.get("text_value"))
    pt = _norm_label(pred.get("text_value"))
    return bool(gt and gt == pt)


def _ranges_match(gold: dict[str, Any], pred: dict[str, Any]) -> bool:
    gl, gh = gold.get("ref_low"), gold.get("ref_high")
    pl, ph = pred.get("ref_low"), pred.get("ref_high")
    if gl is not None or gh is not None:
        low_ok = (gl is None and pl is None) or (gl is not None and pl is not None and abs(float(gl) - float(pl)) <= 1e-2)
        high_ok = (gh is None and ph is None) or (gh is not None and ph is not None and abs(float(gh) - float(ph)) <= 1e-2)
        if low_ok and high_ok:
            return True
    gr = _norm_ref(gold.get("raw_ref"))
    pr = _norm_ref(pred.get("raw_ref"))
    if not gr and not pr:
        return True
    return bool(gr and pr and (gr == pr or gr in pr or pr in gr))


def _labels_match(gold_name: str, pred_name: str) -> bool:
    gn = _norm_label(gold_name)
    pn = _norm_label(pred_name)
    if not gn or not pn:
        return False
    if gn == pn:
        return True
    short, long = (gn, pn) if len(gn) <= len(pn) else (pn, gn)
    if short in long:
        if len(short) >= 4 or re.search(rf"\b{re.escape(short)}\b", long):
            return True
    gt = set(gn.split())
    pt = set(pn.split())
    if not gt or not pt:
        return False
    return len(gt & pt) / max(len(gt), len(pt)) >= 0.6


def _match_score(g_row: dict[str, Any], p_row: dict[str, Any]) -> tuple[int, int, float]:
    """Ranking key for matching a gold row to a candidate pred row (higher is better)."""
    gp = g_row.get("source_page")
    pp = p_row.get("source_page")
    same_page = 1 if (gp is not None and pp is not None and int(gp) == int(pp)) else 0
    gn = _norm_label(g_row["name"])
    pn = _norm_label(p_row["name"])
    exact = 1 if gn == pn else 0
    gt = set(gn.split())
    pt = set(pn.split())
    jacc = len(gt & pt) / max(len(gt), len(pt)) if gt and pt else 0.0
    return (same_page, exact, jacc)


def _percentile(values: list[float], pct: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    idx = min(len(ordered) - 1, max(0, math.ceil((pct / 100.0) * len(ordered)) - 1))
    return round(ordered[idx], 3)


def compute_metrics(
    gold_reports: list[dict[str, Any]],
    pred_records: list[dict[str, Any]],
    *,
    auto_accept_confidence: float = 0.75,
) -> dict[str, Any]:
    """Compute extraction, range-attachment, noise FP, LOINC, auto-accept, and perf metrics."""
    preds_by_id = {r["doc_id"]: r for r in pred_records}

    overall = _score_subset(gold_reports, preds_by_id, auto_accept_confidence=auto_accept_confidence)

    by_split_docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    by_country_docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    by_lab_docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for g in gold_reports:
        by_split_docs[g.get("split", "unassigned")].append(g)
        by_country_docs[g.get("country", "UNK")].append(g)
        by_lab_docs[g.get("lab_family", "unknown")].append(g)

    return {
        "overall": overall,
        "by_split": {k: _score_subset(v, preds_by_id, auto_accept_confidence=auto_accept_confidence) for k, v in sorted(by_split_docs.items())},
        "by_country": {k: _score_subset(v, preds_by_id, auto_accept_confidence=auto_accept_confidence) for k, v in sorted(by_country_docs.items())},
        "by_lab_family": {k: _score_subset(v, preds_by_id, auto_accept_confidence=auto_accept_confidence) for k, v in sorted(by_lab_docs.items())},
    }


def _score_subset(
    gold_reports: list[dict[str, Any]],
    preds_by_id: dict[str, dict[str, Any]],
    *,
    auto_accept_confidence: float,
) -> dict[str, Any]:
    total_gold = 0
    total_pred = 0
    label_tp = 0
    exact_tp = 0
    value_ok = 0
    unit_ok = 0
    unit_total = 0

    range_ok_total = 0
    range_denom_total = 0
    range_by_style: dict[str, list[int]] = defaultdict(lambda: [0, 0])

    neg_page_preds = 0
    loinc_top1 = 0
    loinc_top3 = 0
    loinc_total = 0

    auto_accepted = 0
    auto_accepted_correct = 0

    latencies: list[float] = []
    peak_rss_mb = 0.0

    for g in gold_reports:
        doc_id = g["doc_id"]
        gold_obs = list(g.get("observations") or [])
        neg_pages = set(g.get("negative_pages") or [])
        pred_rec = preds_by_id.get(doc_id)
        pred_obs = list(pred_rec.get("observations") or []) if pred_rec else []

        if pred_rec:
            latencies.append(float(pred_rec.get("latency_ms", 0.0)))
            peak_rss_mb = max(peak_rss_mb, float(pred_rec.get("peak_rss_mb", 0.0)))

        total_gold += len(gold_obs)
        total_pred += len(pred_obs)

        for p in pred_obs:
            if p.get("source_page") in neg_pages:
                neg_page_preds += 1

        unmatched_pred = list(pred_obs)
        matched_pred_indices: set[int] = set()
        exact_pred_ids: set[int] = set()

        for g_row in gold_obs:
            # Two-pass match: prefer exact label & same-page candidates before fuzzy/cross-page.
            best_idx = -1
            best_key = (-1, -1, -1.0)
            for idx, p_row in enumerate(unmatched_pred):
                if idx in matched_pred_indices:
                    continue
                if not _labels_match(g_row["name"], p_row["name"]):
                    continue
                key = _match_score(g_row, p_row)
                if key > best_key:
                    best_key = key
                    best_idx = idx
            match_idx = best_idx
            if match_idx < 0:
                continue

            matched_pred_indices.add(match_idx)
            p_row = unmatched_pred[match_idx]
            label_tp += 1

            v_ok = _values_match(g_row, p_row)
            if v_ok:
                value_ok += 1

            if g_row.get("unit"):
                unit_total += 1
                u_ok = _norm_unit(g_row.get("unit")) == _norm_unit(p_row.get("unit"))
                if u_ok:
                    unit_ok += 1
            else:
                u_ok = not p_row.get("unit")

            r_ok = _ranges_match(g_row, p_row)
            r_style = g_row.get("ref_style") or "none"
            range_denom_total += 1
            range_by_style[r_style][1] += 1
            if r_ok:
                range_ok_total += 1
                range_by_style[r_style][0] += 1

            if v_ok and u_ok and r_ok:
                exact_tp += 1
                exact_pred_ids.add(match_idx)

            g_loinc = g_row.get("loinc_code")
            if g_loinc:
                loinc_total += 1
                top3 = list(p_row.get("loinc_top3") or [])
                if top3 and top3[0] == g_loinc:
                    loinc_top1 += 1
                if g_loinc in top3[:3]:
                    loinc_top3 += 1

        for idx, p_row in enumerate(unmatched_pred):
            is_auto = (not p_row.get("needs_review", False)) and (
                float(p_row.get("confidence", 0.0)) >= auto_accept_confidence
            )
            if is_auto:
                auto_accepted += 1
                if idx in exact_pred_ids:
                    auto_accepted_correct += 1

    def _f1(tp: int) -> tuple[float, float, float]:
        prec = tp / total_pred if total_pred else 0.0
        rec = tp / total_gold if total_gold else 0.0
        f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) else 0.0
        return round(prec, 4), round(rec, 4), round(f1, 4)

    exact_p, exact_r, exact_f1 = _f1(exact_tp)
    label_p, label_r, label_f1 = _f1(label_tp)

    return {
        "reports": len(gold_reports),
        "gold_rows": total_gold,
        "pred_rows": total_pred,
        "row_precision_exact": exact_p,
        "row_recall_exact": exact_r,
        "row_f1_exact": exact_f1,
        "label_precision": label_p,
        "label_recall": label_r,
        "label_f1": label_f1,
        "value_accuracy_on_matched": round(value_ok / label_tp, 4) if label_tp else 0.0,
        "unit_accuracy_on_matched": round(unit_ok / unit_total, 4) if unit_total else 0.0,
        "range_attachment_accuracy": round(range_ok_total / range_denom_total, 4) if range_denom_total else 0.0,
        "range_attachment_by_style": {
            k: round(ok / den, 4) if den else 0.0 for k, (ok, den) in sorted(range_by_style.items())
        },
        "header_footer_meta_fp_rate": round(neg_page_preds / total_pred, 4) if total_pred else 0.0,
        "neg_page_false_positives": neg_page_preds,
        "loinc_top1_accuracy": round(loinc_top1 / loinc_total, 4) if loinc_total else None,
        "loinc_top3_accuracy": round(loinc_top3 / loinc_total, 4) if loinc_total else None,
        "auto_accept_rate": round(auto_accepted / total_pred, 4) if total_pred else 0.0,
        "auto_accept_precision": round(auto_accepted_correct / auto_accepted, 4) if auto_accepted else 0.0,
        "latency_p50_ms": _percentile(latencies, 50),
        "latency_p95_ms": _percentile(latencies, 95),
        "peak_rss_mb": round(peak_rss_mb, 2),
    }
