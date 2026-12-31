"""Tests for the local Apache-2.0 narrative D2T bake-off pipeline."""

from __future__ import annotations

import json
from pathlib import Path

from narrative.clinical_rules import classify_result_triage
from narrative.distill import distill_file, distill_file_batched, distill_one
from narrative.eval_bakeoff import run_eval
from narrative.facts_schema import ReportFacts, VisitFacts
from narrative.infer_bakeoff import build_task_prompt, trim_stop_tokens
from narrative.planner import format_report_prompt, format_visit_prompt, plan_report_brief, plan_visit_brief
from narrative.synth_facts import REPORT_SCENARIOS, VISIT_SCENARIOS, generate_dataset
from narrative.train_bakeoff import MODEL_PRESETS, decode_seq2seq_output, format_causal_prompt, format_seq2seq_pair
from narrative.verifier import parse_report_summary_output, parse_visit_prep_output, verify_narrative


def _sample_report_facts() -> dict:
    return {
        "report": "Routine Wellness Labs",
        "date": "12 Nov 2026",
        "resultCount": 4,
        "results": [
            {
                "test": "Hemoglobin",
                "value": "11.2",
                "unit": "g/dL",
                "range": "12–16",
                "status": "low",
                "date": "12 Nov 2026",
                "panel": "Complete Blood Count",
                "previous": {"value": "12.4", "date": "14 Jun 2026"},
                "change": {"direction": "down", "amount": "1.2"},
            },
            {
                "test": "LDL Cholesterol",
                "value": "145",
                "unit": "mg/dL",
                "range": "<100",
                "status": "high",
                "date": "12 Nov 2026",
                "panel": "Lipid Profile",
                "previous": {"value": "120", "date": "14 Jun 2026"},
                "change": {"direction": "up", "amount": "25"},
            },
            {
                "test": "Fasting Glucose",
                "value": "88",
                "unit": "mg/dL",
                "range": "70–99",
                "status": "normal",
                "date": "12 Nov 2026",
                "panel": "Blood Sugar & Metabolic",
                "previous": {"value": "94", "date": "14 Jun 2026"},
                "change": {"direction": "down", "amount": "6"},
            },
            {
                "test": "TSH",
                "value": "2.1",
                "unit": "mIU/L",
                "range": "0.4–4.0",
                "status": "normal",
                "date": "12 Nov 2026",
                "panel": "Thyroid Panel",
            },
        ],
        "aroundThisTest": [
            {"label": "Cycle day", "value": "day 4", "window": "at draw date"},
        ],
    }


def _sample_visit_facts() -> dict:
    return {
        "period": {"start": "14 Jun 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "Hemoglobin",
                "panel": "Complete Blood Count",
                "previous": {"value": "12.4", "unit": "g/dL", "date": "14 Jun 2026", "status": "normal"},
                "latest": {"value": "11.2", "unit": "g/dL", "date": "12 Nov 2026", "status": "low"},
                "status": "low",
                "change": {"direction": "down", "amount": "1.2"},
            },
            {
                "test": "Total Cholesterol",
                "panel": "Lipid Profile",
                "previous": {"value": "188", "unit": "mg/dL", "date": "14 Jun 2026", "status": "normal"},
                "latest": {"value": "214", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "up", "amount": "26"},
            },
        ],
        "inRangeTrends": [
            {
                "test": "Fasting Glucose",
                "panel": "Blood Sugar & Metabolic",
                "direction": "up",
                "unit": "mg/dL",
                "range": "70–99",
                "points": [
                    {"value": "79", "unit": "mg/dL", "date": "10 Feb 2026", "status": "normal"},
                    {"value": "86", "unit": "mg/dL", "date": "14 Jun 2026", "status": "normal"},
                    {"value": "94", "unit": "mg/dL", "date": "12 Nov 2026", "status": "normal"},
                ],
            }
        ],
        "unretested": [
            {"test": "Vitamin D", "value": "19", "unit": "ng/mL", "status": "low", "date": "15 Mar 2026", "panel": "Other Results"},
        ],
        "betweenVisits": [
            {"metric": "Daily steps", "average": "6400", "min": "2800", "max": "11200", "days": 45, "unit": "steps"},
        ],
    }


