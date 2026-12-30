"""Teacher distillation client with deterministic verifier gating and retry feedback."""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import tempfile
import threading
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any, Callable

from narrative.planner import format_report_prompt, format_visit_prompt, plan_report_brief, plan_visit_brief
from narrative.verifier import VerificationResult, verify_narrative

REPORT_SYSTEM_PROMPT = (
    "You write ultra-concise, mobile-friendly lab report briefings directly in plain everyday English "
    "(NOT reading back the table, and avoiding technical lab jargon when plain terms say it better). Rules:\n"
    "- Output EXACTLY two sections with strictly separate roles (NEVER repeat SUMMARY inside HIGHLIGHTS):\n"
    "SUMMARY:\n"
    "<ONE short, punchy high-level takeaway/action sentence (under 22 words) without individual marker details. "
    "Do NOT include the report date, counts, or 'Most results remain within range'. Follow the deterministic triage sections strictly:\n"
    "  * If `critical:` is present: 'Urgent doctor consultation needed — <area> is critically <low/high>.'\n"
    "  * If `actionable_out_of_range:` is present: state which areas are outside range — worth reviewing with your doctor. "
    "NEVER use reassuring or minimizing language ('reassuring', 'well maintained', 'rarely signals', 'limited meaning', 'not concerning').\n"
    "  * Only if BOTH `critical:` and `actionable_out_of_range:` are absent: 'Overall results look steady and well maintained.' "
    "(or 'Encouraging progress, with previously flagged markers moving back into range.' if `improved_to_normal:` is present).>\n"
    "HIGHLIGHTS:\n"
    "<1 to 4 short bullet lines starting with '- ' (each under 34 words) containing concrete specifics NOT already stated in SUMMARY:\n"
    "  * Every bullet MUST add concrete detail (values, prior-to-current shift, reference range, or specific context) — "
    "never echo or paraphrase SUMMARY with no new detail.\n"
    "  * You MUST cover EVERY panel listed under `critical:` and `actionable_out_of_range:` — never hide or skip any flagged panel.\n"
    "  * For `critical:` markers, give the numeric value against its reference range (e.g., 'Fasting blood sugar is critically low at 44 mg/dL (reference 70–99 mg/dL).') — do NOT repeat the urgent-consultation sentence from SUMMARY.\n"
    "  * Group markers in the same panel cleanly into one bullet when there are multiple.\n"
    "  * `non_actionable_side:` markers (e.g., moderately high HDL <=100 mg/dL, low ALT/AST) are non-urgent; skip them or note neutrally without alarm.\n"
    "  * Include `improved_to_normal:` markers if present. OMIT markers that were already in range and stayed in range.\n"
    "  * Drop technical lab names when already explained in plain terms — avoid 'X, which reflects Y' dictionary clauses! "
    "Write directly with concrete values/shifts, e.g.:\n"
    "    - 'A liver-function marker rose from 54 to 81 U/L (reference 10–40 U/L), moving further above range.'\n"
    "    - 'Average blood sugar over recent months returned to within range at 5.4%.'\n"
    "    - 'Thyroid hormone balance moved back into range at 2.1 mIU/L.'\n"
    "    - 'A cholesterol type that can build up in blood vessels rose to 145 mg/dL (reference <100 mg/dL).'\n"
    "    - 'A kidney filtering marker fell to 52 mL/min/1.73m2 — worth reviewing with your doctor.'\n"
    "  * For `around:` context, ALWAYS include the exact aggregation and time window "
    "(e.g., 'Total exercise was 255 min over the prior 7 days', 'Resting heart rate averaged 62 bpm over the prior 30 days', "
    "'Weight was 87.8 kg within 7 days of the draw').\n"
    "  * Do NOT repeat the report date, repeat SUMMARY, or repeat the same point across bullets.>\n"
    "- Total output must stay under 130 words.\n"
    "- Never invent numbers (say 'recent months', NOT '2-3 months'). Copy any number/unit used EXACTLY from the brief.\n"
    "- NEVER name a diagnosis, condition, disease, cause, deficiency, treatment, medication, supplement, "
    "or suggest ordering additional tests."
)

