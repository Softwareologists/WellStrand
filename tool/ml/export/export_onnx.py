"""Export Tier 1 (+ optional Tier 2) and LOINC embedder to int8 ONNX with parity check."""

from __future__ import annotations

import argparse
import json
import shutil
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import onnxruntime as ort
import torch
from onnxruntime.quantization import QuantType, quantize_dynamic
from transformers import AutoTokenizer

from features.box_features import MAX_NGRAMS_PER_BOX, NUM_BOX_FEATURES
from loinc_model.encoder import LoincBiEncoder
from loinc_model.index import normalize_clinical_query
from loinc_pairs.builder import CLINICAL_ENGLISH_ALIASES
from models.tier1_tagger import Tier1BoxTaggerLinker
from models.tier2_tagger import MAX_SUBWORDS_PER_BOX, Tier2BertMiniTaggerLinker
from synth.content_sources import load_metric_catalog


class _Tier1ExportWrapper(torch.nn.Module):
    def __init__(self, model: Tier1BoxTaggerLinker) -> None:
        super().__init__()
        self.model = model

    def forward(
        self,
        ngram_ids: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
    ) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        return self.model(ngram_ids, box_feats, coords, mask, gold_heads=None)


def export_tier1(ckpt_path: Path, out_dir: Path, cal_path: Path | None = None) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt = torch.load(ckpt_path, map_location="cpu", weights_only=False)
    model = Tier1BoxTaggerLinker(**ckpt["config"])
    model.load_state_dict(ckpt["model_state"])
    model.eval()
    wrapped = _Tier1ExportWrapper(model)

    dummy_ng = torch.randint(0, 1000, (1, 16, MAX_NGRAMS_PER_BOX), dtype=torch.int64)
    dummy_bf = torch.randn(1, 16, NUM_BOX_FEATURES, dtype=torch.float32)
    dummy_co = torch.rand(1, 16, 4, dtype=torch.float32)
    dummy_mk = torch.ones(1, 16, dtype=torch.bool)

    fp32_path = out_dir / "tier1_tagger_fp32.onnx"
    int8_path = out_dir / "tier1_tagger_int8.onnx"

    torch.onnx.export(
        wrapped,
        (dummy_ng, dummy_bf, dummy_co, dummy_mk),
        str(fp32_path),
        input_names=["ngram_ids", "box_feats", "coords", "mask"],
        output_names=["role_logits", "arc_logits", "link_type_logits"],
        dynamic_axes={
            "ngram_ids": {0: "batch", 1: "seq"},
            "box_feats": {0: "batch", 1: "seq"},
            "coords": {0: "batch", 1: "seq"},
            "mask": {0: "batch", 1: "seq"},
            "role_logits": {0: "batch", 1: "seq"},
            "arc_logits": {0: "batch", 1: "seq", 2: "seq_plus_1"},
            "link_type_logits": {0: "batch", 1: "seq"},
        },
        opset_version=17,
        dynamo=False,
    )
    quantize_dynamic(
        model_input=str(fp32_path),
        model_output=str(int8_path),
        weight_type=QuantType.QInt8,
        per_channel=False,
    )

    # Parity check on a 64-box synthetic input (different N to confirm dynamic axes work).
    ng2 = torch.randint(1, 1000, (1, 64, MAX_NGRAMS_PER_BOX), dtype=torch.int64)
    bf2 = torch.randn(1, 64, NUM_BOX_FEATURES, dtype=torch.float32)
    co2 = torch.rand(1, 64, 4, dtype=torch.float32)
    mk2 = torch.ones(1, 64, dtype=torch.bool)
    with torch.no_grad():
        pt_r, pt_a, pt_l = wrapped(ng2, bf2, co2, mk2)

    sess = ort.InferenceSession(str(int8_path), providers=["CPUExecutionProvider"])
    or_r, or_a, or_l = sess.run(
        None,
        {
            "ngram_ids": ng2.numpy(),
            "box_feats": bf2.numpy(),
            "coords": co2.numpy(),
            "mask": mk2.numpy(),
        },
    )
    role_agree = float(np.mean(pt_r.numpy().argmax(-1) == or_r.argmax(-1)))
    arc_agree = float(np.mean(pt_a.numpy().argmax(-1) == or_a.argmax(-1)))
    max_diff_r = float(np.max(np.abs(pt_r.numpy() - or_r)))

    # Verify 870-box page (larger than the 869-box real page!) runs cleanly.
    ng3 = np.random.randint(1, 1000, (1, 870, MAX_NGRAMS_PER_BOX), dtype=np.int64)
    bf3 = np.random.randn(1, 870, NUM_BOX_FEATURES).astype(np.float32)
    co3 = np.random.rand(1, 870, 4).astype(np.float32)
    mk3 = np.ones((1, 870), dtype=bool)
    out3 = sess.run(None, {"ngram_ids": ng3, "box_feats": bf3, "coords": co3, "mask": mk3})
    assert out3[0].shape == (1, 870, 20)

    if cal_path is not None and cal_path.exists():
        shutil.copy2(cal_path, out_dir / "tier1_calibration.json")

    fp32_path.unlink(missing_ok=True)
    return {
        "file": int8_path.name,
        "bytes": int(int8_path.stat().st_size),
        "role_argmax_parity": round(role_agree, 4),
        "arc_argmax_parity": round(arc_agree, 4),
        "role_max_abs_diff": round(max_diff_r, 4),
        "tested_870_boxes": True,
    }


