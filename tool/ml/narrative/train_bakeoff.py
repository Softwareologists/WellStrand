"""Fine-tuning harness for the Apache-2.0 narrative D2T bake-off.

Targets an RTX 5070 (12 GB VRAM) using BF16 + gradient checkpointing.
torch, transformers, and peft are lazy-imported so pure-Python formatting helpers
and tests run without GPU dependencies installed locally.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class ModelPreset:
    name: str
    hf_id: str
    arch: str
    license: str
    use_lora_default: bool
    enable_thinking: bool = False
    batch_size: int = 4
    grad_accum: int = 4
    lr: float = 2e-4
    max_source_len: int = 1024
    max_target_len: int = 256


MODEL_PRESETS: dict[str, ModelPreset] = {
    "flan-t5-small": ModelPreset(
        name="flan-t5-small",
        hf_id="google/flan-t5-small",
        arch="seq2seq",
        license="Apache-2.0",
        use_lora_default=False,
        batch_size=8,
        grad_accum=2,
        lr=3e-4,
    ),
    "flan-t5-base": ModelPreset(
        name="flan-t5-base",
        hf_id="google/flan-t5-base",
        arch="seq2seq",
        license="Apache-2.0",
        use_lora_default=False,
        batch_size=4,
        grad_accum=4,
        lr=2e-4,
    ),
    "smollm2-360m": ModelPreset(
        name="smollm2-360m",
        hf_id="HuggingFaceTB/SmolLM2-360M-Instruct",
        arch="causal",
        license="Apache-2.0",
        use_lora_default=False,
        batch_size=4,
        grad_accum=4,
        lr=5e-5,
    ),
    "qwen3-0.6b": ModelPreset(
        name="qwen3-0.6b",
        hf_id="Qwen/Qwen3-0.6B",
        arch="causal",
        license="Apache-2.0",
        use_lora_default=True,
        enable_thinking=False,
        batch_size=2,
        grad_accum=8,
        lr=2e-4,
    ),
}

CAUSAL_SYSTEM_HEADER = (
    "You are WellStrand's neutral lab-result writer. Follow the task prefix strictly, "
    "copy every number and date accurately, and never give diagnoses, causes, or treatments."
)


_SEQ2SEQ_NL_TOKEN = "<nl>"
_SEQ2SEQ_NL_RE = re.compile(r"\s*(?:<nl>|nl>)\s*")


def encode_seq2seq_target(text: str) -> str:
    return text.strip().replace("\n", f" {_SEQ2SEQ_NL_TOKEN} ")


def decode_seq2seq_output(text: str) -> str:
    return _SEQ2SEQ_NL_RE.sub("\n", text.strip()).strip()


def format_seq2seq_pair(prompt: str, target: str) -> tuple[str, str]:
    return (prompt.strip(), encode_seq2seq_target(target))


def format_causal_prompt(preset: ModelPreset, prompt: str) -> str:
    clean = prompt.strip()
    if preset.name == "qwen3-0.6b" and not preset.enable_thinking:
        return (
            f"<|im_start|>system\n{CAUSAL_SYSTEM_HEADER}<|im_end|>\n"
            f"<|im_start|>user\n{clean}<|im_end|>\n"
            "<|im_start|>assistant\n<think>\n\n</think>\n\n"
        )
    return (
        f"<|im_start|>system\n{CAUSAL_SYSTEM_HEADER}<|im_end|>\n"
        f"<|im_start|>user\n{clean}<|im_end|>\n"
        "<|im_start|>assistant\n"
    )


def format_causal_pair(preset: ModelPreset, prompt: str, target: str) -> tuple[str, str]:
    return (format_causal_prompt(preset, prompt), f"{target.strip()}<|im_end|>")


def _load_jsonl(path: Path) -> list[dict[str, Any]]:
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            rows.append(json.loads(line))
    return rows


def train(
    *,
    preset_name: str,
    train_path: Path,
    val_path: Path,
    out_dir: Path,
    epochs: int = 3,
    seed: int = 42,
    full_ft: bool = False,
    lr: float | None = None,
    batch_size: int | None = None,
    grad_accum: int | None = None,
    lora_r: int = 16,
    lora_alpha: int = 32,
) -> dict[str, Any]:
    import torch
    from torch.utils.data import DataLoader, Dataset
    from transformers import (
        AutoModelForCausalLM,
        AutoModelForSeq2SeqLM,
        AutoTokenizer,
        get_cosine_schedule_with_warmup,
    )

    if preset_name not in MODEL_PRESETS:
        raise ValueError(f"Unknown preset {preset_name!r}. Choose from: {sorted(MODEL_PRESETS)}")
    preset = MODEL_PRESETS[preset_name]
    if preset.license != "Apache-2.0":
        raise ValueError(f"Preset {preset_name} is not Apache-2.0 licensed: {preset.license}")

    torch.manual_seed(seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    use_bf16 = device.type == "cuda" and torch.cuda.is_bf16_supported()
    dtype = torch.bfloat16 if use_bf16 else torch.float32

    train_rows = _load_jsonl(train_path)
    val_rows = _load_jsonl(val_path)
    if not train_rows or not val_rows:
        raise ValueError("Both train and val JSONL files must be non-empty.")

    tokenizer = AutoTokenizer.from_pretrained(preset.hf_id)
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    effective_lr = lr if lr is not None else preset.lr
    effective_bs = batch_size if batch_size is not None else preset.batch_size
    effective_ga = grad_accum if grad_accum is not None else preset.grad_accum
    use_lora = preset.use_lora_default and not full_ft

    if preset.arch == "seq2seq":
        model = AutoModelForSeq2SeqLM.from_pretrained(preset.hf_id, dtype=dtype)
        model.config.use_cache = False
        if hasattr(model, "gradient_checkpointing_enable"):
            model.gradient_checkpointing_enable()
    else:
        model = AutoModelForCausalLM.from_pretrained(preset.hf_id, dtype=dtype)
        model.config.use_cache = False
        if hasattr(model, "gradient_checkpointing_enable"):
            model.gradient_checkpointing_enable()
        if use_lora:
            from peft import LoraConfig, get_peft_model

            lora_cfg = LoraConfig(
                r=lora_r,
                lora_alpha=lora_alpha,
                lora_dropout=0.05,
                bias="none",
                task_type="CAUSAL_LM",
                target_modules=["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"],
            )
            model = get_peft_model(model, lora_cfg)

    model.to(device)

    class _NarrativeDataset(Dataset):
        def __init__(self, rows: list[dict[str, Any]]) -> None:
            self.rows = rows

        def __len__(self) -> int:
            return len(self.rows)

        def __getitem__(self, idx: int) -> dict[str, Any]:
            r = self.rows[idx]
            return {"prompt": r["prompt"], "target": r["target"]}

    def collate_seq2seq(batch: list[dict[str, Any]]) -> dict[str, torch.Tensor]:
        pairs = [format_seq2seq_pair(b["prompt"], b["target"]) for b in batch]
        enc = tokenizer(
            [p[0] for p in pairs],
            padding=True,
            truncation=True,
            max_length=preset.max_source_len,
            return_tensors="pt",
        )
        lab = tokenizer(
            text_target=[p[1] for p in pairs],
            padding=True,
            truncation=True,
            max_length=preset.max_target_len,
            return_tensors="pt",
        )["input_ids"]
        lab[lab == tokenizer.pad_token_id] = -100
        enc["labels"] = lab
        return enc

    def collate_causal(batch: list[dict[str, Any]]) -> dict[str, torch.Tensor]:
        max_total = preset.max_source_len + preset.max_target_len
        input_ids_list: list[list[int]] = []
        labels_list: list[list[int]] = []
        for b in batch:
            p_txt, t_txt = format_causal_pair(preset, b["prompt"], b["target"])
            p_ids = tokenizer(p_txt, add_special_tokens=False)["input_ids"]
            t_ids = tokenizer(t_txt, add_special_tokens=False)["input_ids"]
            ids = (p_ids + t_ids)[:max_total]
            labs = ([-100] * len(p_ids) + t_ids)[:max_total]
            input_ids_list.append(ids)
            labels_list.append(labs)
        max_len = max(len(x) for x in input_ids_list)
        padded_ids = []
        padded_mask = []
        padded_labs = []
        pad_id = tokenizer.pad_token_id
        for ids, labs in zip(input_ids_list, labels_list):
            pad_n = max_len - len(ids)
            padded_ids.append(ids + [pad_id] * pad_n)
            padded_mask.append([1] * len(ids) + [0] * pad_n)
            padded_labs.append(labs + [-100] * pad_n)
        return {
            "input_ids": torch.tensor(padded_ids, dtype=torch.long),
            "attention_mask": torch.tensor(padded_mask, dtype=torch.long),
            "labels": torch.tensor(padded_labs, dtype=torch.long),
        }

    collate = collate_seq2seq if preset.arch == "seq2seq" else collate_causal
    train_loader = DataLoader(_NarrativeDataset(train_rows), batch_size=effective_bs, shuffle=True, collate_fn=collate)
    val_loader = DataLoader(_NarrativeDataset(val_rows), batch_size=effective_bs, shuffle=False, collate_fn=collate)

    optimizer = torch.optim.AdamW(model.parameters(), lr=effective_lr, weight_decay=0.01)
    total_steps = max(1, math.ceil(len(train_loader) / effective_ga) * epochs)
    warmup_steps = max(1, int(0.06 * total_steps))
    scheduler = get_cosine_schedule_with_warmup(optimizer, warmup_steps, total_steps)

    out_dir.mkdir(parents=True, exist_ok=True)
    best_val = float("inf")
    t0 = time.monotonic()
    history: list[dict[str, float]] = []

    for epoch in range(1, epochs + 1):
        model.train()
        running_loss = 0.0
        optimizer.zero_grad(set_to_none=True)
        for step, batch in enumerate(train_loader, start=1):
            batch = {k: v.to(device) for k, v in batch.items()}
            out = model(**batch)
            loss = out.loss / effective_ga
            loss.backward()
            running_loss += float(out.loss.detach().item())
            if step % effective_ga == 0 or step == len(train_loader):
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                optimizer.step()
                scheduler.step()
                optimizer.zero_grad(set_to_none=True)
        train_loss = running_loss / max(1, len(train_loader))

        model.eval()
        val_total = 0.0
        with torch.no_grad():
            for batch in val_loader:
                batch = {k: v.to(device) for k, v in batch.items()}
                val_total += float(model(**batch).loss.detach().item())
        val_loss = val_total / max(1, len(val_loader))
        history.append({"epoch": float(epoch), "train_loss": round(train_loss, 5), "val_loss": round(val_loss, 5)})
        print(f"[{preset_name}] epoch={epoch}/{epochs} train_loss={train_loss:.4f} val_loss={val_loss:.4f}", flush=True)

        if val_loss < best_val:
            best_val = val_loss
            save_target = out_dir / "best"
            save_target.mkdir(parents=True, exist_ok=True)
            model.save_pretrained(str(save_target))
            tokenizer.save_pretrained(str(save_target))

    # Merge LoRA weights into a standalone HF checkpoint for clean ONNX export.
    merged_dir = out_dir / "merged"
    if use_lora:
        from peft import AutoPeftModelForCausalLM

        best_peft = AutoPeftModelForCausalLM.from_pretrained(str(out_dir / "best"), torch_dtype=dtype)
        merged = best_peft.merge_and_unload()
        merged_dir.mkdir(parents=True, exist_ok=True)
        merged.save_pretrained(str(merged_dir))
        tokenizer.save_pretrained(str(merged_dir))
        export_source = str(merged_dir)
    else:
        export_source = str(out_dir / "best")

    summary = {
        "preset": asdict(preset),
        "use_lora": use_lora,
        "epochs": epochs,
        "lr": effective_lr,
        "batch_size": effective_bs,
        "grad_accum": effective_ga,
        "train_examples": len(train_rows),
        "val_examples": len(val_rows),
        "best_val_loss": round(best_val, 5),
        "elapsed_s": round(time.monotonic() - t0, 1),
        "export_source": export_source,
        "history": history,
    }
    (out_dir / "train_summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preset", required=True, choices=sorted(MODEL_PRESETS))
    parser.add_argument("--train", type=Path, required=True)
    parser.add_argument("--val", type=Path, required=True)
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--epochs", type=int, default=3)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--full-ft", action="store_true")
    parser.add_argument("--lr", type=float, default=None)
    parser.add_argument("--batch-size", type=int, default=None)
    parser.add_argument("--grad-accum", type=int, default=None)
    parser.add_argument("--lora-r", type=int, default=16)
    parser.add_argument("--lora-alpha", type=int, default=32)
    args = parser.parse_args()

    out_dir = args.out_dir or (Path("checkpoints/narrative") / args.preset)
    summary = train(
        preset_name=args.preset,
        train_path=args.train,
        val_path=args.val,
        out_dir=out_dir,
        epochs=args.epochs,
        seed=args.seed,
        full_ft=args.full_ft,
        lr=args.lr,
        batch_size=args.batch_size,
        grad_accum=args.grad_accum,
        lora_r=args.lora_r,
        lora_alpha=args.lora_alpha,
    )
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
