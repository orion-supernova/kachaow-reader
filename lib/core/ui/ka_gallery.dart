import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/ka_theme.dart';
import '../widgets/ka_loader.dart';
import '../widgets/ka_page.dart';
import 'ka_ui.dart';

/// The component catalogue: every shared piece of the Ink & Light system
/// on one page, in the current theme. Debug builds reach it from
/// Settings → About; the screenshot harness renders it in both themes
/// (docs/ui-review/*_gallery_*.png). Sample strings are not localized:
/// this page never ships to readers.
///
/// When you add or change a shared component, add it here too. The page
/// is the visual index of docs/design-direction.md.
class KaGallery extends StatefulWidget {
  const KaGallery({super.key});

  @override
  State<KaGallery> createState() => _KaGalleryState();
}

class _KaGalleryState extends State<KaGallery> {
  final _search = TextEditingController(text: 'whale');
  final _emptySearch = TextEditingController();
  final _field = TextEditingController(text: 'ishmael');
  var _segment = 1;
  var _switch = true;
  var _words = 'Sepia';
  var _frame = 0;

  @override
  void dispose() {
    _search.dispose();
    _emptySearch.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final w = MediaQuery.sizeOf(context).width;
    Widget section(String name, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: KaGrid.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSmallCaps(name, dot: true),
          const SizedBox(height: KaSpace.s),
          const KaRule.section(),
          const SizedBox(height: KaSpace.l),
          ...children,
        ],
      ),
    );
    Widget gap([double h = KaSpace.l]) => SizedBox(height: h);

    return Scaffold(
      backgroundColor: ka.canvas,
      body: Stack(
        children: [
          const Positioned.fill(child: KaPaper()),
          ListView(
            padding: EdgeInsets.fromLTRB(
              KaGrid.inner(w),
              MediaQuery.paddingOf(context).top + KaSpace.l,
              KaGrid.outer(w),
              KaSpace.huge,
            ),
            children: [
              const KaLargeTitle(title: 'Components', rule: true),
              section('Rules & the pivot dot', [
                const KaRule.hairline(),
                gap(),
                const KaRule(),
                gap(),
                const KaRule.double(),
                gap(),
                const KaRule.dotted(),
                gap(),
                const Row(
                  children: [
                    KaPivotDot(),
                    SizedBox(width: KaSpace.l),
                    KaPivotDot(hollow: true),
                    SizedBox(width: KaSpace.l),
                    KaDotPulse(),
                  ],
                ),
                gap(),
                const KaDotProgress(value: 0.42),
                gap(),
                const KaLoader(),
              ]),
              section('Type', [
                Text('Display numerals', style: ka.smallCaps()),
                Text('1,284', style: ka.displayNumeral(44)),
                gap(),
                const KaSmallCaps('Small capitals', dot: true),
                gap(KaSpace.s),
                const KaMarginNote('A note in the margin'),
                gap(),
                KaDropCap(
                  text:
                      'Call me Ishmael. Some years ago, never mind how long '
                      'precisely, having little or no money in my purse, I '
                      'thought I would sail about a little and see the '
                      'watery part of the world.',
                  style: ka.serif(size: 16),
                ),
              ]),
              section('Marks', [
                Wrap(
                  spacing: KaSpace.xl,
                  runSpacing: KaSpace.l,
                  children: [
                    for (final k in KaMarkKind.values) ...[
                      KaMark(k, size: 30),
                      if (k == KaMarkKind.seal || k == KaMarkKind.ultraSeal)
                        KaMark(k, size: 30, filled: true),
                    ],
                  ],
                ),
                gap(),
                Wrap(
                  spacing: KaSpace.l,
                  children: [
                    KaIconBadge(icon: context.icons.book, color: ka.accent),
                    KaIconBadge(mark: KaMarkKind.ask, color: ka.accent),
                    KaIconBadge(mark: KaMarkKind.seal, color: ka.accent),
                  ],
                ),
              ]),
              section('Buttons', [
                Wrap(
                  spacing: KaSpace.m,
                  runSpacing: KaSpace.m,
                  children: [
                    KaButton(label: 'Continue', onPressed: () {}),
                    KaButton(
                      label: 'Ink',
                      style: KaButtonStyle.ink,
                      onPressed: () {},
                    ),
                    KaButton(
                      label: 'Tonal',
                      style: KaButtonStyle.tonal,
                      onPressed: () {},
                    ),
                    KaButton(
                      label: 'Plain',
                      style: KaButtonStyle.plain,
                      onPressed: () {},
                    ),
                    KaButton(
                      label: 'Ask',
                      glyph: const KaMark.ask(size: 17),
                      style: KaButtonStyle.tonal,
                      onPressed: () {},
                    ),
                  ],
                ),
                gap(),
                Row(
                  children: [
                    KaIconButton(
                      icon: context.icons.share,
                      tooltip: 'Share',
                      onPressed: () {},
                    ),
                    KaIconButton(
                      icon: context.icons.share,
                      tooltip: 'Share',
                      filled: true,
                      onPressed: () {},
                    ),
                    KaIconButton(
                      icon: context.icons.bookmark,
                      tooltip: 'Bookmark',
                      selected: true,
                      onPressed: () {},
                    ),
                    const KaCloseButton(tooltip: 'Close'),
                    const KaCloseButton(tooltip: 'Close', word: 'Close'),
                  ],
                ),
              ]),
              section('Controls', [
                KaSegmented<int>(
                  value: _segment,
                  options: const [(0, 'Pages'), (1, 'Scroll'), (2, 'Flow')],
                  onChanged: (v) => setState(() => _segment = v),
                ),
                gap(),
                Row(
                  children: [
                    Expanded(child: Text('A toggle', style: ka.serif())),
                    KaSwitch(
                      value: _switch,
                      onChanged: (v) => setState(() => _switch = v),
                    ),
                  ],
                ),
                gap(),
                KaChoiceWords<String>(
                  value: _words,
                  options: const [
                    ('Paper', 'Paper'),
                    ('Sepia', 'Sepia'),
                    ('Mint', 'Mint'),
                    ('Night', 'Night'),
                  ],
                  onChanged: (v) => setState(() => _words = v),
                ),
                gap(),
                Row(
                  children: [
                    for (final (i, name) in ['Literata', 'Atkinson'].indexed)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: i == 0 ? KaSpace.m : 0,
                          ),
                          child: KaChoiceFrame(
                            selected: _frame == i,
                            semanticLabel: name,
                            label: name,
                            onTap: () => setState(() => _frame = i),
                            child: SizedBox(
                              height: 56,
                              child: Center(
                                child: Text('Aa', style: ka.serif(size: 24)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                gap(),
                TextField(
                  controller: _field,
                  style: kaFieldText(ka),
                  decoration: kaFieldDecoration(ka, prefixText: '@'),
                ),
                gap(),
                const Wrap(
                  spacing: KaSpace.m,
                  children: [
                    KaTag(label: 'New'),
                    KaTag(label: 'Finished', tone: KaTagTone.neutral),
                  ],
                ),
              ]),
              section('Search', [
                KaSearchField(controller: _emptySearch, hint: 'Search'),
                gap(),
                KaSearchField(
                  controller: _search,
                  hint: 'Search',
                  clearLabel: 'Clear',
                ),
                gap(),
                const KaIndexRow(
                  title: 'Moby-Dick',
                  subtitle: 'Herman Melville',
                  folio: '42%',
                ),
                const KaRule.hairline(),
                const KaIndexRow(
                  title: 'Middlemarch',
                  subtitle: 'George Eliot',
                  folio: 'New',
                ),
              ]),
              section('Panels & figures', [
                KaRuledPanel(
                  eyebrow: 'Today',
                  child: Text(
                    'Twenty-two minutes, and a chapter finished.',
                    style: ka.serif(size: 16),
                  ),
                ),
                gap(),
                const KaFigureRow(
                  figures: [
                    KaFigure(value: '14', label: 'Day streak'),
                    KaFigure(value: '3', label: 'Books'),
                    KaFigure(value: '412', label: 'WPM'),
                  ],
                ),
                gap(),
                Wrap(
                  spacing: KaSpace.l,
                  runSpacing: KaSpace.m,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const KaMonogram(text: 'IS', seed: 'ishmael'),
                    const KaMonogram(text: 'QQ', seed: 'queequeg'),
                    const KaMonogram(
                      text: 'SB',
                      seed: 'starbuck',
                      highlight: true,
                    ),
                    KaSlip(
                      child: Text(
                        'Moved to Finished.',
                        style: ka.serif(size: 15, style: FontStyle.italic),
                      ),
                    ),
                  ],
                ),
              ]),
              section('Menus & bands', [
                const KaPopover(
                  child: KaMenu<int>(
                    items: [
                      KaMenuItem(value: 0, label: 'Open', selected: true),
                      KaMenuItem(value: 1, label: 'Add to collection'),
                      KaMenuItem(value: 2, label: 'Remove', destructive: true),
                    ],
                  ),
                ),
                gap(),
                KaBand(
                  edge: KaBandEdge.top,
                  padding: const EdgeInsets.symmetric(vertical: KaSpace.xs),
                  child: Row(
                    children: [
                      KaIconButton(
                        icon: context.icons.contents,
                        tooltip: 'Contents',
                        onPressed: () {},
                      ),
                      const Spacer(),
                      KaIconButton(
                        icon: context.icons.bookmark,
                        tooltip: 'Bookmark',
                        selected: true,
                        onPressed: () {},
                      ),
                      KaIconButton(
                        icon: context.icons.more,
                        tooltip: 'More',
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ]),
              section('Lists', [
                KaGroup(
                  header: 'Reading',
                  footer: 'Groups take a small-caps header and hairlines.',
                  children: [
                    KaListRow(title: 'Font', value: 'Literata', onTap: () {}),
                    KaListRow(
                      title: 'Line guide',
                      subtitle: 'Dims the lines around the one you read',
                      trailing: KaSwitch(value: true, onChanged: (_) {}),
                    ),
                  ],
                ),
                gap(),
                KaSectionHeader(
                  title: 'Jump back in',
                  detail: '3 books',
                  actionLabel: 'See all',
                  onAction: () {},
                ),
              ]),
              section('States', [
                KaEmptyState(
                  compact: true,
                  icon: context.icons.book,
                  title: 'Nothing here yet',
                  message: 'Books you add to this collection show up here.',
                ),
              ]),
              section('Books', [
                SizedBox(
                  height: 190,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final (i, c) in [
                              ka.accent,
                              ka.ink,
                              ka.inkMuted,
                            ].indexed) ...[
                              if (i > 0) const SizedBox(width: KaSpace.xl),
                              SizedBox(
                                width: 100,
                                height: 150,
                                child: KaBookObject(
                                  tilt: i == 1 ? 0.16 : 0,
                                  cover: ColoredBox(color: c),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const KaShelfPlank(),
                    ],
                  ),
                ),
              ]),
              section('Sheet', [
                SizedBox(
                  height: 330,
                  child: KaSheet(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KaSheetHeader(
                          title: 'Contents',
                          eyebrow: 'Moby-Dick',
                          onClose: () {},
                          closeTooltip: 'Close',
                        ),
                        const KaIndexRow(
                          title: 'Loomings',
                          folio: '1',
                          current: false,
                          dense: true,
                        ),
                        const KaIndexRow(
                          title: 'The Carpet-Bag',
                          folio: '9',
                          current: true,
                          currentLabel: "You're here",
                          dense: true,
                        ),
                        const KaIndexRow(
                          title: 'The Spouter-Inn',
                          folio: '14',
                          current: false,
                          depth: 1,
                          dense: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ]),
            ],
          ),
        ],
      ),
    );
  }
}
