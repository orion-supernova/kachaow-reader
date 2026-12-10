import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../reader/reader_screen.dart';
import 'cover_art.dart';

/// The library's "Continue reading" hero: the most recently opened,
/// unfinished book — cover, title, progress — one tap from the reader.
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
    final percent = (_progress * 100).floor().clamp(0, 99);

    return Semantics(
      button: true,
      label: l10n.uiContinueReadingSemantics(book.title, percent),
      excludeSemantics: true,
      child: Material(
        color: ka.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ka.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                // Plain art, not the Hero: the same book's grid tile already
                // owns the cover's hero tag on this route.
                SizedBox(
                  width: 52,
                  height: 78,
                  child: BookCoverArt(
                    book: book,
                    radius: 6,
                    showProgress: false,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.uiContinueReadingEyebrow,
                        style: ka
                            .ui(size: 10, weight: FontWeight.w700)
                            .copyWith(color: ka.accent, letterSpacing: 2),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ka.display(size: 16.5),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: SizedBox(
                                height: 4,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: ka.hairline.withValues(alpha: 0.7),
                                    ),
                                    FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: _progress.clamp(0.0, 1.0),
                                      child: ColoredBox(color: ka.accent),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            l10n.uiPercentRead(percent),
                            style: ka.mono(size: 11, color: ka.inkMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ka.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    context.icons.play,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
