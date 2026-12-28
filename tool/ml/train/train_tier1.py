"""Train Tier 1 box tagger + pairwise biaffine linker on synthetic PDFium pages.

Strictly trains on split == "train" and validates/calibrates on split == "val"
from data/synthetic/pages.jsonl. Never touches held-out real reports.
"""

from __future__ import annotations

import argparse
import gc
import json
import math
import random
import time
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset

from features.box_features import (
    NUM_BOX_FEATURES,
    NUM_HASH_BUCKETS,
    NUM_LINK_TYPES,
    NUM_ROLES,
    ROLES,
    ROLE_TO_ID,
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
)

_NON_RESULT_ROLE_IDS = frozenset(
    ROLE_TO_ID[r]
    for r in (
        "header",
        "footer",
        "lab_name",
        "patient_meta",
        "report_title",
        "noise",
        "interpretation_table",
    )
)
from models.tier1_tagger import Tier1BoxTaggerLinker, count_parameters


def _set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)


def load_and_featurize_synthetic(
    pages_paths: list[Path],
    *,
    cache_path: Path | None = None,
    max_docs: int | None = None,
    oversample_last: int = 1,
) -> tuple[list[dict[str, np.ndarray]], list[dict[str, np.ndarray]]]:
    """Load synthetic (and optional disjoint real pseudo-labeled) pages grouped by doc_id."""
    if cache_path is not None and cache_path.exists() and max_docs is None:
        t0 = time.time()
        data = torch.load(cache_path, weights_only=False)
        print(
            f"Loaded cached features from {cache_path}: "
            f"train={len(data['train'])}, val={len(data['val'])} ({time.time() - t0:.1f}s)",
            flush=True,
        )
        return data["train"], data["val"]

    t0 = time.time()
    unit_lex = load_unit_lexicon()
    train_items: list[dict[str, np.ndarray]] = []
    val_items: list[dict[str, np.ndarray]] = []

    n_sources = len(pages_paths)
    docs_seen = 0
    for src_idx, pages_path in enumerate(pages_paths):
        docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
        with pages_path.open("r", encoding="utf-8") as fh:
            for line in fh:
                if not line.strip():
                    continue
                p = json.loads(line)
                if p.get("split") not in ("train", "val"):
                    continue
                docs[p["doc_id"]].append(p)

        doc_ids = sorted(docs.keys())
        if max_docs is not None:
            remaining = max(0, max_docs - docs_seen)
            doc_ids = doc_ids[:remaining]
        docs_seen += len(doc_ids)

        repeat_train = oversample_last if (src_idx == n_sources - 1 and oversample_last > 1) else 1
        src_train = 0
        src_val = 0
        for idx, doc_id in enumerate(doc_ids):
            pages = sorted(docs.pop(doc_id), key=lambda x: int(x["page_number"]))
            rep_idx = build_doc_repeat_index(pages)
            pcount = len(pages)
            for p in pages:
                if not p.get("boxes"):
                    continue
                feat = extract_page_features(
                    p,
                    repeat_index=rep_idx,
                    page_count=pcount,
                    unit_lexicon=unit_lex,
                    include_labels=True,
                )
                feat.pop("visual_order", None)
                if p["split"] == "train":
                    for _ in range(repeat_train):
                        train_items.append(feat)
                        src_train += 1
                else:
                    val_items.append(feat)
                    src_val += 1
            if (idx + 1) % 2500 == 0:
                print(
                    f"  [{pages_path.name}] featurized {idx + 1}/{len(doc_ids)} docs "
                    f"(train_p={len(train_items)}, val_p={len(val_items)}, {time.time() - t0:.1f}s)",
                    flush=True,
                )
        docs.clear()
        gc.collect()
        print(
            f"  source {pages_path}: train_added={src_train} (x{repeat_train}), val_added={src_val}",
            flush=True,
        )

    print(
        f"Featurization complete: train={len(train_items)}, val={len(val_items)} ({time.time() - t0:.1f}s)",
        flush=True,
    )
    if cache_path is not None and max_docs is None:
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        torch.save({"train": train_items, "val": val_items}, cache_path)
        print(f"Saved feature cache to {cache_path}", flush=True)
    return train_items, val_items