VISIT_SYSTEM_PROMPT = (
    "You help patients prepare ultra-concise, mobile-friendly doctor visit notes that sit right next to their report. "
    "Rules:\n"
    "- Output EXACTLY two sections (do NOT include a HIGHLIGHTS section):\n"
    "SUMMARY:\n"
    "<ONE short, punchy sentence (under 24 words) capturing the main takeaway and trajectory in plain terms. "
    "Do NOT include dates, raw counts, or 'Most results remain within range'. "
    "NEVER use reassuring or minimizing language when any `[critical]`, `[actionable]`, or `unretested:` item is present. "
    "Vary your phrasing naturally.>\n"
    "QUESTIONS:\n"
    "<1 to 4 short, natural first-person neutral questions starting with '- ' (each under 25 words, ending with '?'). "
    "Cover EVERY panel with `[critical]`, `[actionable]`, or `unretested:` items — never silently drop a flagged panel. "
    "Ignore `[non_actionable_side]` items unless pairing with another lipid shift. "
    "Keep language plain and jargon-light, drop redundant dates/tables, and if mentioning any home/between-visit stat, "
    "include its aggregation and time window clearly. Merge related changes into one concise question.>\n"
    "- Total output must stay under 120 words. Never repeat items.\n"
    "- Never invent numbers. If you include a number or unit, copy it EXACTLY from the brief.\n"
    "- NEVER name a diagnosis, condition, disease, cause, deficiency, treatment, medication, supplement, "
    "or suggest ordering specific tests."
)

CODEX_BATCH_SCHEMA: dict[str, Any] = {
    "type": "object",
    "properties": {
        "items": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "example_id": {"type": "string"},
                    "output": {"type": "string"},
                },
                "required": ["example_id", "output"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["items"],
    "additionalProperties": False,
}

TeacherCallable = Callable[[str, str, str], str]
BatchTeacherCallable = Callable[[str, list[dict[str, str]]], dict[str, str]]


def _prompt_for(task: str, facts: dict[str, Any]) -> str:
    return format_report_prompt(facts) if task == "report_summary" else format_visit_prompt(facts)


def _system_prompt_for(task: str) -> str:
    return REPORT_SYSTEM_PROMPT if task == "report_summary" else VISIT_SYSTEM_PROMPT


def call_openai_compatible(
    system_prompt: str,
    user_prompt: str,
    model: str,
    *,
    endpoint: str,
    api_key: str = "",
    ssh_host: str = "",
    temperature: float = 0.2,
    timeout_s: int = 120,
) -> str:
    payload = json.dumps(
        {
            "model": model,
            "temperature": temperature,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ],
        }
    ).encode("utf-8")

    if ssh_host:
        curl_cmd = [
            "ssh",
            ssh_host,
            "curl",
            "-fsS",
            "-X",
            "POST",
            endpoint,
            "-H",
            "Content-Type: application/json",
        ]
        if api_key:
            curl_cmd.extend(["-H", f"Authorization: Bearer {api_key}"])
        curl_cmd.extend(["-d", "@-"])
        proc = subprocess.run(
            curl_cmd,
            input=payload,
            capture_output=True,
            timeout=timeout_s,
            check=True,
        )
        data = json.loads(proc.stdout.decode("utf-8"))
    else:
        headers = {"Content-Type": "application/json"}
        if api_key:
            headers["Authorization"] = f"Bearer {api_key}"
        req = urllib.request.Request(endpoint, data=payload, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as resp:
                data = json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            body = exc.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"Teacher endpoint HTTP {exc.code}: {body[:300]}") from exc

    return str(data["choices"][0]["message"]["content"]).strip()


