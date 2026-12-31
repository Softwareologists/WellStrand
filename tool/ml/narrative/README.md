# Narrative D2T Bake-Off Pipeline

Apache-2.0 Data-to-Text (D2T) bake-off for WellStrand's **Explain Report** summaries and **Prepare for Doctor Visit** briefings + grouped neutral questions.

All model presets are strictly Apache 2.0:
- `flan-t5-small` (`google/flan-t5-small`, encoder-decoder, full BF16 SFT)
- `flan-t5-base` (`google/flan-t5-base`, encoder-decoder, full BF16 SFT)
- `smollm2-360m` (`HuggingFaceTB/SmolLM2-360M-Instruct`, causal, full BF16 SFT)
- `qwen3-0.6b` (`Qwen/Qwen3-0.6B`, causal, non-thinking, BF16 LoRA merged on save)

## 1. Local Preparation (No GPU Required)

Generate deterministic synthetic facts (reusing `lib/core/normalization/metric_catalog.dart`):

```bash
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m narrative.synth_facts \
  --out-dir data/narrative --report-count 4000 --visit-count 4000 --seed 42
```

Smoke-test distillation and evaluation locally without a live teacher:

```bash
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m narrative.distill \
  --input data/narrative/test_facts.jsonl \
  --output data/narrative/test_dry_run.jsonl \
  --dry-run --limit 20

PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m narrative.eval_bakeoff \
  --facts data/narrative/test_facts.jsonl \
  --predictions dry_run=data/narrative/test_dry_run.jsonl \
  --out-md data/eval_runs/narrative_bakeoff_smoke.md
```

Run tests:

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/pytest tool/ml/tests/test_pipeline.py tool/ml/tests/test_narrative_pipeline.py -q
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/pytest tool/ml/tests/test_hybrid_pipeline.py tool/ml/tests/test_llm_free_models.py tool/ml/tests/test_narrative_pipeline.py -q
```

## 2. Remote RTX 5070 (12 GB VRAM) Runbook

When the remote machine is online:

```bash
# Install dependencies and verify sm_120 BF16 CUDA
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab setup
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab verify-gpu

# Sync code + generated data/narrative/
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab sync-up
```

Distill targets from an OpenAI-compatible teacher endpoint (resumable & verifier-gated):

```bash
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_distill_train -- \
  python -m narrative.distill \
  --input data/narrative/train_facts.jsonl \
  --output data/narrative/train.jsonl \
  --endpoint http://127.0.0.1:8080/v1/chat/completions \
  --model qwen3.5-9b-q4

PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_distill_val -- \
  python -m narrative.distill \
  --input data/narrative/val_facts.jsonl \
  --output data/narrative/val.jsonl \
  --endpoint http://127.0.0.1:8080/v1/chat/completions \
  --model qwen3.5-9b-q4
```

Fine-tune the bake-off presets:

```bash
for preset in flan-t5-base smollm2-360m qwen3-0.6b; do
  PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job "narrative_train_${preset}" -- \
    python -m narrative.train_bakeoff \
    --preset "$preset" \
    --train data/narrative/train.jsonl \
    --val data/narrative/val.jsonl \
    --epochs 3
done
```

Export packed-KV ONNX (`QInt8` and `INT4 MatMulNBits`) with parity & CPU latency checks:

```bash
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_export_t5 -- \
  python -m narrative.export_onnx --preset flan-t5-base --ckpt-dir checkpoints/narrative/flan-t5-base/best

PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_export_smollm2 -- \
  python -m narrative.export_onnx --preset smollm2-360m --ckpt-dir checkpoints/narrative/smollm2-360m/best

PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_export_qwen3 -- \
  python -m narrative.export_onnx --preset qwen3-0.6b --ckpt-dir checkpoints/narrative/qwen3-0.6b/merged
```

Generate the side-by-side bake-off report from prediction JSONLs and sync artifacts back:

```bash
PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab run --job narrative_eval -- \
  python -m narrative.eval_bakeoff \
  --facts data/narrative/test_facts.jsonl \
  --predictions flan-t5-base=data/eval_runs/preds_flan_t5_base.jsonl \
  --predictions smollm2-360m=data/eval_runs/preds_smollm2_360m.jsonl \
  --predictions qwen3-0.6b=data/eval_runs/preds_qwen3_0.6b.jsonl \
  --out-md data/eval_runs/narrative_bakeoff_report.md \
  --out-json data/eval_runs/narrative_bakeoff_metrics.json

PYTHONPATH=tool/ml tool/ml/.venv-cpu/bin/python -m remote.homelab sync-down
```
