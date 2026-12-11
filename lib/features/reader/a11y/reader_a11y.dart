import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../engine/rsvp_controller.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/token.dart';
import '../reader_context.dart';

/// The text of the sentence holding token [index]: what a screen reader
/// hears for the pacing stage while it is paused.
String sentenceTextAt(List<Token> tokens, int index) {
  if (tokens.isEmpty) return '';
  final i = index.clamp(0, tokens.length - 1);
  final start = i - tokens[i].indexInSentence;
  final end = (start + tokens[i].sentenceLength).clamp(
    start + 1,
    tokens.length,
  );
  final b = StringBuffer();
  for (var t = start; t < end; t++) {
    if (t > start) {
      b.write(
        tokens[t].paragraphIndex == tokens[t - 1].paragraphIndex
            ? ReaderContext.separatorBefore(tokens[t])
            : ' ',
      );
    }
    b.write(tokens[t].text);
  }
  return b.toString();
}

/// The screen-reader face of the pacing stage (Ka-Chaow word / sentence
/// flash and Guided): one element that plays or pauses on activation and
/// carries named actions for what the touch gestures do (previous / next
/// sentence, open Book view), so VoiceOver, TalkBack, Switch Control and
/// Voice Control reach all of it.
///
/// The element reads the sentence at the cursor while paused. It stays
/// quiet while playing: words flashing at hundreds a minute can't be spoken
/// by a screen reader, and announcing each would drown it. After a
/// sentence step the new sentence is announced. With [describeSentence]
/// false (Guided, whose paragraphs are readable themselves) the stage's
/// own text stays reachable inside it.
///
/// The touch gesture detectors inside should be excluded from semantics:
/// this widget declares their actions.
class StageSemantics extends StatefulWidget {
  const StageSemantics({
    super.key,
    required this.controller,
    required this.child,
    this.onOpenBook,
    this.describeSentence = true,
    this.positionLocked = false,
  });

  final RsvpController controller;
  final Widget child;

  /// Opens Book view (the flash stages); null where the stage is the book.
  final VoidCallback? onOpenBook;
  final bool describeSentence;

  /// The scrub lock: no sentence steps, no starting playback by a tap.
  final bool positionLocked;

  @override
  State<StageSemantics> createState() => _StageSemanticsState();
}

class _StageSemanticsState extends State<StageSemantics> {
  late int _sentence;
  late bool _playing;

  int _sentenceOf(int index) {
    final tokens = widget.controller.tokens;
    if (tokens.isEmpty) return 0;
    // The sentence's first token: sentence numbers don't always change at
    // a heading, its start does.
    final i = index.clamp(0, tokens.length - 1);
    return i - tokens[i].indexInSentence;
  }

  @override
  void initState() {
    super.initState();
    _sentence = _sentenceOf(widget.controller.index);
    _playing = widget.controller.isPlaying;
    _listen(widget.controller);
  }

  @override
  void didUpdateWidget(StageSemantics old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _unlisten(old.controller);
      _listen(widget.controller);
      _sync();
    }
  }

  @override
  void dispose() {
    _unlisten(widget.controller);
    super.dispose();
  }

  void _listen(RsvpController c) {
    c.addListener(_sync);
    c.currentIndex.addListener(_sync);
  }

  void _unlisten(RsvpController c) {
    c.removeListener(_sync);
    c.currentIndex.removeListener(_sync);
  }

  /// Rebuilds only when what is announced changes: per sentence (not per
  /// word) and on play / pause.
  void _sync() {
    final sentence = _sentenceOf(widget.controller.index);
    final playing = widget.controller.isPlaying;
    if (sentence == _sentence && playing == _playing) return;
    if (!mounted) return;
    setState(() {
      _sentence = sentence;
      _playing = playing;
    });
  }

  void _step(bool forward) {
    final c = widget.controller;
    Haptics.tick();
    forward ? c.skipSentence() : c.rewindSentence();
    final text = sentenceTextAt(c.tokens, c.index);
    if (text.isEmpty) return;
    // Android reads the changed live region by itself; iOS needs the
    // announcement.
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        text,
        Directionality.of(context),
      );
    }
  }

  void _toggle() {
    final c = widget.controller;
    if (widget.positionLocked && !c.isPlaying) return;
    Haptics.press();
    c.toggle();
  }

  @override
  Widget build(BuildContext context) {
    // Without app localizations (bare widget tests) there is nothing to
    // say: the stage is passed through.
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return widget.child;
    final c = widget.controller;
    final label = _playing
        ? l10n.a11yStagePlaying
        : sentenceTextAt(c.tokens, c.index);
    final canStep = !widget.positionLocked && c.tokens.isNotEmpty;
    return Semantics(
      container: true,
      explicitChildNodes: !widget.describeSentence,
      liveRegion: !_playing,
      label: label,
      hint: _playing ? l10n.a11yStageHintPlaying : l10n.a11yStageHintPaused,
      onTap: _toggle,
      customSemanticsActions: {
        if (canStep)
          CustomSemanticsAction(label: l10n.rc2PrevSentence): () =>
              _step(false),
        if (canStep)
          CustomSemanticsAction(label: l10n.rc2NextSentence): () => _step(true),
        if (!_playing && !widget.positionLocked && widget.onOpenBook != null)
          CustomSemanticsAction(label: l10n.a11yOpenBookView):
              widget.onOpenBook!,
      },
      child: widget.describeSentence
          ? ExcludeSemantics(child: widget.child)
          : widget.child,
    );
  }
}

/// Shown on the Ka-Chaow flash stage while a screen reader is on: the mode
/// is visual (words flash faster than speech can follow), so it points to
/// Listen, which reads the book aloud, and lets the reader stay if they
/// read the screen with some sight.
class RsvpScreenReaderNotice extends StatelessWidget {
  const RsvpScreenReaderNotice({
    super.key,
    required this.onListen,
    required this.onDismiss,
  });

  final VoidCallback onListen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: KaGlass(
          borderRadius: BorderRadius.circular(22),
          opacity: 0.9,
          shadow: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.a11yRsvpNoticeTitle,
                    style: ka.ui(size: 15, weight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.a11yRsvpNoticeBody,
                  style: ka
                      .ui(size: 13.5, color: ka.inkMuted)
                      .copyWith(height: 1.35),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  children: [
                    KaButton(
                      label: l10n.a11yRsvpNoticeStay,
                      style: KaButtonStyle.plain,
                      onPressed: onDismiss,
                    ),
                    KaButton(
                      key: const ValueKey('rsvp-notice-listen'),
                      label: l10n.a11yRsvpNoticeListen,
                      onPressed: onListen,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
