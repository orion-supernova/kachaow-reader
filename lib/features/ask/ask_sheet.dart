import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart' show settingsProvider;
import '../library/cover_art.dart';
import '../pro/pro_glyphs.dart';
import '../reader/reader_sheet_kit.dart';
import '../reader/tts_service.dart';
import '../recaps/recap_providers.dart' show recapCacheProvider;
import 'ask_controller.dart';
import 'ask_engine.dart';
import 'ask_models.dart';
import 'ask_prompts.dart';
import 'ask_providers.dart';
import 'ask_quota.dart';
import 'ask_tier.dart';

/// Glyphs Ask needs beyond the shared sets (Phosphor, same fonts).
abstract final class AskGlyphs {
  static const _pkg = 'phosphor_flutter';
  static const arrowUp = IconData(
    0xe08e,
    fontFamily: 'PhosphorRegular',
    fontPackage: _pkg,
  );
  static const broom = IconData(
    0xec54,
    fontFamily: 'PhosphorRegular',
    fontPackage: _pkg,
  );
  static const chat = IconData(
    0xe16e,
    fontFamily: 'PhosphorRegular',
    fontPackage: _pkg,
  );
}

/// The utterance id read-aloud uses, so Listen's narrator (which filters
/// by its own ids) ignores its events.
const int kAskSpeechRequestId = -4242;

/// Opens Ask for [book]: a full-height sheet on phones, a tall floating
/// panel on wide windows. [position] is read at each question, so the
/// context follows the reader. [listening] picks Listen's wording for the
/// "explain" prompt; [onBeforeSpeak] lets the reader pause narration before
/// an answer is read aloud.
Future<void> openAskSheet(
  BuildContext context, {
  required AskBook book,
  required int Function() position,
  bool listening = false,
  VoidCallback? onBeforeSpeak,
}) {
  Haptics.tap();
  Widget sheet(BuildContext _) => AskSheet(
    book: book,
    position: position,
    listening: listening,
    onBeforeSpeak: onBeforeSpeak,
  );
  if (readerPanelsFloat(context)) {
    return showReaderPanel<void>(
      context,
      panelWidth: 480,
      maxHeightFraction: 0.88,
      builder: (c) =>
          SizedBox(height: MediaQuery.sizeOf(c).height * 0.8, child: sheet(c)),
    );
  }
  final ka = KaTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: ka.surfaceRaised,
    clipBehavior: Clip.antiAlias,
    barrierColor: Colors.black.withValues(
      alpha: ka.brightness == Brightness.dark ? 0.5 : 0.22,
    ),
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(KaTheme.radiusSheet),
      ),
    ),
    builder: (c) => FractionallySizedBox(heightFactor: 0.96, child: sheet(c)),
  );
}

/// Light clean-up of model output: no markdown symbols on screen.
String askTidy(String text) => text
    .replaceAll(RegExp(r'\*\*|__'), '')
    .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
    .trim();

/// The Ask conversation about one book.
class AskSheet extends ConsumerStatefulWidget {
  const AskSheet({
    super.key,
    required this.book,
    required this.position,
    this.listening = false,
    this.onBeforeSpeak,
  });

  final AskBook book;
  final int Function() position;
  final bool listening;
  final VoidCallback? onBeforeSpeak;

  @override
  ConsumerState<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends ConsumerState<AskSheet> {
  late final AskController _c;
  final _field = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  AppLifecycleListener? _lifecycle;
  StreamSubscription<int?>? _speechEnd;
  TtsService? _tts;

  /// The message being read aloud (its time stamp), if any.
  DateTime? _speaking;
  int _lastCount = 0;
  bool _hadText = false;

  @override
  void initState() {
    super.initState();
    _c = AskController(
      book: widget.book,
      position: widget.position,
      native: ref.read(askNativeProvider),
      cloud: ref.read(askCloudProvider),
      store: ref.read(askStoreProvider),
      recaps: ref.read(recapCacheProvider),
      quota: ref.read(askQuotaProvider),
      tier: () => ref.read(askTierProvider),
    )..addListener(_onChange);
    _field.addListener(_onField);
    // Back from Settings with Apple Intelligence turned on.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_c.phase == AskPhase.blocked) _c.refresh();
      },
    );
    unawaited(_c.start());
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _speechEnd?.cancel();
    if (_speaking != null) _tts?.stop();
    _c
      ..removeListener(_onChange)
      ..dispose();
    _field
      ..removeListener(_onField)
      ..dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onField() => setState(() {});

