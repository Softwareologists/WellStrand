import 'dart:math' as math;
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/domain/home_readings.dart';

/// A saved visit preparation. Notes live only here and in backups: no facts
/// document, prompt or log line carries them.
class VisitPrep extends Equatable {
  const VisitPrep({
    required this.id,
    required this.profileId,
    required this.visitDate,
    required this.periodStart,
    required this.periodEnd,
    required this.questions,
    required this.notes,
  });

  final String id;
  final String profileId;
  final DateTime visitDate;
  final DateTime periodStart;
  final DateTime periodEnd;
  final List<VisitQuestion> questions;
  final String notes;

  VisitPrep copyWith({
    DateTime? visitDate,
    DateTime? periodStart,
    DateTime? periodEnd,
    List<VisitQuestion>? questions,
    String? notes,
  }) => VisitPrep(
    id: id,
    profileId: profileId,
    visitDate: visitDate ?? this.visitDate,
    periodStart: periodStart ?? this.periodStart,
    periodEnd: periodEnd ?? this.periodEnd,
    questions: questions ?? this.questions,
    notes: notes ?? this.notes,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'profileId': profileId,
    'visitDate': _dayToJson(visitDate),
    'periodStart': _dayToJson(periodStart),
    'periodEnd': _dayToJson(periodEnd),
    'questions': questionsToJson(questions),
    'notes': notes,
  };

  /// Null when [json] is not a well-formed visit.
  static VisitPrep? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final profileId = json['profileId'];
    final visitDate = _dayFromJson(json['visitDate']);
    final periodStart = _dayFromJson(json['periodStart']);
    final periodEnd = _dayFromJson(json['periodEnd']);
    final questions = questionsFromJson(json['questions']);
    final notes = json['notes'];
    if (id is! String ||
        profileId is! String ||
        visitDate == null ||
        periodStart == null ||
        periodEnd == null ||
        questions == null ||
        notes is! String) {
      return null;
    }
    return VisitPrep(
      id: id,
      profileId: profileId,
      visitDate: visitDate,
      periodStart: periodStart,
      periodEnd: periodEnd,
      questions: questions,
      notes: notes,
    );
  }

  @override
  List<Object?> get props => [
    id,
    profileId,
    visitDate,
    periodStart,
    periodEnd,
    questions,
    notes,
  ];
}

String _dayToJson(DateTime day) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

DateTime? _dayFromJson(Object? value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value);
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

List<Map<String, Object?>> questionsToJson(List<VisitQuestion> questions) => [
  for (final q in questions)
    {
      'id': q.id,
      if (q.kind != null) 'kind': q.kind!.name,
      'text': q.text,
      'selected': q.selected,
    },
];

/// Null when [json] is not a list of well-formed questions.
List<VisitQuestion>? questionsFromJson(Object? json) {
  if (json is! List) return null;
  final questions = <VisitQuestion>[];
  for (final item in json) {
    if (item is! Map) return null;
    final id = item['id'];
    final text = item['text'];
    final selected = item['selected'];
    final kindName = item['kind'];
    if (id is! String || text is! String || selected is! bool) return null;
    QuestionKind? kind;
    if (kindName != null) {
      kind = QuestionKind.values.where((k) => k.name == kindName).firstOrNull;
      if (kind == null) return null;
    }
    questions.add(
      VisitQuestion(id: id, kind: kind, text: text, selected: selected),
    );
  }
  return questions;
}

abstract class VisitPrepRepository {
  /// Inserts or replaces the visit with the same id.
  Future<Result<void>> save(VisitPrep visit);

  /// Newest visit date first.
  Future<Result<List<VisitPrep>>> listForProfile(String profileId);

  /// The visit with the latest visit date on or before [today].
  Future<Result<VisitPrep?>> lastPrepared(
    String profileId, {
    required DateTime today,
  });
}

/// From the last prepared visit to [today], or the last 6 months when there is
/// none.
TimeRange defaultPeriod(VisitPrep? last, {required DateTime today}) {
  final end = localDay(today);
  if (last != null) return TimeRange(start: localDay(last.visitDate), end: end);
  return TimeRange(start: _sixMonthsBefore(end), end: end);
}

DateTime _sixMonthsBefore(DateTime day) {
  final shifted = day.month - 6;
  final year = shifted <= 0 ? day.year - 1 : day.year;
  final month = shifted <= 0 ? shifted + 12 : shifted;
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, math.min(day.day, lastDay));
}

/// Everything the PDF holds. [questions] already leaves out the unticked ones.
class VisitPdfData {
  const VisitPdfData({
    required this.profileName,
    required this.visitDate,
    required this.period,
    required this.generatedAt,
    this.changes = const [],
    this.newOutOfRange = const [],
    this.betweenVisits = const [],
    this.gaps = const [],
    this.questions = const [],
    this.notes = '',
  });

  final String profileName;
  final DateTime visitDate;
  final TimeRange period;
  final DateTime generatedAt;
  final List<VisitTestChange> changes;

  /// Out-of-range results in the period of tests that have no earlier result.
  final List<UnretestedResult> newOutOfRange;
  final List<BetweenVisitFact> betweenVisits;
  final List<TrackingGapFact> gaps;
  final List<String> questions;
  final String notes;
}

class GeneratedVisitPdf {
  const GeneratedVisitPdf({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;
}

abstract class VisitPdfRenderer {
  Future<Result<GeneratedVisitPdf>> render(
    VisitPdfData data, {
    VisitPdfStrings strings = const VisitPdfStrings.english(),
  });
}

/// "No blood pressure readings since 12 Aug 2026", from a gap row of the
/// visit facts.
String visitGapText(
  TrackingGapFact gap, {
  String template = 'No {metric} readings since {date}',
}) {
  final metric = gap.metric;
  final lowered = metric.length > 1 && metric[1] == metric[1].toUpperCase()
      ? metric
      : metric.toLowerCase();
  return template
      .replaceAll('{metric}', lowered)
      .replaceAll('{date}', gap.lastReading);
}

String visitStatusLabel(ResultStatus status) => switch (status) {
  ResultStatus.criticalLow => 'Very low',
  ResultStatus.low => 'Low',
  ResultStatus.criticalHigh => 'Very high',
  ResultStatus.high => 'High',
  ResultStatus.abnormal => 'Abnormal',
  ResultStatus.normal => 'Normal',
  ResultStatus.unknown => 'No range',
};

String visitValueWithUnit(Object? value, Object? unit) =>
    unit == null || '$unit'.isEmpty ? '$value' : '$value $unit';
