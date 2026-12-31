"""Invariant, real-world edge-case, and architecture-boundary tests for the 4-stage NLG pipeline."""

from __future__ import annotations

import ast
import inspect
import unittest
from pathlib import Path

from narrative.clinical_rules import (
    classify_result_triage_detail,
    compare_value_to_range,
    from_canonical_value,
    is_value_in_range,
    to_canonical_value,
)
from narrative.nlg import (
    generate_report_narrative,
    generate_report_structured,
    generate_visit_narrative,
    generate_visit_structured,
)
from narrative.nlg.cause_registry import load_medlineplus_index
from narrative.nlg.content_planner import determine_report_content, determine_visit_content
from narrative.nlg.microplanner import plan_report_clusters, plan_visit_clusters
from narrative.nlg.normalizer import normalize_observation, normalize_visit_change
from narrative.nlg.schema import (
    CauseId,
    ClinicalPolarity,
    Direction,
    HomeChangeSummaryKind,
    ObservationSourceKind,
    RangeKind,
    ReportSummaryKind,
    Severity,
    SummaryAreaKey,
    TrajectoryKind,
    VisitSummaryKind,
)
from narrative.nlg.strings import EnglishNarrativeStrings, NarrativeStrings

_NLG_DIR = Path(__file__).resolve().parents[1] / "nlg"
_NARRATIVE_DIR = Path(__file__).resolve().parents[1]


class TestStage1Invariants(unittest.TestCase):
    def test_hba1c_affine_conversion_round_trip(self) -> None:
        canon, ok = to_canonical_value("4548-4", "hemoglobin a1c", 42.0, "mmol/mol")
        self.assertTrue(ok)
        self.assertAlmostEqual(canon, 0.09148 * 42.0 + 2.152, places=4)
        back, ok_back = from_canonical_value("4548-4", "hemoglobin a1c", canon, "mmol/mol")
        self.assertTrue(ok_back)
        self.assertAlmostEqual(back, 42.0, places=4)

        # 6.5% HbA1c against IFCC 20-42 mmol/mol MUST be HIGH (~47.5 mmol/mol), not LOW.
        side = compare_value_to_range("6.5", "20-42 mmol/mol", unit="%", code="4548-4", name_lower="hemoglobin a1c")
        self.assertEqual(side, "high")

        # Prior normal 5.5% against current 38 mmol/mol (range 20-42) MUST NOT become improved_to_normal.
        obs = normalize_observation(
            {
                "test": "Hemoglobin A1c",
                "canonicalCode": "4548-4",
                "value": "38",
                "unit": "mmol/mol",
                "range": "20-42",
                "status": "normal",
                "previous": {"value": "5.5", "unit": "%", "status": "unknown"},
            }
        )
        self.assertFalse(obs.previous_was_out_of_range)
        self.assertFalse(obs.improved_to_normal)

    def test_trailing_range_annotations_preserve_critical_escalation(self) -> None:
        self.assertFalse(
            is_value_in_range("450", "70-99 (fasting)", unit="mg/dL", code="2345-7", name_lower="fasting glucose")
        )
        tier, side = classify_result_triage_detail(
            {
                "test": "Fasting Glucose",
                "canonicalCode": "2345-7",
                "value": "450",
                "unit": "mg/dL",
                "range": "70-99 (fasting)",
                "status": "normal",
            }
        )
        self.assertEqual((tier, side), ("critical", "high"))

        tier_unk, _ = classify_result_triage_detail(
            {
                "test": "Fasting Glucose",
                "canonicalCode": "2345-7",
                "value": "126",
                "unit": "mg/dL",
                "range": "70-99 mg/dL (fasting)",
                "status": "unknown",
            }
        )
        self.assertEqual(tier_unk, "actionable")

    def test_hdl_high_fails_safe_when_unbounded_or_missing_unit(self) -> None:
        t_lt, _ = classify_result_triage_detail(
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "<120", "unit": "mg/dL", "status": "high"}
        )
        self.assertEqual(t_lt, "actionable")

        t_no_unit, _ = classify_result_triage_detail(
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "125", "unit": "", "status": "high"}
        )
        self.assertEqual(t_no_unit, "actionable")

        t_safe, _ = classify_result_triage_detail(
            {"test": "HDL Cholesterol", "canonicalCode": "2085-9", "value": "95", "unit": "mg/dL", "status": "high"}
        )
        self.assertEqual(t_safe, "non_actionable_side")

    def test_total_ck_not_cardiac_and_cbc_lineages_isolated(self) -> None:
        idx = load_medlineplus_index()
        ck_cause = idx.cause_for_page("creatine-kinase-test")
        self.assertNotEqual(ck_cause, CauseId.CARDIAC_MARKERS)
        self.assertFalse(idx.are_correlated("787-2", "6690-2"))  # MCV (RBC) vs WBC
        self.assertTrue(idx.are_correlated("787-2", "718-7"))  # MCV (RBC) vs Hemoglobin (RBC)

    def test_normalize_visit_change_preserves_previous_range(self) -> None:
        obs = normalize_visit_change(
            {
                "test": "ALT",
                "canonicalCode": "1742-6",
                "panel": "Liver Function",
                "previous": {"value": "45", "unit": "U/L", "range": "7-40", "status": "unknown"},
                "latest": {"value": "35", "unit": "U/L", "range": "7-55", "status": "normal"},
            }
        )
        self.assertTrue(obs.previous_was_out_of_range)
        self.assertTrue(obs.improved_to_normal)
        self.assertEqual(obs.parsed_range.kind, RangeKind.PAIR)
        self.assertEqual(obs.polarity, ClinicalPolarity.HIGH_ONLY)
        self.assertEqual(obs.trajectory, TrajectoryKind.IMPROVED_TO_NORMAL)

    def test_missing_previous_unit_uses_previous_range_unit_before_inheriting_current(self) -> None:
        obs = normalize_observation(
            {
                "test": "Hemoglobin A1c",
                "canonicalCode": "4548-4",
                "value": "38",
                "unit": "mmol/mol",
                "range": "20-42 mmol/mol",
                "status": "normal",
                "previous": {"value": "5.5", "unit": "", "range": "4.0-5.6%", "status": "unknown"},
            }
        )
        self.assertEqual(obs.previous_unit, "%")
        self.assertFalse(obs.previous_was_out_of_range)
        self.assertFalse(obs.improved_to_normal)


