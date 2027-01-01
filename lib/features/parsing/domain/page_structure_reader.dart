import 'dart:math';

import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/core/normalization/reference_range_tiers.dart';
import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/status_vocabulary.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/page_structure.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

enum _Content { number, limit, range, unit, status, flag, text }

class _Cell {
  _Cell(NormalizedPdfBlock block, {required this.isFirst})
    : text = block.text,
      left = block.left,
      top = block.top,
      right = block.right,
      bottom = block.bottom,
      height = max(4, block.bottom - block.top),
      _labels = [?block.label];

  String text;
  final double left;
  double top;
  double right;
  double bottom;
  final double height;
  bool isFirst;

  /// A serial number or a test code printed before the name.
  bool isRowNumber = false;
  _Content content = _Content.text;
  ColumnRole? headerRole;

  /// Whether the title above this cell names a whole range, not one band of it.
  bool isUnderRangeTitle = false;
  ColumnRole role = ColumnRole.other;

  /// The title of the band this range stands under, such as "Borderline", or
  /// nothing when another range of the band already has it.
  String? band;

  /// Whether this is the range of an abnormal band printed beside the normal
  /// one.
  bool isOtherBand = false;

  final List<WordLabel> _labels;

  double get center => (left + right) / 2;

  static const Map<WordRole, ColumnRole> _columnOf = {
    WordRole.testName: ColumnRole.name,
    WordRole.value: ColumnRole.value,
    WordRole.textValue: ColumnRole.value,
    WordRole.unit: ColumnRole.unit,
    WordRole.refRange: ColumnRole.range,
    WordRole.flag: ColumnRole.flag,
    WordRole.method: ColumnRole.method,
    WordRole.previousValue: ColumnRole.other,
  };

  /// Whether these words, unknown to the app, are a result for the layout model.
  bool get isResultText =>
      !isFirst &&
      (content == _Content.text || content == _Content.status) &&
      !PageStructureReader._negationRegex.hasMatch(text) &&
      labelShareOf(ColumnRole.value) > 0.8;

  /// How sure the layout model is, from 0 to 1, that this cell is a [column].
  double labelShareOf(ColumnRole column) =>
      _labels
          .where((label) => _columnOf[label.role] == column)
          .fold(0.0, (sum, label) => sum + label.confidence) /
      max(1, _labels.length);

  /// Whether the layout model gives this cell a part in a result.
  bool get hasColumnLabel =>
      _labels.any((label) => _columnOf.containsKey(label.role));

  bool standsUnder(_Cell title) =>
      left < title.right + 0.5 * height && right > title.left - 0.5 * height;

  bool alignsWith(_Cell other) {
    final tolerance = 0.6 * height;
    return (left - other.left).abs() < tolerance ||
        (right - other.right).abs() < tolerance ||
        (center - other.center).abs() < tolerance;
  }

  bool isOnLineOf(_Cell other) =>
      (top + bottom - other.top - other.bottom).abs() < height;

  void add(NormalizedPdfBlock block, {String separator = ' '}) {
    text = '$text$separator${block.text}';
    top = min(top, block.top);
    right = max(right, block.right);
    bottom = max(bottom, block.bottom);
    if (block.label case final label?) _labels.add(label);
  }
}

/// Finds the cells of a page and the column each one belongs to.
///
/// A column is a set of cells with the same kind of content whose edges or
/// centres line up. Its role comes from that content and from the header
/// printed above it, so a header word the app does not know only makes that
/// one column unused.
class PageStructureReader {
  const PageStructureReader({this.testCodeOf});

  /// The code of the test called [name], if the app knows it.
  final String? Function(String name, String? unit)? testCodeOf;

  static const SectionClassifier _classifier = SectionClassifier();

  static final RegExp _numberRegex = RegExp(
    r'^(?:[<>]\s*=?|≤|≥)?\s*[+-]?(?:\d(?:[\d.,]*\d)?|\.\d+)[.*]?$',
  );
  static final RegExp _openComparatorRegex = RegExp(
    r'(?:[<>≤≥]|[<>]\s*or)\s*=?$',
    caseSensitive: false,
  );
  static final RegExp _dashRegex = RegExp(r'^(?:[-–—~]+|to)$');
  static final RegExp _endsWithDashRegex = RegExp(r'\d\s*(?:[-–—~]+|to)$');
  static final RegExp _upperPartRegex = RegExp(r'^[-–—]\s*\d[\d.,]*$');
  static final RegExp _spanRegex = RegExp(
    r'^[<>≤≥]?\s*\d[\d.,]*\s*[-–—~]+\s*[<>≤≥]?\s*\d[\d.,]*$',
  );
  static final RegExp _decimalMarkRegex = RegExp(r'[.,]$');
  static final RegExp _limitStartRegex = RegExp(r'^[<>≤≥.\d]');
  static final RegExp _plainWordRegex = RegExp(r'^[A-Za-z]{4,}$');
  static final RegExp _unknownUnitRegex = RegExp(
    r"^[a-zA-Zµμ%\[][^\s/():]{0,10}/(?![A-Z][a-z]{2})[^\s:)]{1,12}$|^/[^\s:]{1,8}$",
  );
  static final RegExp _resultRangeRegex = RegExp(
    r'^(?:in|within|out\s+of|outside)\s+range$',
    caseSensitive: false,
  );
  static final RegExp _signRegex = RegExp(r'^[-+*]$');
  static final RegExp _markerRegex = RegExp(r'^[↑↓▲▼*]+$');
  static final RegExp _digitsRegex = RegExp(r'^\.?\d[\d.,]*$');
  static final RegExp _scaledUnitRegex = RegExp(
    r'^x?\s*10\s*[\^*eE]?\s*[³⁶⁹\d]+\s*/',
    caseSensitive: false,
  );

  static const Map<_Content, Map<ColumnRole, double>> _prior = {
    _Content.number: {
      ColumnRole.value: 3,
      ColumnRole.range: 0.05,
      ColumnRole.other: 0.5,
    },
    _Content.limit: {
      ColumnRole.range: 1,
      ColumnRole.value: 0.9,
      ColumnRole.other: 0.1,
    },
    _Content.range: {
      ColumnRole.range: 3,
      ColumnRole.value: 0.1,
      ColumnRole.other: 0.1,
    },
    _Content.unit: {
      ColumnRole.unit: 3,
      ColumnRole.method: 0.5,
      ColumnRole.other: 0.1,
    },
    _Content.status: {
      ColumnRole.value: 1,
      ColumnRole.range: 0.5,
      ColumnRole.flag: 0.3,
      ColumnRole.name: 0.1,
      ColumnRole.other: 0.2,
    },
    _Content.flag: {ColumnRole.flag: 3},
    _Content.text: {
      ColumnRole.name: 0.5,
      ColumnRole.method: 0.5,
      ColumnRole.range: 0.3,
      ColumnRole.unit: 0.3,
      ColumnRole.value: 0.1,
      ColumnRole.flag: 0.2,
      ColumnRole.other: 0.6,
    },
  };

