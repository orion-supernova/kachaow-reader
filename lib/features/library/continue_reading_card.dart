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
/// unfinished book — a large cover on a gradient drawn from the cover's
/// own colour, the title, author and progress, and two ways back in:
/// Continue (where you left off, in the mode you left it) and Listen.
///
/// It goes straight to the reader (the same open the detail screen's
/// Continue button makes), skipping the detail page: resuming is the single
/// most common thing a returning reader does.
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
    final radius = BorderRadius.circular(KaRadius.xl);
    final listening = ref.watch(
      settingsProvider.select((s) => s.readingMode == ReaderMode.audio),
    );

    final details = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.uiContinueReadingEyebrow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka.eyebrow(ka.inkMuted),
          ),
          const SizedBox(height: 6),
          Text(
            book.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: ka.title1.copyWith(fontSize: 22),
          ),
          if (book.author.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              book.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.ui(size: 14, color: ka.inkMuted),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: LibraryProgressBar(
                  value: _progress,
                  height: 4,
                  track: ka.ink.withValues(alpha: ka.isDark ? 0.16 : 0.12),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  l10n.uiPercentRead(percent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.tabular(
                    ka.ui(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final content = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Plain art, not the Hero: the same book's grid tile already
              // owns the cover's hero tag on this route.
              SizedBox(
                width: 100,
                height: 150,
                child: BookCoverArt(book: book, elevation: 1.2),
              ),
              const SizedBox(width: 18),
              Expanded(child: details),
            ],
          ),
          const SizedBox(height: 18),
          Builder(
            builder: (context) {
              final continueButton = KaButton(
                label: l10n.lib2Continue,
                icon: context.icons.play,
                expand: true,
                onPressed: () => _open(context),
              );
              // Already in Listen: Continue *is* listening.
              if (listening) return continueButton;
              final listenButton = Semantics(
                label: l10n.uxListenToBook(book.title),
                excludeSemantics: true,
                button: true,
                onTap: () => _listen(context, ref),
                child: KaButton(
                  label: l10n.uxListen,
                  icon: context.icons.catSound,
                  style: KaButtonStyle.tonal,
                  expand: true,
                  onPressed: () => _listen(context, ref),
                ),
              );
              // Large text: the two actions stack instead of squeezing.
              if (MediaQuery.textScalerOf(context).scale(10) > 13) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    continueButton,
                    const SizedBox(height: 10),
                    listenButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 3, child: continueButton),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: listenButton),
                ],
              );
            },
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      label: l10n.uiContinueReadingSemantics(book.title, percent),
      child: KaPressable(
        onTap: () => _open(context),
        pressedScale: 0.985,
        pressedOpacity: 0.92,
        borderRadius: radius,
        child: CoverToneBuilder(
          book: book,
          builder: (context, tone) {
            final stage = CoverTone.stage(tone, ka);
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: KaShadows.card(ka),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: AnimatedContainer(
                  duration: KaMotion.duration(context, KaMotion.slow),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        stage,
                        Color.lerp(stage, ka.surface, 0.55)!,
                        ka.surface,
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                  child: content,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
