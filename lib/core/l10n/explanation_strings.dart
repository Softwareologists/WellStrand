import 'package:phr/core/brand.dart';

/// Pure-Dart text provider for report summaries and visit questions so
/// `domain/` stays free of Flutter localization dependencies.
abstract interface class ExplanationStrings {
  String get locale;

  String get disclaimer;

  String resultCountSentence(int count);

  String get noneOutsideRange;

  String outsideRangeSentence(int count, String itemsList);

  String listItems(List<String> items);

  String comparedWithSentence({
    required String previousDate,
    required String test,
    required String previousValue,
    required String currentValueWithUnit,
  });

  String labChangeDirectionWord(String direction);

  String labChangeQuestion({
    required String test,
    required String previousValue,
    required String previousDate,
    required String latestValue,
    required String latestDate,
    required String directionWord,
  });

  String get flagLow;

  String get flagHigh;

  String notRetestedQuestion({
    required String test,
    required String flag,
    required String date,
  });

  String homeMetricChangeQuestion({
    required String metric,
    required String previousAverage,
    required String previousStart,
    required String previousEnd,
    required String currentAverage,
    required String currentStart,
    required String currentEnd,
  });

  String hba1cDifferenceQuestion({
    required String percent,
    required String date,
    required String estimatedAverageGlucose,
    required String homeAverageGlucose,
    required String glucoseUnit,
  });
}

class EnglishExplanationStrings implements ExplanationStrings {
  const EnglishExplanationStrings();

  @override
  String get locale => 'en_US';

  @override
  String get disclaimer =>
      '${Brand.name} explains your results in plain words. It doesn\'t give '
      'medical advice. Talk to your doctor about what your results mean for you.';

  @override
  String resultCountSentence(int count) =>
      'This report has $count ${count == 1 ? 'result' : 'results'}.';

  @override
  String get noneOutsideRange => 'None are outside the range.';

  @override
  String outsideRangeSentence(int count, String itemsList) =>
      '${count == 1 ? '1 is' : '$count are'} outside the range: $itemsList.';

  @override
  String listItems(List<String> items) {
    if (items.length < 2) return items.join();
    return '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
  }

  @override
  String comparedWithSentence({
    required String previousDate,
    required String test,
    required String previousValue,
    required String currentValueWithUnit,
  }) =>
      'Compared with $previousDate, $test went from $previousValue to '
      '$currentValueWithUnit.';

  @override
  String labChangeDirectionWord(String direction) => switch (direction) {
    'down' => 'drop',
    'up' => 'rise',
    _ => 'change',
  };

  @override
  String labChangeQuestion({
    required String test,
    required String previousValue,
    required String previousDate,
    required String latestValue,
    required String latestDate,
    required String directionWord,
  }) =>
      'My $test went from $previousValue on $previousDate to $latestValue on '
      '$latestDate. Is this $directionWord of any concern?';

  @override
  String get flagLow => 'low';

  @override
  String get flagHigh => 'high';

  @override
  String notRetestedQuestion({
    required String test,
    required String flag,
    required String date,
  }) =>
      'My $test was flagged $flag on $date and hasn\'t been retested since. '
      'Is it time to recheck it?';

  @override
  String homeMetricChangeQuestion({
    required String metric,
    required String previousAverage,
    required String previousStart,
    required String previousEnd,
    required String currentAverage,
    required String currentStart,
    required String currentEnd,
  }) =>
      'My average $metric was $previousAverage from $previousStart to '
      '$previousEnd and $currentAverage from $currentStart to $currentEnd. '
      'Is this change of any concern?';

  @override
  String hba1cDifferenceQuestion({
    required String percent,
    required String date,
    required String estimatedAverageGlucose,
    required String homeAverageGlucose,
    required String glucoseUnit,
  }) =>
      'My HbA1c of $percent% on $date corresponds to an estimated average '
      'glucose of $estimatedAverageGlucose $glucoseUnit, while my home '
      'readings in the 90 days before averaged '
      '$homeAverageGlucose $glucoseUnit. Is this difference of any concern?';
}