class PageFeatureDataset(Dataset):
    def __init__(self, items: list[dict[str, np.ndarray]], *, augment: bool = False, oov_aug: bool = True) -> None:
        self.items = items
        self.augment = augment
        self.oov_aug = oov_aug

    def __len__(self) -> int:
        return len(self.items)

    def __getitem__(self, idx: int) -> dict[str, np.ndarray]:
        item = self.items[idx]
        if not self.augment:
            return item

        ngram_ids = item["ngram_ids"].copy()
        box_feats = item["box_feats"].copy()
        coords = item["coords"].copy()
        role_ids = item["role_ids"].copy()
        arc_heads = item["arc_heads"].copy()
        link_type_ids = item["link_type_ids"].copy()
        n = coords.shape[0]

        # Sim-to-real jitter: global page shift & scale so model cannot memorize fixed margins/positions.
        shift_x = float(np.random.uniform(-0.08, 0.08))
        shift_y = float(np.random.uniform(-0.12, 0.12))
        scale_xy = float(np.random.uniform(0.85, 1.15))
        jitter_xy = np.random.uniform(-0.006, 0.006, size=(n, 2)).astype(np.float32)

        l_col = np.clip((box_feats[:, 0] - 0.5) * scale_xy + 0.5 + shift_x + jitter_xy[:, 0], 0.0, 1.0)
        t_col = np.clip((box_feats[:, 1] - 0.5) * scale_xy + 0.5 + shift_y + jitter_xy[:, 1], 0.0, 1.0)
        r_col = np.clip((box_feats[:, 2] - 0.5) * scale_xy + 0.5 + shift_x + jitter_xy[:, 0], 0.0, 1.0)
        b_col = np.clip((box_feats[:, 3] - 0.5) * scale_xy + 0.5 + shift_y + jitter_xy[:, 1], 0.0, 1.0)
        bw_col = np.maximum(r_col - l_col, 1e-4)
        bh_col = np.maximum(b_col - t_col, 1e-4)
        cx_col = 0.5 * (l_col + r_col)
        cy_col = 0.5 * (t_col + b_col)

        box_feats[:, 0], box_feats[:, 1], box_feats[:, 2], box_feats[:, 3] = l_col, t_col, r_col, b_col
        box_feats[:, 4], box_feats[:, 5], box_feats[:, 6], box_feats[:, 7] = cx_col, cy_col, bw_col, bh_col
        coords[:, 0], coords[:, 1], coords[:, 2], coords[:, 3] = cx_col, cy_col, bw_col, bh_col

        # Update page band flags to match shifted cy so bands don't leak unshifted coordinates.
        box_feats[:, 11] = (cy_col < 0.12).astype(np.float32)
        box_feats[:, 13] = (cy_col > 0.88).astype(np.float32)
        box_feats[:, 12] = ((cy_col >= 0.12) & (cy_col <= 0.88)).astype(np.float32)

        # Boilerplate n-gram OOV randomization (optional; disabled via --no-oov-aug).
        if self.oov_aug and random.random() < 0.85:
            non_res_mask = np.isin(role_ids, list(_NON_RESULT_ROLE_IDS))
            if non_res_mask.any():
                oov_pick = non_res_mask & (np.random.random(n) < 0.35)
                oov_indices = np.where(oov_pick)[0]
                if oov_indices.size > 0:
                    active = ngram_ids[oov_indices] != 0
                    rand_buckets = np.random.randint(1, NUM_HASH_BUCKETS, size=active.shape, dtype=np.int64)
                    ngram_ids[oov_indices] = np.where(active, rand_buckets, 0)

        # Mild casing augmentation proxy: flip all-caps/title-case flags on 30% of pages.
        if random.random() < 0.30:
            box_feats[:, 38] = 1.0  # is_all_caps
            box_feats[:, 39] = 0.0  # is_title_case

        # Mild text dropout on all boxes (simulate unseen words/typos).
        if random.random() < 0.25:
            drop_mask = np.random.random(ngram_ids.shape) < 0.12
            ngram_ids[drop_mask] = 0

        return {
            "ngram_ids": ngram_ids,
            "box_feats": box_feats,
            "coords": coords,
            "role_ids": role_ids,
            "arc_heads": arc_heads,
            "link_type_ids": link_type_ids,
        }


