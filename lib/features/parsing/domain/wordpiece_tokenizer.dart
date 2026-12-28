import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart WordPiece tokenizer reading HuggingFace `tokenizer.json` files
/// (e.g. `loinc_tokenizer.json`).
class WordPieceTokenizer {
  WordPieceTokenizer({
    required Map<String, int> vocab,
    this.unkToken = '[UNK]',
    this.clsToken = '[CLS]',
    this.sepToken = '[SEP]',
    this.padToken = '[PAD]',
    this.continuingSubwordPrefix = '##',
    this.doLowerCase = true,
    this.maxInputCharsPerWord = 100,
  }) : _vocab = vocab,
       unkId = vocab[unkToken] ?? 100,
       clsId = vocab[clsToken] ?? 101,
       sepId = vocab[sepToken] ?? 102,
       padId = vocab[padToken] ?? 0;

  factory WordPieceTokenizer.fromJsonString(String jsonText) {
    final map = jsonDecode(jsonText) as Map<String, dynamic>;
    final model = (map['model'] as Map<String, dynamic>?) ?? const {};
    final rawVocab = (model['vocab'] as Map<String, dynamic>?) ?? const {};
    final vocab = <String, int>{
      for (final entry in rawVocab.entries)
        entry.key: (entry.value as num).toInt(),
    };
    final normalizer = map['normalizer'] as Map<String, dynamic>?;
    final lowercase = (normalizer?['lowercase'] as bool?) ?? true;
    return WordPieceTokenizer(
      vocab: vocab,
      unkToken: (model['unk_token'] as String?) ?? '[UNK]',
      continuingSubwordPrefix:
          (model['continuing_subword_prefix'] as String?) ?? '##',
      doLowerCase: lowercase,
      maxInputCharsPerWord:
          (model['max_input_chars_per_word'] as num?)?.toInt() ?? 100,
    );
  }

  final Map<String, int> _vocab;
  final String unkToken;
  final String clsToken;
  final String sepToken;
  final String padToken;
  final String continuingSubwordPrefix;
  final bool doLowerCase;
  final int maxInputCharsPerWord;

  final int unkId;
  final int clsId;
  final int sepId;
  final int padId;

  static final RegExp _tokenRegex = RegExp(r'[A-Za-z0-9]+|[^\sA-Za-z0-9]');

  List<int> encodeSingle(String text, {int maxLength = 64}) {
    final input = doLowerCase ? text.toLowerCase() : text;
    final ids = <int>[clsId];
    final bodyLimit = maxLength - 2;
    for (final match in _tokenRegex.allMatches(input)) {
      if (ids.length - 1 >= bodyLimit) break;
      final word = match.group(0)!;
      final subIds = _tokenizeWord(word);
      for (final id in subIds) {
        if (ids.length - 1 >= bodyLimit) break;
        ids.add(id);
      }
    }
    ids.add(sepId);
    return ids;
  }

  ({Int64List inputIds, Int64List attentionMask, int batchSize, int seqLen})
  encodeBatch(List<String> texts, {int maxLength = 64}) {
    if (texts.isEmpty) {
      return (
        inputIds: Int64List(0),
        attentionMask: Int64List(0),
        batchSize: 0,
        seqLen: 0,
      );
    }
    final encoded = [
      for (final t in texts) encodeSingle(t, maxLength: maxLength),
    ];
    var seqLen = 0;
    for (final e in encoded) {
      if (e.length > seqLen) seqLen = e.length;
    }
    final batchSize = texts.length;
    final inputIds = Int64List(batchSize * seqLen);
    final attentionMask = Int64List(batchSize * seqLen);
    if (padId != 0) inputIds.fillRange(0, inputIds.length, padId);
    for (var b = 0; b < batchSize; b++) {
      final row = encoded[b];
      final offset = b * seqLen;
      for (var i = 0; i < row.length; i++) {
        inputIds[offset + i] = row[i];
        attentionMask[offset + i] = 1;
      }
    }
    return (
      inputIds: inputIds,
      attentionMask: attentionMask,
      batchSize: batchSize,
      seqLen: seqLen,
    );
  }

  List<int> _tokenizeWord(String word) {
    if (word.length > maxInputCharsPerWord) return [unkId];
    final direct = _vocab[word];
    if (direct != null) return [direct];

    final subIds = <int>[];
    var start = 0;
    while (start < word.length) {
      var end = word.length;
      int? matchedId;
      while (start < end) {
        final piece = start == 0
            ? word.substring(start, end)
            : '$continuingSubwordPrefix${word.substring(start, end)}';
        final id = _vocab[piece];
        if (id != null) {
          matchedId = id;
          break;
        }
        end--;
      }
      if (matchedId == null) return [unkId];
      subIds.add(matchedId);
      start = end;
    }
    return subIds;
  }
}