  /// The columns the layout model may decide on. The others follow from the
  /// content itself, which the model reads less reliably.
  static const Map<_Content, Set<ColumnRole>> _openRoles = {
    _Content.number: {ColumnRole.value, ColumnRole.other},
    _Content.status: {ColumnRole.value, ColumnRole.range, ColumnRole.other},
    _Content.text: {ColumnRole.unit, ColumnRole.method},
  };

  static const Map<ColumnRole, Set<String>> _headerWords = {
    ColumnRole.other: {'previous', 'prior', 'last', 'history', 'lab'},
    ColumnRole.range: {
      'reference',
      'ref',
      'bio',
      'biological',
      'interval',
      'range',
      'normal',
    },
    ColumnRole.value: {
      'result',
      'results',
      'value',
      'values',
      'observed',
      'current',
    },
    ColumnRole.unit: {'unit', 'units', 'uom'},
    ColumnRole.method: {'method', 'methodology', 'technology', 'technique'},
    ColumnRole.name: {
      'test',
      'tests',
      'analyte',
      'parameter',
      'investigation',
      'component',
      'description',
    },
    ColumnRole.flag: {'flag', 'flags', 'status', 'abnormal'},
  };

  /// The lines of a page in reading order: where tables stand side by side, all
  /// of the left one comes before the right one.
  List<List<NormalizedPdfBlock>> inReadingOrder(
    List<List<NormalizedPdfBlock>> lines,
  ) => _inReadingOrder([for (final line in lines) _withoutCopies(line)]);

  /// The words of [line] without those drawn a second time over themselves to
  /// look bold.
  static List<NormalizedPdfBlock> _withoutCopies(
    List<NormalizedPdfBlock> line,
  ) => [
    for (final (i, block) in line.indexed)
      if (i == 0 ||
          block.text != line[i - 1].text ||
          block.left > (line[i - 1].left + line[i - 1].right) / 2)
        block,
  ];

  List<List<NormalizedPdfBlock>> _inReadingOrder(
    List<List<NormalizedPdfBlock>> lines,
  ) {
    final space = _wordSpaceOf(lines);
    final cellLines = _cellLinesOf(lines, space);
    final split = _secondTable([
      for (final line in lines) _headerCellsOf(line, space),
    ]);
    if (split == null) return lines;
    final gutter = split.left - cellLines[split.line].first.height;

    bool isCrossed(int line) => cellLines[line].any(
      (cell) => cell.left < gutter && cell.right > split.left + 2,
    );
    if (isCrossed(split.line)) return lines;
    var start = split.line;
    while (start > 0 && !isCrossed(start - 1)) {
      start--;
    }
    var end = split.line + 1;
    while (end < lines.length && !isCrossed(end)) {
      end++;
    }
    final blocks = lines.sublist(start, end).expand((line) => line);
    List<List<NormalizedPdfBlock>> side({required bool isLeft}) =>
        _inReadingOrder(
          SpatialPageTextFormatter.rowsByMidY([
            for (final block in blocks)
              if ((block.left < gutter) == isLeft) block,
          ]),
        );
    return [
      ...lines.take(start),
      ...side(isLeft: true),
      ...side(isLeft: false),
      ..._inReadingOrder(lines.sublist(end)),
    ];
  }

  /// Where a table starts that has another table on its left. Both print a
  /// header for the name and the value.
  static ({int line, double left})? _secondTable(List<List<_Cell>> lines) {
    final tables = <({int line, double left, double right})>[];
    for (final (i, cells) in lines.indexed) {
      double? left;
      for (final cell in cells) {
        final role = _headerRoleOf(cell.text);
        if (role == ColumnRole.name) left ??= cell.left;
        if ((role == ColumnRole.value ||
                ReferenceRangeTiers.isLabel(cell.text)) &&
            left != null) {
          tables.add((line: i, left: left, right: cell.right));
          left = null;
        }
      }
    }
    for (final table in tables) {
      if (tables.any((other) => other.right < table.left)) {
        return (line: table.line, left: table.left);
      }
    }
    return null;
  }

  List<PageLine> read(List<List<NormalizedPdfBlock>> lines) {
    final space = _wordSpaceOf(lines);
    final cellLines = _cellLinesOf(lines, space);
    final isHeader = [for (final cells in cellLines) _isHeader(cells)];
    _applyHeaders(cellLines, isHeader);

    var cellTable = 0;
    final tables = <int, List<_Cell>>{};
    for (final (i, cells) in cellLines.indexed) {
      if (isHeader[i]) {
        cellTable++;
      } else if (cells.length > 1 && !_isRangeLine(cells)) {
        (tables[cellTable] ??= []).addAll(cells);
      }
    }
    for (final cells in tables.values) {
      for (final cell in cells) {
        cell.role = _roleOf(cell, cells);
      }
    }

    final kinds = _kindsOf(cellLines, isHeader);

    var table = 0;
    final tableOfLine = [
      for (final header in isHeader) header ? ++table : table,
    ];
    final rangeColumns = <int, ({double left, double right})>{};
    for (final (i, cells) in cellLines.indexed) {
      if (isHeader[i] || cells.length < 2) continue;
      for (final cell in cells) {
        if (cell.role != ColumnRole.range) continue;
        final known = rangeColumns[tableOfLine[i]];
        rangeColumns[tableOfLine[i]] = (
          left: min(known?.left ?? cell.left, cell.left),
          right: max(known?.right ?? cell.right, cell.right),
        );
      }
    }

    _markRangesAbove(kinds, cellLines, [
      for (final table in tableOfLine) rangeColumns[table],
    ]);

    return [
      for (final (i, cells) in cellLines.indexed)
        PageLine(
          kind: kinds[i],
          cells: [
            for (final cell in cells.where((cell) => !cell.isOtherBand))
              PageCell(
                text: '${cell.band ?? ''} ${cell.text}'.trim(),
                left: cell.left,
                top: cell.top,
                right: cell.right,
                bottom: cell.bottom,
                role: cell.role,
                isResultText: cell.isResultText,
              ),
          ],
          isUnderHeader: tableOfLine[i] > 0,
          rangeColumn:
              cells.any((cell) => cell.band != null || cell.isOtherBand)
              ? null
              : rangeColumns[tableOfLine[i]],
        ),
    ];
  }