  void _onChange() {
    if (!mounted) return;
    final count = _c.messages.length;
    final grew = count > _lastCount;
    if (grew &&
        _lastCount > 0 &&
        _c.messages.last.role == AskRole.companion &&
        _c.phase == AskPhase.ready) {
      Haptics.tick(); // an answer landed
    }
    _lastCount = count;
    final hasText = _c.streaming.isNotEmpty;
    final follow = grew || hasText || hasText != _hadText;
    _hadText = hasText;
    setState(() {});
    if (follow) _toBottom();
  }

  /// Keeps the newest line in view while the reader is at the bottom.
  void _toBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      if (!force && p.maxScrollExtent - p.pixels > 220) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        p.jumpTo(p.maxScrollExtent);
      } else {
        _scroll.animateTo(
          p.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _send([String? text, AskQuickPrompt? quick]) async {
    final q = (text ?? _field.text).trim();
    if (q.isEmpty || _c.busy) return;
    Haptics.press();
    if (text == null) _field.clear();
    _toBottom(force: true);
    await _c.send(q, quick: quick);
  }

  Future<void> _clear(AppLocalizations l10n) async {
    final ok = await showKaDialog(
      context,
      title: l10n.askClearTitle,
      message: l10n.askClearBody,
      confirmLabel: l10n.askClearAction,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _stopSpeaking();
    await _c.clear();
    _lastCount = 0;
  }

  Future<void> _copy(AskMessage m, AppLocalizations l10n) async {
    Haptics.tick();
    await Clipboard.setData(ClipboardData(text: askTidy(m.text)));
    if (mounted) {
      KaToast.show(context, message: l10n.askCopied, icon: context.icons.copy);
    }
  }

  Future<void> _toggleSpeak(AskMessage m) async {
    final TtsService tts = _tts ?? ref.read(ttsServiceProvider);
    _tts = tts;
    if (_speaking == m.at) {
      await _stopSpeaking();
      return;
    }
    Haptics.tap();
    widget.onBeforeSpeak?.call();
    await tts.stop();
    _speechEnd ??= tts.onFinish.listen((id) {
      if (id == kAskSpeechRequestId && mounted) {
        setState(() => _speaking = null);
      }
    });
    setState(() => _speaking = m.at);
    final ok = await tts.speak(
      text: askTidy(m.text).replaceAll('• ', ''),
      requestId: kAskSpeechRequestId,
    );
    if (!ok && mounted) setState(() => _speaking = null);
  }

  Future<void> _stopSpeaking() async {
    if (_speaking == null) return;
    setState(() => _speaking = null);
    await _tts?.stop();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    final cover = widget.book.cover;
    final blocked = _c.phase == AskPhase.blocked;
    final checking = _c.phase == AskPhase.checking && _c.messages.isEmpty;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!readerPanelsFloat(context)) const KaGrabber(),
        _Header(
          title: widget.book.title,
          canClear: _c.messages.isNotEmpty && !blocked,
          onClear: () => _clear(l10n),
        ),
        Expanded(
          child: checking
              ? const Center(child: KaLoader())
              : blocked
              ? _blockedView(l10n)
              : _conversation(ka, l10n),
        ),
        if (!blocked && !checking) _composer(ka, l10n),
      ],
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        // The book's cover, blurred into a soft wash of its colours,
        // fading into the sheet toward the conversation.
        if (cover != null)
          ExcludeSemantics(
            child: Opacity(
              opacity: dark ? 0.32 : 0.38,
              child: BookCoverWash(book: cover, sigma: 60),
            ),
          ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  ka.surfaceRaised.withValues(alpha: cover == null ? 1 : 0.35),
                  ka.surfaceRaised.withValues(alpha: cover == null ? 1 : 0.78),
                  ka.surfaceRaised.withValues(alpha: 0.94),
                ],
                stops: const [0, 0.38, 1],
              ),
            ),
          ),
        ),
        body,
      ],
    );
  }

  Widget _blockedView(AppLocalizations l10n) {
    final (title, text, retry) = switch (_c.blocker) {
      AskBlocker.appleIntelligenceOff => (
        l10n.askOffTitle,
        l10n.askOffBody,
        true,
      ),
      AskBlocker.notReady => (
        l10n.askNotReadyTitle,
        l10n.askNotReadyBody,
        true,
      ),
      AskBlocker.limitReached => (l10n.askLimitTitle, l10n.askLimitBody, false),
      AskBlocker.needsUltra => (l10n.askUltraTitle, l10n.askUltraBody, false),
      _ => (l10n.askUnsupportedTitle, l10n.askUnsupportedBody, false),
    };
    final ultra = _c.blocker == AskBlocker.needsUltra;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      child: _Notice(
        title: title,
        body: text,
        action: retry
            ? l10n.askCheckAgain
            : ultra
            ? l10n.askSeePro
            : null,
        onAction: retry
            ? _c.refresh
            : ultra
            ? () => ProPaywall.presenter(context, null)
            : null,
      ),
    );
  }

  Widget _conversation(KaTheme ka, AppLocalizations l10n) {
    final messages = _c.messages;
    final items = <Widget>[
      _Bubble.companion(
        text: l10n.askGreeting,
        label: l10n.askAnswer,
        greeting: true,
      ),
      if (messages.isEmpty) ...[
        const SizedBox(height: 14),
        _QuickPrompts(
          prompts: [
            (AskQuickPrompt.summarizeSoFar, l10n.askQuickSummary),
            (AskQuickPrompt.chapterPoints, l10n.askQuickChapter),
            (
              AskQuickPrompt.explainRecent,
              widget.listening
                  ? l10n.askQuickExplainHeard
                  : l10n.askQuickExplainRead,
            ),
          ],
          enabled: !_c.busy && _c.phase == AskPhase.ready,
          onTap: (p, text) => _send(text, p),
        ),
      ],
      for (final m in messages) ...[
        const SizedBox(height: 18),
        if (m.role == AskRole.reader)
          _Bubble.reader(text: m.text, label: l10n.askYou)
        else
          _Answer(
            message: m,
            label: l10n.askAnswer,
            speaking: _speaking == m.at,
            onCopy: () => _copy(m, l10n),
            onSpeak: () => _toggleSpeak(m),
          ),
      ],
      if (_c.phase == AskPhase.thinking) ...[
        const SizedBox(height: 18),
        _Thinking(label: l10n.askThinking),
      ],
      if (_c.phase == AskPhase.answering && _c.streaming.isNotEmpty) ...[
        const SizedBox(height: 18),
        _Answer.streaming(text: _c.streaming, label: l10n.askAnswer),
      ],
      if (_c.failure != null && !_c.busy) ...[
        const SizedBox(height: 14),
        _InlineNote(
          text: switch (_c.failure!) {
            AskFailure.guardrail ||
            AskFailure.refusal => l10n.askErrorSensitive,
            AskFailure.language => l10n.askErrorLanguage,
            AskFailure.busy || AskFailure.quota => l10n.askErrorBusy,
            AskFailure.network => l10n.askErrorNetwork,
            _ => l10n.askErrorBody,
          },
          action: l10n.askTryAgain,
          onAction: _c.retry,
        ),
      ],
      if (_c.outOfQuestions) ...[
        const SizedBox(height: 14),
        _InlineNote(
          title: l10n.askOutTitle,
          text: l10n.askOutBody(kFreeAsksPerDay),
          action: l10n.askSeePro,
          onAction: () => ProPaywall.presenter(context, null),
          pro: true,
        ),
      ],
      const SizedBox(height: 12),
    ];
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: items,
    );
  }

  Widget _composer(KaTheme ka, AppLocalizations l10n) {
    final busy = _c.busy;
    final canSend = _field.text.trim().isNotEmpty && !busy;
    final remaining = _c.remaining;
    final dark = ka.brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        12 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (remaining != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 4),
              child: Text(
                l10n.askRemaining(remaining),
                style: ka.ui(size: 12, color: ka.inkMuted),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: ka.surfaceRaised.withValues(alpha: dark ? 0.9 : 0.96),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: ka.hairline.withValues(alpha: 0.8),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.3 : 0.06),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _field,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 600,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    cursorColor: ka.accent,
                    style: ka.ui(size: 16),
                    decoration: InputDecoration(
                      hintText: l10n.askFieldHint,
                      hintStyle: ka.ui(size: 16, color: ka.inkFaint),
                      counterText: '',
                      filled: false,
                      isCollapsed: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                busy
                    ? KaIconButton(
                        icon: KaGlyphs.pause,
                        tooltip: l10n.askStop,
                        size: 36,
                        iconSize: 17,
                        onPressed: _c.stop,
                      )
                    : KaIconButton(
                        icon: AskGlyphs.arrowUp,
                        tooltip: l10n.askSend,
                        size: 36,
                        iconSize: 18,
                        color: canSend ? Colors.white : ka.inkFaint,
                        background: canSend ? ka.accent : ka.fill,
                        onPressed: canSend ? _send : null,
                      ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(KaGlyphs.lockSimple, size: 12, color: ka.inkFaint),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    l10n.askSpoilerNote,
                    textAlign: TextAlign.center,
                    style: ka.ui(size: 12, color: ka.inkMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.canClear,
    required this.onClear,
  });

  final String title;
  final bool canClear;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 10, 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(KaGlyphs.sparkleFill, size: 13, color: ka.accent),
                      const SizedBox(width: 6),
                      Text(
                        context.upper(l10n.askButton),
                        style: ka
                            .ui(
                              size: 11.5,
                              weight: FontWeight.w700,
                              color: ka.accent,
                            )
                            .copyWith(letterSpacing: 0.9),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ka.display(size: 20),
                  ),
                ],
              ),
            ),
          ),
          if (canClear)
            KaIconButton(
              icon: AskGlyphs.broom,
              tooltip: l10n.askClear,
              filled: false,
              color: ka.inkMuted,
              onPressed: onClear,
            ),
          ReaderCloseButton(tooltip: l10n.rs2Close),
        ],
      ),
    );
  }
}

