"""Evaluate Tier 2 (bert-mini) standalone or Tier 1 -> Tier 2 confidence-routed."""

from __future__ import annotations

import argparse
import json
import resource
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np
import torch
from transformers import AutoTokenizer

from decoding.box_decoder import decode_page_observations
from eval.metrics import compute_metrics
from features.box_features import (
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
)
from models.tier1_tagger import Tier1BoxTaggerLinker
from models.tier2_tagger import MAX_SUBWORDS_PER_BOX, Tier2BertMiniTaggerLinker


def _load_pages(pages_path: Path, split_filter: str | None = None) -> dict[str, list[dict[str, Any]]]:
    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with pages_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            if split_filter is not None and p.get("split") != split_filter:
                continue
            docs[p["doc_id"]].append(p)
    for d in docs:
        docs[d].sort(key=lambda x: int(x["page_number"]))
    return docs


def _load_gold(gold_path: Path, keep: set[str]) -> list[dict[str, Any]]:
    out = []
    with gold_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            g = json.loads(line)
            if g["doc_id"] in keep:
                out.append(g)
    return out


@torch.no_grad()
def run_eval(
    tier2: Tier2BertMiniTaggerLinker,
    tokenizer: Any,
    docs: dict[str, list[dict[str, Any]]],
    *,
    device: torch.device,
    tier1: Tier1BoxTaggerLinker | None = None,
    tier1_cal: dict[str, float] | None = None,
    tier2_cal: dict[str, float] | None = None,
    route_threshold: float = 0.90,
) -> tuple[list[dict[str, Any]], dict[str, int]]:
    unit_lex = load_unit_lexicon()
    t1c = tier1_cal or {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
    t2c = tier2_cal or {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
    preds = []
    routing = {"tier1_pages": 0, "tier2_pages": 0}

    for doc_id in sorted(docs):
        pages = docs[doc_id]
        rep_idx = build_doc_repeat_index(pages)
        t0 = time.perf_counter()
        doc_obs = []
        prev_sec = None
        for p in pages:
            boxes = p.get("boxes") or []
            if not boxes:
                continue
            feat = extract_page_features(p, repeat_index=rep_idx, page_count=len(pages), unit_lexicon=unit_lex)
            n = feat["coords"].shape[0]
            bf_t = torch.from_numpy(feat["box_feats"]).unsqueeze(0).to(device)
            co_t = torch.from_numpy(feat["coords"]).unsqueeze(0).to(device)
            mk_t = torch.ones((1, n), dtype=torch.bool, device=device)

            ordered_boxes = [boxes[int(i)] for i in feat["visual_order"]]
            ordered_page = {**p, "boxes": ordered_boxes}
            use_tier2 = True
            t1_obs = None
            t1_sec = prev_sec
            if tier1 is not None:
                ng_t = torch.from_numpy(feat["ngram_ids"]).unsqueeze(0).to(device)
                rl1, al1, ll1 = tier1(ng_t, bf_t, co_t, mk_t)
                t1_obs, t1_sec, p_conf = decode_page_observations(
                    ordered_page,
                    rl1[0].cpu().float().numpy(),
                    al1[0].cpu().float().numpy(),
                    ll1[0].cpu().float().numpy(),
                    role_temperature=float(t1c["role_temperature"]),
                    arc_temperature=float(t1c["arc_temperature"]),
                    auto_accept_threshold=float(t1c["auto_accept_threshold"]),
                    prev_section=prev_sec,
                    repeat_fracs=feat["box_feats"][:, 28],
                    page_count=len(pages),
                )
                if p_conf >= route_threshold:
                    use_tier2 = False
                    routing["tier1_pages"] += 1
                    doc_obs.extend(t1_obs)
                    prev_sec = t1_sec

            if use_tier2:
                routing["tier2_pages"] += 1
                enc = tokenizer(
                    [str(b.get("text", "")).strip() for b in ordered_boxes],
                    padding="max_length",
                    truncation=True,
                    max_length=MAX_SUBWORDS_PER_BOX,
                    return_tensors="pt",
                )
                ids_t = enc["input_ids"].unsqueeze(0).to(device)
                am_t = enc["attention_mask"].unsqueeze(0).to(device)
                rl2, al2, ll2 = tier2(ids_t, am_t, bf_t, co_t, mk_t)
                t2_obs, prev_sec, _ = decode_page_observations(
                    ordered_page,
                    rl2[0].cpu().float().numpy(),
                    al2[0].cpu().float().numpy(),
                    ll2[0].cpu().float().numpy(),
                    role_temperature=float(t2c["role_temperature"]),
                    arc_temperature=float(t2c["arc_temperature"]),
                    auto_accept_threshold=float(t2c["auto_accept_threshold"]),
                    prev_section=prev_sec,
                    repeat_fracs=feat["box_feats"][:, 28],
                    page_count=len(pages),
                )
                doc_obs.extend(t2_obs)

        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        peak_rss_mb = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0
        preds.append(
            {
                "doc_id": doc_id,
                "country": pages[0].get("country", "UNK"),
                "lab_family": pages[0].get("lab_family", "unknown"),
                "split": pages[0].get("split", "unassigned"),
                "ok": True,
                "latency_ms": round(elapsed_ms, 3),
                "peak_rss_mb": round(peak_rss_mb, 2),
                "page_count": len(pages),
                "observations": doc_obs,
            }
        )
    return preds, routing


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier2-ckpt", type=Path, required=True)
    parser.add_argument("--tier2-tok", type=Path, required=True)
    parser.add_argument("--tier2-cal", type=Path, default=None)
    parser.add_argument("--tier1-ckpt", type=Path, default=None)
    parser.add_argument("--tier1-cal", type=Path, default=None)
    parser.add_argument("--route-threshold", type=float, default=0.90)
    parser.add_argument("--pages", type=Path, required=True)
    parser.add_argument("--gold", type=Path, required=True)
    parser.add_argument("--split", type=str, default=None)
    parser.add_argument("--max-docs", type=int, default=None)
    parser.add_argument("--name", type=str, default="tier2_eval")
    parser.add_argument("--out-dir", type=Path, default=Path("data/eval_runs"))
    parser.add_argument("--device", type=str, default="cpu")
    args = parser.parse_args()

    device = torch.device(args.device if (args.device == "cpu" or torch.cuda.is_available()) else "cpu")
    ck2 = torch.load(args.tier2_ckpt, map_location=device, weights_only=False)
    tier2 = Tier2BertMiniTaggerLinker(**ck2["config"], from_pretrained=False).to(device)
    tier2.load_state_dict(ck2["model_state"])
    tier2.eval()
    tok = AutoTokenizer.from_pretrained(args.tier2_tok)
    t2_cal = json.loads(args.tier2_cal.read_text(encoding="utf-8")) if (args.tier2_cal and args.tier2_cal.exists()) else None

    tier1 = None
    t1_cal = None
    if args.tier1_ckpt and args.tier1_ckpt.exists():
        ck1 = torch.load(args.tier1_ckpt, map_location=device, weights_only=False)
        tier1 = Tier1BoxTaggerLinker(**ck1["config"]).to(device)
        tier1.load_state_dict(ck1["model_state"])
        tier1.eval()
        if args.tier1_cal and args.tier1_cal.exists():
            t1_cal = json.loads(args.tier1_cal.read_text(encoding="utf-8"))

    docs = _load_pages(args.pages, args.split)
    if args.max_docs:
        keep = set(sorted(docs.keys())[: args.max_docs])
        docs = {k: v for k, v in docs.items() if k in keep}
    gold = _load_gold(args.gold, set(docs.keys()))

    preds, routing = run_eval(
        tier2,
        tok,
        docs,
        device=device,
        tier1=tier1,
        tier1_cal=t1_cal,
        tier2_cal=t2_cal,
        route_threshold=args.route_threshold,
    )
    metrics = compute_metrics(gold, preds)
    metrics["routing"] = routing

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_dir = args.out_dir / f"{stamp}_{args.name}"
    run_dir.mkdir(parents=True, exist_ok=True)
    with (run_dir / "predictions.jsonl").open("w", encoding="utf-8") as fh:
        for pr in preds:
            fh.write(json.dumps(pr) + "\n")
    (run_dir / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    print(f"Saved eval to {run_dir} routing={routing}")
    print(json.dumps(metrics["overall"], indent=2))
    print("By lab:", json.dumps({k: {kk: v[kk] for kk in ("gold_rows", "pred_rows", "row_f1_exact", "label_precision", "label_recall", "neg_page_false_positives")} for k, v in metrics["by_lab_family"].items()}, indent=2))


if __name__ == "__main__":
    main()