def call_codex_batch(
    task: str,
    items: list[dict[str, str]],
    *,
    reasoning_effort: str = "low",
    codex_bin: str = "codex",
    timeout_s: int = 180,
) -> dict[str, str]:
    sys_prompt = _system_prompt_for(task)
    batch_prompt = (
        f"{sys_prompt}\n\n"
        "You are processing a batch of independent items. Do NOT run any shell commands or read files. "
        "For EVERY item in the JSON array below, produce an entry in `items` with the exact same `example_id` "
        "and your final formatted text in `output` (using \\n newlines for VISIT_PREP sections).\n"
        "Never mix numbers, dates, or markers across different items.\n\n"
        "Input items:\n"
        f"{json.dumps(items, ensure_ascii=False, indent=2)}\n"
    )
    with tempfile.TemporaryDirectory(prefix="ws_codex_batch_") as tmp_dir:
        tmp = Path(tmp_dir)
        schema_path = tmp / "schema.json"
        out_path = tmp / "last_message.json"
        schema_path.write_text(json.dumps(CODEX_BATCH_SCHEMA), encoding="utf-8")
        cmd = [
            codex_bin,
            "exec",
            "--skip-git-repo-check",
            "--sandbox",
            "read-only",
            "--ephemeral",
            "--color",
            "never",
            "-c",
            f'model_reasoning_effort="{reasoning_effort}"',
            "--output-schema",
            str(schema_path),
            "-o",
            str(out_path),
            "-",
        ]
        proc = subprocess.run(
            cmd,
            input=batch_prompt,
            text=True,
            capture_output=True,
            timeout=timeout_s,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"codex exec failed (rc={proc.returncode}): {(proc.stderr or proc.stdout).strip()[:600]}"
            )
        if not out_path.exists():
            raise RuntimeError(f"codex exec produced no output file: {(proc.stderr or proc.stdout).strip()[:400]}")
        raw = json.loads(out_path.read_text(encoding="utf-8"))
        return {
            str(entry["example_id"]): str(entry["output"]).strip()
            for entry in raw.get("items", ())
            if "example_id" in entry and "output" in entry
        }


def _stub_report_summary(facts: dict[str, Any]) -> str:
    brief = plan_report_brief(facts)
    flagged_panels = {**brief["criticalByPanel"], **brief["actionableByPanel"]}
    if not flagged_panels:
        summary = "Overall results look steady and well maintained."
        bullets = ["- All checked markers are within range with no flagged values."]
    else:
        summary = "Some markers moved outside range — worth reviewing with your doctor."
        bullets = []
        for panel, items in list(flagged_panels.items())[:4]:
            parts = [f"{r['test']} {r['value']}{(' ' + r['unit']) if r.get('unit') else ''} ({r['status']})" for r in items[:2]]
            bullets.append(f"- {panel}: {', '.join(parts)}.")
    if brief["aroundThisTest"] and len(bullets) < 4:
        ctx = brief["aroundThisTest"][0]
        bullets.append(f"- {ctx['label']} was {ctx['value']} ({ctx.get('window', 'around draw')}).")
    return "SUMMARY:\n" + summary + "\nHIGHLIGHTS:\n" + "\n".join(bullets)


def _stub_visit_prep(facts: dict[str, Any]) -> str:
    brief = plan_visit_brief(facts)
    flat_changes = [c for items in brief["changesByPanel"].values() for c in items]
    has_oor = any(
        str((c.get("latest") or {}).get("status", c.get("status", ""))).lower() in {"low", "high", "abnormal"}
        for c in flat_changes
    ) or bool(brief["unretested"])
    if has_oor:
        summary = "A few markers shifted outside range and are worth reviewing at this visit, including any routine or lifestyle steps."
    elif brief["inRangeTrends"]:
        summary = "Results stayed within range overall, though a gradual drift is worth keeping an eye on."
    else:
        summary = "Overall results look steady and well maintained since your last visit."
    questions: list[str] = []

    flat_changes = [c for items in brief["changesByPanel"].values() for c in items]
    seen_panels: set[str] = set()
    for c in flat_changes:
        if c.get("_triage") in {"critical", "actionable"}:
            panel = str(c.get("panel") or "Other Results")
            if panel not in seen_panels and len(questions) < 4:
                seen_panels.add(panel)
                questions.append(f"- My {c['test']} changed since my last test — is this of any concern?")
    if not questions and flat_changes:
        c = flat_changes[0]
        questions.append(f"- My {c['test']} changed since my last test — is this of any concern?")
    elif not questions and brief["inRangeTrends"]:
        t = brief["inRangeTrends"][0]
        questions.append(f"- My {t['test']} has drifted {t['direction']} within range — is that worth discussing?")

    if brief["unretested"] and len(questions) < 4:
        u = brief["unretested"][0]
        questions.append(f"- My {u['test']} was flagged {u['status']} on {u['date']} — should we recheck it?")
    if brief["hba1c"] and len(questions) < 4:
        questions.append("- My HbA1c differs from my home glucose average — is that difference of any concern?")
    if brief["homeMetricChanges"] and len(questions) < 4:
        h = brief["homeMetricChanges"][0]
        questions.append(f"- My average {h['metric']} shifted since last period — is this of any concern?")
    if not questions:
        questions.append("- Are there any routine checks to keep in mind before the next visit?")

    return "SUMMARY:\n" + summary + "\nQUESTIONS:\n" + "\n".join(questions[:4])


