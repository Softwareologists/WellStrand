"""Run PyTorch or packed-KV ONNX inference on test_facts.jsonl for eval_bakeoff.py."""

from __future__ import annotations

import argparse
import json
import resource
import time
from pathlib import Path
from typing import Any

from narrative.planner import format_report_prompt, format_visit_prompt
from narrative.train_bakeoff import MODEL_PRESETS, decode_seq2seq_output, format_causal_prompt


def build_task_prompt(task: str, facts: dict[str, Any]) -> str:
    return format_report_prompt(facts) if task == "report_summary" else format_visit_prompt(facts)


def trim_stop_tokens(text: str, stop_markers: tuple[str, ...] = ("<|im_end|>", "<|endoftext|>", "</s>")) -> str:
    out = text
    for marker in stop_markers:
        idx = out.find(marker)
        if idx >= 0:
            out = out[:idx]
    return out.strip()


def encode_causal_preserving_suffix(tokenizer: Any, preset: Any, raw_prompt: str) -> list[int]:
    """Truncates only the user prompt body so the assistant turn header is never clipped."""
    sentinel = "\x00__WS_USER__\x00"
    template = format_causal_prompt(preset, sentinel)
    prefix_txt, suffix_txt = template.split(sentinel, 1)
    prefix_ids = _tok_ids(tokenizer, prefix_txt)
    suffix_ids = _tok_ids(tokenizer, suffix_txt)
    body_budget = max(32, preset.max_source_len - len(prefix_ids) - len(suffix_ids))
    body_ids = _tok_ids(tokenizer, raw_prompt.strip())[:body_budget]
    return prefix_ids + body_ids + suffix_ids


def _tok_ids(tokenizer: Any, text: str) -> list[int]:
    if hasattr(tokenizer, "encode"):
        res = tokenizer.encode(text, add_special_tokens=False)
        if hasattr(res, "ids"):
            return list(res.ids)
        return list(res)
    return list(tokenizer(text, add_special_tokens=False)["input_ids"])


def _apply_repetition_penalty(logits: Any, seen_ids: set[int], penalty: float) -> Any:
    if penalty <= 1.0 or not seen_ids:
        return logits
    out = logits.copy()
    for tid in seen_ids:
        if 0 <= tid < out.shape[0]:
            if out[tid] > 0:
                out[tid] /= penalty
            else:
                out[tid] *= penalty
    return out


def _current_rss_mb() -> float:
    try:
        with open("/proc/self/status", encoding="utf-8") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    return round(int(line.split()[1]) / 1024.0, 1)
    except OSError:
        pass
    return round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0, 1)


def _peak_rss_mb() -> float:
    try:
        with open("/proc/self/status", encoding="utf-8") as f:
            for line in f:
                if line.startswith("VmHWM:"):
                    return round(int(line.split()[1]) / 1024.0, 1)
    except OSError:
        pass
    return round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0, 1)


