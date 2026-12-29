import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';
import 'package:phr/features/records/domain/report_edit_service.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/records/presentation/report_observation_editor_sheet.dart';
import 'package:phr/features/records/presentation/retained_pdf_viewer_sheet.dart';

class ReportEditScreen extends ConsumerStatefulWidget {
  const ReportEditScreen({
    super.key,
    required this.initialDetail,
    required this.recordsService,
  });

  final ReportDetailData initialDetail;
  final RecordsService recordsService;

  @override
  ConsumerState<ReportEditScreen> createState() => _ReportEditScreenState();
}

class _ReportEditScreenState extends ConsumerState<ReportEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final EditableReportDraft _initialDraft;
  late EditableReportDraft _draft;
  late final TextEditingController _titleController;
  late final TextEditingController _sourceController;
  bool _saving = false;
  bool _confirmingDiscard = false;

  @override
  void initState() {
    super.initState();
    final editService = ref.read(reportEditServiceProvider);
    _initialDraft = editService.fromDetail(widget.initialDetail);
    _draft = _initialDraft;
    _titleController = TextEditingController(text: _draft.title);
    _sourceController = TextEditingController(text: _draft.sourceName);
    _titleController.addListener(_onHeaderChanged);
    _sourceController.addListener(_onHeaderChanged);
  }

  @override
  void dispose() {
    _titleController.removeListener(_onHeaderChanged);
    _sourceController.removeListener(_onHeaderChanged);
    _titleController.dispose();
    _sourceController.dispose();
    super.dispose();
  }

  void _onHeaderChanged() {
    setState(() {
      _draft = _draft.copyWith(
        title: _titleController.text,
        sourceName: _sourceController.text,
      );
    });
  }

  bool get _isDirty => _draft != _initialDraft;

  Future<void> _requestClose() async {
    if (!_isDirty) {
      Navigator.of(context).pop(false);
      return;
    }
    if (_confirmingDiscard) return;
    _confirmingDiscard = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.recordsEditDiscardTitle),
          content: Text(l10n.recordsEditDiscardBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonDiscard),
            ),
          ],
        );
      },
    );
    _confirmingDiscard = false;
    if (discard == true && mounted) {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _pickDate() async {
    final current = _draft.effectiveDateTime.toLocal();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1900),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final updated = DateTime.utc(
        picked.year,
        picked.month,
        picked.day,
        current.hour,
        current.minute,
        current.second,
      );
      _draft = _draft.copyWith(effectiveDateTime: updated);
    });
  }

  Future<void> _editObservation(int index) async {
    final editService = ref.read(reportEditServiceProvider);
    final updated = await showReportObservationEditorSheet(
      context,
      existing: _draft.observations[index],
      editService: editService,
    );
    if (updated == null || !mounted) return;
    setState(() {
      final list = List<EditableObservation>.from(_draft.observations);
      list[index] = updated;
      _draft = _draft.copyWith(observations: list);
    });
  }

  Future<void> _addObservation() async {
    final editService = ref.read(reportEditServiceProvider);
    final created = await showReportObservationEditorSheet(
      context,
      editService: editService,
    );
    if (created == null || !mounted) return;
    setState(() {
      _draft = _draft.copyWith(observations: [..._draft.observations, created]);
    });
  }

  void _removeObservation(int index) {
    final removed = _draft.observations[index];
    setState(() {
      final list = List<EditableObservation>.from(_draft.observations)
        ..removeAt(index);
      _draft = _draft.copyWith(observations: list);
    });
    final l10n = context.l10n;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.recordsEditResultRemoved),
          action: SnackBarAction(
            label: l10n.importUndo,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                final list = List<EditableObservation>.from(
                  _draft.observations,
                );
                final insertAt = index.clamp(0, list.length);
                list.insert(insertAt, removed);
                _draft = _draft.copyWith(observations: list);
              });
            },
          ),
        ),
      );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_draft.observations.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.recordsEditNoResultsError)),
      );
      return;
    }

    setState(() => _saving = true);
    final editService = ref.read(reportEditServiceProvider);
    final result = await editService.saveEditedReport(_draft);
    if (!mounted) return;
    if (result is Failure<FhirDiagnosticReport>) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error.localizedMessage(context.l10n))),
      );
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return PopScope(
      canPop: !_isDirty && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) {
          _requestClose();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.commonClose,
            icon: const Icon(Icons.close_rounded),
            onPressed: _saving ? null : _requestClose,
          ),
          title: Text(l10n.recordsEditReportTitle),
          actions: [
            if (widget.initialDetail.hasRetainedPdf)
              IconButton(
                tooltip: l10n.recordsViewOriginalPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: _saving
                    ? null
                    : () => showRetainedPdfViewerSheet(
                        context,
                        report: widget.initialDetail.report,
                        recordsService: widget.recordsService,
                      ),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                key: const ValueKey('report_edit_save'),
                onPressed: _saving ? null : _save,
                child: Text(l10n.importSave),
              ),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: safeScrollPadding(
              context,
              EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                8,
                layout.pageHorizontalPadding,
                32,
              ),
            ),
            children: [
              Card(
                child: Padding(
                  padding: EdgeInsets.all(layout.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: const ValueKey('report_edit_title_field'),
                        controller: _titleController,
                        decoration: InputDecoration(
                          labelText: l10n.recordsEditReportTitleLabel,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return l10n.importRequiredError;
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey('report_edit_source_field'),
                        controller: _sourceController,
                        decoration: InputDecoration(
                          labelText: l10n.recordsEditReportSourceLabel,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ListTile(
                        key: const ValueKey('report_edit_date_tile'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_today_outlined),
                        title: Text(l10n.recordsEditReportDateLabel),
                        subtitle: Text(
                          formatShortDate(
                            _draft.effectiveDateTime,
                            locale: l10n.localeName,
                          ),
                        ),
                        onTap: _saving ? null : _pickDate,
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: layout.sectionSpacing),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.recordsEditResultsHeader(_draft.observations.length),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('report_edit_add_result'),
                    onPressed: _saving ? null : _addObservation,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.recordsEditAddResult),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _draft.observations.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _EditableObservationCard(
                  observation: _draft.observations[i],
                  onEdit: () => _editObservation(i),
                  onRemove: () => _removeObservation(i),
                  colors: colors,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EditableObservationCard extends StatelessWidget {
  const _EditableObservationCard({
    required this.observation,
    required this.onEdit,
    required this.onRemove,
    required this.colors,
  });

  final EditableObservation observation;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    final valueText = _formatValue(observation);
    final rangeText = _formatRange(l10n, observation);
    final matchLabel = observation.matchedCode == null
        ? l10n.recordsEditCodeUnmatched
        : '${observation.matchedName ?? observation.matchedCode} (${observation.matchedCode})';

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        observation.rawLabel,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        matchLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('edit_obs_${observation.id}'),
                  tooltip: l10n.recordsEditReportTooltip,
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  key: ValueKey('remove_obs_${observation.id}'),
                  tooltip: l10n.importRemoveResultTooltip,
                  onPressed: onRemove,
                  icon: Icon(Icons.delete_outline, color: colors.error),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    valueText,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (rangeText != null)
                  Flexible(
                    child: Text(
                      rangeText,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatValue(EditableObservation obs) {
    if (obs.isNumeric && obs.numericValue != null) {
      final numText = formatClinicalNumber(obs.numericValue!);
      final unit = obs.unit?.trim();
      return (unit != null && unit.isNotEmpty) ? '$numText $unit' : numText;
    }
    return obs.textValue?.trim().isNotEmpty == true
        ? obs.textValue!.trim()
        : '—';
  }

  static String? _formatRange(AppLocalizations l10n, EditableObservation obs) {
    if (obs.refLow != null && obs.refHigh != null) {
      return l10n.recordsRefValue(
        '${formatClinicalNumber(obs.refLow!)} – ${formatClinicalNumber(obs.refHigh!)}',
      );
    }
    if (obs.refHigh != null) {
      return l10n.recordsRefValue('≤ ${formatClinicalNumber(obs.refHigh!)}');
    }
    if (obs.refLow != null) {
      return l10n.recordsRefValue('≥ ${formatClinicalNumber(obs.refLow!)}');
    }
    final raw = obs.rawReferenceText?.trim();
    if (raw != null && raw.isNotEmpty) {
      return l10n.recordsRefValue(raw);
    }
    return null;
  }
}