class TestStage2And3Invariants(unittest.TestCase):
    def test_midpoint_crossing_and_adverse_one_sided_trends_retained(self) -> None:
        facts = {
            "period": {"start": "2026-01-01", "end": "2026-06-01"},
            "changes": [],
            "qualitativeChanges": [],
            "unretested": [],
            "inRangeTrends": [
                {
                    "test": "Hemoglobin",
                    "canonicalCode": "718-7",
                    "direction": "up",
                    "unit": "g/dL",
                    "range": "12-17.5",
                    "panel": "Complete Blood Count",
                    "points": [{"value": "13.1"}, {"value": "16.1"}],
                },
                {
                    "test": "Creatinine",
                    "canonicalCode": "2160-0",
                    "direction": "up",
                    "unit": "mg/dL",
                    "range": "0.6-1.3",
                    "panel": "Kidney Function",
                    "points": [{"value": "0.74"}, {"value": "1.12"}],
                },
                {
                    "test": "Creatinine",
                    "canonicalCode": "2160-0",
                    "direction": "down",
                    "unit": "mg/dL",
                    "range": "0.6-1.3",
                    "panel": "Kidney Function",
                    "points": [{"value": "1.12"}, {"value": "0.74"}],
                },
            ],
        }
        plan = determine_visit_content(facts)
        # Keep midpoint-crossing Hemoglobin up and adverse Creatinine up; drop favorable Creatinine down.
        self.assertEqual(len(plan.in_range_trends), 2)
        directions = {(t.test, t.direction) for t in plan.in_range_trends}
        self.assertEqual(directions, {("Hemoglobin", "up"), ("Creatinine", "up")})

    def test_non_actionable_only_labs_propagated_to_homes_and_trends_summary(self) -> None:
        facts_homes = {
            "changes": [
                {
                    "test": "Creatinine",
                    "canonicalCode": "2160-0",
                    "panel": "Kidney Function",
                    "previous": {"value": "0.7", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "0.33", "unit": "mg/dL", "range": "0.6-1.3", "status": "low"},
                }
            ],
            "homeMetricChanges": [
                {"metric": "Systolic blood pressure", "previousAverage": "113", "currentAverage": "147", "unit": "mmHg"}
            ],
        }
        cp = determine_visit_content(facts_homes)
        self.assertTrue(cp.has_non_actionable_only_labs)
        mp = plan_visit_clusters(cp)
        self.assertTrue(mp.has_non_actionable_only_labs)
        self.assertEqual(mp.home_change_summary_kind, HomeChangeSummaryKind.SINGLE_VITAL)
        narr = generate_visit_structured(facts_homes)
        self.assertIn("needed no follow-up", narr.summary)

    def test_gaps_deduped_against_raw_between_visits_on_non_quiet_visit(self) -> None:
        facts = {
            "changes": [
                {
                    "test": "ALT",
                    "canonicalCode": "1742-6",
                    "panel": "Liver Function",
                    "previous": {"value": "30", "unit": "U/L", "status": "normal"},
                    "latest": {"value": "75", "unit": "U/L", "range": "7-55", "status": "high"},
                }
            ],
            "betweenVisits": [{"metric": "Systolic blood pressure", "average": "118", "unit": "mmHg", "days": 26}],
            "notRecordedRecently": [{"metric": "Systolic blood pressure", "lastReading": "26 Oct 2025"}],
        }
        cp = determine_visit_content(facts)
        self.assertEqual(cp.gaps, ())

    def test_notable_shift_order_independent_and_around_context_preserved(self) -> None:
        # Critical appearing AFTER notable normal shift must still suppress notable_in_range_shifts.
        facts_crit_last = {
            "results": [
                {
                    "test": "ALT",
                    "canonicalCode": "1742-6",
                    "panel": "Liver Function",
                    "value": "52",
                    "unit": "U/L",
                    "range": "7-55",
                    "status": "normal",
                    "previous": {"value": "20", "unit": "U/L", "status": "normal"},
                },
                {
                    "test": "Potassium",
                    "canonicalCode": "2823-3",
                    "panel": "Electrolytes",
                    "value": "6.5",
                    "unit": "mmol/L",
                    "range": "3.5-5.0",
                    "status": "high",
                },
            ]
        }
        cp_crit = determine_report_content(facts_crit_last)
        self.assertEqual(cp_crit.notable_in_range_shifts, ())

        # NOTABLE_SHIFT-only report must preserve around_context through Stage 3.
        facts_shift_only = {
            "results": [
                {
                    "test": "ALT",
                    "canonicalCode": "1742-6",
                    "panel": "Liver Function",
                    "value": "52",
                    "unit": "U/L",
                    "range": "7-55",
                    "status": "normal",
                    "previous": {"value": "20", "unit": "U/L", "status": "normal"},
                }
            ],
            "aroundThisTest": [{"label": "Sleep", "value": "4.8 hrs", "window": "7 days before"}],
        }
        cp_shift = determine_report_content(facts_shift_only)
        self.assertEqual(len(cp_shift.notable_in_range_shifts), 1)
        self.assertEqual(len(cp_shift.around_context), 1)
        mp_shift = plan_report_clusters(cp_shift)
        self.assertEqual(mp_shift.summary_kind, ReportSummaryKind.NOTABLE_SHIFT)
        self.assertEqual(len(mp_shift.around_groups), 1)

    def test_notable_shift_does_not_override_non_actionable_only_summary(self) -> None:
        facts = {
            "results": [
                {
                    "test": "ALT",
                    "canonicalCode": "1742-6",
                    "panel": "Liver Function",
                    "value": "52",
                    "unit": "U/L",
                    "range": "7-55",
                    "status": "normal",
                    "previous": {"value": "20", "unit": "U/L", "status": "normal"},
                },
                {
                    "test": "Creatinine",
                    "canonicalCode": "2160-0",
                    "panel": "Kidney Function",
                    "value": "0.4",
                    "unit": "mg/dL",
                    "range": "0.6-1.3",
                    "status": "low",
                },
            ]
        }
        mp = plan_report_clusters(determine_report_content(facts))
        self.assertEqual(mp.summary_kind, ReportSummaryKind.NON_ACTIONABLE_ONLY)

    def test_visit_shifts_and_unretested_collision_and_lipid_disambiguation(self) -> None:
        facts = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "Hemoglobin",
                    "canonicalCode": "718-7",
                    "panel": "Complete Blood Count",
                    "previous": {"value": "14.0", "unit": "g/dL", "status": "normal"},
                    "latest": {"value": "10.5", "unit": "g/dL", "range": "12-17.5", "status": "low"},
                },
                {
                    "test": "eGFR",
                    "canonicalCode": "33914-3",
                    "panel": "Kidney Function",
                    "previous": {"value": "85", "unit": "mL/min/1.73m2", "status": "normal"},
                    "latest": {"value": "45", "unit": "mL/min/1.73m2", "range": "60-150", "status": "low"},
                },
                {
                    "test": "Total Cholesterol",
                    "canonicalCode": "2093-3",
                    "panel": "Lipid Profile",
                    "previous": {"value": "180", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "250", "unit": "mg/dL", "range": "<199", "status": "high"},
                },
                {
                    "test": "Triglycerides",
                    "canonicalCode": "2571-8",
                    "panel": "Lipid Profile",
                    "previous": {"value": "110", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "190", "unit": "mg/dL", "range": "<149", "status": "high"},
                },
                {
                    "test": "TSH",
                    "canonicalCode": "3016-3",
                    "panel": "Thyroid Panel",
                    "previous": {"value": "2.0", "unit": "uIU/mL", "status": "normal"},
                    "latest": {"value": "6.5", "unit": "uIU/mL", "range": "0.4-4.0", "status": "high"},
                },
            ],
            "unretested": [
                {
                    "test": "Platelet Count",
                    "canonicalCode": "777-3",
                    "panel": "Complete Blood Count",
                    "value": "110",
                    "unit": "10*3/uL",
                    "range": "150-450",
                    "status": "low",
                    "date": "2025-12-01",
                }
            ],
        }
        mp = plan_visit_clusters(determine_visit_content(facts))
        self.assertEqual(mp.summary_kind, VisitSummaryKind.SHIFTS_AND_UNRETESTED)

        # LIPID_LEVELS + unretested HDL Cholesterol must disambiguate to CUSTOM_ANALYTES ("HDL cholesterol").
        facts_lipid = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "Total Cholesterol",
                    "canonicalCode": "2093-3",
                    "panel": "Lipid Profile",
                    "previous": {"value": "180", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "250", "unit": "mg/dL", "range": "<199", "status": "high"},
                },
                {
                    "test": "Triglycerides",
                    "canonicalCode": "2571-8",
                    "panel": "Lipid Profile",
                    "previous": {"value": "110", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "190", "unit": "mg/dL", "range": "<149", "status": "high"},
                },
            ],
            "unretested": [
                {
                    "test": "HDL Cholesterol",
                    "canonicalCode": "2085-9",
                    "panel": "Lipid Profile",
                    "value": "27",
                    "unit": "mg/dL",
                    "range": "40-100",
                    "status": "low",
                    "date": "2025-12-01",
                }
            ],
        }
        mp_lipid = plan_visit_clusters(determine_visit_content(facts_lipid))
        self.assertEqual(mp_lipid.unretested_areas[0].key, SummaryAreaKey.CUSTOM_ANALYTES)

    def test_high_acuity_bp_not_evicted_by_borderline_hba1c(self) -> None:
        facts = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "eGFR",
                    "canonicalCode": "33914-3",
                    "panel": "Kidney Function",
                    "previous": {"value": "132", "unit": "mL/min/1.73m2", "status": "normal"},
                    "latest": {"value": "26", "unit": "mL/min/1.73m2", "range": "60-150", "status": "low"},
                },
                {
                    "test": "Total Cholesterol",
                    "canonicalCode": "2093-3",
                    "panel": "Lipid Profile",
                    "previous": {"value": "122", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "251", "unit": "mg/dL", "range": "<199", "status": "high"},
                },
                {
                    "test": "Free T4",
                    "canonicalCode": "3024-7",
                    "panel": "Thyroid Panel",
                    "previous": {"value": "1.48", "unit": "ng/dL", "status": "normal"},
                    "latest": {"value": "2.18", "unit": "ng/dL", "range": "0.8-1.8", "status": "high"},
                },
            ],
            "hba1c": {
                "hba1cPercent": "5.7",
                "date": "2026-07-01",
                "estimatedAverageGlucose": "117",
                "homeAverageGlucose": "84",
                "glucoseUnit": "mg/dL",
                "homeReadingsWindow": "last 90 days",
                "exceedsMargin": True,
            },
            "homeMetricChanges": [
                {"metric": "Systolic blood pressure", "previousAverage": "130", "currentAverage": "159", "unit": "mmHg"}
            ],
        }
        text = generate_visit_narrative(facts)
        self.assertIn("159 mmHg", text)
        self.assertIn("5.7%", text)

    def test_critical_overflow_ordered_before_non_critical_extra_slots(self) -> None:
        facts = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "eGFR",
                    "canonicalCode": "33914-3",
                    "panel": "Kidney Function",
                    "previous": {"value": "90", "unit": "mL/min/1.73m2", "status": "normal"},
                    "latest": {"value": "12", "unit": "mL/min/1.73m2", "range": "60-150", "status": "low"},
                },
                {
                    "test": "Potassium",
                    "canonicalCode": "2823-3",
                    "panel": "Electrolytes",
                    "previous": {"value": "4.2", "unit": "mmol/L", "status": "normal"},
                    "latest": {"value": "6.8", "unit": "mmol/L", "range": "3.5-5.0", "status": "high"},
                },
                {
                    "test": "Hemoglobin",
                    "canonicalCode": "718-7",
                    "panel": "Complete Blood Count",
                    "previous": {"value": "13.0", "unit": "g/dL", "status": "normal"},
                    "latest": {"value": "6.1", "unit": "g/dL", "range": "12-17.5", "status": "low"},
                },
                {
                    "test": "Platelet Count",
                    "canonicalCode": "777-3",
                    "panel": "Complete Blood Count",
                    "previous": {"value": "200", "unit": "10*3/uL", "status": "normal"},
                    "latest": {"value": "35", "unit": "10*3/uL", "range": "150-450", "status": "low"},
                },
            ],
            "homeMetricChanges": [
                {"metric": "Systolic blood pressure", "previousAverage": "125", "currentAverage": "165", "unit": "mmHg"}
            ],
        }
        mp = plan_visit_clusters(determine_visit_content(facts))
        seen_noncrit_extra = False
        for qp in mp.questions:
            if qp.extra_slot is not None:
                seen_noncrit_extra = True
            if qp.overflow is not None and qp.overflow.severity == Severity.CRITICAL:
                self.assertFalse(seen_noncrit_extra, "Critical overflow appeared after non-critical extra slot")

    def test_critical_multi_observation_visit_question_marks_critically(self) -> None:
        facts = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "Potassium",
                    "canonicalCode": "2823-3",
                    "panel": "Electrolytes",
                    "previous": {"value": "4.2", "unit": "mmol/L", "status": "normal"},
                    "latest": {"value": "6.8", "unit": "mmol/L", "range": "3.5-5.0", "status": "high"},
                },
                {
                    "test": "eGFR",
                    "canonicalCode": "33914-3",
                    "panel": "Kidney Function",
                    "previous": {"value": "80", "unit": "mL/min/1.73m2", "status": "normal"},
                    "latest": {"value": "10", "unit": "mL/min/1.73m2", "range": "60-150", "status": "low"},
                },
            ],
        }
        narr = generate_visit_structured(facts)
        self.assertTrue(narr.questions)
        q_text = narr.questions[0].text
        self.assertIn("critically high", q_text)
        self.assertIn("critically low", q_text)

    def test_improved_plus_notable_shift_does_not_say_remained_in_range(self) -> None:
        facts = {
            "results": [
                {
                    "test": "ALT",
                    "canonicalCode": "1742-6",
                    "panel": "Liver Function",
                    "value": "52",
                    "unit": "U/L",
                    "range": "7-55",
                    "status": "normal",
                    "previous": {"value": "20", "unit": "U/L", "status": "normal"},
                },
                {
                    "test": "eGFR",
                    "canonicalCode": "33914-3",
                    "panel": "Kidney Function",
                    "value": "80",
                    "unit": "mL/min/1.73m2",
                    "range": "60-150",
                    "status": "normal",
                    "previous": {"value": "45", "unit": "mL/min/1.73m2", "status": "low"},
                },
            ]
        }
        narr = generate_report_structured(facts)
        self.assertNotIn("remained within range", narr.summary)
        self.assertEqual(len(narr.highlights), 2)

    def test_critical_lipid_levels_suppresses_redundant_noncritical_cholesterol_area(self) -> None:
        visit_facts = {
            "period": {"start": "2026-01-01", "end": "2026-08-01"},
            "changes": [
                {
                    "test": "Triglycerides",
                    "canonicalCode": "2571-8",
                    "panel": "Lipid Profile",
                    "previous": {"value": "150", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "1200", "unit": "mg/dL", "range": "<149", "status": "high"},
                },
                {
                    "test": "Total Cholesterol",
                    "canonicalCode": "2093-3",
                    "panel": "Lipid Profile",
                    "previous": {"value": "190", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "500", "unit": "mg/dL", "range": "<199", "status": "critical_high"},
                },
                {
                    "test": "LDL Cholesterol",
                    "canonicalCode": "13457-7",
                    "panel": "Lipid Profile",
                    "previous": {"value": "90", "unit": "mg/dL", "status": "normal"},
                    "latest": {"value": "160", "unit": "mg/dL", "range": "<99", "status": "high"},
                },
            ],
        }
        mp_visit = plan_visit_clusters(determine_visit_content(visit_facts))
        self.assertEqual(mp_visit.critical_areas[0].key, SummaryAreaKey.LIPID_LEVELS)
        self.assertEqual(mp_visit.shift_areas, ())
        self.assertFalse(mp_visit.has_additional_critical_others)

        report_facts = {
            "results": [
                {
                    "test": "Triglycerides",
                    "canonicalCode": "2571-8",
                    "panel": "Lipid Profile",
                    "value": "1200",
                    "unit": "mg/dL",
                    "range": "<149",
                    "status": "high",
                },
                {
                    "test": "Total Cholesterol",
                    "canonicalCode": "2093-3",
                    "panel": "Lipid Profile",
                    "value": "500",
                    "unit": "mg/dL",
                    "range": "<199",
                    "status": "critical_high",
                },
                {
                    "test": "LDL Cholesterol",
                    "canonicalCode": "13457-7",
                    "panel": "Lipid Profile",
                    "value": "160",
                    "unit": "mg/dL",
                    "range": "<99",
                    "status": "high",
                },
            ]
        }
        mp_rep = plan_report_clusters(determine_report_content(report_facts))
        self.assertEqual(mp_rep.critical_areas[0].key, SummaryAreaKey.LIPID_LEVELS)
        self.assertEqual(mp_rep.outside_areas, ())

    def test_censored_low_only_unknown_converts_range_unit(self) -> None:
        tier, side = classify_result_triage_detail(
            {
                "test": "HDL Cholesterol",
                "canonicalCode": "2085-9",
                "value": ">20",
                "unit": "mg/dL",
                "range": "1.0-2.6 mmol/L",
                "status": "unknown",
            }
        )
        self.assertEqual((tier, side), ("unknown", None))

    def test_critical_qualitative_visit_question_marks_critical(self) -> None:
        facts = {
            "changes": [
                {
                    "test": "Blood Culture",
                    "panel": "Microbiology",
                    "previous": {"value": "Negative", "status": "normal"},
                    "latest": {"value": "Positive", "status": "critical"},
                }
            ]
        }
        narr = generate_visit_structured(facts)
        self.assertIn("flagged critical", narr.questions[0].text)
        self.assertIn("urgent follow-up", narr.questions[0].text)

        urine_facts = {
            "changes": [
                {
                    "test": "Urine Ketones",
                    "canonicalCode": "5797-6",
                    "panel": "Urine Analysis",
                    "previous": {"value": "Negative", "status": "normal"},
                    "latest": {"value": "Large", "status": "critical"},
                }
            ]
        }
        urine_narr = generate_visit_structured(urine_facts)
        self.assertIn("flagged critical", urine_narr.questions[0].text)

    def test_mixed_unit_trend_span_preserves_both_units(self) -> None:
        facts = {
            "inRangeTrends": [
                {
                    "test": "Fasting Glucose",
                    "canonicalCode": "2345-7",
                    "direction": "up",
                    "unit": "mg/dL",
                    "range": "70-99 mg/dL",
                    "panel": "Blood Sugar & Metabolic",
                    "points": [{"value": "4.2", "unit": "mmol/L"}, {"value": "96", "unit": "mg/dL"}],
                }
            ]
        }
        text = generate_visit_narrative(facts)
        self.assertIn("4.2 mmol/L to 96 mg/dL", text)

    def test_mixed_value_and_range_unit_preserved_in_report(self) -> None:
        facts = {
            "results": [
                {
                    "test": "Fasting Glucose",
                    "canonicalCode": "2345-7",
                    "panel": "Blood Sugar & Metabolic",
                    "value": "7.5",
                    "unit": "mmol/L",
                    "range": "70-99 mg/dL",
                    "status": "high",
                }
            ]
        }
        text = generate_report_narrative(facts)
        self.assertIn("(normal 70–99 mg/dL)", text)

    def test_persistent_non_urine_qualitative_says_remained(self) -> None:
        rep_facts = {
            "results": [
                {
                    "test": "Hepatitis B Surface Antigen",
                    "panel": "Infectious Disease",
                    "value": "Positive",
                    "status": "abnormal",
                    "previous": {"value": "Positive", "status": "abnormal"},
                }
            ]
        }
        self.assertIn("remained positive", generate_report_narrative(rep_facts))

        vis_facts = {
            "changes": [
                {
                    "test": "Hepatitis B Surface Antigen",
                    "panel": "Infectious Disease",
                    "previous": {"value": "Positive", "status": "abnormal"},
                    "latest": {"value": "Positive", "status": "abnormal"},
                }
            ]
        }
        self.assertIn("remained positive", generate_visit_narrative(vis_facts))

    def test_paired_bp_opposite_sign_renders_shifted(self) -> None:
        facts = {
            "homeMetricChanges": [
                {"metric": "Blood Pressure", "previousAverage": "120/75", "currentAverage": "118/92", "unit": "mmHg"}
            ]
        }
        text = generate_visit_narrative(facts)
        self.assertIn("shifted", text)
        self.assertNotIn("dropped", text)

    def test_non_actionable_only_summary_truthful_with_unknown_and_singular_normal(self) -> None:
        facts_with_unk = {
            "results": [
                {
                    "test": "HDL Cholesterol",
                    "canonicalCode": "2085-9",
                    "panel": "Lipid Profile",
                    "value": "75",
                    "unit": "mg/dL",
                    "range": "40-60",
                    "status": "high",
                },
                {
                    "test": "Sodium",
                    "canonicalCode": "2951-2",
                    "panel": "Electrolytes",
                    "value": "140",
                    "unit": "mmol/L",
                    "range": "136-145",
                    "status": "normal",
                },
                {"test": "Biomarker A", "value": "5", "unit": "U/L", "range": "", "status": "unknown"},
                {"test": "Biomarker B", "value": "9", "unit": "U/L", "range": "", "status": "unknown"},
            ]
        }
        summary_unk = generate_report_structured(facts_with_unk).summary
        self.assertIn("2 lacked ranges", summary_unk)
        self.assertNotIn("All other", summary_unk)

        facts_one_norm = {
            "results": [
                {
                    "test": "HDL Cholesterol",
                    "canonicalCode": "2085-9",
                    "panel": "Lipid Profile",
                    "value": "75",
                    "unit": "mg/dL",
                    "range": "40-60",
                    "status": "high",
                },
                {
                    "test": "Sodium",
                    "canonicalCode": "2951-2",
                    "panel": "Electrolytes",
                    "value": "140",
                    "unit": "mmol/L",
                    "range": "136-145",
                    "status": "normal",
                },
            ]
        }
        summary_one = generate_report_structured(facts_one_norm).summary
        self.assertIn("The other result is within range", summary_one)

    def test_hba1c_percent_trailing_symbol_not_doubled(self) -> None:
        facts = {
            "hba1c": {
                "hba1cPercent": "7.2%",
                "date": "2026-07-01",
                "estimatedAverageGlucose": "160",
                "homeAverageGlucose": "195",
                "glucoseUnit": "mg/dL",
                "homeReadingsWindow": "90 days",
                "exceedsMargin": True,
            }
        }
        text = generate_visit_narrative(facts)
        self.assertIn("7.2%", text)
        self.assertNotIn("%%", text)