class _Tier2ExportWrapper(torch.nn.Module):
    def __init__(self, model: Tier2BertMiniTaggerLinker) -> None:
        super().__init__()
        self.model = model

    def forward(
        self,
        box_input_ids: torch.Tensor,
        box_attn_mask: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
    ) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        return self.model(
            box_input_ids,
            box_attn_mask,
            box_feats,
            coords,
            mask,
            gold_heads=None,
            export_mode=True,
        )


def export_tier2(ckpt_path: Path, tokenizer_dir: Path, out_dir: Path, cal_path: Path | None = None) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt = torch.load(ckpt_path, map_location="cpu", weights_only=False)
    model = Tier2BertMiniTaggerLinker(**ckpt["config"], from_pretrained=False)
    model.load_state_dict(ckpt["model_state"])
    model.eval()
    wrapped = _Tier2ExportWrapper(model)

    dummy_ids = torch.randint(1, 1000, (1, 16, MAX_SUBWORDS_PER_BOX), dtype=torch.int64)
    dummy_am = torch.ones((1, 16, MAX_SUBWORDS_PER_BOX), dtype=torch.int64)
    dummy_bf = torch.randn(1, 16, NUM_BOX_FEATURES, dtype=torch.float32)
    dummy_co = torch.rand(1, 16, 4, dtype=torch.float32)
    dummy_mk = torch.ones(1, 16, dtype=torch.bool)

    fp32_path = out_dir / "tier2_tagger_fp32.onnx"
    int8_path = out_dir / "tier2_tagger_int8.onnx"

    torch.onnx.export(
        wrapped,
        (dummy_ids, dummy_am, dummy_bf, dummy_co, dummy_mk),
        str(fp32_path),
        input_names=["box_input_ids", "box_attn_mask", "box_feats", "coords", "mask"],
        output_names=["role_logits", "arc_logits", "link_type_logits"],
        dynamic_axes={
            "box_input_ids": {0: "batch", 1: "seq"},
            "box_attn_mask": {0: "batch", 1: "seq"},
            "box_feats": {0: "batch", 1: "seq"},
            "coords": {0: "batch", 1: "seq"},
            "mask": {0: "batch", 1: "seq"},
            "role_logits": {0: "batch", 1: "seq"},
            "arc_logits": {0: "batch", 1: "seq", 2: "seq_plus_1"},
            "link_type_logits": {0: "batch", 1: "seq"},
        },
        opset_version=17,
        dynamo=False,
    )
    quantize_dynamic(
        model_input=str(fp32_path),
        model_output=str(int8_path),
        weight_type=QuantType.QInt8,
        per_channel=False,
    )

    ids2 = torch.randint(1, 1000, (1, 48, MAX_SUBWORDS_PER_BOX), dtype=torch.int64)
    am2 = torch.ones((1, 48, MAX_SUBWORDS_PER_BOX), dtype=torch.int64)
    bf2 = torch.randn(1, 48, NUM_BOX_FEATURES, dtype=torch.float32)
    co2 = torch.rand(1, 48, 4, dtype=torch.float32)
    mk2 = torch.ones(1, 48, dtype=torch.bool)
    with torch.no_grad():
        pt_r, pt_a, _ = wrapped(ids2, am2, bf2, co2, mk2)

    sess = ort.InferenceSession(str(int8_path), providers=["CPUExecutionProvider"])
    or_r, or_a, _ = sess.run(
        None,
        {
            "box_input_ids": ids2.numpy(),
            "box_attn_mask": am2.numpy(),
            "box_feats": bf2.numpy(),
            "coords": co2.numpy(),
            "mask": mk2.numpy(),
        },
    )
    role_agree = float(np.mean(pt_r.numpy().argmax(-1) == or_r.argmax(-1)))
    arc_agree = float(np.mean(pt_a.numpy().argmax(-1) == or_a.argmax(-1)))

    tok_json = tokenizer_dir / "tokenizer.json"
    if tok_json.exists():
        shutil.copy2(tok_json, out_dir / "tier2_tokenizer.json")
    if cal_path is not None and cal_path.exists():
        shutil.copy2(cal_path, out_dir / "tier2_calibration.json")
    fp32_path.unlink(missing_ok=True)
    return {
        "file": int8_path.name,
        "bytes": int(int8_path.stat().st_size),
        "tokenizer_bytes": int((out_dir / "tier2_tokenizer.json").stat().st_size) if (out_dir / "tier2_tokenizer.json").exists() else 0,
        "role_argmax_parity": round(role_agree, 4),
        "arc_argmax_parity": round(arc_agree, 4),
    }


