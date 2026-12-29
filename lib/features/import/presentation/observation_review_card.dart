import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

final Map<(String, double?, FontWeight?, String?, double?, double), double>
_actionLabelWidthCache = {};

/// One result of the import review list. A result the matcher could not
/// settle shows its suggested metrics with Accept and Keep separate in place of
/// Approve.
class ObservationReviewCard extends StatefulWidget {
  const ObservationReviewCard({
    super.key,
    required this.observation,
    required this.interpretation,
    required this.onCheck,
    required this.onRemove,
    required this.onApprove,
    required this.onAcceptMatch,
    required this.onKeepSeparate,
    this.displayLabel,
    this.isMarkedForDeletion = false,
    this.canUndo = false,
    this.onUndo,
  });

  final ExtractedObservationDraft observation;
  final ObservationInterpretation? interpretation;
  final VoidCallback onCheck;
  final VoidCallback onRemove;
  final VoidCallback onApprove;
  final ValueChanged<MatchCandidate> onAcceptMatch;
  final VoidCallback onKeepSeparate;
  final String? displayLabel;
  final bool isMarkedForDeletion;
  final bool canUndo;
  final VoidCallback? onUndo;

  @override
  State<ObservationReviewCard> createState() => _ObservationReviewCardState();
}

class _ObservationReviewCardState extends State<ObservationReviewCard> {
  MatchCandidate? _selected;
  var _changingMatch = false;

  ExtractedObservationDraft get observation => widget.observation;
  ObservationInterpretation? get interpretation => widget.interpretation;
  String? get displayLabel => widget.displayLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final markedForDeletion = widget.isMarkedForDeletion;
    final showUndo = widget.canUndo && widget.onUndo != null;
    final needsAttention =
        !markedForDeletion && observationNeedsAttention(observation);
    final automatic = observation.automaticMatch;
    final hasMatchedMetric =
        automatic.isEmpty &&
        observation.canonicalCode != null &&
        observation.canonicalName != null;
    final matchSubtitle = !hasMatchedMetric
        ? null
        : observation.canonicalCode!.startsWith('custom:')
        ? l10n.importMatchedTo(observation.canonicalName!)
        : l10n.importMatchedToWithCode(
            observation.canonicalName!,
            observation.canonicalCode!,
          );

    final offered = observation.matchSuggestions.isNotEmpty
        ? observation.matchSuggestions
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
    final valueText = _formatObservationValue(l10n, observation);
    final rangeText = _formatReferenceRange(l10n, observation);
    final strikeStyle = markedForDeletion
        ? TextDecoration.lineThrough
        : TextDecoration.none;

