import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class ProfileForm extends StatefulWidget {
  const ProfileForm({
    super.key,
    required this.submitLabel,
    required this.onSubmit,
    this.initialName = '',
    this.initialBirthDate,
    this.initialGender,
    this.initialRelationship = ProfileRelationship.self,
    this.isSubmitting = false,
    this.errorMessage,
  });

  final String submitLabel;
  final Future<void> Function(ProfileInput input) onSubmit;
  final String initialName;
  final String? initialBirthDate;
  final ProfileGender? initialGender;
  final ProfileRelationship? initialRelationship;
  final bool isSubmitting;
  final String? errorMessage;

  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  DateTime? _birthDate;
  ProfileGender? _gender;
  ProfileRelationship? _relationship;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _birthDate = widget.initialBirthDate != null
        ? DateTime.tryParse(widget.initialBirthDate!)
        : null;
    _gender = widget.initialGender;
    _relationship = widget.initialRelationship;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 35, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null && mounted) {
      setState(() => _birthDate = picked);
    }
  }

  Future<void> _handleSubmit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final birthDateStr = _birthDate == null ? null : formatIsoDate(_birthDate!);
    await widget.onSubmit(
      ProfileInput(
        displayName: _nameController.text.trim(),
        birthDate: birthDateStr,
        gender: _gender,
        relationship: _relationship,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Full Name *',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Full Name',
                      floatingLabelBehavior: FloatingLabelBehavior.never,
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter a profile name.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Date of Birth (Optional)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: _birthDate != null
                              ? 'Date of Birth, ${formatShortDate(_birthDate!)}'
                              : 'Date of Birth, Select date',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: _pickBirthDate,
                            child: Container(
                              constraints: BoxConstraints(
                                minHeight: layout.minTouchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _birthDate != null
                                        ? formatShortDate(_birthDate!)
                                        : 'Select date',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: _birthDate != null
                                          ? colors.onSurface
                                          : colors.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 18,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_birthDate != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Clear date of birth',
                          onPressed: () => setState(() => _birthDate = null),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Sex / Gender (Optional)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in const [
                        ProfileGender.female,
                        ProfileGender.male,
                        ProfileGender.other,
                      ])
                        ChoiceChip(
                          label: Text(option.label),
                          selected: _gender == option,
                          onSelected: (selected) => setState(
                            () => _gender = selected ? option : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Relationship',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final rel in const [
                        ProfileRelationship.self,
                        ProfileRelationship.spouse,
                        ProfileRelationship.parent,
                        ProfileRelationship.child,
                        ProfileRelationship.other,
                      ])
                        ChoiceChip(
                          label: Text(rel.label),
                          selected: _relationship == rel,
                          onSelected: (selected) => setState(
                            () => _relationship = selected ? rel : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (widget.errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: clinical.alertBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.errorMessage!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: clinical.alertFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: widget.isSubmitting ? null : _handleSubmit,
            child: widget.isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.submitLabel),
          ),
        ],
      ),
    );
  }
}
