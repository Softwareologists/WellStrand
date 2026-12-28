import 'dart:convert';
import 'dart:math';

/// Pure-Dart evaluator for LightGBM text models with optional Platt calibration.
class LgbmTree {
  const LgbmTree({
    required this.splitFeature,
    required this.threshold,
    required this.leftChild,
    required this.rightChild,
    required this.leafValue,
    required this.defaultLeft,
  });

  final List<int> splitFeature;
  final List<double> threshold;
  final List<int> leftChild;
  final List<int> rightChild;
  final List<double> leafValue;
  final List<bool> defaultLeft;

  double predict(List<double> features) {
    if (splitFeature.isEmpty) {
      return leafValue.isNotEmpty ? leafValue.first : 0.0;
    }
    var node = 0;
    while (node >= 0 && node < splitFeature.length) {
      final fIdx = splitFeature[node];
      final val = (fIdx >= 0 && fIdx < features.length)
          ? features[fIdx]
          : double.nan;
      final goLeft = val.isNaN ? defaultLeft[node] : val <= threshold[node];
      final next = goLeft ? leftChild[node] : rightChild[node];
      if (next < 0) {
        final leafIdx = -next - 1;
        return (leafIdx >= 0 && leafIdx < leafValue.length)
            ? leafValue[leafIdx]
            : 0.0;
      }
      node = next;
    }
    return 0.0;
  }
}

class LgbmTreeEvaluator {
  const LgbmTreeEvaluator({
    required this.trees,
    this.plattA = 1.0,
    this.plattB = 0.0,
    this.acceptThreshold = 0.89,
  });

  final List<LgbmTree> trees;
  final double plattA;
  final double plattB;
  final double acceptThreshold;

  static LgbmTreeEvaluator parse(String modelText, {String? calibrationJson}) {
    final trees = <LgbmTree>[];
    final sections = modelText.split(RegExp(r'^Tree=\d+\s*$', multiLine: true));
    for (var i = 1; i < sections.length; i++) {
      final block = sections[i];
      if (block.trim().isEmpty) continue;
      final splitFeature = _parseIntList(block, 'split_feature');
      final threshold = _parseDoubleList(block, 'threshold');
      final leftChild = _parseIntList(block, 'left_child');
      final rightChild = _parseIntList(block, 'right_child');
      final leafValue = _parseDoubleList(block, 'leaf_value');
      final decisionType = _parseIntList(block, 'decision_type');
      final defaultLeft = List<bool>.generate(
        splitFeature.length,
        (idx) =>
            idx < decisionType.length ? (decisionType[idx] & 2) != 0 : true,
      );
      if (leafValue.isNotEmpty) {
        trees.add(
          LgbmTree(
            splitFeature: splitFeature,
            threshold: threshold,
            leftChild: leftChild,
            rightChild: rightChild,
            leafValue: leafValue,
            defaultLeft: defaultLeft,
          ),
        );
      }
    }

    var plattA = 1.0;
    var plattB = 0.0;
    var acceptThreshold = 0.89;
    if (calibrationJson != null && calibrationJson.trim().isNotEmpty) {
      final map = jsonDecode(calibrationJson) as Map<String, dynamic>;
      plattA = (map['platt_a'] as num?)?.toDouble() ?? 1.0;
      plattB = (map['platt_b'] as num?)?.toDouble() ?? 0.0;
      acceptThreshold = (map['threshold'] as num?)?.toDouble() ?? 0.89;
    }

    return LgbmTreeEvaluator(
      trees: trees,
      plattA: plattA,
      plattB: plattB,
      acceptThreshold: acceptThreshold,
    );
  }

  /// Returns raw margin summed over trees.
  double predictMargin(List<double> features) {
    var sum = 0.0;
    for (final tree in trees) {
      sum += tree.predict(features);
    }
    return sum;
  }

  /// Returns Platt-calibrated probability in (0, 1).
  double predictProbability(List<double> features) {
    final margin = predictMargin(features);
    final z = (plattA * margin + plattB).clamp(-30.0, 30.0);
    return 1.0 / (1.0 + exp(-z));
  }

  ({double probability, bool needsReview}) score(List<double> features) {
    final prob = predictProbability(features);
    return (probability: prob, needsReview: prob < acceptThreshold);
  }

  static List<int> _parseIntList(String block, String key) {
    final match = RegExp('^$key=(.*)\$', multiLine: true).firstMatch(block);
    if (match == null) return const [];
    final raw = match.group(1)!.trim();
    if (raw.isEmpty) return const [];
    return raw.split(RegExp(r'\s+')).map(int.parse).toList();
  }

  static List<double> _parseDoubleList(String block, String key) {
    final match = RegExp('^$key=(.*)\$', multiLine: true).firstMatch(block);
    if (match == null) return const [];
    final raw = match.group(1)!.trim();
    if (raw.isEmpty) return const [];
    return raw.split(RegExp(r'\s+')).map(double.parse).toList();
  }
}
