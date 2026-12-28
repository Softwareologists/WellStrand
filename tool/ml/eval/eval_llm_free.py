"""End-to-end CPU evaluation of exported int8 ONNX stack + failure breakdown."""

from __future__ import annotations

import argparse
import json
import resource
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import lightgbm as lgb
import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

from decoding.box_decoder import decode_page_observations
from eval.metrics import (
    _labels_match,
    _norm_unit,
    _ranges_match,
    _values_match,
    compute_metrics,
)
from features.box_features import (
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
    normalize_unit_token,
)
from loinc_model.index import LoincInt8Index, format_query_text, normalize_clinical_query
from loinc_model.ranker import build_candidate_feature_matrix


class OnnxTier1Runner:
    def __init__(self, onnx_path: Path, cal_path: Path | None = None) -> None:
        self.sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
        self.cal = {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
        if cal_path is not None and cal_path.exists():
            self.cal.update(json.loads(cal_path.read_text(encoding="utf-8")))

    def run_page(self, feat: dict[str, np.ndarray]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        n = feat["coords"].shape[0]
        r, a, l = self.sess.run(
            None,
            {
                "ngram_ids": feat["ngram_ids"][None, ...],
                "box_feats": feat["box_feats"][None, ...],
                "coords": feat["coords"][None, ...],
                "mask": np.ones((1, n), dtype=bool),
            },
        )
        return r[0], a[0], l[0]


class OnnxTier2Runner:
    def __init__(self, onnx_path: Path, tokenizer_path: Path, cal_path: Path | None = None, max_subwords: int = 12) -> None:
        self.sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
        self.tok = Tokenizer.from_file(str(tokenizer_path))
        self.tok.enable_truncation(max_length=max_subwords)
        self.tok.enable_padding(length=max_subwords, pad_id=0, pad_token="[PAD]")
        self.cal = {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
        if cal_path is not None and cal_path.exists():
            self.cal.update(json.loads(cal_path.read_text(encoding="utf-8")))

    def run_page(self, boxes: list[dict[str, Any]], feat: dict[str, np.ndarray]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        n = feat["coords"].shape[0]
        encs = self.tok.encode_batch([str(b.get("text", "")).strip() for b in boxes])
        ids = np.array([e.ids for e in encs], dtype=np.int64)[None, ...]
        am = np.array([e.attention_mask for e in encs], dtype=np.int64)[None, ...]
        r, a, l = self.sess.run(
            None,
            {
                "box_input_ids": ids,
                "box_attn_mask": am,
                "box_feats": feat["box_feats"][None, ...],
                "coords": feat["coords"][None, ...],
                "mask": np.ones((1, n), dtype=bool),
            },
        )
        return r[0], a[0], l[0]


class OnnxLoincMatcher:
    def __init__(self, export_dir: Path) -> None:
        self.sess = ort.InferenceSession(str(export_dir / "loinc_encoder_int8.onnx"), providers=["CPUExecutionProvider"])
        self.tok = Tokenizer.from_file(str(export_dir / "loinc_tokenizer.json"))
        self.tok.enable_truncation(max_length=64)
        self.tok.enable_padding(pad_id=0, pad_token="[PAD]")
        self.index = LoincInt8Index(export_dir)
        ranker_path = export_dir / "loinc_ranker.txt"
        self.ranker = lgb.Booster(model_file=str(ranker_path)) if ranker_path.exists() else None
        alias_path = export_dir / "loinc_aliases.json"
        self.alias_map: dict[str, list[str]] = json.loads(alias_path.read_text(encoding="utf-8")) if alias_path.exists() else {}

    def _alias_matches(self, query: str) -> list[int]:
        if not self.alias_map:
            return []
        hits: list[int] = []
        for raw_key in (query.strip().lower(), normalize_clinical_query(query)):
            key = " ".join(raw_key.replace(",", " ").replace(";", " ").split())
            for code in self.alias_map.get(key, ()):
                idx = self.index.code_to_idx.get(code)
                if idx is not None and idx not in hits:
                    hits.append(idx)
        return hits

    def _alias_consistent(self, idx: int, specimen: str, obs_unit: str | None) -> bool:
        rec = self.index.records[idx]
        cand_spec = rec.get("sp", "unknown")
        if specimen != "unknown" and cand_spec != "unknown" and cand_spec != specimen:
            return False
        obs_u = normalize_unit_token(obs_unit) if obs_unit else ""
        if obs_u:
            cand_units = [normalize_unit_token(u) for u in (rec.get("u") or ()) if u]
            cand_text_low = f"{rec.get('sn', '')} {rec.get('ln', '')}".lower()
            cand_is_pct = (
                "%" in cand_units
                or "[fraction]" in cand_text_low
                or "[number fraction]" in cand_text_low
                or " % " in f" {cand_text_low} "
            )
            obs_is_pct = obs_u == "%"
            if (cand_units or cand_is_pct) and obs_is_pct != cand_is_pct:
                return False
        return True

    def match_batch(self, obs_list: list[dict[str, Any]]) -> list[list[str]]:
        if not obs_list:
            return []
        q_texts = [
            format_query_text(o["name"], o.get("unit"), o.get("section"))
            for o in obs_list
        ]
        encs = self.tok.encode_batch(q_texts)
        ids = np.array([e.ids for e in encs], dtype=np.int64)
        mask = np.array([e.attention_mask for e in encs], dtype=np.int64)
        q_vecs = self.sess.run(None, {"input_ids": ids, "attention_mask": mask})[0]
        top_idx_mat, top_sim_mat = self.index.search_batch(q_vecs, top_k=30)

        out: list[list[str]] = []
        for i, o in enumerate(obs_list):
            cand_sims: dict[int, float] = {}
            cand_list: list[int] = []
            for idx, sim in zip(top_idx_mat[i].tolist(), top_sim_mat[i].tolist()):
                if idx not in cand_sims:
                    cand_sims[idx] = float(sim)
                    cand_list.append(idx)
            for idx in self.index.lexical_candidates(o["name"], max_candidates=10):
                if idx not in cand_sims:
                    cand_sims[idx] = float(self.index.vectors_f32[idx] @ q_vecs[i])
                    cand_list.append(idx)

            alias_idxs = self._alias_matches(o["name"])
            for idx in alias_idxs:
                if idx not in cand_sims:
                    cand_sims[idx] = float(self.index.vectors_f32[idx] @ q_vecs[i])
                    cand_list.append(idx)

            if self.ranker is not None and cand_list:
                is_status = o.get("value") is None and bool(o.get("text_value"))
                mat = build_candidate_feature_matrix(
                    o["name"],
                    o.get("unit"),
                    o.get("section"),
                    o.get("specimen", "unknown"),
                    is_status,
                    cand_list,
                    cand_sims,
                    self.index.records,
                )
                scores = self.ranker.predict(mat)
                order = np.argsort(-scores)
                ranked_idxs = [cand_list[k] for k in order]
            else:
                ranked_idxs = list(cand_list)

            # Hybrid promotion: consistent exact normalized alias hits lead top-1,
            # followed by the remaining LambdaRank-ordered candidates.
            promoted = [
                idx
                for idx in alias_idxs
                if self._alias_consistent(idx, o.get("specimen", "unknown"), o.get("unit"))
            ]
            merged: list[int] = []
            for idx in promoted + ranked_idxs:
                if idx not in merged:
                    merged.append(idx)
                if len(merged) >= 3:
                    break
            out.append([self.index.records[idx]["c"] for idx in merged])
        return out


def analyze_failures(
    gold_reports: list[dict[str, Any]],
    pred_records: list[dict[str, Any]],
) -> dict[str, Any]:
    preds_by_id = {p["doc_id"]: p for p in pred_records}
    buckets: Counter[str] = Counter()
    examples: dict[str, list[dict[str, Any]]] = defaultdict(list)

    for g in gold_reports:
        doc_id = g["doc_id"]
        gold_obs = list(g.get("observations") or [])
        pred_obs = list(preds_by_id.get(doc_id, {}).get("observations") or [])
        neg_pages = set(g.get("negative_pages") or [])

        matched_pred: set[int] = set()
        for go in gold_obs:
            m_idx = -1
            for i, po in enumerate(pred_obs):
                if i not in matched_pred and _labels_match(go["name"], po["name"]):
                    m_idx = i
                    break
            if m_idx < 0:
                buckets["missed_row_data_or_feature_gap"] += 1
                if len(examples["missed_row_data_or_feature_gap"]) < 15:
                    examples["missed_row_data_or_feature_gap"].append(
                        {"doc_id": doc_id, "page": go.get("source_page"), "name": go["name"], "val": go.get("value"), "text": go.get("text_value")}
                    )
                continue
            matched_pred.add(m_idx)
            po = pred_obs[m_idx]
            if not _values_match(go, po):
                buckets["wrong_value_parser_or_link_gap"] += 1
                if len(examples["wrong_value_parser_or_link_gap"]) < 10:
                    examples["wrong_value_parser_or_link_gap"].append(
                        {"doc_id": doc_id, "name": go["name"], "gold": go.get("value") or go.get("text_value"), "pred": po.get("value") or po.get("text_value")}
                    )
            if go.get("unit") and _norm_unit(go.get("unit")) != _norm_unit(po.get("unit")):
                buckets["wrong_unit_link_gap"] += 1
                if len(examples["wrong_unit_link_gap"]) < 10:
                    examples["wrong_unit_link_gap"].append(
                        {"doc_id": doc_id, "name": go["name"], "gold": go.get("unit"), "pred": po.get("unit")}
                    )
            if not _ranges_match(go, po):
                buckets[f"wrong_range_{go.get('ref_style', 'unknown')}"] += 1
                if len(examples[f"wrong_range_{go.get('ref_style', 'unknown')}"]) < 10:
                    examples[f"wrong_range_{go.get('ref_style', 'unknown')}"].append(
                        {"doc_id": doc_id, "name": go["name"], "gold": go.get("raw_ref"), "pred": po.get("raw_ref")}
                    )
            if go.get("loinc_code"):
                top3 = po.get("loinc_top3") or []
                if go["loinc_code"] not in top3[:3]:
                    buckets["loinc_miss_top3"] += 1
                    if len(examples["loinc_miss_top3"]) < 15:
                        examples["loinc_miss_top3"].append(
                            {"doc_id": doc_id, "name": go["name"], "unit": go.get("unit"), "gold": go["loinc_code"], "pred_top3": top3[:3]}
                        )

        for i, po in enumerate(pred_obs):
            if i not in matched_pred:
                b = "fp_on_negative_page" if po.get("source_page") in neg_pages else "fp_extra_row_data_or_feature_gap"
                buckets[b] += 1
                if len(examples[b]) < 15:
                    examples[b].append(
                        {"doc_id": doc_id, "page": po.get("source_page"), "name": po["name"], "val": po.get("value"), "text": po.get("text_value"), "conf": po.get("confidence")}
                    )

    return {"counts": dict(buckets), "examples": dict(examples)}


def _render_md(name: str, report: dict[str, Any], manifest: dict[str, Any] | None = None) -> str:
    ov = report["overall"]
    lines = [
        f"# WellStrand LLM-Free Eval: {name}",
        "",
        "| Metric | Value | Baseline |",
        "|---|---|---|",
        f"| Reports | {ov['reports']} | 3 |",
        f"| Gold / Pred rows | {ov['gold_rows']} / {ov['pred_rows']} | 156 / 239 |",
        f"| Row F1 (exact) | {ov['row_f1_exact']:.4f} | 0.6228 |",
        f"| Label precision / recall | {ov['label_precision']:.4f} / {ov['label_recall']:.4f} | 0.6402 / 0.9808 |",
        f"| Value acc (matched) | {ov['value_accuracy_on_matched']:.4f} | 0.9739 |",
        f"| Unit acc (matched) | {ov['unit_accuracy_on_matched']:.4f} | 0.8872 |",
        f"| Range attachment acc | {ov['range_attachment_accuracy']:.4f} | 0.8954 |",
        f"| Multi-line range acc | {ov['range_attachment_by_style'].get('multi_line', 'n/a')} | 0.4118 |",
        f"| Header/footer/meta FP rate | {ov['header_footer_meta_fp_rate']:.4f} | 0.0000 |",
        f"| LOINC top-1 / top-3 | {ov['loinc_top1_accuracy']} / {ov['loinc_top3_accuracy']} | 0.5463 / 0.6111 |",
        f"| Auto-accept rate / precision | {ov['auto_accept_rate']:.4f} / {ov['auto_accept_precision']:.4f} | 0.7531 / 0.5944 |",
        f"| Latency p50 / p95 (ms) | {ov['latency_p50_ms']:.2f} / {ov['latency_p95_ms']:.2f} | 39.60 / 128.79 |",
        f"| Peak RSS (MB) | {ov['peak_rss_mb']:.2f} | 328.50 |",
    ]
    if manifest:
        lines.extend(["", f"**Bundle size**: {manifest['total_mb']:.2f} MB (budget: {manifest['budget_mb']:.1f} MB)"])
    lines.extend(["", "## By Lab Family", "", "| Lab | Gold / Pred | Row F1 | Label P/R | Auto-accept Prec | LOINC top-1/top-3 |", "|---|---|---|---|---|---|"])
    for lab, m in report["by_lab_family"].items():
        lines.append(
            f"| {lab} | {m['gold_rows']} / {m['pred_rows']} | {m['row_f1_exact']:.4f} | "
            f"{m['label_precision']:.4f} / {m['label_recall']:.4f} | {m['auto_accept_precision']:.4f} | "
            f"{m['loinc_top1_accuracy']} / {m['loinc_top3_accuracy']} |"
        )
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export-dir", type=Path, default=Path("checkpoints/exported"))
    parser.add_argument("--pages", type=Path, required=True)
    parser.add_argument("--gold", type=Path, required=True)
    parser.add_argument("--split", type=str, default=None)
    parser.add_argument("--max-docs", type=int, default=None)
    parser.add_argument("--name", type=str, default="llm_free_v1")
    parser.add_argument("--out-dir", type=Path, default=Path("data/eval_runs"))
    parser.add_argument("--mode", choices=["tier1", "tier2", "routed"], default="tier1")
    parser.add_argument("--route-threshold", type=float, default=0.92)
    args = parser.parse_args()

    t1_path = args.export_dir / "tier1_tagger_int8.onnx"
    t2_path = args.export_dir / "tier2_tagger_int8.onnx"
    t_runner = OnnxTier1Runner(t1_path, args.export_dir / "tier1_calibration.json") if t1_path.exists() else None
    t2_runner = (
        OnnxTier2Runner(t2_path, args.export_dir / "tier2_tokenizer.json", args.export_dir / "tier2_calibration.json")
        if (args.mode in ("tier2", "routed") and t2_path.exists())
        else None
    )
    loinc_matcher = OnnxLoincMatcher(args.export_dir)
    unit_lex = load_unit_lexicon()

    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with args.pages.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            if args.split is not None and p.get("split") != args.split:
                continue
            docs[p["doc_id"]].append(p)
    doc_ids = sorted(docs.keys())
    if args.max_docs is not None:
        doc_ids = doc_ids[: args.max_docs]
    keep = set(doc_ids)

    gold_reports = []
    with args.gold.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            g = json.loads(line)
            if g["doc_id"] in keep:
                gold_reports.append(g)

    preds: list[dict[str, Any]] = []
    routing_counts = {"tier1_pages": 0, "tier2_pages": 0}
    for doc_id in doc_ids:
        pages = sorted(docs[doc_id], key=lambda x: int(x["page_number"]))
        rep_idx = build_doc_repeat_index(pages)
        t0 = time.perf_counter()
        doc_obs: list[dict[str, Any]] = []
        prev_sec: str | None = None
        for p in pages:
            feat = extract_page_features(
                p,
                repeat_index=rep_idx,
                page_count=len(pages),
                unit_lexicon=unit_lex,
                include_labels=False,
            )
            if feat["coords"].shape[0] == 0:
                continue
            ordered_boxes = [p["boxes"][int(i)] for i in feat["visual_order"]]
            ordered_page = {**p, "boxes": ordered_boxes}
            use_t2 = (args.mode == "tier2" and t2_runner is not None)
            if not use_t2 and t_runner is not None:
                r_log, a_log, l_log = t_runner.run_page(feat)
                obs, t1_sec, p_conf = decode_page_observations(
                    ordered_page,
                    r_log,
                    a_log,
                    l_log,
                    role_temperature=float(t_runner.cal["role_temperature"]),
                    arc_temperature=float(t_runner.cal["arc_temperature"]),
                    auto_accept_threshold=float(t_runner.cal["auto_accept_threshold"]),
                    prev_section=prev_sec,
                    repeat_fracs=feat["box_feats"][:, 28],
                    page_count=len(pages),
                )
                if args.mode == "routed" and t2_runner is not None and p_conf < args.route_threshold:
                    use_t2 = True
                else:
                    routing_counts["tier1_pages"] += 1
                    prev_sec = t1_sec
                    doc_obs.extend(obs)
            if use_t2 and t2_runner is not None:
                r2, a2, l2 = t2_runner.run_page(ordered_boxes, feat)
                obs2, prev_sec, _ = decode_page_observations(
                    ordered_page,
                    r2,
                    a2,
                    l2,
                    role_temperature=float(t2_runner.cal["role_temperature"]),
                    arc_temperature=float(t2_runner.cal["arc_temperature"]),
                    auto_accept_threshold=float(t2_runner.cal["auto_accept_threshold"]),
                    prev_section=prev_sec,
                    repeat_fracs=feat["box_feats"][:, 28],
                    page_count=len(pages),
                )
                routing_counts["tier2_pages"] += 1
                doc_obs.extend(obs2)

        top3_list = loinc_matcher.match_batch(doc_obs)
        for o, top3 in zip(doc_obs, top3_list):
            o["loinc_top3"] = top3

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

    aa_thresh = float((t2_runner.cal if args.mode == "tier2" and t2_runner else t_runner.cal)["auto_accept_threshold"])
    metrics = compute_metrics(gold_reports, preds, auto_accept_confidence=aa_thresh)
    metrics["routing"] = routing_counts
    failures = analyze_failures(gold_reports, preds)
    manifest_p = args.export_dir / "manifest.json"
    manifest = json.loads(manifest_p.read_text(encoding="utf-8")) if manifest_p.exists() else None

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_dir = args.out_dir / f"{stamp}_{args.name}"
    run_dir.mkdir(parents=True, exist_ok=True)
    with (run_dir / "predictions.jsonl").open("w", encoding="utf-8") as fh:
        for pr in preds:
            fh.write(json.dumps(pr) + "\n")
    (run_dir / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    (run_dir / "failures.json").write_text(json.dumps(failures, indent=2), encoding="utf-8")
    (run_dir / "report.md").write_text(_render_md(args.name, metrics, manifest), encoding="utf-8")
    print(f"Saved end-to-end eval to {run_dir}")
    print(json.dumps(metrics["overall"], indent=2))
    print("Failure buckets:", json.dumps(failures["counts"], indent=2))


if __name__ == "__main__":
    main()