def collate_pages(batch: list[dict[str, np.ndarray]]) -> dict[str, torch.Tensor]:
    max_n = max(x["coords"].shape[0] for x in batch)
    bsz = len(batch)
    k = batch[0]["ngram_ids"].shape[1]
    f_dim = batch[0]["box_feats"].shape[1]

    ngram_ids = np.zeros((bsz, max_n, k), dtype=np.int64)
    box_feats = np.zeros((bsz, max_n, f_dim), dtype=np.float32)
    coords = np.zeros((bsz, max_n, 4), dtype=np.float32)
    mask = np.zeros((bsz, max_n), dtype=bool)
    role_ids = np.full((bsz, max_n), -100, dtype=np.int64)
    arc_heads = np.full((bsz, max_n), -100, dtype=np.int64)
    link_type_ids = np.full((bsz, max_n), -100, dtype=np.int64)

    for i, item in enumerate(batch):
        n = item["coords"].shape[0]
        ngram_ids[i, :n] = item["ngram_ids"]
        box_feats[i, :n] = item["box_feats"]
        coords[i, :n] = item["coords"]
        mask[i, :n] = True
        role_ids[i, :n] = item["role_ids"]
        arc_heads[i, :n] = item["arc_heads"]
        link_type_ids[i, :n] = item["link_type_ids"]

    return {
        "ngram_ids": torch.from_numpy(ngram_ids),
        "box_feats": torch.from_numpy(box_feats),
        "coords": torch.from_numpy(coords),
        "mask": torch.from_numpy(mask),
        "role_ids": torch.from_numpy(role_ids),
        "arc_heads": torch.from_numpy(arc_heads),
        "link_type_ids": torch.from_numpy(link_type_ids),
    }


def _compute_role_class_weights(train_items: list[dict[str, np.ndarray]]) -> torch.Tensor:
    counts = np.zeros(NUM_ROLES, dtype=np.float64)
    for item in train_items:
        r = item["role_ids"]
        valid = r[r >= 0]
        counts += np.bincount(valid, minlength=NUM_ROLES)
    total = counts.sum()
    inv = np.where(counts > 0, total / (NUM_ROLES * np.maximum(counts, 1.0)), 1.0)
    # Mild square-root dampening so ultra-frequent roles don't collapse while rare roles gain recall.
    w = np.sqrt(inv)
    w = w / w.mean()
    return torch.tensor(np.clip(w, 0.5, 4.0), dtype=torch.float32)