def stub_teacher(system_prompt: str, user_prompt: str, model: str, *, _facts: dict[str, Any], _task: str) -> str:
    del system_prompt, user_prompt, model
    return _stub_report_summary(_facts) if _task == "report_summary" else _stub_visit_prep(_facts)


def distill_one(
    example: dict[str, Any],
    *,
    teacher_fn: TeacherCallable,
    model: str,
    max_retries: int = 3,
) -> tuple[dict[str, Any] | None, dict[str, Any]]:
    task = str(example["task"])
    facts = example["facts"]
    base_prompt = _prompt_for(task, facts)
    sys_prompt = _system_prompt_for(task)
    user_prompt = base_prompt

    last_result: VerificationResult | None = None
    last_output = ""
    for attempt in range(1, max_retries + 1):
        output = teacher_fn(sys_prompt, user_prompt, model).strip()
        last_output = output
        res = verify_narrative(task, facts, output)
        last_result = res
        if res.ok:
            return (
                {
                    "example_id": example["example_id"],
                    "task": task,
                    "scenario": example.get("scenario", ""),
                    "split": example.get("split", ""),
                    "prompt": base_prompt,
                    "target": output,
                    "facts": facts,
                    "attempts": attempt,
                    "teacher_model": model,
                },
                {"example_id": example["example_id"], "accepted": True, "attempts": attempt},
            )
        feedback = ", ".join(res.issues)
        user_prompt = (
            f"{base_prompt}\n\n"
            f"Your previous draft failed automated checks: {feedback}.\n"
            "Rewrite cleanly fixing every issue above. Use ONLY numbers and dates from the brief, "
            "never name diagnoses/causes/treatments, and follow the exact output format."
        )

    return (
        None,
        {
            "example_id": example["example_id"],
            "accepted": False,
            "attempts": max_retries,
            "issues": list(last_result.issues) if last_result else ["no_result"],
            "last_output": last_output,
        },
    )


def _load_existing_ids(path: Path) -> set[str]:
    done: set[str] = set()
    if not path.exists():
        return done
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        try:
            row = json.loads(line)
            if "example_id" in row:
                done.add(str(row["example_id"]))
        except json.JSONDecodeError:
            continue
    return done


def distill_file(
    input_jsonl: Path,
    output_jsonl: Path,
    *,
    rejected_jsonl: Path | None = None,
    teacher_fn: TeacherCallable | None = None,
    model: str = "dry-run-stub",
    max_retries: int = 3,
    limit: int | None = None,
    dry_run: bool = False,
) -> dict[str, int]:
    output_jsonl.parent.mkdir(parents=True, exist_ok=True)
    completed = _load_existing_ids(output_jsonl)
    if rejected_jsonl is None:
        rejected_jsonl = output_jsonl.with_suffix(".rejected.jsonl")
    rejected_jsonl.parent.mkdir(parents=True, exist_ok=True)

    stats = {"seen": 0, "skipped_existing": 0, "accepted": 0, "rejected": 0}
    raw_lines = [line for line in input_jsonl.read_text(encoding="utf-8").splitlines() if line.strip()]
    if limit is not None:
        raw_lines = raw_lines[:limit]

    with output_jsonl.open("a", encoding="utf-8") as out_f, rejected_jsonl.open("a", encoding="utf-8") as rej_f:
        for line in raw_lines:
            example = json.loads(line)
            stats["seen"] += 1
            ex_id = str(example["example_id"])
            if ex_id in completed:
                stats["skipped_existing"] += 1
                continue

            if dry_run:
                fn: TeacherCallable = lambda sp, up, m, _ex=example: stub_teacher(
                    sp, up, m, _facts=_ex["facts"], _task=_ex["task"]
                )
            elif teacher_fn is not None:
                fn = teacher_fn
            else:
                raise ValueError("Provide teacher_fn or set dry_run=True.")

            accepted_row, meta = distill_one(example, teacher_fn=fn, model=model, max_retries=max_retries)
            if accepted_row is not None:
                out_f.write(json.dumps(accepted_row, ensure_ascii=False) + "\n")
                out_f.flush()
                completed.add(ex_id)
                stats["accepted"] += 1
            else:
                rej_f.write(json.dumps(meta, ensure_ascii=False) + "\n")
                rej_f.flush()
                stats["rejected"] += 1

    return stats


