"""Behavioral tests for the audience-aware Reiter & Dale pyrealb NLG pipeline."""

from __future__ import annotations

from pyrealb import Q, S, loadEn

from narrative.nlg import generate_narrative, generate_report_narrative, generate_visit_narrative
from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    METRIC_GLOSS_BY_CODE,
    METRIC_GLOSS_BY_NAME,
    MedlinePlusIndex,
    load_medlineplus_index,
)
from narrative.nlg.connectors import (
    CONNECTOR_BUILDERS,
    QUESTION_STEM_BUILDERS,
    select_connector,
    select_question_stem,
)
from narrative.nlg.microplanner import cluster_by_severity_and_cause, plan_visit_clusters
from narrative.nlg.normalizer import (
    determine_report_content,
    determine_visit_content,
    normalize_observation,
)
from narrative.nlg.realizer import _build_np_from_spec
from narrative.nlg.schema import (
    Audience,
    CausalityDirection,
    CauseId,
    Certainty,
    SentenceLengthBudget,
    Severity,
)
from narrative.synth_facts import REPORT_SCENARIOS, VISIT_SCENARIOS, generate_dataset
from narrative.verifier import _check_safety, verify_narrative


def _obs(
    name: str,
    code: str,
    value: str,
    unit: str,
    status: str,
    panel: str,
    *,
    range_text: str = "",
    previous: dict | None = None,
    change: dict | None = None,
) -> dict:
    item: dict = {
        "test": name,
        "canonicalCode": code,
        "value": value,
        "unit": unit,
        "status": status,
        "panel": panel,
        "date": "12 Nov 2026",
    }
    if range_text:
        item["range"] = range_text
    if previous is not None:
        item["previous"] = previous
    if change is not None:
        item["change"] = change
    return item


def test_stage1_normalization_thresholds_and_polarity() -> None:
    crit_glc = normalize_observation(_obs("Fasting Glucose", "2345-7", "44", "mg/dL", "low", "Blood Sugar & Metabolic"))
    assert crit_glc.severity == Severity.CRITICAL

    low_ast = normalize_observation(_obs("AST", "1920-8", "5", "U/L", "low", "Liver Function"))
    assert low_ast.severity == Severity.NON_ACTIONABLE

    mod_hdl = normalize_observation(_obs("HDL Cholesterol", "2085-9", "75", "mg/dL", "high", "Lipid Profile"))
    assert mod_hdl.severity == Severity.NON_ACTIONABLE

    ext_hdl = normalize_observation(_obs("HDL Cholesterol", "2085-9", "115", "mg/dL", "high", "Lipid Profile"))
    assert ext_hdl.severity == Severity.OUTSIDE

    a1c = normalize_observation(_obs("Hemoglobin A1c", "4548-4", "5.2", "%", "normal", "Blood Sugar & Metabolic"))
    assert a1c.severity == Severity.NORMAL

    low_a1c = normalize_observation(_obs("Hemoglobin A1c", "4548-4", "3.8", "%", "low", "Blood Sugar & Metabolic"))
    assert low_a1c.severity == Severity.NON_ACTIONABLE


def test_stage2_collapses_normal_observations() -> None:
    facts = {
        "report": "Annual Check",
        "date": "12 Nov 2026",
        "resultCount": 4,
        "results": [
            _obs("ALT", "1742-6", "72", "U/L", "high", "Liver Function", range_text="7–55"),
            _obs("Fasting Glucose", "2345-7", "86", "mg/dL", "normal", "Blood Sugar & Metabolic", range_text="70–99"),
            _obs("TSH", "3016-3", "2.0", "uIU/mL", "normal", "Thyroid Panel", range_text="0.4–4"),
            _obs(
                "LDL Cholesterol",
                "13457-7",
                "88",
                "mg/dL",
                "normal",
                "Lipid Profile",
                range_text="<99",
                previous={"value": "124", "date": "14 Jun 2026", "status": "high"},
            ),
        ],
    }
    plan = determine_report_content(facts)
    assert plan.normal_count == 3
    assert not plan.all_normal_flag
    assert [o.name for o in plan.outside_observations] == ["ALT"]
    assert [o.name for o in plan.improved_to_normal] == ["LDL Cholesterol"]

    normal_only = {
        "report": "Wellness",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("TSH", "3016-3", "2.0", "uIU/mL", "normal", "Thyroid Panel"),
            _obs("ALT", "1742-6", "24", "U/L", "normal", "Liver Function"),
        ],
    }
    nplan = determine_report_content(normal_only)
    assert nplan.all_normal_flag
    assert nplan.normal_count == 2
    assert not nplan.outside_observations and not nplan.critical_observations


