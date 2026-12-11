import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../l10n/app_localizations.dart';
import '../../models/token.dart';
import '../../providers.dart' show settingsProvider;
import '../pro/pro_badge.dart';
import '../pro/pro_glyphs.dart';
import '../reader/reader_context.dart';
import '../reader/reader_sheet_kit.dart';
import 'recap_channel.dart';
import 'recap_engine.dart';
import 'recap_prompts.dart';
import 'recap_providers.dart';
import 'recap_ranges.dart';

/// The book a recap comes from: what the reader screen already holds.
class RecapBook {
  const RecapBook({
    required this.id,
    required this.title,
    required this.language,
    required this.tokens,
    required this.paragraphs,
  });

  final String id;
  final String title;

  /// The language the book's file declares (BCP-47), if any.
  final String? language;
  final List<Token> tokens;
  final List<ParagraphSlice> paragraphs;
}

/// What to recap: a span the reader has already read (see recap_ranges).
class RecapTarget {
  const RecapTarget({
    required this.book,
    required this.kind,
    required this.span,
    this.chapterTitle,
    this.partial = false,
  });

  final RecapBook book;
  final RecapKind kind;
  final TokenSpan? span;
  final String? chapterTitle;
  final bool partial;
}

/// Opens a recap, after the Pro check. Returns once the sheet closes.
Future<void> openRecap(
  BuildContext context,
  WidgetRef ref,
  RecapTarget target,
) async {
  if (!await ProPaywall.ensure(context, ref, ProFeature.recaps)) return;
  if (!context.mounted) return;
  await showReaderPanel<void>(
    context,
    panelWidth: 460,
    builder: (_) => RecapSheet(target: target),
  );
}

/// The recap sheet: checks Apple Intelligence, then writes (or serves from
/// the cache) the recap, streaming it in as the model writes.
class RecapSheet extends ConsumerStatefulWidget {
  const RecapSheet({super.key, required this.target});

  final RecapTarget target;

  @override
  ConsumerState<RecapSheet> createState() => _RecapSheetState();
}

enum _Phase {
  checking,
  off,
  notReady,
  unsupported,
  nothing,
  working,
  done,
  failed,
}

class _RecapSheetState extends ConsumerState<RecapSheet> {
  _Phase _phase = _Phase.checking;
  RecapEngine? _engine;
  StreamSubscription<RecapUpdate>? _sub;
  AppLifecycleListener? _lifecycle;

  int _done = 0;
  int _total = 0;
  String _text = '';
  RecapFailure? _failure;
  RecapLanguageChoice? _language;

  @override
  void initState() {
    super.initState();
    // Coming back from Settings with Apple Intelligence turned on.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_phase == _Phase.off || _phase == _Phase.notReady) _start();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _sub?.cancel();
    if (_phase == _Phase.working) _engine?.cancel();
    super.dispose();
  }

  String get _displayLanguage => Localizations.localeOf(context).languageCode;