/// A line of the conversation: the reader's on the right in a soft accent
/// pill; the greeting on the left in a quiet card.
class _Bubble extends StatelessWidget {
  const _Bubble.reader({required this.text, required this.label})
    : reader = true,
      greeting = false;

  const _Bubble.companion({
    required this.text,
    required this.label,
    this.greeting = false,
  }) : reader = false;

  final String text;
  final String label;
  final bool reader;
  final bool greeting;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(
        color: reader
            ? ka.accent.withValues(alpha: dark ? 0.24 : 0.13)
            : ka.surfaceRaised.withValues(alpha: dark ? 0.7 : 0.8),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(reader ? 18 : 6),
          bottomRight: Radius.circular(reader ? 6 : 18),
        ),
        border: reader
            ? null
            : Border.all(color: ka.hairline.withValues(alpha: 0.6), width: 0.6),
      ),
      child: Text(
        text,
        style: ka.ui(size: 15.5, color: ka.ink).copyWith(height: 1.4),
      ),
    );
    return Semantics(
      container: true,
      label: '$label: $text',
      excludeSemantics: true,
      child: Align(
        alignment: reader ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * (reader ? 0.8 : 0.86),
          ),
          child: greeting
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 8),
                      child: Icon(AskGlyphs.chat, size: 18, color: ka.accent),
                    ),
                    Flexible(child: bubble),
                  ],
                )
              : bubble,
        ),
      ),
    );
  }
}