def test_stage3_greedy_set_cover_prevents_multi_cause_duplication() -> None:
    glyc_obs = [
        normalize_observation(_obs("Urine Glucose", "5792-7", "Trace", "", "abnormal", "Urine Analysis")),
        normalize_observation(_obs("Fasting Glucose", "2345-7", "132", "mg/dL", "high", "Blood Sugar & Metabolic")),
        normalize_observation(_obs("Hemoglobin A1c", "4548-4", "6.4", "%", "high", "Blood Sugar & Metabolic")),
    ]
    glyc_clusters = cluster_by_severity_and_cause(glyc_obs, severity=Severity.OUTSIDE)
    assert len(glyc_clusters) == 1
    assert glyc_clusters[0].cause_id == CauseId.GLYCEMIC_CONTROL
    assert {o.name for o in glyc_clusters[0].all_observations} == {
        "Urine Glucose",
        "Fasting Glucose",
        "Hemoglobin A1c",
    }

    renal_obs = [
        normalize_observation(_obs("Potassium", "2823-3", "5.5", "mmol/L", "high", "Kidney Function")),
        normalize_observation(_obs("Creatinine", "2160-0", "1.7", "mg/dL", "high", "Kidney Function")),
        normalize_observation(_obs("eGFR", "33914-3", "46", "mL/min/1.73m2", "low", "Kidney Function")),
    ]
    renal_clusters = cluster_by_severity_and_cause(renal_obs, severity=Severity.OUTSIDE)
    assert len(renal_clusters) == 1
    assert renal_clusters[0].cause_id == CauseId.RENAL_FILTRATION
    assert len(renal_clusters[0].all_observations) == 3

    solo_k = [normalize_observation(_obs("Potassium", "2823-3", "5.5", "mmol/L", "high", "Electrolytes"))]
    solo_clusters = cluster_by_severity_and_cause(solo_k, severity=Severity.OUTSIDE)
    assert len(solo_clusters) == 1
    assert solo_clusters[0].cause_id == CauseId.ELECTROLYTE_FLUID


def test_stage3_mixed_severities_stay_strictly_isolated() -> None:
    facts = {
        "report": "BMP",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("Potassium", "2823-3", "6.4", "mmol/L", "high", "Kidney Function", range_text="3.5–5.1"),
            _obs("Creatinine", "2160-0", "1.8", "mg/dL", "high", "Kidney Function", range_text="0.6–1.3"),
        ],
    }
    out = generate_report_narrative(facts)
    assert verify_narrative("report_summary", facts, out).ok, out
    lines = out.splitlines()
    assert "Urgent doctor consultation" in lines[1]
    highlights = [ln for ln in lines if ln.startswith("- ")]
    assert len(highlights) == 2
    assert "Potassium" in highlights[0] and "critically high" in highlights[0]
    assert "Creatinine" in highlights[1] and "critically" not in highlights[1]


