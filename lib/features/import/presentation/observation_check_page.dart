import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/route_wrappers.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/presentation/observation_edit_form.dart';
import 'package:phr/features/import/presentation/observation_review_card.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/import/presentation/source_page_view.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

/// Opens the Check page: the source page above the entry's fields, with
/// Approve, Save and Previous / Next over the entries that need attention.
/// After a match choice or a save the page stays on an entry that still needs
/// its value checked or its match chosen, and moves on once both are done.
///
/// While the keyboard is open the page gives the source page a larger share,
/// so it stays readable on small phones. Closing the page by back or the close
/// button asks before discarding unsaved edits.
Future<void> openObservationCheckPage(
  BuildContext context, {
  required String observationId,
  required IngestedPdfDocument document,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _ObservationCheckPage(
        initialObservationId: observationId,
        document: document,
      ),
    ),
  );
}

class _ObservationCheckPage extends ConsumerStatefulWidget {
  const _ObservationCheckPage({
    required this.initialObservationId,
    required this.document,
  });

  final String initialObservationId;
  final IngestedPdfDocument document;

  @override
  ConsumerState<_ObservationCheckPage> createState() =>
      _ObservationCheckPageState();
}

class _ObservationCheckPageState extends ConsumerState<_ObservationCheckPage> {
  late String _currentId;
  var _formKey = GlobalKey<ObservationEditFormState>();
  var _dirty = false;
  var _confirmingClose = false;
  MatchCandidate? _selected;
  var _changingMatch = false;

  @override
  void initState() {
    super.initState();
    _currentId = widget.initialObservationId;
  }

  List<ExtractedObservationDraft> _observations() {
    final importState = ref.read(pdfImportControllerProvider);
    final obs = importState.draft?.observations ?? const [];
    return obs
        .where((o) => !importState.isMarkedForDeletion(o.id))
        .toList(growable: false);
  }

  void _showEntry(String id) {
    setState(() {
      _currentId = id;
      _formKey = GlobalKey<ObservationEditFormState>();
      _dirty = false;
      _selected = null;
      _changingMatch = false;
    });
  }

  void _advance() {
    final current = _observations().where((o) => o.id == _currentId);
    if (current.isNotEmpty && observationNeedsAttention(current.first)) {
      _showEntry(_currentId);
      return;
    }
    final next = nextFlaggedId(_observations(), _currentId, wrap: true);
    if (next == null) {
      Navigator.of(context).pop();
    } else {
      _showEntry(next);
    }
  }

  void _approve() {
    ref
        .read(pdfImportControllerProvider.notifier)
        .approveObservation(_currentId);
    _advance();
  }