/// An answer: the book's own reading font, with copy and read aloud.
class _Answer extends ConsumerWidget {
  const _Answer({
    required AskMessage this.message,
    required this.label,
    required this.speaking,
    required VoidCallback this.onCopy,
    required VoidCallback this.onSpeak,
  }) : streamingText = null;

  const _Answer.streaming({required String text, required this.label})
    : message = null,
      streamingText = text,
      speaking = false,
      onCopy = null,
      onSpeak = null;

  final AskMessage? message;
  final String? streamingText;
  final String label;
  final bool speaking;
  final VoidCallback? onCopy;
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final font = ref.watch(settingsProvider.select((s) => s.readingFont));
    final text = askTidy(message?.text ?? streamingText ?? '');
    final live = message == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          // While it streams, screen readers hear it once it settles.
          liveRegion: live,
          label: live ? null : '$label: $text',
          excludeSemantics: !live,
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.topLeft,
            child: Text(
              text,
              style: readingTextStyle(
                font,
                size: 17,
                color: ka.ink,
                height: 1.55,
              ),
            ),
          ),
        ),
        if (!live)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                KaIconButton(
                  icon: context.icons.copy,
                  tooltip: l10n.askCopy,
                  filled: false,
                  size: 32,
                  iconSize: 16,
                  color: ka.inkMuted,
                  onPressed: onCopy,
                ),
                KaIconButton(
                  icon: speaking ? KaGlyphs.pause : KaGlyphs.speakerHigh,
                  tooltip: speaking ? l10n.askStopReading : l10n.askReadAloud,
                  filled: false,
                  size: 32,
                  iconSize: 16,
                  selected: speaking,
                  color: speaking ? ka.accent : ka.inkMuted,
                  onPressed: onSpeak,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Row(
        children: [
          const KaLoader(size: 6),
          const SizedBox(width: 10),
          Text(label, style: ka.ui(size: 14, color: ka.inkMuted)),
        ],
      ),
    );
  }
}

