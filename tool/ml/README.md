# WellStrand ML Data Pipeline & Evaluation Harness

Data pipeline for the LLM-free digital PDF extraction stack. All datasets, PDFs,
PHI, caches, and Python virtual environments live under gitignored paths (`data/`,
`tool/ml/.venv/`) and are never committed.

## Environment Setup

```bash
uv sync --project tool/ml
```

Running Dart PDFium tools (`extract_pdf_boxes.dart`, `eval_harness.dart`) on Linux
requires `clang` for `pdfium_dart`'s native hook. `real_data.pdfium_runner`
automatically prepends the Android NDK LLVM `bin/` directory to `PATH` when
`clang` is not already installed system-wide.

## 1. Real Digital Lab Reports (Real-Data First)

Fetch public sample digital lab reports (stored locally only under `data/real/raw_pdfs/`,
never committed or redistributed), extract exact PDFium text boxes, and scrub PHI:

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.fetch_public_samples
```

Ingest local volunteer/family digital PDFs (deduped by SHA-256, PHI scrubbed before
writing JSONL):

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.ingest /path/to/pdfs \
  --lab-family my_lab --country IN --language en --source-type real_volunteer
```

Build deterministic held-out splits (~30% of `lab_family` and >= 1 whole `country`
kept out of training):

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.split_manager
```

Optional remote pre-labeling on a remote GPU host.
Refuses to send any page where `phi_scrubbed != true`:

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.prelabel_remote \
  --ssh-host <ssh-host> \
  --endpoint http://127.0.0.1:8080/v1/chat/completions \
  --model qwen3.5-9b-q4
```

Review and promote verified gold labels:

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.review_cli list
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.review_cli show <doc_id>
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m real_data.review_cli promote --doc-id <doc_id>
```

## 2. Profile Real Layouts & Generate Balanced Synthetic Data

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m synth.template_profiler
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m synth.cli --count 200 --seed 42 \
  --profiles data/real/layout_profiles.json --out-dir data/synthetic
```

Optional external content (ignored by git):
- Synthea CSVs under `data/external/synthea/observations.csv`
- LOINC LinguisticVariants CSVs under `data/external/loinc_variants/*.csv`

`data/synthetic/stats.json` reports page-type balance (positive vs negative pages),
quantitative normal/abnormal balance, qualitative negative/positive balance, reference
range style distribution, and PDFium box alignment coverage.

## 3. LOINC Contrastive & Balanced Binary Pairs

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m loinc_pairs.cli \
  --out-dir data/loinc --max-entries 2500 --seed 42
```

Outputs `pairs_train.jsonl`, `pairs_val.jsonl`, 50/50 balanced
`pairs_binary_train.jsonl`, `pairs_binary_val.jsonl`, and `stats.json`.

## 4. Headless Evaluation Harness & Baseline

```bash
# Against the existing benchmark corpus
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m eval.run_eval \
  --name benchmark_heuristic_baseline \
  --benchmark-corpus tool/benchmark/corpus/real_digital_lab_reports.json

# Against any gold JSONL + pages JSONL (real or synthetic)
PYTHONPATH=tool/ml tool/ml/.venv/bin/python -m eval.run_eval \
  --name gold_baseline \
  --pages data/real/scrubbed_pages.jsonl --gold data/real/gold.jsonl
```

Reports are written to `data/eval_runs/<timestamp>_<name>/{predictions.jsonl,metrics.json,report.md}`.

## 5. Tests

```bash
PYTHONPATH=tool/ml tool/ml/.venv/bin/pytest tool/ml/tests
```
