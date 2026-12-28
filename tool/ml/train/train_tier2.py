"""Train Tier 2 bert-mini (MIT) box tagger + biaffine linker on synthetic PDFium pages.

Trains strictly on split == "train" and validates/calibrates on split == "val".
"""

from __future__ import annotations

import argparse
import json
import math
import random
import time
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset
from transformers import AutoTokenizer

from features.box_features import (
    NUM_BOX_FEATURES,
    NUM_LINK_TYPES,
    NUM_ROLES,
    ROLES,
    ROLE_TO_ID,
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
)
from models.tier2_tagger import (
    MAX_SUBWORDS_PER_BOX,
    TIER2_BASE_MODEL,
    Tier2BertMiniTaggerLinker,
    count_tier2_params,
)


def _set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.cuda.manual_seed_all(seed)


def _tokenize_boxes(texts: list[str], tokenizer: Any, max_len: int = MAX_SUBWORDS_PER_BOX) -> tuple[np.ndarray, np.ndarray]:
    if not texts:
        return np.zeros((0, max_len), dtype=np.int32), np.zeros((0, max_len), dtype=np.uint8)
    enc = tokenizer(
        texts,
        padding="max_length",
        truncation=True,
        max_length=max_len,
        return_attention_mask=True,
    )
    ids = np.array(enc["input_ids"], dtype=np.int32)
    mask = np.array(enc["attention_mask"], dtype=np.uint8)
    return ids, mask


def load_or_build_tier2_cache(
    pages_path: Path,
    tokenizer: Any,
    cache_path: Path,
    *,
    max_train_pages: int | None = None,
    max_val_pages: int | None = None,
) -> tuple[list[dict[str, np.ndarray]], list[dict[str, np.ndarray]]]:
    if cache_path.exists():
        t0 = time.time()
        data = torch.load(cache_path, weights_only=False)
        tr = data["train"][:max_train_pages] if max_train_pages else data["train"]
        va = data["val"][:max_val_pages] if max_val_pages else data["val"]
        print(f"Loaded Tier 2 cache from {cache_path}: train={len(tr)}, val={len(va)} ({time.time() - t0:.1f}s)", flush=True)
        return tr, va

    t0 = time.time()
    unit_lex = load_unit_lexicon()
    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with pages_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            if p.get("split") not in ("train", "val"):
                continue
            docs[p["doc_id"]].append(p)

    # Use fast batch tokenization across documents.
    train_items: list[dict[str, np.ndarray]] = []
    val_items: list[dict[str, np.ndarray]] = []
    doc_ids = sorted(docs.keys())
    for idx, doc_id in enumerate(doc_ids):
        pages = sorted(docs[doc_id], key=lambda x: int(x["page_number"]))
        rep_idx = build_doc_repeat_index(pages)
        pcount = len(pages)
        for p in pages:
            boxes = p.get("boxes") or []
            if not boxes:
                continue
            feat = extract_page_features(
                p,
                repeat_index=rep_idx,
                page_count=pcount,
                unit_lexicon=unit_lex,
                include_labels=True,
            )
            ids, amask = _tokenize_boxes([str(b.get("text", "")).strip() for b in boxes], tokenizer)
            item = {
                "box_input_ids": ids,
                "box_attn_mask": amask,
                "box_feats": feat["box_feats"],
                "coords": feat["coords"],
                "role_ids": feat["role_ids"],
                "arc_heads": feat["arc_heads"],
                "link_type_ids": feat["link_type_ids"],
            }
            if p["split"] == "train":
                train_items.append(item)
            else:
                val_items.append(item)
        if (idx + 1) % 2000 == 0:
            print(f"  tokenized {idx + 1}/{len(doc_ids)} docs ({time.time() - t0:.1f}s)", flush=True)

    cache_path.parent.mkdir(parents=True, exist_ok=True)
    torch.save({"train": train_items, "val": val_items}, cache_path)
    print(f"Saved Tier 2 cache: train={len(train_items)}, val={len(val_items)} ({time.time() - t0:.1f}s)", flush=True)
    tr = train_items[:max_train_pages] if max_train_pages else train_items
    va = val_items[:max_val_pages] if max_val_pages else val_items
    return tr, va