class TestArchitectureContracts(unittest.TestCase):
    def _imports_in_file(self, path: Path) -> list[tuple[str, list[str]]]:
        tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
        found: list[tuple[str, list[str]]] = []
        for node in ast.walk(tree):
            if isinstance(node, ast.ImportFrom) and node.module:
                found.append((node.module, [alias.name for alias in node.names]))
            elif isinstance(node, ast.Import):
                for alias in node.names:
                    found.append((alias.name, []))
        return found

    def test_stage1_has_zero_imports_from_stages_2_to_4(self) -> None:
        forbidden = {
            "narrative.nlg.content_planner",
            "narrative.nlg.microplanner",
            "narrative.nlg.realizer",
            "narrative.nlg.strings",
        }
        for path in (
            _NARRATIVE_DIR / "clinical_rules.py",
            _NLG_DIR / "cause_registry.py",
            _NLG_DIR / "normalizer.py",
        ):
            for mod, _ in self._imports_in_file(path):
                self.assertNotIn(mod, forbidden, f"{path.name} must not import {mod}")

    def test_stage2_imports_no_private_symbols_from_stage1(self) -> None:
        stage1_mods = {"narrative.clinical_rules", "narrative.nlg.normalizer", "narrative.nlg.cause_registry"}
        for mod, names in self._imports_in_file(_NLG_DIR / "content_planner.py"):
            if mod in stage1_mods:
                for nm in names:
                    self.assertFalse(
                        nm.startswith("_"),
                        f"content_planner.py imports private symbol {nm} from {mod}",
                    )

    def test_narrative_strings_protocol_matches_english_implementation(self) -> None:
        proto_methods = {
            name
            for name, member in NarrativeStrings.__dict__.items()
            if not name.startswith("_") and callable(member)
        }
        self.assertTrue(proto_methods)
        for name in sorted(proto_methods):
            self.assertTrue(
                hasattr(EnglishNarrativeStrings, name),
                f"EnglishNarrativeStrings missing protocol method {name}",
            )
            p_sig = inspect.signature(getattr(NarrativeStrings, name))
            e_sig = inspect.signature(getattr(EnglishNarrativeStrings, name))
            self.assertEqual(
                list(p_sig.parameters.values()),
                list(e_sig.parameters.values()),
                f"Signature drift for {name}: protocol={p_sig} vs english={e_sig}",
            )


if __name__ == "__main__":
    unittest.main()
