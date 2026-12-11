import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../pro/pro_glyphs.dart';
import '../reader/paged/book_layout.dart';
import 'recap_prompts.dart';
import 'recap_providers.dart';
import 'recap_ranges.dart';
import 'recap_sheet.dart';

/// The small recap button on a chapter row of the contents. Shown only for
/// chapters the reader has reached (all of a finished chapter, or the part
/// read so far) and only where Apple Intelligence can run; nothing else.
class RecapChapterButton extends ConsumerWidget {
  const RecapChapterButton({
    super.key,
    required this.book,
    required this.chapter,
    required this.currentToken,
  });

  final RecapBook book;
  final BookChapter chapter;

  /// The reader's position now (counts as reached).
  final int currentToken;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    final display = Localizations.localeOf(context).languageCode;
    final status = ref.watch(recapAvailabilityProvider(display)).value?.status;
    if (status == null || !status.visible) return const SizedBox.shrink();
    final stored = ref.watch(recapReachProvider(book.id));
    final reached = stored > currentToken ? stored : currentToken;
    final span = chapterRecapSpan(chapter, reached: reached);
    if (span == null) return const SizedBox.shrink();
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return KaIconButton(
      icon: KaGlyphs.fileText,
      glyph: const KaMark.ask(size: 17),
      tooltip: l10n.recapTocTooltip,
      size: 30,
      iconSize: 15,
      filled: false,
      color: ka.accent,
      onPressed: () => openRecap(
        context,
        ref,
        RecapTarget(
          book: book,
          kind: RecapKind.chapter,
          span: span.span,
          chapterTitle: chapter.title,
          partial: span.partial,
        ),
      ),
    );
  }
}
