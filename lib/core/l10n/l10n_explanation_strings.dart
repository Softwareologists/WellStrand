import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/explanation_strings.dart';
import 'package:phr/core/l10n/l10n.dart';

class L10nExplanationStrings implements ExplanationStrings {
  const L10nExplanationStrings(this._l10n);

  final AppLocalizations _l10n;

  @override
  String get locale => _l10n.localeName;

  @override
  String get disclaimer => _l10n.explanationsDisclaimer(Brand.name);

  @override
  String resultCountSentence(int count) =>
      _l10n.explanationResultCountSentence(count);

  @override
  String get noneOutsideRange => _l10n.explanationNoneOutsideRange;

  @override
  String outsideRangeSentence(int count, String itemsList) =>
      _l10n.explanationOutsideRangeSentence(count, itemsList);

  @override
  String listItems(List<String> items) {
    if (items.length < 2) return items.join();
    final head = items.sublist(0, items.length - 1).join(', ');
    return _l10n.explanationListConjunction(head, items.last);
  }

  @override
  String comparedWithSentence({
    required String previousDate,
    required String test,
    required String previousValue,
    required String currentValueWithUnit,
  }) => _l10n.explanationComparedWithSentence(
    previousDate,
    test,
    previousValue,
    currentValueWithUnit,
  );

  @override
  String labChangeDirectionWord(String direction) => switch (direction) {
    'down' => _l10n.explanationDirectionDrop,
    'up' => _l10n.explanationDirectionRise,
    _ => _l10n.explanationDirectionChange,
  };

  @override
  String labChangeQuestion({
    required String test,
    required String previousValue,
    required String previousDate,
    required String latestValue,
    required String latestDate,
    required String directionWord,
  }) => _l10n.explanationQuestionLabChange(
    test,
    previousValue,
    previousDate,
    latestValue,
    latestDate,
    directionWord,
  );

  @override
  String get flagLow => _l10n.explanationFlagLow;

  @override
  String get flagHigh => _l10n.explanationFlagHigh;

  @override
  String notRetestedQuestion({
    required String test,
    required String flag,
    required String date,
  }) => _l10n.explanationQuestionNotRetested(test, flag, date);

  @override
  String homeMetricChangeQuestion({
    required String metric,
    required String previousAverage,
    required String previousStart,
    required String previousEnd,
    required String currentAverage,
    required String currentStart,
    required String currentEnd,
  }) => _l10n.explanationQuestionHomeMetricChange(
    metric,
    previousAverage,
    previousStart,
    previousEnd,
    currentAverage,
    currentStart,
    currentEnd,
  );

  @override
  String hba1cDifferenceQuestion({
    required String percent,
    required String date,
    required String estimatedAverageGlucose,
    required String homeAverageGlucose,
    required String glucoseUnit,
  }) => _l10n.explanationQuestionHba1cDifference(
    percent,
    date,
    estimatedAverageGlucose,
    homeAverageGlucose,
    glucoseUnit,
  );
}
