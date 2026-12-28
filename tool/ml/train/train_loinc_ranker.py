"""Train compact LightGBM LOINC reranker over int8 index + lexical candidates."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path
from typing import Any

import lightgbm as lgb
import numpy as np
import torch
from transformers import AutoTokenizer

from loinc_model.encoder import LoincBiEncoder
from loinc_model.index import LoincInt8Index, format_query_text
from loinc_model.ranker import RANKER_FEATURE_NAMES, build_candidate_feature_matrix


@torch.no_grad()
def _encode(model: LoincBiEncoder, tok: Any, texts: list[str], device: torch.device) -> np.ndarray:
    model.eval()
    out: list[np.ndarray] = []
    for i in range(0, len(texts), 256):
        enc = tok(texts[i : i + 256], padding=True, truncation=True, max_length=64, return_tensors="pt")
        with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
            v = model(enc["input_ids"].to(device), enc["attention_mask"].to(device))
        out.append(v.float().cpu().numpy())
    return np.concatenate(out, axis=0)


def _load_pairs(path: Path, max_rows: int | None = None) -> list[dict[str, Any]]:
    rows = []
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            r = json.loads(line)
            if r.get("query_language") != "en" or r.get("label") != 1 or not r.get("positive_loinc"):
                continue
            rows.append(r)
            if max_rows is not None and len(rows) >= max_rows:
                break
    return rows


def _build_dataset(
    rows: list[dict[str, Any]],
    q_vecs: np.ndarray,
    index: LoincInt8Index,
    *,
    top_k: int = 30,
    training: bool = True,
) -> tuple[np.ndarray, np.ndarray, list[int], list[tuple[list[int], int]]]:
    top_idx_mat, top_sim_mat = index.search_batch(q_vecs, top_k=top_k)
    xs: list[np.ndarray] = []
    ys: list[np.ndarray] = []
    groups: list[int] = []
    eval_groups: list[tuple[list[int], int]] = []

    for i, r in enumerate(rows):
        gold = index.code_to_idx.get(r["positive_loinc"], -1)
        if gold < 0:
            continue
        cand_sims: dict[int, float] = {}
        cand_list: list[int] = []
        for idx, sim in zip(top_idx_mat[i].tolist(), top_sim_mat[i].tolist()):
            if idx not in cand_sims:
                cand_sims[idx] = float(sim)
                cand_list.append(idx)
        for idx in index.lexical_candidates(r["query"], max_candidates=10):
            if idx not in cand_sims:
                cand_sims[idx] = float(index.vectors_f32[idx] @ q_vecs[i])
                cand_list.append(idx)
        if training and gold not in cand_sims:
            # Skip unrecoverable training queries instead of injecting artificial tail positives.
            continue

        is_status = (r.get("scale_type") or "").lower() in ("ord", "nom", "nar")
        feat_mat = build_candidate_feature_matrix(
            r["query"],
            r.get("unit"),
            r.get("section_hint"),
            r.get("specimen", "unknown"),
            is_status,
            cand_list,
            cand_sims,
            index.records,
        )
        labels = np.array([1 if c == gold else 0 for c in cand_list], dtype=np.int32)
        xs.append(feat_mat)
        ys.append(labels)
        groups.append(len(cand_list))
        if not training:
            eval_groups.append((cand_list, gold))

    X = np.concatenate(xs, axis=0) if xs else np.zeros((0, len(RANKER_FEATURE_NAMES)), dtype=np.float32)
    y = np.concatenate(ys, axis=0) if ys else np.zeros((0,), dtype=np.int32)
    return X, y, groups, eval_groups


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=Path("data/loinc"))
    parser.add_argument("--embedder-ckpt", type=Path, default=Path("checkpoints/loinc/embedder/best.pt"))
    parser.add_argument("--tokenizer-dir", type=Path, default=Path("checkpoints/loinc/embedder/tokenizer"))
    parser.add_argument("--index-dir", type=Path, default=Path("checkpoints/loinc/index"))
    parser.add_argument("--out-path", type=Path, default=Path("checkpoints/loinc/ranker.txt"))
    parser.add_argument("--max-train", type=int, default=35000)
    args = parser.parse_args()

    t0 = time.time()
    device = torch.device("cuda:0" if torch.cuda.is_available() else "cpu")
    ckpt = torch.load(args.embedder_ckpt, map_location=device, weights_only=False)
    model = LoincBiEncoder(ckpt["model_name"], proj_dim=ckpt["proj_dim"], from_pretrained=False).to(device)
    model.load_state_dict(ckpt["model_state"])
    tok = AutoTokenizer.from_pretrained(args.tokenizer_dir)
    index = LoincInt8Index(args.index_dir)

    train_rows = _load_pairs(args.data_dir / "pairs_train.jsonl", max_rows=args.max_train)
    val_rows = _load_pairs(args.data_dir / "pairs_val.jsonl")
    print(f"Encoding queries: train={len(train_rows)}, val={len(val_rows)}", flush=True)

    train_q = _encode(model, tok, [format_query_text(r["query"], r.get("unit"), r.get("section_hint")) for r in train_rows], device)
    val_q = _encode(model, tok, [format_query_text(r["query"], r.get("unit"), r.get("section_hint")) for r in val_rows], device)

    # Train on a split of val-like unseen distribution? Better: use LambdaRank across all train
    # queries with strong regularization & NDCG@3 early stopping on val_c (exact same candidate pool).
    X_train, y_train, g_train, _ = _build_dataset(train_rows, train_q, index, training=True)
    X_val, y_val, g_val, eval_groups = _build_dataset(val_rows, val_q, index, training=False)
    print(f"Ranker matrices: X_train={X_train.shape} ({len(g_train)} groups), X_val={X_val.shape} ({len(g_val)} groups) ({time.time() - t0:.1f}s)", flush=True)

    ranker = lgb.LGBMRanker(
        objective="lambdarank",
        metric="ndcg",
        eval_at=[1, 3],
        n_estimators=300,
        learning_rate=0.03,
        num_leaves=23,
        max_depth=5,
        min_child_samples=30,
        subsample=0.8,
        colsample_bytree=0.8,
        reg_alpha=0.5,
        reg_lambda=1.0,
        random_state=42,
        n_jobs=4,
        verbose=-1,
    )
    ranker.fit(
        X_train,
        y_train,
        group=g_train,
        eval_set=[(X_val, y_val)],
        eval_group=[g_val],
        callbacks=[lgb.early_stopping(40, verbose=False)],
    )

    val_scores = ranker.predict(X_val)
    offset = 0
    r1 = r3 = 0
    for cands, gold in eval_groups:
        n = len(cands)
        scores = val_scores[offset : offset + n]
        offset += n
        order = np.argsort(-scores)
        ranked = [cands[k] for k in order]
        if ranked and ranked[0] == gold:
            r1 += 1
        if gold in ranked[:3]:
            r3 += 1

    total = len(eval_groups)
    stats = {
        "val_queries": total,
        "ranker_r1": round(r1 / max(total, 1), 4),
        "ranker_r3": round(r3 / max(total, 1), 4),
        "best_iteration": int(ranker.best_iteration_ or ranker.n_estimators),
    }
    args.out_path.parent.mkdir(parents=True, exist_ok=True)
    ranker.booster_.save_model(str(args.out_path))
    stats["model_bytes"] = int(args.out_path.stat().st_size)
    (args.out_path.parent / "ranker_stats.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(f"Saved LOINC ranker: {json.dumps(stats)}", flush=True)


if __name__ == "__main__":
    main()
