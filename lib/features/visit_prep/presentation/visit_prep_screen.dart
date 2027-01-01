import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_pdf_strings.dart';
import 'package:phr/core/normalization/unit_display.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/section_header.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_controller.dart';

const int _initialChangesCount = 4;

/// The visit preparation: a period, visit summary, what changed,
/// between-visit stats, questions for the doctor and private notes.
class VisitPrepScreen extends ConsumerWidget {
  const VisitPrepScreen({
    super.key,
    required this.profileId,
    required this.profileName,
  });

  final String profileId;
  final String profileName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final args = (profileId: profileId, profileName: profileName);
    final async = ref.watch(visitPrepControllerProvider(args));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.routeVisitPrepTitle)),
      body: switch (async) {
        AsyncValue(value: final state?) => _VisitBody(
          key: ValueKey(state.visitId),
          args: args,
          state: state,
        ),
        AsyncError() => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.visitPrepLoadError),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.invalidate(visitPrepControllerProvider(args)),
                  child: Text(l10n.commonRetry),
                ),
              ],
            ),
          ),
        ),
        _ => const Center(child: LoadingIndicator()),
      },
    );
  }
}

class _VisitBody extends ConsumerStatefulWidget {
  const _VisitBody({super.key, required this.args, required this.state});

  final VisitPrepArgs args;
  final VisitPrepState state;

  @override
  ConsumerState<_VisitBody> createState() => _VisitBodyState();
}

class _VisitBodyState extends ConsumerState<_VisitBody> {
  late final TextEditingController _notes = TextEditingController(
    text: widget.state.notes,
  );
  final TextEditingController _newQuestion = TextEditingController();
  String? _appliedTemplateLocale;