  Future<void> _finishMatchDecision(Future<bool> saving) async {
    final messenger = ScaffoldMessenger.of(context);
    final errorText = context.l10n.importSaveMatchError;
    final saved = await saving;
    if (!mounted) return;
    if (!saved) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorText)));
      return;
    }
    unawaited(refreshAfterHealthDataImport(ref));
    _advance();
  }

  void _acceptMatch(MatchCandidate candidate) => _finishMatchDecision(
    ref
        .read(pdfImportControllerProvider.notifier)
        .acceptMatch(_currentId, candidate),
  );

  void _keepSeparate() => _finishMatchDecision(
    ref.read(pdfImportControllerProvider.notifier).keepSeparate(_currentId),
  );

  void _save() {
    final input = _formKey.currentState?.validateAndBuild();
    if (input == null) return;
    final current = _observations().where((o) => o.id == _currentId);
    final wasFlagged =
        current.isNotEmpty && observationNeedsAttention(current.first);
    ref
        .read(pdfImportControllerProvider.notifier)
        .updateObservation(_currentId, input);
    if (wasFlagged) {
      _advance();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Closes the page, asking first when the form has unsaved edits.
  Future<void> _requestClose() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    if (_confirmingClose) return;
    _confirmingClose = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.importDiscardChangesTitle),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.importKeepEditingLower),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.commonDiscard),
            ),
          ],
        );
      },
    );
    _confirmingClose = false;
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _handleFormChanged() {
    final dirty = _formKey.currentState?.isDirty ?? false;
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    final importState = ref.watch(pdfImportControllerProvider);
    final all =
        (importState.draft?.observations ?? const <ExtractedObservationDraft>[])
            .where((o) => !importState.isMarkedForDeletion(o.id))
            .toList(growable: false);
    final obs = all.where((o) => o.id == _currentId).firstOrNull;
    if (obs == null) return const Scaffold();

    final needsAttention = observationNeedsAttention(obs);
    final automatic = obs.automaticMatch;
    final offered = obs.matchSuggestions.isNotEmpty
        ? obs.matchSuggestions
        : _changingMatch
        ? automatic
        : const <MatchCandidate>[];
    final picked = _selected;
    final suggestions =
        picked == null ||
            offered.isEmpty ||
            offered.any((c) => c.code == picked.code)
        ? offered
        : [...offered, picked];
    final selectedMatch = suggestions.isEmpty
        ? null
        : suggestions.firstWhere(
            (c) => c.code == picked?.code,
            orElse: () => suggestions.first,
          );
    final (:position, :total) = flaggedPosition(all, _currentId);
    final counter = total == 0
        ? null
        : position != null
        ? l10n.importFlaggedPosition(position, total)
        : l10n.importFlaggedTotal(total);
    final previousId = previousFlaggedId(all, _currentId);
    final nextId = nextFlaggedId(all, _currentId);
    final horizontalFold = horizontalDisplayFeatureOf(context);
    final verticalFold = verticalDisplayFeatureOf(context);
    final fold = horizontalFold ?? verticalFold;

    Widget buildSourcePane() => SourcePageView(
      key: ValueKey('page-${obs.id}'),
      document: widget.document,
      renderPage: (pageNumber) => ref
          .read(pdfImportControllerProvider.notifier)
          .renderSourcePage(pageNumber),
      initialPage: obs.sourcePage,
      highlightSnippet: obs.sourceSnippet,
      highlightLabel: obs.rawLabel,
    );

    Widget buildFormPane() => SingleChildScrollView(
      child: ObservationEditForm(
        key: _formKey,
        existing: obs,
        pageCount: widget.document.pages.length,
        onChanged: _handleFormChanged,
      ),
    );

    Widget buildFooterControls() => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selectedMatch != null) ...[
          MatchSuggestionLine(
            candidates: suggestions,
            selected: suggestions.indexOf(selectedMatch),
            onSelected: (index) =>
                setState(() => _selected = suggestions[index]),
            aiPick: obs.aiRanked,
          ),
          const SizedBox(height: 4),
        ] else if (automatic.isNotEmpty) ...[
          AutomaticMatchLine(
            name: automatic.first.name,
            testName: obs.rawLabel,
            onChange: _dirty
                ? null
                : () => setState(() => _changingMatch = true),
          ),
          const SizedBox(height: 4),
        ],
        if (_dirty)
          Text(
            l10n.importSaveOrDiscardHint,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        Row(
          children: [
            IconButton(
              tooltip: l10n.importPreviousFlaggedTooltip,
              onPressed: _dirty || previousId == null
                  ? null
                  : () => _showEntry(previousId),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  if (selectedMatch != null) ...[
                    TextButton.icon(
                      onPressed: _dirty
                          ? null
                          : () => _acceptMatch(selectedMatch),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(l10n.importAccept),
                    ),
                    TextButton.icon(
                      onPressed: _dirty ? null : _keepSeparate,
                      icon: const Icon(Icons.link_off_rounded, size: 18),
                      label: Text(l10n.importKeepSeparate),
                    ),
                  ] else if (needsAttention)
                    TextButton.icon(
                      onPressed: _dirty || !obs.hasValue ? null : _approve,
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(l10n.importApprove),
                    ),
                  FilledButton(onPressed: _save, child: Text(l10n.importSave)),
                ],
              ),
            ),
            IconButton(
              tooltip: l10n.importNextFlaggedTooltip,
              onPressed: _dirty || nextId == null
                  ? null
                  : () => _showEntry(nextId),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );

    Widget buildStandardBody() => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          8,
          layout.pageHorizontalPadding,
          12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 720) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 5, child: buildSourcePane()),
                        const SizedBox(width: 16),
                        Expanded(flex: 4, child: buildFormPane()),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: keyboardOpen ? 3 : 5,
                        child: buildSourcePane(),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        flex: keyboardOpen ? 2 : 4,
                        child: buildFormPane(),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            buildFooterControls(),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        key: const ValueKey('observation_check_page'),
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.commonClose,
            icon: const Icon(Icons.close_rounded),
            onPressed: _requestClose,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.importCheckResultTitle),
              if (counter != null)
                Text(counter, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        body: fold == null
            ? buildStandardBody()
            : SafeArea(
                top: false,
                bottom: false,
                child: DisplayFeatureSplit(
                  feature: fold,
                  minPaneExtent: 120,
                  separator: horizontalFold != null
                      ? Divider(
                          height: 1,
                          color: theme.colorScheme.outlineVariant,
                        )
                      : VerticalDivider(
                          width: 1,
                          color: theme.colorScheme.outlineVariant,
                        ),
                  first: Padding(
                    padding: EdgeInsets.fromLTRB(
                      layout.pageHorizontalPadding,
                      8,
                      layout.pageHorizontalPadding,
                      horizontalFold != null
                          ? 8
                          : 12 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: buildSourcePane(),
                  ),
                  second: Builder(
                    builder: (paneContext) => Padding(
                      padding: EdgeInsets.fromLTRB(
                        layout.pageHorizontalPadding,
                        8,
                        layout.pageHorizontalPadding,
                        12 + MediaQuery.paddingOf(paneContext).bottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: buildFormPane()),
                          const SizedBox(height: 8),
                          buildFooterControls(),
                        ],
                      ),
                    ),
                  ),
                  fallback: (_, _) => buildStandardBody(),
                ),
              ),
      ),
    );
  }
}
