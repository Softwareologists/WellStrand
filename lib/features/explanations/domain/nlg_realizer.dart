import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

const int maxReportBulletWords = 34;
const int maxVisitQuestionWords = 26;

int _wordCount(String text) =>
    text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

String _realizeReportCluster(
  ObservationCluster cluster, {
  required NarrativeStrings strings,
}) {
  final obsAll = cluster.allObservations;
  final compact = cluster.budget == LengthBudget.compact;
  final includeRef = cluster.includeReferenceRange;
  final includeGloss = cluster.includeLayGloss;
  if (obsAll.length == 1) {
    final o = obsAll.first;
    final layPhrase = resolveLayMetricPhrase(o.canonicalCode, o.name);
    var text = strings.reportSingleObservation(
      o,
      layPhrase,
      compact: compact,
      includeRef: includeRef,
      includeLayGloss: includeGloss,
    );
    if (_wordCount(text) > maxReportBulletWords && includeRef) {
      text = strings.reportSingleObservation(
        o,
        layPhrase,
        compact: true,
        includeRef: false,
        includeLayGloss: includeGloss,
      );
    }
    if (_wordCount(text) > maxReportBulletWords && includeGloss) {
      text = strings.reportSingleObservation(
        o,
        layPhrase,
        compact: true,
        includeRef: false,
        includeLayGloss: false,
      );
    }
    return text;
  }
  return strings.reportClusterBullet(cluster, maxWords: maxReportBulletWords);
}