class Tier2Dataset(Dataset):
    def __init__(self, items: list[dict[str, np.ndarray]], *, augment: bool = False) -> None:
        self.items = items
        self.augment = augment

    def __len__(self) -> int:
        return len(self.items)

    def __getitem__(self, idx: int) -> dict[str, np.ndarray]:
        item = self.items[idx]
        if not self.augment:
            return item
        box_feats = item["box_feats"].copy()
        coords = item["coords"].copy()
        n = coords.shape[0]
        shift_x = float(np.random.uniform(-0.08, 0.08))
        shift_y = float(np.random.uniform(-0.12, 0.12))
        scale_xy = float(np.random.uniform(0.85, 1.15))
        jitter = np.random.uniform(-0.006, 0.006, size=(n, 2)).astype(np.float32)

        l_c = np.clip((box_feats[:, 0] - 0.5) * scale_xy + 0.5 + shift_x + jitter[:, 0], 0.0, 1.0)
        t_c = np.clip((box_feats[:, 1] - 0.5) * scale_xy + 0.5 + shift_y + jitter[:, 1], 0.0, 1.0)
        r_c = np.clip((box_feats[:, 2] - 0.5) * scale_xy + 0.5 + shift_x + jitter[:, 0], 0.0, 1.0)
        b_c = np.clip((box_feats[:, 3] - 0.5) * scale_xy + 0.5 + shift_y + jitter[:, 1], 0.0, 1.0)
        bw_c = np.maximum(r_c - l_c, 1e-4)
        bh_c = np.maximum(b_c - t_c, 1e-4)
        cx_c = 0.5 * (l_c + r_c)
        cy_c = 0.5 * (t_c + b_c)

        box_feats[:, 0:4] = np.stack([l_c, t_c, r_c, b_c], axis=-1)
        box_feats[:, 4:8] = np.stack([cx_c, cy_c, bw_c, bh_c], axis=-1)
        coords[:, 0:4] = box_feats[:, 4:8]
        box_feats[:, 11] = (cy_c < 0.12).astype(np.float32)
        box_feats[:, 13] = (cy_c > 0.88).astype(np.float32)
        box_feats[:, 12] = ((cy_c >= 0.12) & (cy_c <= 0.88)).astype(np.float32)

        if random.random() < 0.30:
            box_feats[:, 38] = 1.0
            box_feats[:, 39] = 0.0

        return {
            "box_input_ids": item["box_input_ids"],
            "box_attn_mask": item["box_attn_mask"],
            "box_feats": box_feats,
            "coords": coords,
            "role_ids": item["role_ids"],
            "arc_heads": item["arc_heads"],
            "link_type_ids": item["link_type_ids"],
        }


def collate_tier2(batch: list[dict[str, np.ndarray]]) -> dict[str, torch.Tensor]:
    max_n = max(x["coords"].shape[0] for x in batch)
    bsz = len(batch)
    sublen = batch[0]["box_input_ids"].shape[1]
    f_dim = batch[0]["box_feats"].shape[1]

    ids = np.zeros((bsz, max_n, sublen), dtype=np.int64)
    amask = np.zeros((bsz, max_n, sublen), dtype=np.int64)
    box_feats = np.zeros((bsz, max_n, f_dim), dtype=np.float32)
    coords = np.zeros((bsz, max_n, 4), dtype=np.float32)
    mask = np.zeros((bsz, max_n), dtype=bool)
    role_ids = np.full((bsz, max_n), -100, dtype=np.int64)
    arc_heads = np.full((bsz, max_n), -100, dtype=np.int64)
    link_type_ids = np.full((bsz, max_n), -100, dtype=np.int64)

    for i, item in enumerate(batch):
        n = item["coords"].shape[0]
        ids[i, :n] = item["box_input_ids"]
        amask[i, :n] = item["box_attn_mask"]
        box_feats[i, :n] = item["box_feats"]
        coords[i, :n] = item["coords"]
        mask[i, :n] = True
        role_ids[i, :n] = item["role_ids"]
        arc_heads[i, :n] = item["arc_heads"]
        link_type_ids[i, :n] = item["link_type_ids"]

    return {
        "box_input_ids": torch.from_numpy(ids),
        "box_attn_mask": torch.from_numpy(amask),
        "box_feats": torch.from_numpy(box_feats),
        "coords": torch.from_numpy(coords),
        "mask": torch.from_numpy(mask),
        "role_ids": torch.from_numpy(role_ids),
        "arc_heads": torch.from_numpy(arc_heads),
        "link_type_ids": torch.from_numpy(link_type_ids),
    }