/// The three ready-made questions, as soft outlined pills.
class _QuickPrompts extends StatelessWidget {
  const _QuickPrompts({
    required this.prompts,
    required this.enabled,
    required this.onTap,
  });

  final List<(AskQuickPrompt, String)> prompts;
  final bool enabled;
  final void Function(AskQuickPrompt prompt, String text) onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (prompt, text) in prompts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 26),
            child: KaPressable(
              onTap: enabled ? () => onTap(prompt, text) : null,
              semanticLabel: text,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: ka.surfaceRaised.withValues(alpha: dark ? 0.55 : 0.7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: ka.accent.withValues(alpha: 0.35),
                    width: 0.9,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(KaGlyphs.sparkle, size: 14, color: ka.accent),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        text,
                        style: ka.ui(
                          size: 14.5,
                          weight: FontWeight.w500,
                          color: enabled ? ka.ink : ka.inkFaint,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _InlineNote extends StatelessWidget {
  const _InlineNote({
    required this.text,
    required this.action,
    required this.onAction,
    this.title,
    this.pro = false,
  });

  final String? title;
  final String text;
  final String action;
  final VoidCallback onAction;
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
      decoration: BoxDecoration(
        color: ka.surfaceRaised.withValues(alpha: dark ? 0.75 : 0.85),
        borderRadius: BorderRadius.circular(KaTheme.radiusCard),
        border: Border.all(
          color: ka.hairline.withValues(alpha: 0.7),
          width: 0.6,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: ka.ui(size: 15, weight: FontWeight.w700)),
            const SizedBox(height: 3),
          ],
          Text(
            text,
            style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: KaButton(
              label: action,
              icon: pro ? KaGlyphs.sparkle : null,
              style: pro ? KaButtonStyle.primary : KaButtonStyle.plain,
              onPressed: onAction,
            ),
          ),
        ],
      ),
    );
  }
}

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
    return Column(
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
          constraints: const BoxConstraints(maxWidth: 340),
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
    );
  }
}
