"""Fine-tune compact LOINC bi-encoder on data/loinc/ (English v1).

Joint objective:
  1. Contrastive InfoNCE loss with in-batch + explicit hard negatives from pairs_train.jsonl
  2. Calibrated binary cosine BCE loss on exact 50/50 pairs_binary_train.jsonl

Builds and verifies the int8 256-dim index over all 18,191 LOINC codes at the end.
"""

from __future__ import annotations

import argparse
import json
import math
import random
import time
from pathlib import Path
from typing import Any

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from sklearn.metrics import accuracy_score, f1_score, roc_auc_score
from torch.utils.data import DataLoader, Dataset
from transformers import AutoTokenizer

from loinc_model.encoder import DEFAULT_BASE_MODEL, LoincBiEncoder, count_trainable_params
from loinc_model.index import (
    LoincInt8Index,
    format_entry_text,
    format_query_text,
    save_int8_index,
)
from synth.content_sources import load_loinc_entries


def _set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)


def _load_contrastive_en(path: Path) -> list[dict[str, Any]]:
    rows = []
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            r = json.loads(line)
            if r.get("query_language") != "en":
                continue
            if r.get("label") != 1 or not r.get("positive_loinc") or not r.get("hard_negatives"):
                continue
            rows.append(r)
    return rows


def _load_binary_en(path: Path) -> list[dict[str, Any]]:
    rows = []
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            r = json.loads(line)
            if r.get("query_language") != "en":
                continue
            target_text = r.get("positive_text") if r["label"] == 1 else r.get("negative_text")
            if not target_text:
                continue
            rows.append(r)
    return rows


class ContrastiveDataset(Dataset):
    def __init__(self, rows: list[dict[str, Any]], seed: int = 42) -> None:
        self.rows = rows
        self.rng = random.Random(seed)

    def __len__(self) -> int:
        return len(self.rows)

    def __getitem__(self, idx: int) -> tuple[str, str, str]:
        r = self.rows[idx]
        q_txt = format_query_text(r["query"], r.get("unit"), r.get("section_hint"))
        pos_txt = r["positive_text"]
        hns = r["hard_negatives"]
        # Prioritize specimen/scale hard negatives slightly when available.
        priority = [h for h in hns if h["reason"] in ("same_component_diff_specimen", "same_component_diff_scale")]
        hn = self.rng.choice(priority if (priority and self.rng.random() < 0.7) else hns)
        return q_txt, pos_txt, hn["text"]


class BinaryDataset(Dataset):
    def __init__(self, rows: list[dict[str, Any]]) -> None:
        self.rows = rows

    def __len__(self) -> int:
        return len(self.rows)

    def __getitem__(self, idx: int) -> tuple[str, str, float]:
        r = self.rows[idx]
        q_txt = format_query_text(r["query"], r.get("unit"), r.get("section_hint"))
        d_txt = r["positive_text"] if r["label"] == 1 else r["negative_text"]
        return q_txt, d_txt, float(r["label"])


@torch.no_grad()
def encode_texts(
    model: LoincBiEncoder,
    tokenizer: Any,
    texts: list[str],
    device: torch.device,
    *,
    batch_size: int = 256,
    max_length: int = 64,
) -> np.ndarray:
    model.eval()
    chunks: list[np.ndarray] = []
    for i in range(0, len(texts), batch_size):
        enc = tokenizer(
            texts[i : i + batch_size],
            padding=True,
            truncation=True,
            max_length=max_length,
            return_tensors="pt",
        )
        ids = enc["input_ids"].to(device, non_blocking=True)
        mask = enc["attention_mask"].to(device, non_blocking=True)
        with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
            vecs = model(ids, mask)
        chunks.append(vecs.float().cpu().numpy())
    return np.concatenate(chunks, axis=0)


