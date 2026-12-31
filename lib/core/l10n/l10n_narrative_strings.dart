import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

/// Whole-sentence ICU MessageFormat implementation of [NarrativeStrings] backed
/// by [AppLocalizations].
class L10nNarrativeStrings implements NarrativeStrings {
  L10nNarrativeStrings(this._l10n);

  final AppLocalizations _l10n;

  @override
  String get locale => _l10n.localeName;

  @override
  String get disclaimer => _l10n.explanationsDisclaimer;

  String _numKey(GrammaticalNumber n) =>
      n == GrammaticalNumber.plural ? 'many' : 'singular';

  String _boolKey(bool v) => v ? 'yes' : 'no';

  String _span(
    String prevVal,
    String prevUnit,
    String currVal,
    String currUnit,
  ) => formatValueSpan(prevVal, prevUnit, currVal, currUnit, locale: locale);

  String _rangeLay(ParsedRange parsed, String fallbackText, String unit) {
    final parsedU = humanizeUnit(parsed.unit);
    final obsU = humanizeUnit(unit);
    final String unitSuffix;
    if (parsedU == '%' || obsU == '%') {
      unitSuffix = '%';
    } else if (parsedU.isNotEmpty && parsedU != obsU) {
      unitSuffix = ' $parsedU';
    } else {
      unitSuffix = '';
    }
    String fmtNum(double val) {
      if (val == val.truncateToDouble()) {
        return formatNumericToken(val.toInt().toString(), locale: locale);
      }
      var s = val.toStringAsPrecision(6);
      if (s.contains('.') && !s.contains('e') && !s.contains('E')) {
        s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
      }
      return s;
    }

    if (parsed.kind == RangeKind.upper && parsed.high != null) {
      return _l10n.nlgRangeLay(
        parsed.inclusive ? 'upperInc' : 'upperExc',
        '${fmtNum(parsed.high!)}$unitSuffix',
        '',
        '',
        '',
      );
    }
    if (parsed.kind == RangeKind.lower && parsed.low != null) {
      return _l10n.nlgRangeLay(
        parsed.inclusive ? 'lowerInc' : 'lowerExc',
        '${fmtNum(parsed.low!)}$unitSuffix',
        '',
        '',
        '',
      );
    }
    if (parsed.kind == RangeKind.pair &&
        parsed.low != null &&
        parsed.high != null) {
      return _l10n.nlgRangeLay(
        'pair',
        '',
        fmtNum(parsed.low!),
        '${fmtNum(parsed.high!)}$unitSuffix',
        '',
      );
    }
    final r = fallbackText.trim();
    return r.isNotEmpty ? _l10n.nlgRangeLay('other', '', '', '', r) : '';
  }

