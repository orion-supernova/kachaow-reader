import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../pro/pro_badge.dart';
import '../pro/pro_glyphs.dart';
import '../reader/paged/book_layout.dart';
import '../reader/reader_sheet_kit.dart';
import 'recap_channel.dart';
import 'recap_prompts.dart';
import 'recap_providers.dart';
import 'recap_ranges.dart';
import 'recap_sheet.dart';

/// Recaps on the reading screen, one layer of the reader's stack:
///
///  * keeps the book's "reached" mark (what recaps may cover);
///  * after a break of [kPreviouslyBreak] or more, a "Welcome back" card
///    offering a recap of the last pages before the reader's position;
///  * at the end of a chapter (Pro, model ready), a small pill offering
///    that chapter's recap.
///
/// Renders nothing off iOS or on devices that can't run Apple Intelligence.
class RecapLayer extends ConsumerStatefulWidget {
  const RecapLayer({
    super.key,
    required this.book,
    required this.chapters,
    required this.position,
    required this.initialPosition,
    required this.lastOpenedAt,
  });

  final RecapBook book;
  final List<BookChapter> chapters;
  final ValueListenable<int> position;

  /// Where the book opened (its saved position).
  final int initialPosition;

  /// When the book was opened before this visit (null: never).
  final DateTime? lastOpenedAt;

  @override
  ConsumerState<RecapLayer> createState() => _RecapLayerState();
}

class _RecapLayerState extends ConsumerState<RecapLayer> {
  static const _sampleEvery = Duration(seconds: 15);

  /// A forward move larger than this between samples is a jump (scrub,
  /// search, contents), not reading, and doesn't count as reached.
  static const _maxReadStep = 5000;

  late final bool _due = previouslyDue(
    lastOpenedAt: widget.lastOpenedAt,
    now: DateTime.now(),
    position: widget.initialPosition,
  );
  bool _cardOpen = false;
  int? _endedChapter;
  Timer? _pillTimer;
  Timer? _sampler;
  late int _lastSample = widget.initialPosition;
  late int _lastPosition = widget.initialPosition;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  RecapReach get _reach =>
      ref.read(recapReachProvider(widget.book.id).notifier);

