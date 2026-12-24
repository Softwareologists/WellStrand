import 'package:intl/intl.dart';

final DateFormat _shortDateFormat = DateFormat('dd MMM yyyy', 'en_US');
final DateFormat _humanDateFormat = DateFormat('MMM d, yyyy', 'en_US');
final DateFormat _monthYearFormat = DateFormat('MMM yyyy', 'en_US');
final DateFormat _shortMonthYearFormat = DateFormat('MMM yy', 'en_US');
final DateFormat _shortDayMonthFormat = DateFormat('d MMM', 'en_US');
final DateFormat _isoDateFormat = DateFormat('yyyy-MM-dd', 'en_US');
final DateFormat _timestampFormat = DateFormat('yyyy-MM-dd HH:mm', 'en_US');

String formatShortDate(DateTime date) =>
    _shortDateFormat.format(date.toLocal());

String formatHumanDate(DateTime date, {bool utc = false}) =>
    _humanDateFormat.format(utc ? date.toUtc() : date.toLocal());

String formatHumanUtcDate(DateTime date) => formatHumanDate(date, utc: true);

String formatMonthYear(DateTime date) =>
    _monthYearFormat.format(date.toLocal());

String formatShortMonthYear(DateTime date) =>
    _shortMonthYearFormat.format(date.toLocal());

String formatShortDayMonth(DateTime date, {bool utc = false}) =>
    _shortDayMonthFormat.format(utc ? date.toUtc() : date.toLocal());

String formatIsoDate(DateTime date, {bool utc = false}) =>
    _isoDateFormat.format(utc ? date.toUtc() : date.toLocal());

String formatTimestamp(DateTime date) =>
    _timestampFormat.format(date.toLocal());
