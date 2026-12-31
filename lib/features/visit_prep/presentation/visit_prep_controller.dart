import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/pdf/pdf_strings.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_share_port.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_service.dart';

/// The app overrides these ports in app_dependencies.dart.
final visitPrepRepositoryPortProvider = Provider<VisitPrepRepository>(
  (ref) => throw UnimplementedError(
    'visitPrepRepositoryPortProvider must be overridden.',
  ),
);

final visitFactsBuilderPortProvider = FutureProvider<FactsDocumentBuilder>(
  (ref) => throw UnimplementedError(
    'visitFactsBuilderPortProvider must be overridden.',
  ),
);

final visitPdfSharePortProvider = Provider<PdfSharePort?>((ref) => null);

final visitPdfRendererPortProvider = Provider<VisitPdfRenderer>(
  (ref) => throw UnimplementedError(
    'visitPdfRendererPortProvider must be overridden.',
  ),
);

final visitNarrativeStringsPortProvider =
    Provider<NarrativeStrings Function(AppLocalizations)>(
      (ref) =>
          (_) => const EnglishNarrativeStrings(),
    );

final visitPrepNowProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final visitPrepServiceProvider = FutureProvider<VisitPrepService>((ref) async {
  return VisitPrepService(
    repository: ref.watch(visitPrepRepositoryPortProvider),
    facts: await ref.watch(visitFactsBuilderPortProvider.future),
    renderer: ref.watch(visitPdfRendererPortProvider),
  );
});

enum PeriodOrigin { sinceLastVisit, firstVisit, custom, saved }

class VisitPrepState {
  const VisitPrepState({
    required this.profileId,
    required this.visitId,
    required this.origin,
    required this.visitDate,
    required this.period,
    required this.facts,
    required this.questions,
    required this.baseline,
    required this.notes,
    required this.savedVisits,
    this.summary = '',
    this.summaryKind = VisitSummaryKind.quiet,
    this.hasHba1cDiscordance = false,
    this.inRangeTrendCount = 0,
    this.isSaved = false,
    this.busy = false,
  });

  final String profileId;
  final String visitId;
  final PeriodOrigin origin;
  final DateTime visitDate;
  final TimeRange period;
  final VisitFacts facts;
  final List<VisitQuestion> questions;

  /// The template questions the user last saw, to tell edited text apart.
  final List<VisitQuestion> baseline;
  final String notes;
  final List<VisitPrep> savedVisits;
  final String summary;
  final VisitSummaryKind summaryKind;
  final bool hasHba1cDiscordance;
  final int inRangeTrendCount;
  final bool isSaved;
  final bool busy;

  VisitPrep toVisit() => VisitPrep(
    id: visitId,
    profileId: profileId,
    visitDate: visitDate,
    periodStart: period.start,
    periodEnd: period.end,
    questions: questions,
    notes: notes,
  );

  VisitPrepState copyWith({
    PeriodOrigin? origin,
    DateTime? visitDate,
    TimeRange? period,
    VisitFacts? facts,
    List<VisitQuestion>? questions,
    List<VisitQuestion>? baseline,
    String? notes,
    List<VisitPrep>? savedVisits,
    String? summary,
    VisitSummaryKind? summaryKind,
    bool? hasHba1cDiscordance,
    int? inRangeTrendCount,
    bool? isSaved,
    bool? busy,
  }) => VisitPrepState(
    profileId: profileId,
    visitId: visitId,
    origin: origin ?? this.origin,
    visitDate: visitDate ?? this.visitDate,
    period: period ?? this.period,
    facts: facts ?? this.facts,
    questions: questions ?? this.questions,
    baseline: baseline ?? this.baseline,
    notes: notes ?? this.notes,
    savedVisits: savedVisits ?? this.savedVisits,
    summary: summary ?? this.summary,
    summaryKind: summaryKind ?? this.summaryKind,
    hasHba1cDiscordance: hasHba1cDiscordance ?? this.hasHba1cDiscordance,
    inRangeTrendCount: inRangeTrendCount ?? this.inRangeTrendCount,
    isSaved: isSaved ?? this.isSaved,
    busy: busy ?? this.busy,
  );
}