def export_loinc_encoder(ckpt_path: Path, tokenizer_dir: Path, out_dir: Path) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt = torch.load(ckpt_path, map_location="cpu", weights_only=False)
    model = LoincBiEncoder(ckpt["model_name"], proj_dim=ckpt["proj_dim"], from_pretrained=False)
    model.load_state_dict(ckpt["model_state"])
    model.eval()

    dummy_ids = torch.randint(1, 1000, (2, 24), dtype=torch.int64)
    dummy_mask = torch.ones((2, 24), dtype=torch.int64)

    fp32_path = out_dir / "loinc_encoder_fp32.onnx"
    int8_path = out_dir / "loinc_encoder_int8.onnx"

    torch.onnx.export(
        model,
        (dummy_ids, dummy_mask),
        str(fp32_path),
        input_names=["input_ids", "attention_mask"],
        output_names=["embedding"],
        dynamic_axes={
            "input_ids": {0: "batch", 1: "seq"},
            "attention_mask": {0: "batch", 1: "seq"},
            "embedding": {0: "batch"},
        },
        opset_version=17,
        dynamo=False,
    )
    quantize_dynamic(
        model_input=str(fp32_path),
        model_output=str(int8_path),
        weight_type=QuantType.QInt8,
        per_channel=False,
    )

    # Parity check: mean cosine similarity between PyTorch fp32 and int8 ONNX.
    tok = AutoTokenizer.from_pretrained(tokenizer_dir)
    sample_texts = ["Hemoglobin", "Glucose | mg/dL", "Thyroid stimulating hormone", "Platelet count"]
    enc = tok(sample_texts, padding=True, truncation=True, max_length=64, return_tensors="pt")
    with torch.no_grad():
        pt_v = model(enc["input_ids"], enc["attention_mask"]).numpy()
    sess = ort.InferenceSession(str(int8_path), providers=["CPUExecutionProvider"])
    or_v = sess.run(
        None,
        {
            "input_ids": enc["input_ids"].numpy(),
            "attention_mask": enc["attention_mask"].numpy(),
        },
    )[0]
    cos = float(np.mean(np.sum(pt_v * or_v, axis=1)))

    # Copy tokenizer.json (compact single-file tokenizer for on-device Rust/Dart/Python).
    tok_json = tokenizer_dir / "tokenizer.json"
    if tok_json.exists():
        shutil.copy2(tok_json, out_dir / "loinc_tokenizer.json")
    fp32_path.unlink(missing_ok=True)
    return {
        "file": int8_path.name,
        "bytes": int(int8_path.stat().st_size),
        "tokenizer_bytes": int((out_dir / "loinc_tokenizer.json").stat().st_size) if (out_dir / "loinc_tokenizer.json").exists() else 0,
        "fp32_vs_int8_mean_cosine": round(cos, 4),
    }


