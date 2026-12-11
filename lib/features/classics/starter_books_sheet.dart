import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../l10n/app_localizations.dart';
import '../library/cover_generator.dart';
import 'classics_flow.dart';
import 'free_classics_screen.dart';
import 'starter_books.dart';

/// "Try a free sample book" from the empty library: the bundled starter
/// books (app language first) and a way into Free classics. Nothing is
/// added until the reader picks a book.
Future<void> showStarterBooksSheet(BuildContext context) =>
    showKaSheet<void>(context, builder: (_) => const _StarterBooksSheet());

/// Opens Free classics.
Future<void> openFreeClassics(BuildContext context) => Navigator.of(
  context,
).push(KaPageRoute<void>(builder: (_) => const FreeClassicsScreen()));

class _StarterBooksSheet extends ConsumerStatefulWidget {
  const _StarterBooksSheet();

  @override
  ConsumerState<_StarterBooksSheet> createState() => _StarterBooksSheetState();
}

class _StarterBooksSheetState extends ConsumerState<_StarterBooksSheet> {
  String? _busy;

  Future<void> _add(StarterBook b) async {
    if (_busy != null) return;
    setState(() => _busy = b.id);
    final navigator = Navigator.of(context);
    final id = await addStarterBookWithFeedback(context, ref, b);
    if (!mounted) return;
    setState(() => _busy = null);
    if (id != null) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.clsSheetTitle,
              onClose: () => Navigator.of(context).pop(),
              closeTooltip: l10n.ob4Close,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xxl,
                KaSpace.s,
                KaSpace.xxl,
                KaSpace.xs,
              ),
              child: Text(
                l10n.clsSheetBody,
                style: ka.serif(size: 15.5, color: ka.inkMuted),
              ),
            ),
            KaGroup(
              margin: const EdgeInsets.fromLTRB(
                KaSpace.xxl,
                KaSpace.l,
                KaSpace.xxl,
                0,
              ),
              dividerIndent: 56,
              children: [
                for (final b in starterBooksFor(lang))
                  KaListRow(
                    leading: ExcludeSemantics(
                      child: SizedBox(
                        width: 40,
                        height: 60,
                        child: KaBookObject(
                          radius: 2,
                          pages: false,
                          cover: GeneratedCover(
                            title: b.title,
                            author: b.author,
                          ),
                        ),
                      ),
                    ),
                    title: b.title,
                    subtitle:
                        '${b.author} · ${b.languageCode == 'tr' ? l10n.clsLangTurkish : l10n.clsLangEnglish}',
                    trailing: _busy == b.id
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: KaLoader(),
                          )
                        : const KaPivotDot(size: KaRules.dot, hollow: true),
                    onTap: () => _add(b),
                  ),
              ],
            ),
            KaGroup(
              margin: const EdgeInsets.fromLTRB(
                KaSpace.xxl,
                KaSpace.l,
                KaSpace.xxl,
                0,
              ),
              children: [
                KaListRow(
                  leading: Icon(
                    context.icons.globe,
                    size: 20,
                    color: ka.inkMuted,
                  ),
                  title: l10n.clsBrowse,
                  subtitle: l10n.clsBrowseLine,
                  onTap: () {
                    final navigator = Navigator.of(context);
                    navigator.pop();
                    navigator.push(
                      KaPageRoute<void>(
                        builder: (_) => const FreeClassicsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
