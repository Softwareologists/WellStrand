import 'package:intl/intl.dart';

final DateFormat _defaultShortDateFormat = DateFormat('dd MMM yyyy', 'en_US');
final DateFormat _defaultHumanDateFormat = DateFormat('MMM d, yyyy', 'en_US');
final DateFormat _defaultMonthYearFormat = DateFormat('MMM yyyy', 'en_US');
final DateFormat _defaultShortMonthYearFormat = DateFormat('MMM yy', 'en_US');
final DateFormat _defaultShortDayMonthFormat = DateFormat('d MMM', 'en_US');
final DateFormat _isoDateFormat = DateFormat('yyyy-MM-dd', 'en_US');
final DateFormat _defaultTimestampFormat = DateFormat(
  'yyyy-MM-dd HH:mm',
  'en_US',
);

bool _usesDefaultEnglish(String? locale) =>
    locale == null || locale.isEmpty || locale == 'en' || locale == 'en_US';

String formatShortDate(DateTime date, {String? locale}) {
  final value = date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultShortDateFormat.format(value);
  }
  return DateFormat.yMMMd(locale).format(value);
}

String formatHumanDate(DateTime date, {bool utc = false, String? locale}) {
  final value = utc ? date.toUtc() : date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultHumanDateFormat.format(value);
  }
  return DateFormat.yMMMd(locale).format(value);
}

String formatHumanUtcDate(DateTime date, {String? locale}) =>
    formatHumanDate(date, utc: true, locale: locale);

String formatMonthYear(DateTime date, {String? locale}) {
  final value = date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultMonthYearFormat.format(value);
  }
  return DateFormat.yMMM(locale).format(value);
}

String formatShortMonthYear(DateTime date, {String? locale}) {
  final value = date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultShortMonthYearFormat.format(value);
  }
  return DateFormat.yMMM(locale).format(value);
}

String formatShortDayMonth(DateTime date, {bool utc = false, String? locale}) {
  final value = utc ? date.toUtc() : date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultShortDayMonthFormat.format(value);
  }
  return DateFormat.MMMd(locale).format(value);
}

String formatIsoDate(DateTime date, {bool utc = false}) =>
    _isoDateFormat.format(utc ? date.toUtc() : date.toLocal());

String formatTimestamp(DateTime date, {String? locale}) {
  final value = date.toLocal();
  if (_usesDefaultEnglish(locale)) {
    return _defaultTimestampFormat.format(value);
  }
  return DateFormat.yMd(locale).add_Hm().format(value);
}