@torch.no_grad()
def evaluate_val(
    model: Tier1BoxTaggerLinker,
    loader: DataLoader,
    device: torch.device,
) -> dict[str, float]:
    model.eval()
    role_correct = 0
    role_total = 0
    arc_correct = 0
    arc_total = 0
    nonroot_tp = 0
    nonroot_pred = 0
    nonroot_gold = 0
    link_correct = 0
    link_total = 0
    total_loss = 0.0
    n_batches = 0

    for batch in loader:
        ngram_ids = batch["ngram_ids"].to(device, non_blocking=True)
        box_feats = batch["box_feats"].to(device, non_blocking=True)
        coords = batch["coords"].to(device, non_blocking=True)
        mask = batch["mask"].to(device, non_blocking=True)
        role_ids = batch["role_ids"].to(device, non_blocking=True)
        arc_heads = batch["arc_heads"].to(device, non_blocking=True)
        link_type_ids = batch["link_type_ids"].to(device, non_blocking=True)

        with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
            role_logits, arc_logits, link_logits = model(ngram_ids, box_feats, coords, mask, gold_heads=None)
            l_role = F.cross_entropy(role_logits.view(-1, NUM_ROLES), role_ids.view(-1), ignore_index=-100)
            l_arc = F.cross_entropy(arc_logits.view(-1, arc_logits.size(-1)), arc_heads.view(-1), ignore_index=-100)
            l_link = F.cross_entropy(link_logits.view(-1, NUM_LINK_TYPES), link_type_ids.view(-1), ignore_index=-100)
            loss = l_role + l_arc + 0.5 * l_link

        total_loss += float(loss.item())
        n_batches += 1

        valid_r = role_ids >= 0
        pred_r = role_logits.argmax(dim=-1)
        role_correct += int((pred_r[valid_r] == role_ids[valid_r]).sum().item())
        role_total += int(valid_r.sum().item())

        valid_a = arc_heads >= 0
        pred_a = arc_logits.argmax(dim=-1)
        arc_correct += int((pred_a[valid_a] == arc_heads[valid_a]).sum().item())
        arc_total += int(valid_a.sum().item())

        gold_nr = valid_a & (arc_heads > 0)
        pred_nr = valid_a & (pred_a > 0)
        nonroot_tp += int((gold_nr & (pred_a == arc_heads)).sum().item())
        nonroot_pred += int(pred_nr.sum().item())
        nonroot_gold += int(gold_nr.sum().item())

        pred_l = link_logits.argmax(dim=-1)
        link_correct += int((pred_l[gold_nr] == link_type_ids[gold_nr]).sum().item())
        link_total += int(gold_nr.sum().item())

    p = nonroot_tp / max(nonroot_pred, 1)
    r = nonroot_tp / max(nonroot_gold, 1)
    arc_f1 = 2 * p * r / max(p + r, 1e-12)
    return {
        "val_loss": total_loss / max(n_batches, 1),
        "role_acc": role_correct / max(role_total, 1),
        "arc_acc": arc_correct / max(arc_total, 1),
        "nonroot_arc_f1": arc_f1,
        "link_type_acc": link_correct / max(link_total, 1),
        "score": 0.5 * (role_correct / max(role_total, 1)) + 0.5 * arc_f1,
    }


