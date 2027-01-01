import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';

/// Keeps the layouts of one vendor in memory.
class InMemoryLayoutTemplates extends Fake implements LayoutTemplateRepository {
  VendorLayoutTemplates? _stored;

  @override
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  ) async => Success(_stored);

  @override
  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required String vendorName,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  }) async => Success(
    _stored = VendorLayoutTemplates(
      id: 'vendor',
      vendorKey: vendorSignature,
      vendorSignature: vendorSignature,
      vendorName: vendorName,
      pageTemplates: {for (final t in pageTemplates) t.pageLayoutHash: t},
      labelRules: labelRules,
      confirmedCount: 1,
      updatedAt: DateTime(2026),
    ),
  );
}