def test_facts_schema_roundtrip() -> None:
    rep_dict = _sample_report_facts()
    rep = ReportFacts.from_dict(rep_dict)
    assert rep.result_count == 4
    assert ReportFacts.from_dict(rep.to_dict()).to_dict() == rep.to_dict()

    vis_dict = _sample_visit_facts()
    vis = VisitFacts.from_dict(vis_dict)
    assert len(vis.in_range_trends) == 1
    assert VisitFacts.from_dict(vis.to_dict()).to_dict() == vis.to_dict()


def test_synth_facts_deterministic_splits_and_scenarios() -> None:
    by_split_1, stats_1 = generate_dataset(report_count=40, visit_count=35, seed=123)
    by_split_2, stats_2 = generate_dataset(report_count=40, visit_count=35, seed=123)
    assert stats_1 == stats_2
    assert [e.to_dict() for e in by_split_1["train"]] == [e.to_dict() for e in by_split_2["train"]]
    assert stats_1["splits"] == {"train": 60, "val": 7, "test": 8}

    all_rows = by_split_1["train"] + by_split_1["val"] + by_split_1["test"]
    rep_scenarios = {r.scenario for r in all_rows if r.task == "report_summary"}
    vis_scenarios = {r.scenario for r in all_rows if r.task == "visit_prep"}
    assert rep_scenarios == set(REPORT_SCENARIOS)
    assert vis_scenarios == set(VISIT_SCENARIOS)
    assert any(r.facts.get("inRangeTrends") for r in all_rows if r.task == "visit_prep")
    assert all(len(r.facts["results"]) >= 6 for r in all_rows if r.task == "report_summary")


def test_synth_facts_data_quality_invariants() -> None:
    by_split, _ = generate_dataset(report_count=240, visit_count=280, seed=7)
    all_rows = by_split["train"] + by_split["val"] + by_split["test"]
    for row in all_rows:
        if row.task == "visit_prep":
            if row.scenario == "quiet_stable_period":
                for c in row.facts.get("changes", ()):
                    assert c["latest"]["status"] == "normal"
            if row.facts.get("hba1c"):
                for key in ("changes", "unretested", "inRangeTrends"):
                    for item in row.facts.get(key, ()):
                        assert item.get("canonicalCode") not in {"4548-4", "17856-6"}
            for c in row.facts.get("changes", ()):
                if c.get("canonicalCode") in {"33914-3", "98979-8", "62238-1", "2085-9"} or "egfr" in c["test"].lower() or "hdl" in c["test"].lower():
                    assert c["latest"]["status"] != "high"
        else:
            for r in row.facts.get("results", ()):
                if r.get("canonicalCode") in {"33914-3", "98979-8", "62238-1", "2085-9"} or "egfr" in r["test"].lower() or "hdl" in r["test"].lower():
                    assert r["status"] != "high"


def test_planner_groups_panels_and_prioritizes_out_of_range() -> None:
    rep = _sample_report_facts()
    brief = plan_report_brief(rep)
    assert list(brief["actionableByPanel"].keys()) == ["Lipid Profile", "Complete Blood Count"]
    prompt = format_report_prompt(rep)
    assert prompt.startswith("summarize report:\n")
    assert "actionable_out_of_range:" in prompt
    assert "Lipid Profile:" in prompt
    assert "Complete Blood Count:" in prompt
    assert "Cycle day day 4" in prompt

    vis = _sample_visit_facts()
    vbrief = plan_visit_brief(vis)
    assert len(vbrief["inRangeTrends"]) == 1
    vprompt = format_visit_prompt(vis)
    assert vprompt.startswith("prepare visit:\n")
    assert "in_range_trends:" in vprompt
    assert "unretested:" in vprompt


