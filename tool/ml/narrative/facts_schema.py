"""Structured facts schemas mirroring lib/features/explanations/domain/facts_document.dart."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass(frozen=True)
class ResultPointFact:
    value: str
    date: str
    status: str
    unit: str = ""
    range_text: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "value": self.value,
            "date": self.date,
            "status": self.status,
        }
        if self.unit:
            out["unit"] = self.unit
        if self.range_text:
            out["range"] = self.range_text
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> ResultPointFact:
        return cls(
            value=str(data["value"]),
            date=str(data["date"]),
            status=str(data.get("status", "unknown")),
            unit=str(data.get("unit", "")),
            range_text=str(data.get("range", "")),
        )


@dataclass(frozen=True)
class ResultChangeFact:
    direction: str
    amount: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {"direction": self.direction}
        if self.direction != "same" and self.amount:
            out["amount"] = self.amount
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> ResultChangeFact:
        return cls(
            direction=str(data["direction"]),
            amount=str(data.get("amount", "")),
        )


@dataclass(frozen=True)
class AroundContextLine:
    label: str
    value: str
    window: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "label": self.label,
            "value": self.value,
            "window": self.window,
        }

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> AroundContextLine:
        return cls(
            label=str(data["label"]),
            value=str(data["value"]),
            window=str(data.get("window", "")),
        )


@dataclass(frozen=True)
class ReportResultFact:
    test: str
    value: str
    status: str
    date: str
    unit: str = ""
    range_text: str = ""
    panel: str = "Other Results"
    canonical_code: str = ""
    previous_value: str | None = None
    previous_date: str | None = None
    change: ResultChangeFact | None = None

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "test": self.test,
            "value": self.value,
            "status": self.status,
            "date": self.date,
            "panel": self.panel,
        }
        if self.canonical_code:
            out["canonicalCode"] = self.canonical_code
        if self.unit:
            out["unit"] = self.unit
        if self.range_text:
            out["range"] = self.range_text
        if self.previous_value is not None and self.previous_date is not None:
            out["previous"] = {
                "value": self.previous_value,
                "date": self.previous_date,
            }
        if self.change is not None and self.change.direction != "same":
            out["change"] = self.change.to_dict()
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> ReportResultFact:
        prev = data.get("previous")
        chg = data.get("change")
        return cls(
            test=str(data["test"]),
            value=str(data["value"]),
            status=str(data.get("status", "unknown")),
            date=str(data.get("date", "")),
            unit=str(data.get("unit", "")),
            range_text=str(data.get("range", "")),
            panel=str(data.get("panel", "Other Results")),
            canonical_code=str(data.get("canonicalCode", "")),
            previous_value=str(prev["value"]) if isinstance(prev, dict) and "value" in prev else None,
            previous_date=str(prev["date"]) if isinstance(prev, dict) and "date" in prev else None,
            change=ResultChangeFact.from_dict(chg) if isinstance(chg, dict) else None,
        )


@dataclass(frozen=True)
class ReportFacts:
    report: str
    date: str
    results: tuple[ReportResultFact, ...]
    around_this_test: tuple[AroundContextLine, ...] = ()

    @property
    def result_count(self) -> int:
        return len(self.results)

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "report": self.report,
            "date": self.date,
            "resultCount": self.result_count,
            "results": [r.to_dict() for r in self.results],
        }
        if self.around_this_test:
            out["aroundThisTest"] = [line.to_dict() for line in self.around_this_test]
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> ReportFacts:
        return cls(
            report=str(data["report"]),
            date=str(data["date"]),
            results=tuple(ReportResultFact.from_dict(r) for r in data.get("results", ())),
            around_this_test=tuple(
                AroundContextLine.from_dict(line) for line in data.get("aroundThisTest", ())
            ),
        )


@dataclass(frozen=True)
class VisitTestChangeFact:
    test: str
    previous: ResultPointFact
    latest: ResultPointFact
    change: ResultChangeFact
    panel: str = "Other Results"
    canonical_code: str = ""
    context: tuple[str, ...] = ()

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "test": self.test,
            "panel": self.panel,
            "previous": self.previous.to_dict(),
            "latest": self.latest.to_dict(),
            "status": self.latest.status,
        }
        if self.canonical_code:
            out["canonicalCode"] = self.canonical_code
        if self.latest.range_text:
            out["range"] = self.latest.range_text
        if self.change.direction != "same":
            out["change"] = self.change.to_dict()
        if self.context:
            out["context"] = list(self.context)
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> VisitTestChangeFact:
        chg = data.get("change")
        return cls(
            test=str(data["test"]),
            panel=str(data.get("panel", "Other Results")),
            canonical_code=str(data.get("canonicalCode", "")),
            previous=ResultPointFact.from_dict(data["previous"]),
            latest=ResultPointFact.from_dict(data["latest"]),
            change=ResultChangeFact.from_dict(chg) if isinstance(chg, dict) else ResultChangeFact("same"),
            context=tuple(str(c) for c in data.get("context", ())),
        )


@dataclass(frozen=True)
class UnretestedResultFact:
    test: str
    value: str
    status: str
    date: str
    unit: str = ""
    panel: str = "Other Results"
    canonical_code: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "test": self.test,
            "value": self.value,
            "status": self.status,
            "date": self.date,
            "panel": self.panel,
        }
        if self.canonical_code:
            out["canonicalCode"] = self.canonical_code
        if self.unit:
            out["unit"] = self.unit
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> UnretestedResultFact:
        return cls(
            test=str(data["test"]),
            value=str(data["value"]),
            status=str(data["status"]),
            date=str(data["date"]),
            unit=str(data.get("unit", "")),
            panel=str(data.get("panel", "Other Results")),
            canonical_code=str(data.get("canonicalCode", "")),
        )


@dataclass(frozen=True)
class InRangeTrendFact:
    """Multi-draw monotonic drift that stays inside the reference range."""

    test: str
    direction: str
    points: tuple[ResultPointFact, ...]
    unit: str = ""
    range_text: str = ""
    panel: str = "Other Results"
    canonical_code: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "test": self.test,
            "direction": self.direction,
            "panel": self.panel,
            "points": [p.to_dict() for p in self.points],
        }
        if self.canonical_code:
            out["canonicalCode"] = self.canonical_code
        if self.unit:
            out["unit"] = self.unit
        if self.range_text:
            out["range"] = self.range_text
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> InRangeTrendFact:
        return cls(
            test=str(data["test"]),
            direction=str(data["direction"]),
            panel=str(data.get("panel", "Other Results")),
            canonical_code=str(data.get("canonicalCode", "")),
            unit=str(data.get("unit", "")),
            range_text=str(data.get("range", "")),
            points=tuple(ResultPointFact.from_dict(p) for p in data.get("points", ())),
        )


@dataclass(frozen=True)
class HomeMetricChangeFact:
    metric: str
    previous_average: str
    previous_period: str
    current_average: str
    current_period: str
    unit: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "metric": self.metric,
            "previousAverage": self.previous_average,
            "previousPeriod": self.previous_period,
            "currentAverage": self.current_average,
            "currentPeriod": self.current_period,
        }
        if self.unit:
            out["unit"] = self.unit
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> HomeMetricChangeFact:
        return cls(
            metric=str(data["metric"]),
            unit=str(data.get("unit", "")),
            previous_average=str(data["previousAverage"]),
            previous_period=str(data["previousPeriod"]),
            current_average=str(data["currentAverage"]),
            current_period=str(data["currentPeriod"]),
        )


@dataclass(frozen=True)
class Hba1cFact:
    hba1c_percent: str
    date: str
    estimated_average_glucose: str
    home_average_glucose: str
    glucose_unit: str
    home_readings_window: str = "90 days before"

    def to_dict(self) -> dict[str, Any]:
        return {
            "hba1cPercent": self.hba1c_percent,
            "date": self.date,
            "estimatedAverageGlucose": self.estimated_average_glucose,
            "homeAverageGlucose": self.home_average_glucose,
            "glucoseUnit": self.glucose_unit,
            "homeReadingsWindow": self.home_readings_window,
        }

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> Hba1cFact:
        return cls(
            hba1c_percent=str(data["hba1cPercent"]),
            date=str(data["date"]),
            estimated_average_glucose=str(data["estimatedAverageGlucose"]),
            home_average_glucose=str(data["homeAverageGlucose"]),
            glucose_unit=str(data["glucoseUnit"]),
            home_readings_window=str(data.get("homeReadingsWindow", "90 days before")),
        )


@dataclass(frozen=True)
class VisitFacts:
    period_start: str
    period_end: str
    changes: tuple[VisitTestChangeFact, ...] = ()
    qualitative_changes: tuple[VisitTestChangeFact, ...] = ()
    unretested: tuple[UnretestedResultFact, ...] = ()
    in_range_trends: tuple[InRangeTrendFact, ...] = ()
    home_metric_changes: tuple[HomeMetricChangeFact, ...] = ()
    hba1c: Hba1cFact | None = None
    between_visits: tuple[dict[str, Any], ...] = ()
    not_recorded_recently: tuple[dict[str, Any], ...] = ()

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "period": {"start": self.period_start, "end": self.period_end},
            "changes": [c.to_dict() for c in self.changes],
        }
        if self.qualitative_changes:
            out["qualitativeChanges"] = [c.to_dict() for c in self.qualitative_changes]
        if self.unretested:
            out["unretested"] = [u.to_dict() for u in self.unretested]
        if self.in_range_trends:
            out["inRangeTrends"] = [t.to_dict() for t in self.in_range_trends]
        if self.home_metric_changes:
            out["homeMetricChanges"] = [h.to_dict() for h in self.home_metric_changes]
        if self.hba1c is not None:
            out["hba1c"] = self.hba1c.to_dict()
        if self.between_visits:
            out["betweenVisits"] = list(self.between_visits)
        if self.not_recorded_recently:
            out["notRecordedRecently"] = list(self.not_recorded_recently)
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> VisitFacts:
        period = data.get("period", {})
        hba1c_data = data.get("hba1c")
        return cls(
            period_start=str(period.get("start", "")),
            period_end=str(period.get("end", "")),
            changes=tuple(VisitTestChangeFact.from_dict(c) for c in data.get("changes", ())),
            qualitative_changes=tuple(
                VisitTestChangeFact.from_dict(c) for c in data.get("qualitativeChanges", ())
            ),
            unretested=tuple(UnretestedResultFact.from_dict(u) for u in data.get("unretested", ())),
            in_range_trends=tuple(
                InRangeTrendFact.from_dict(t) for t in data.get("inRangeTrends", ())
            ),
            home_metric_changes=tuple(
                HomeMetricChangeFact.from_dict(h) for h in data.get("homeMetricChanges", ())
            ),
            hba1c=Hba1cFact.from_dict(hba1c_data) if isinstance(hba1c_data, dict) else None,
            between_visits=tuple(dict(m) for m in data.get("betweenVisits", ())),
            not_recorded_recently=tuple(dict(g) for g in data.get("notRecordedRecently", ())),
        )


def compute_derived_report_counts(facts: dict[str, Any]) -> dict[str, int]:
    results = facts.get("results", [])
    total = int(facts.get("resultCount", len(results)))
    out_of_range = sum(
        1 for r in results if str(r.get("status", "unknown")).lower() in {"low", "high", "abnormal"}
    )
    in_range = sum(1 for r in results if str(r.get("status", "unknown")).lower() == "normal")
    unknown = max(0, total - out_of_range - in_range)
    return {
        "resultCount": total,
        "outOfRangeCount": out_of_range,
        "inRangeCount": in_range,
        "unknownCount": unknown,
    }


@dataclass(frozen=True)
class NarrativeExample:
    example_id: str
    task: str
    scenario: str
    split: str
    facts: dict[str, Any] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return {
            "example_id": self.example_id,
            "task": self.task,
            "scenario": self.scenario,
            "split": self.split,
            "facts": self.facts,
        }