@torch.no_grad()
def fit_temperature_scaling(
    model: Tier1BoxTaggerLinker,
    loader: DataLoader,
    device: torch.device,
    *,
    min_auto_accept: float = 0.88,
    target_precision: float = 0.99,
) -> dict[str, Any]:
    """Fit post-hoc temperature scaling and auto-accept threshold strictly on val."""
    model.eval()
    arc_nlls: dict[float, list[float]] = {t: [] for t in (0.6, 0.8, 1.0, 1.2, 1.5, 2.0)}
    role_nlls: dict[float, list[float]] = {t: [] for t in (0.6, 0.8, 1.0, 1.2, 1.5, 2.0)}
    cached_logits: list[tuple[torch.Tensor, torch.Tensor]] = []

    max_batches = 60
    for bi, batch in enumerate(loader):
        if bi >= max_batches:
            break
        ngram_ids = batch["ngram_ids"].to(device)
        box_feats = batch["box_feats"].to(device)
        coords = batch["coords"].to(device)
        mask = batch["mask"].to(device)
        role_ids = batch["role_ids"].to(device)
        arc_heads = batch["arc_heads"].to(device)

        role_logits, arc_logits, _ = model(ngram_ids, box_feats, coords, mask, gold_heads=None)
        rl_f = role_logits.float().view(-1, NUM_ROLES)
        rt_f = role_ids.view(-1)
        al_f = arc_logits.float().view(-1, arc_logits.size(-1))
        at_f = arc_heads.view(-1)
        for t in role_nlls:
            role_nlls[t].append(float(F.cross_entropy(rl_f / t, rt_f, ignore_index=-100).item()))
        for t in arc_nlls:
            arc_nlls[t].append(float(F.cross_entropy(al_f / t, at_f, ignore_index=-100).item()))

        valid_r = (rt_f == ROLE_TO_ID["test_name"]) | (rt_f == ROLE_TO_ID["value"]) | (rt_f == ROLE_TO_ID["text_value"])
        if bool(valid_r.any()):
            cached_logits.append((rl_f[valid_r].cpu(), rt_f[valid_r].cpu()))

    best_role_t = min(role_nlls, key=lambda t: float(np.mean(role_nlls[t])))
    best_arc_t = min(arc_nlls, key=lambda t: float(np.mean(arc_nlls[t])))

    candidates = [0.88, 0.90, 0.92, 0.94, 0.96, 0.97, 0.98]
    chosen = max(min_auto_accept, 0.92)
    sweep_stats: dict[str, float] = {}
    if cached_logits:
        all_rl = torch.cat([x[0] for x in cached_logits], dim=0)
        all_rt = torch.cat([x[1] for x in cached_logits], dim=0)
        probs = F.softmax(all_rl / float(best_role_t), dim=-1)
        confs, preds = probs.max(dim=-1)
        correct = preds == all_rt
        found = False
        for thr in candidates:
            if thr < min_auto_accept:
                continue
            sel = confs >= thr
            if int(sel.sum().item()) == 0:
                continue
            prec = float(correct[sel].float().mean().item())
            sweep_stats[f"{thr:.2f}"] = round(prec, 5)
            if not found and prec >= target_precision:
                chosen = thr
                found = True
        if not found:
            chosen = max(min_auto_accept, candidates[-1])

    return {
        "role_temperature": float(best_role_t),
        "arc_temperature": float(best_arc_t),
        "auto_accept_threshold": float(chosen),
        "val_target_precision_sweep": sweep_stats,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pages", type=Path, nargs="+", default=[Path("data/synthetic/pages.jsonl")])
    parser.add_argument("--cache", type=Path, default=None)
    parser.add_argument("--out-dir", type=Path, default=Path("checkpoints/tier1"))
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch-size", type=int, default=32)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--d-model", type=int, default=192)
    parser.add_argument("--n-layers", type=int, default=5)
    parser.add_argument("--n-heads", type=int, default=6)
    parser.add_argument("--d-ff", type=int, default=512)
    parser.add_argument("--dropout", type=float, default=0.20)
    parser.add_argument("--weight-decay", type=float, default=0.05)
    parser.add_argument("--no-oov-aug", action="store_true")
    parser.add_argument("--oversample-last", type=int, default=1)
    parser.add_argument("--min-auto-accept", type=float, default=0.88)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--max-docs", type=int, default=None)
    parser.add_argument("--num-workers", type=int, default=0)
    args = parser.parse_args()

    _set_seed(args.seed)
    device = torch.device("cuda:0" if torch.cuda.is_available() else "cpu")
    if device.type == "cuda":
        torch.cuda.set_per_process_memory_fraction(0.85, 0)
    print(f"Training Tier 1 on device={device}", flush=True)

    train_items, val_items = load_and_featurize_synthetic(
        args.pages,
        cache_path=args.cache,
        max_docs=args.max_docs,
        oversample_last=args.oversample_last,
    )
    role_weights = _compute_role_class_weights(train_items).to(device)

    train_ds = PageFeatureDataset(train_items, augment=True, oov_aug=not args.no_oov_aug)
    val_ds = PageFeatureDataset(val_items, augment=False)
    train_loader = DataLoader(
        train_ds,
        batch_size=args.batch_size,
        shuffle=True,
        num_workers=args.num_workers,
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_pages,
        drop_last=False,
    )
    val_loader = DataLoader(
        val_ds,
        batch_size=args.batch_size,
        shuffle=False,
        num_workers=min(args.num_workers, 2),
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_pages,
    )

    model = Tier1BoxTaggerLinker(
        num_buckets=NUM_HASH_BUCKETS,
        num_box_features=NUM_BOX_FEATURES,
        num_roles=NUM_ROLES,
        num_link_types=NUM_LINK_TYPES,
        d_model=args.d_model,
        n_heads=args.n_heads,
        n_layers=args.n_layers,
        d_ff=args.d_ff,
        dropout=args.dropout,
    ).to(device)
    n_params = count_parameters(model)
    print(f"Tier1BoxTaggerLinker params: {n_params:,}", flush=True)

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    total_steps = args.epochs * len(train_loader)
    warmup_steps = min(500, max(1, total_steps // 10))

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        progress = (step - warmup_steps) / max(total_steps - warmup_steps, 1)
        return max(0.05, 0.5 * (1.0 + math.cos(math.pi * progress)))

    scheduler = torch.optim.lr_scheduler.LambdaLR(optimizer, lr_lambda)

    args.out_dir.mkdir(parents=True, exist_ok=True)
    best_score = -1.0
    history: list[dict[str, Any]] = []

    for epoch in range(1, args.epochs + 1):
        model.train()
        t0 = time.time()
        running_loss = 0.0
        steps = 0
        for batch in train_loader:
            ngram_ids = batch["ngram_ids"].to(device, non_blocking=True)
            box_feats = batch["box_feats"].to(device, non_blocking=True)
            coords = batch["coords"].to(device, non_blocking=True)
            mask = batch["mask"].to(device, non_blocking=True)
            role_ids = batch["role_ids"].to(device, non_blocking=True)
            arc_heads = batch["arc_heads"].to(device, non_blocking=True)
            link_type_ids = batch["link_type_ids"].to(device, non_blocking=True)

            optimizer.zero_grad(set_to_none=True)
            with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                role_logits, arc_logits, link_logits = model(
                    ngram_ids, box_feats, coords, mask, gold_heads=arc_heads
                )
                l_role = F.cross_entropy(
                    role_logits.view(-1, NUM_ROLES),
                    role_ids.view(-1),
                    weight=role_weights,
                    ignore_index=-100,
                    label_smoothing=0.03,
                )
                l_arc = F.cross_entropy(
                    arc_logits.view(-1, arc_logits.size(-1)),
                    arc_heads.view(-1),
                    ignore_index=-100,
                )
                link_targets = link_type_ids.clone()
                link_targets[arc_heads <= 0] = -100
                l_link = F.cross_entropy(
                    link_logits.view(-1, NUM_LINK_TYPES),
                    link_targets.view(-1),
                    ignore_index=-100,
                )
                loss = l_role + 1.2 * l_arc + 0.5 * l_link

            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            optimizer.step()
            scheduler.step()
            running_loss += float(loss.item())
            steps += 1

        val_metrics = evaluate_val(model, val_loader, device)
        elapsed = time.time() - t0
        rec = {
            "epoch": epoch,
            "train_loss": round(running_loss / max(steps, 1), 4),
            "lr": round(scheduler.get_last_lr()[0], 6),
            "elapsed_s": round(elapsed, 1),
            **{k: round(v, 4) for k, v in val_metrics.items()},
        }
        history.append(rec)
        print(json.dumps(rec), flush=True)

        if val_metrics["score"] > best_score:
            best_score = val_metrics["score"]
            torch.save(
                {
                    "model_state": model.state_dict(),
                    "config": {
                        "num_buckets": NUM_HASH_BUCKETS,
                        "num_box_features": NUM_BOX_FEATURES,
                        "num_roles": NUM_ROLES,
                        "num_link_types": NUM_LINK_TYPES,
                        "d_model": args.d_model,
                        "n_heads": args.n_heads,
                        "n_layers": args.n_layers,
                        "d_ff": args.d_ff,
                        "dropout": args.dropout,
                    },
                    "roles": list(ROLES),
                    "epoch": epoch,
                    "val_metrics": val_metrics,
                    "n_params": n_params,
                },
                args.out_dir / "best.pt",
            )
            print(f"  -> saved best checkpoint (score={best_score:.4f})", flush=True)

    # Reload best and fit temperature scaling strictly on synthetic val.
    ckpt = torch.load(args.out_dir / "best.pt", weights_only=False)
    model.load_state_dict(ckpt["model_state"])
    cal = fit_temperature_scaling(model, val_loader, device, min_auto_accept=args.min_auto_accept)
    (args.out_dir / "calibration.json").write_text(json.dumps(cal, indent=2), encoding="utf-8")
    (args.out_dir / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")
    print(f"Calibration saved: {cal}", flush=True)


if __name__ == "__main__":
    main()