def test_stage3_opposite_direction_bucketing_in_single_sentence() -> None:
    facts = {
        "report": "Lipid & Renal & Thyroid",
        "date": "12 Nov 2026",
        "resultCount": 6,
        "results": [
            _obs("LDL Cholesterol", "13457-7", "158", "mg/dL", "high", "Lipid Profile", range_text="<99"),
            _obs("HDL Cholesterol", "2085-9", "32", "mg/dL", "low", "Lipid Profile", range_text="40–100"),
            _obs("Creatinine", "2160-0", "1.8", "mg/dL", "high", "Kidney Function", range_text="0.6–1.3"),
            _obs("eGFR", "33914-3", "45", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150"),
            _obs("TSH", "3016-3", "7.2", "uIU/mL", "high", "Thyroid Panel", range_text="0.4–4"),
            _obs("Free T4", "3024-7", "0.5", "ng/dL", "low", "Thyroid Panel", range_text="0.8–1.8"),
        ],
    }
    out = generate_report_narrative(facts)
    assert verify_narrative("report_summary", facts, out).ok, out
    assert "above range while" in out and "below range" in out
    # Front-framed topic connectors rotate across multi-metric clusters
    highlights = [ln for ln in out.splitlines() if ln.startswith("- ")]
    openers = {ln.split(",", 1)[0] for ln in highlights}
    assert len(openers) == 3


def test_medlineplus_index_correlations_and_word_boundaries() -> None:
    idx = load_medlineplus_index()
    assert idx.page_id_for("2093-3") == "cholesterol-levels"
    assert idx.are_correlated("2093-3", "13457-7")
    assert idx.are_correlated("2093-3", "2085-9")
    assert idx.are_correlated("2823-3", "2951-2")
    assert idx.are_correlated("2160-0", "33914-3")

    fake_idx = MedlinePlusIndex(
        {
            "loinc": {"9999-1": "fake-page"},
            "pages": {
                "fake-page": {
                    "title": "Fake Test",
                    "whatIsIt": "Checked for general health during a fasting visit.",
                    "usedFor": "",
                    "resultsMean": "",
                }
            },
        }
    )
    assert not fake_idx.page_mentions_code("9999-1", "1742-6")
    assert not fake_idx.page_mentions_code("9999-1", "1920-8")
    assert CauseId.HEPATIC_FUNCTION not in fake_idx.infer_causes_from_medlineplus("9999-1")


def test_registry_glosses_connectors_and_stems_are_safe_and_complete() -> None:
    loadEn()
    # Every CauseSpec and front-framed layperson connector must be lexicon-clean and safety-clean.
    for builder in CONNECTOR_BUILDERS:
        for cid in CauseId:
            if cid in builder.excluded_causes:
                continue
            spec = CAUSE_REGISTRY[cid].domain_np_spec
            phrase = S(builder.build(lambda s=spec: _build_np_from_spec(s)).a(","), Q("markers are high")).realize()
            assert "[[" not in phrase, f"Missing lexicon entry in {builder.id} / {cid}: {phrase}"
            issues = _check_safety(phrase)
            assert not issues, f"Safety violation in {builder.id} / {cid}: {phrase} -> {issues}"
        sum_phrase = S(_build_np_from_spec(CAUSE_REGISTRY[CauseId.URINARY_FINDINGS].summary_np_spec), Q("are outside range")).realize()
        assert "[[" not in sum_phrase

    for cid in CauseId:
        sum_phrase = S(_build_np_from_spec(CAUSE_REGISTRY[cid].summary_np_spec), Q("are outside range")).realize()
        assert "[[" not in sum_phrase, f"Missing lexicon entry in summary NP {cid}: {sum_phrase}"
        assert not _check_safety(sum_phrase), f"Safety violation in summary NP {cid}: {sum_phrase}"

    for gloss in set(METRIC_GLOSS_BY_CODE.values()) | set(METRIC_GLOSS_BY_NAME.values()):
        assert not _check_safety(gloss), f"Safety violation in metric gloss: {gloss}"

    for stem in QUESTION_STEM_BUILDERS:
        for tail in (stem.singular_tail, stem.plural_tail):
            assert not _check_safety(tail), f"Safety violation in question stem {stem.id}: {tail}"

    # Rotation across 3 consecutive multi-metric clusters gives 3 distinct topic frames.
    frame_ids = [
        select_connector(
            CausalityDirection.DOMAIN_TO_OBSERVATION,
            Certainty.HIGH,
            SentenceLengthBudget.MEDIUM,
            i,
            audience=Audience.LAYPERSON,
            cause_id=CauseId.RENAL_FILTRATION,
        ).id
        for i in range(3)
    ]
    assert len(set(frame_ids)) == 3

    # Rotation across 3 consecutive outside-range visit questions gives 3 distinct stems.
    stem_ids = [
        select_question_stem(Severity.OUTSIDE, is_unretested=False, is_plural=False, cluster_index=i)[0].id
        for i in range(3)
    ]
    assert len(set(stem_ids)) == 3


def test_audience_separation_layperson_reports_vs_doctor_questions() -> None:
    report_facts = {
        "report": "Annual Check",
        "date": "12 Nov 2026",
        "resultCount": 4,
        "results": [
            _obs(
                "ALT",
                "1742-6",
                "64",
                "U/L",
                "high",
                "Liver Function",
                range_text="7–55",
                previous={"value": "41", "date": "14 Jun 2026"},
                change={"direction": "up", "amount": "23"},
            ),
            _obs("Hemoglobin", "718-7", "10.7", "g/dL", "low", "Complete Blood Count", range_text="12–17.5"),
            _obs("eGFR", "33914-3", "42", "mL/min/1.73m2", "low", "Kidney Function", range_text="60–150"),
            _obs("Urine Glucose", "5792-7", "Trace", "", "abnormal", "Urine Analysis", previous={"value": "Negative", "date": "14 Jun 2026"}),
        ],
        "aroundThisTest": [
            {"label": "Average daily steps", "value": "5,341", "window": "7 days before"},
            {"label": "Average sleep", "value": "7.3 hrs", "window": "7 days before"},
        ],
    }
    rep_out = generate_report_narrative(report_facts)
    assert verify_narrative("report_summary", report_facts, rep_out).ok, rep_out
    assert "blood count" not in rep_out.lower()
    assert "involving " not in rep_out.lower()
    assert "linked to " not in rep_out.lower()
    assert "consistent with " not in rep_out.lower()
    assert "Around draw" not in rep_out
    assert "a liver enzyme, rose from 41 to 64 U/L" in rep_out
    assert "an oxygen-carrying blood protein" in rep_out
    assert "Over the 7 days before the draw, daily steps averaged 5,341 and sleep averaged 7.3 hrs." in rep_out
    assert "- eGFR, a kidney filtering rate, is below range at 42 mL/min/1.73m2" in rep_out
    assert "EGFR" not in rep_out
    assert "urine test results" in rep_out.lower()

    visit_facts = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "Creatinine",
                "canonicalCode": "2160-0",
                "panel": "Kidney Function",
                "previous": {"value": "1.0", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "1.8", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "up", "amount": "0.8"},
            },
            {
                "test": "White Blood Cell Count",
                "canonicalCode": "6690-2",
                "panel": "Complete Blood Count",
                "previous": {"value": "8.0", "unit": "10*3/uL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "14", "unit": "10*3/uL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "up", "amount": "6"},
            },
            {
                "test": "LDL Cholesterol",
                "canonicalCode": "13457-7",
                "panel": "Lipid Profile",
                "previous": {"value": "92", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "139", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
                "change": {"direction": "up", "amount": "47"},
            },
        ],
        "homeMetricChanges": [
            {
                "metric": "Daily steps",
                "unit": "steps",
                "previousAverage": "4691",
                "previousPeriod": "earlier",
                "currentAverage": "3641",
                "currentPeriod": "recent",
            }
        ],
    }
    vis_out = generate_visit_narrative(visit_facts)
    assert verify_narrative("visit_prep", visit_facts, vis_out).ok, vis_out
    q_block = vis_out.split("QUESTIONS:\n", 1)[1]
    assert "blood count" not in vis_out.lower()
    assert "in kidney" not in q_block.lower()
    assert "affecting " not in q_block.lower()
    assert "related to " not in q_block.lower()
    assert "in cholesterol" not in q_block.lower()
    assert "My creatinine rose from 1.0 to 1.8 mg/dL" in q_block
    assert "My white blood cell count rose from 8.0 to 14 10*3/uL" in q_block
    assert "My average daily steps dropped from 4691 steps to 3641 steps" in q_block
    # Consecutive shift questions use distinct stems
    shift_qs = [ln for ln in q_block.splitlines() if "rose from" in ln]
    endings = {ln.split("—", 1)[1].strip() for ln in shift_qs}
    assert len(endings) == len(shift_qs)