  /// Marks the lines of the range column that are printed above the result they
  /// belong to, as when a tall range is centred on its row. They stand closer
  /// to that result than to what is printed above them.
  static void _markRangesAbove(
    List<LineKind> kinds,
    List<List<_Cell>> lines,
    List<({double left, double right})?> rangeColumns,
  ) {
    bool isRangeText(int line) {
      final column = rangeColumns[line];
      return column != null &&
          kinds[line] == LineKind.other &&
          lines[line].isNotEmpty &&
          lines[line].every(
            (cell) =>
                cell.center > column.left - cell.height &&
                cell.center < column.right + cell.height,
          );
    }

    for (final (row, kind) in kinds.indexed) {
      if (kind != LineKind.result) continue;
      double gapAbove(int line) => line == 0 || lines[line - 1].isEmpty
          ? double.infinity
          : lines[line].first.top - lines[line - 1].first.top;
      var start = row;
      var widest = row;
      while (start > 0 && isRangeText(start - 1)) {
        start--;
        if (gapAbove(start) > gapAbove(widest)) widest = start;
      }
      if (widest < row &&
          gapAbove(row) < 2 * lines[row].first.height &&
          gapAbove(widest) > 1.25 * gapAbove(row) &&
          lines.sublist(widest, row).any((cells) => cells.any(_isRange))) {
        kinds.fillRange(widest, row, LineKind.rangePrefix);
      }
    }
  }

  /// A result has a name and a value. It also prints a unit, a range or a
  /// status, or its value stands in the value column of rows that do. A line
  /// that starts right under the value of the row above is a note about it.
  static List<bool> _findResults(List<List<_Cell>> lines, List<bool> isHeader) {
    _Cell? valueOf(List<_Cell> cells) {
      final value = cells.indexWhere((cell) => cell.role == ColumnRole.value);
      return value > 0 &&
              cells.take(value).any((cell) => cell.role == ColumnRole.name)
          ? cells[value]
          : null;
    }

    final values = [
      for (final (i, cells) in lines.indexed)
        isHeader[i] ? null : valueOf(cells),
    ];
    bool isRow(List<_Cell> cells) =>
        !_isRangeLine(cells) &&
        (cells.where(_isRange).length < 3 || cells.any(_isBand)) &&
        cells.every((cell) => cell.text.length < 80);
    final proven = [
      for (final (i, cells) in lines.indexed)
        values[i] != null &&
            isRow(cells) &&
            (values[i]!.content == _Content.status ||
                cells.any(
                  (cell) =>
                      cell.content == _Content.unit ||
                      cell.role == ColumnRole.unit &&
                          cell.headerRole == ColumnRole.unit &&
                          cell.text.length < 16 &&
                          !cell.text.contains(' ') ||
                      cell.content == _Content.range ||
                      cell != values[i] &&
                          (cell.content == _Content.limit ||
                              cell.content == _Content.status &&
                                  cell.role == ColumnRole.range),
                )),
    ];
    _Cell? above;
    for (final (i, cells) in lines.indexed) {
      if (isHeader[i]) above = null;
      if (!proven[i]) continue;
      if (above != null &&
          cells.length < 5 &&
          (above.left - cells.first.left).abs() < 0.6 * cells.first.height) {
        proven[i] = false;
        values[i] = null;
      } else {
        above = values[i];
      }
    }
    final first = proven.indexOf(true);
    final last = proven.lastIndexOf(true);
    return [
      for (final (i, value) in values.indexed)
        proven[i] ||
            value != null &&
                i > first - 3 &&
                i < last + 3 &&
                isRow(lines[i]) &&
                lines[i].every(
                  (cell) => cell.isFirst || cell.text.length < 25,
                ) &&
                values.indexed.any(
                  (other) => proven[other.$1] && value.alignsWith(other.$2!),
                ),
    ];
  }

  /// Whether a line prints part of a range, such as "Adult Male:   5 - 100".
  static bool _isRangeLine(List<_Cell> cells) {
    final label = _nameCellOf(cells).text;
    return ReferenceRangeReader.isLabel(label) ||
        _openComparatorRegex.hasMatch(label) ||
        label.endsWith('=');
  }

  static _Cell _nameCellOf(List<_Cell> cells) =>
      cells.first.isRowNumber ? cells[1] : cells.first;