  VisitPrepController get _controller =>
      ref.read(visitPrepControllerProvider(widget.args).notifier);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = context.l10n;
    if (_appliedTemplateLocale == l10n.localeName) return;
    _appliedTemplateLocale = l10n.localeName;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.refreshTemplateLanguage(
        ref.read(visitNarrativeStringsPortProvider)(l10n),
      );
    });
  }

  @override
  void dispose() {
    _notes.dispose();
    _newQuestion.dispose();
    super.dispose();
  }

  Future<void> _run(Future<VisitActionOutcome> Function() action) async {
    final outcome = await action();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(outcome.message)));
  }

  Future<void> _pickVisitDate() async {
    final state = widget.state;
    final picked = await showDatePicker(
      context: context,
      initialDate: state.visitDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(state.visitDate.year + 3),
    );
    if (picked != null) _controller.setVisitDate(picked);
  }

  Future<void> _pickPeriod() async {
    final state = widget.state;
    final now = ref.read(visitPrepNowProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today.isAfter(state.period.end) ? today : state.period.end,
      initialDateRange: DateTimeRange(
        start: state.period.start,
        end: state.period.end,
      ),
    );
    if (picked != null && mounted) {
      await _controller.setPeriod(
        TimeRange(start: picked.start, end: picked.end),
        strings: ref.read(visitNarrativeStringsPortProvider)(context.l10n),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state =
        ref.watch(visitPrepControllerProvider(widget.args)).value ??
        widget.state;
    final layout = context.layoutTokens;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canExport = ref.watch(visitPdfSharePortProvider) != null;
    final gap = SizedBox(height: layout.sectionSpacing);

    final items = <Widget>[
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            _HeaderRow(
              buttonKey: const ValueKey('visit_date_change'),
              tooltip: l10n.visitPrepChangeDateTooltip,
              onPressed: _pickVisitDate,
              icon: Icons.event_outlined,
              child: Text(
                l10n.visitPrepVisitHeader(
                  formatFactDate(state.visitDate, locale: l10n.localeName),
                ),
                style: theme.textTheme.titleMedium,
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant),
            _HeaderRow(
              buttonKey: const ValueKey('visit_period_change'),
              tooltip: l10n.visitPrepChangePeriodTooltip,
              onPressed: _pickPeriod,
              icon: Icons.date_range_outlined,
              child: _CoveringText(state: state),
            ),
          ],
        ),
      ),
      if (state.summary.trim().isNotEmpty) ...[
        gap,
        _VisitSummaryCard(state: state),
      ],
      if (state.savedVisits.isNotEmpty) ...[
        gap,
        _SavedVisits(
          state: state,
          onOpen: (visit) => _controller.openSaved(
            visit,
            strings: ref.read(visitNarrativeStringsPortProvider)(l10n),
          ),
          onNew: () => _controller.startNewVisit(
            strings: ref.read(visitNarrativeStringsPortProvider)(l10n),
          ),
        ),
      ],
      if (state.facts.changes.isNotEmpty) ...[
        gap,
        _ChangesSection(
          visitId: state.visitId,
          period: state.period,
          changes: state.facts.changes,
        ),
      ],
      if (state.facts.betweenVisits.isNotEmpty ||
          state.facts.gaps.isNotEmpty) ...[
        gap,
        _BetweenVisitsSection(facts: state.facts),
      ],
      gap,
      _QuestionsSection(
        questions: state.questions,
        newQuestion: _newQuestion,
        controller: _controller,
      ),
      gap,
      Card(
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: l10n.visitPrepNotesTitle,
                padding: const EdgeInsets.only(bottom: 4),
              ),
              Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.visitPrepNotesPrivacy,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('visit_notes_field'),
                controller: _notes,
                minLines: 3,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                onChanged: _controller.setNotes,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: l10n.visitPrepNotesHint,
                ),
              ),
            ],
          ),
        ),
      ),
      SizedBox(height: layout.sectionSpacing + 4),
      FilledButton.icon(
        key: const ValueKey('visit_save_button'),
        onPressed: state.busy
            ? null
            : () => _run(() => _controller.save(l10n: l10n)),
        icon: const Icon(Icons.save_outlined, size: 18),
        label: Text(l10n.importSave),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('visit_export_button'),
              onPressed: state.busy || !canExport
                  ? null
                  : () => _run(
                      () => _controller.exportPdf(
                        pdfStrings: visitPdfStringsFromL10n(l10n),
                        l10n: l10n,
                      ),
                    ),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: Text(l10n.visitPrepExportPdfButton),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('visit_share_button'),
              onPressed: state.busy || !canExport
                  ? null
                  : () => _run(
                      () => _controller.share(
                        pdfStrings: visitPdfStringsFromL10n(l10n),
                        l10n: l10n,
                      ),
                    ),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: Text(l10n.visitPrepShareButton),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 14,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.visitPrepDisclaimer,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    ];

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            8,
            layout.pageHorizontalPadding,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (_, index) =>
                ReadableWidthContainer(child: items[index]),
          ),
        ),
      ],
    );
  }
}

class _VisitSummaryCard extends StatelessWidget {
  const _VisitSummaryCard({required this.state});

