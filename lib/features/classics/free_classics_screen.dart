import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../data/db/app_database.dart' show Book;
import '../../l10n/app_localizations.dart';
import '../../providers.dart' show booksProvider;
import '../library/cover_generator.dart';
import '../settings/settings_search.dart';
import 'catalog_models.dart';
import 'classics_catalog.dart';
import 'classics_flow.dart';
import 'starter_books.dart';

/// "Free classics": the starter books that ship with the app, then a
/// public-domain catalog to search and download from — Project Gutenberg
/// for English, Vikikaynak for Turkish. Reached from the library's add
/// menu and the empty library.
class FreeClassicsScreen extends ConsumerStatefulWidget {
  const FreeClassicsScreen({super.key, this.initialLanguage});

  /// Defaults to the app language.
  final CatalogLanguage? initialLanguage;

  @override
  ConsumerState<FreeClassicsScreen> createState() => _FreeClassicsScreenState();
}

class _FreeClassicsScreenState extends ConsumerState<FreeClassicsScreen> {
  final _search = SettingsSearchController();
  CatalogLanguage? _language;
  String _query = '';
  Future<List<CatalogBook>>? _results;
  final _busy = <String>{};

  CatalogLanguage get language => _language!;

  @override
  void initState() {
    super.initState();
    _search.text.addListener(_onText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_language == null) {
      _language =
          widget.initialLanguage ??
          CatalogLanguage.forLocale(
            Localizations.maybeLocaleOf(context)?.languageCode,
          );
      _load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Clearing the field goes back to the browse list.
  void _onText() {
    if (_search.query.isEmpty && _query.isNotEmpty) {
      _query = '';
      _load();
    }
  }

  void _load() {
    final catalog = ref.read(classicsCatalogProvider);
    final results = _query.isEmpty
        ? catalog.browse(language)
        : catalog.search(_query, language);
    // The FutureBuilder shows the error; don't report it as unhandled
    // if it lands before the next frame subscribes.
    results.ignore();
    if (_results == null) {
      _results = results; // first load, from didChangeDependencies
    } else {
      setState(() {
        _results = results;
      });
    }
  }

  void _submit(String text) {
    final q = text.trim();
    if (q == _query) return;
    _query = q;
    _load();
  }

  void _setLanguage(CatalogLanguage l) {
    if (l == _language) return;
    Haptics.tick();
    _language = l;
    _load();
  }

  Future<void> _getClassic(CatalogBook b) async {
    if (_busy.contains(b.id)) return;
    _search.dismissKeyboard();
    setState(() => _busy.add(b.id));
    await downloadAndImportClassic(context, ref, b);
    if (mounted) setState(() => _busy.remove(b.id));
  }

  Future<void> _getStarter(StarterBook b) async {
    if (_busy.contains(b.id)) return;
    setState(() => _busy.add(b.id));
    await addStarterBookWithFeedback(context, ref, b);
    if (mounted) setState(() => _busy.remove(b.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final library = ref.watch(booksProvider).value ?? const <Book>[];
    bool inLibrary(String title, String author) => library.any(
      (b) =>
          b.title.toLowerCase() == title.toLowerCase() &&
          (author.isEmpty || b.author.toLowerCase() == author.toLowerCase()),
    );
    final starters = kStarterBooks
        .where((b) => b.languageCode == language.code)
        .toList();

    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        if (n.dragDetails != null) _search.dismissKeyboard();
        return false;
      },
      child: KaPage(
        title: l10n.clsTitle,
        intro: l10n.clsIntro,
        children: [
          const SizedBox(height: 14),
          SettingsSearchField(
            controller: _search,
            hint: l10n.clsSearchHint,
            onSubmitted: _submit,
          ),
          const SizedBox(height: 12),
          Semantics(
            label: l10n.clsLanguage,
            child: KaSegmented<CatalogLanguage>(
              value: language,
              options: [
                (CatalogLanguage.english, l10n.clsLangEnglish),
                (CatalogLanguage.turkish, l10n.clsLangTurkish),
              ],
              onChanged: _setLanguage,
            ),
          ),
          if (starters.isNotEmpty && _query.isEmpty)
            KaGroup(
              header: l10n.clsReady,
              dividerIndent: 76,
              children: [
                for (final s in starters)
                  _BookRow(
                    title: s.title,
                    author: s.author,
                    busy: _busy.contains(s.id),
                    added: inLibrary(s.title, s.author),
                    onTap: () => _getStarter(s),
                  ),
              ],
            ),
          FutureBuilder<List<CatalogBook>>(
            future: _results,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: KaLoader()),
                );
              }
              if (snap.hasError) {
                return _Message(
                  text: catalogErrorText(l10n, snap.error!),
                  actionLabel: l10n.ob4Retry,
                  onAction: _load,
                );
              }
              final books = snap.data ?? const <CatalogBook>[];
              if (books.isEmpty) {
                return _Message(text: l10n.clsNoResults(_query));
              }
              final header = _query.isNotEmpty
                  ? l10n.uxSearchResults
                  : language == CatalogLanguage.turkish
                  ? l10n.clsCollections
                  : l10n.clsPopular;
              return KaGroup(
                header: header,
                dividerIndent: 76,
                children: [
                  for (final b in books)
                    _BookRow(
                      title: b.title,
                      author: b.author,
                      subtitle: b.isCollection
                          ? l10n.clsCollectionLine(b.author)
                          : null,
                      coverUrl: b.coverUrl,
                      busy: _busy.contains(b.id),
                      added: inLibrary(b.title, b.author),
                      onTap: () => _getClassic(b),
                    ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 18, 6, 32),
            child: Text(
              language == CatalogLanguage.turkish
                  ? l10n.clsWikisourceNote
                  : l10n.clsGutenbergNote,
              style: ka.marginNoteSmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// One book: cover, title, author and an Add button (or a check once it's
/// in the library). The whole row adds, too.
class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.title,
    required this.author,
    required this.busy,
    required this.added,
    required this.onTap,
    this.subtitle,
    this.coverUrl,
  });

  final String title;
  final String author;
  final String? subtitle;
  final Uri? coverUrl;
  final bool busy;
  final bool added;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final Widget trailing = busy
        ? const SizedBox(width: 22, height: 22, child: KaLoader())
        : _Status(label: added ? l10n.clsInLibrary : l10n.clsAdd, done: added);
    return Semantics(
      button: !added,
      label: added ? null : l10n.clsAddBook(title),
      child: KaPressable(
        onTap: busy || added ? null : onTap,
        pressedScale: 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  width: 44,
                  height: 66,
                  child: KaBookObject(
                    radius: 2,
                    pages: false,
                    cover: _Cover(title: title, author: author, url: coverUrl),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: ka.serif(size: 16.5).copyWith(height: 1.3),
                    ),
                    if ((subtitle ?? author).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle ?? author,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ka.marginNoteSmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// The catalog's cover, or a generated one while it loads or when there
/// is none.
class _Cover extends StatelessWidget {
  const _Cover({required this.title, required this.author, this.url});

  final String title;
  final String author;
  final Uri? url;

  @override
  Widget build(BuildContext context) {
    final generated = GeneratedCover(title: title, author: author);
    final u = url;
    if (u == null) return generated;
    return Image.network(
      u.toString(),
      fit: BoxFit.cover,
      headers: const {'User-Agent': ClassicsCatalog.userAgent},
      frameBuilder: (context, child, frame, sync) =>
          frame == null && !sync ? generated : child,
      errorBuilder: (_, _, _) => generated,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: KaSpace.xxl),
      child: KaEmptyState(
        compact: true,
        title: text,
        action: actionLabel != null && onAction != null
            ? KaButton(
                label: actionLabel!,
                style: KaButtonStyle.tonal,
                onPressed: onAction,
              )
            : null,
      ),
    );
  }
}

/// A row's state, as a word in small capitals: "Add" led by a hollow dot
/// (it's a quiet action), "In your library" by a filled one.
class _Status extends StatelessWidget {
  const _Status({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KaPivotDot(
            size: KaRules.dot - 1,
            hollow: !done,
            color: done ? ka.inkMuted : ka.accent,
          ),
          const SizedBox(width: KaSpace.xs + 2),
          Text(
            label,
            style: ka.smallCaps(size: 12.5, color: done ? ka.inkMuted : ka.ink),
          ),
        ],
      ),
    );
  }
}
