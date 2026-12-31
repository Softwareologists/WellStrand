"""Export fine-tuned narrative checkpoints to packed-KV ONNX (QInt8 and INT4 MatMulNBits).

All heavy ML dependencies (torch, transformers, onnxruntime) are lazy-imported
inside export functions so this module can be inspected without GPU packages.
"""

from __future__ import annotations

import argparse
import gzip
import json
import shutil
import time
from pathlib import Path
from typing import Any

from narrative.train_bakeoff import MODEL_PRESETS, format_causal_prompt


def _gzip_size(path: Path) -> int:
    data = path.read_bytes()
    return len(gzip.compress(data, compresslevel=6))


def _quantize_both(
    fp32_path: Path,
    qint8_path: Path,
    int4_path: Path,
    *,
    block_size: int = 32,
    quantize_gather: bool = True,
) -> dict[str, Any]:
    from onnxruntime.quantization import QuantType, quantize_dynamic
    from onnxruntime.quantization.matmul_nbits_quantizer import (
        DefaultWeightOnlyQuantConfig,
        MatMulNBitsQuantizer,
    )
    from onnxruntime.quantization.quant_utils import QuantFormat

    quantize_dynamic(
        model_input=str(fp32_path),
        model_output=str(qint8_path),
        weight_type=QuantType.QInt8,
        per_channel=True,
    )
    if quantize_gather:
        try:
            qcfg = DefaultWeightOnlyQuantConfig(
                block_size=block_size,
                is_symmetric=False,
                quant_format=QuantFormat.QOperator,
                op_types_to_quantize=("MatMul", "Gather"),
                bits=4,
            )
            q = MatMulNBitsQuantizer(model=str(fp32_path), algo_config=qcfg)
            q.process()
            int4_ops = "MatMul+Gather"
        except Exception:
            qcfg = DefaultWeightOnlyQuantConfig(
                block_size=block_size,
                is_symmetric=False,
                quant_format=QuantFormat.QOperator,
                op_types_to_quantize=("MatMul",),
                bits=4,
            )
            q = MatMulNBitsQuantizer(model=str(fp32_path), algo_config=qcfg)
            q.process()
            int4_ops = "MatMul"
    else:
        qcfg = DefaultWeightOnlyQuantConfig(
            block_size=block_size,
            is_symmetric=False,
            quant_format=QuantFormat.QOperator,
            op_types_to_quantize=("MatMul",),
            bits=4,
        )
        q = MatMulNBitsQuantizer(model=str(fp32_path), algo_config=qcfg)
        q.process()
        int4_ops = "MatMul"
    q.model.save_model_to_file(str(int4_path), use_external_data_format=False)
    return {
        "qint8_bytes": int(qint8_path.stat().st_size),
        "qint8_gzip_bytes": _gzip_size(qint8_path),
        "int4_bytes": int(int4_path.stat().st_size),
        "int4_gzip_bytes": _gzip_size(int4_path),
        "int4_ops": int4_ops,
    }


