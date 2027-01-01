import 'package:equatable/equatable.dart';

/// What a printed word is for, in the order of the layout model's outputs.
enum WordRole {
  testName,
  value,
  textValue,
  unit,
  refRange,
  refRangeContinuation,
  refCondition,
  flag,
  section,
  method,
  previousValue,
  columnHeader,
  interpretationTable,
  reportDate,
  reportTitle,
  labName,
  patientMeta,
  header,
  footer,
  noise,
}

/// The layout model's reading of one word, with a confidence from 0 to 1.
class WordLabel extends Equatable {
  const WordLabel(this.role, this.confidence);

  final WordRole role;
  final double confidence;

  @override
  List<Object?> get props => [role, confidence];
}

class PdfTextBlock extends Equatable {
  const PdfTextBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.label,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final WordLabel? label;

  PdfTextBlock withLabel(WordLabel? label) => PdfTextBlock(
    text: text,
    left: left,
    top: top,
    right: right,
    bottom: bottom,
    label: label,
  );

  @override
  List<Object?> get props => [text, left, top, right, bottom, label];
}

class IngestedPdfPage extends Equatable {
  const IngestedPdfPage({
    required this.pageNumber,
    required this.width,
    required this.height,
    required this.fullText,
    required this.blocks,
    required this.isLikelyScanned,
  });

  final int pageNumber;
  final double width;
  final double height;
  final String fullText;
  final List<PdfTextBlock> blocks;
  final bool isLikelyScanned;

  IngestedPdfPage copyWith({
    List<PdfTextBlock>? blocks,
    bool? isLikelyScanned,
  }) {
    return IngestedPdfPage(
      pageNumber: pageNumber,
      width: width,
      height: height,
      fullText: fullText,
      blocks: blocks ?? this.blocks,
      isLikelyScanned: isLikelyScanned ?? this.isLikelyScanned,
    );
  }

  @override
  List<Object?> get props => [
    pageNumber,
    width,
    height,
    fullText,
    blocks,
    isLikelyScanned,
  ];
}

class IngestedPdfDocument extends Equatable {
  const IngestedPdfDocument({
    required this.fileName,
    required this.sha256,
    required this.sizeBytes,
    required this.pages,
  });

  final String fileName;
  final String sha256;
  final int sizeBytes;
  final List<IngestedPdfPage> pages;

  bool get hasScannedPages => pages.any((p) => p.isLikelyScanned);

  String get combinedText => pages.map((p) => p.fullText).join('\n\n');

  @override
  List<Object?> get props => [fileName, sha256, sizeBytes, pages];
}

class RenderedPagePreview {
  const RenderedPagePreview({
    required this.pageNumber,
    required this.width,
    required this.height,
    required this.rgbaBytes,
  });

  final int pageNumber;
  final int width;
  final int height;
  final List<int> rgbaBytes;
}
