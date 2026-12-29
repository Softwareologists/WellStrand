import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/records/domain/report_edit_service.dart';

Future<EditableObservation?> showReportObservationEditorSheet(
  BuildContext context, {
  EditableObservation? existing,
  required ReportEditService editService,
}) {
  return showModalBottomSheet<EditableObservation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ReportObservationEditorSheet(
      existing: existing,
      editService: editService,
    ),
  );
}

class _ReportObservationEditorSheet extends StatefulWidget {
  const _ReportObservationEditorSheet({
    this.existing,
    required this.editService,
  });

  final EditableObservation? existing;
  final ReportEditService editService;

  @override
  State<_ReportObservationEditorSheet> createState() =>
      _ReportObservationEditorSheetState();
}

class _ReportObservationEditorSheetState
    extends State<_ReportObservationEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _numericController;
  late final TextEditingController _textController;
  late final TextEditingController _unitController;
  late final TextEditingController _refLowController;
  late final TextEditingController _refHighController;
  late final TextEditingController _rawRefController;

  late bool _isNumeric;
  late String? _matchedCode;
  late String? _matchedName;
  late bool _codeMatchChanged;
  late bool _rememberMatchRule;
  late Specimen _specimen;
  late String? _sectionHeading;
  late String _category;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _isNumeric = existing?.isNumeric ?? true;
    _matchedCode = existing?.matchedCode;
    _matchedName = existing?.matchedName;
    _codeMatchChanged = existing?.codeMatchChanged ?? false;
    _rememberMatchRule = existing?.rememberMatchRule ?? true;
    _specimen = existing?.specimen ?? Specimen.unknown;
    _sectionHeading = existing?.sectionHeading;
    _category = existing?.category ?? 'laboratory';

    _labelController = TextEditingController(text: existing?.rawLabel ?? '');
    _numericController = TextEditingController(
      text: existing?.numericValue != null
          ? _formatNumber(existing!.numericValue!)
          : '',
    );
    _textController = TextEditingController(text: existing?.textValue ?? '');
    _unitController = TextEditingController(text: existing?.unit ?? '');
    _refLowController = TextEditingController(
      text: existing?.refLow != null ? _formatNumber(existing!.refLow!) : '',
    );
    _refHighController = TextEditingController(
      text: existing?.refHigh != null ? _formatNumber(existing!.refHigh!) : '',
    );
    _rawRefController = TextEditingController(
      text: existing?.rawReferenceText ?? '',
    );

    _numericController.addListener(_onUnitInputsChanged);
    _unitController.addListener(_onUnitInputsChanged);
  }

  @override
  void dispose() {
    _numericController.removeListener(_onUnitInputsChanged);
    _unitController.removeListener(_onUnitInputsChanged);
    _labelController.dispose();
    _numericController.dispose();
    _textController.dispose();
    _unitController.dispose();
    _refLowController.dispose();
    _refHighController.dispose();
    _rawRefController.dispose();
    super.dispose();
  }

  void _onUnitInputsChanged() {
    if (mounted) setState(() {});
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  String? _currentUnitWarning() {
    if (!_isNumeric) return null;
    return widget.editService.unitValidationWarning(
      unit: _unitController.text,
      matchedCode: _matchedCode,
      numericValue: double.tryParse(_numericController.text.trim()),
    );
  }

  Future<void> _openCodePicker() async {
    final result = await showModalBottomSheet<_CodePickerSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MetricCodePickerSheet(
        editService: widget.editService,
        specimen: _specimen,
        initialQuery: _labelController.text.trim(),
        currentCode: _matchedCode,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      final newCode = result.candidate?.code;
      final newName = result.candidate?.name;
      if (newCode != _matchedCode) {
        _codeMatchChanged = true;
      }
      _matchedCode = newCode;
      _matchedName = newName;
    });
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final rawUnit = _unitController.text.trim();
    final rawRefText = _rawRefController.text.trim();
    final numericValue = _isNumeric
        ? double.tryParse(_numericController.text.trim())
        : null;
    final textValue = _isNumeric ? null : _textController.text.trim();
    final refLow = _isNumeric && _refLowController.text.trim().isNotEmpty
        ? double.tryParse(_refLowController.text.trim())
        : null;
    final refHigh = _isNumeric && _refHighController.text.trim().isNotEmpty
        ? double.tryParse(_refHighController.text.trim())
        : null;

    final observation = EditableObservation(
      id: widget.existing?.id ?? '',
      rawLabel: _labelController.text.trim(),
      isNumeric: _isNumeric,
      numericValue: numericValue,
      textValue: textValue,
      unit: _isNumeric && rawUnit.isNotEmpty ? rawUnit : null,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText.isEmpty ? null : rawRefText,
      matchedCode: _matchedCode,
      matchedName: _matchedName,
      codeMatchChanged: _codeMatchChanged,
      rememberMatchRule: _rememberMatchRule,
      specimen: _specimen,
      sectionHeading: _sectionHeading,
      category: _category,
    );
    Navigator.of(context).pop(observation);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final bottomInset = sheetBottomInset(context);
    final isNew = widget.existing == null;
    final unitWarning = _currentUnitWarning();

    final matchSummary = _matchedCode == null
        ? l10n.recordsEditCodeUnmatched
        : '${_matchedName ?? _matchedCode} ($_matchedCode)';

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        layout.pageHorizontalPadding,
        0,
        layout.pageHorizontalPadding,
        bottomInset + 24,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isNew
                        ? l10n.importAddTestResultTitle
                        : l10n.importEditTestResultTitle,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.commonCancel),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(l10n.importTypeNumeric),
                  selected: _isNumeric,
                  onSelected: (_) => setState(() => _isNumeric = true),
                ),
                ChoiceChip(
                  label: Text(l10n.importTypeQualitative),
                  selected: !_isNumeric,
                  onSelected: (_) => setState(() => _isNumeric = false),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const ValueKey('report_obs_label_field'),
              controller: _labelController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.importTestNameRequiredLabel,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return l10n.importTestNameEmptyError;
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            if (_isNumeric) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      key: const ValueKey('report_obs_value_field'),
                      controller: _numericController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.importValueRequiredLabel,
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return l10n.importRequiredError;
                        if (double.tryParse(raw) == null) {
                          return l10n.importInvalidNumberError;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      key: const ValueKey('report_obs_unit_field'),
                      controller: _unitController,
                      decoration: InputDecoration(
                        labelText: l10n.importUnitLabel,
                      ),
                    ),
                  ),
                ],
              ),
              if (unitWarning != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('report_obs_unit_warning'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: clinical.reviewBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    unitWarning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: clinical.reviewFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _refLowController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.importRefLowLabel,
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return null;
                        if (double.tryParse(raw) == null) {
                          return l10n.importInvalidNumberError;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _refHighController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.importRefHighLabel,
                      ),
                      validator: (value) {
                        final raw = value?.trim() ?? '';
                        if (raw.isEmpty) return null;
                        final high = double.tryParse(raw);
                        if (high == null) {
                          return l10n.importInvalidNumberError;
                        }
                        final low = double.tryParse(
                          _refLowController.text.trim(),
                        );
                        if (low != null && low > high) {
                          return l10n.importRefHighRangeError;
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rawRefController,
                decoration: InputDecoration(
                  labelText: l10n.importRefTextOptionalLabel,
                ),
              ),
            ] else ...[
              TextFormField(
                key: const ValueKey('report_obs_text_field'),
                controller: _textController,
                decoration: InputDecoration(
                  labelText: l10n.importResultRequiredLabel,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.importResultEmptyError;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rawRefController,
                decoration: InputDecoration(
                  labelText: l10n.importExpectedOptionalLabel,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Material(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.recordsEditCodeMatchLabel,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                matchSummary,
                                key: const ValueKey('report_obs_code_summary'),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('report_obs_code_change'),
                          onPressed: _openCodePicker,
                          child: Text(l10n.recordsEditCodeChange),
                        ),
                      ],
                    ),
                    if (_codeMatchChanged) ...[
                      const Divider(height: 16),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _rememberMatchRule,
                        title: Text(l10n.recordsEditRememberMatch),
                        onChanged: (value) =>
                            setState(() => _rememberMatchRule = value ?? true),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              key: const ValueKey('report_obs_apply'),
              onPressed: _submit,
              child: Text(
                isNew ? l10n.importAddResult : l10n.importApplyChanges,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodePickerSelection {
  const _CodePickerSelection(this.candidate);

  final MetricSearchCandidate? candidate;
}

class _MetricCodePickerSheet extends StatefulWidget {
  const _MetricCodePickerSheet({
    required this.editService,
    required this.specimen,
    required this.initialQuery,
    this.currentCode,
  });

  final ReportEditService editService;
  final Specimen specimen;
  final String initialQuery;
  final String? currentCode;

  @override
  State<_MetricCodePickerSheet> createState() => _MetricCodePickerSheetState();
}

class _MetricCodePickerSheetState extends State<_MetricCodePickerSheet> {
  late final TextEditingController _searchController;
  late List<MetricSearchCandidate> _candidates;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _candidates = widget.editService.searchMetrics(
      '',
      specimen: widget.specimen,
    );
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() {
      _candidates = widget.editService.searchMetrics(
        _searchController.text,
        specimen: widget.specimen,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final bottomInset = sheetBottomInset(context);

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          bottomInset + 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.recordsEditCodePickerTitle,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('code_picker_search'),
              controller: _searchController,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: l10n.recordsEditCodeSearchHint,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    key: const ValueKey('code_picker_unmatched'),
                    leading: const Icon(Icons.link_off_rounded),
                    title: Text(l10n.recordsEditCodeKeepUnmatched),
                    selected: widget.currentCode == null,
                    onTap: () =>
                        Navigator.of(context)
                            .pop(const _CodePickerSelection(null)),
                  ),
                  const Divider(height: 1),
                  for (final candidate in _candidates)
                    ListTile(
                      key: ValueKey('code_picker_${candidate.code}'),
                      title: Text(candidate.name),
                      subtitle: Text(_subtitleFor(candidate)),
                      selected: candidate.code == widget.currentCode,
                      trailing: candidate.code == widget.currentCode
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () =>
                          Navigator.of(context)
                              .pop(_CodePickerSelection(candidate)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _subtitleFor(MetricSearchCandidate candidate) {
    final parts = <String>[
      candidate.code,
      if (candidate.panelName != null && candidate.panelName!.isNotEmpty)
        candidate.panelName!,
      if (candidate.exampleUnits.isNotEmpty)
        candidate.exampleUnits.take(3).join(', '),
    ];
    return parts.join(' · ');
  }
}