    return Card(
      color: markedForDeletion ? colors.surfaceContainerLow : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.cardRadius),
        side: markedForDeletion
            ? BorderSide(
                color: colors.error.withValues(alpha: 0.35),
                width: 1.0,
              )
            : needsAttention
            ? BorderSide(
                color: clinical.reviewFg.withValues(alpha: 0.55),
                width: 1.2,
              )
            : BorderSide.none,
      ),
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
                        displayLabel ?? observation.rawLabel,
                        style: markedForDeletion
                            ? theme.textTheme.titleMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                decoration: strikeStyle,
                                decorationColor: colors.onSurfaceVariant,
                              )
                            : theme.textTheme.titleMedium,
                      ),
                      if (matchSubtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          matchSubtitle,
                          style: markedForDeletion
                              ? theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  decoration: strikeStyle,
                                  decorationColor: colors.onSurfaceVariant,
                                )
                              : theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (markedForDeletion)
                  ClinicalStatusBadge.alert(
                    colors: clinical,
                    label: l10n.importWillRemove,
                    icon: Icons.delete_outline_rounded,
                  )
                else if (needsAttention)
                  ClinicalStatusBadge.review(
                    colors: clinical,
                    label: observationNeedsOnlyMatchChoice(observation)
                        ? l10n.importChooseMatch
                        : l10n.importCheckValue,
                  )
                else if (interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interpretation,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    valueText,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: markedForDeletion
                          ? colors.onSurfaceVariant
                          : observation.hasValue
                          ? colors.onSurface
                          : clinical.alertFg,
                      decoration: strikeStyle,
                      decorationColor: colors.onSurfaceVariant,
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
                        color: markedForDeletion
                            ? colors.onSurfaceVariant
                            : null,
                        decoration: strikeStyle,
                        decorationColor: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            if (!markedForDeletion && selectedMatch != null) ...[
              const SizedBox(height: 8),
              MatchSuggestionLine(
                candidates: suggestions,
                selected: suggestions.indexOf(selectedMatch),
                onSelected: (index) =>
                    setState(() => _selected = suggestions[index]),
                aiPick: observation.aiRanked,
              ),
            ] else if (!markedForDeletion && automatic.isNotEmpty) ...[
              const SizedBox(height: 8),
              AutomaticMatchLine(
                name: automatic.first.name,
                testName: displayLabel ?? observation.rawLabel,
                onChange: () => setState(() => _changingMatch = true),
              ),
            ],
            if (!markedForDeletion &&
                needsAttention &&
                observation.reviewReasons.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: clinical.reviewBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  observation.reviewReasons.join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: clinical.reviewFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final pageLabel = l10n.importPageNumber(observation.sourcePage);
                if (markedForDeletion) {
                  final compact =
                      constraints.maxWidth <
                      _labelledActionsWidth(context, [
                        l10n.importUndo,
                      ], includeStandardActions: false);
                  return Row(
                    children: [
                      Expanded(
                        child: Text(
                          pageLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      compact
                          ? IconButton(
                              tooltip: l10n.importUndo,
                              onPressed: widget.onUndo,
                              icon: const Icon(Icons.undo_rounded),
                            )
                          : TextButton.icon(
                              onPressed: widget.onUndo,
                              icon: const Icon(Icons.undo_rounded, size: 18),
                              label: Text(l10n.importUndo),
                            ),
                    ],
                  );
                }

                final labelledActions = <String>[
                  if (selectedMatch != null) ...[
                    l10n.importAccept,
                    l10n.importKeepSeparate,
                  ] else if (needsAttention)
                    l10n.importApprove,
                  if (showUndo) l10n.importUndo,
                ];
                final compact =
                    constraints.maxWidth <
                    _labelledActionsWidth(context, labelledActions);
                final canApprove = observation.hasValue
                    ? widget.onApprove
                    : null;
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        pageLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (selectedMatch != null) ...[
                      compact
                          ? IconButton(
                              tooltip: l10n.importAccept,
                              onPressed: () =>
                                  widget.onAcceptMatch(selectedMatch),
                              color: colors.primary,
                              icon: const Icon(Icons.check_rounded),
                            )
                          : TextButton.icon(
                              onPressed: () =>
                                  widget.onAcceptMatch(selectedMatch),
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: Text(l10n.importAccept),
                            ),
                      compact
                          ? IconButton(
                              tooltip: l10n.importKeepSeparate,
                              onPressed: widget.onKeepSeparate,
                              icon: const Icon(Icons.link_off_rounded),
                            )
                          : TextButton.icon(
                              onPressed: widget.onKeepSeparate,
                              icon: const Icon(
                                Icons.link_off_rounded,
                                size: 18,
                              ),
                              label: Text(l10n.importKeepSeparate),
                            ),
                    ] else if (needsAttention)
                      compact
                          ? IconButton(
                              tooltip: l10n.importApprove,
                              onPressed: canApprove,
                              color: colors.primary,
                              icon: const Icon(Icons.check_rounded),
                            )
                          : TextButton.icon(
                              onPressed: canApprove,
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: Text(l10n.importApprove),
                            ),
                    if (showUndo)
                      compact
                          ? IconButton(
                              tooltip: l10n.importUndo,
                              onPressed: widget.onUndo,
                              icon: const Icon(Icons.undo_rounded),
                            )
                          : TextButton.icon(
                              onPressed: widget.onUndo,
                              icon: const Icon(Icons.undo_rounded, size: 18),
                              label: Text(l10n.importUndo),
                            ),
                    const SizedBox(width: 4),
                    compact
                        ? IconButton.outlined(
                            tooltip: l10n.importCheck,
                            onPressed: widget.onCheck,
                            icon: const Icon(Icons.fact_check_outlined),
                          )
                        : OutlinedButton.icon(
                            onPressed: widget.onCheck,
                            icon: const Icon(
                              Icons.fact_check_outlined,
                              size: 17,
                            ),
                            label: Text(l10n.importCheck),
                          ),
                    IconButton(
                      tooltip: l10n.importRemoveResultTooltip,
                      onPressed: widget.onRemove,
                      icon: Icon(Icons.delete_outline, color: colors.error),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Estimates the width the action row needs with text labels on the
  /// [flaggedLabels] buttons and (when [includeStandardActions] is true) on
  /// Check, at the current text size, with the page label shown whole. The
  /// chrome widths are the buttons' padding and icon under the app theme.
  double _labelledActionsWidth(
    BuildContext context,
    List<String> flaggedLabels, {
    bool includeStandardActions = true,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double labelWidth(String text, TextStyle? style) {
      final key = (
        text,
        style?.fontSize,
        style?.fontWeight,
        style?.fontFamily,
        style?.letterSpacing,
        scaler.scale(14),
      );
      final cached = _actionLabelWidthCache[key];
      if (cached != null) return cached;
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      if (_actionLabelWidthCache.length >= 128) {
        _actionLabelWidthCache.clear();
      }
      _actionLabelWidthCache[key] = width;
      return width;
    }

    const flaggedChrome = 50;
    const checkChrome = 57;
    const removeButtonWidth = 40;
    const gap = 4;
    final l10n = context.l10n;
    var width = labelWidth(
      l10n.importPageNumber(observation.sourcePage),
      textTheme.bodySmall,
    );
    if (includeStandardActions) {
      width +=
          labelWidth(l10n.importCheck, textTheme.labelLarge) +
          checkChrome +
          gap +
          removeButtonWidth;
    }
    for (final label in flaggedLabels) {
      width += labelWidth(label, textTheme.labelLarge) + flaggedChrome;
    }
    return width;
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  static String _formatObservationValue(
    AppLocalizations l10n,
    ExtractedObservationDraft obs,
  ) {
    if (obs.numericValue != null) {
      final numText = _formatNumber(obs.numericValue!);
      final unit = obs.unit?.trim();
      return (unit != null && unit.isNotEmpty) ? '$numText $unit' : numText;
    }
    if (obs.textValue != null && obs.textValue!.trim().isNotEmpty) {
      final unit = obs.unit?.trim();
      final text = obs.textValue!.trim();
      return (unit != null && unit.isNotEmpty) ? '$text $unit' : text;
    }
    return l10n.importMissingValue;
  }

  static String? _formatReferenceRange(
    AppLocalizations l10n,
    ExtractedObservationDraft obs,
  ) {
    if (obs.refLow != null && obs.refHigh != null) {
      return l10n.recordsRefValue(
        '${_formatNumber(obs.refLow!)} – ${_formatNumber(obs.refHigh!)}',
      );
    }
    if (obs.refHigh != null) {
      return l10n.recordsRefValue('≤ ${_formatNumber(obs.refHigh!)}');
    }
    if (obs.refLow != null) {
      return l10n.recordsRefValue('≥ ${_formatNumber(obs.refLow!)}');
    }
    final raw = obs.rawReferenceText?.trim();
    if (raw != null && raw.isNotEmpty) {
      return l10n.recordsRefValue(raw);
    }
    return null;
  }
}

/// The "Looks like" line for a result with suggested metrics: one line for a
/// single candidate, otherwise one choice chip per candidate in a row that
/// scrolls sideways, so long metric names show whole.
class MatchSuggestionLine extends StatelessWidget {
  const MatchSuggestionLine({
    super.key,
    required this.candidates,
    required this.selected,
    required this.onSelected,
    this.aiPick = false,
  });

  final List<MatchCandidate> candidates;
  final int selected;
  final ValueChanged<int> onSelected;

  /// True when [candidates] are in the AI's order, so the first is tagged.
  final bool aiPick;

  static String candidateLabel(MatchCandidate candidate) =>
      candidate.panelName == null
      ? candidate.name
      : '${candidate.name} (${candidate.panelName})';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.bodyMedium;
    String label(int index) => aiPick && index == 0
        ? l10n.importAiPickSuffix(candidateLabel(candidates[index]))
        : candidateLabel(candidates[index]);
    if (candidates.length == 1) {
      return Text(l10n.importLooksLikeSingle(label(0)), style: style);
    }
    return SingleChildScrollView(
      key: const ValueKey('match_suggestion_chips'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Text(l10n.importLooksLikePrefix, style: style),
          for (var i = 0; i < candidates.length; i++) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(label(i)),
              selected: i == selected,
              onSelected: (_) => onSelected(i),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the metric an automatic match applied, with a button to change it.
class AutomaticMatchLine extends StatelessWidget {
  const AutomaticMatchLine({
    super.key,
    required this.name,
    required this.testName,
    required this.onChange,
  });

  final String name;

  /// The printed test name, so a screen reader can tell the rows apart.
  final String testName;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Text(
          l10n.importMatchedTo(name),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        Semantics(
          button: true,
          enabled: onChange != null,
          label: l10n.importChangeMatchSemantics(testName),
          excludeSemantics: true,
          onTap: onChange,
          child: TextButton(
            onPressed: onChange,
            child: Text(l10n.importChange),
          ),
        ),
      ],
    );
  }
}