def export_loinc_aliases(out_dir: Path) -> dict[str, Any]:
    """Export compact normalized alias -> candidate LOINC codes JSON for hybrid matching."""
    out_dir.mkdir(parents=True, exist_ok=True)
    alias_map: dict[str, list[str]] = defaultdict(list)

    def _add(raw_name: str, code: str) -> None:
        if not raw_name or not code:
            return
        for key in (raw_name.strip().lower(), normalize_clinical_query(raw_name)):
            norm = " ".join(key.replace(",", " ").replace(";", " ").split())
            if norm and code not in alias_map[norm]:
                alias_map[norm].append(code)

    for metric in load_metric_catalog():
        _add(metric.canonical_name, metric.loinc_code)
        for a in metric.aliases:
            _add(a, metric.loinc_code)
    for code, aliases in CLINICAL_ENGLISH_ALIASES.items():
        for a in aliases:
            _add(a, code)

    out_path = out_dir / "loinc_aliases.json"
    out_path.write_text(
        json.dumps(dict(sorted(alias_map.items())), separators=(",", ":"), ensure_ascii=False),
        encoding="utf-8",
    )
    return {"file": out_path.name, "bytes": int(out_path.stat().st_size), "num_aliases": len(alias_map)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier1-ckpt", type=Path, default=Path("checkpoints/tier1_v3/best.pt"))
    parser.add_argument("--tier1-cal", type=Path, default=Path("checkpoints/tier1_v3/calibration.json"))
    parser.add_argument("--tier2-ckpt", type=Path, default=None)
    parser.add_argument("--tier2-tok", type=Path, default=Path("checkpoints/tier2/tokenizer"))
    parser.add_argument("--tier2-cal", type=Path, default=Path("checkpoints/tier2/calibration.json"))
    parser.add_argument("--loinc-ckpt", type=Path, default=Path("checkpoints/loinc/embedder/best.pt"))
    parser.add_argument("--loinc-tok", type=Path, default=Path("checkpoints/loinc/embedder/tokenizer"))
    parser.add_argument("--loinc-index-dir", type=Path, default=Path("checkpoints/loinc/index"))
    parser.add_argument("--loinc-ranker", type=Path, default=Path("checkpoints/loinc/ranker.txt"))
    parser.add_argument("--out-dir", type=Path, default=Path("checkpoints/exported"))
    parser.add_argument("--budget-mb", type=float, default=50.0)
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, Any] = {"artifacts": {}}

    if args.tier1_ckpt.exists():
        manifest["artifacts"]["tier1"] = export_tier1(args.tier1_ckpt, args.out_dir, args.tier1_cal)
    if args.tier2_ckpt is not None and args.tier2_ckpt.exists():
        manifest["artifacts"]["tier2"] = export_tier2(args.tier2_ckpt, args.tier2_tok, args.out_dir, args.tier2_cal)
    if args.loinc_ckpt.exists():
        manifest["artifacts"]["loinc_encoder"] = export_loinc_encoder(args.loinc_ckpt, args.loinc_tok, args.out_dir)

    for fname in ("loinc_index_int8.bin", "loinc_index_scales_f16.bin", "loinc_index_meta.json.gz", "loinc_index_meta.json"):
        src = args.loinc_index_dir / fname
        if src.exists():
            shutil.copy2(src, args.out_dir / fname)
            manifest["artifacts"][fname] = {"file": fname, "bytes": int(src.stat().st_size)}
            if fname == "loinc_index_meta.json.gz":
                break

    if args.loinc_ranker.exists():
        shutil.copy2(args.loinc_ranker, args.out_dir / "loinc_ranker.txt")
        manifest["artifacts"]["loinc_ranker"] = {"file": "loinc_ranker.txt", "bytes": int(args.loinc_ranker.stat().st_size)}

    manifest["artifacts"]["loinc_aliases"] = export_loinc_aliases(args.out_dir)

    total_bytes = sum(
        int(v.get("bytes", 0)) + int(v.get("tokenizer_bytes", 0))
        for v in manifest["artifacts"].values()
    )
    total_mb = total_bytes / (1024 * 1024)
    manifest["total_bytes"] = total_bytes
    manifest["total_mb"] = round(total_mb, 2)
    manifest["budget_mb"] = args.budget_mb
    manifest["within_budget"] = total_mb <= args.budget_mb

    (args.out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(json.dumps(manifest, indent=2), flush=True)


if __name__ == "__main__":
    main()