  List<LineKind> _kindsOf(List<List<_Cell>> lines, List<bool> isHeader) {
    final isResult = _findResults(lines, isHeader);
    final kinds = [
      for (final (i, result) in isResult.indexed)
        isHeader[i]
            ? LineKind.columnHeader
            : result
            ? LineKind.result
            : LineKind.other,
    ];
    final names = {
      for (final (i, cells) in lines.indexed)
        if (isResult[i]) i: _nameOf(cells),
    };
    final nameRight = [
      for (final (i, cells) in lines.indexed)
        if (isResult[i]) _nameCellOf(cells).right,
    ].fold(0.0, max);
    final gaps = [
      for (var i = 1; i < lines.length; i++)
        if (isResult[i] && isResult[i - 1])
          lines[i].first.top - lines[i - 1].first.bottom,
    ]..sort();
    final usualGap = gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2];
    double bottomAbove(int line) =>
        lines.take(line).lastWhere((cells) => cells.isNotEmpty).first.bottom;
    int? row;
    for (final (i, cells) in lines.indexed) {
      if (cells.isEmpty) {
        kinds[i] = LineKind.continuation;
        continue;
      }
      if (kinds[i] == LineKind.result) row = i;
      if (kinds[i] != LineKind.other) continue;
      final below = i + 1 < lines.length ? kinds[i + 1] : LineKind.other;
      if (row != null && _continuesUnit(lines[row], cells)) {
        kinds[i] = LineKind.continuation;
        continue;
      }
      final gapBelow = below == LineKind.result
          ? lines[i + 1].first.top - cells.first.bottom
          : double.infinity;
      final height = cells.first.height;
      bool hangsOver(_Cell name) =>
          usualGap > 0.8 * height &&
          gapBelow < 0.5 * usualGap &&
          i > 0 &&
          (kinds[i - 1] == LineKind.result ||
              kinds[i - 1] == LineKind.continuation ||
              lines[i - 1].every((cell) => !_isText(cell))) &&
          cells.first.top - bottomAbove(i) < usualGap + height &&
          _sharesNameColumn(name, cells.first);
      if (_isText(cells.first) &&
          cells.length > 1 &&
          cells.skip(1).every((cell) => _isRange(cell) || !_isNumeric(cell)) &&
          cells.any(_isRange) &&
          gapBelow < height &&
          hangsOver(_nameCellOf(lines[i + 1])) &&
          !_classifier.isHeading(cells.first.text)) {
        kinds[i] = LineKind.namePrefix;
        for (final cell in cells) {
          cell.role = cell.isFirst ? ColumnRole.name : ColumnRole.other;
        }
        row = null;
        continue;
      }
      if (!cells.every(_isText) ||
          cells.length > 2 ||
          _isNote(cells.map((cell) => cell.text).join(' '))) {
        row = null;
        continue;
      }
      final text = cells.first.text;
      final isTight =
          row != null &&
          cells.first.top - bottomAbove(i) <
              usualGap - 0.15 * cells.first.height;
      if (below == LineKind.columnHeader && cells.length == 1 && !isTight) {
        kinds[i] = LineKind.heading;
        row = null;
        continue;
      }
      final gapAbove = row == null
          ? double.infinity
          : cells.first.top - bottomAbove(i);
      if (row != null &&
          gapAbove < height &&
          gapAbove < gapBelow + 0.3 * height &&
          _sharesNameColumn(_nameCellOf(lines[row]), cells.first) &&
          _continuesName(
            names[row]!,
            text,
            _unitOf(lines[row]),
            isTight: isTight,
            wouldFit: _wouldFit(
              _nameCellOf(lines[row]),
              cells.first,
              nameRight,
            ),
          )) {
        names[row] = '${names[row]} $text';
        kinds[i] = LineKind.continuation;
        cells.first.role = ColumnRole.name;
        if (cells.length > 1) _continuesUnit(lines[row], [cells.last]);
        continue;
      }
      if (gapBelow < height &&
          gapBelow < gapAbove + 0.3 * height &&
          _sharesNameColumn(_nameCellOf(lines[i + 1]), cells.first) &&
          _startsName(
            text,
            names[i + 1]!,
            _unitOf(lines[i + 1]),
            isTight: hangsOver(_nameCellOf(lines[i + 1])),
            hangsBelow:
                _nameCellOf(lines[i + 1]).left > cells.first.left + height &&
                (i + 2 == lines.length ||
                    kinds[i + 2] != LineKind.result ||
                    _nameCellOf(lines[i + 2]).left < cells.first.left + height),
          )) {
        kinds[i] = LineKind.namePrefix;
        cells.first.role = ColumnRole.name;
      } else if (_classifier.isHeading(text) ||
          cells.length == 1 &&
              i > 0 &&
              gapBelow < double.infinity &&
              cells.first.top - bottomAbove(i) >
                  max(1.5 * usualGap, 0.5 * height) &&
              _isTitle(text)) {
        kinds[i] = LineKind.heading;
      }
      row = null;
    }
    return kinds;
  }

  static final RegExp _unfinishedRegex = RegExp(r'[,/&(\-–]$|\([^)]*$');

  /// Whether [line] goes on with the test name of the row above it. It does
  /// when it is in parentheses, when the longer name is another known test, when
  /// its first word had no room above, or when it stands closer than another row
  /// would. Capitals
  /// under a name in mixed case are a heading.
  bool _continuesName(
    String name,
    String line,
    String? unit, {
    required bool isTight,
    required bool wouldFit,
  }) {
    if (line.startsWith('(') || _unfinishedRegex.hasMatch(name)) return true;
    if (_isCapitals(line) && !_isCapitals(name)) return false;
    final code = testCodeOf?.call(name, unit);
    final joined = testCodeOf?.call('$name $line', unit);
    return joined != null && joined != code ||
        (isTight || !wouldFit) && !_classifier.isHeading(line);
  }

  static bool _wouldFit(_Cell name, _Cell line, double columnRight) {
    final firstWord = line.text.split(' ').first.length / line.text.length;
    return name.right + firstWord * (line.right - line.left) < columnRight;
  }

  /// Whether a line under a result explains it, as "Method: Enzymatic" does.
  static bool _isNote(String text) =>
      text.length > 60 ||
      MultiLineRangeParser.isStopCueLine(text) ||
      MultiLineRangeParser.isRefCueLine(text) ||
      ReportTextUtils.isMetadataLabel(text) ||
      ReportTextUtils.isMethodName(text);

  /// Whether the name of the row below starts on [line]: the joined name is a
  /// known test that neither part is, the line starts a row that is [isTight]
  /// while other rows stand apart, or that one row [hangsBelow] with an unknown name,
  /// indented as only it is.
  bool _startsName(
    String line,
    String name,
    String? unit, {
    required bool isTight,
    required bool hangsBelow,
  }) {
    if (_unfinishedRegex.hasMatch(line)) return true;
    if (_isCapitals(line) != _isCapitals(name) || _classifier.isHeading(line)) {
      return false;
    }
    if (isTight) return true;
    final code = testCodeOf?.call(name, unit);
    if (hangsBelow && code == null) return true;
    final joined = testCodeOf?.call('$line $name', unit);
    return joined != null &&
        joined != code &&
        joined != testCodeOf?.call(line, unit);
  }

  static bool _isNumeric(_Cell cell) => cell.content == _Content.number;

  static bool _isCapitals(String text) {
    final letters = RegExp('[A-Za-z]').allMatches(text).length;
    final capitals = RegExp('[A-Z]').allMatches(text).length;
    return capitals >= 0.8 * letters;
  }

  /// Whether every word of [text] starts with a capital, as in "Bone Markers".
  static bool _isTitle(String text) =>
      _titleRegex.hasMatch(text) && text.split(' ').length < 6;

  static final RegExp _titleRegex = RegExp(
    r"^[A-Z][A-Za-z'.-]*(?: (?:[A-Z(][A-Za-z').-]*|&|/|-|and|of))*:?$",
  );

  static bool _isText(_Cell cell) =>
      cell.content == _Content.text || cell.content == _Content.unit;

  static bool _sharesNameColumn(_Cell name, _Cell line) =>
      line.left > name.left - 2.5 * line.height &&
      line.left < name.left + 2.5 * line.height;

  static String _nameOf(List<_Cell> cells) => cells
      .where((cell) => cell.role == ColumnRole.name)
      .map((cell) => cell.text)
      .join(' ');

  static String? _unitOf(List<_Cell> cells) => cells
      .where((cell) => cell.role == ColumnRole.unit)
      .map((cell) => cell.text)
      .firstOrNull;

  static bool _continuesUnit(List<_Cell> row, List<_Cell> cells) {
    final unit = row.where((cell) => cell.role == ColumnRole.unit).firstOrNull;
    if (unit == null || cells.length != 1 || !unit.alignsWith(cells.single)) {
      return false;
    }
    if (!unit.text.endsWith('/') &&
        !UnitParser.looksLikeUnit('${unit.text}${cells.single.text}')) {
      return false;
    }
    cells.single.role = ColumnRole.unit;
    return true;
  }

  static bool _isRange(_Cell cell) =>
      cell.content == _Content.range || cell.content == _Content.limit;

  static _Content _contentOf(String text, {required bool isFirst}) {
    if (_markerRegex.hasMatch(text)) return _Content.flag;
    if (_numberRegex.hasMatch(text)) {
      return _digitsRegex.hasMatch(text) ? _Content.number : _Content.limit;
    }
    if (_spanRegex.hasMatch(text)) return _Content.range;
    final range = ReferenceRangeReader.expression(text);
    if (range.hasLimits && (!isFirst || range.before.isEmpty)) {
      return _Content.range;
    }
    if (ReportTextUtils.isAbnormalFlagCell(text)) return _Content.flag;
    if (_isUnit(text)) return _Content.unit;
    if (ReportTextUtils.isStatusText(ReportTextUtils.stripAbnormalFlag(text))) {
      return _Content.status;
    }
    return !isFirst && _unknownUnitRegex.hasMatch(text)
        ? _Content.unit
        : _Content.text;
  }

  static bool _isUnit(String text) =>
      !_plainWordRegex.hasMatch(text) && UnitParser.looksLikeUnit(text) ||
      _scaledUnitRegex.hasMatch(text);

  /// The usual space between two words of this page, in text heights.
  static double _wordSpaceOf(List<List<NormalizedPdfBlock>> lines) {
    final gaps = <double>[
      for (final line in lines)
        for (var i = 1; i < line.length; i++)
          (line[i].left - line[i - 1].right) /
              max(4, line[i - 1].bottom - line[i - 1].top),
    ].where((gap) => gap > 0 && gap < 1.5).toList()..sort();
    return gaps.isEmpty ? 0.3 : gaps[gaps.length ~/ 2].clamp(0.2, 0.8);
  }

  static List<List<_Cell>> _cellLinesOf(
    List<List<NormalizedPdfBlock>> lines,
    double space,
  ) {
    var header = const <_Cell>[];
    final valueColumns = [
      for (final line in lines) ?_firstValueOf(line, space),
    ];
    final cellLines = [
      for (final line in lines)
        if (_headerCellsOf(line, space) case final cells when _isHeader(cells))
          header = cells
        else
          _cellsOf(line, space, header, valueColumns),
    ];
    for (var i = 1; i < cellLines.length; i++) {
      _joinNegation(cellLines[i - 1], cellLines[i]);
    }
    _readBands(cellLines);
    return cellLines;
  }

  /// The cells of [cells] that name bands, such as "Optimal" and "High Risk",
  /// or the lower and the upper limit, when the line is a row of such titles.
  static List<_Cell> _bandTitlesOf(List<_Cell> cells) {
    final titles = [
      for (final cell in cells)
        if (ReferenceRangeTiers.isLabel(cell.text) ||
            _lowTitleRegex.hasMatch(cell.text) ||
            _highTitleRegex.hasMatch(cell.text))
          cell,
    ];
    return titles.length > 1 &&
            (_isHeader(cells) || titles.first == cells.first)
        ? titles
        : const [];
  }

  static final RegExp _lowTitleRegex = _limitTitleRegex('low(?:er)?|min');
  static final RegExp _highTitleRegex = _limitTitleRegex(
    'high(?:er)?|upper|max',
  );

  static RegExp _limitTitleRegex(String words) => RegExp(
    r'^(?:(?:ref(?:erence)?|normal)\.?\s+)?'
    '(?:$words)'
    r'(?:imum)?\.?(?:\s+(?:limit|value|range|ref(?:erence)?))?$',
    caseSensitive: false,
  );

  /// Gives every range that stands in a column of its own for one band the
  /// title of that column. Where the table also prints the normal band, the
  /// others are set aside. Such ranges at the start of a line belong to the
  /// result above or below that prints none.
  static void _readBands(List<List<_Cell>> lines) {
    var header = const <_Cell>[];
    var titles = const <_Cell>[];
    for (final (i, cells) in lines.indexed) {
      if (cells.isEmpty) continue;
      final named = _bandTitlesOf(cells);
      if (_isHeader(cells)) {
        bool isBeside(_Cell title) =>
            title.right < cells.first.left || title.left > cells.last.right;
        titles = [...titles.where(isBeside), ...named];
        header = [...header.where(isBeside), ...cells];
        _joinLimits(lines.sublist(i + 1), header, titles);
        continue;
      }
      if (named.isNotEmpty) {
        titles = named;
        header = [
          for (final title in header)
            if (!cells.any(title.standsUnder)) title,
          ...cells,
        ];
        _joinLimits(lines.sublist(i + 1), header, titles);
        continue;
      }
      if (titles.isEmpty) continue;
      final normalTitles = [
        for (final title in header)
          if (titles.contains(title)
              ? ReferenceRangeTiers.isFavourableLabel(title.text)
              : _headerRoleOf(title.text) == ColumnRole.range)
            title,
      ];
      final ranges = {
        for (final cell in cells)
          if (_isRange(cell))
            cell: ?[
              ...titles,
              ...normalTitles,
            ].where(cell.standsUnder).firstOrNull,
      };
      final bands = ranges.values.toSet();
      if (bands.length < 2) continue;
      for (final MapEntry(key: cell, value: title) in ranges.entries) {
        if (normalTitles.isNotEmpty && !normalTitles.contains(title)) {
          cell.isOtherBand = true;
        } else {
          cell.band = bands.remove(title) && titles.contains(title)
              ? title.text
              : '';
        }
      }
      cells.removeWhere(
        (cell) =>
            _notApplicableRegex.hasMatch(cell.text) &&
            titles.any(cell.standsUnder),
      );
      final own = cells
          .takeWhile((cell) => _isRange(cell) || _isUnitCell(cell))
          .toList();
      if (own.where(_isBand).length < 2) continue;
      final row = _rowWithoutRange(lines, i);
      if (row == null) continue;
      if (!row.skip(1).any(_isNumeric)) {
        row.skip(1).firstWhere(_isRange).content = _Content.number;
      }
      row.addAll(own);
      cells.removeRange(0, own.length);
      cells.firstOrNull?.isFirst = true;
      if (row.any(_isUnitCell) || i + 1 == lines.length) continue;
      if (lines[i + 1] case [final unit]
          when _isUnit(unit.text) && !_sharesNameColumn(row.first, unit)) {
        row.add(unit..isFirst = false);
        lines[i + 1].clear();
      }
    }
  }

  static bool _isBand(_Cell cell) => cell.band != null || cell.isOtherBand;

  /// The result next to [line] whose range the bands on that line are: the one
  /// above, or the one below where every row above has its range already.
  static List<_Cell>? _rowWithoutRange(List<List<_Cell>> lines, int line) {
    final bands = lines[line].first;
    final reach = 1.5 * bands.height;
    bool isWithoutRange(List<_Cell> row) {
      final numbers = row.skip(1).where(_isNumeric).length;
      final limits = row.skip(1).where(_isRange).length;
      return row.length > 1 &&
          row.first.left <= bands.left &&
          !row.any(_isBand) &&
          (limits == 0 && numbers > 0 || limits == 1 && numbers == 0);
    }

    for (final row in lines.take(line).toList().reversed) {
      if (row.isEmpty) continue;
      if (row.any(_isBand) || _isHeader(row) || _bandTitlesOf(row).isNotEmpty) {
        break;
      }
      if (isWithoutRange(row)) {
        return bands.top - row.first.bottom <= reach ? row : null;
      }
    }
    if (line + 1 == lines.length) return null;
    final below = lines[line + 1];
    return isWithoutRange(below) && below.first.top - bands.bottom <= reach
        ? below
        : null;
  }

  /// Joins the numbers that [lines] print under a title for the lower and one
  /// for the upper limit to ranges. Where no line prints both, a number is a
  /// result in the column that says what it means.
  static void _joinLimits(
    List<List<_Cell>> lines,
    List<_Cell> header,
    List<_Cell> titles,
  ) {
    final lowTitle = titles
        .where((title) => _lowTitleRegex.hasMatch(title.text))
        .firstOrNull;
    final highTitle = titles
        .where((title) => _highTitleRegex.hasMatch(title.text))
        .firstOrNull;
    if (lowTitle == null || highTitle == null) return;
    _Cell? under(_Cell title, List<_Cell> cells) => cells
        .skip(1)
        .where(
          (cell) =>
              _isNumeric(cell) &&
              header.every(
                (other) =>
                    _headerDistance(cell, title) <=
                    _headerDistance(cell, other),
              ),
        )
        .firstOrNull;
    final rows = [
      for (final cells in lines.takeWhile((cells) => !_isHeader(cells)))
        (
          cells: cells,
          low: under(lowTitle, cells),
          high: under(highTitle, cells),
        ),
    ];
    if (!rows.any((row) => row.low != null && row.high != null)) return;
    for (final (:cells, :low, :high) in rows) {
      final limit = low ?? high;
      if (limit == null) continue;
      limit
        ..text = high == null
            ? '>= ${low!.text}'
            : low == null
            ? '<= ${high.text}'
            : '${low.text} - ${high.text}'
        ..content = _Content.range;
      if (low == null || high == null) continue;
      if (cells.indexOf(high) == cells.indexOf(low) + 1) low.right = high.right;
      cells.remove(high);
    }
  }

  static final RegExp _notApplicableRegex = RegExp(
    r'^n/?a$',
    caseSensitive: false,
  );

  static bool _isUnitCell(_Cell cell) => cell.content == _Content.unit;

  static final RegExp _negationRegex = RegExp(
    r'^(?:not|non-?)$',
    caseSensitive: false,
  );

  /// Completes a "Not" or "Non" in [cells] with the word printed under it in
  /// [below], as in "Not / Detected". Alone, the second word would say the opposite.
  static void _joinNegation(List<_Cell> cells, List<_Cell> below) {
    for (final cell in cells.skip(1)) {
      if (!_negationRegex.hasMatch(cell.text)) continue;
      final rest = below
          .where((other) => (other.left - cell.left).abs() < 0.6 * cell.height)
          .firstOrNull;
      if (rest == null || rest.top - cell.bottom > cell.height) continue;
      cell.text = '${cell.text} ${rest.text}';
      cell.content = _contentOf(cell.text, isFirst: false);
      if (below.length > 1) below.remove(rest);
    }
  }

  static List<_Cell> _cellsOf(
    List<NormalizedPdfBlock> line,
    double space,
    List<_Cell> header,
    List<NormalizedPdfBlock> valueColumns,
  ) {
    final cells = <_Cell>[];
    for (final (i, block) in line.indexed) {
      if (cells.isNotEmpty &&
          !_startsColumn(cells.last, block, header) &&
          !_startsValues(cells.last, block, space, valueColumns) &&
          _tryJoin(
            cells.last,
            block,
            space,
            hasValueAfter: () => _hasValueAfter(line, i, space, header),
            isSpan: () => _isSpan(line, i, header),
          )) {
        continue;
      }
      final isAfterNumber =
          cells.length == 1 &&
          _digitsRegex.hasMatch(cells.single.text) &&
          _contentOf(block.text, isFirst: true) == _Content.text;
      if (isAfterNumber) cells.single.isRowNumber = true;
      cells.add(_Cell(block, isFirst: cells.isEmpty || isAfterNumber));
    }
    for (final (i, cell) in cells.indexed) {
      cell.content =
          _signRegex.hasMatch(cell.text) &&
              i + 1 < cells.length &&
              _numberRegex.hasMatch(cells[i + 1].text)
          ? _Content.flag
          : _contentOf(cell.text, isFirst: cell.isFirst);
    }
    for (final (i, cell) in cells.indexed) {
      if (cell.isResultText &&
          cells.first.labelShareOf(ColumnRole.name) > 0.8) {
        cell.content = _Content.status;
      }
      if (cell.content == _Content.range &&
          ReportTextUtils.isCountRange(cell.text) &&
          !cells
              .take(i)
              .any(
                (other) =>
                    _isRange(other) || _isNumeric(other) && !other.isRowNumber,
              ) &&
          cells.skip(i + 1).where(_isRange).length == 1) {
        cell.content = _Content.status;
      }
    }
    return cells;
  }

  /// Whether [block] starts right under the header of the values and [cell]
  /// stands before it.
  static bool _startsColumn(
    _Cell cell,
    NormalizedPdfBlock block,
    List<_Cell> header,
  ) => header
      .skip(1)
      .any(
        (title) =>
            _headerRoleOf(title.text) == ColumnRole.value &&
            (title.left - block.left).abs() < 0.3 * cell.height &&
            cell.left < title.left - cell.height &&
            block.left - cell.right > 0.3 * cell.height,
      );

  /// The cells of a line read as a column header, where a word for another kind
  /// of column starts a new cell however close it stands.
  static List<_Cell> _headerCellsOf(
    List<NormalizedPdfBlock> line,
    double space,
  ) {
    final cells = <_Cell>[];
    for (final block in line) {
      if (cells.isNotEmpty) {
        final cell = cells.last;
        final gap = block.left - cell.right;
        final role = _headerRoleOf(block.text);
        final startsBand =
            gap > 1.5 * space * cell.height &&
            ReferenceRangeTiers.isLabel(cell.text) &&
            ReferenceRangeTiers.isLabel(block.text);
        if (!startsBand &&
            gap < _wideSpace(space) * cell.height &&
            (role == null ||
                _headerRoleOf(cell.text) == null ||
                role == _headerRoleOf(cell.text))) {
          cell.add(block);
          continue;
        }
      }
      cells.add(_Cell(block, isFirst: cells.isEmpty));
    }
    return cells;
  }

  /// The first number of [line] that stands well apart from the words before it.
  static NormalizedPdfBlock? _firstValueOf(
    List<NormalizedPdfBlock> line,
    double space,
  ) {
    for (var i = 1; i < line.length; i++) {
      if (!_numberRegex.hasMatch(line[i].text)) continue;
      final previous = line[i - 1];
      final height = max(4, previous.bottom - previous.top);
      return line[i].left - previous.right > _wideSpace(space) * height
          ? line[i]
          : null;
    }
    return null;
  }

  /// Whether [block] is a number close after a long name that lines up with the
  /// results of other rows.
  static bool _startsValues(
    _Cell cell,
    NormalizedPdfBlock block,
    double space,
    List<NormalizedPdfBlock> valueColumns,
  ) {
    final tolerance = 0.3 * cell.height;
    return cell.isFirst &&
        _numberRegex.hasMatch(block.text) &&
        block.left - cell.right > 1.3 * space * cell.height &&
        valueColumns
                .where(
                  (value) =>
                      (value.left - block.left).abs() < tolerance ||
                      (value.right - block.right).abs() < tolerance,
                )
                .length >
            1;
  }

  /// Whether the dash at [index] stands between the limits of a range. A dash
  /// before another range, or under a header of its own, marks an empty cell.
  static bool _isSpan(
    List<NormalizedPdfBlock> line,
    int index,
    List<_Cell> header,
  ) {
    if (index + 1 == line.length) return true;
    final dash = line[index];
    final next = line[index + 1];
    final height = max(4, next.bottom - next.top);
    return _limitStartRegex.hasMatch(next.text) &&
        !_spanRegex.hasMatch(next.text) &&
        (index + 2 == line.length ||
            !_dashRegex.hasMatch(line[index + 2].text)) &&
        !header.any(
          (title) =>
              _headerRoleOf(title.text) != ColumnRole.range &&
              (title.left - dash.left).abs() < height &&
              title.left > line[index - 1].right,
        );
  }

  /// Whether a later cell holds the result, so the number at [index] belongs to
  /// the name, as in "CA 125   37.1" and "HIV 1 Antibody   Negative".
  static bool _hasValueAfter(
    List<NormalizedPdfBlock> line,
    int index,
    double space,
    List<_Cell> header,
  ) {
    final valueTitle = header
        .where((title) => _headerRoleOf(title.text) == ColumnRole.value)
        .firstOrNull;
    bool isStatusResult(NormalizedPdfBlock block) =>
        (_negationRegex.hasMatch(block.text) ||
            ReportTextUtils.isStatusText(block.text)) &&
        (valueTitle == null
            ? !_isWideGap(line, index + 1, space)
            : _Cell(block, isFirst: false).standsUnder(valueTitle));
    for (var i = index + 1; i < line.length; i++) {
      final previous = line[i - 1];
      if (_isWideGap(line, i, space) &&
          (isStatusResult(line[i]) ||
              _numberRegex.hasMatch(line[i].text) &&
                  !_dashRegex.hasMatch(previous.text) &&
                  !_openComparatorRegex.hasMatch(previous.text))) {
        return true;
      }
    }
    return false;
  }

  static bool _isWideGap(
    List<NormalizedPdfBlock> line,
    int index,
    double space,
  ) {
    final previous = line[index - 1];
    return line[index].left - previous.right >
        _wideSpace(space) * max(4, previous.bottom - previous.top);
  }

  static double _wideSpace(double space) => max(1, 2 * space);

  /// Whether a [range] such as "83 - 1" or "0.2 - 1." lacks the digits in
  /// [next].
  static bool _isCutOff(String range, String next) {
    if (_decimalMarkRegex.hasMatch(range) || next.startsWith('.')) return true;
    final limits = _plainNumberRegex
        .allMatches(range)
        .map((match) => double.parse(match.group(0)!.replaceAll(',', '')))
        .toList();
    return limits.length == 2 && limits.last < limits.first;
  }

  static final RegExp _plainNumberRegex = RegExp(r'\d+(?:,\d{3})*(?:\.\d+)?');

  /// Adds [block] to [cell] when both print one thing: the words of a name, the
  /// pieces of a range, or a number the PDF broke into fragments.
  static bool _tryJoin(
    _Cell cell,
    NormalizedPdfBlock block,
    double space, {
    required bool Function() hasValueAfter,
    required bool Function() isSpan,
  }) {
    final gap = block.left - cell.right;
    final height = cell.height;
    final previous = cell.text;
    final content = _contentOf(previous, isFirst: cell.isFirst);
    final next = _contentOf(block.text, isFirst: false);
    final isPieceOfNumber =
        gap > -0.1 * height &&
        gap < 0.3 * space * height &&
        _digitsRegex.hasMatch(block.text);

    if (_openComparatorRegex.hasMatch(previous) && gap < 4 * height ||
        gap < 2 * height &&
            (content == _Content.number &&
                    _dashRegex.hasMatch(block.text) &&
                    isSpan() ||
                _endsWithDashRegex.hasMatch(previous) &&
                    _limitStartRegex.hasMatch(block.text))) {
      cell.add(block);
      return true;
    }
    if (content == _Content.number &&
        _upperPartRegex.hasMatch(block.text) &&
        gap < 0.8 * height) {
      cell.add(block);
      return true;
    }
    if ((content == _Content.range || content == _Content.limit) &&
        _digitsRegex.hasMatch(block.text) &&
        gap < (_isCutOff(previous, block.text) ? 0.8 : 0.9 * space) * height) {
      cell.add(block, separator: '');
      return true;
    }
    if (block.text.startsWith('(') &&
        content == _Content.text &&
        next == _Content.text &&
        gap < 2 * height) {
      cell.add(block);
      return true;
    }
    if (content == _Content.number &&
        !cell.isFirst &&
        isPieceOfNumber &&
        (block.bottom - cell.bottom).abs() < 0.1 * height &&
        (block.top - cell.top).abs() < 0.1 * height &&
        _digitsRegex.hasMatch('$previous${block.text}')) {
      cell.add(block, separator: '');
      return true;
    }
    if (gap >= _wideSpace(space) * height) return false;

    final isPlainSpace = gap < 1.3 * space * height;
    final isNumeric =
        content == _Content.number ||
        content == _Content.limit ||
        content == _Content.range;
    final nextIsNumeric =
        next == _Content.number ||
        next == _Content.limit ||
        next == _Content.range;
    final joins = cell.isFirst
        ? !nextIsNumeric || hasValueAfter()
        : content == _Content.unit
        ? !nextIsNumeric &&
              (isPlainSpace ||
                  _isUnit('$previous ${block.text}') ||
                  _isUnit('$previous${block.text}'))
        : content != _Content.flag &&
              next != _Content.flag &&
              !isNumeric &&
              (isPlainSpace ||
                  next == _Content.text ||
                  next == _Content.status);
    if (!joins) return false;
    cell.add(block);
    return true;
  }

  /// A column header names at least two kinds of columns, or the tests and the
  /// bands of their ranges, each in its own cell. A status such as "Normal" may
  /// also be a result, so it does not make a line a header.
  static bool _isHeader(List<_Cell> cells) {
    final roles = <ColumnRole>{};
    final ofStatuses = <ColumnRole>{};
    for (final cell in cells) {
      if (_headerRoleOf(cell.text) case final role?) {
        (StatusVocabulary.isStatus(cell.text) ? ofStatuses : roles).add(role);
      }
    }
    if (roles.length > 1) roles.addAll(ofStatuses);
    final bands = {
      for (final cell in cells)
        if (ReferenceRangeTiers.isLabel(cell.text)) cell.text.toLowerCase(),
    };
    if (roles.contains(ColumnRole.name) && bands.length > 1) {
      roles.add(ColumnRole.range);
    }
    return roles.length > 1 &&
        cells.every((cell) => cell.text.length <= 40) &&
        cells.every((cell) => !_digitsRegex.hasMatch(cell.text)) &&
        (roles.contains(ColumnRole.value) ||
            roles.contains(ColumnRole.name) &&
                roles.contains(ColumnRole.range));
  }

  static ColumnRole? _headerRoleOf(String text) {
    if (_resultRangeRegex.hasMatch(text)) return ColumnRole.value;
    final words = text
        .toLowerCase()
        .split(RegExp(r'[^a-z]+'))
        .where((word) => word.isNotEmpty)
        .toSet();
    for (final MapEntry(key: role, value: known) in _headerWords.entries) {
      if (words.intersection(known).isNotEmpty) return role;
    }
    return null;
  }

  static void _applyHeaders(List<List<_Cell>> lines, List<bool> isHeader) {
    List<_Cell>? header;
    for (final (i, cells) in lines.indexed) {
      if (isHeader[i]) {
        header = cells;
        for (final cell in cells) {
          cell.headerRole = _headerRoleOf(cell.text);
        }
        final bands = _bandTitlesOf(cells);
        for (final title in bands) {
          title.headerRole = ColumnRole.range;
        }
        if (bands.isEmpty &&
            cells.every((cell) => cell.headerRole != ColumnRole.value)) {
          cells
                  .skip(1)
                  .where((cell) => cell.headerRole == null)
                  .firstOrNull
                  ?.headerRole =
              ColumnRole.value;
        }
        for (final cell in cells) {
          cell.headerRole ??= ColumnRole.other;
        }
      } else if (header != null) {
        _matchToHeader(cells, header);
      }
    }
  }

  /// Gives every cell the role of the header cell printed above it. Cells and
  /// header cells keep their order, and two cells share a header cell only when
  /// no other one is near.
  static void _matchToHeader(List<_Cell> cells, List<_Cell> header) {
    const unmatched = 3.0;
    const shared = 2.0;
    final previous = List.filled(header.length + 1, 0.0);
    final choices = <List<int>>[];
    for (final cell in cells) {
      final cost = List.filled(header.length + 1, double.infinity);
      final choice = List.filled(header.length + 1, -1);
      for (var last = 0; last <= header.length; last++) {
        for (var title = 0; title <= last; title++) {
          final isFree = title < last;
          if (last == 0) continue;
          final before = previous[isFree ? title : last];
          final total =
              before +
              _headerDistance(cell, header[last - 1]) +
              (isFree ? 0 : shared);
          if (total < cost[last]) {
            cost[last] = total;
            choice[last] = isFree ? title : last;
          }
        }
        final skipped = previous[last] + unmatched;
        if (skipped < cost[last]) {
          cost[last] = skipped;
          choice[last] = -1;
        }
      }
      choices.add(choice);
      previous.setAll(0, cost);
    }

    var last = 0;
    for (var i = 1; i < previous.length; i++) {
      if (previous[i] < previous[last]) last = i;
    }
    for (var i = cells.length - 1; i >= 0; i--) {
      final choice = choices[i][last];
      if (choice == -1) continue;
      final title = header[last - 1];
      cells[i]
        ..headerRole = title.headerRole
        ..isUnderRangeTitle = _headerRoleOf(title.text) == ColumnRole.range;
      last = choice;
    }
  }

  static double _headerDistance(_Cell cell, _Cell title) {
    final gap = max(title.left - cell.right, cell.left - title.right);
    final offset = [
      (cell.left - title.left).abs(),
      (cell.right - title.right).abs(),
      (cell.center - title.center).abs(),
    ].reduce(min);
    return (max(0, gap) + 0.1 * offset) / cell.height;
  }

  /// Whether a status such as "Not Detected" is the expected value: no header
  /// says otherwise, it follows the result on its line and its column prints
  /// ranges.
  static bool _isExpectedValue(_Cell cell, List<_Cell> tableCells) =>
      (cell.headerRole ?? ColumnRole.range) == ColumnRole.range &&
      !ReportTextUtils.isCountRange(cell.text) &&
      tableCells.any(
        (other) => other.content == _Content.range && other.alignsWith(cell),
      ) &&
      tableCells.any(
        (other) =>
            !other.isFirst &&
            (other.content == _Content.number ||
                other.content == _Content.status) &&
            other.right <= cell.left &&
            other.isOnLineOf(cell),
      );

  /// Whether a limit such as "<5.0" is a range or a value: it is the range when
  /// a number stands before it or when its column prints ranges, and the value
  /// when its column prints numbers.
  static ColumnRole? _limitRoleOf(_Cell cell, List<_Cell> tableCells) {
    var ranges = 0;
    var numbers = 0;
    for (final other in tableCells) {
      if (other.content == _Content.number) {
        if (other.right <= cell.left && other.isOnLineOf(cell)) {
          return ColumnRole.range;
        }
        if (other.alignsWith(cell)) numbers++;
      }
      if (other.content == _Content.range && other.alignsWith(cell)) ranges++;
    }
    if (ranges == numbers) return null;
    return ranges > numbers ? ColumnRole.range : ColumnRole.value;
  }

  /// The column of [cell], decided together by all cells in line with it that
  /// hold the same kind of content: by that content, by the headers above them
  /// and, where the content fits several columns, by the layout model.
  static ColumnRole _roleOf(_Cell cell, List<_Cell> tableCells) {
    if (cell.isRowNumber) return ColumnRole.other;
    if (_isBand(cell)) return ColumnRole.range;
    if (_isNumeric(cell) &&
        cell.isUnderRangeTitle &&
        tableCells.any(
          (other) => _isNumeric(other) && other.headerRole == ColumnRole.value,
        )) {
      return ColumnRole.other;
    }
    final votes = <ColumnRole, int>{};
    var voters = 0;
    final open = ReportTextUtils.isCountRange(cell.text)
        ? const <ColumnRole>{}
        : _openRoles[cell.content] ?? const {};
    if (cell.content == _Content.status && _isExpectedValue(cell, tableCells)) {
      return ColumnRole.range;
    }
    final labelled = <_Cell>[];
    for (final other in tableCells) {
      if (other.content != cell.content || !cell.alignsWith(other)) continue;
      if (other.hasColumnLabel) labelled.add(other);
      final role = other.headerRole;
      if (role == null) continue;
      votes[role] = (votes[role] ?? 0) + 1;
      voters++;
    }
    if (cell.content == _Content.limit) {
      final role = _limitRoleOf(cell, tableCells);
      if (role != null) return role;
    }
    var best = ColumnRole.other;
    var bestScore = 0.0;
    for (final MapEntry(key: role, value: prior)
        in _prior[cell.content]!.entries) {
      if (role == ColumnRole.name && !cell.isFirst) continue;
      final share = voters == 0 ? 0.0 : (votes[role] ?? 0) / voters;
      final labelShare = labelled.isEmpty || !open.contains(role)
          ? 0.0
          : labelled.fold(0.0, (sum, other) => sum + other.labelShareOf(role)) /
                labelled.length;
      final score = prior * (0.05 + share + 0.5 * labelShare);
      if (score > bestScore) {
        best = role;
        bestScore = score;
      }
    }
    return cell.isFirst &&
            (cell.content == _Content.text || cell.content == _Content.unit)
        ? ColumnRole.name
        : best;
  }
}
