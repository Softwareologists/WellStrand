import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_explanation_strings.dart';
import 'package:phr/core/l10n/l10n_pdf_strings.dart';
import 'package:phr/core/normalization/unit_display.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_controller.dart';

/// The visit preparation: a period, what changed, between-visit
/// stats, questions for the doctor and private notes.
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
    final wasNull = _appliedTemplateLocale == null;
    _appliedTemplateLocale = l10n.localeName;
    if (wasNull && l10n.localeName == 'en') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.refreshTemplateLanguage(L10nExplanationStrings(l10n));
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
        strings: L10nExplanationStrings(context.l10n),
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
    final canExport = ref.watch(visitPdfSharePortProvider) != null;
    const divider = Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Divider(height: 1),
    );

    final items = <Widget>[
      _HeaderRow(
        buttonKey: const ValueKey('visit_date_change'),
        tooltip: l10n.visitPrepChangeDateTooltip,
        onPressed: _pickVisitDate,
        child: Text(
          l10n.visitPrepVisitHeader(
            formatFactDate(state.visitDate, locale: l10n.localeName),
          ),
          style: theme.textTheme.titleMedium,
        ),
      ),
      _HeaderRow(
        buttonKey: const ValueKey('visit_period_change'),
        tooltip: l10n.visitPrepChangePeriodTooltip,
        onPressed: _pickPeriod,
        child: _CoveringText(state: state),
      ),
      if (state.savedVisits.isNotEmpty) ...[
        divider,
        _SavedVisits(
          state: state,
          onOpen: (visit) => _controller.openSaved(
            visit,
            strings: L10nExplanationStrings(l10n),
          ),
          onNew: () =>
              _controller.startNewVisit(strings: L10nExplanationStrings(l10n)),
        ),
      ],
      if (state.facts.changes.isNotEmpty) ...[
        divider,
        _ChangesSection(changes: state.facts.changes),
      ],
      if (state.facts.betweenVisits.isNotEmpty ||
          state.facts.gaps.isNotEmpty) ...[
        divider,
        _BetweenVisitsSection(facts: state.facts),
      ],
      divider,
      _QuestionsSection(
        questions: state.questions,
        newQuestion: _newQuestion,
        controller: _controller,
      ),
      divider,
      _SectionHeading(l10n.visitPrepNotesTitle),
      const SizedBox(height: 4),
      Text(
        l10n.visitPrepNotesPrivacy,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 8),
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
      SizedBox(height: layout.sectionSpacing),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton(
            key: const ValueKey('visit_save_button'),
            onPressed: state.busy
                ? null
                : () => _run(() => _controller.save(l10n: l10n)),
            child: Text(l10n.importSave),
          ),
          OutlinedButton(
            key: const ValueKey('visit_export_button'),
            onPressed: state.busy || !canExport
                ? null
                : () => _run(
                    () => _controller.exportPdf(
                      pdfStrings: visitPdfStringsFromL10n(l10n),
                      l10n: l10n,
                    ),
                  ),
            child: Text(l10n.visitPrepExportPdfButton),
          ),
          OutlinedButton(
            key: const ValueKey('visit_share_button'),
            onPressed: state.busy || !canExport
                ? null
                : () => _run(
                    () => _controller.share(
                      pdfStrings: visitPdfStringsFromL10n(l10n),
                      l10n: l10n,
                    ),
                  ),
            child: Text(l10n.visitPrepShareButton),
          ),
        ],
      ),
      const SizedBox(height: 20),
      Text(
        l10n.visitPrepDisclaimer,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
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

/// A section heading in the primary colour.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      title,
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
  }
}

/// One header line with a trailing edit button.
class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.buttonKey,
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final Key buttonKey;
  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: child),
      IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: const Icon(Icons.edit_rounded),
      ),
    ],
  );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _SectionHeading(l10n.visitPrepSavedVisitsTitle)),
            TextButton(
              key: const ValueKey('new_visit_button'),
              onPressed: onNew,
              child: Text(l10n.visitPrepNewVisitButton),
            ),
          ],
        ),
        for (final visit in state.savedVisits)
          ListTile(
            key: ValueKey('saved_visit_${visit.id}'),
            contentPadding: EdgeInsets.zero,
            selected: visit.id == state.visitId,
            title: Text(
              l10n.visitPrepSavedVisitTitle(
                formatFactDate(visit.visitDate, locale: l10n.localeName),
              ),
            ),
            subtitle: Text(
              l10n.visitPrepSavedVisitSubtitle(
                formatFactDate(visit.periodStart, locale: l10n.localeName),
                formatFactDate(visit.periodEnd, locale: l10n.localeName),
              ),
            ),
            onTap: () => onOpen(visit),
          ),
      ],
    );
  }
}

/// The same mapping the report detail screen applies to an interpretation.
ObservationInterpretation? _interpretationOf(ResultStatus status) =>
    switch (status) {
      ResultStatus.low => ObservationInterpretation.low,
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

class _ChangesSection extends StatelessWidget {
  const _ChangesSection({required this.changes});

  final List<VisitTestChange> changes;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      key: const ValueKey('visit_changes'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(l10n.visitPrepWhatChangedTitle),
        for (final c in changes)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(c.test, style: theme.textTheme.titleSmall),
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
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _changeLine(c),
                        style: theme.textTheme.bodyMedium,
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
    );
  }
}

class _BetweenVisitsSection extends StatelessWidget {
  const _BetweenVisitsSection({required this.facts});

  final VisitFacts facts;

  String _support(AppLocalizations l10n, Map<String, Object?> m) {
    final days = l10n.visitPrepDayCount((m['days'] as num).toInt());
    final range = '${m['min']}' == '${m['max']}'
        ? l10n.visitPrepSameEveryDay
        : '${m['min']}–${m['max']}';
    return '$range · $days';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('visit_between'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(l10n.visitPrepBetweenVisitsTitle),
        for (final m in facts.betweenVisits)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${m['metric']}',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      visitValueWithUnit(
                        m['average'],
                        m['unit'] == null
                            ? null
                            : humanizeUnits('${m['unit']}'),
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
                Text(
                  _support(l10n, m),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        for (final gap in facts.gaps)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(visitGapText(gap), style: theme.textTheme.bodyMedium),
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
        _SectionHeading(l10n.visitPrepQuestionsTitle),
        if (questions.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            l10n.visitPrepQuestionsHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 8),
        SegmentedListGroup(
          children: [
            for (final question in questions)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _QuestionTile(
                  key: ValueKey('question_${question.id}'),
                  question: question,
                  controller: controller,
                ),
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

/// A question row: tap crosses it off or restores it, long-press edits it in
/// place.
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
    if (_editing) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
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
    final style = theme.textTheme.bodyLarge;
    return Semantics(
      excludeSemantics: true,
      button: true,
      label: widget.question.text,
      value: included
          ? l10n.visitPrepIncludedInPdf
          : l10n.visitPrepLeftOutOfPdf,
      onTap: _toggle,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.commonEdit): _startEditing,
      },
      child: InkWell(
        onTap: _toggle,
        onLongPress: _startEditing,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                widget.question.text,
                style: included
                    ? style
                    : style?.copyWith(
                        decoration: TextDecoration.lineThrough,
                        color: theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