@torch.no_grad()
def evaluate_retrieval_and_binary(
    model: LoincBiEncoder,
    tokenizer: Any,
    entries: list[Any],
    entry_texts: list[str],
    val_contrastive: list[dict[str, Any]],
    val_binary: list[dict[str, Any]],
    device: torch.device,
) -> dict[str, float]:
    code_to_idx = {e.code: i for i, e in enumerate(entries)}
    cat_vecs = encode_texts(model, tokenizer, entry_texts, device, batch_size=256, max_length=72)

    q_texts = [format_query_text(r["query"], r.get("unit"), r.get("section_hint")) for r in val_contrastive]
    q_vecs = encode_texts(model, tokenizer, q_texts, device, batch_size=256, max_length=64)
    gold_idx = np.array([code_to_idx.get(r["positive_loinc"], -1) for r in val_contrastive], dtype=np.int64)

    r1 = r3 = r10 = r25 = 0
    total = 0
    for i in range(0, len(val_contrastive), 512):
        sims = q_vecs[i : i + 512] @ cat_vecs.T
        top25 = np.argpartition(-sims, 24, axis=1)[:, :25]
        rows_ar = np.arange(sims.shape[0])[:, None]
        order = np.argsort(-sims[rows_ar, top25], axis=1)
        top25 = top25[rows_ar, order]
        g = gold_idx[i : i + 512]
        for j in range(len(g)):
            if g[j] < 0:
                continue
            total += 1
            if top25[j, 0] == g[j]:
                r1 += 1
            if g[j] in top25[j, :3]:
                r3 += 1
            if g[j] in top25[j, :10]:
                r10 += 1
            if g[j] in top25[j, :25]:
                r25 += 1

    # Binary eval on up to 6000 pairs for speed (full set at final eval).
    bin_sub = val_binary[:6000]
    bq = encode_texts(
        model,
        tokenizer,
        [format_query_text(r["query"], r.get("unit"), r.get("section_hint")) for r in bin_sub],
        device,
        batch_size=256,
        max_length=64,
    )
    bd = encode_texts(
        model,
        tokenizer,
        [r["positive_text"] if r["label"] == 1 else r["negative_text"] for r in bin_sub],
        device,
        batch_size=256,
        max_length=72,
    )
    cos_scores = np.sum(bq * bd, axis=1)
    labels = np.array([r["label"] for r in bin_sub], dtype=np.int64)
    logits = float(model.bin_scale.item()) * cos_scores + float(model.bin_bias.item())
    probs = 1.0 / (1.0 + np.exp(-np.clip(logits, -20, 20)))
    auc = float(roc_auc_score(labels, cos_scores))
    acc = float(accuracy_score(labels, probs >= 0.5))
    f1 = float(f1_score(labels, probs >= 0.5))

    return {
        "recall_at_1": round(r1 / max(total, 1), 4),
        "recall_at_3": round(r3 / max(total, 1), 4),
        "recall_at_10": round(r10 / max(total, 1), 4),
        "recall_at_25": round(r25 / max(total, 1), 4),
        "bin_auc": round(auc, 4),
        "bin_acc": round(acc, 4),
        "bin_f1": round(f1, 4),
        "score": round((r3 / max(total, 1)) + 0.5 * (r1 / max(total, 1)), 4),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=Path("data/loinc"))
    parser.add_argument("--out-dir", type=Path, default=Path("checkpoints/loinc/embedder"))
    parser.add_argument("--index-dir", type=Path, default=Path("checkpoints/loinc/index"))
    parser.add_argument("--model-name", type=str, default=DEFAULT_BASE_MODEL)
    parser.add_argument("--proj-dim", type=int, default=256)
    parser.add_argument("--epochs", type=int, default=4)
    parser.add_argument("--batch-size", type=int, default=128)
    parser.add_argument("--lr", type=float, default=4e-5)
    parser.add_argument("--tau", type=float, default=0.05)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    _set_seed(args.seed)
    device = torch.device("cuda:0" if torch.cuda.is_available() else "cpu")
    if device.type == "cuda":
        torch.cuda.set_per_process_memory_fraction(0.85, 0)
    print(f"Training LOINC embedder ({args.model_name}) on {device}", flush=True)

    tokenizer = AutoTokenizer.from_pretrained(args.model_name)
    model = LoincBiEncoder(args.model_name, proj_dim=args.proj_dim, from_pretrained=True).to(device)
    print(f"Params: {count_trainable_params(model):,}", flush=True)

    train_c = _load_contrastive_en(args.data_dir / "pairs_train.jsonl")
    val_c = _load_contrastive_en(args.data_dir / "pairs_val.jsonl")
    train_b = _load_binary_en(args.data_dir / "pairs_binary_train.jsonl")
    val_b = _load_binary_en(args.data_dir / "pairs_binary_val.jsonl")
    print(
        f"Loaded English pairs: train_c={len(train_c)}, val_c={len(val_c)}, "
        f"train_b={len(train_b)}, val_b={len(val_b)}",
        flush=True,
    )

    entries = load_loinc_entries()
    entry_texts = [format_entry_text(e) for e in entries]

    def collate_c(batch: list[tuple[str, str, str]]) -> dict[str, Any]:
        qs, ps, hs = zip(*batch)
        return {
            "q": tokenizer(list(qs), padding=True, truncation=True, max_length=64, return_tensors="pt"),
            "p": tokenizer(list(ps), padding=True, truncation=True, max_length=72, return_tensors="pt"),
            "h": tokenizer(list(hs), padding=True, truncation=True, max_length=72, return_tensors="pt"),
        }

    def collate_b(batch: list[tuple[str, str, float]]) -> dict[str, Any]:
        qs, ds, ls = zip(*batch)
        return {
            "q": tokenizer(list(qs), padding=True, truncation=True, max_length=64, return_tensors="pt"),
            "d": tokenizer(list(ds), padding=True, truncation=True, max_length=72, return_tensors="pt"),
            "y": torch.tensor(ls, dtype=torch.float32),
        }

    loader_c = DataLoader(ContrastiveDataset(train_c, args.seed), batch_size=args.batch_size, shuffle=True, num_workers=2, collate_fn=collate_c, drop_last=True)
    loader_b = DataLoader(BinaryDataset(train_b), batch_size=args.batch_size, shuffle=True, num_workers=2, collate_fn=collate_b, drop_last=True)

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=0.01)
    total_steps = args.epochs * len(loader_c)
    warmup = max(1, total_steps // 10)

    def lr_lambda(step: int) -> float:
        if step < warmup:
            return float(step + 1) / float(warmup)
        prog = (step - warmup) / max(total_steps - warmup, 1)
        return max(0.05, 0.5 * (1.0 + math.cos(math.pi * prog)))

    scheduler = torch.optim.lr_scheduler.LambdaLR(optimizer, lr_lambda)
    args.out_dir.mkdir(parents=True, exist_ok=True)
    tokenizer.save_pretrained(args.out_dir / "tokenizer")

    best_score = -1.0
    history: list[dict[str, Any]] = []
    bin_iter = iter(loader_b)

    for epoch in range(1, args.epochs + 1):
        model.train()
        t0 = time.time()
        loss_c_sum = 0.0
        loss_b_sum = 0.0
        steps = 0

        for batch_c in loader_c:
            try:
                batch_b = next(bin_iter)
            except StopIteration:
                bin_iter = iter(loader_b)
                batch_b = next(bin_iter)

            optimizer.zero_grad(set_to_none=True)
            with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                q_emb = model(batch_c["q"]["input_ids"].to(device), batch_c["q"]["attention_mask"].to(device))
                p_emb = model(batch_c["p"]["input_ids"].to(device), batch_c["p"]["attention_mask"].to(device))
                h_emb = model(batch_c["h"]["input_ids"].to(device), batch_c["h"]["attention_mask"].to(device))
                candidates = torch.cat([p_emb, h_emb], dim=0)
                logits_c = (q_emb @ candidates.T) / args.tau
                targets_c = torch.arange(q_emb.size(0), device=device)
                loss_c = F.cross_entropy(logits_c, targets_c)

                bq = model(batch_b["q"]["input_ids"].to(device), batch_b["q"]["attention_mask"].to(device))
                bd = model(batch_b["d"]["input_ids"].to(device), batch_b["d"]["attention_mask"].to(device))
                cos_b = (bq * bd).sum(dim=-1)
                logits_b = model.bin_scale * cos_b + model.bin_bias
                loss_b = F.binary_cross_entropy_with_logits(logits_b, batch_b["y"].to(device))

                loss = loss_c + 0.3 * loss_b

            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            optimizer.step()
            scheduler.step()
            loss_c_sum += float(loss_c.item())
            loss_b_sum += float(loss_b.item())
            steps += 1

        val_m = evaluate_retrieval_and_binary(model, tokenizer, entries, entry_texts, val_c, val_b, device)
        rec = {
            "epoch": epoch,
            "loss_c": round(loss_c_sum / max(steps, 1), 4),
            "loss_b": round(loss_b_sum / max(steps, 1), 4),
            "elapsed_s": round(time.time() - t0, 1),
            **val_m,
        }
        history.append(rec)
        print(json.dumps(rec), flush=True)

        if val_m["score"] > best_score:
            best_score = val_m["score"]
            torch.save(
                {
                    "model_state": model.state_dict(),
                    "model_name": args.model_name,
                    "proj_dim": args.proj_dim,
                    "epoch": epoch,
                    "val_metrics": val_m,
                },
                args.out_dir / "best.pt",
            )
            print(f"  -> saved best LOINC embedder (score={best_score:.4f})", flush=True)

    (args.out_dir / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")

    # Build and verify int8 256-dim index over all 18,191 codes from best checkpoint.
    best = torch.load(args.out_dir / "best.pt", weights_only=False)
    model.load_state_dict(best["model_state"])
    cat_vecs = encode_texts(model, tokenizer, entry_texts, device, batch_size=256, max_length=72)
    idx_stats = save_int8_index(args.index_dir, entries, cat_vecs, dim=args.proj_dim)

    # Compare fp32 vs int8 Recall@1/@3/@25 on val_c.
    index = LoincInt8Index(args.index_dir)
    q_texts = [format_query_text(r["query"], r.get("unit"), r.get("section_hint")) for r in val_c]
    q_vecs = encode_texts(model, tokenizer, q_texts, device, batch_size=256, max_length=64)
    gold_idx = np.array([index.code_to_idx.get(r["positive_loinc"], -1) for r in val_c], dtype=np.int64)
    top25, _ = index.search_batch(q_vecs, top_k=25)
    valid = gold_idx >= 0
    r1 = float(np.mean(top25[valid, 0] == gold_idx[valid]))
    r3 = float(np.mean([gold_idx[i] in top25[i, :3] for i in np.where(valid)[0]]))
    r25 = float(np.mean([gold_idx[i] in top25[i, :25] for i in np.where(valid)[0]]))
    idx_stats.update({"int8_val_r1": round(r1, 4), "int8_val_r3": round(r3, 4), "int8_val_r25": round(r25, 4)})
    (args.index_dir / "stats.json").write_text(json.dumps(idx_stats, indent=2), encoding="utf-8")
    print(f"Built int8 LOINC index: {json.dumps(idx_stats)}", flush=True)


if __name__ == "__main__":
    main()