  final VisitPrepState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final (bg, fg, icon) = switch (state.summaryKind) {
      VisitSummaryKind.critical => (
        clinical.alertBg,
        clinical.alertFg,
        Icons.error_outline_rounded,
      ),
      VisitSummaryKind.shiftsAndUnretested ||
      VisitSummaryKind.shiftsOnly ||
      VisitSummaryKind.unretestedOnly ||
      VisitSummaryKind.hba1cOnly => (
        clinical.reviewBg,
        clinical.reviewFg,
        Icons.priority_high_rounded,
      ),
      VisitSummaryKind.trendsOnly || VisitSummaryKind.homesOnly => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        Icons.trending_up_rounded,
      ),
      VisitSummaryKind.quiet => (
        clinical.normalBg,
        clinical.normalFg,
        Icons.check_circle_outline_rounded,
      ),
    };

    final changedCount = state.facts.changes.length;
    final totalQuestions = state.questions.length;
    final selectedQuestions = state.questions.where((q) => q.selected).length;

    return Card(
      key: const ValueKey('visit_summary_card'),
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: fg),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.visitPrepSummaryTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              state.summary,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
            if (changedCount > 0 ||
                totalQuestions > 0 ||
                state.hasHba1cDiscordance ||
                state.inRangeTrendCount > 0) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (changedCount > 0)
                    _SummaryCountPill(
                      icon: Icons.compare_arrows_rounded,
                      label: l10n.visitPrepSummaryChangedCount(changedCount),
                    ),
                  if (totalQuestions > 0)
                    _SummaryCountPill(
                      icon: Icons.help_outline_rounded,
                      label: l10n.visitPrepSummaryQuestionsCount(
                        selectedQuestions,
                        totalQuestions,
                      ),
                    ),
                  if (state.hasHba1cDiscordance)
                    _SummaryCountPill(
                      icon: Icons.difference_outlined,
                      label: l10n.visitPrepPillHba1cGap,
                    ),
                  if (state.inRangeTrendCount > 0)
                    _SummaryCountPill(
                      icon: Icons.trending_up_rounded,
                      label: l10n.visitPrepPillTrends(state.inRangeTrendCount),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryCountPill extends StatelessWidget {
  const _SummaryCountPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(context.layoutTokens.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.onSurfaceVariant),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One header line with a leading icon and trailing edit button.
class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.buttonKey,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    required this.child,
  });

  final Key buttonKey;
  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: colors.primary),
            const SizedBox(width: 12),
            Expanded(child: child),
            IconButton(
              key: buttonKey,
              tooltip: tooltip,
              onPressed: onPressed,
              icon: const Icon(Icons.edit_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoveringText extends ConsumerWidget {
  const _CoveringText({required this.state});

  final VisitPrepState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(visitPrepNowProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final end = state.period.end == today
        ? l10n.visitPrepToday
        : formatFactDate(state.period.end, locale: l10n.localeName);
    final reason = switch (state.origin) {
      PeriodOrigin.sinceLastVisit => l10n.visitPrepReasonSinceLast,
      PeriodOrigin.firstVisit => l10n.visitPrepReasonFirstVisit,
      PeriodOrigin.custom || PeriodOrigin.saved => '',
    };
    return Text(
      l10n.visitPrepCovers(
        formatFactDate(state.period.start, locale: l10n.localeName),
        end,
        reason,
      ),
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

class _SavedVisits extends StatelessWidget {
  const _SavedVisits({
    required this.state,
    required this.onOpen,
    required this.onNew,
  });

  final VisitPrepState state;
  final ValueChanged<VisitPrep> onOpen;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SectionHeader(
                title: l10n.visitPrepSavedVisitsTitle,
                padding: EdgeInsets.zero,
              ),
            ),
            TextButton.icon(
              key: const ValueKey('new_visit_button'),
              onPressed: onNew,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(l10n.visitPrepNewVisitButton),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < state.savedVisits.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Builder(
                  builder: (_) {
                    final visit = state.savedVisits[i];
                    final selected = visit.id == state.visitId;
                    return Material(
                      color: selected
                          ? colors.primaryContainer
                          : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('saved_visit_${visit.id}'),
                        onTap: () => onOpen(visit),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.visitPrepSavedVisitTitle(
                                  formatFactDate(
                                    visit.visitDate,
                                    locale: l10n.localeName,
                                  ),
                                ),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: selected
                                      ? colors.onPrimaryContainer
                                      : colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                l10n.visitPrepSavedVisitSubtitle(
                                  formatFactDate(
                                    visit.periodStart,
                                    locale: l10n.localeName,
                                  ),
                                  formatFactDate(
                                    visit.periodEnd,
                                    locale: l10n.localeName,
                                  ),
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: selected
                                      ? colors.onPrimaryContainer.withValues(
                                          alpha: 0.8,
                                        )
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The same mapping the report detail screen applies to an interpretation.
ObservationInterpretation? _interpretationOf(ResultStatus status) =>
    switch (status) {
      ResultStatus.criticalLow => ObservationInterpretation.criticalLow,
      ResultStatus.low => ObservationInterpretation.low,
      ResultStatus.criticalHigh => ObservationInterpretation.criticalHigh,
      ResultStatus.high => ObservationInterpretation.high,
      ResultStatus.abnormal => ObservationInterpretation.abnormal,
      ResultStatus.normal => ObservationInterpretation.normal,
      ResultStatus.unknown => null,
    };

String _valueWithUnit(ResultPoint point) =>
    visitValueWithUnit(point.valueText, humanizeUnits(point.unit));

String _changeLine(VisitTestChange c) {
  if (c.previous.unit == c.latest.unit) {
    final unit = humanizeUnits(c.latest.unit);
    return '${c.previous.valueText} → '
        '${visitValueWithUnit(c.latest.valueText, unit)}';
  }
  return '${_valueWithUnit(c.previous)} → ${_valueWithUnit(c.latest)}';
}

String _dateSpan(DateTime from, DateTime to, {String? locale}) {
  final start = formatFactDate(from, locale: locale);
  final lastSpace = start.lastIndexOf(' ');
  final shortStart = from.year == to.year && lastSpace > 0
      ? start.substring(0, lastSpace)
      : start;
  return '$shortStart → ${formatFactDate(to, locale: locale)}';
}

class _ChangesSection extends StatefulWidget {
  const _ChangesSection({
    required this.visitId,
    required this.period,
    required this.changes,
  });

  final String visitId;
  final TimeRange period;
  final List<VisitTestChange> changes;

  @override
  State<_ChangesSection> createState() => _ChangesSectionState();
}

class _ChangesSectionState extends State<_ChangesSection> {
  bool _showAll = false;

  @override
  void didUpdateWidget(_ChangesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visitId != widget.visitId ||
        oldWidget.period != widget.period) {
      _showAll = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final visibleChanges = _showAll
        ? widget.changes
        : widget.changes.take(_initialChangesCount).toList();
    final remainingCount = widget.changes.length - _initialChangesCount;

    return Column(
      key: const ValueKey('visit_changes'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l10n.visitPrepWhatChangedTitle),
        SegmentedListGroup(
          children: [
            for (final c in visibleChanges)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.test,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (_interpretationOf(c.latest.status)
                            case final interp?) ...[
                          const SizedBox(width: 8),
                          ClinicalStatusBadge.fromInterpretation(
                            colors: clinical,
                            interpretation: interp,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _changeLine(c),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        if (c.change.direction != ChangeDirection.same) ...[
                          const SizedBox(width: 4),
                          Icon(
                            c.change.direction == ChangeDirection.up
                                ? Icons.arrow_upward_rounded
                                : Icons.arrow_downward_rounded,
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _dateSpan(
                        c.previous.date,
                        c.latest.date,
                        locale: l10n.localeName,
                      ),
                      style: secondary,
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (remainingCount > 0) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            key: const ValueKey('visit_changes_toggle'),
            onPressed: () => setState(() => _showAll = !_showAll),
            icon: Icon(
              _showAll ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 18,
            ),
            label: Text(
              _showAll
                  ? l10n.visitPrepShowFewerChanges
                  : l10n.visitPrepShowMoreChanges(remainingCount),
            ),
          ),
        ],
      ],
    );
  }
}

class _BetweenVisitsSection extends StatelessWidget {
  const _BetweenVisitsSection({required this.facts});

  final VisitFacts facts;

  String _support(AppLocalizations l10n, BetweenVisitFact m) {
    final days = l10n.visitPrepDayCount(m.days);
    final range = m.min == m.max
        ? l10n.visitPrepSameEveryDay
        : '${m.min}–${m.max}';
    return '$range · $days';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      key: const ValueKey('visit_between'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l10n.visitPrepBetweenVisitsTitle),
        SegmentedListGroup(
          children: [
            for (final m in facts.betweenVisits)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.metric,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          visitValueWithUnit(
                            m.average,
                            m.unit.isEmpty ? null : humanizeUnits(m.unit),
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _support(l10n, m),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            for (final gap in facts.gaps)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        visitGapText(gap),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _QuestionsSection extends StatelessWidget {
  const _QuestionsSection({
    required this.questions,
    required this.newQuestion,
    required this.controller,
  });

  final List<VisitQuestion> questions;
  final TextEditingController newQuestion;
  final VisitPrepController controller;

  void _add() {
    controller.addQuestion(newQuestion.text);
    newQuestion.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: l10n.visitPrepQuestionsTitle,
          padding: EdgeInsets.only(bottom: questions.isNotEmpty ? 2 : 8),
        ),
        if (questions.isNotEmpty) ...[
          Text(
            l10n.visitPrepQuestionsHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
        ],
        SegmentedListGroup(
          children: [
            for (final question in questions)
              _QuestionTile(
                key: ValueKey('question_${question.id}'),
                question: question,
                controller: controller,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('add_question_field'),
                controller: newQuestion,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: l10n.visitPrepAddQuestionHint,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              key: const ValueKey('add_question_button'),
              tooltip: l10n.visitPrepAddQuestionTooltip,
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

String _questionKindLabel(AppLocalizations l10n, QuestionKind? kind) =>
    switch (kind) {
      QuestionKind.labChange ||
      QuestionKind.mixedOverflow => l10n.visitPrepQuestionKindLabChange,
      QuestionKind.notRetested => l10n.visitPrepQuestionKindFollowUp,
      QuestionKind.homeMetricChange => l10n.visitPrepQuestionKindHomeTrend,
      QuestionKind.hba1cDifference => l10n.visitPrepQuestionKindGlucoseCheck,
      QuestionKind.inRangeTrend => l10n.visitPrepQuestionKindTrend,
      QuestionKind.betweenVisits => l10n.visitPrepQuestionKindBetweenVisits,
      QuestionKind.gap => l10n.visitPrepQuestionKindTrackingGap,
      QuestionKind.routine => l10n.visitPrepQuestionKindRoutine,
      null => l10n.visitPrepQuestionKindCustom,
    };

/// A question row: tap toggles inclusion in the PDF, long-press or the edit
/// icon edits it in place.
class _QuestionTile extends StatefulWidget {
  const _QuestionTile({
    super.key,
    required this.question,
    required this.controller,
  });

  final VisitQuestion question;
  final VisitPrepController controller;

  @override
  State<_QuestionTile> createState() => _QuestionTileState();
}

class _QuestionTileState extends State<_QuestionTile> {
  late final TextEditingController _text = TextEditingController(
    text: widget.question.text,
  );
  bool _editing = false;

  @override
  void didUpdateWidget(_QuestionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.question.text != _text.text) _text.text = widget.question.text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _toggle() => widget.controller.setQuestionSelected(
    widget.question.id,
    !widget.question.selected,
  );

  void _startEditing() => setState(() => _editing = true);

  void _finishEditing() => setState(() => _editing = false);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final id = widget.question.id;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_editing) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: ValueKey('question_text_$id'),
                controller: _text,
                autofocus: true,
                minLines: 1,
                maxLines: null,
                textInputAction: TextInputAction.done,
                onChanged: (value) => widget.controller.editQuestion(id, value),
                onSubmitted: (_) => _finishEditing(),
              ),
            ),
            TextButton(onPressed: _finishEditing, child: Text(l10n.commonDone)),
          ],
        ),
      );
    }
    final included = widget.question.selected;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.35);
    return Semantics(
      button: true,
      label: widget.question.text,
      value: included
          ? l10n.visitPrepIncludedInPdf
          : l10n.visitPrepLeftOutOfPdf,
      onTap: _toggle,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.commonEdit): _startEditing,
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: InkWell(
                onTap: _toggle,
                onLongPress: _startEditing,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            included
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: included ? colors.primary : colors.outline,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _questionKindLabel(l10n, widget.question.kind),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: included
                                      ? colors.onSurfaceVariant
                                      : colors.onSurfaceVariant.withValues(
                                          alpha: 0.6,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.question.text,
                                style: included
                                    ? bodyStyle
                                    : bodyStyle?.copyWith(
                                        decoration: TextDecoration.lineThrough,
                                        color: colors.onSurfaceVariant
                                            .withValues(alpha: 0.6),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('question_edit_$id'),
            tooltip: l10n.visitPrepEditQuestionTooltip,
            onPressed: _startEditing,
            icon: Icon(
              Icons.edit_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
