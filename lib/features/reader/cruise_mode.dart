import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'reader_context.dart';

/// The full-book "guided" view: the real page laid out as scrollable
/// paragraphs, sharing the RSVP position. Pressing play runs a moving
/// highlight (word or sentence) that follows the pace and auto-scrolls to
/// keep itself in view — for readers who'd rather read the page with a guide
/// than watch words flash. Tapping a paragraph moves the cursor there.
///
/// Opened with a top-down slide (see `openBookViewRoute`) to match its
/// swipe-down entry gesture.
class BookView extends ConsumerStatefulWidget {
  const BookView({super.key, required this.controller, required this.title});

  final RsvpController controller;
  final String title;

  @override
  ConsumerState<BookView> createState() => _BookViewState();
}

class _BookViewState extends ConsumerState<BookView> {
  late final List<ParagraphSlice> _paragraphs;
  late final ScrollController _scroll;
  final GlobalKey _activeKey = GlobalKey();
  int _lastActivePara = -1;

  RsvpController get _c => widget.controller;
  List<Token> get _tokens => _c.tokens;

  @override
  void initState() {
    super.initState();
    _paragraphs = ReaderContext.paragraphs(_tokens);
    _scroll = ScrollController();
    _c.currentIndex.addListener(_onAdvance);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureActiveVisible());
  }

  int _activeParaIndex() {
    final idx = _c.index;
    final found = _paragraphs.indexWhere((p) => p.contains(idx));
    return found < 0 ? 0 : found;
  }

  void _onAdvance() {
    if (!mounted) return;
    final para = _activeParaIndex();
    if (para != _lastActivePara) {
      _lastActivePara = para;
      // Only auto-scroll when playing, so a reader browsing by hand isn't
      // yanked around.
      if (_c.isPlaying) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _ensureActiveVisible(),
        );
      }
    }
  }

  void _ensureActiveVisible() {
    final ctx = _activeKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.4,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _c.currentIndex.removeListener(_onAdvance);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final settings = ref.watch(settingsProvider);
    final granularity = settings.bookGranularity;

    return Scaffold(
      backgroundColor: ka.readerCanvas,
      appBar: AppBar(
        backgroundColor: ka.readerCanvas,
        title: Text(
          widget.title,
          style: ka
              .ui(size: 14, weight: FontWeight.w500)
              .copyWith(color: ka.inkMuted),
        ),
        leading: IconButton(
          icon: Icon(Icons.expand_less_rounded, color: ka.inkMuted),
          tooltip: 'Back to reader',
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          _GranularityToggle(
            value: granularity,
            ka: ka,
            onChanged: (g) =>
                ref.read(settingsProvider.notifier).update(
                  (s) => s.copyWith(bookGranularity: g),
                ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => FloatingActionButton(
          backgroundColor: ka.accent,
          foregroundColor: Colors.white,
          onPressed: _c.toggle,
          child: Icon(
            _c.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
        ),
      ),
      body: SafeArea(
        child: ValueListenableBuilder<int>(
          valueListenable: _c.currentIndex,
          builder: (context, currentIndex, _) {
            final activePara = _activeParaIndex();
            return ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 120),
              itemCount: _paragraphs.length,
              itemBuilder: (context, i) {
                final para = _paragraphs[i];
                final isActive = i == activePara;
                return _ParagraphTile(
                  key: isActive ? _activeKey : null,
                  slice: para,
                  tokens: _tokens,
                  settings: settings,
                  granularity: granularity,
                  currentIndex: currentIndex,
                  isActive: isActive,
                  ka: ka,
                  onTap: () => _seekTo(para.startToken),
                );
              },
            );
          },
        ),
      ),
    );
  }

  void _seekTo(int index) {
    final from = _c.index;
    _c.seekTo(index);
    if (from == index || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Moved'),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(label: 'Undo', onPressed: () => _c.seekTo(from)),
      ),
    );
  }
}

/// A single-tap segmented control switching word/sentence highlight.
class _GranularityToggle extends StatelessWidget {
  const _GranularityToggle({
    required this.value,
    required this.ka,
    required this.onChanged,
  });

  final HighlightGranularity value;
  final KaTheme ka;
  final ValueChanged<HighlightGranularity> onChanged;

  @override
  Widget build(BuildContext context) {
    final isWord = value == HighlightGranularity.word;
    return TextButton.icon(
      onPressed: () => onChanged(
        isWord ? HighlightGranularity.sentence : HighlightGranularity.word,
      ),
      icon: Icon(
        isWord ? Icons.text_fields_rounded : Icons.notes_rounded,
        size: 18,
        color: ka.inkMuted,
      ),
      label: Text(
        isWord ? 'Word' : 'Sentence',
        style: ka.ui(size: 12).copyWith(color: ka.inkMuted),
      ),
    );
  }
}

class _ParagraphTile extends StatelessWidget {
  const _ParagraphTile({
    super.key,
    required this.slice,
    required this.tokens,
    required this.settings,
    required this.granularity,
    required this.currentIndex,
    required this.isActive,
    required this.ka,
    required this.onTap,
  });

  final ParagraphSlice slice;
  final List<Token> tokens;
  final AppSettings settings;
  final HighlightGranularity granularity;
  final int currentIndex;
  final bool isActive;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = slice.isHeading
        ? settings.readingFontSize * 0.62
        : settings.readingFontSize * 0.44;
    final baseColor = isActive ? ka.readerInk : ka.inkMuted;
    final style = readingTextStyle(
      settings.readingFont,
      size: size,
      color: baseColor,
      weight: slice.isHeading ? FontWeight.w700 : FontWeight.w400,
      height: 1.55,
    );

    // The active paragraph renders per-token so the pace cursor can be
    // highlighted; others are a single cheap Text.
    final Widget text;
    if (isActive && !slice.isHeading) {
      final activeSentence = tokens[currentIndex.clamp(0, tokens.length - 1)]
          .sentenceIndex;
      final spans = <TextSpan>[];
      for (var i = slice.startToken; i < slice.endToken; i++) {
        final lit = granularity == HighlightGranularity.word
            ? i == currentIndex
            : tokens[i].sentenceIndex == activeSentence;
        final last = i == slice.endToken - 1;
        spans.add(
          TextSpan(
            text: last ? tokens[i].text : '${tokens[i].text} ',
            style: lit
                ? style.copyWith(color: ka.accent, fontWeight: FontWeight.w600)
                : style,
          ),
        );
      }
      text = Text.rich(TextSpan(children: spans));
    } else {
      text = Text(slice.text, style: style);
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: isActive ? ka.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: isActive
              ? Border(left: BorderSide(color: ka.accent, width: 2.5))
              : null,
        ),
        child: text,
      ),
    );
  }
}

/// A top-down slide route for the Book View, matching its swipe-down entry.
Route<void> openBookViewRoute({
  required RsvpController controller,
  required String title,
}) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => BookView(controller: controller, title: title),
    transitionsBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}
