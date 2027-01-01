import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

/// What the cells of one table column hold.
enum ColumnRole { name, value, unit, range, flag, method, other }

enum LineKind {
  result,
  columnHeader,
  heading,

  /// Goes on with the name or the unit of the result above it.
  continuation,

  /// Starts the name of the result below it.
  namePrefix,

  /// Prints part of the range of the result below it.
  rangePrefix,
  other,
}

/// Neighbouring words of one line that belong together, such as "4.20 - 6.00".
class PageCell {
  const PageCell({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.role = ColumnRole.other,
    this.isResultText = false,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final ColumnRole role;

  /// Whether the layout model takes the words of this cell for a result.
  final bool isResultText;

  NormalizedPdfBlock toBlock() => NormalizedPdfBlock(
    text: text,
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
}

class PageLine {
  const PageLine({
    required this.kind,
    required this.cells,
    this.isUnderHeader = false,
    this.rangeColumn,
  });

  final LineKind kind;
  final List<PageCell> cells;

  /// Whether column headers are printed above this line.
  final bool isUnderHeader;

  /// Where the ranges of this line's table are printed, unless this line prints
  /// all bands of its range.
  final ({double left, double right})? rangeColumn;

  Iterable<PageCell> withRole(ColumnRole role) =>
      cells.where((cell) => cell.role == role);

  static final RegExp _wordRegex = RegExp('[A-Za-z]');

  /// The range of this line with the words printed between and after its limits,
  /// such as the next tier of "Acceptable <170   Borderline 170-".
  String get rangeText {
    final first = cells.indexWhere((cell) => cell.role == ColumnRole.range);
    if (first < 0) return '';
    final columnRight = rangeColumn?.right ?? cells[first].right;
    return [
      for (final (i, cell) in cells.indexed)
        if (cell.role == ColumnRole.range ||
            i > first &&
                cell.role == ColumnRole.other &&
                cell.left < columnRight &&
                _wordRegex.hasMatch(cell.text))
          cell.text,
    ].join(' ');
  }

  /// Whether this line prints different ranges without saying in the same cells
  /// whom or what each is for.
  bool get hasSeveralRanges =>
      {
        for (final cell in withRole(ColumnRole.range))
          if (!_wordRegex.hasMatch(cell.text)) cell.text.replaceAll(' ', ''),
      }.length >
      1;

  String textOf(ColumnRole role) =>
      withRole(role).map((cell) => cell.text).join(' ');
}