def distill_file_batched(
    input_jsonl: Path,
    output_jsonl: Path,
    *,
    batch_fn: BatchTeacherCallable,
    rejected_jsonl: Path | None = None,
    model: str = "codex",
    batch_size: int = 15,
    workers: int = 1,
    max_retries: int = 3,
    limit: int | None = None,
) -> dict[str, int]:
    output_jsonl.parent.mkdir(parents=True, exist_ok=True)
    completed = _load_existing_ids(output_jsonl)
    if rejected_jsonl is None:
        rejected_jsonl = output_jsonl.with_suffix(".rejected.jsonl")
    rejected_jsonl.parent.mkdir(parents=True, exist_ok=True)

    raw_lines = [line for line in input_jsonl.read_text(encoding="utf-8").splitlines() if line.strip()]
    if limit is not None:
        raw_lines = raw_lines[:limit]

    stats = {"seen": 0, "skipped_existing": 0, "accepted": 0, "rejected": 0, "batch_errors": 0}
    pending_by_task: dict[str, list[dict[str, Any]]] = {}
    for line in raw_lines:
        ex = json.loads(line)
        stats["seen"] += 1
        ex_id = str(ex["example_id"])
        if ex_id in completed:
            stats["skipped_existing"] += 1
            continue
        task = str(ex["task"])
        base_prompt = _prompt_for(task, ex["facts"])
        pending_by_task.setdefault(task, []).append(
            {
                "example": ex,
                "example_id": ex_id,
                "task": task,
                "base_prompt": base_prompt,
                "current_prompt": base_prompt,
                "attempts": 0,
                "issues": [],
                "last_output": "",
            }
        )

    write_lock = threading.Lock()
    with output_jsonl.open("a", encoding="utf-8") as out_f, rejected_jsonl.open("a", encoding="utf-8") as rej_f:
        for attempt in range(1, max_retries + 1):
            batches: list[tuple[str, list[dict[str, Any]]]] = []
            for task, rows in pending_by_task.items():
                for i in range(0, len(rows), max(1, batch_size)):
                    batches.append((task, rows[i : i + max(1, batch_size)]))
            if not batches:
                break

            next_pending: dict[str, list[dict[str, Any]]] = {}

            def _run_batch(task: str, chunk: list[dict[str, Any]]) -> tuple[str, list[dict[str, Any]], dict[str, str], str | None]:
                payload = [
                    {"example_id": r["example_id"], "prompt": r["current_prompt"]}
                    for r in chunk
                ]
                try:
                    return task, chunk, batch_fn(task, payload), None
                except Exception as exc:
                    return task, chunk, {}, str(exc)

            done_batches = 0
            total_batches = len(batches)
            with ThreadPoolExecutor(max_workers=max(1, workers)) as pool:
                futures = [pool.submit(_run_batch, task, chunk) for task, chunk in batches]
                for fut in as_completed(futures):
                    done_batches += 1
                    task, chunk, outputs, err = fut.result()
                    if err is not None:
                        stats["batch_errors"] += 1
                    for rec in chunk:
                        rec["attempts"] = attempt
                        ex_id = rec["example_id"]
                        output = outputs.get(ex_id, "").strip()
                        rec["last_output"] = output
                        if not output:
                            issues = [f"missing_output:{err[:120]}" if err else "missing_output"]
                            res_ok = False
                        else:
                            res = verify_narrative(task, rec["example"]["facts"], output)
                            issues = list(res.issues)
                            res_ok = res.ok

                        if res_ok:
                            ex = rec["example"]
                            accepted_row = {
                                "example_id": ex_id,
                                "task": task,
                                "scenario": ex.get("scenario", ""),
                                "split": ex.get("split", ""),
                                "prompt": rec["base_prompt"],
                                "target": output,
                                "facts": ex["facts"],
                                "attempts": attempt,
                                "teacher_model": model,
                            }
                            with write_lock:
                                out_f.write(json.dumps(accepted_row, ensure_ascii=False) + "\n")
                                out_f.flush()
                                completed.add(ex_id)
                                stats["accepted"] += 1
                        else:
                            rec["issues"] = issues
                            if attempt < max_retries:
                                feedback = ", ".join(issues)
                                rec["current_prompt"] = (
                                    f"{rec['base_prompt']}\n\n"
                                    f"Your previous draft failed automated checks: {feedback}.\n"
                                    "Rewrite cleanly fixing every issue above. Use ONLY numbers and dates from the brief, "
                                    "never name diagnoses/causes/treatments, and follow the exact output format."
                                )
                                next_pending.setdefault(task, []).append(rec)
                            else:
                                meta = {
                                    "example_id": ex_id,
                                    "accepted": False,
                                    "attempts": attempt,
                                    "issues": issues,
                                    "last_output": output,
                                }
                                with write_lock:
                                    rej_f.write(json.dumps(meta, ensure_ascii=False) + "\n")
                                    rej_f.flush()
                                    stats["rejected"] += 1
                    if done_batches % 5 == 0 or done_batches == total_batches:
                        print(
                            f"[distill-batch] attempt={attempt}/{max_retries} batches={done_batches}/{total_batches} "
                            f"accepted={stats['accepted']} rejected={stats['rejected']} errors={stats['batch_errors']}",
                            flush=True,
                        )
            pending_by_task = next_pending

    return stats


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--rejected", type=Path, default=None)
    parser.add_argument("--backend", choices=("openai", "codex"), default="openai")
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1/chat/completions")
    parser.add_argument("--model", default="qwen3.5-9b-q4")
    parser.add_argument("--api-key-env", default="TEACHER_API_KEY")
    parser.add_argument("--ssh-host", default="")
    parser.add_argument("--temperature", type=float, default=0.2)
    parser.add_argument("--max-retries", type=int, default=3)
    parser.add_argument("--batch-size", type=int, default=None)
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--reasoning-effort", default="low")
    parser.add_argument("--codex-bin", default="codex")
    parser.add_argument("--limit", type=int, default=None)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    if args.backend == "codex" and not args.dry_run:
        bs = args.batch_size if args.batch_size is not None else 15
        stats = distill_file_batched(
            args.input,
            args.output,
            rejected_jsonl=args.rejected,
            batch_fn=lambda task, items: call_codex_batch(
                task,
                items,
                reasoning_effort=args.reasoning_effort,
                codex_bin=args.codex_bin,
            ),
            model=f"codex:{args.reasoning_effort}",
            batch_size=bs,
            workers=args.workers,
            max_retries=args.max_retries,
            limit=args.limit,
        )
    else:
        api_key = os.environ.get(args.api_key_env, "") if args.api_key_env else ""
        teacher_fn: TeacherCallable | None = None
        if not args.dry_run:
            teacher_fn = lambda sp, up, m: call_openai_compatible(
                sp,
                up,
                m,
                endpoint=args.endpoint,
                api_key=api_key,
                ssh_host=args.ssh_host,
                temperature=args.temperature,
            )

        stats = distill_file(
            args.input,
            args.output,
            rejected_jsonl=args.rejected,
            teacher_fn=teacher_fn,
            model="dry-run-stub" if args.dry_run else args.model,
            max_retries=args.max_retries,
            limit=args.limit,
            dry_run=args.dry_run,
        )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