  @override
  void initState() {
    super.initState();
    _cardOpen = _due;
    widget.position.addListener(_onPosition);
    // Recaps exist only on iOS: elsewhere nothing is tracked.
    if (_supported) {
      _sampler = Timer.periodic(_sampleEvery, (_) => _sample());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _supported) _reach.reach(widget.initialPosition);
    });
  }

  @override
  void didUpdateWidget(RecapLayer old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _sampler?.cancel();
    _pillTimer?.cancel();
    super.dispose();
  }

  void _sample() {
    if (!mounted) return;
    final now = widget.position.value;
    if (now - _lastSample <= _maxReadStep) _reach.reach(now);
    _lastSample = now;
  }

  void _onPosition() {
    if (!_supported) return;
    final now = widget.position.value;
    final before = _lastPosition;
    _lastPosition = now;
    // Reading on past the reopen point puts the card away.
    if (_cardOpen && (now - widget.initialPosition).abs() > 250) {
      setState(() => _cardOpen = false);
    }
    // Reading (not jumping) across a chapter's end.
    if (now <= before || now - before > 600) return;
    for (final c in widget.chapters) {
      if (before < c.endToken && now >= c.endToken && c.title != null) {
        _reach.reach(c.endToken);
        if (now < widget.book.tokens.length) _offerChapter(c.index);
        return;
      }
      if (c.startToken > now) break;
    }
  }

  void _offerChapter(int chapter) {
    if (!ref.read(proStatusProvider)) return;
    if (_status() != RecapStatus.available) return;
    _pillTimer?.cancel();
    setState(() => _endedChapter = chapter);
    _pillTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _endedChapter = null);
    });
  }

  RecapStatus _status() {
    final display = Localizations.localeOf(context).languageCode;
    return ref.read(recapAvailabilityProvider(display)).value?.status ??
        RecapStatus.unsupported;
  }

  Future<void> _openPreviously() async {
    setState(() => _cardOpen = false);
    final position = widget.position.value;
    await openRecap(
      context,
      ref,
      RecapTarget(
        book: widget.book,
        kind: RecapKind.previously,
        span: previouslySpan(
          position: position,
          paragraphs: widget.book.paragraphs,
        ),
      ),
    );
  }

  Future<void> _openChapter(int index) async {
    _pillTimer?.cancel();
    setState(() => _endedChapter = null);
    final chapter = widget.chapters[index];
    final reached = ref.read(recapReachProvider(widget.book.id));
    final span = chapterRecapSpan(chapter, reached: reached);
    await openRecap(
      context,
      ref,
      RecapTarget(
        book: widget.book,
        kind: RecapKind.chapter,
        span: span?.span,
        chapterTitle: chapter.title,
        partial: span?.partial ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return const SizedBox.shrink();
    }
    final display = Localizations.localeOf(context).languageCode;
    final status =
        ref.watch(recapAvailabilityProvider(display)).value?.status ??
        RecapStatus.unsupported;
    final l10n = AppLocalizations.of(context)!;
    Widget? child;
    if (_cardOpen &&
        (status == RecapStatus.available ||
            status == RecapStatus.appleIntelligenceOff)) {
      final days = widget.lastOpenedAt == null
          ? 0
          : DateTime.now().difference(widget.lastOpenedAt!).inDays;
      child = _WelcomeBackCard(
        key: const ValueKey('previously'),
        title: l10n.recapWelcomeBack,
        body: l10n.recapWelcomeBackBody(days),
        primary: l10n.recapShowRecap,
        secondary: l10n.recapNotNow,
        onPrimary: _openPreviously,
        onSecondary: () => setState(() => _cardOpen = false),
      );
    } else if (_endedChapter != null && status == RecapStatus.available) {
      final index = _endedChapter!;
      child = _ChapterEndPill(
        key: ValueKey('chapter-$index'),
        label: l10n.recapChapterEnd,
        action: l10n.recapAction,
        onTap: () => _openChapter(index),
        onClose: () => setState(() => _endedChapter = null),
      );
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    final pad = MediaQuery.paddingOf(context);
    return Positioned(
      top: pad.top + 52,
      left: pad.left + 12,
      right: pad.right + 12,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: reduce ? 0 : 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, -0.15),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

class _WelcomeBackCard extends StatelessWidget {
  const _WelcomeBackCard({
    super.key,
    required this.title,
    required this.body,
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.onSecondary,
  });

  final String title;
  final String body;
  final String primary;
  final String secondary;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        decoration: BoxDecoration(
          color: ka.surfaceRaised,
          borderRadius: BorderRadius.circular(KaTheme.radiusCard),
          border: Border.all(
            color: ka.hairline.withValues(alpha: 0.7),
            width: 0.6,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.4 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ka.accent.withValues(alpha: dark ? 0.18 : 0.1),
                  ),
                  child: Icon(KaGlyphs.sparkleFill, size: 17, color: ka.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: ka.ui(size: 16, weight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const ProBadge(
                            compact: true,
                            feature: ProFeature.recaps,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        body,
                        style: ka
                            .ui(size: 13.5, color: ka.inkMuted)
                            .copyWith(height: 1.4),
                      ),
                    ],
                  ),
                ),
                ReaderCloseButton(tooltip: secondary, onTap: onSecondary),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 46),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  KaButton(
                    label: primary,
                    icon: KaGlyphs.sparkle,
                    onPressed: onPrimary,
                  ),
                  KaButton(
                    label: secondary,
                    style: KaButtonStyle.plain,
                    onPressed: onSecondary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterEndPill extends StatelessWidget {
  const _ChapterEndPill({
    super.key,
    required this.label,
    required this.action,
    required this.onTap,
    required this.onClose,
  });

  final String label;
  final String action;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: ka.surfaceRaised,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: ka.hairline.withValues(alpha: 0.7),
          width: 0.6,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.1),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(KaGlyphs.sparkleFill, size: 15, color: ka.accent),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka.ui(size: 14, weight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 6),
          KaButton(label: action, style: KaButtonStyle.plain, onPressed: onTap),
          ReaderCloseButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}