  Future<void> _start({bool fresh = false}) async {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.checking;
      _failure = null;
    });
    final display = _displayLanguage;
    ref.invalidate(recapAvailabilityProvider(display));
    final availability = await ref.read(
      recapAvailabilityProvider(display).future,
    );
    if (!mounted) return;
    switch (availability.status) {
      case RecapStatus.appleIntelligenceOff:
        setState(() => _phase = _Phase.off);
        return;
      case RecapStatus.modelNotReady:
        setState(() => _phase = _Phase.notReady);
        return;
      case RecapStatus.deviceNotEligible:
      case RecapStatus.unsupported:
        setState(() => _phase = _Phase.unsupported);
        return;
      case RecapStatus.available:
        break;
    }
    final t = widget.target;
    final span = t.span;
    if (span == null || span.isEmpty) {
      setState(() => _phase = _Phase.nothing);
      return;
    }
    final model = ref.read(recapModelProvider);
    var bookLanguage = t.book.language;
    if (primaryLanguage(bookLanguage) == null) {
      // No language in the file: ask the device what the pages are in.
      final sampleEnd = span.start + 900 < span.end
          ? span.start + 900
          : span.end;
      bookLanguage = await model.detectLanguage(
        spanText(
          t.book.tokens,
          t.book.paragraphs,
          TokenSpan(span.start, sampleEnd),
        ),
      );
      if (!mounted) return;
    }
    final language = pickRecapLanguage(
      bookLanguage: bookLanguage,
      deviceLanguage: display,
      supported: availability.languages,
    );
    final engine = _engine ??= RecapEngine(
      model: model,
      cache: ref.read(recapCacheProvider),
    );
    setState(() {
      _language = language;
      _phase = _Phase.working;
      _text = '';
      _done = 0;
      _total = 0;
    });
    await _sub?.cancel();
    _sub = engine
        .run(
          RecapRequest(
            bookId: t.book.id,
            bookTitle: t.book.title,
            kind: t.kind,
            span: span,
            tokens: t.book.tokens,
            paragraphs: t.book.paragraphs,
            language: language.option,
            contextSize: availability.contextSize,
            chapterTitle: t.chapterTitle,
            partial: t.partial,
          ),
          useCache: !fresh,
        )
        .listen(_onUpdate);
  }

  void _onUpdate(RecapUpdate u) {
    if (!mounted) return;
    setState(() {
      switch (u) {
        case RecapReading(:final done, :final total):
          _done = done;
          _total = total;
        case RecapWriting(:final text):
          _text = text;
        case RecapDone(:final text):
          _text = text;
          _phase = _Phase.done;
          HapticFeedback.lightImpact();
        case RecapFailed(:final failure):
          _failure = failure;
          _phase = failure == RecapFailure.unavailable
              ? _Phase.off
              : _Phase.failed;
      }
    });
  }

  void _stop() {
    _engine?.cancel();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final t = widget.target;
    final label = t.kind == RecapKind.previously
        ? l10n.recapPreviouslyLabel
        : l10n.recapChapterLabel;
    final title = t.kind == RecapKind.previously
        ? t.book.title
        : (t.chapterTitle ?? t.book.title);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 10, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              KaGlyphs.sparkleFill,
                              size: 13,
                              color: ka.accent,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                context.upper(label),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ka
                                    .ui(
                                      size: 11.5,
                                      weight: FontWeight.w700,
                                      color: ka.accent,
                                    )
                                    .copyWith(letterSpacing: 0.9),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const ProBadge(compact: true),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ka.display(size: 21),
                        ),
                        if (t.partial)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              l10n.recapSoFar,
                              style: ka.ui(size: 13, color: ka.inkMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ReaderCloseButton(tooltip: l10n.rs2Close),
                ],
              ),
            ),
            Flexible(
              child: AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: _body(ka, l10n),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(KaTheme ka, AppLocalizations l10n) {
    switch (_phase) {
      case _Phase.checking:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: KaLoader()),
        );
      case _Phase.off:
        return _Notice(
          title: l10n.recapOffTitle,
          body: l10n.recapOffBody,
          action: l10n.recapCheckAgain,
          onAction: _start,
        );
      case _Phase.notReady:
        return _Notice(
          title: l10n.recapNotReadyTitle,
          body: l10n.recapNotReadyBody,
          action: l10n.recapCheckAgain,
          onAction: _start,
        );
      case _Phase.unsupported:
        return _Notice(title: l10n.recapErrorTitle, body: l10n.recapErrorBody);
      case _Phase.nothing:
        return _Notice(
          title: l10n.recapNothingTitle,
          body: l10n.recapNothingBody,
        );
      case _Phase.failed:
        final f = _failure;
        return _Notice(
          title: l10n.recapErrorTitle,
          body: switch (f) {
            RecapFailure.guardrail ||
            RecapFailure.refusal => l10n.recapErrorSensitive,
            RecapFailure.busy => l10n.recapErrorBusy,
            RecapFailure.language => l10n.recapErrorLanguage,
            _ => l10n.recapErrorBody,
          },
          action: l10n.recapTryAgain,
          onAction: _start,
        );
      case _Phase.working:
      case _Phase.done:
        return _recap(ka, l10n);
    }
  }

  Widget _recap(KaTheme ka, AppLocalizations l10n) {
    final settings = ref.watch(settingsProvider);
    final working = _phase == _Phase.working;
    final language = _language;
    final textStyle = readingTextStyle(
      settings.readingFont,
      size: 17,
      color: ka.ink,
      height: 1.55,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (working && _text.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _total > 1
                ? l10n.recapReading(
                    _done + 1 > _total ? _total : _done + 1,
                    _total,
                  )
                : l10n.recapWriting,
            style: ka.ui(size: 14, weight: FontWeight.w500, color: ka.inkMuted),
          ),
          const SizedBox(height: 12),
          _ProgressBar(value: _total == 0 ? null : _done / _total),
          const SizedBox(height: 8),
        ],
        if (_text.isNotEmpty)
          Semantics(
            liveRegion: working,
            child: Text(_text, style: textStyle),
          ),
        if (working && _text.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              const KaLoader(size: 6),
              const SizedBox(width: 10),
              Text(
                l10n.recapWriting,
                style: ka.ui(size: 13, color: ka.inkMuted),
              ),
            ],
          ),
        ],
        if (working) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: KaButton(
              label: l10n.recapStop,
              style: KaButtonStyle.tonal,
              onPressed: _stop,
            ),
          ),
        ],
        if (!working) ...[
          const SizedBox(height: 18),
          if (language != null && language.fellBack)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Note(
                icon: KaGlyphs.translate,
                text: l10n.recapLanguageFallback(
                  _languageName(language.bookLanguage!),
                  language.option.name,
                ),
              ),
            ),
          _Note(icon: KaGlyphs.lockSimple, text: l10n.recapPrivacyNote),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: KaButton(
              label: l10n.recapWriteAgain,
              icon: KaGlyphs.sparkle,
              style: KaButtonStyle.tonal,
              onPressed: () => _start(fresh: true),
            ),
          ),
        ],
      ],
    );
  }

  /// A language code's name in the app's language, from the model's list
  /// when it knows it, else the code itself.
  String _languageName(String code) {
    final display = _displayLanguage;
    final list = ref.read(recapAvailabilityProvider(display)).value?.languages;
    for (final o in list ?? const <RecapLanguageOption>[]) {
      if (primaryLanguage(o.code) == code) return o.name;
    }
    return kRecapLanguageNames[display]?[code] ?? code.toUpperCase();
  }
}