  @override
  String listItems(List<String> items, {String conjunction = 'and'}) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    if (conjunction != 'and') {
      if (items.length == 2) return '${items[0]} $conjunction ${items[1]}';
      return '${items.sublist(0, items.length - 1).join(', ')}, $conjunction ${items.last}';
    }
    if (items.length == 2) return _l10n.nlgListPair(items[0], items[1]);
    return _l10n.nlgListSeries(
      items.sublist(0, items.length - 1).join(', '),
      items.last,
    );
  }

  @override
  String summaryAreaLabel(SummaryArea area) {
    final base =
        (area.key == SummaryAreaKey.customAnalytes &&
            area.analyteNames.isNotEmpty)
        ? listItems([
            for (final n in area.analyteNames) inSentenceMetricName(n),
          ])
        : _l10n.nlgAreaLabel(area.key.name, '');
    return area.isOtherPrefix ? _l10n.nlgAreaOtherPrefix(base) : base;
  }

  @override
  GrammaticalNumber summaryAreaNumber(SummaryArea area) =>
      EnglishNarrativeStrings(locale: locale).summaryAreaNumber(area);

  List<String> _areaLabels(List<SummaryArea> areas) {
    if (areas.length > 1) {
      return [
        for (final a in areas)
          a.key == SummaryAreaKey.lipidLevels
              ? (a.isOtherPrefix
                    ? _l10n.nlgAreaOtherPrefix(
                        _l10n.nlgAreaLabel('lipidLevelsCompact', ''),
                      )
                    : _l10n.nlgAreaLabel('lipidLevelsCompact', ''))
              : summaryAreaLabel(a),
      ];
    }
    return [for (final a in areas) summaryAreaLabel(a)];
  }

  @override
  String topicFrame(
    CauseId causeId,
    List<NormalizedObservation> obsList, {
    TopicFrameKey frameKey = TopicFrameKey.generic,
  }) {
    final key =
        (causeId == CauseId.lipidMetabolism &&
            frameKey != TopicFrameKey.generic)
        ? frameKey.name
        : causeId.name;
    return _l10n.nlgTopicFrame(key);
  }

  @override
  String reportEmptySummary() => _l10n.nlgReportEmptySummary;

  @override
  String reportUnknownOnlySummary() => _l10n.nlgReportUnknownOnlySummary;

  @override
  String reportNormalWithUnknownSummary(int normalCount, int unknownCount) =>
      _l10n.nlgReportNormalWithUnknownSummary(normalCount, unknownCount);

  @override
  String reportNonActionableOnlySummary(
    int count, {
    int normalCount = 0,
    int unknownCount = 0,
  }) {
    if (unknownCount > 0) {
      if (normalCount > 0) {
        return _l10n.nlgReportNonActionableOnlyWithNormalAndUnknown(
          normalCount,
          unknownCount,
          count,
        );
      }
      return _l10n.nlgReportNonActionableOnlyWithUnknown(unknownCount, count);
    }
    if (normalCount > 0) {
      return _l10n.nlgReportNonActionableOnlyWithNormal(normalCount, count);
    }
    return _l10n.nlgReportNonActionableOnlySummary(count);
  }

  @override
  String reportNonActionableWithImprovedSummary(
    int nonActionableCount,
    int improvedCount,
  ) => _l10n.nlgReportNonActionableWithImprovedSummary(
    nonActionableCount,
    improvedCount,
  );

  @override
  String reportUnknownWithImprovedSummary(
    int normalCount,
    int unknownCount,
    int improvedCount,
  ) => normalCount == 0
      ? _l10n.nlgReportUnknownWithImprovedNoNormal(improvedCount)
      : _l10n.nlgReportUnknownWithImprovedSummary(
          normalCount,
          unknownCount,
          improvedCount,
        );

  @override
  String reportCriticalSummary(
    List<SummaryArea> areas,
    Direction? direction,
    int extraOutsideCount, {
    bool hasExtraCritical = false,
  }) {
    final labels = _areaLabels(areas);
    final areaText = hasExtraCritical
        ? _l10n.nlgReportCriticalAreasMore(labels.join(', '))
        : listItems(labels);
    final plural =
        hasExtraCritical ||
        areas.length > 1 ||
        summaryAreaNumber(areas.first) == GrammaticalNumber.plural;
    return _l10n.nlgReportCriticalSummary(
      areaText,
      plural ? 'many' : 'singular',
      direction?.name ?? 'other',
      extraOutsideCount,
    );
  }

  @override
  String reportOutsideSummary(
    List<SummaryArea> areas, {
    required bool qualitativeOnly,
    required bool hasExtraAreas,
  }) {
    final labels = _areaLabels(areas);
    final areaText = hasExtraAreas
        ? _l10n.nlgReportCriticalAreasMore(labels.join(', '))
        : listItems(labels);
    final plural =
        hasExtraAreas ||
        areas.length > 1 ||
        summaryAreaNumber(areas.first) == GrammaticalNumber.plural;
    return _l10n.nlgReportOutsideSummary(
      capitalizeFirst(areaText),
      qualitativeOnly ? 'qual' : 'num',
      plural ? 'many' : 'singular',
    );
  }

  @override
  String reportImprovedSummary(int improvedCount, int totalCount) =>
      totalCount == 1
      ? _l10n.nlgReportImprovedSummarySolo
      : _l10n.nlgReportImprovedSummaryMulti(improvedCount, totalCount);

  @override
  String reportNotableShiftSummary(
    int totalCount,
    List<NormalizedObservation> shifts,
  ) {
    if (shifts.length == 1) {
      final o = shifts.first;
      return _l10n.nlgReportNotableShiftSummarySingle(
        totalCount,
        inSentenceMetricName(o.name),
        o.changeDirection == NlgChangeDirection.down ? 'lower' : 'upper',
      );
    }
    final names = [
      for (final o in shifts.take(2)) inSentenceMetricName(o.name),
    ];
    if (shifts.length > 2) {
      return _l10n.nlgReportNotableShiftSummaryMore(
        totalCount,
        names.join(', '),
      );
    }
    return _l10n.nlgReportNotableShiftSummaryMulti(
      totalCount,
      listItems(names),
    );
  }

  @override
  String reportAllNormalSummary(int totalCount, {required bool hasPrior}) =>
      _l10n.nlgReportAllNormalSummary(totalCount, _boolKey(hasPrior));

  @override
  String reportNoFlagsBullet() => _l10n.nlgReportNoFlagsBullet;

  @override
  String reportNonActionableBullet(NormalizedObservation obs) {
    final metric =
        obs.nonActionableReason == NonActionableReason.protectiveHighHdl
        ? inSentenceMetricName(obs.name)
        : sentenceStartMetricName(obs.name);
    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final rngTxt = _rangeLay(obs.parsedRange, obs.rangeText, obs.unit);
    final rngClause = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
    return _l10n.nlgReportNonActionableBullet(
      obs.nonActionableReason.name,
      metric,
      _numKey(metricNumber(obs.name)),
      val,
      rngClause,
      obs.direction == Direction.low ? 'low' : 'high',
    );
  }

  @override
  String reportSingleObservation(
    NormalizedObservation obs,
    (String, GrammaticalNumber)? layPhrase, {
    required bool compact,
    bool? includeRef,
    bool? includeLayGloss,
  }) {
    final useGloss = includeLayGloss ?? !compact;
    final useRef = includeRef ?? !compact;
    final String subject;
    final GrammaticalNumber num;
    if (!obs.isQualitative && layPhrase != null && useGloss) {
      subject = capitalizeFirst(layPhrase.$1);
      num = layPhrase.$2;
    } else {
      subject = sentenceStartMetricName(obs.name);
      num = metricNumber(obs.name);
    }
    final numKey = _numKey(num);

    // Dispatch on (severity, trajectory) BEFORE numeric vs. qualitative.
    if (obs.severity == Severity.critical) {
      if (obs.isQualitative) {
        final prevClause = obs.previousValue != null
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        return _l10n.nlgReportSingleCriticalQual(
          subject,
          obs.value.toLowerCase(),
          numKey,
          prevClause,
        );
      }
      final val = formatValueUnit(obs.value, obs.unit, locale: locale);
      final rngTxt = useRef
          ? _rangeLay(obs.parsedRange, obs.rangeText, obs.unit)
          : '';
      final rngClause = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
      final span = obs.previousValue != null
          ? _span(
              obs.previousValue!,
              obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit,
              obs.value,
              obs.unit,
            )
          : '';
      String variant;
      if (obs.direction != Direction.high && obs.direction != Direction.low) {
        variant = 'other';
      } else if (obs.previousValue != null &&
          (obs.trajectory == TrajectoryKind.worsening ||
              (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                  ((obs.direction == Direction.high &&
                          obs.changeDirection == NlgChangeDirection.up) ||
                      (obs.direction == Direction.low &&
                          obs.changeDirection == NlgChangeDirection.down))))) {
        variant = obs.direction == Direction.high
            ? (obs.changeDirection == NlgChangeDirection.up
                  ? 'worseningUp'
                  : 'worseningHighDropped')
            : (obs.changeDirection == NlgChangeDirection.down
                  ? 'worseningDown'
                  : 'worseningLowRose');
      } else if (obs.previousValue != null &&
          obs.trajectory == TrajectoryKind.partialImprovement) {
        variant = obs.direction == Direction.high
            ? 'partialHigh'
            : 'partialLow';
      } else {
        variant = obs.direction == Direction.high ? 'high' : 'low';
      }
      return _l10n.nlgReportSingleCritical(
        variant,
        subject,
        numKey,
        val,
        span,
        rngClause,
      );
    }

    if (obs.isQualitative) {
      final valL = obs.value.toLowerCase();
      if (obs.urineAnalyteKind != UrineAnalyteKind.none) {
        final prevClause = obs.previousValue != null
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        final isQty =
            obs.qualitativeGrade == QualitativeGradeKind.trace ||
            obs.qualitativeGrade == QualitativeGradeKind.small ||
            obs.qualitativeGrade == QualitativeGradeKind.moderate ||
            obs.qualitativeGrade == QualitativeGradeKind.large;
        final isPlural =
            obs.urineAnalyteKind == UrineAnalyteKind.ketones ||
            obs.urineAnalyteKind == UrineAnalyteKind.nitrite;
        final analyte = switch (obs.urineAnalyteKind) {
          UrineAnalyteKind.blood => 'blood',
          UrineAnalyteKind.glucose => 'glucose',
          UrineAnalyteKind.protein => 'protein',
          UrineAnalyteKind.ketones => 'ketones',
          UrineAnalyteKind.nitrite => 'nitrites',
          UrineAnalyteKind.bilirubin => 'bilirubin',
          UrineAnalyteKind.leukocyteEsterase => 'leukocyte esterase',
          UrineAnalyteKind.none => '',
        };
        final variant =
            (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
                obs.qualitativeGrade == QualitativeGradeKind.small)
            ? 'smallBlood'
            : (isQty ? (isPlural ? 'qtyPlural' : 'qtySingle') : 'other');
        return _l10n.nlgReportSingleUrineQual(
          variant,
          variant == 'qtySingle' || variant == 'qtyPlural'
              ? capitalizeFirst(valL)
              : valL,
          variant == 'other' ? capitalizeFirst(analyte) : analyte,
          prevClause,
        );
      }
      if (obs.trajectory == TrajectoryKind.persistent ||
          (obs.previousValue != null &&
              obs.previousValue!.trim().toLowerCase() == valL)) {
        return _l10n.nlgReportSingleQual('persistent', subject, '', valL);
      }
      if (obs.previousValue != null) {
        return _l10n.nlgReportSingleQual(
          'changed',
          subject,
          obs.previousValue!.toLowerCase(),
          valL,
        );
      }
      return _l10n.nlgReportSingleQual('other', subject, '', valL);
    }

    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final rngTxt = useRef
        ? _rangeLay(obs.parsedRange, obs.rangeText, obs.unit)
        : '';
    final rngClause = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
    final span = obs.previousValue != null
        ? _span(
            obs.previousValue!,
            obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit,
            obs.value,
            obs.unit,
          )
        : '';
    String variant;
    if (obs.trajectory == TrajectoryKind.persistent &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      variant = obs.direction == Direction.high
          ? 'persistentHigh'
          : 'persistentLow';
    } else if ((obs.trajectory == TrajectoryKind.worsening ||
            (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                ((obs.direction == Direction.high &&
                        obs.changeDirection == NlgChangeDirection.up) ||
                    (obs.direction == Direction.low &&
                        obs.changeDirection == NlgChangeDirection.down)))) &&
        obs.previousValue != null &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      variant = obs.direction == Direction.high
          ? (obs.previousWasOutOfRange
                ? 'worseningHighFurther'
                : 'worseningHigh')
          : (obs.previousWasOutOfRange
                ? 'worseningLowFurther'
                : 'worseningLow');
    } else if (obs.trajectory == TrajectoryKind.partialImprovement &&
        obs.previousValue != null &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      variant = obs.direction == Direction.high ? 'partialHigh' : 'partialLow';
    } else if (obs.direction == Direction.high) {
      variant = 'high';
    } else if (obs.direction == Direction.low) {
      variant = 'low';
    } else {
      variant = 'other';
    }
    return _l10n.nlgReportSingleNumeric(
      variant,
      subject,
      numKey,
      val,
      span,
      rngClause,
    );
  }

  EnglishNarrativeStrings get _en => EnglishNarrativeStrings(locale: locale);

  @override
  String reportClusterBullet(ObservationCluster cluster, {int maxWords = 34}) {
    final text = _en.reportClusterBullet(cluster, maxWords: maxWords);
    final lead = topicFrame(
      cluster.causeId,
      cluster.allObservations,
      frameKey: cluster.topicFrameKey,
    );
    if (text.startsWith('Urine tests were ')) {
      final body = text
          .substring('Urine tests were '.length)
          .replaceFirst(RegExp(r'\.$'), '');
      return _l10n.nlgReportUrineTestsSentence('tested', body);
    }
    if (text.startsWith('Urine tests ')) {
      final body = text
          .substring('Urine tests '.length)
          .replaceFirst(RegExp(r'\.$'), '');
      return _l10n.nlgReportUrineTestsSentence('detected', body);
    }
    if (text.startsWith('$lead ')) {
      final body = text
          .substring(lead.length + 1)
          .replaceFirst(RegExp(r'\.$'), '');
      return _l10n.nlgReportClusterBullet(lead, body);
    }
    return text;
  }

  @override
  String reportOverflowBullet(OverflowPlan overflow, {int maxWords = 34}) {
    final text = _en.reportOverflowBullet(overflow, maxWords: maxWords);
    final colonIdx = text.indexOf(': ');
    if (colonIdx > 0 && text.endsWith('.')) {
      final items = text.substring(colonIdx + 2, text.length - 1);
      return _l10n.nlgReportOverflowBullet(overflow.severity.name, items);
    }
    return text;
  }

  @override
  String reportImprovedBullet(
    List<NormalizedObservation> improved,
    (String, GrammaticalNumber)? layPhraseForSolo,
  ) {
    if (improved.length == 1) {
      final o = improved.first;
      final subject = layPhraseForSolo != null
          ? capitalizeFirst(layPhraseForSolo.$1)
          : sentenceStartMetricName(o.name);
      if (o.previousValue != null && o.previousValue != o.value) {
        return _l10n.nlgReportImprovedBulletSolo(
          'span',
          subject,
          _span(
            o.previousValue!,
            o.previousUnit.isNotEmpty ? o.previousUnit : o.unit,
            o.value,
            o.unit,
          ),
          '',
        );
      }
      return _l10n.nlgReportImprovedBulletSolo(
        'value',
        subject,
        '',
        formatValueUnit(o.value, o.unit, locale: locale),
      );
    }
    final text = _en.reportImprovedBullet(improved, layPhraseForSolo);
    final suffix = ' returned to normal.';
    if (text.endsWith(suffix)) {
      return _l10n.nlgReportImprovedBulletMulti(
        text.substring(0, text.length - suffix.length),
      );
    }
    return text;
  }

  @override
  String reportNotableShiftBullet(
    List<NormalizedObservation> shifts,
    (String, GrammaticalNumber)? layPhraseForSolo,
  ) {
    if (shifts.length == 1) {
      final o = shifts.first;
      final subject = layPhraseForSolo != null
          ? capitalizeFirst(layPhraseForSolo.$1)
          : sentenceStartMetricName(o.name);
      final rngTxt = _rangeLay(o.parsedRange, o.rangeText, o.unit);
      final rngClause = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
      if (o.previousValue != null) {
        return _l10n.nlgReportNotableShiftBulletSolo(
          'span',
          subject,
          _span(
            o.previousValue!,
            o.previousUnit.isNotEmpty ? o.previousUnit : o.unit,
            o.value,
            o.unit,
          ),
          '',
          rngClause,
        );
      }
      return _l10n.nlgReportNotableShiftBulletSolo(
        'value',
        subject,
        '',
        formatValueUnit(o.value, o.unit, locale: locale),
        rngClause,
      );
    }
    final parts = [
      for (final o in shifts.take(2))
        o.previousValue != null
            ? '${inSentenceMetricName(o.name)} (${_span(o.previousValue!, o.previousUnit.isNotEmpty ? o.previousUnit : o.unit, o.value, o.unit)})'
            : '${inSentenceMetricName(o.name)} (${formatValueUnit(o.value, o.unit, locale: locale)})',
    ];
    if (shifts.length > 2) {
      return _l10n.nlgReportNotableShiftBulletMulti('yes', parts.join(', '));
    }
    return _l10n.nlgReportNotableShiftBulletMulti('no', listItems(parts));
  }

  @override
  String reportAroundGroups(
    List<AroundContextGroup> groups, {
    int maxWords = 34,
  }) {
    final renderedGroups = <(String, List<String>)>[];
    for (final grp in groups) {
      final tag = _l10n.nlgAroundWindowTag(
        grp.windowKind.name,
        grp.window.trim().toLowerCase(),
      );
      final vals = <String>[];
      for (final it in grp.items) {
        if (it.label.trim().isEmpty || it.value.trim().isEmpty) continue;
        final lbl = _l10n.nlgAroundMetricLabel(
          it.metricKind.name,
          it.label.trim().toLowerCase(),
        );
        final val = it.normalizedValue.isNotEmpty
            ? it.normalizedValue
            : it.value.trim();
        vals.add('$lbl $val');
      }
      if (vals.isNotEmpty) renderedGroups.add((tag, vals));
    }
    if (renderedGroups.isEmpty) return '';

    String format(List<(String, List<String>)> grps) {
      final parts = [
        for (final (tag, vals) in grps)
          tag.isNotEmpty ? '${vals.join(', ')} ($tag)' : vals.join(', '),
      ];
      return _l10n.nlgReportAroundBullet(parts.join('; '));
    }

    var line = format(renderedGroups);
    while (line.split(RegExp(r'\s+')).length > maxWords &&
        renderedGroups.fold<int>(0, (sum, g) => sum + g.$2.length) > 1) {
      final last = renderedGroups.last;
      if (last.$2.length > 1) {
        renderedGroups[renderedGroups.length - 1] = (
          last.$1,
          last.$2.sublist(0, last.$2.length - 1),
        );
      } else {
        renderedGroups.removeLast();
      }
      line = format(renderedGroups);
    }
    return line;
  }

  String _visitExtraSignalTail({
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final extras = <String>[
      if (hasHba1cDiscordance) _l10n.nlgVisitExtraHba1cGap,
      if (hasSalientHomeChange ||
          homeChangeSummaryKind != HomeChangeSummaryKind.none)
        _l10n.nlgVisitExtraHomeSummary(homeChangeSummaryKind.name),
    ];
    return extras.isEmpty
        ? ''
        : _l10n.nlgVisitExtraSignalTail(listItems(extras));
  }

  @override
  String visitCriticalSummary(
    List<SummaryArea> critAreas,
    bool hasOthers, {
    bool hasExtraCritical = false,
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final labels = _areaLabels(critAreas);
    final areaText = hasExtraCritical
        ? _l10n.nlgVisitCriticalAreasMore(labels.join(', '))
        : listItems(labels);
    return _l10n.nlgVisitCriticalSummary(
      areaText,
      _boolKey(hasOthers),
      _visitExtraSignalTail(
        hasHba1cDiscordance: hasHba1cDiscordance,
        hasSalientHomeChange: hasSalientHomeChange,
        homeChangeSummaryKind: homeChangeSummaryKind,
      ),
    );
  }

  @override
  String visitShiftsAndUnretestedSummary(
    List<SummaryArea> shiftAreas,
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final extraTail = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    if (hasExtra) {
      final labels = _areaLabels([...shiftAreas, ...unretAreas]);
      return _l10n.nlgVisitShiftsAndUnretestedSummary(
        'yes',
        capitalizeFirst(labels.join(', ')),
        '',
        'many',
        extraTail,
      );
    }
    final uPlural =
        unretAreas.length > 1 ||
        summaryAreaNumber(unretAreas.first) == GrammaticalNumber.plural;
    return _l10n.nlgVisitShiftsAndUnretestedSummary(
      'no',
      capitalizeFirst(listItems(_areaLabels(shiftAreas))),
      listItems(_areaLabels(unretAreas)),
      uPlural ? 'many' : 'singular',
      extraTail,
    );
  }

  @override
  String visitShiftsOnlySummary(
    List<SummaryArea> shiftAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final labels = _areaLabels(shiftAreas);
    final extraTail = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    return _l10n.nlgVisitShiftsOnlySummary(
      _boolKey(hasExtra),
      capitalizeFirst(hasExtra ? labels.join(', ') : listItems(labels)),
      extraTail,
    );
  }

  @override
  String visitUnretestedOnlySummary(
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final labels = _areaLabels(unretAreas);
    final extraTail = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    final uPlural =
        hasExtra ||
        unretAreas.length > 1 ||
        summaryAreaNumber(unretAreas.first) == GrammaticalNumber.plural;
    return _l10n.nlgVisitUnretestedOnlySummary(
      _boolKey(hasExtra),
      hasExtra ? labels.join(', ') : listItems(labels),
      uPlural ? 'many' : 'singular',
      extraTail,
    );
  }

  @override
  String visitHba1cOnlySummary() => _l10n.nlgVisitHba1cOnlySummary;

  @override
  String visitTrendsOnlySummary(
    List<InRangeTrend> trends, {
    bool hasNonActionableOnlyLabs = false,
  }) {
    final names = [
      for (final t in trends)
        t.isHba1c
            ? 'HbA1c'
            : inSentenceMetricName(
                t.test.trim().isNotEmpty ? t.test : 'a result',
              ),
    ];
    return _l10n.nlgVisitTrendsOnlySummary(
      _boolKey(hasNonActionableOnlyLabs),
      listItems(names),
    );
  }

  @override
  String visitHomesOnlySummary(
    List<NlgHomeMetricChange> homes, {
    bool hasNonActionableOnlyLabs = false,
  }) {
    final names = [
      for (final h in homes)
        switch (h.metricKind) {
          HomeMetricKind.steps => 'daily steps',
          HomeMetricKind.exercise => 'daily exercise',
          HomeMetricKind.sleep => 'sleep',
          _ => inSentenceMetricName(h.metric),
        },
    ];
    return _l10n.nlgVisitHomesOnlySummary(
      _boolKey(hasNonActionableOnlyLabs),
      listItems(names),
    );
  }

  @override
  String visitQuietSummary({bool hasNonActionableOnlyLabs = false}) =>
      _l10n.nlgVisitQuietSummary(_boolKey(hasNonActionableOnlyLabs));

  @override
  String visitSingleShiftQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  }) {
    final isCrit = obs.severity == Severity.critical;
    final isUrine =
        obs.isQualitative && obs.urineAnalyteKind != UrineAnalyteKind.none;
    final metricName = obs.isHba1c ? 'HbA1c' : inSentenceMetricName(obs.name);
    final subject = isUrine
        ? switch (obs.urineAnalyteKind) {
            UrineAnalyteKind.blood => 'blood in my urine',
            UrineAnalyteKind.glucose => 'glucose in my urine',
            UrineAnalyteKind.protein => 'protein in my urine',
            UrineAnalyteKind.ketones => 'ketones in my urine',
            UrineAnalyteKind.nitrite => 'nitrites in my urine',
            UrineAnalyteKind.bilirubin => 'bilirubin in my urine',
            UrineAnalyteKind.leukocyteEsterase =>
              'leukocyte esterase in my urine',
            UrineAnalyteKind.none => 'my $metricName',
          }
        : 'my $metricName';
    final num = isUrine
        ? ((obs.urineAnalyteKind == UrineAnalyteKind.ketones ||
                  obs.urineAnalyteKind == UrineAnalyteKind.nitrite)
              ? GrammaticalNumber.plural
              : GrammaticalNumber.singular)
        : metricNumber(obs.name);
    final numKey = _numKey(num);

    if (isCrit && obs.isQualitative) {
      if (isUrine) {
        final q = _en.visitSingleShiftQuestion(
          obs,
          frameIndex,
          compact: compact,
        );
        const marker = ' and flagged critical';
        final idx = q.indexOf(marker);
        final prevP = (obs.previousValue != null && !compact)
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        return _l10n.nlgVisitSingleCriticalUrine(
          idx > 0 ? q.substring(0, idx) : capitalizeFirst(subject),
          prevP,
        );
      }
      return _l10n.nlgVisitSingleCriticalQual(
        capitalizeFirst(subject),
        obs.value.toLowerCase(),
      );
    }

    if (isCrit) {
      final val = formatValueUnit(obs.value, obs.unit, locale: locale);
      final span = obs.previousValue != null
          ? _span(
              obs.previousValue!,
              obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit,
              obs.value,
              obs.unit,
            )
          : '';
      final parity = frameIndex % 2;
      String variant;
      if (obs.direction != Direction.high && obs.direction != Direction.low) {
        variant = 'other';
      } else if (obs.previousValue != null &&
          !compact &&
          (obs.trajectory == TrajectoryKind.worsening ||
              (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                  ((obs.direction == Direction.high &&
                          obs.changeDirection == NlgChangeDirection.up) ||
                      (obs.direction == Direction.low &&
                          obs.changeDirection == NlgChangeDirection.down))))) {
        variant = obs.direction == Direction.high
            ? (obs.changeDirection == NlgChangeDirection.up
                  ? 'worseningUp$parity'
                  : 'worseningHighDropped$parity')
            : (obs.changeDirection == NlgChangeDirection.down
                  ? 'worseningDown$parity'
                  : 'worseningLowRose$parity');
      } else if (obs.previousValue != null &&
          !compact &&
          obs.trajectory == TrajectoryKind.partialImprovement) {
        variant = obs.direction == Direction.high
            ? 'partialHigh'
            : 'partialLow';
      } else {
        variant = obs.direction == Direction.high
            ? 'high$parity'
            : 'low$parity';
      }
      final capSubj =
          (variant == 'high1' || variant == 'low1' || variant.endsWith('1'))
          ? subject
          : capitalizeFirst(subject);
      return _l10n.nlgVisitSingleCriticalNumeric(
        variant,
        capSubj,
        numKey,
        val,
        span,
      );
    }

    if (obs.isQualitative) {
      final valL = obs.value.toLowerCase();
      if (isUrine) {
        final analyte = switch (obs.urineAnalyteKind) {
          UrineAnalyteKind.blood => 'blood',
          UrineAnalyteKind.glucose => 'glucose',
          UrineAnalyteKind.protein => 'protein',
          UrineAnalyteKind.ketones => 'ketones',
          UrineAnalyteKind.nitrite => 'nitrites',
          UrineAnalyteKind.bilirubin => 'bilirubin',
          UrineAnalyteKind.leukocyteEsterase => 'leukocyte esterase',
          UrineAnalyteKind.none => '',
        };
        final isQty =
            obs.qualitativeGrade == QualitativeGradeKind.trace ||
            obs.qualitativeGrade == QualitativeGradeKind.small ||
            obs.qualitativeGrade == QualitativeGradeKind.moderate ||
            obs.qualitativeGrade == QualitativeGradeKind.large;
        final isPl =
            obs.urineAnalyteKind == UrineAnalyteKind.ketones ||
            obs.urineAnalyteKind == UrineAnalyteKind.nitrite;
        final base =
            (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
                obs.qualitativeGrade == QualitativeGradeKind.small)
            ? 'a small amount of blood was detected in my urine'
            : (isQty
                  ? '$valL $analyte ${isPl ? 'were' : 'was'} detected in my urine'
                  : '$analyte tested $valL in my urine');
        final prevP = (obs.previousValue != null && !compact)
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        return _l10n.nlgVisitSingleUrine(
          's${frameIndex % 3}',
          capitalizeFirst(base),
          base,
          prevP,
        );
      }
      if (obs.trajectory == TrajectoryKind.persistent ||
          (obs.previousValue != null &&
              obs.previousValue!.trim().toLowerCase() == valL)) {
        return _l10n.nlgVisitSingleQual(
          'persistent',
          capitalizeFirst(subject),
          '',
          valL,
        );
      }
      if (obs.previousValue != null && !compact) {
        return _l10n.nlgVisitSingleQual(
          'changed',
          capitalizeFirst(subject),
          obs.previousValue!.toLowerCase(),
          valL,
        );
      }
      return _l10n.nlgVisitSingleQual('other', subject, '', valL);
    }

    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    if ((obs.trajectory == TrajectoryKind.worsening ||
            (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                ((obs.direction == Direction.high &&
                        obs.changeDirection == NlgChangeDirection.up) ||
                    (obs.direction == Direction.low &&
                        obs.changeDirection == NlgChangeDirection.down)))) &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final hasSpan = !compact && obs.previousValue != null;
      final span = hasSpan
          ? 'from ${_span(obs.previousValue!, obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit, obs.value, obs.unit)}'
          : 'to $val';
      final dir = obs.direction == Direction.high ? 'up' : 'down';
      final slotIdx = frameIndex % 4;
      final slot = slotIdx == 3
          ? (hasSpan ? '${dir}3Span' : '${dir}3Compact')
          : '$dir$slotIdx';
      return _l10n.nlgVisitSingleShiftWorsening(
        slot,
        slotIdx == 0 ? capitalizeFirst(subject) : subject,
        span,
      );
    }

    if (obs.trajectory == TrajectoryKind.partialImprovement &&
        obs.previousValue != null &&
        !compact &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final span = _span(
        obs.previousValue!,
        obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit,
        obs.value,
        obs.unit,
      );
      final dir = obs.direction == Direction.high ? 'high' : 'low';
      final parity = frameIndex % 2;
      return _l10n.nlgVisitSingleShiftPartial(
        '$dir$parity',
        parity == 0 ? capitalizeFirst(subject) : subject,
        span,
        numKey,
      );
    }

    final side = switch (obs.direction) {
      Direction.high => 'above',
      Direction.low => 'below',
      _ => 'outside',
    };
    if (obs.trajectory == TrajectoryKind.persistent) {
      return _l10n.nlgVisitSingleShiftDefault(
        'persistent',
        capitalizeFirst(subject),
        numKey,
        side,
        val,
      );
    }
    final isS0 = frameIndex % 2 == 0;
    return _l10n.nlgVisitSingleShiftDefault(
      isS0 ? 's0' : 'other',
      isS0 ? subject : capitalizeFirst(subject),
      numKey,
      side,
      val,
    );
  }

  @override
  String visitMultiShiftQuestion(
    ObservationCluster cluster,
    int frameIndex, {
    required bool compact,
    int maxWords = 26,
  }) {
    final text = _en.visitMultiShiftQuestion(
      cluster,
      frameIndex,
      compact: compact,
      maxWords: maxWords,
    );
    if (cluster.severity == Severity.critical &&
        text.endsWith(' — do I need urgent follow-up?')) {
      final capBody = text.substring(
        0,
        text.length - ' — do I need urgent follow-up?'.length,
      );
      return _l10n.nlgVisitMultiQuestion('critical', capBody, capBody);
    }
    final slot = frameIndex % 4;
    if (slot == 1 &&
        text.startsWith('Could we review why ') &&
        text.endsWith('?')) {
      final body = text.substring(
        'Could we review why '.length,
        text.length - 1,
      );
      return _l10n.nlgVisitMultiQuestion('s1', capitalizeFirst(body), body);
    }
    if (slot == 2 && text.endsWith(' — should we look into that?')) {
      final capBody = text.substring(
        0,
        text.length - ' — should we look into that?'.length,
      );
      return _l10n.nlgVisitMultiQuestion('s2', capBody, capBody);
    }
    if (slot == 3 &&
        text.startsWith('Should we check why ') &&
        text.endsWith('?')) {
      final body = text.substring(
        'Should we check why '.length,
        text.length - 1,
      );
      return _l10n.nlgVisitMultiQuestion('s3', capitalizeFirst(body), body);
    }
    for (var i = 0; i < 3; i++) {
      const tails = [
        ' — should we follow up?',
        ' — should we look into that?',
        ' — should we talk about that?',
      ];
      if (text.endsWith(tails[i])) {
        final capBody = text.substring(0, text.length - tails[i].length);
        return _l10n.nlgVisitMultiQuestion('tail$i', capBody, capBody);
      }
    }
    return text;
  }

  @override
  String visitSingleUnretestedQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  }) {
    final isUrine =
        obs.isQualitative && obs.urineAnalyteKind != UrineAnalyteKind.none;
    final metricName = obs.isHba1c ? 'HbA1c' : inSentenceMetricName(obs.name);
    final subject = isUrine
        ? switch (obs.urineAnalyteKind) {
            UrineAnalyteKind.blood => 'blood in my urine',
            UrineAnalyteKind.glucose => 'glucose in my urine',
            UrineAnalyteKind.protein => 'protein in my urine',
            UrineAnalyteKind.ketones => 'ketones in my urine',
            UrineAnalyteKind.nitrite => 'nitrites in my urine',
            UrineAnalyteKind.bilirubin => 'bilirubin in my urine',
            UrineAnalyteKind.leukocyteEsterase =>
              'leukocyte esterase in my urine',
            UrineAnalyteKind.none => 'my $metricName',
          }
        : 'my $metricName';
    final isPlural = isUrine
        ? (obs.urineAnalyteKind == UrineAnalyteKind.ketones ||
              obs.urineAnalyteKind == UrineAnalyteKind.nitrite)
        : metricNumber(obs.name) == GrammaticalNumber.plural;
    final numKey = isPlural ? 'many' : 'singular';
    final bePast = isPlural ? 'were' : 'was';
    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final dateClause =
        (!compact && obs.severity == Severity.critical && obs.date.isNotEmpty)
        ? ' on ${obs.date}'
        : '';

    if (obs.severity == Severity.critical) {
      final critClause = obs.isQualitative
          ? 'tested ${obs.value.toLowerCase()} and $bePast flagged critical'
          : switch (obs.direction) {
              Direction.high => '$bePast critically high at $val',
              Direction.low => '$bePast critically low at $val',
              _ => '$bePast critically outside range at $val',
            };
      final isS0 = frameIndex % 2 == 0;
      return _l10n.nlgVisitSingleUnretestedCritical(
        isS0 ? 's0' : 'other',
        isS0 ? capitalizeFirst(subject) : subject,
        critClause,
        dateClause,
        numKey,
      );
    }
    if (obs.isQualitative) {
      return _l10n.nlgVisitSingleUnretestedQual(
        capitalizeFirst(subject),
        obs.value.toLowerCase(),
        numKey,
      );
    }
    final side = switch (obs.direction) {
      Direction.high => 'high',
      Direction.low => 'low',
      _ => 'other',
    };
    return _l10n.nlgVisitSingleUnretestedNumeric(
      frameIndex % 2 == 0 ? 's0' : 'other',
      side,
      metricName,
      val,
      subject,
      numKey,
    );
  }

  @override
  String visitMultiUnretestedQuestion(
    List<NormalizedObservation> obsList,
    int frameIndex, {
    required bool compact,
  }) {
    final text = _en.visitMultiUnretestedQuestion(
      obsList,
      frameIndex,
      compact: compact,
    );
    const critSuffix =
        ' were critically flagged — should we recheck them right away?';
    if (text.endsWith(critSuffix)) {
      final capItems = text.substring(0, text.length - critSuffix.length);
      return _l10n.nlgVisitMultiUnretested('critical', capItems, capItems);
    }
    if (text.startsWith('Should we recheck ') && text.endsWith('?')) {
      final items = text.substring(
        'Should we recheck '.length,
        text.length - 1,
      );
      return _l10n.nlgVisitMultiUnretested('s0', capitalizeFirst(items), items);
    }
    if (text.startsWith('Could we repeat ') && text.endsWith('?')) {
      final items = text.substring('Could we repeat '.length, text.length - 1);
      return _l10n.nlgVisitMultiUnretested(
        'other',
        capitalizeFirst(items),
        items,
      );
    }
    return text;
  }

  @override
  String visitOverflowQuestion(OverflowPlan overflow, {int maxWords = 26}) {
    final text = _en.visitOverflowQuestion(overflow, maxWords: maxWords);
    final critPrefix = 'Do we also need to urgently check ';
    final nonCritPrefix = 'Could we also check ';
    if (text.startsWith(critPrefix) && text.endsWith('?')) {
      return _l10n.nlgVisitOverflowQuestion(
        'critical',
        text.substring(critPrefix.length, text.length - 1),
      );
    }
    if (text.startsWith(nonCritPrefix) && text.endsWith('?')) {
      return _l10n.nlgVisitOverflowQuestion(
        'outside',
        text.substring(nonCritPrefix.length, text.length - 1),
      );
    }
    return text;
  }

  @override
  String visitHba1cQuestion(Hba1cDiscordance hba1c, {bool compact = false}) {
    final pct = hba1c.hba1cPercent.trim();
    final eag = hba1c.estimatedAverageGlucose.trim();
    final home = hba1c.homeAverageGlucose.trim();
    final unit = humanizeUnit(
      hba1c.glucoseUnit.isNotEmpty ? hba1c.glucoseUnit : 'mg/dL',
    );
    final winDays = hba1c.homeWindowDays ?? 90;
    return _l10n.nlgVisitHba1cQuestion(
      (eag.isNotEmpty && !compact) ? 'full' : 'compact',
      pct,
      eag,
      home,
      unit,
      winDays,
    );
  }

  String _trendSpan(InRangeTrend t, {bool withFrom = true}) {
    if (t.points.length >= 2 &&
        t.points.first.value.isNotEmpty &&
        t.points.last.value.isNotEmpty) {
      final u0 = t.points.first.unit.isNotEmpty ? t.points.first.unit : t.unit;
      final u1 = t.points.last.unit.isNotEmpty ? t.points.last.unit : t.unit;
      final span = _span(t.points.first.value, u0, t.points.last.value, u1);
      return withFrom ? 'from $span' : '($span)';
    }
    return '';
  }

  String _trendMetricName(InRangeTrend t) => t.isHba1c
      ? 'HbA1c'
      : inSentenceMetricName(t.test.trim().isNotEmpty ? t.test : 'a result');

  @override
  String visitTrendsQuestion(
    List<InRangeTrend> trends, {
    int frameIndex = 0,
    bool compact = false,
  }) {
    if (trends.length == 1) {
      final t = trends.first;
      final nm = _trendMetricName(t);
      final verb = switch (t.direction) {
        TrendDirection.up => 'trended up',
        TrendDirection.down => 'trended down',
        TrendDirection.none => 'shifted',
      };
      final sp = compact ? '' : _trendSpan(t);
      final clause = [
        nm,
        verb,
        if (sp.isNotEmpty) sp,
        'while still in range',
      ].join(' ');
      final relClause = [
        verb,
        if (sp.isNotEmpty) sp,
        'while still in range',
      ].join(' ');
      return _l10n.nlgVisitTrendQuestionSingle(
        frameIndex % 2 == 0 ? 's0' : 'other',
        clause,
        nm,
        relClause,
      );
    }

    final dirs = {for (final t in trends) t.direction};
    if (dirs.length == 1) {
      final parts = [
        for (final t in trends)
          compact
              ? _trendMetricName(t)
              : '${_trendMetricName(t)} ${_trendSpan(t, withFrom: false)}'
                    .trim(),
      ];
      return _l10n.nlgVisitTrendQuestionSameDir(
        listItems(parts),
        dirs.first.name,
      );
    }

    if (!compact) {
      final parts = [
        for (final t in trends)
          () {
            final nm = _trendMetricName(t);
            final verb = switch (t.direction) {
              TrendDirection.up => 'rose',
              TrendDirection.down => 'dropped',
              TrendDirection.none => 'shifted',
            };
            final sp = _trendSpan(t, withFrom: false);
            return 'my $nm $verb $sp'.trim();
          }(),
      ];
      final candidate = _l10n.nlgVisitTrendQuestionMixed(
        'full',
        listItems(parts),
      );
      if (candidate.split(RegExp(r'\s+')).length <= 26) return candidate;
    }

    final verbParts = [
      for (final t in trends)
        '${_trendMetricName(t)} ${switch (t.direction) {
          TrendDirection.up => 'rose',
          TrendDirection.down => 'dropped',
          TrendDirection.none => 'shifted',
        }}',
    ];
    return _l10n.nlgVisitTrendQuestionMixed('compact', listItems(verbParts));
  }

  String _homeFriendly(HomeMetricKind kind, String raw) => switch (kind) {
    HomeMetricKind.steps => 'daily steps',
    HomeMetricKind.exercise => 'daily exercise',
    HomeMetricKind.sleep => 'sleep',
    _ => inSentenceMetricName(raw),
  };

  String _homeVerb(NlgHomeMetricChange h) {
    final useIncDec =
        h.metricKind == HomeMetricKind.sleep ||
        h.metricKind == HomeMetricKind.exercise ||
        h.metricKind == HomeMetricKind.steps;
    return switch (h.direction) {
      NlgChangeDirection.up => useIncDec ? 'increased' : 'rose',
      NlgChangeDirection.down => useIncDec ? 'decreased' : 'dropped',
      _ => 'shifted',
    };
  }

  String _homeValSpan(NlgHomeMetricChange h) {
    final u =
        (h.metricKind == HomeMetricKind.steps &&
            h.unit.trim().toLowerCase() == 'steps')
        ? ''
        : h.unit;
    return '${formatNumericToken(h.previousAverage, locale: locale)} to ${formatValueUnit(h.currentAverage, u, locale: locale)}';
  }

  @override
  String visitHomesQuestion(
    List<NlgHomeMetricChange> homes, {
    required bool hasActionable,
    int frameIndex = 0,
    bool compact = false,
  }) {
    if (homes.length == 1) {
      final h = homes.first;
      final m = _homeFriendly(h.metricKind, h.metric);
      final rawSpan = _homeValSpan(h);
      final spanClause = compact ? '' : ' from $rawSpan';
      final isWeight =
          h.metricKind == HomeMetricKind.weight &&
          (h.direction == NlgChangeDirection.up ||
              h.direction == NlgChangeDirection.down);
      final clause = isWeight
          ? '${h.direction == NlgChangeDirection.up ? 'I gained weight' : 'I lost weight'}$spanClause'
          : 'my $m ${_homeVerb(h)}$spanClause';
      final String variant;
      if (h.polarity == HomeMetricPolarity.benignImprovement &&
          !hasActionable) {
        variant = 'benign';
      } else {
        final slot = frameIndex % 3;
        variant = slot == 0 ? 's0' : (slot == 1 && !isWeight ? 's1' : 'other');
      }
      return _l10n.nlgVisitHomeQuestionSingle(
        variant,
        capitalizeFirst(clause),
        m,
        _homeVerb(h),
        spanClause,
      );
    }

    final parts = <String>[];
    var prevWasMy = false;
    for (var i = 0; i < homes.length; i++) {
      final h = homes[i];
      if (h.metricKind == HomeMetricKind.weight &&
          (h.direction == NlgChangeDirection.up ||
              h.direction == NlgChangeDirection.down)) {
        final verbW = h.direction == NlgChangeDirection.up
            ? 'I gained weight'
            : 'I lost weight';
        final spanW = compact ? '' : ' (${_homeValSpan(h)})';
        parts.add('$verbW$spanW');
        prevWasMy = false;
      } else {
        final m = _homeFriendly(h.metricKind, h.metric);
        final verb = _homeVerb(h);
        final prefix = (i == 0 || !prevWasMy) ? 'my ' : '';
        parts.add(
          compact ? '$prefix$m $verb' : '$prefix$m $verb (${_homeValSpan(h)})',
        );
        prevWasMy = true;
      }
    }
    final body = listItems(parts);
    return _l10n.nlgVisitHomeQuestionMulti(
      frameIndex % 2 == 0 ? 's0' : 'other',
      capitalizeFirst(body),
      body,
    );
  }

  @override
  String visitBetweenVisitsQuestion(
    List<BetweenVisitMetric> items, {
    bool compact = false,
  }) {
    final parts = [
      for (final it in items)
        () {
          final m = switch (it.metricKind) {
            HomeMetricKind.steps => 'daily steps',
            HomeMetricKind.exercise => 'daily exercise',
            HomeMetricKind.sleep => 'sleep',
            _ => inSentenceMetricName(it.metric),
          };
          final u =
              (it.metricKind == HomeMetricKind.steps &&
                  it.unit.trim().toLowerCase() == 'steps')
              ? ''
              : it.unit;
          return compact
              ? 'my $m'
              : 'my $m averaged ${formatValueUnit(it.average, u, locale: locale)}';
        }(),
    ];
    final joined = listItems(parts);
    return _l10n.nlgVisitBetweenVisitsQuestion(
      compact ? 'compact' : 'full',
      joined,
      capitalizeFirst(joined),
      parts.length,
    );
  }

  @override
  String visitGapQuestion(TrackingGap gap, {bool compact = false}) {
    final m = switch (gap.metricKind) {
      HomeMetricKind.steps => 'daily steps',
      HomeMetricKind.exercise => 'daily exercise',
      HomeMetricKind.sleep => 'sleep',
      _ => inSentenceMetricName(gap.metric),
    };
    final isPlural =
        gap.metricKind == HomeMetricKind.steps ||
        metricNumber(gap.metric) == GrammaticalNumber.plural;
    final last = gap.lastReading.trim();
    return _l10n.nlgVisitGapQuestion(
      (last.isNotEmpty && !compact) ? 'withDate' : 'noDate',
      m,
      last,
      isPlural ? 'many' : 'singular',
    );
  }

  @override
  String visitRoutineQuestion() => _l10n.nlgVisitRoutineQuestion;
}