@torch.no_grad()
def evaluate_val(model: Tier2BertMiniTaggerLinker, loader: DataLoader, device: torch.device) -> dict[str, float]:
    model.eval()
    role_ok = role_tot = arc_ok = arc_tot = nr_tp = nr_pred = nr_gold = 0
    for batch in loader:
        ids = batch["box_input_ids"].to(device, non_blocking=True)
        amask = batch["box_attn_mask"].to(device, non_blocking=True)
        bf = batch["box_feats"].to(device, non_blocking=True)
        co = batch["coords"].to(device, non_blocking=True)
        mk = batch["mask"].to(device, non_blocking=True)
        r_y = batch["role_ids"].to(device, non_blocking=True)
        a_y = batch["arc_heads"].to(device, non_blocking=True)
        with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
            rl, al, _ = model(ids, amask, bf, co, mk, gold_heads=None)
        vr = r_y >= 0
        role_ok += int((rl.argmax(-1)[vr] == r_y[vr]).sum().item())
        role_tot += int(vr.sum().item())
        va = a_y >= 0
        pa = al.argmax(-1)
        arc_ok += int((pa[va] == a_y[va]).sum().item())
        arc_tot += int(va.sum().item())
        gnr = va & (a_y > 0)
        pnr = va & (pa > 0)
        nr_tp += int((gnr & (pa == a_y)).sum().item())
        nr_pred += int(pnr.sum().item())
        nr_gold += int(gnr.sum().item())
    p = nr_tp / max(nr_pred, 1)
    r = nr_tp / max(nr_gold, 1)
    af1 = 2 * p * r / max(p + r, 1e-12)
    r_acc = role_ok / max(role_tot, 1)
    return {"role_acc": r_acc, "arc_acc": arc_ok / max(arc_tot, 1), "nonroot_arc_f1": af1, "score": 0.5 * r_acc + 0.5 * af1}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pages", type=Path, default=Path("data/synthetic/pages.jsonl"))
    parser.add_argument("--cache", type=Path, default=Path("data/scratch/tier2_bertmini_cache.pt"))
    parser.add_argument("--out-dir", type=Path, default=Path("checkpoints/tier2"))
    parser.add_argument("--model-name", type=str, default=TIER2_BASE_MODEL)
    parser.add_argument("--tokenizer-name", type=str, default=None)
    parser.add_argument("--epochs", type=int, default=6)
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--grad-accum", type=int, default=2)
    parser.add_argument("--head-lr", type=float, default=3e-4)
    parser.add_argument("--bert-lr", type=float, default=5e-5)
    parser.add_argument("--dropout", type=float, default=0.20)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--max-train-pages", type=int, default=None)
    parser.add_argument("--max-val-pages", type=int, default=2000)
    args = parser.parse_args()

    _set_seed(args.seed)
    device = torch.device("cuda:0" if torch.cuda.is_available() else "cpu")
    if device.type == "cuda":
        torch.cuda.set_per_process_memory_fraction(0.85, 0)
    tokenizer = AutoTokenizer.from_pretrained(args.tokenizer_name or args.model_name)

    train_items, val_items = load_or_build_tier2_cache(
        args.pages,
        tokenizer,
        args.cache,
        max_train_pages=args.max_train_pages,
        max_val_pages=args.max_val_pages,
    )
    train_loader = DataLoader(
        Tier2Dataset(train_items, augment=True),
        batch_size=args.batch_size,
        shuffle=True,
        num_workers=4,
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_tier2,
    )
    val_loader = DataLoader(
        Tier2Dataset(val_items, augment=False),
        batch_size=args.batch_size,
        shuffle=False,
        num_workers=2,
        pin_memory=(device.type == "cuda"),
        collate_fn=collate_tier2,
    )

    model = Tier2BertMiniTaggerLinker(
        model_name=args.model_name,
        num_box_features=NUM_BOX_FEATURES,
        num_roles=NUM_ROLES,
        num_link_types=NUM_LINK_TYPES,
        dropout=args.dropout,
        freeze_bottom_layers=2,
        from_pretrained=True,
    ).to(device)
    tot_p, trn_p = count_tier2_params(model)
    print(f"Tier2 ({args.model_name}) total={tot_p:,}, trainable={trn_p:,}", flush=True)

    bert_params = [p for n, p in model.named_parameters() if p.requires_grad and n.startswith("bert.")]
    head_params = [p for n, p in model.named_parameters() if p.requires_grad and not n.startswith("bert.")]
    optimizer = torch.optim.AdamW(
        [
            {"params": bert_params, "lr": args.bert_lr, "weight_decay": 0.01},
            {"params": head_params, "lr": args.head_lr, "weight_decay": 0.05},
        ]
    )
    steps_per_epoch = math.ceil(len(train_loader) / args.grad_accum)
    total_steps = args.epochs * steps_per_epoch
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
    for epoch in range(1, args.epochs + 1):
        model.train()
        t0 = time.time()
        loss_sum = 0.0
        n_batches = 0
        optimizer.zero_grad(set_to_none=True)

        for bi, batch in enumerate(train_loader):
            ids = batch["box_input_ids"].to(device, non_blocking=True)
            amask = batch["box_attn_mask"].to(device, non_blocking=True)
            bf = batch["box_feats"].to(device, non_blocking=True)
            co = batch["coords"].to(device, non_blocking=True)
            mk = batch["mask"].to(device, non_blocking=True)
            r_y = batch["role_ids"].to(device, non_blocking=True)
            a_y = batch["arc_heads"].to(device, non_blocking=True)
            l_y = batch["link_type_ids"].to(device, non_blocking=True)

            with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                rl, al, ll = model(ids, amask, bf, co, mk, gold_heads=a_y)
                l_role = F.cross_entropy(rl.view(-1, NUM_ROLES), r_y.view(-1), ignore_index=-100, label_smoothing=0.03)
                l_arc = F.cross_entropy(al.view(-1, al.size(-1)), a_y.view(-1), ignore_index=-100)
                lt = l_y.clone()
                lt[a_y <= 0] = -100
                l_link = F.cross_entropy(ll.view(-1, NUM_LINK_TYPES), lt.view(-1), ignore_index=-100)
                loss = (l_role + 1.2 * l_arc + 0.5 * l_link) / args.grad_accum

            loss.backward()
            loss_sum += float(loss.item() * args.grad_accum)
            n_batches += 1
            if (bi + 1) % args.grad_accum == 0 or (bi + 1) == len(train_loader):
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                optimizer.step()
                scheduler.step()
                optimizer.zero_grad(set_to_none=True)

        vm = evaluate_val(model, val_loader, device)
        rec = {
            "epoch": epoch,
            "train_loss": round(loss_sum / max(n_batches, 1), 4),
            "elapsed_s": round(time.time() - t0, 1),
            **{k: round(v, 4) for k, v in vm.items()},
        }
        history.append(rec)
        print(json.dumps(rec), flush=True)
        if vm["score"] > best_score:
            best_score = vm["score"]
            torch.save(
                {
                    "model_state": model.state_dict(),
                    "config": {
                        "model_name": args.model_name,
                        "num_box_features": NUM_BOX_FEATURES,
                        "num_roles": NUM_ROLES,
                        "num_link_types": NUM_LINK_TYPES,
                        "dropout": args.dropout,
                    },
                    "roles": list(ROLES),
                    "epoch": epoch,
                    "val_metrics": vm,
                    "total_params": tot_p,
                },
                args.out_dir / "best.pt",
            )
            print(f"  -> saved best Tier 2 checkpoint (score={best_score:.4f})", flush=True)

    (args.out_dir / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")
    cal = {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
    (args.out_dir / "calibration.json").write_text(json.dumps(cal, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
