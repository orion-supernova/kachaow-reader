import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../player/reader_dock.dart';
import 'book_card.dart' show LibraryProgressBar;
import 'cover_art.dart';
import 'cover_tone.dart';

/// The library's "Continue reading" hero: the most recently opened,
/// unfinished book on its own stage — no card around it. The library's
/// ambient light (see [LibraryAmbience]) already glows in the cover's own
/// colour behind it, so the book simply sits in that light: a large cover
/// with a printed-book shadow, the title set big in Fraunces, the author,
/// how far you are, and two ways back in: Continue (where you left off, in
/// the mode you left it) and Listen.
///
/// It goes straight to the reader (the same open the detail screen's
/// Continue button makes), skipping the detail page: resuming is the single
/// most common thing a returning reader does.
///
/// With large text the stage stacks — cover above, words below at full
/// width — so nothing is cut short.
class ContinueReadingCard extends ConsumerWidget {
  const ContinueReadingCard({super.key, required this.book});

  final Book book;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  void _open(BuildContext context) {
    Haptics.press();
    openReader(context, book);
  }

  void _listen(BuildContext context, WidgetRef ref) {
    Haptics.press();
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(readingMode: ReaderMode.audio));
    openReader(context, book);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final percent = (_progress * 100).floor().clamp(0, 99);
    final listening = ref.watch(
      settingsProvider.select((s) => s.readingMode == ReaderMode.audio),
    );
    final scaler = MediaQuery.textScalerOf(context);
    final largeText = scaler.scale(10) > 13;

    return LayoutBuilder(
      builder: (context, c) {
        // Stack when the words would be squeezed: large text, or a stage
        // too narrow for a cover and a title side by side.
        final stacked = largeText || c.maxWidth < 270;
        final coverW = stacked ? 112.0 : (c.maxWidth * 0.33).clamp(92, 136);

        final cover = ExcludeSemantics(
          child: CoverToneBuilder(
            book: book,
            // The cover casts its own colour: a soft bloom of its tone
            // around and below it, so the book seems lit from within the
            // room's light rather than pasted on it.
            builder: (context, tone) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(KaRadius.cover),
                boxShadow: [
                  BoxShadow(
                    color: _bloom(tone, ka),
                    blurRadius: 52,
                    spreadRadius: 6,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: SizedBox(
                width: coverW.toDouble(),
                height: coverW * 1.5,
                // Plain art, not the Hero: the same book's grid tile
                // already owns the cover's hero tag on this route.
                child: BookCoverArt(book: book, elevation: 1.6),
              ),
            ),
          ),
        );

        final details = ExcludeSemantics(
          child: Column(
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.uiContinueReadingEyebrow,
                maxLines: 2,
                textAlign: stacked ? TextAlign.center : TextAlign.start,
                style: ka.eyebrow(ka.accent),
              ),
              const SizedBox(height: KaSpace.s),
              Text(
                book.title,
                maxLines: stacked ? 4 : 3,
                overflow: TextOverflow.ellipsis,
                textAlign: stacked ? TextAlign.center : TextAlign.start,
                style: ka.displayHero.copyWith(
                  fontSize: stacked ? 26 : (coverW > 120 ? 27 : 24),
                ),
              ),
              if (book.author.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  book.author,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: stacked ? TextAlign.center : TextAlign.start,
                  style: ka.ui(size: 15, color: ka.inkMuted),
                ),
              ],
              const SizedBox(height: KaSpace.l),
              _Progress(value: _progress, percent: percent, stacked: stacked),
            ],
          ),
        );

        final continueButton = KaButton(
          label: l10n.lib2Continue,
          icon: context.icons.play,
          large: true,
          expand: true,
          onPressed: () => _open(context),
        );
        final Widget actions;
        if (listening) {
          // Already in Listen: Continue *is* listening.
          actions = continueButton;
        } else {
          final listenButton = Semantics(
            label: l10n.uxListenToBook(book.title),
            excludeSemantics: true,
            button: true,
            onTap: () => _listen(context, ref),
            child: KaButton(
              label: l10n.uxListen,
              icon: context.icons.catSound,
              style: KaButtonStyle.tonal,
              large: true,
              expand: true,
              onPressed: () => _listen(context, ref),
            ),
          );
          actions = stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    continueButton,
                    const SizedBox(height: 10),
                    listenButton,
                  ],
                )
              : Row(
                  children: [
                    Expanded(flex: 3, child: continueButton),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: listenButton),
                  ],
                );
        }

        return Semantics(
          container: true,
          label: l10n.uiContinueReadingSemantics(book.title, percent),
          child: KaPressable(
            onTap: () => _open(context),
            pressedScale: 0.985,
            pressedOpacity: 0.92,
            hoverColor: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stacked) ...[
                  Center(child: cover),
                  const SizedBox(height: KaSpace.xl),
                  details,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      cover,
                      const SizedBox(width: KaSpace.xl),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: details,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: KaSpace.xl),
                actions,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The colour a cover casts: its tone, deep and saturated on dark
/// canvases (a glow), mid-dark and softer on paper (a coloured shadow).
Color _bloom(Color tone, KaTheme ka) {
  final hsl = HSLColor.fromColor(tone);
  if (ka.isDark) {
    return hsl
        .withSaturation(hsl.saturation.clamp(0.0, 0.7))
        .withLightness(hsl.lightness.clamp(0.3, 0.4))
        .toColor()
        .withValues(alpha: 0.85);
  }
  return hsl
      .withSaturation(hsl.saturation.clamp(0.0, 0.5))
      .withLightness(hsl.lightness.clamp(0.35, 0.5))
      .toColor()
      .withValues(alpha: 0.55);
}

/// How far into the book: a slim bar and the percentage beside it (under
/// it when stacked).
class _Progress extends StatelessWidget {
  const _Progress({
    required this.value,
    required this.percent,
    required this.stacked,
  });

  final double value;
  final int percent;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final bar = LibraryProgressBar(
      value: value,
      height: 4,
      track: ka.ink.withValues(alpha: ka.isDark ? 0.16 : 0.12),
    );
    final label = Text(
      l10n.uiPercentRead(percent),
      maxLines: 1,
      style: ka.tabular(
        ka.ui(size: 13, weight: FontWeight.w600, color: ka.inkMuted),
      ),
    );
    if (stacked) {
      return Column(
        children: [
          SizedBox(width: 180, child: bar),
          const SizedBox(height: 8),
          label,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: bar),
        const SizedBox(width: 10),
        label,
      ],
    );
  }
}
