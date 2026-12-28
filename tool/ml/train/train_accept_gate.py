"""Train a tiny calibrated LightGBM accept/review gate strictly on synthetic_v4 data."""

from __future__ import annotations

import argparse
import json
from collections import defaultdict
from pathlib import Path
from typing import Any

import lightgbm as lgb
import numpy as np
from scipy.optimize import minimize

from eval.metrics import _labels_match, _match_score, _norm_unit, _ranges_match, _values_match
from hybrid.pipeline import GATE_FEATURE_NAMES, HybridExtractorPipeline, extract_gate_features


def _collect_rows(
    pipeline: HybridExtractorPipeline,
    pages_by_doc: dict[str, list[dict[str, Any]]],
    gold_by_doc: dict[str, dict[str, Any]],
    doc_ids: list[str],
) -> tuple[np.ndarray, np.ndarray]:
    xs: list[np.ndarray] = []
    ys: list[int] = []
    for doc_id in doc_ids:
        pages = pages_by_doc[doc_id]
        gold = gold_by_doc.get(doc_id)
        if not gold:
            continue
        preds, _ = pipeline.extract_document(pages)
        gold_obs = list(gold.get("observations") or [])
        fallback_pages = {int(o["source_page"]) for o in preds if o.get("source_stage") == "ml_fallback"}
        page_cnt: dict[int, int] = defaultdict(int)
        for o in preds:
            page_cnt[int(o["source_page"])] += 1

        matched_pred: set[int] = set()
        exact_pred: set[int] = set()
        for go in gold_obs:
            best_i = -1
            best_k = (-1, -1, -1.0)
            for i, po in enumerate(preds):
                if i in matched_pred or not _labels_match(go["name"], po["name"]):
                    continue
                k = _match_score(go, po)
                if k > best_k:
                    best_k = k
                    best_i = i
            if best_i < 0:
                continue
            matched_pred.add(best_i)
            po = preds[best_i]
            v_ok = _values_match(go, po)
            u_ok = (not po.get("unit")) if not go.get("unit") else (_norm_unit(go.get("unit")) == _norm_unit(po.get("unit")))
            r_ok = _ranges_match(go, po)
            if v_ok and u_ok and r_ok:
                exact_pred.add(best_i)

        for i, po in enumerate(preds):
            feat = extract_gate_features(
                po,
                pipeline.unit_lex,
                page_ml_fallback=int(po["source_page"]) in fallback_pages,
                page_row_count=page_cnt[int(po["source_page"])],
            )
            xs.append(feat)
            ys.append(1 if i in exact_pred else 0)
    return np.stack(xs, axis=0), np.array(ys, dtype=np.int32)


