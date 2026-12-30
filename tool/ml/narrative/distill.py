"""Teacher distillation client with deterministic verifier gating and retry feedback."""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Callable

from narrative.planner import format_report_prompt, format_visit_prompt, plan_report_brief, plan_visit_brief
from narrative.verifier import VerificationResult, verify_narrative

REPORT_SYSTEM_PROMPT = (
    "You write concise, plain-language summaries of personal lab reports for patients. "
    "Rules:\n"
    "- Output ONE single paragraph of 2 to 5 sentences (under 140 words). No bullets, no markdown headings.\n"
    "- Group related out-of-range tests by panel when multiple markers are listed.\n"
    "- Copy EVERY number, unit, and date EXACTLY from the provided brief. Do NOT invent or round numbers.\n"
    "- Mention any around-draw context naturally if provided.\n"
    "- NEVER name a diagnosis, condition, disease, cause, deficiency, treatment, medication, supplement, "
    "or recommend ordering additional tests. State only observations in calm, neutral language."
)

VISIT_SYSTEM_PROMPT = (
    "You help patients prepare neutral briefings and questions for a doctor visit. "
    "Rules:\n"
    "- Output EXACTLY two sections:\n"
    "OVERVIEW:\n"
    "<2 to 4 plain-language sentences under 110 words summarizing the notable changes, "
    "in-range drifts, unretested results, and between-visit context.>\n"
    "QUESTIONS:\n"
    "<1 to 5 neutral questions, one per line, each ending with a question mark '?', "
    "merging related tests in the same panel into one clear question when appropriate.>\n"
    "- Copy EVERY number, unit, and date EXACTLY from the provided brief. Do NOT invent or round numbers.\n"
    "- NEVER name a diagnosis, condition, disease, cause, deficiency, treatment, medication, supplement, "
    "or suggest ordering specific tests. Ask only neutral questions like 'Is this change of any concern?' "
    "or 'Is it worth rechecking this at this visit?'."
)

TeacherCallable = Callable[[str, str, str], str]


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


def _stub_report_summary(facts: dict[str, Any]) -> str:
    brief = plan_report_brief(facts)
    total = brief["resultCount"]
    oor = brief["outOfRangeCount"]
    if oor == 0:
        sentences = [
            f"All {total} results from your {brief['date']} report are within their reference ranges.",
            "No values were flagged as low, high, or abnormal.",
        ]
    else:
        items = [r for panel_items in brief["outOfRangeByPanel"].values() for r in panel_items][:3]
        parts = []
        for r in items:
            unit = f" {r['unit']}" if r.get("unit") else ""
            parts.append(f"{r['test']} ({r['value']}{unit}, {r['status']})")
        sentences = [
            f"In your {brief['date']} report, {oor} of {total} results are outside the reference range: {', '.join(parts)}.",
            f"Your remaining {brief['inRangeCount']} results stayed within range."
            if brief["inRangeCount"] > 0
            else "Review these flagged results with your clinician.",
        ]
    if brief["aroundThisTest"]:
        ctx = brief["aroundThisTest"][0]
        sentences.append(f"Around this draw, {ctx['label']} was {ctx['value']}.")
    return " ".join(sentences)


def _stub_visit_prep(facts: dict[str, Any]) -> str:
    brief = plan_visit_brief(facts)
    overview_sents = [
        f"This briefing covers the period from {brief['periodStart']} to {brief['periodEnd']}."
    ]
    questions: list[str] = []

    flat_changes = [c for items in brief["changesByPanel"].values() for c in items]
    if flat_changes:
        c = flat_changes[0]
        prev = c["previous"]
        lat = c["latest"]
        p_u = f" {prev['unit']}" if prev.get("unit") else ""
        l_u = f" {lat['unit']}" if lat.get("unit") else ""
        overview_sents.append(
            f"{c['test']} moved from {prev['value']}{p_u} on {prev['date']} to {lat['value']}{l_u} on {lat['date']}."
        )
        questions.append(
            f"My {c['test']} changed from {prev['value']}{p_u} on {prev['date']} to {lat['value']}{l_u} on {lat['date']}. Is this change of any concern?"
        )
    elif brief["inRangeTrends"]:
        t = brief["inRangeTrends"][0]
        pts = t["points"]
        overview_sents.append(
            f"{t['test']} stayed in range while moving {t['direction']} from {pts[0]['value']} to {pts[-1]['value']}."
        )
        questions.append(
            f"My {t['test']} stayed in range but moved from {pts[0]['value']} on {pts[0]['date']} to {pts[-1]['value']} on {pts[-1]['date']}. Is that pattern worth discussing?"
        )
    else:
        overview_sents.append("No major out-of-range lab changes were recorded in this period.")

    if brief["unretested"]:
        u = brief["unretested"][0]
        unit = f" {u['unit']}" if u.get("unit") else ""
        questions.append(
            f"My {u['test']} was {u['value']}{unit} ({u['status']}) on {u['date']} and has not been retested since. Is it time to recheck it?"
        )
    if brief["hba1c"]:
        a = brief["hba1c"]
        questions.append(
            f"My HbA1c of {a['hba1cPercent']}% on {a['date']} corresponds to {a['estimatedAverageGlucose']} {a['glucoseUnit']}, while home readings averaged {a['homeAverageGlucose']} {a['glucoseUnit']}. Is this difference of any concern?"
        )
    if brief["homeMetricChanges"]:
        h = brief["homeMetricChanges"][0]
        unit = f" {h['unit']}" if h.get("unit") else ""
        questions.append(
            f"My average {h['metric']} went from {h['previousAverage']}{unit} to {h['currentAverage']}{unit}. Is this shift of any concern?"
        )
    if not questions:
        questions.append("Are there any routine checks to keep in mind before the next visit?")

    return "OVERVIEW:\n" + " ".join(overview_sents) + "\nQUESTIONS:\n" + "\n".join(questions[:5])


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


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--rejected", type=Path, default=None)
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1/chat/completions")
    parser.add_argument("--model", default="qwen3.5-9b-q4")
    parser.add_argument("--api-key-env", default="TEACHER_API_KEY")
    parser.add_argument("--ssh-host", default="")
    parser.add_argument("--temperature", type=float, default=0.2)
    parser.add_argument("--max-retries", type=int, default=3)
    parser.add_argument("--limit", type=int, default=None)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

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
