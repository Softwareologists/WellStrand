import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

/// The fields of one test result: type choice, name, value, unit, reference
/// range or text, and source page.
///
/// It has no header and no submit button. Callers read the entered values
/// through [ObservationEditFormState.validateAndBuild].
class ObservationEditForm extends StatefulWidget {
  const ObservationEditForm({
    super.key,
    this.existing,
    required this.pageCount,
    this.onChanged,
  });

  final ExtractedObservationDraft? existing;
  final int pageCount;

  /// Called after any field, the type choice or the source page changes.
  final VoidCallback? onChanged;

  @override
  State<ObservationEditForm> createState() => ObservationEditFormState();
}

class ObservationEditFormState extends State<ObservationEditForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _numericController;
  late final TextEditingController _textController;
  late final TextEditingController _unitController;
  late final TextEditingController _refLowController;
  late final TextEditingController _refHighController;
  late final TextEditingController _rawRefController;
  late final List<TextEditingController> _controllers;
  late final List<String> _initialTexts;
  late final bool _initialIsNumeric;
  late final int _initialSourcePage;
  late bool _isNumeric;
  late int _sourcePage;

  int get _pageCount => widget.pageCount < 1 ? 1 : widget.pageCount;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _isNumeric =
        existing == null ||
        existing.numericValue != null ||
        (existing.textValue == null || existing.textValue!.trim().isEmpty);
    _sourcePage = (existing?.sourcePage ?? 1).clamp(1, _pageCount);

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
    _controllers = [
      _labelController,
      _numericController,
      _textController,
      _unitController,
      _refLowController,
      _refHighController,
      _rawRefController,
    ];
    _initialTexts = [for (final c in _controllers) c.text];
    _initialIsNumeric = _isNumeric;
    _initialSourcePage = _sourcePage;
    for (final c in _controllers) {
      c.addListener(_handleTextChanged);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// True when any field, the type choice or the source page differs from the
  /// values the form opened with.
  bool get isDirty {
    if (_isNumeric != _initialIsNumeric) return true;
    if (_sourcePage != _initialSourcePage) return true;
    for (var i = 0; i < _controllers.length; i++) {
      if (_controllers[i].text != _initialTexts[i]) return true;
    }
    return false;
  }

  void _handleTextChanged() => widget.onChanged?.call();

  void _setNumeric(bool value) {
    setState(() => _isNumeric = value);
    widget.onChanged?.call();
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  /// Validates the fields and returns the entered result, or null when a
  /// field is invalid.
  ObservationEditInput? validateAndBuild() {
    if (!(_formKey.currentState?.validate() ?? false)) return null;

    final double? numericValue = _isNumeric
        ? double.tryParse(_numericController.text.trim())
        : null;
    final String? textValue = _isNumeric ? null : _textController.text.trim();
    final double? refLow =
        _isNumeric && _refLowController.text.trim().isNotEmpty
        ? double.tryParse(_refLowController.text.trim())
        : null;
    final double? refHigh =
        _isNumeric && _refHighController.text.trim().isNotEmpty
        ? double.tryParse(_refHighController.text.trim())
        : null;

    return ObservationEditInput(
      rawLabel: _labelController.text.trim(),
      numericValue: numericValue,
      textValue: textValue,
      unit: _unitController.text.trim().isEmpty
          ? null
          : _unitController.text.trim(),
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: _rawRefController.text.trim().isEmpty
          ? null
          : _rawRefController.text.trim(),
      sourcePage: _sourcePage,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(l10n.importTypeNumeric),
                selected: _isNumeric,
                onSelected: (_) => _setNumeric(true),
              ),
              ChoiceChip(
                label: Text(l10n.importTypeQualitative),
                selected: !_isNumeric,
                onSelected: (_) => _setNumeric(false),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextFormField(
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
                    controller: _unitController,
                    decoration: InputDecoration(
                      labelText: l10n.importUnitLabel,
                    ),
                  ),
                ),
              ],
            ),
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
          if (_pageCount > 1) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _sourcePage,
              decoration: InputDecoration(
                labelText: l10n.importSourcePageLabel,
              ),
              items: [
                for (var p = 1; p <= _pageCount; p++)
                  DropdownMenuItem<int>(
                    value: p,
                    child: Text(l10n.importPageNumber(p)),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _sourcePage = value);
                  widget.onChanged?.call();
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