def _fit_platt(probs: np.ndarray, labels: np.ndarray) -> tuple[float, float]:
    eps = 1e-6
    clipped = np.clip(probs.astype(np.float64), eps, 1.0 - eps)
    logits = np.log(clipped / (1.0 - clipped))
    y = labels.astype(np.float64)

    def nll(params: np.ndarray) -> float:
        a, b = params
        z = np.clip(a * logits + b, -30.0, 30.0)
        return float(np.mean(np.logaddexp(0.0, z) - y * z))

    res = minimize(nll, np.array([1.0, 0.0]), method="BFGS")
    a, b = float(res.x[0]), float(res.x[1])
    if not np.isfinite(a) or not np.isfinite(b) or a <= 0:
        return 1.0, 0.0
    return round(a, 6), round(b, 6)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pages", type=Path, default=Path("data/synthetic_v4/pages.jsonl"))
    parser.add_argument("--reports", type=Path, default=Path("data/synthetic_v4/reports.jsonl"))
    parser.add_argument("--export-dir", type=Path, default=Path("checkpoints/exported_v4"))
    parser.add_argument("--max-train-docs", type=int, default=300)
    parser.add_argument("--max-val-docs", type=int, default=100)
    args = parser.parse_args()

    # Safety guard: never train or calibrate on held-out real reports.
    assert "user_reports" not in str(args.pages), "Refusing to train accept gate on held-out real reports"
    assert "user_reports" not in str(args.reports), "Refusing to train accept gate on held-out real reports"

    pages_by_doc: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with args.pages.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            pages_by_doc[p["doc_id"]].append(p)

    gold_by_doc: dict[str, dict[str, Any]] = {}
    train_ids: list[str] = []
    val_ids: list[str] = []
    with args.reports.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            r = json.loads(line)
            doc_id = r["doc_id"]
            if doc_id not in pages_by_doc:
                continue
            gold_by_doc[doc_id] = r
            if r.get("split") == "train":
                train_ids.append(doc_id)
            elif r.get("split") == "val":
                val_ids.append(doc_id)

    train_ids = sorted(train_ids)[: args.max_train_docs]
    val_ids = sorted(val_ids)[: args.max_val_docs]
    print(f"Collecting gate rows from {len(train_ids)} train docs and {len(val_ids)} val docs...")

    pipeline = HybridExtractorPipeline(args.export_dir, dedup_summary=False, enable_ml_fallback=True, enable_gate=False)
    x_tr, y_tr = _collect_rows(pipeline, pages_by_doc, gold_by_doc, train_ids)
    x_va, y_va = _collect_rows(pipeline, pages_by_doc, gold_by_doc, val_ids)
    print(f"Train rows: {len(y_tr)} (pos={int(y_tr.sum())}, neg={int((1-y_tr).sum())})")
    print(f"Val rows:   {len(y_va)} (pos={int(y_va.sum())}, neg={int((1-y_va).sum())})")

    dtrain = lgb.Dataset(x_tr, label=y_tr, feature_name=list(GATE_FEATURE_NAMES))
    dval = lgb.Dataset(x_va, label=y_va, reference=dtrain, feature_name=list(GATE_FEATURE_NAMES))
    params = {
        "objective": "binary",
        "metric": "binary_logloss",
        "num_leaves": 15,
        "learning_rate": 0.08,
        "min_data_in_leaf": 10,
        "feature_fraction": 0.9,
        "seed": 42,
        "verbose": -1,
    }
    booster = lgb.train(
        params,
        dtrain,
        num_boost_round=80,
        valid_sets=[dval],
        callbacks=[lgb.early_stopping(stopping_rounds=15, verbose=False)],
    )

    val_raw = booster.predict(x_va)
    platt_a, platt_b = _fit_platt(val_raw, y_va)
    eps = 1e-6
    z = np.log(np.clip(val_raw, eps, 1 - eps) / (1 - np.clip(val_raw, eps, 1 - eps)))
    val_cal = 1.0 / (1.0 + np.exp(-(platt_a * z + platt_b)))

    # Choose lowest threshold achieving >= 0.99 auto-accept precision on val (fallback: 0.95).
    chosen_thresh = 0.95
    chosen_prec = 0.0
    chosen_rate = 0.0
    for thr in np.linspace(0.50, 0.995, 100):
        mask = val_cal >= thr
        if mask.sum() < max(10, int(0.10 * len(val_cal))):
            continue
        prec = float(y_va[mask].mean())
        if prec >= 0.99:
            chosen_thresh = float(thr)
            chosen_prec = prec
            chosen_rate = float(mask.mean())
            break
    if chosen_prec == 0.0:
        mask = val_cal >= chosen_thresh
        chosen_prec = float(y_va[mask].mean()) if mask.sum() else 0.0
        chosen_rate = float(mask.mean()) if mask.sum() else 0.0

    args.export_dir.mkdir(parents=True, exist_ok=True)
    gate_path = args.export_dir / "accept_gate.txt"
    cal_path = args.export_dir / "accept_gate_cal.json"
    booster.save_model(str(gate_path))
    cal = {
        "threshold": round(chosen_thresh, 4),
        "platt_a": platt_a,
        "platt_b": platt_b,
        "val_auto_accept_precision": round(chosen_prec, 4),
        "val_auto_accept_rate": round(chosen_rate, 4),
        "feature_names": list(GATE_FEATURE_NAMES),
        "train_rows": int(len(y_tr)),
        "val_rows": int(len(y_va)),
    }
    cal_path.write_text(json.dumps(cal, indent=2), encoding="utf-8")
    print(f"Saved gate model ({gate_path.stat().st_size / 1024:.1f} KB) and calibration:")
    print(json.dumps(cal, indent=2))


if __name__ == "__main__":
    main()