ReportNarrative realizeReportStructured(
  ReportMicroPlan plan, {
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  if (plan.summaryKind == ReportSummaryKind.empty) {
    final text = strings.reportNoFlagsBullet();
    return ReportNarrative(
      summary: strings.reportEmptySummary(),
      highlights: [text],
      summaryKind: ReportSummaryKind.empty,
      highlightItems: [
        ReportHighlight(kind: ReportHighlightKind.allClear, text: text),
      ],
    );
  }

  final summary = switch (plan.summaryKind) {
    ReportSummaryKind.empty => strings.reportEmptySummary(),
    ReportSummaryKind.critical => strings.reportCriticalSummary(
      plan.criticalAreas,
      plan.criticalDirection,
      plan.outsideAreas.length + (plan.hasExtraOutsideAreas ? 1 : 0),
      hasExtraCritical: plan.hasExtraCriticalAreas,
    ),
    ReportSummaryKind.outside => strings.reportOutsideSummary(
      plan.outsideAreas,
      qualitativeOnly: plan.qualitativeOnlyAbnormal,
      hasExtraAreas: plan.hasExtraOutsideAreas,
    ),
    ReportSummaryKind.notableShift => strings.reportNotableShiftSummary(
      plan.totalCount,
      plan.notableInRangeShifts,
    ),
    ReportSummaryKind.nonActionableWithImproved =>
      strings.reportNonActionableWithImprovedSummary(
        plan.nonActionableNoteItems.length,
        plan.improvedToNormal.length,
      ),
    ReportSummaryKind.nonActionableOnly =>
      strings.reportNonActionableOnlySummary(
        plan.nonActionableNoteItems.length,
        normalCount: plan.normalCount,
        unknownCount: plan.unknownCount,
      ),
    ReportSummaryKind.unknownWithImproved =>
      strings.reportUnknownWithImprovedSummary(
        plan.normalCount,
        plan.unknownCount,
        plan.improvedToNormal.length,
      ),
    ReportSummaryKind.unknownOnly => strings.reportUnknownOnlySummary(),
    ReportSummaryKind.normalWithUnknown =>
      strings.reportNormalWithUnknownSummary(
        plan.normalCount,
        plan.unknownCount,
      ),
    ReportSummaryKind.improved => strings.reportImprovedSummary(
      plan.improvedToNormal.length,
      plan.totalCount,
    ),
    ReportSummaryKind.allNormal => strings.reportAllNormalSummary(
      plan.totalCount,
      hasPrior: plan.hasPriorResults,
    ),
  };

  final highlightItems = <ReportHighlight>[
    for (final cluster in plan.clusters)
      ReportHighlight(
        kind: cluster.severity == Severity.critical
            ? ReportHighlightKind.critical
            : ReportHighlightKind.outside,
        text: _realizeReportCluster(cluster, strings: strings),
      ),
    for (final overflow in plan.overflowPlans)
      ReportHighlight(
        kind: overflow.severity == Severity.critical
            ? ReportHighlightKind.critical
            : ReportHighlightKind.outside,
        text: strings.reportOverflowBullet(
          overflow,
          maxWords: maxReportBulletWords,
        ),
      ),
    for (final obs in plan.nonActionableNoteItems)
      ReportHighlight(
        kind: ReportHighlightKind.note,
        text: strings.reportNonActionableBullet(obs),
      ),
  ];

  if (plan.improvedToNormal.isNotEmpty) {
    final soloPhrase = plan.improvedToNormal.length == 1
        ? resolveLayMetricPhrase(
            plan.improvedToNormal.first.canonicalCode,
            plan.improvedToNormal.first.name,
          )
        : null;
    highlightItems.add(
      ReportHighlight(
        kind: ReportHighlightKind.improved,
        text: strings.reportImprovedBullet(plan.improvedToNormal, soloPhrase),
      ),
    );
  }

  if (plan.notableInRangeShifts.isNotEmpty) {
    final soloPhrase = plan.notableInRangeShifts.length == 1
        ? resolveLayMetricPhrase(
            plan.notableInRangeShifts.first.canonicalCode,
            plan.notableInRangeShifts.first.name,
          )
        : null;
    highlightItems.add(
      ReportHighlight(
        kind: ReportHighlightKind.notableShift,
        text: strings.reportNotableShiftBullet(
          plan.notableInRangeShifts,
          soloPhrase,
        ),
      ),
    );
  }

  if (highlightItems.isEmpty) {
    highlightItems.add(
      ReportHighlight(
        kind: ReportHighlightKind.allClear,
        text: strings.reportNoFlagsBullet(),
      ),
    );
  }

  if (plan.aroundGroups.isNotEmpty) {
    final line = strings.reportAroundGroups(
      plan.aroundGroups,
      maxWords: maxReportBulletWords,
    );
    if (line.isNotEmpty) {
      highlightItems.add(
        ReportHighlight(kind: ReportHighlightKind.context, text: line),
      );
    }
  }

  return ReportNarrative(
    summary: summary,
    highlights: [for (final h in highlightItems) h.text],
    summaryKind: plan.summaryKind,
    highlightItems: highlightItems,
    improvedCount: plan.improvedToNormal.length,
    notableShiftCount: plan.notableInRangeShifts.length,
    unknownCount: plan.unknownCount,
    nonActionableCount: plan.nonActionableNoteItems.length,
  );
}

String realizeReport(
  ReportMicroPlan plan, {
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) => realizeReportStructured(plan, strings: strings).toWireText();

String _clusterQuestionId(ObservationCluster cluster) {
  final codes = [
    for (final o in cluster.allObservations)
      o.canonicalCode.isNotEmpty ? o.canonicalCode : o.name.toLowerCase(),
  ]..sort();
  final prefix = cluster.sourceKind == ObservationSourceKind.visitUnretested
      ? 'notRetested'
      : 'labChange';
  return '$prefix:${causeIdSnakeName(cluster.causeId)}:${codes.join(',')}';
}

String _realizeVisitCluster(
  ObservationCluster cluster, {
  required int frameIndex,
  required NarrativeStrings strings,
}) {
  final obsAll = cluster.allObservations;
  final compact =
      cluster.budget == LengthBudget.compact || !cluster.includeValues;
  if (cluster.sourceKind == ObservationSourceKind.visitUnretested) {
    if (obsAll.length == 1) {
      var q = strings.visitSingleUnretestedQuestion(
        obsAll.first,
        frameIndex,
        compact: compact,
      );
      if (_wordCount(q) > maxVisitQuestionWords && !compact) {
        q = strings.visitSingleUnretestedQuestion(
          obsAll.first,
          frameIndex,
          compact: true,
        );
      }
      return q;
    }
    var q = strings.visitMultiUnretestedQuestion(
      obsAll,
      frameIndex,
      compact: compact,
    );
    if (_wordCount(q) > maxVisitQuestionWords && !compact) {
      q = strings.visitMultiUnretestedQuestion(
        obsAll,
        frameIndex,
        compact: true,
      );
    }
    return q;
  }
  if (obsAll.length == 1) {
    var q = strings.visitSingleShiftQuestion(
      obsAll.first,
      frameIndex,
      compact: compact,
    );
    if (_wordCount(q) > maxVisitQuestionWords && !compact) {
      q = strings.visitSingleShiftQuestion(
        obsAll.first,
        frameIndex,
        compact: true,
      );
    }
    return q;
  }
  return strings.visitMultiShiftQuestion(
    cluster,
    frameIndex,
    compact: compact,
    maxWords: maxVisitQuestionWords,
  );
}

String _leadingStem(String text) {
  final words = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(3)
      .join(' ');
  return words;
}

String _ensureQuestionMark(String text) =>
    text.endsWith('?') ? text : '${text.replaceFirst(RegExp(r'\.+$'), '')}?';

VisitNarrative realizeVisitStructured(
  VisitMicroPlan plan, {
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  final summary = switch (plan.summaryKind) {
    VisitSummaryKind.critical => strings.visitCriticalSummary(
      plan.criticalAreas,
      plan.hasAdditionalCriticalOthers,
      hasExtraCritical: plan.hasExtraCriticalAreas,
      hasHba1cDiscordance: plan.hasHba1cDiscordance,
      hasSalientHomeChange: plan.hasSalientHomeChange,
      homeChangeSummaryKind: plan.homeChangeSummaryKind,
    ),
    VisitSummaryKind.shiftsAndUnretested =>
      strings.visitShiftsAndUnretestedSummary(
        plan.shiftAreas,
        plan.unretestedAreas,
        plan.hasExtraAreas,
        hasHba1cDiscordance: plan.hasHba1cDiscordance,
        hasSalientHomeChange: plan.hasSalientHomeChange,
        homeChangeSummaryKind: plan.homeChangeSummaryKind,
      ),
    VisitSummaryKind.shiftsOnly => strings.visitShiftsOnlySummary(
      plan.shiftAreas,
      plan.hasExtraAreas,
      hasHba1cDiscordance: plan.hasHba1cDiscordance,
      hasSalientHomeChange: plan.hasSalientHomeChange,
      homeChangeSummaryKind: plan.homeChangeSummaryKind,
    ),
    VisitSummaryKind.unretestedOnly => strings.visitUnretestedOnlySummary(
      plan.unretestedAreas,
      plan.hasExtraAreas,
      hasHba1cDiscordance: plan.hasHba1cDiscordance,
      hasSalientHomeChange: plan.hasSalientHomeChange,
      homeChangeSummaryKind: plan.homeChangeSummaryKind,
    ),
    VisitSummaryKind.hba1cOnly => strings.visitHba1cOnlySummary(
      hasSalientHomeChange: plan.hasSalientHomeChange,
      homeChangeSummaryKind: plan.homeChangeSummaryKind,
    ),
    VisitSummaryKind.trendsOnly => strings.visitTrendsOnlySummary(
      plan.extraSlots
          .firstWhere((s) => s.kind == VisitExtraSlotKind.trends)
          .trends,
      hasNonActionableOnlyLabs: plan.hasNonActionableOnlyLabs,
      hasSalientHomeChange: plan.hasSalientHomeChange,
      homeChangeSummaryKind: plan.homeChangeSummaryKind,
    ),
    VisitSummaryKind.homesOnly => strings.visitHomesOnlySummary(
      plan.extraSlots
          .firstWhere((s) => s.kind == VisitExtraSlotKind.homes)
          .homes,
      hasNonActionableOnlyLabs: plan.hasNonActionableOnlyLabs,
      hasNoLabs: plan.hasNoLabs,
    ),
    VisitSummaryKind.quiet => strings.visitQuietSummary(
      hasNonActionableOnlyLabs: plan.hasNonActionableOnlyLabs,
      hasNoLabs: plan.hasNoLabs,
    ),
  };

  final questions = <VisitQuestionItem>[];
  final hasActionable =
      plan.criticalAreas.isNotEmpty ||
      plan.shiftAreas.isNotEmpty ||
      plan.unretestedAreas.isNotEmpty;

  String? prevStem;
  for (var slotIdx = 0; slotIdx < plan.questions.length; slotIdx++) {
    final qplan = plan.questions[slotIdx];
    final baseFrame = plan.seed + slotIdx;
    if (qplan.cluster != null) {
      final cluster = qplan.cluster!;
      final kind = cluster.sourceKind == ObservationSourceKind.visitUnretested
          ? VisitQuestionKind.notRetested
          : VisitQuestionKind.labChange;
      var text = _realizeVisitCluster(
        cluster,
        frameIndex: baseFrame,
        strings: strings,
      );
      if (prevStem != null && _leadingStem(text) == prevStem) {
        for (var bump = 1; bump <= 3; bump++) {
          final alt = _realizeVisitCluster(
            cluster,
            frameIndex: baseFrame + bump,
            strings: strings,
          );
          if (_leadingStem(alt) != prevStem) {
            text = alt;
            break;
          }
        }
      }
      final finalText = _ensureQuestionMark(text);
      prevStem = _leadingStem(finalText);
      questions.add(
        VisitQuestionItem(
          id: _clusterQuestionId(cluster),
          kind: kind,
          text: finalText,
        ),
      );
    } else if (qplan.extraSlot != null) {
      final slot = qplan.extraSlot!;
      String text;
      String qid;
      VisitQuestionKind qkind;
      if (slot.kind == VisitExtraSlotKind.hba1c && slot.hba1c != null) {
        text = strings.visitHba1cQuestion(slot.hba1c!, compact: false);
        if (_wordCount(text) > maxVisitQuestionWords) {
          text = strings.visitHba1cQuestion(slot.hba1c!, compact: true);
        }
        qid = 'hba1cDifference:${slot.hba1c!.date}';
        qkind = VisitQuestionKind.hba1cDifference;
      } else if (slot.kind == VisitExtraSlotKind.trends) {
        String renderTrend(int frame) {
          var t = strings.visitTrendsQuestion(
            slot.trends,
            frameIndex: frame,
            compact: false,
          );
          if (_wordCount(t) > maxVisitQuestionWords) {
            t = strings.visitTrendsQuestion(
              slot.trends,
              frameIndex: frame,
              compact: true,
            );
          }
          return t;
        }

        text = renderTrend(baseFrame);
        if (prevStem != null && _leadingStem(text) == prevStem) {
          for (var bump = 1; bump <= 3; bump++) {
            final alt = renderTrend(baseFrame + bump);
            if (_leadingStem(alt) != prevStem) {
              text = alt;
              break;
            }
          }
        }
        final names = [for (final t in slot.trends) t.test.toLowerCase()]
          ..sort();
        qid = 'inRangeTrends:${names.join(',')}';
        qkind = VisitQuestionKind.inRangeTrend;
      } else if (slot.kind == VisitExtraSlotKind.homes) {
        String renderHome(int frame) {
          var t = strings.visitHomesQuestion(
            slot.homes,
            hasActionable: hasActionable,
            frameIndex: frame,
            compact: false,
          );
          if (_wordCount(t) > maxVisitQuestionWords) {
            t = strings.visitHomesQuestion(
              slot.homes,
              hasActionable: hasActionable,
              frameIndex: frame,
              compact: true,
            );
          }
          return t;
        }

        text = renderHome(baseFrame);
        if (prevStem != null && _leadingStem(text) == prevStem) {
          for (var bump = 1; bump <= 3; bump++) {
            final alt = renderHome(baseFrame + bump);
            if (_leadingStem(alt) != prevStem) {
              text = alt;
              break;
            }
          }
        }
        final names = [for (final h in slot.homes) h.metric.toLowerCase()]
          ..sort();
        qid = 'homeMetricChange:${names.join(',')}';
        qkind = VisitQuestionKind.homeMetricChange;
      } else if (slot.kind == VisitExtraSlotKind.betweenVisits) {
        text = strings.visitBetweenVisitsQuestion(
          slot.betweenVisits,
          compact: false,
        );
        if (_wordCount(text) > maxVisitQuestionWords) {
          text = strings.visitBetweenVisitsQuestion(
            slot.betweenVisits,
            compact: true,
          );
        }
        qid = 'betweenVisits';
        qkind = VisitQuestionKind.betweenVisits;
      } else if (slot.kind == VisitExtraSlotKind.gap && slot.gap != null) {
        text = strings.visitGapQuestion(slot.gap!, compact: false);
        if (_wordCount(text) > maxVisitQuestionWords) {
          text = strings.visitGapQuestion(slot.gap!, compact: true);
        }
        qid = 'gap:${slot.gap!.metric.toLowerCase()}';
        qkind = VisitQuestionKind.gap;
      } else {
        text = strings.visitRoutineQuestion();
        qid = 'routine';
        qkind = VisitQuestionKind.routine;
      }
      final finalText = _ensureQuestionMark(text);
      prevStem = _leadingStem(finalText);
      questions.add(VisitQuestionItem(id: qid, kind: qkind, text: finalText));
    } else if (qplan.overflow != null) {
      final overflow = qplan.overflow!;
      final codes = [
        for (final o in overflow.allObservations)
          o.canonicalCode.isNotEmpty ? o.canonicalCode : o.name.toLowerCase(),
      ]..sort();
      final VisitQuestionKind qkind;
      if (overflow.shiftObservations.isNotEmpty &&
          overflow.unretestedObservations.isEmpty) {
        qkind = VisitQuestionKind.labChange;
      } else if (overflow.unretestedObservations.isNotEmpty &&
          overflow.shiftObservations.isEmpty) {
        qkind = VisitQuestionKind.notRetested;
      } else {
        qkind = VisitQuestionKind.mixedOverflow;
      }
      final finalText = _ensureQuestionMark(
        strings.visitOverflowQuestion(
          overflow,
          maxWords: maxVisitQuestionWords,
        ),
      );
      prevStem = _leadingStem(finalText);
      questions.add(
        VisitQuestionItem(
          id: 'overflow:${overflow.severity.name}:${codes.join(',')}',
          kind: qkind,
          text: finalText,
        ),
      );
    }
  }

  final inRangeTrendCount = plan.extraSlots
      .where((s) => s.kind == VisitExtraSlotKind.trends)
      .fold<int>(0, (acc, s) => acc + s.trends.length);
  final trackingGapCount = plan.extraSlots
      .where((s) => s.kind == VisitExtraSlotKind.gap)
      .length;

  return VisitNarrative(
    summary: summary,
    questions: questions,
    summaryKind: plan.summaryKind,
    hasHba1cDiscordance: plan.hasHba1cDiscordance,
    hasSalientHomeChange: plan.hasSalientHomeChange,
    inRangeTrendCount: inRangeTrendCount,
    trackingGapCount: trackingGapCount,
  );
}

String realizeVisit(
  VisitMicroPlan plan, {
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) => realizeVisitStructured(plan, strings: strings).toWireText();
