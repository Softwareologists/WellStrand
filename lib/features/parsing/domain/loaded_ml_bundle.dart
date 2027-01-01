import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/page_labeler.dart';

class LoadedMlBundle {
  const LoadedMlBundle({
    required this.loincService,
    required this.acceptGate,
    this.pageLabeler,
  });

  final HybridLoincService loincService;
  final LgbmTreeEvaluator acceptGate;
  final PageLabeler? pageLabeler;

  Future<void> dispose() async {
    await loincService.encoderSession.dispose();
    await pageLabeler?.session.dispose();
  }
}