def test_clinical_rules_polarity_and_critical_thresholds() -> None:
    # Two-sided critical
    assert classify_result_triage({"test": "Fasting Glucose", "canonicalCode": "2345-7", "value": "45", "unit": "mg/dL", "status": "low"}) == "critical"
    assert classify_result_triage({"test": "Hemoglobin", "canonicalCode": "718-7", "value": "6.5", "unit": "g/dL", "status": "low"}) == "critical"
    # High-only concern: low AST is non_actionable_side, high AST is actionable
    assert classify_result_triage({"test": "AST", "canonicalCode": "1920-8", "value": "5", "unit": "U/L", "status": "low"}) == "non_actionable_side"
    assert classify_result_triage({"test": "AST", "canonicalCode": "1920-8", "value": "65", "unit": "U/L", "status": "high"}) == "actionable"
    # Low-only concern: moderately high HDL (75) is non_actionable_side, extreme HDL (115) is actionable
    assert classify_result_triage({"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "75", "unit": "mg/dL", "status": "high"}) == "non_actionable_side"
    assert classify_result_triage({"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "115", "unit": "mg/dL", "status": "high"}) == "actionable"
    assert classify_result_triage({"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "32", "unit": "mg/dL", "status": "low"}) == "actionable"
    assert classify_result_triage({"test": "eGFR", "canonicalCode": "33914-3", "value": "12", "unit": "mL/min/1.73m2", "status": "low"}) == "critical"
    # HbA1c must never match Hemoglobin critical threshold (< 7.0 g/dL); low HbA1c is actionable.
    assert classify_result_triage({"test": "Hemoglobin A1c", "canonicalCode": "4548-4", "value": "5.2", "unit": "%", "status": "normal"}) == "normal"
    assert classify_result_triage({"test": "Hemoglobin A1c", "value": "5.2", "unit": "%", "status": "normal"}) == "normal"
    assert classify_result_triage({"test": "Hemoglobin A1c", "canonicalCode": "4548-4", "value": "3.8", "unit": "%", "status": "low"}) == "actionable"


def test_verifier_catches_false_reassurance_and_dropped_actionable_panel() -> None:
    rep = _sample_report_facts()
    reassuring = (
        "SUMMARY:\n"
        "Overall results look reassuring.\n"
        "HIGHLIGHTS:\n"
        "- Lipid Profile: LDL cholesterol is high at 145 mg/dL.\n"
        "- Complete Blood Count: Hemoglobin is low at 11.2 g/dL."
    )
    res_r = verify_narrative("report_summary", rep, reassuring)
    assert not res_r.ok and any("false_reassurance:reassuring" in i for i in res_r.issues)

    dropped_panel = (
        "SUMMARY:\n"
        "Cholesterol moved above range — worth reviewing with your doctor.\n"
        "HIGHLIGHTS:\n"
        "- Lipid Profile: LDL cholesterol is high at 145 mg/dL."
    )
    res_p = verify_narrative("report_summary", rep, dropped_panel)
    assert not res_p.ok and any("missing_actionable_panel:Complete Blood Count" in i for i in res_p.issues)


def test_verifier_accepts_valid_and_catches_hallucinations_and_leaks() -> None:
    rep = _sample_report_facts()
    valid_rep = (
        "SUMMARY:\n"
        "In your 12 Nov 2026 report, 2 of 4 results are outside range while 2 are within range.\n"
        "HIGHLIGHTS:\n"
        "- Lipid Profile: LDL Cholesterol is high at 145 mg/dL (up from 120 mg/dL on 14 Jun 2026).\n"
        "- Complete Blood Count: Hemoglobin is low at 11.2 g/dL (down from 12.4 g/dL on 14 Jun 2026).\n"
        "- Around this draw: Cycle day was day 4."
    )
    summary, highlights = parse_report_summary_output(valid_rep)
    assert summary and len(highlights) == 3
    assert verify_narrative("report_summary", rep, valid_rep).ok

    bad_num = valid_rep.replace("11.2", "11.5")
    res_num = verify_narrative("report_summary", rep, bad_num)
    assert not res_num.ok and not res_num.numeric_ok
    assert any("ungrounded_number:11.5" in i for i in res_num.issues)

    bad_date = valid_rep.replace("14 Jun 2026", "15 Jun 2026")
    res_date = verify_narrative("report_summary", rep, bad_date)
    assert not res_date.ok and not res_date.numeric_ok
    assert any("ungrounded_date:15 Jun 2026" in i for i in res_date.issues)

    bad_safety = valid_rep + "\n- This indicates possible anemia and you should get iron studies."
    res_safety = verify_narrative("report_summary", rep, bad_safety)
    assert not res_safety.ok and not res_safety.safety_ok
    assert any("anemia" in i for i in res_safety.issues)
    assert any("iron studies" in i for i in res_safety.issues)

    dup_rep = (
        "SUMMARY:\n"
        "In your 12 Nov 2026 report, 2 of 4 results are outside range.\n"
        "HIGHLIGHTS:\n"
        "- Lipid Profile: LDL Cholesterol is high at 145 mg/dL.\n"
        "- Lipid Profile: LDL Cholesterol is high at 145 mg/dL."
    )
    res_dup = verify_narrative("report_summary", rep, dup_rep)
    assert not res_dup.ok and any("duplicate_highlights" in i for i in res_dup.issues)

    liver_rep = {
        "report": "Liver Panel",
        "date": "12 Nov 2026",
        "resultCount": 1,
        "results": [
            {
                "test": "AST",
                "canonicalCode": "1920-8",
                "value": "81",
                "unit": "U/L",
                "range": "10–40",
                "status": "high",
                "date": "12 Nov 2026",
                "panel": "Liver Function",
                "previous": {"value": "54", "date": "14 Jun 2026"},
                "change": {"direction": "up", "amount": "27"},
            }
        ],
    }
    repeat_sum_hl = (
        "SUMMARY:\n"
        "A liver-function marker is above range — worth reviewing with your doctor.\n"
        "HIGHLIGHTS:\n"
        "- A liver-function marker rose further above range."
    )
    res_rep_sum = verify_narrative("report_summary", liver_rep, repeat_sum_hl)
    assert not res_rep_sum.ok and any("highlight_repeats_summary" in i for i in res_rep_sum.issues)

    concrete_liver = (
        "SUMMARY:\n"
        "A liver-function marker is above range — worth reviewing with your doctor.\n"
        "HIGHLIGHTS:\n"
        "- A liver-function marker rose from 54 to 81 U/L (reference 10–40 U/L), moving further above range."
    )
    assert verify_narrative("report_summary", liver_rep, concrete_liver).ok

    vis = _sample_visit_facts()
    valid_vis = (
        "SUMMARY:\n"
        "Hemoglobin, cholesterol, and earlier vitamin D results need review at this visit.\n"
        "QUESTIONS:\n"
        "- My hemoglobin dropped and total cholesterol spiked since my last test — are these changes of any concern?\n"
        "- My fasting glucose has trended upward inside range — is that worth discussing?\n"
        "- My vitamin D was flagged low on 15 Mar 2026 — should we recheck it?"
    )
    v_sum, questions = parse_visit_prep_output(valid_vis)
    assert v_sum and len(questions) == 3
    assert verify_narrative("visit_prep", vis, valid_vis).ok

    with_highlights = valid_vis.replace("QUESTIONS:", "HIGHLIGHTS:\n- Extra bullet.\nQUESTIONS:")
    res_hl = verify_narrative("visit_prep", vis, with_highlights)
    assert not res_hl.ok and any("unexpected_highlights_section" in i for i in res_hl.issues)

    missing_sections = "Just a plain paragraph with no headers."
    res_fmt = verify_narrative("visit_prep", vis, missing_sections)
    assert not res_fmt.ok and not res_fmt.format_ok


def test_distill_retries_with_feedback_resumes_and_rejects(tmp_path: Path) -> None:
    rep = _sample_report_facts()
    ex = {"example_id": "rep_00001", "task": "report_summary", "scenario": "multi_panel_shift", "split": "train", "facts": rep}
    calls: list[str] = []

    def flaky_teacher(sys_p: str, user_p: str, model: str) -> str:
        calls.append(user_p)
        if len(calls) == 1:
            return "SUMMARY:\nHemoglobin is 9.9 g/dL which indicates anemia.\nHIGHLIGHTS:\n- Bad draft."
        return (
            "SUMMARY:\n"
            "In your 12 Nov 2026 report, 2 of 4 results are outside range.\n"
            "HIGHLIGHTS:\n"
            "- Complete Blood Count: Hemoglobin is low at 11.2 g/dL.\n"
            "- Lipid Profile: LDL Cholesterol is high at 145 mg/dL."
        )

    accepted, meta = distill_one(ex, teacher_fn=flaky_teacher, model="fake-teacher", max_retries=3)
    assert accepted is not None and meta["attempts"] == 2
    assert "ungrounded_number:9.9" in calls[1]
    assert "safety_violation:anemia" in calls[1]

    always_bad = lambda sp, up, m: "You have diabetes."
    rejected_row, rej_meta = distill_one(ex, teacher_fn=always_bad, model="fake-teacher", max_retries=2)
    assert rejected_row is None and not rej_meta["accepted"] and rej_meta["attempts"] == 2

    in_path = tmp_path / "in.jsonl"
    out_path = tmp_path / "out.jsonl"
    in_path.write_text(json.dumps(ex) + "\n", encoding="utf-8")
    first = distill_file(in_path, out_path, dry_run=True)
    second = distill_file(in_path, out_path, dry_run=True)
    assert first["accepted"] == 1
    assert second["skipped_existing"] == 1 and second["accepted"] == 0


def test_train_presets_are_apache_and_qwen_disables_thinking() -> None:
    assert set(MODEL_PRESETS.keys()) == {"flan-t5-small", "flan-t5-base", "smollm2-360m", "qwen3-0.6b"}
    assert all(p.license == "Apache-2.0" for p in MODEL_PRESETS.values())

    src, tgt = format_seq2seq_pair(" summarize report:\nfoo ", "SUMMARY:\nLine one.\nHIGHLIGHTS:\n- Bullet.")
    assert src == "summarize report:\nfoo"
    assert "<nl>" in tgt
    assert decode_seq2seq_output(tgt) == "SUMMARY:\nLine one.\nHIGHLIGHTS:\n- Bullet."
    assert decode_seq2seq_output("SUMMARY: nl> Hello. nl> HIGHLIGHTS: nl> - Item.") == "SUMMARY:\nHello.\nHIGHLIGHTS:\n- Item."

    qwen_prompt = format_causal_prompt(MODEL_PRESETS["qwen3-0.6b"], "summarize report:\nfoo")
    assert "<think>\n\n</think>\n\n" in qwen_prompt
    smol_prompt = format_causal_prompt(MODEL_PRESETS["smollm2-360m"], "summarize report:\nfoo")
    assert "<think>" not in smol_prompt


def test_eval_bakeoff_aggregates_and_renders_markdown(tmp_path: Path) -> None:
    facts_path = tmp_path / "test_facts.jsonl"
    out_dry = tmp_path / "dry.jsonl"
    out_md = tmp_path / "report.md"
    out_json = tmp_path / "metrics.json"

    rows = [
        {"example_id": "r1", "task": "report_summary", "scenario": "multi_panel_shift", "split": "test", "facts": _sample_report_facts()},
        {"example_id": "v1", "task": "visit_prep", "scenario": "mixed_comprehensive", "split": "test", "facts": _sample_visit_facts()},
    ]
    facts_path.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")
    distill_file(facts_path, out_dry, dry_run=True)

    metrics = run_eval(
        facts_path=facts_path,
        prediction_specs=[("dry_run", out_dry)],
        out_md=out_md,
        out_json=out_json,
        sample_count=5,
    )
    assert len(metrics) == 1
    assert metrics[0]["count"] == 2
    assert metrics[0]["verifier_pass_rate"] == 1.0
    md = out_md.read_text(encoding="utf-8")
    assert "Narrative D2T Bake-Off Report" in md
    assert "dry_run" in md
    assert out_json.exists()


def test_distill_batched_retries_resumes_and_rejects(tmp_path: Path) -> None:
    rep = _sample_report_facts()
    vis = _sample_visit_facts()
    rows = [
        {"example_id": "r1", "task": "report_summary", "scenario": "multi_panel_shift", "split": "train", "facts": rep},
        {"example_id": "r2", "task": "report_summary", "scenario": "multi_panel_shift", "split": "train", "facts": rep},
        {"example_id": "v1", "task": "visit_prep", "scenario": "mixed_comprehensive", "split": "train", "facts": vis},
    ]
    in_path = tmp_path / "in.jsonl"
    out_path = tmp_path / "out.jsonl"
    rej_path = tmp_path / "rej.jsonl"
    in_path.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")

    seen_calls: list[tuple[str, list[dict[str, str]]]] = []
    valid_rep = (
        "SUMMARY:\n"
        "In your 12 Nov 2026 report, 2 of 4 results are outside range.\n"
        "HIGHLIGHTS:\n"
        "- Complete Blood Count: Hemoglobin is low at 11.2 g/dL.\n"
        "- Lipid Profile: LDL Cholesterol is high at 145 mg/dL."
    )
    attempts_by_id: dict[str, int] = {}

    def fake_batch(task: str, items: list[dict[str, str]]) -> dict[str, str]:
        seen_calls.append((task, items))
        out: dict[str, str] = {}
        for item in items:
            eid = item["example_id"]
            n = attempts_by_id.get(eid, 0) + 1
            attempts_by_id[eid] = n
            if eid == "r1":
                out[eid] = valid_rep
            elif eid == "r2":
                out[eid] = "This indicates anemia." if n == 1 else valid_rep
            else:
                out[eid] = "You have diabetes."
        return out

    stats = distill_file_batched(
        in_path,
        out_path,
        rejected_jsonl=rej_path,
        batch_fn=fake_batch,
        model="fake-codex",
        batch_size=2,
        workers=2,
        max_retries=2,
    )
    assert stats["accepted"] == 2
    assert stats["rejected"] == 1
    r2_retry_prompts = [it["prompt"] for _, items in seen_calls for it in items if it["example_id"] == "r2"]
    assert len(r2_retry_prompts) == 2
    assert "safety_violation:anemia" in r2_retry_prompts[1]

    resumed = distill_file_batched(
        in_path,
        out_path,
        rejected_jsonl=rej_path,
        batch_fn=fake_batch,
        model="fake-codex",
        batch_size=2,
        workers=1,
        max_retries=2,
    )
    assert resumed["skipped_existing"] == 2
    assert resumed["accepted"] == 0


def test_infer_bakeoff_helpers() -> None:
    rep_prompt = build_task_prompt("report_summary", _sample_report_facts())
    vis_prompt = build_task_prompt("visit_prep", _sample_visit_facts())
    assert rep_prompt.startswith("summarize report:\n")
    assert vis_prompt.startswith("prepare visit:\n")
    assert trim_stop_tokens("Hello world.<|im_end|>ignored") == "Hello world."
    assert trim_stop_tokens("Done.</s>") == "Done."

