import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';

class LoadedMlBundle {
  const LoadedMlBundle({
    required this.loincService,
    required this.acceptGate,
    this.tier1Session,
    this.tier1CalibrationJson,
  });

  final HybridLoincService loincService;
  final LgbmTreeEvaluator acceptGate;
  final OnnxSessionPort? tier1Session;
  final String? tier1CalibrationJson;

  Future<void> dispose() async {
    await loincService.encoderSession.dispose();
    await tier1Session?.dispose();
  }
}