def test_plural_agreement_and_zero_phrase_mutation() -> None:
    facts_single = {
        "report": "CBC",
        "date": "12 Nov 2026",
        "resultCount": 1,
        "results": [_obs("Hemoglobin", "718-7", "10.8", "g/dL", "low", "Complete Blood Count", range_text="12–17.5")],
    }
    facts_plural = {
        "report": "Lipids",
        "date": "12 Nov 2026",
        "resultCount": 1,
        "results": [_obs("Triglycerides", "2571-8", "220", "mg/dL", "high", "Lipid Profile", range_text="<149")],
    }
    facts_multi = {
        "report": "LFT",
        "date": "12 Nov 2026",
        "resultCount": 2,
        "results": [
            _obs("ALT", "1742-6", "72", "U/L", "high", "Liver Function", range_text="7–55"),
            _obs("AST", "1920-8", "68", "U/L", "high", "Liver Function", range_text="8–48"),
        ],
    }

    s1 = generate_report_narrative(facts_single)
    s2 = generate_report_narrative(facts_plural)
    s3 = generate_report_narrative(facts_multi)
    assert "is below range" in s1
    assert "are above range" in s2
    assert "ALT (72 U/L, ref 7–55) and AST (68 U/L, ref 8–48) are above range" in s3
    assert "[[" not in s1 + s2 + s3
    assert generate_report_narrative(facts_single) == s1
    assert generate_report_narrative(facts_plural) == s2
    assert generate_report_narrative(facts_multi) == s3

    urine_out = generate_report_narrative(
        {
            "report": "Urinalysis",
            "date": "12 Nov 2026",
            "resultCount": 1,
            "results": [_obs("Urine Protein", "5804-0", "Positive", "", "abnormal", "Urine Analysis")],
        }
    )
    assert "Urine test results are outside range" in urine_out
    assert "[[" not in urine_out

    vis_plural = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [],
        "unretested": [_obs("Triglycerides", "2571-8", "210", "mg/dL", "high", "Lipid Profile")],
    }
    vis_out = generate_visit_narrative(vis_plural)
    assert "were high at 210 mg/dL on 12 Nov 2026 — should we recheck them?" in vis_out
    assert "and need review" not in vis_out


