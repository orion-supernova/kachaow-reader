import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../classics/catalog_models.dart';
import '../classics/classics_catalog.dart';
import '../classics/classics_flow.dart';
import '../library/cover_art.dart';
import '../library/cover_generator.dart';
import '../player/reader_dock.dart';
import 'club_book.dart';
import 'club_models.dart';
import 'club_providers.dart';
import 'club_widgets.dart';

/// The club's book as this member has it: their own copy (open it), or a
/// clear way to get one. Books are local files, so the club only knows
/// the title and author; free classics and the books that ship with the
/// app are one tap away, anything else is the member's own copy.
class ClubBookCard extends ConsumerStatefulWidget {
  const ClubBookCard({
    super.key,
    required this.clubId,
    required this.book,
    this.progressPct,
  });

  final String clubId;
  final ClubBook book;
  final double? progressPct;

  @override
  ConsumerState<ClubBookCard> createState() => _ClubBookCardState();
}

class _ClubBookCardState extends ConsumerState<ClubBookCard> {
  bool _busy = false;

  Future<void> _linked(String? bookId) async {
    if (bookId == null) return;
    await ref
        .read(clubBookLinksProvider)
        .link(widget.clubId, widget.book.key, bookId);
    if (mounted) setState(() {});
    refreshClubs(ref, widget.clubId);
  }

  Future<void> _get(ClubBookSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      switch (source) {
        case StarterSource(:final book):
          await _linked(await addStarterBookWithFeedback(context, ref, book));
        case CatalogSourceRef(:final book):
          await _linked(await downloadAndImportClassic(context, ref, book));
        case UnknownSource():
          await _lookInClassics();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _lookInClassics() async {
    final l10n = AppLocalizations.of(context)!;
    final language = CatalogLanguage.forLocale(
      widget.book.language ?? Localizations.localeOf(context).languageCode,
    );
    CatalogBook? match;
    try {
      final results = await ref
          .read(classicsCatalogProvider)
          .search(widget.book.title, language);
      match = pickCatalogMatch(widget.book, results);
    } catch (e) {
      if (mounted) KaToast.show(context, message: catalogErrorText(l10n, e));
      return;
    }
    if (!mounted) return;
    if (match == null) {
      KaToast.show(context, message: l10n.clubNotInClassics);
      return;
    }
    await _linked(await downloadAndImportClassic(context, ref, match));
  }

  Future<void> _pickOwn() async {
    final l10n = AppLocalizations.of(context)!;
    final picked = await pickLibraryBook(
      context,
      title: l10n.clubWhichIsClubBook,
    );
    if (picked != null) await _linked(picked.id);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final local = localClubBookIn(
      ref.watch(booksProvider).value ?? const <Book>[],
      ref.read(clubBookLinksProvider),
      widget.clubId,
      widget.book,
    );
    final book = widget.book;
    final source = ClubBookSource.of(book);

    final cover = SizedBox(
      width: 64,
      height: 96,
      child: local != null
          ? BookCoverArt(book: local, radius: 4)
          : BookCoverFrame(
              radius: 4,
              child: GeneratedCover(title: book.title, author: book.author),
            ),
    );

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: cover),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.clubReadingNow.toUpperCase(), style: ka.eyebrow()),
              const SizedBox(height: 4),
              Text(
                book.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: ka.display(size: 21).copyWith(height: 1.15),
              ),
              if (book.author.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(book.author, style: ka.callout),
              ],
              if (widget.progressPct != null) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.clubYourPlace(pctLabel(l10n, widget.progressPct!)),
                  style: ka.ui(size: 13, color: ka.inkMuted),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final Widget actions;
    if (local != null) {
      actions = Row(
        children: [
          Expanded(
            child: KaButton(
              label: l10n.clubOpenBook,
              icon: context.icons.book,
              expand: true,
              onPressed: () => openReader(context, local),
            ),
          ),
          const SizedBox(width: 8),
          KaIconButton(
            icon: context.icons.more,
            tooltip: l10n.clubChangeMyCopy,
            onPressed: _pickOwn,
          ),
        ],
      );
    } else {
      final (String message, String getLabel) = switch (source) {
        StarterSource() => (l10n.clubGetStarterBody, l10n.clubAddToLibrary),
        CatalogSourceRef() => (l10n.clubGetClassicBody, l10n.clubDownloadFree),
        UnknownSource() => (l10n.clubGetOwnBody, l10n.clubLookInClassics),
      };
      actions = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
          ),
          const SizedBox(height: 12),
          KaButton(
            label: getLabel,
            icon: context.icons.download,
            expand: true,
            style: source is UnknownSource
                ? KaButtonStyle.tonal
                : KaButtonStyle.primary,
            onPressed: _busy ? null : () => _get(source),
          ),
          const SizedBox(height: 6),
          KaButton(
            label: l10n.clubIHaveIt,
            style: KaButtonStyle.plain,
            expand: true,
            onPressed: _pickOwn,
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(KaRadius.lg),
        boxShadow: KaShadows.card(ka),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, const SizedBox(height: 16), actions],
      ),
    );
  }
}

/// Picks a book from the library (newest first, the one you're reading
/// on top). Null when cancelled. An empty library offers Free classics.
Future<Book?> pickLibraryBook(BuildContext context, {required String title}) =>
    showKaSheet<Book>(
      context,
      builder: (_) => _BookPickerSheet(title: title),
    );

class _BookPickerSheet extends ConsumerWidget {
  const _BookPickerSheet({required this.title});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final books = [...(ref.watch(booksProvider).value ?? const <Book>[])]
      ..sort((a, b) {
        final la = a.lastOpenedAt ?? a.importedAt;
        final lb = b.lastOpenedAt ?? b.importedAt;
        return lb.compareTo(la);
      });
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaSheetHeader(
          title: title,
          onClose: () => Navigator.of(context).pop(),
          closeTooltip: l10n.socialClose,
        ),
        if (books.isEmpty)
          KaEmptyState(
            compact: true,
            icon: context.icons.book,
            title: l10n.clubLibraryEmpty,
            message: l10n.clubLibraryEmptyBody,
          )
        else
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              itemCount: books.length,
              itemBuilder: (context, i) {
                final b = books[i];
                return KaPressable(
                  semanticLabel: b.author.isEmpty
                      ? b.title
                      : '${b.title}, ${b.author}',
                  onTap: () => Navigator.of(context).pop(b),
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            height: 54,
                            child: BookCoverArt(book: b, radius: 3),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: ka.ui(
                                    size: 15.5,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                if (b.author.isNotEmpty)
                                  Text(
                                    b.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ka.ui(
                                      size: 13,
                                      color: ka.inkMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
