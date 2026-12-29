import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profile_form.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';

Future<bool> showProfileEditorSheet(
  BuildContext context, {
  ProfileSummary? existing,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ProfileEditorSheet(existing: existing),
  );
  return saved ?? false;
}

class _ProfileEditorSheet extends ConsumerStatefulWidget {
  const _ProfileEditorSheet({this.existing});

  final ProfileSummary? existing;

  @override
  ConsumerState<_ProfileEditorSheet> createState() =>
      _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends ConsumerState<_ProfileEditorSheet> {
  bool _submitting = false;
  String? _errorMessage;

  Future<void> _submit(ProfileInput input) async {
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final notifier = ref.read(profilesControllerProvider.notifier);
    final result = widget.existing == null
        ? await notifier.createProfile(input, makeActive: true)
        : await notifier.updateProfile(widget.existing!.id, input);

    if (!mounted) return;
    result.when(
      success: (_) => Navigator.of(context).pop(true),
      failure: (error) {
        setState(() {
          _submitting = false;
          _errorMessage = error.localizedMessage(context.l10n);
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final existing = widget.existing;
    final layout = context.layoutTokens;
    final bottomInset = sheetBottomInset(context);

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
                  existing == null
                      ? l10n.profilesAddFamilyMember
                      : l10n.profilesEditProfileTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.commonCancel),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ProfileForm(
            submitLabel: existing == null
                ? l10n.profilesAddProfile
                : l10n.commonSaveChanges,
            initialName: existing?.displayName ?? '',
            initialBirthDate: existing?.birthDate,
            initialGender: existing?.gender,
            initialRelationship: existing?.relationship,
            isSubmitting: _submitting,
            errorMessage: _errorMessage,
            onSubmit: _submit,
          ),
        ],
      ),
    );
  }
}