def test_visit_prep_six_actionable_panels_stays_within_four_questions() -> None:
    facts = {
        "period": {"start": "1 Jan 2026", "end": "12 Nov 2026"},
        "changes": [
            {
                "test": "Creatinine",
                "canonicalCode": "2160-0",
                "panel": "Kidney Function",
                "previous": {"value": "1.0", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "1.8", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            },
            {
                "test": "ALT",
                "canonicalCode": "1742-6",
                "panel": "Liver Function",
                "previous": {"value": "30", "unit": "U/L", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "78", "unit": "U/L", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            },
            {
                "test": "Fasting Glucose",
                "canonicalCode": "2345-7",
                "panel": "Blood Sugar & Metabolic",
                "previous": {"value": "88", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "134", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            },
            {
                "test": "LDL Cholesterol",
                "canonicalCode": "13457-7",
                "panel": "Lipid Profile",
                "previous": {"value": "92", "unit": "mg/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "155", "unit": "mg/dL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            },
            {
                "test": "Hemoglobin",
                "canonicalCode": "718-7",
                "panel": "Complete Blood Count",
                "previous": {"value": "13.5", "unit": "g/dL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "10.6", "unit": "g/dL", "date": "12 Nov 2026", "status": "low"},
                "status": "low",
            },
            {
                "test": "TSH",
                "canonicalCode": "3016-3",
                "panel": "Thyroid Panel",
                "previous": {"value": "2.1", "unit": "uIU/mL", "date": "1 Jan 2026", "status": "normal"},
                "latest": {"value": "6.5", "unit": "uIU/mL", "date": "12 Nov 2026", "status": "high"},
                "status": "high",
            },
        ],
    }
    plan = plan_visit_clusters(determine_visit_content(facts))
    assert len(plan.question_clusters) == 3
    assert len(plan.merged_overflow_clusters) == 3

    out = generate_visit_narrative(facts)
    res = verify_narrative("visit_prep", facts, out)
    assert res.ok, f"{res.issues}\n{out}"
    assert "(" not in out.split("Should we also review", 1)[1]


def test_end_to_end_all_synthetic_scenarios_pass_verifier() -> None:
    by_split, _ = generate_dataset(report_count=80, visit_count=70, seed=42)
    rows = by_split["train"] + by_split["val"] + by_split["test"]
    rep_scenarios = {r.scenario for r in rows if r.task == "report_summary"}
    vis_scenarios = {r.scenario for r in rows if r.task == "visit_prep"}
    assert rep_scenarios == set(REPORT_SCENARIOS)
    assert vis_scenarios == set(VISIT_SCENARIOS)

    failures: list[str] = []
    for row in rows:
        out = generate_narrative(row.task, row.facts)
        assert "[[" not in out, f"pyrealb lexicon error in {row.example_id}:\n{out}"
        assert "blood count" not in out.lower(), f"Opaque label leaked in {row.example_id}:\n{out}"
        res = verify_narrative(row.task, row.facts, out)
        if not res.ok:
            failures.append(f"{row.example_id} ({row.task}/{row.scenario}): {res.issues}\n{out}")

    assert not failures, "\n---\n".join(failures[:5])