def _export_seq2seq(
    ckpt_dir: Path,
    out_dir: Path,
    *,
    block_size: int = 32,
    quantize_gather: bool = True,
) -> dict[str, Any]:
    import numpy as np
    import onnxruntime as ort
    import torch
    from transformers import AutoModelForSeq2SeqLM, AutoTokenizer
    from transformers.cache_utils import DynamicCache, EncoderDecoderCache

    tokenizer = AutoTokenizer.from_pretrained(str(ckpt_dir))
    model = AutoModelForSeq2SeqLM.from_pretrained(
        str(ckpt_dir),
        dtype=torch.float32,
        attn_implementation="eager",
    )
    model.eval()

    num_layers = model.config.num_decoder_layers
    n_heads = model.config.num_heads
    head_dim = model.config.d_kv

    class _EncoderWithCrossKV(torch.nn.Module):
        def __init__(self, m: Any) -> None:
            super().__init__()
            self.encoder = m.encoder
            self.decoder = m.decoder

        def forward(self, input_ids: torch.Tensor, attention_mask: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
            enc_out = self.encoder(input_ids=input_ids, attention_mask=attention_mask).last_hidden_state
            # Precompute cross-attention KV once and pack into a single tensor:
            # [layers, 2, batch, n_heads, enc_seq, head_dim]
            cross_kvs = []
            for block in self.decoder.block:
                ca = block.layer[1].EncDecAttention
                bsz, seq_len, _ = enc_out.shape
                k = ca.k(enc_out).view(bsz, seq_len, n_heads, head_dim).transpose(1, 2)
                v = ca.v(enc_out).view(bsz, seq_len, n_heads, head_dim).transpose(1, 2)
                cross_kvs.append(torch.stack([k, v], dim=0))
            return enc_out, torch.stack(cross_kvs, dim=0)

    class _DecoderPackedKV(torch.nn.Module):
        def __init__(self, m: Any) -> None:
            super().__init__()
            self.model = m

        def forward(
            self,
            decoder_input_ids: torch.Tensor,
            encoder_attention_mask: torch.Tensor,
            self_kv: torch.Tensor,
            cross_kv: torch.Tensor,
        ) -> tuple[torch.Tensor, torch.Tensor]:
            # Pure-tensor loop avoids transformers' DynamicCache/create_causal_mask
            # Python-boolean guards that TorchScript freezes at trace time.
            bsz, q_len = decoder_input_ids.shape
            hidden_states = self.model.decoder.embed_tokens(decoder_input_ids)
            past_len = self_kv.shape[4]
            total_len = past_len + q_len

            sa0 = self.model.decoder.block[0].layer[0].SelfAttention
            q_pos = torch.arange(q_len, dtype=torch.long, device=decoder_input_ids.device)[:, None] + past_len
            k_pos = torch.arange(total_len, dtype=torch.long, device=decoder_input_ids.device)[None, :]
            rel_pos = k_pos - q_pos
            buckets = sa0._relative_position_bucket(
                rel_pos,
                bidirectional=False,
                num_buckets=sa0.relative_attention_num_buckets,
                max_distance=sa0.relative_attention_max_distance,
            )
            position_bias = sa0.relative_attention_bias(buckets).permute(2, 0, 1).unsqueeze(0)
            causal_mask = (k_pos > q_pos).to(hidden_states.dtype)[None, None, :, :] * (-1e9)
            self_bias = position_bias + causal_mask
            enc_mask = (1.0 - encoder_attention_mask[:, None, None, :].to(hidden_states.dtype)) * (-1e9)

            new_self_list = []
            for i, block in enumerate(self.model.decoder.block):
                normed = block.layer[0].layer_norm(hidden_states)
                sa = block.layer[0].SelfAttention
                q = sa.q(normed).view(bsz, q_len, n_heads, head_dim).transpose(1, 2)
                k_new = sa.k(normed).view(bsz, q_len, n_heads, head_dim).transpose(1, 2)
                v_new = sa.v(normed).view(bsz, q_len, n_heads, head_dim).transpose(1, 2)
                k = torch.cat([self_kv[i, 0], k_new], dim=2)
                v = torch.cat([self_kv[i, 1], v_new], dim=2)
                new_self_list.append(torch.stack([k, v], dim=0))
                scores = torch.matmul(q, k.transpose(3, 2))
                if getattr(sa, "scaling", 1.0) != 1.0:
                    scores = scores * sa.scaling
                scores = scores + self_bias
                attn = torch.matmul(torch.softmax(scores.float(), dim=-1).to(scores.dtype), v)
                attn_out = sa.o(attn.transpose(1, 2).contiguous().view(bsz, q_len, -1))
                hidden_states = hidden_states + attn_out

                normed = block.layer[1].layer_norm(hidden_states)
                ca = block.layer[1].EncDecAttention
                q = ca.q(normed).view(bsz, q_len, n_heads, head_dim).transpose(1, 2)
                ck = cross_kv[i, 0]
                cv = cross_kv[i, 1]
                c_scores = torch.matmul(q, ck.transpose(3, 2))
                if getattr(ca, "scaling", 1.0) != 1.0:
                    c_scores = c_scores * ca.scaling
                c_scores = c_scores + enc_mask
                c_attn = torch.matmul(torch.softmax(c_scores.float(), dim=-1).to(c_scores.dtype), cv)
                c_out = ca.o(c_attn.transpose(1, 2).contiguous().view(bsz, q_len, -1))
                hidden_states = hidden_states + c_out

                hidden_states = block.layer[2](hidden_states)

            hidden_states = self.model.decoder.final_layer_norm(hidden_states)
            if getattr(self.model.config, "scale_decoder_outputs", False):
                hidden_states = hidden_states * (self.model.model_dim ** -0.5)
            logits = self.model.lm_head(hidden_states)
            return logits, torch.stack(new_self_list, dim=0)

    enc_wrap = _EncoderWithCrossKV(model)
    dec_wrap = _DecoderPackedKV(model)

    dummy_ids = torch.randint(1, 100, (1, 16), dtype=torch.long)
    dummy_mask = torch.ones((1, 16), dtype=torch.long)
    fp32_dir = out_dir / "_fp32_tmp"
    shutil.rmtree(fp32_dir, ignore_errors=True)
    fp32_dir.mkdir(parents=True, exist_ok=True)
    enc_fp32 = fp32_dir / "encoder_fp32.onnx"
    dec_fp32 = fp32_dir / "decoder_fp32.onnx"

    torch.onnx.export(
        enc_wrap,
        (dummy_ids, dummy_mask),
        str(enc_fp32),
        input_names=["input_ids", "attention_mask"],
        output_names=["encoder_hidden_states", "cross_kv"],
        dynamic_axes={
            "input_ids": {0: "batch", 1: "enc_seq"},
            "attention_mask": {0: "batch", 1: "enc_seq"},
            "encoder_hidden_states": {0: "batch", 1: "enc_seq"},
            "cross_kv": {2: "batch", 4: "enc_seq"},
        },
        opset_version=20,
        dynamo=False,
    )

    dummy_dec_ids = torch.tensor([[model.config.decoder_start_token_id or 0]], dtype=torch.long)
    # Trace with non-empty past_seq so the exported graph keeps the concat path for both past_seq=0 and past_seq>0.
    dummy_self_kv = torch.zeros((num_layers, 2, 1, n_heads, 4, head_dim), dtype=torch.float32)
    dummy_cross_kv = torch.zeros((num_layers, 2, 1, n_heads, 16, head_dim), dtype=torch.float32)
    torch.onnx.export(
        dec_wrap,
        (dummy_dec_ids, dummy_mask, dummy_self_kv, dummy_cross_kv),
        str(dec_fp32),
        input_names=["decoder_input_ids", "encoder_attention_mask", "self_kv", "cross_kv"],
        output_names=["logits", "present_self_kv"],
        dynamic_axes={
            "decoder_input_ids": {0: "batch", 1: "dec_seq"},
            "encoder_attention_mask": {0: "batch", 1: "enc_seq"},
            "self_kv": {2: "batch", 4: "past_seq"},
            "cross_kv": {2: "batch", 4: "enc_seq"},
            "logits": {0: "batch", 1: "dec_seq"},
            "present_self_kv": {2: "batch", 4: "total_seq"},
        },
        opset_version=20,
        dynamo=False,
    )

    enc_sizes = _quantize_both(
        enc_fp32,
        out_dir / "encoder_qint8.onnx",
        out_dir / "encoder_int4.onnx",
        block_size=block_size,
        quantize_gather=quantize_gather,
    )
    dec_sizes = _quantize_both(
        dec_fp32,
        out_dir / "decoder_qint8.onnx",
        out_dir / "decoder_int4.onnx",
        block_size=block_size,
        quantize_gather=quantize_gather,
    )
    shutil.rmtree(fp32_dir, ignore_errors=True)

    probe = "summarize report:\nreport: Routine Labs | date: 12 Jun 2026 | total: 10 | out_of_range: 1 | in_range: 9"
    enc_in = tokenizer(probe, return_tensors="pt")
    with torch.no_grad():
        pt_out = model.generate(**enc_in, max_new_tokens=16, do_sample=False)[0].tolist()

    parity: dict[str, Any] = {}
    for variant in ("qint8", "int4"):
        enc_sess = ort.InferenceSession(str(out_dir / f"encoder_{variant}.onnx"), providers=["CPUExecutionProvider"])
        dec_sess = ort.InferenceSession(str(out_dir / f"decoder_{variant}.onnx"), providers=["CPUExecutionProvider"])
        t0 = time.perf_counter()
        _, cross_kv = enc_sess.run(None, {"input_ids": enc_in["input_ids"].numpy(), "attention_mask": enc_in["attention_mask"].numpy()})
        prefill_ms = (time.perf_counter() - t0) * 1000.0
        self_kv = np.zeros((num_layers, 2, 1, n_heads, 0, head_dim), dtype=np.float32)
        cur = int(model.config.decoder_start_token_id or 0)
        generated = [cur]
        t_dec = time.perf_counter()
        steps = 0
        for _ in range(16):
            logits, self_kv = dec_sess.run(
                None,
                {
                    "decoder_input_ids": np.array([[cur]], dtype=np.int64),
                    "encoder_attention_mask": enc_in["attention_mask"].numpy(),
                    "self_kv": self_kv,
                    "cross_kv": cross_kv,
                },
            )
            cur = int(logits[0, -1].argmax())
            generated.append(cur)
            steps += 1
            if cur == tokenizer.eos_token_id:
                break
        dec_s = max(1e-6, time.perf_counter() - t_dec)
        match_len = min(len(pt_out), len(generated))
        prefix_agree = sum(1 for a, b in zip(pt_out[:match_len], generated[:match_len]) if a == b) / max(1, match_len)
        parity[variant] = {
            "prefill_ms": round(prefill_ms, 1),
            "decode_tok_per_s": round(steps / dec_s, 1),
            "prefix_token_agreement": round(prefix_agree, 4),
        }

    return {"encoder": enc_sizes, "decoder": dec_sizes, "parity": parity}


def _export_causal(
    preset_name: str,
    ckpt_dir: Path,
    out_dir: Path,
    *,
    block_size: int = 32,
    quantize_gather: bool = True,
) -> dict[str, Any]:
    import numpy as np
    import onnxruntime as ort
    import torch
    from transformers import AutoModelForCausalLM, AutoTokenizer
    from transformers.cache_utils import DynamicCache

    preset = MODEL_PRESETS[preset_name]
    tokenizer = AutoTokenizer.from_pretrained(str(ckpt_dir))
    model = AutoModelForCausalLM.from_pretrained(
        str(ckpt_dir),
        dtype=torch.float32,
        attn_implementation="eager",
    )
    model.eval()

    num_layers = model.config.num_hidden_layers
    n_kv_heads = getattr(model.config, "num_key_value_heads", model.config.num_attention_heads)
    head_dim = getattr(model.config, "head_dim", model.config.hidden_size // model.config.num_attention_heads)

    class _CausalPackedKV(torch.nn.Module):
        def __init__(self, m: Any) -> None:
            super().__init__()
            self.model = m

        def forward(
            self,
            input_ids: torch.Tensor,
            attention_mask: torch.Tensor,
            position_ids: torch.Tensor,
            kv_cache: torch.Tensor,
        ) -> tuple[torch.Tensor, torch.Tensor]:
            cache = DynamicCache()
            for i in range(num_layers):
                cache.update(kv_cache[i, 0], kv_cache[i, 1], i)
            out = self.model(
                input_ids=input_ids,
                attention_mask=attention_mask,
                position_ids=position_ids,
                cache=cache,
                use_cache=True,
                return_dict=True,
            )
            new_kv = torch.stack(
                [torch.stack([layer.keys, layer.values], dim=0) for layer in cache.layers],
                dim=0,
            )
            return out.logits, new_kv

    wrap = _CausalPackedKV(model)
    fp32_dir = out_dir / "_fp32_tmp"
    shutil.rmtree(fp32_dir, ignore_errors=True)
    fp32_dir.mkdir(parents=True, exist_ok=True)
    fp32_path = fp32_dir / "model_fp32.onnx"
    # Trace with non-empty past_seq so the concat path is preserved for both prefill (0) and decode (>0).
    dummy_ids = torch.randint(1, 100, (1, 8), dtype=torch.long)
    dummy_mask = torch.ones((1, 12), dtype=torch.long)
    dummy_pos = torch.arange(4, 12, dtype=torch.long).unsqueeze(0)
    dummy_kv = torch.zeros((num_layers, 2, 1, n_kv_heads, 4, head_dim), dtype=torch.float32)

    torch.onnx.export(
        wrap,
        (dummy_ids, dummy_mask, dummy_pos, dummy_kv),
        str(fp32_path),
        input_names=["input_ids", "attention_mask", "position_ids", "kv_cache"],
        output_names=["logits", "present_kv_cache"],
        dynamic_axes={
            "input_ids": {0: "batch", 1: "seq"},
            "attention_mask": {0: "batch", 1: "total_seq"},
            "position_ids": {0: "batch", 1: "seq"},
            "kv_cache": {2: "batch", 4: "past_seq"},
            "logits": {0: "batch", 1: "seq"},
            "present_kv_cache": {2: "batch", 4: "total_seq"},
        },
        opset_version=20,
        dynamo=False,
    )

    sizes = _quantize_both(
        fp32_path,
        out_dir / "model_qint8.onnx",
        out_dir / "model_int4.onnx",
        block_size=block_size,
        quantize_gather=quantize_gather,
    )
    shutil.rmtree(fp32_dir, ignore_errors=True)

    probe = format_causal_prompt(
        preset,
        "summarize report:\nreport: Routine Labs | date: 12 Jun 2026 | total: 10 | out_of_range: 1 | in_range: 9",
    )
    enc = tokenizer(probe, add_special_tokens=False, return_tensors="pt")
    prompt_ids = enc["input_ids"]
    with torch.no_grad():
        pt_full = model.generate(input_ids=prompt_ids, max_new_tokens=16, do_sample=False)[0].tolist()
    pt_new = pt_full[prompt_ids.shape[1] :]

    parity: dict[str, Any] = {}
    for variant in ("qint8", "int4"):
        sess = ort.InferenceSession(str(out_dir / f"model_{variant}.onnx"), providers=["CPUExecutionProvider"])
        ids_np = prompt_ids.numpy().astype(np.int64)
        mask_np = np.ones((1, ids_np.shape[1]), dtype=np.int64)
        pos_np = np.arange(ids_np.shape[1], dtype=np.int64)[None, :]
        kv_np = np.zeros((num_layers, 2, 1, n_kv_heads, 0, head_dim), dtype=np.float32)

        t0 = time.perf_counter()
        logits, kv_np = sess.run(None, {"input_ids": ids_np, "attention_mask": mask_np, "position_ids": pos_np, "kv_cache": kv_np})
        prefill_ms = (time.perf_counter() - t0) * 1000.0

        nxt = int(logits[0, -1].argmax())
        generated = [nxt]
        t_dec = time.perf_counter()
        steps = 0
        for _ in range(15):
            if nxt == tokenizer.eos_token_id:
                break
            cur_len = kv_np.shape[4]
            mask_np = np.ones((1, cur_len + 1), dtype=np.int64)
            pos_np = np.array([[cur_len]], dtype=np.int64)
            logits, kv_np = sess.run(
                None,
                {
                    "input_ids": np.array([[nxt]], dtype=np.int64),
                    "attention_mask": mask_np,
                    "position_ids": pos_np,
                    "kv_cache": kv_np,
                },
            )
            nxt = int(logits[0, -1].argmax())
            generated.append(nxt)
            steps += 1
        dec_s = max(1e-6, time.perf_counter() - t_dec)
        match_len = min(len(pt_new), len(generated))
        prefix_agree = sum(1 for a, b in zip(pt_new[:match_len], generated[:match_len]) if a == b) / max(1, match_len)
        parity[variant] = {
            "prefill_ms": round(prefill_ms, 1),
            "decode_tok_per_s": round(max(1, steps) / dec_s, 1),
            "prefix_token_agreement": round(prefix_agree, 4),
        }

    return {"model": sizes, "parity": parity}


def export_model(
    *,
    preset_name: str,
    ckpt_dir: Path,
    out_dir: Path,
    block_size: int = 32,
    quantize_gather: bool = True,
) -> dict[str, Any]:
    if preset_name not in MODEL_PRESETS:
        raise ValueError(f"Unknown preset {preset_name!r}. Choose from: {sorted(MODEL_PRESETS)}")
    preset = MODEL_PRESETS[preset_name]
    out_dir.mkdir(parents=True, exist_ok=True)

    if preset.arch == "seq2seq":
        report = _export_seq2seq(ckpt_dir, out_dir, block_size=block_size, quantize_gather=quantize_gather)
    else:
        report = _export_causal(preset_name, ckpt_dir, out_dir, block_size=block_size, quantize_gather=quantize_gather)

    tok_json = ckpt_dir / "tokenizer.json"
    if tok_json.exists():
        shutil.copy2(tok_json, out_dir / "tokenizer.json")
    cfg_json = ckpt_dir / "config.json"
    if cfg_json.exists():
        shutil.copy2(cfg_json, out_dir / "config.json")
    manifest = {
        "preset": preset_name,
        "hf_id": preset.hf_id,
        "arch": preset.arch,
        "license": preset.license,
        "block_size": block_size,
        "quantize_gather": quantize_gather,
        "tokenizer_bytes": int((out_dir / "tokenizer.json").stat().st_size) if (out_dir / "tokenizer.json").exists() else 0,
        **report,
    }
    (out_dir / "export_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preset", required=True, choices=sorted(MODEL_PRESETS))
    parser.add_argument("--ckpt-dir", type=Path, required=True)
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--block-size", type=int, default=32)
    parser.add_argument("--no-quantize-gather", action="store_true")
    args = parser.parse_args()

    out_dir = args.out_dir or (Path("checkpoints/narrative_exported") / args.preset)
    manifest = export_model(
        preset_name=args.preset,
        ckpt_dir=args.ckpt_dir,
        out_dir=out_dir,
        block_size=args.block_size,
        quantize_gather=not args.no_quantize_gather,
    )
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
