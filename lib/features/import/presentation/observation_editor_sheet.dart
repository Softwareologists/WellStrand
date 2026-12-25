import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/presentation/observation_edit_form.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

Future<ObservationEditInput?> showObservationEditorSheet(
  BuildContext context, {
  ExtractedObservationDraft? existing,
  required int pageCount,
}) {
  return showModalBottomSheet<ObservationEditInput>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ObservationEditorSheet(
      existing: existing,
      pageCount: pageCount < 1 ? 1 : pageCount,
    ),
  );
}

class _ObservationEditorSheet extends StatefulWidget {
  const _ObservationEditorSheet({this.existing, required this.pageCount});

  final ExtractedObservationDraft? existing;
  final int pageCount;

  @override
  State<_ObservationEditorSheet> createState() =>
      _ObservationEditorSheetState();
}

class _ObservationEditorSheetState extends State<_ObservationEditorSheet> {
  final _formKey = GlobalKey<ObservationEditFormState>();

  void _submit() {
    final input = _formKey.currentState?.validateAndBuild();
    if (input == null) return;
    Navigator.of(context).pop(input);
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutTokens;
    final bottomInset = sheetBottomInset(context);
    final isNew = widget.existing == null;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        layout.pageHorizontalPadding,
        0,
        layout.pageHorizontalPadding,
        bottomInset + 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isNew ? 'Add Test Result' : 'Edit Test Result',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ObservationEditForm(
            key: _formKey,
            existing: widget.existing,
            pageCount: widget.pageCount,
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _submit,
            child: Text(isNew ? 'Add Result' : 'Apply Changes'),
          ),
        ],
      ),
    );
  }
}
