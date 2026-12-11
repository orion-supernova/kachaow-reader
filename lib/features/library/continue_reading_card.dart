import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../reader/reader_screen.dart';
import 'book_card.dart' show LibraryProgressBar;
import 'cover_art.dart';

/// The library's "Continue reading" hero: the most recently opened,
/// unfinished book — a large cover over a soft wash of its own colours,
/// title, author, progress and a Continue button.
///
/// It goes straight to [ReaderScreen] (the same push the detail screen's
/// Continue button makes), skipping the detail page: resuming is the single
/// most common thing a returning reader does. Pushed on the root navigator
/// so the reader covers the tab bar.
class ContinueReadingCard extends StatelessWidget {
  const ContinueReadingCard({super.key, required this.book});

  final Book book;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  void _open(BuildContext context) {
    Haptics.press();
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(KaPageRoute(builder: (_) => ReaderScreen(book: book)));
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    final percent = (_progress * 100).floor().clamp(0, 99);
    final radius = BorderRadius.circular(22);

    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Plain art, not the Hero: the same book's grid tile already
          // owns the cover's hero tag on this route.
          SizedBox(
            width: 96,
            height: 144,
            child: BookCoverArt(book: book, elevation: 0.8),
          ),
          const SizedBox(width: 18),
          Expanded(
            // At least the cover's height, taller when a two-line title
            // (narrow phones, large text) needs the room.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 144),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.uiContinueReadingEyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka
                          .ui(
                            size: 11,
                            weight: FontWeight.w700,
                            color: ka.accent,
                          )
                          .copyWith(letterSpacing: 1.2),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ka.display(size: 20).copyWith(height: 1.15),
                    ),
                    if (book.author.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        book.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka.ui(size: 13.5, color: ka.inkMuted),
                      ),
                    ],
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: LibraryProgressBar(
                            value: _progress,
                            height: 4,
                            track: ka.ink.withValues(alpha: dark ? 0.14 : 0.10),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            l10n.uiPercentRead(percent),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ka
                                .ui(
                                  size: 12.5,
                                  weight: FontWeight.w500,
                                  color: ka.inkMuted,
                                )
                                .copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    KaButton(
                      label: l10n.lib2Continue,
                      icon: context.icons.play,
                      onPressed: () => _open(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: l10n.uiContinueReadingSemantics(book.title, percent),
      onTap: () => _open(context),
      excludeSemantics: true,
      child: KaPressable(
        onTap: () => _open(context),
        pressedScale: 0.985,
        pressedOpacity: 0.9,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: ka.surface)),
                // The cover's own colours, blurred into a soft wash and
                // veiled toward the surface so text stays readable.
                Positioned.fill(
                  child: Opacity(
                    opacity: dark ? 0.55 : 0.38,
                    child: BookCoverWash(book: book),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          ka.surface.withValues(alpha: dark ? 0.25 : 0.30),
                          ka.surface.withValues(alpha: dark ? 0.62 : 0.72),
                        ],
                      ),
                    ),
                  ),
                ),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