/// A message for the user after a save, export or share.
class VisitActionOutcome {
  const VisitActionOutcome(this.message, {this.isError = false});

  final String message;
  final bool isError;
}

typedef VisitPrepArgs = ({String profileId, String profileName});

final visitPrepControllerProvider = AsyncNotifierProvider.autoDispose
    .family<VisitPrepController, VisitPrepState, VisitPrepArgs>(
      VisitPrepController.new,
    );

class VisitPrepController extends AsyncNotifier<VisitPrepState> {
  VisitPrepController(this._args);

  final VisitPrepArgs _args;
  int _generation = 0;
  Future<VisitPrepState>? _latestLoad;

  /// Riverpod keeps this notifier when the provider reloads, so what belongs
  /// to one load is checked through that load's [Ref.mounted]. A load that a
  /// newer one overtakes finishes with the newer one's result.
  @override
  Future<VisitPrepState> build() async {
    var load = _startLoad();
    while (true) {
      try {
        final loaded = await load;
        if (identical(load, _latestLoad)) return loaded;
      } catch (_) {
        if (identical(load, _latestLoad)) rethrow;
      }
      load = _latestLoad!;
    }
  }

  Future<VisitPrepState> _startLoad({
    VisitPrep? open,
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) {
    _generation++;
    return _latestLoad = _begin(open: open, strings: strings);
  }

  Future<void> _show(Future<VisitPrepState> load) async {
    final ref = this.ref;
    final gen = _generation;
    final next = await AsyncValue.guard(() => load);
    if (ref.mounted && gen == _generation) state = next;
  }

  Future<VisitPrepState> _begin({
    required VisitPrep? open,
    required NarrativeStrings strings,
  }) async {
    final now = ref.read(visitPrepNowProvider);
    final service = await ref.read(visitPrepServiceProvider.future);
    final today = now();
    final start = await service.start(profileId: _args.profileId, today: today);
    if (start is Failure<VisitPrepStart>) throw start.error;
    final begun = (start as Success<VisitPrepStart>).value;
    final period = open == null
        ? begun.period
        : TimeRange(start: open.periodStart, end: open.periodEnd);
    final facts = await service.factsFor(_args.profileId, period);
    if (facts is Failure<VisitFacts>) throw facts.error;
    final value = (facts as Success<VisitFacts>).value;
    final narrative = service.buildNarrative(
      value,
      today: today,
      strings: strings,
    );
    return VisitPrepState(
      profileId: _args.profileId,
      visitId: open?.id ?? service.newId(),
      origin: open != null
          ? PeriodOrigin.saved
          : begun.last != null
          ? PeriodOrigin.sinceLastVisit
          : PeriodOrigin.firstVisit,
      visitDate:
          open?.visitDate ?? DateTime(today.year, today.month, today.day),
      period: period,
      facts: value,
      questions: open?.questions ?? narrative.questions,
      baseline: open == null ? narrative.questions : const [],
      notes: open?.notes ?? '',
      savedVisits: begun.saved,
      summary: narrative.summary,
      summaryKind: narrative.summaryKind,
      hasHba1cDiscordance: narrative.hasHba1cDiscordance,
      inRangeTrendCount: narrative.inRangeTrendCount,
      isSaved: open != null,
    );
  }

  VisitPrepState get _current => state.requireValue;

  void _update(VisitPrepState Function(VisitPrepState) change) {
    final current = ref.mounted ? state.value : null;
    if (current == null) return;
    state = AsyncData(change(current));
  }

  Future<void> startNewVisit({
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) => _show(_startLoad(strings: strings));

  Future<void> openSaved(
    VisitPrep visit, {
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) => _show(_startLoad(open: visit, strings: strings));

  Future<void> refreshTemplateLanguage(NarrativeStrings strings) async {
    final ref = this.ref;
    if (!ref.mounted || state.value == null) return;
    final gen = _generation;
    final service = await ref.read(visitPrepServiceProvider.future);
    if (!ref.mounted || gen != _generation) return;
    final current = state.value;
    if (current == null) return;
    final today = ref.read(visitPrepNowProvider)();
    final narrative = service.buildNarrative(
      current.facts,
      today: today,
      strings: strings,
    );
    final updateQuestions = !current.isSaved && current.baseline.isNotEmpty;
    _update(
      (s) => s.copyWith(
        summary: narrative.summary,
        summaryKind: narrative.summaryKind,
        hasHba1cDiscordance: narrative.hasHba1cDiscordance,
        inRangeTrendCount: narrative.inRangeTrendCount,
        questions: updateQuestions
            ? service.mergeQuestions(
                current: s.questions,
                baseline: s.baseline,
                built: narrative.questions,
              )
            : null,
        baseline: updateQuestions ? narrative.questions : null,
      ),
    );
  }

  void setVisitDate(DateTime day) => _update(
    (s) => s.copyWith(visitDate: DateTime(day.year, day.month, day.day)),
  );

  Future<void> setPeriod(
    TimeRange period, {
    NarrativeStrings strings = const EnglishNarrativeStrings(),
  }) async {
    final ref = this.ref;
    if (!ref.mounted || state.value == null) return;
    final gen = ++_generation;
    final service = await ref.read(visitPrepServiceProvider.future);
    if (!ref.mounted || gen != _generation) return;
    final facts = await service.factsFor(_args.profileId, period);
    if (!ref.mounted || gen != _generation || facts is Failure<VisitFacts>) {
      return;
    }
    final value = (facts as Success<VisitFacts>).value;
    final today = ref.read(visitPrepNowProvider)();
    final narrative = service.buildNarrative(
      value,
      today: today,
      strings: strings,
    );
    _update(
      (s) => s.copyWith(
        origin: PeriodOrigin.custom,
        period: period,
        facts: value,
        summary: narrative.summary,
        summaryKind: narrative.summaryKind,
        hasHba1cDiscordance: narrative.hasHba1cDiscordance,
        inRangeTrendCount: narrative.inRangeTrendCount,
        questions: service.mergeQuestions(
          current: s.questions,
          baseline: s.baseline,
          built: narrative.questions,
        ),
        baseline: narrative.questions,
      ),
    );
  }

  void setQuestionSelected(String id, bool selected) => _update(
    (s) => s.copyWith(
      questions: [
        for (final q in s.questions)
          if (q.id == id)
            VisitQuestion(
              id: q.id,
              kind: q.kind,
              text: q.text,
              selected: selected,
            )
          else
            q,
      ],
    ),
  );

  void editQuestion(String id, String text) => _update(
    (s) => s.copyWith(
      questions: [
        for (final q in s.questions)
          if (q.id == id)
            VisitQuestion(
              id: q.id,
              kind: q.kind,
              text: text,
              selected: q.selected,
            )
          else
            q,
      ],
    ),
  );

  void addQuestion(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _update(
      (s) => s.copyWith(
        questions: [
          ...s.questions,
          VisitQuestion(
            id: 'own:${DateTime.now().microsecondsSinceEpoch}',
            text: trimmed,
          ),
        ],
      ),
    );
  }

  void setNotes(String notes) => _update((s) => s.copyWith(notes: notes));

  Future<VisitActionOutcome> save({AppLocalizations? l10n}) async {
    final saved = await _save(_current.toVisit(), l10n: l10n);
    return saved ??
        VisitActionOutcome(l10n?.visitPrepSavedOutcome ?? 'Visit saved.');
  }

  Future<VisitActionOutcome> exportPdf({
    VisitPdfStrings pdfStrings = const VisitPdfStrings.english(),
    AppLocalizations? l10n,
  }) => _pdf(share: false, pdfStrings: pdfStrings, l10n: l10n);

  Future<VisitActionOutcome> share({
    VisitPdfStrings pdfStrings = const VisitPdfStrings.english(),
    AppLocalizations? l10n,
  }) => _pdf(share: true, pdfStrings: pdfStrings, l10n: l10n);

  /// Null on success.
  Future<VisitActionOutcome?> _save(
    VisitPrep visit, {
    AppLocalizations? l10n,
  }) async {
    final gen = _generation;
    final service = await ref.read(visitPrepServiceProvider.future);
    final result = await service.save(visit);
    if (result is Failure<void>) {
      return VisitActionOutcome(
        l10n?.visitPrepSaveError ?? 'Unable to save this visit. Try again.',
        isError: true,
      );
    }
    final list = await service.repository.listForProfile(_args.profileId);
    _update(
      (s) => s.copyWith(
        isSaved: (gen == _generation && s.visitId == visit.id)
            ? true
            : s.isSaved,
        savedVisits: list is Success<List<VisitPrep>> ? list.value : null,
      ),
    );
    return null;
  }

  Future<VisitActionOutcome> _pdf({
    required bool share,
    VisitPdfStrings pdfStrings = const VisitPdfStrings.english(),
    AppLocalizations? l10n,
  }) async {
    final port = ref.read(visitPdfSharePortProvider);
    if (port == null) {
      return VisitActionOutcome(
        l10n?.visitPrepShareUnavailable ??
            'Saving and sharing PDFs is unavailable on this device.',
        isError: true,
      );
    }
    final now = ref.read(visitPrepNowProvider);
    final loadedService = ref.read(visitPrepServiceProvider.future);
    final current = _current;
    final visit = current.toVisit();
    _update((s) => s.copyWith(busy: true));
    try {
      final failed = await _save(visit, l10n: l10n);
      if (failed != null) return failed;
      final service = await loadedService;
      final rendered = await service.renderPdf(
        profileName: _args.profileName,
        visit: visit,
        facts: current.facts,
        now: now(),
        strings: pdfStrings,
      );
      if (rendered is Failure<GeneratedVisitPdf>) {
        return VisitActionOutcome(
          l10n?.visitPrepCreatePdfError ??
              'Unable to create the PDF. Try again.',
          isError: true,
        );
      }
      final pdf = (rendered as Success<GeneratedVisitPdf>).value;
      return share
          ? await _sharePdf(
              port,
              pdf,
              subject: pdfStrings.shareSubject,
              l10n: l10n,
            )
          : await _savePdf(port, pdf, l10n: l10n);
    } finally {
      _update((s) => s.copyWith(busy: false));
    }
  }

  Future<VisitActionOutcome> _savePdf(
    PdfSharePort port,
    GeneratedVisitPdf pdf, {
    AppLocalizations? l10n,
  }) async {
    final result = await port.savePdf(
      suggestedFileName: pdf.fileName,
      bytes: pdf.bytes,
    );
    return switch (result) {
      Success<String?>(value: null) => VisitActionOutcome(
        l10n?.visitPrepPdfExportCancelled ??
            'Visit saved. PDF export cancelled.',
      ),
      Success<String?>() => VisitActionOutcome(
        l10n?.visitPrepPdfExported ?? 'Visit saved and PDF exported.',
      ),
      Failure<String?>(error: final AppFailure error) => VisitActionOutcome(
        l10n != null
            ? l10n.visitPrepPdfExportFailed(error.localizedMessage(l10n))
            : 'Visit saved, but the PDF could not be exported: ${error.message}',
        isError: true,
      ),
    };
  }

  Future<VisitActionOutcome> _sharePdf(
    PdfSharePort port,
    GeneratedVisitPdf pdf, {
    String subject = 'Visit preparation',
    AppLocalizations? l10n,
  }) async {
    final result = await port.sharePdf(
      fileName: pdf.fileName,
      bytes: pdf.bytes,
      subject: subject,
    );
    return switch (result) {
      Success<bool>() => VisitActionOutcome(
        l10n?.visitPrepSavedOutcome ?? 'Visit saved.',
      ),
      Failure<bool>(error: final AppFailure error) => VisitActionOutcome(
        l10n != null
            ? l10n.visitPrepPdfShareFailed(error.localizedMessage(l10n))
            : 'Visit saved, but the PDF could not be shared: ${error.message}',
        isError: true,
      ),
    };
  }
}