/// Names for book languages the model may not list (so it can't name them
/// itself), in the app's two languages.
const kRecapLanguageNames = <String, Map<String, String>>{
  'en': {
    'tr': 'Turkish',
    'en': 'English',
    'de': 'German',
    'fr': 'French',
    'es': 'Spanish',
    'it': 'Italian',
    'pt': 'Portuguese',
    'nl': 'Dutch',
    'ru': 'Russian',
    'ar': 'Arabic',
    'fa': 'Persian',
    'el': 'Greek',
    'pl': 'Polish',
    'uk': 'Ukrainian',
    'he': 'Hebrew',
    'hi': 'Hindi',
    'ja': 'Japanese',
    'ko': 'Korean',
    'zh': 'Chinese',
    'sv': 'Swedish',
    'da': 'Danish',
    'no': 'Norwegian',
    'fi': 'Finnish',
    'vi': 'Vietnamese',
  },
  'tr': {
    'tr': 'Türkçe',
    'en': 'İngilizce',
    'de': 'Almanca',
    'fr': 'Fransızca',
    'es': 'İspanyolca',
    'it': 'İtalyanca',
    'pt': 'Portekizce',
    'nl': 'Felemenkçe',
    'ru': 'Rusça',
    'ar': 'Arapça',
    'fa': 'Farsça',
    'el': 'Yunanca',
    'pl': 'Lehçe',
    'uk': 'Ukraynaca',
    'he': 'İbranice',
    'hi': 'Hintçe',
    'ja': 'Japonca',
    'ko': 'Korece',
    'zh': 'Çince',
    'sv': 'İsveççe',
    'da': 'Danca',
    'no': 'Norveççe',
    'fi': 'Fince',
    'vi': 'Vietnamca',
  },
};

class _Notice extends StatelessWidget {
  const _Notice({
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ka.accent.withValues(alpha: dark ? 0.16 : 0.09),
            ),
            child: Icon(KaGlyphs.sparkle, size: 26, color: ka.accent),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: ka.ui(size: 17, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.45),
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 16),
            KaButton(
              label: action!,
              style: KaButtonStyle.tonal,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 14, color: ka.inkFaint),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: ka.ui(size: 12.5, color: ka.inkMuted).copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}

/// A thin rounded progress bar in the accent (indeterminate: a soft pulse).
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});

  final double? value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final track = ka.accent.withValues(alpha: 0.14);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 5,
        child: LinearProgressIndicator(
          value: value,
          backgroundColor: track,
          valueColor: AlwaysStoppedAnimation(ka.accent),
        ),
      ),
    );
  }
}