def _load_jsonl(path: Path, *, limit: int | None = None) -> list[dict[str, Any]]:
    lines = [line for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    if limit is not None:
        lines = lines[:limit]
    return [json.loads(line) for line in lines]


def _run_pytorch(
    preset_name: str,
    model_dir: Path,
    rows: list[dict[str, Any]],
    *,
    max_new_tokens: int,
    repetition_penalty: float,
) -> tuple[list[dict[str, Any]], float]:
    import torch
    from transformers import AutoModelForCausalLM, AutoModelForSeq2SeqLM, AutoTokenizer

    preset = MODEL_PRESETS[preset_name]
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    dtype = torch.bfloat16 if (device.type == "cuda" and torch.cuda.is_bf16_supported()) else torch.float32
    tokenizer = AutoTokenizer.from_pretrained(str(model_dir))
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    if preset.arch == "seq2seq":
        model = AutoModelForSeq2SeqLM.from_pretrained(str(model_dir), dtype=dtype).to(device)
    else:
        model = AutoModelForCausalLM.from_pretrained(str(model_dir), dtype=dtype).to(device)
    model.eval()
    load_rss_mb = _current_rss_mb()

    preds: list[dict[str, Any]] = []
    for row in rows:
        raw_prompt = build_task_prompt(row["task"], row["facts"])
        t0 = time.perf_counter()
        if preset.arch == "seq2seq":
            enc = tokenizer(raw_prompt, return_tensors="pt", truncation=True, max_length=preset.max_source_len).to(device)
            with torch.no_grad():
                out = model.generate(
                    **enc,
                    max_new_tokens=max_new_tokens,
                    do_sample=False,
                    repetition_penalty=repetition_penalty,
                )
            gen_tokens = int(out.shape[1])
            text = decode_seq2seq_output(tokenizer.decode(out[0], skip_special_tokens=True))
        else:
            p_ids = encode_causal_preserving_suffix(tokenizer, preset, raw_prompt)
            input_ids = torch.tensor([p_ids], dtype=torch.long, device=device)
            attn_mask = torch.ones_like(input_ids)
            with torch.no_grad():
                out = model.generate(
                    input_ids=input_ids,
                    attention_mask=attn_mask,
                    max_new_tokens=max_new_tokens,
                    do_sample=False,
                    repetition_penalty=repetition_penalty,
                    pad_token_id=tokenizer.pad_token_id,
                )
            gen_ids = out[0, input_ids.shape[1] :]
            gen_tokens = int(gen_ids.shape[0])
            text = tokenizer.decode(gen_ids, skip_special_tokens=True)
        latency_ms = (time.perf_counter() - t0) * 1000.0
        preds.append(
            {
                "example_id": row["example_id"],
                "task": row["task"],
                "prediction": trim_stop_tokens(text),
                "tokens": gen_tokens,
                "latency_ms": round(latency_ms, 1),
            }
        )
    return preds, load_rss_mb


def _load_model_config_dims(model_dir: Path, preset_hf_id: str, arch: str) -> dict[str, int]:
    cfg_path = model_dir / "config.json"
    if cfg_path.exists():
        raw = json.loads(cfg_path.read_text(encoding="utf-8"))
        if arch == "seq2seq":
            return {
                "num_layers": int(raw["num_decoder_layers"]),
                "n_heads": int(raw["num_heads"]),
                "head_dim": int(raw["d_kv"]),
                "decoder_start_token_id": int(raw.get("decoder_start_token_id") or 0),
                "eos_token_id": int(raw.get("eos_token_id") or 1),
            }
        n_attn = int(raw["num_attention_heads"])
        n_kv = int(raw.get("num_key_value_heads", n_attn))
        head_dim = int(raw.get("head_dim", int(raw["hidden_size"]) // n_attn))
        eos_raw = raw.get("eos_token_id")
        eos_id = int(eos_raw[0]) if isinstance(eos_raw, (list, tuple)) else int(eos_raw or 0)
        return {
            "num_layers": int(raw["num_hidden_layers"]),
            "n_kv_heads": n_kv,
            "head_dim": head_dim,
            "eos_token_id": eos_id,
        }

    from transformers import AutoConfig

    cfg = AutoConfig.from_pretrained(preset_hf_id)
    if arch == "seq2seq":
        return {
            "num_layers": int(cfg.num_decoder_layers),
            "n_heads": int(cfg.num_heads),
            "head_dim": int(cfg.d_kv),
            "decoder_start_token_id": int(cfg.decoder_start_token_id or 0),
            "eos_token_id": int(cfg.eos_token_id or 1),
        }
    n_kv = int(getattr(cfg, "num_key_value_heads", cfg.num_attention_heads))
    head_dim = int(getattr(cfg, "head_dim", cfg.hidden_size // cfg.num_attention_heads))
    eos_raw = cfg.eos_token_id
    eos_id = int(eos_raw[0]) if isinstance(eos_raw, (list, tuple)) else int(eos_raw or 0)
    return {
        "num_layers": int(cfg.num_hidden_layers),
        "n_kv_heads": n_kv,
        "head_dim": head_dim,
        "eos_token_id": eos_id,
    }


def _run_onnx(
    preset_name: str,
    model_dir: Path,
    rows: list[dict[str, Any]],
    *,
    quant: str,
    max_new_tokens: int,
    repetition_penalty: float,
    cpu_threads: int = 4,
) -> tuple[list[dict[str, Any]], float]:
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer

    preset = MODEL_PRESETS[preset_name]
    tokenizer = Tokenizer.from_file(str(model_dir / "tokenizer.json"))
    dims = _load_model_config_dims(model_dir, preset.hf_id, preset.arch)
    stop_ids = {dims["eos_token_id"]}
    for tok_str in ("<|im_end|>", "<|endoftext|>", "</s>"):
        tid = tokenizer.token_to_id(tok_str)
        if tid is not None:
            stop_ids.add(int(tid))

    sess_opts = ort.SessionOptions()
    sess_opts.intra_op_num_threads = max(1, cpu_threads)
    sess_opts.inter_op_num_threads = 1
    sess_opts.enable_mem_pattern = False
    sess_opts.enable_cpu_mem_arena = False

    preds: list[dict[str, Any]] = []
    if preset.arch == "seq2seq":
        enc_sess = ort.InferenceSession(
            str(model_dir / f"encoder_{quant}.onnx"),
            sess_options=sess_opts,
            providers=["CPUExecutionProvider"],
        )
        dec_sess = ort.InferenceSession(
            str(model_dir / f"decoder_{quant}.onnx"),
            sess_options=sess_opts,
            providers=["CPUExecutionProvider"],
        )
        load_rss_mb = _current_rss_mb()
        dec_inputs = {i.name for i in dec_sess.get_inputs()}
        for row in rows:
            raw_prompt = build_task_prompt(row["task"], row["facts"])
            enc = tokenizer.encode(raw_prompt)
            ids_np = np.array([enc.ids[: preset.max_source_len]], dtype=np.int64)
            mask_np = np.ones_like(ids_np, dtype=np.int64)
            t0 = time.perf_counter()
            _, cross_kv = enc_sess.run(None, {"input_ids": ids_np, "attention_mask": mask_np})
            self_kv = np.zeros((dims["num_layers"], 2, 1, dims["n_heads"], 0, dims["head_dim"]), dtype=np.float32)
            cur = dims["decoder_start_token_id"]
            out_ids: list[int] = []
            seen: set[int] = set()
            for _ in range(max_new_tokens):
                feed: dict[str, Any] = {
                    "decoder_input_ids": np.array([[cur]], dtype=np.int64),
                    "self_kv": self_kv,
                }
                if "cross_kv" in dec_inputs:
                    feed["cross_kv"] = cross_kv
                if "encoder_attention_mask" in dec_inputs:
                    feed["encoder_attention_mask"] = mask_np
                logits, self_kv = dec_sess.run(None, feed)
                step_logits = _apply_repetition_penalty(logits[0, -1], seen, repetition_penalty)
                cur = int(step_logits.argmax())
                if cur in stop_ids:
                    break
                out_ids.append(cur)
                seen.add(cur)
            latency_ms = (time.perf_counter() - t0) * 1000.0
            text = decode_seq2seq_output(tokenizer.decode(out_ids, skip_special_tokens=True))
            preds.append(
                {
                    "example_id": row["example_id"],
                    "task": row["task"],
                    "prediction": trim_stop_tokens(text),
                    "tokens": len(out_ids),
                    "latency_ms": round(latency_ms, 1),
                }
            )
    else:
        sess = ort.InferenceSession(
            str(model_dir / f"model_{quant}.onnx"),
            sess_options=sess_opts,
            providers=["CPUExecutionProvider"],
        )
        load_rss_mb = _current_rss_mb()
        for row in rows:
            raw_prompt = build_task_prompt(row["task"], row["facts"])
            p_ids = encode_causal_preserving_suffix(tokenizer, preset, raw_prompt)
            ids_np = np.array([p_ids], dtype=np.int64)
            mask_np = np.ones((1, len(p_ids)), dtype=np.int64)
            pos_np = np.arange(len(p_ids), dtype=np.int64)[None, :]
            kv_np = np.zeros((dims["num_layers"], 2, 1, dims["n_kv_heads"], 0, dims["head_dim"]), dtype=np.float32)
            t0 = time.perf_counter()
            logits, kv_np = sess.run(
                None,
                {"input_ids": ids_np, "attention_mask": mask_np, "position_ids": pos_np, "kv_cache": kv_np},
            )
            nxt = int(logits[0, -1].argmax())
            out_ids = []
            seen = set()
            for _ in range(max_new_tokens):
                if nxt in stop_ids:
                    break
                out_ids.append(nxt)
                seen.add(nxt)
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
                step_logits = _apply_repetition_penalty(logits[0, -1], seen, repetition_penalty)
                nxt = int(step_logits.argmax())
            latency_ms = (time.perf_counter() - t0) * 1000.0
            text = tokenizer.decode(out_ids, skip_special_tokens=True)
            preds.append(
                {
                    "example_id": row["example_id"],
                    "task": row["task"],
                    "prediction": trim_stop_tokens(text),
                    "tokens": len(out_ids),
                    "latency_ms": round(latency_ms, 1),
                }
            )
    return preds, load_rss_mb


def run_inference(
    *,
    mode: str,
    preset_name: str,
    model_dir: Path,
    facts_path: Path,
    output_path: Path,
    max_new_tokens: int = 240,
    repetition_penalty: float = 1.08,
    cpu_threads: int = 4,
    limit: int | None = None,
) -> dict[str, Any]:
    if preset_name not in MODEL_PRESETS:
        raise ValueError(f"Unknown preset {preset_name!r}. Choose from: {sorted(MODEL_PRESETS)}")
    rows = _load_jsonl(facts_path, limit=limit)
    if mode == "pytorch":
        preds, load_rss_mb = _run_pytorch(
            preset_name,
            model_dir,
            rows,
            max_new_tokens=max_new_tokens,
            repetition_penalty=repetition_penalty,
        )
    elif mode == "onnx-qint8":
        preds, load_rss_mb = _run_onnx(
            preset_name,
            model_dir,
            rows,
            quant="qint8",
            max_new_tokens=max_new_tokens,
            repetition_penalty=repetition_penalty,
            cpu_threads=cpu_threads,
        )
    elif mode == "onnx-int4":
        preds, load_rss_mb = _run_onnx(
            preset_name,
            model_dir,
            rows,
            quant="int4",
            max_new_tokens=max_new_tokens,
            repetition_penalty=repetition_penalty,
            cpu_threads=cpu_threads,
        )
    else:
        raise ValueError(f"Unsupported mode: {mode}")

    peak_rss_mb = _peak_rss_mb()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("w", encoding="utf-8") as f:
        for p in preds:
            f.write(json.dumps(p, ensure_ascii=False) + "\n")
    total_tokens = sum(int(p.get("tokens", 0)) for p in preds)
    total_s = sum(p["latency_ms"] for p in preds) / 1000.0
    mean_lat = sum(p["latency_ms"] for p in preds) / max(1, len(preds))
    mean_tokens = total_tokens / max(1, len(preds))
    mean_tok_per_s = total_tokens / max(1e-6, total_s)
    return {
        "mode": mode,
        "preset": preset_name,
        "count": len(preds),
        "cpu_threads": cpu_threads,
        "model_load_rss_mb": load_rss_mb,
        "peak_rss_mb": peak_rss_mb,
        "fits_1gb_ram": peak_rss_mb <= 1024.0,
        "fits_2gb_ram": peak_rss_mb <= 2048.0,
        "mean_latency_ms": round(mean_lat, 1),
        "mean_tokens": round(mean_tokens, 1),
        "mean_tok_per_s": round(mean_tok_per_s, 1),
        "output": str(output_path),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", required=True, choices=("pytorch", "onnx-qint8", "onnx-int4"))
    parser.add_argument("--preset", required=True, choices=sorted(MODEL_PRESETS))
    parser.add_argument("--model-dir", type=Path, required=True)
    parser.add_argument("--facts", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--max-new-tokens", type=int, default=240)
    parser.add_argument("--repetition-penalty", type=float, default=1.08)
    parser.add_argument("--cpu-threads", type=int, default=4)
    parser.add_argument("--limit", type=int, default=None)
    args = parser.parse_args()

    summary = run_inference(
        mode=args.mode,
        preset_name=args.preset,
        model_dir=args.model_dir,
        facts_path=args.facts,
        output_path=args.output,
        max_new_tokens=args.max_new_tokens,
        repetition_penalty=args.repetition_penalty,
        cpu_threads=args.cpu_threads,
        limit=args.limit,
    )
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
