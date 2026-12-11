import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/haptics.dart';
import '../../core/pro/typography_tiers.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/page_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../pro/pro_actions.dart';
import '../pro/pro_badge.dart';
import '../settings/settings_widgets.dart';
import 'book_paragraph.dart' show hyphenMarginFor;
import 'book_typography.dart';
import 'hyphenation/book_hyphenator.dart';
import 'reader_sheet_kit.dart';
import 'typography_presets.dart';

/// The typography and page-theme controls, shared by the reader's Themes &
/// Settings sheet and Settings › Pages so both speak one language: page
/// swatches drawn as little pages, font tiles set in their own font, one-tap
/// presets, a live sample paragraph and the finer knobs.

/// Applies a settings change. [burst] marks one step of a slider drag (the
/// Settings screen folds a drag into one undo step).
typedef TypographyUpdate =
    void Function(AppSettings Function(AppSettings) change, {bool burst});

String pageThemeLabel(AppLocalizations l10n, PageThemeId id) => switch (id) {
  PageThemeId.auto => l10n.ty3ThemeAuto,
  PageThemeId.paper => l10n.ty3ThemePaper,
  PageThemeId.ivory => l10n.ty3ThemeIvory,
  PageThemeId.sepia => l10n.ty3ThemeSepia,
  PageThemeId.calm => l10n.ty3ThemeCalm,
  PageThemeId.gray => l10n.ty3ThemeGray,
  PageThemeId.night => l10n.ty3ThemeNight,
  PageThemeId.black => l10n.ty3ThemeBlack,
};

String typographyPresetLabel(AppLocalizations l10n, TypographyPreset p) =>
    switch (p) {
      TypographyPreset.classic => l10n.ty3PresetClassic,
      TypographyPreset.comfort => l10n.ty3PresetComfort,
      TypographyPreset.compact => l10n.ty3PresetCompact,
      TypographyPreset.largePrint => l10n.ty3PresetLargePrint,
      TypographyPreset.dyslexia => l10n.ty3PresetDyslexia,
    };

/// Reading fonts in picker order: the serifs, then the sans and the
/// accessibility faces.
const List<ReadingFont> kReadingFontOrder = [
  ReadingFont.serif,
  ReadingFont.sourceSerif,
  ReadingFont.ebGaramond,
  ReadingFont.lora,
  ReadingFont.crimsonPro,
  ReadingFont.ibmPlexSerif,
  ReadingFont.sans,
  ReadingFont.sourceSans,
  ReadingFont.atkinson,
  ReadingFont.openDyslexic,
];

/// The reader's tokens under [s]'s page theme, for previews drawn outside
/// the reader (Settings) or that must follow a choice live (the sheet).
KaTheme previewKaTheme(AppSettings s) =>
    pageKaTheme(KaTheme.forId(s.themeId), s.pageTheme);

// ---- Page themes ---------------------------------------------------------

/// Every page theme as a little page in its own paper and ink, four to a
/// row so all eight are in view at once. The Pro themes carry the Pro
/// badge; for a free user, tapping one opens the paywall instead of
/// applying it (the swatch itself is the preview).
class PageThemePicker extends ConsumerWidget {
  const PageThemePicker({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final AppSettings settings;
  final ValueChanged<PageThemeId> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final identity = KaTheme.forId(settings.themeId);
    const perRow = 4;
    final ids = PageThemeId.values;
    final rows = <Widget>[];
    for (var i = 0; i < ids.length; i += perRow) {
      final row = ids.sublist(i, (i + perRow).clamp(0, ids.length));
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < perRow; j++) ...[
              if (j > 0) const SizedBox(width: 8),
              Expanded(
                child: j < row.length
                    ? PageThemeSwatch(
                        key: ValueKey('page-theme-${row[j].name}'),
                        id: row[j],
                        identity: identity,
                        label: pageThemeLabel(l10n, row[j]),
                        selected: settings.pageTheme == row[j],
                        pro: pageThemeIsPro(row[j]),
                        onTap: () => applyTypographyChoice(
                          context,
                          ref,
                          proChoice: pageThemeIsPro(row[j]),
                          apply: () => onChanged(row[j]),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

/// One page theme, previewed as a page: "Aa" and a few lines of text in the
/// theme's ink on its paper. Auto shows the identity's own page with a
/// small "A" badge.
class PageThemeSwatch extends StatelessWidget {
  const PageThemeSwatch({
    super.key,
    required this.id,
    required this.identity,
    required this.label,
    required this.selected,
    required this.onTap,
    this.pro = false,
  });

  final PageThemeId id;
  final KaTheme identity;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// A Pro theme: shows the Pro badge.
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final (paper, ink) = pageThemeSwatch(identity, id);
    final pageDark = paper.computeLuminance() < 0.25;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return KaPressable(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      haptic: false,
      selected: selected,
      semanticLabel: pro ? '$label, ${l10n.proBadgeLocked}' : label,
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          Stack(
            children: [
              AnimatedContainer(
                duration: Duration(milliseconds: reduce ? 0 : 200),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected ? ka.accent : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: 1.18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: paper,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: pageDark
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.black.withValues(alpha: 0.1),
                        width: 0.6,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: ka.brightness == Brightness.dark
                                ? 0.32
                                : 0.08,
                          ),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                    // A miniature page: its "Aa" is a picture, sized to the
                    // swatch (never the system text size), so it fits the
                    // narrowest phone's grid.
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Aa',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    fontFamily: kSerifFamily,
                                    fontSize: ((box.maxHeight - 15) / 1.15)
                                        .clamp(8.0, 19.0),
                                    color: ink,
                                    height: 1.15,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              if (id == PageThemeId.auto)
                                _AutoBadge(ink: ink, paper: paper),
                            ],
                          ),
                          const Spacer(),
                          for (final w in const [1.0, 0.82, 0.58]) ...[
                            FractionallySizedBox(
                              widthFactor: w,
                              child: Container(
                                height: 2.2,
                                decoration: BoxDecoration(
                                  color: ink.withValues(alpha: 0.26),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                            if (w != 0.58) const SizedBox(height: 3.2),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (pro)
                const Positioned(
                  top: 6,
                  right: 6,
                  child: ProBadge(compact: true),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka.ui(
              size: 12,
              weight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? ka.ink : ka.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// A tiny circled "A" on the Auto swatch: this page follows the app.
class _AutoBadge extends StatelessWidget {
  const _AutoBadge({required this.ink, required this.paper});

  final Color ink;
  final Color paper;

  @override
  Widget build(BuildContext context) => Container(
    width: 15,
    height: 15,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: ink.withValues(alpha: 0.85),
    ),
    child: Text(
      'A',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: kUiFamily,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        color: paper,
        height: 1,
      ),
    ),
  );
}

// ---- Fonts ---------------------------------------------------------------

/// Every reading font as a tile set in itself — "Aa" and its name — in one
/// horizontally scrolling row that opens on the current choice. The Pro
/// fonts carry the Pro badge; for a free user, tapping one opens the
/// paywall instead of applying it (the tile, set in the font, is the
/// preview).
class ReadingFontPicker extends ConsumerStatefulWidget {
  const ReadingFontPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ReadingFont value;
  final ValueChanged<ReadingFont> onChanged;

  static const double tileWidth = 92;
  static const double gap = 8;

  @override
  ConsumerState<ReadingFontPicker> createState() => _ReadingFontPickerState();
}

class _ReadingFontPickerState extends ConsumerState<ReadingFontPicker> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final i = kReadingFontOrder.indexOf(widget.value);
    // Open with the chosen font in view (a tile and a bit in from the edge).
    final offset = i <= 1
        ? 0.0
        : (i - 1) * (ReadingFontPicker.tileWidth + ReadingFontPicker.gap) -
              ReadingFontPicker.tileWidth * 0.4;
    _scroll = ScrollController(initialScrollOffset: offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      height: 88,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: kReadingFontOrder.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: ReadingFontPicker.gap),
        itemBuilder: (context, i) {
          final f = kReadingFontOrder[i];
          return SizedBox(
            width: ReadingFontPicker.tileWidth,
            child: ReadingFontTile(
              key: ValueKey('reading-font-${f.name}'),
              font: f,
              pro: readingFontIsPro(f),
              caption: f == ReadingFont.openDyslexic
                  ? l10n.ty3FontDyslexia
                  : f == ReadingFont.atkinson
                  ? l10n.ty3FontLegible
                  : readingFontIsSans(f)
                  ? l10n.sans
                  : l10n.serif,
              selected: widget.value == f,
              onTap: () => applyTypographyChoice(
                context,
                ref,
                proChoice: readingFontIsPro(f),
                apply: () => widget.onChanged(f),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A font choice, previewed in itself.
class ReadingFontTile extends StatelessWidget {
  const ReadingFontTile({
    super.key,
    required this.font,
    required this.caption,
    required this.selected,
    required this.onTap,
    this.pro = false,
  });

  final ReadingFont font;

  /// Serif / Sans / Dyslexia — for screen readers.
  final String caption;
  final bool selected;
  final VoidCallback onTap;

  /// A Pro font: shows the Pro badge.
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final name = readingFontName(font);
    return _ChoiceTile(
      selected: selected,
      semanticLabel: pro
          ? '$name, $caption, ${l10n.proBadgeLocked}'
          : '$name, $caption',
      onTap: onTap,
      badge: pro ? const ProBadge(compact: true) : null,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Large system text shrinks the preview to the tile instead of
          // spilling out of it.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Aa',
                style: readingTextStyle(
                  font,
                  size: font == ReadingFont.openDyslexic ? 22 : 27,
                  color: ka.ink,
                  height: 1.1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            // Long family names shrink to fit rather than clip.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                maxLines: 1,
                style: readingTextStyle(
                  font,
                  size: font == ReadingFont.openDyslexic ? 10 : 12,
                  color: selected ? ka.ink : ka.inkMuted,
                  weight: selected ? FontWeight.w600 : FontWeight.w400,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The selectable tile the font and preset pickers share: a soft card that
/// lifts and takes an accent ring when chosen.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
    this.badge,
  });

  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  /// Pinned to the top-right corner (the Pro badge).
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final badge = this.badge;
    final content = badge == null
        ? child
        : Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              Positioned(top: 6, right: 6, child: badge),
            ],
          );
    return KaPressable(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      haptic: false,
      selected: selected,
      semanticLabel: semanticLabel,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(KaTheme.radiusCard),
      child: AnimatedContainer(
        duration: Duration(milliseconds: reduce ? 0 : 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? (dark ? Colors.white.withValues(alpha: 0.1) : ka.surfaceRaised)
              : readerCardColor(ka),
          borderRadius: BorderRadius.circular(KaTheme.radiusCard),
          border: Border.all(
            color: selected ? ka.accent : Colors.transparent,
            width: 1.6,
          ),
          boxShadow: selected && !dark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: ExcludeSemantics(child: content),
      ),
    );
  }
}

// ---- Presets -------------------------------------------------------------

/// One-tap typography presets, each previewed by its own "Aa" at its own
/// relative size, and "Default" to go back. The matching one is marked.
class TypographyPresetRow extends ConsumerWidget {
  const TypographyPresetRow({
    super.key,
    required this.settings,
    required this.onApply,
  });

  final AppSettings settings;
  final ValueChanged<AppSettings Function(AppSettings)> onApply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final active = activeTypographyPreset(settings);
    final isDefault = TypographyValues.defaults.matches(settings);
    // A preset set in a Pro font is Pro too.
    final items = <(String, TypographyValues, bool, VoidCallback)>[
      for (final p in TypographyPreset.values)
        (
          typographyPresetLabel(l10n, p),
          presetValues(p),
          active == p,
          () => applyTypographyChoice(
            context,
            ref,
            proChoice: readingFontIsPro(presetValues(p).font),
            apply: () => onApply((s) => applyTypographyPreset(s, p)),
          ),
        ),
      (
        l10n.ty3PresetDefault,
        TypographyValues.defaults,
        isDefault,
        () => onApply(resetTypography),
      ),
    ];
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (label, v, selected, onTap) = items[i];
          return _PresetTile(
            label: label,
            values: v,
            selected: selected,
            onTap: onTap,
          );
        },
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.label,
    required this.values,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final TypographyValues values;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    // "Aa" scaled with the preset's size, so Large print looks large.
    final glyph = (values.size * 1.05).clamp(17.0, 28.0);
    return _ChoiceTile(
      selected: selected,
      semanticLabel: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 38,
              child: Text(
                'Aa',
                textAlign: TextAlign.center,
                style: readingTextStyle(
                  values.font,
                  size: values.font == ReadingFont.openDyslexic
                      ? glyph * 0.8
                      : glyph,
                  color: ka.ink,
                  weight: bookBodyWeight(values.weight),
                  height: 1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: ka.ui(
                        size: 13.5,
                        weight: selected ? FontWeight.w700 : FontWeight.w600,
                        color: ka.ink,
                      ),
                    ),
                    if (readingFontIsPro(values.font)) ...[
                      const SizedBox(width: 6),
                      const ProBadge(compact: true),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${readingFontName(values.font)} · ${values.size.round()}',
                  style: ka
                      .ui(size: 11.5, color: ka.inkMuted)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Live sample ---------------------------------------------------------

/// A slice of a book page — a heading and two paragraphs — set with exactly
/// the reader's type (font, size, weight, spacing, indent, alignment,
/// margins) in the page theme's paper and ink. It updates as the controls
/// move.
///
/// [overlay] draws over the text (Settings › Pages adds the Line Guide band
/// there); it receives the top of the first body line and one line's
/// height.
class TypographySample extends StatelessWidget {
  const TypographySample({
    super.key,
    required this.settings,
    this.maxHeight = 220,
    this.height,
    this.overlay,
  });

  final AppSettings settings;
  final double maxHeight;

  /// An exact height (the sheet pins the sample at a fixed size); null
  /// sizes to the text, up to [maxHeight].
  final double? height;
  final Widget Function(double firstLineTop, double lineExtent)? overlay;

  static const double _top = 16;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final s = settings;
    final page = previewKaTheme(s);
    // The sample shows the exact size; system text scaling is applied to
    // the real page by the reader itself.
    const scaler = TextScaler.noScaling;
    final body = bookBodyStyle(s, color: page.readerInk);
    final heading = bookHeadingStyle(s, color: page.readerInk, level: 3);
    final em = bookFontSizeOf(s);
    final indent = em * bookIndentEm(s.bookIndent);
    final gap = em * s.bookParagraphSpacing;
    final align = bookTextAlign(s);
    final lineExtent = bookLineExtent(s, scaler);
    final headingBox = (heading.fontSize ?? em) * (heading.height ?? 1.25);
    final firstLineTop = _top + headingBox + em * 0.7;
    final dark = page.brightness == Brightness.dark;
    // Hyphenated in the language the sample is written in (the app's).
    final hyphenator = bookHyphenates(s)
        ? BookHyphenator.forLanguage(
            Localizations.localeOf(context).languageCode,
          )
        : null;

    // The sample clips at its text edge, so a line-end hyphen (which the
    // engine draws past the measure) gets its full width reserved here.
    final hyphenRoom = hyphenator == null
        ? 0.0
        : hyphenMarginFor(body, scaler) * 2;

    Widget paragraph(String text, {required bool indented}) => Padding(
      padding: EdgeInsets.only(right: hyphenRoom),
      child: Text.rich(
        TextSpan(
          style: body,
          children: [
            if (indented && indent > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: SizedBox(width: indent, height: 0),
              ),
            TextSpan(text: hyphenator?.hyphenateText(text) ?? text),
          ],
        ),
        textAlign: align,
        textScaler: scaler,
      ),
    );

    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
        ),
        curve: Curves.easeOutCubic,
        height: height,
        constraints: height == null
            ? BoxConstraints(maxHeight: maxHeight)
            : null,
        decoration: BoxDecoration(
          color: page.readerCanvas,
          borderRadius: BorderRadius.circular(KaTheme.radiusGroup + 2),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.07),
            width: 0.6,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.22 : 0.06),
              blurRadius: 14,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(s.bookMargin, _top, s.bookMargin, 0),
              child: ClipRect(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.ty3SampleTitle,
                        style: heading,
                        textScaler: scaler,
                      ),
                      SizedBox(height: em * 0.7),
                      paragraph(l10n.ty3SampleText1, indented: false),
                      SizedBox(height: gap),
                      paragraph(l10n.ty3SampleText2, indented: true),
                      const SizedBox(height: _top),
                    ],
                  ),
                ),
              ),
            ),
            ?overlay?.call(firstLineTop, lineExtent),
            // A soft fade where the sample runs off the card.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 40,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        page.readerCanvas.withValues(alpha: 0),
                        page.readerCanvas,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- The finer knobs -------------------------------------------------------

/// A slider among the finer typography controls.
class TypographySliderSpec {
  const TypographySliderSpec({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.apply,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;

  /// Writes a (snapped) slider value into the settings.
  final AppSettings Function(AppSettings, double) apply;
}

double _snap(double v, double step) => (v / step).round() * step;

/// The spacing sliders, in the order both surfaces show them.
List<TypographySliderSpec> typographySliders(
  BuildContext context,
  AppSettings s,
) {
  final l10n = AppLocalizations.of(context)!;
  final locale = Localizations.localeOf(context).toString();
  String dec(double v, String pattern) =>
      NumberFormat(pattern, locale).format(v);
  String pct(double v) {
    if (v.abs() < 1e-6) return l10n.ty3Normal;
    final n = (v * 100).round();
    return n > 0 ? '+$n%' : '−${n.abs()}%';
  }

  return [
    TypographySliderSpec(
      label: l10n.readerLineSpacing,
      value: s.bookLineHeight,
      min: 1.1,
      max: 2.2,
      divisions: 22,
      valueLabel: '${dec(s.bookLineHeight, '0.0#')}×',
      apply: (x, v) => x.copyWith(bookLineHeight: _snap(v, 0.05)),
    ),
    TypographySliderSpec(
      label: l10n.ty3ParagraphSpacing,
      value: s.bookParagraphSpacing,
      min: 0,
      max: kMaxParagraphSpacing,
      divisions: 20,
      valueLabel: s.bookParagraphSpacing < 1e-6
          ? l10n.ty3None
          : '${dec(s.bookParagraphSpacing, '0.0')} em',
      apply: (x, v) => x.copyWith(bookParagraphSpacing: _snap(v, 0.1)),
    ),
    TypographySliderSpec(
      label: l10n.ty3LetterSpacing,
      value: s.bookLetterSpacing,
      min: kMinLetterSpacing,
      max: kMaxLetterSpacing,
      divisions: 15,
      valueLabel: pct(s.bookLetterSpacing),
      apply: (x, v) => x.copyWith(bookLetterSpacing: _snap(v, 0.01)),
    ),
    TypographySliderSpec(
      label: l10n.ty3WordSpacing,
      value: s.bookWordSpacing,
      min: kMinWordSpacing,
      max: kMaxWordSpacing,
      divisions: 12,
      valueLabel: pct(s.bookWordSpacing),
      apply: (x, v) => x.copyWith(bookWordSpacing: _snap(v, 0.05)),
    ),
    TypographySliderSpec(
      label: l10n.readerMargins,
      value: s.bookMargin,
      min: 8,
      max: 64,
      divisions: 14,
      valueLabel: '${s.bookMargin.round()} ${l10n.uiUnitPt}',
      apply: (x, v) => x.copyWith(bookMargin: _snap(v, 4)),
    ),
  ];
}

List<(BookIndent, String)> _indentOptions(AppLocalizations l10n) => [
  (BookIndent.none, l10n.ty3IndentNone),
  (BookIndent.small, l10n.ty3IndentSmall),
  (BookIndent.book, l10n.ty3IndentBook),
];

List<(BookWeight, String)> _weightOptions(AppLocalizations l10n) => [
  (BookWeight.light, l10n.ty3WeightLight),
  (BookWeight.regular, l10n.ty3WeightRegular),
  (BookWeight.bold, l10n.ty3WeightBold),
];

/// The finer controls as compact sheet rows (inside a [ReaderCard]).
List<Widget> typographySheetRows(
  BuildContext context,
  AppSettings s,
  TypographyUpdate update,
) {
  final l10n = AppLocalizations.of(context)!;
  return [
    for (final spec in typographySliders(context, s))
      ReaderSliderRow(
        label: spec.label,
        value: spec.value,
        min: spec.min,
        max: spec.max,
        divisions: spec.divisions,
        valueLabel: spec.valueLabel,
        onChanged: (v) => update((x) => spec.apply(x, v), burst: true),
      ),
    const SizedBox(height: 6),
    const ReaderCardDivider(),
    _SheetSegmentRow<BookIndent>(
      label: l10n.ty3Indent,
      description: l10n.ty3IndentDesc,
      value: s.bookIndent,
      options: _indentOptions(l10n),
      onChanged: (v) => update((x) => x.copyWith(bookIndent: v)),
    ),
    _SheetSegmentRow<BookWeight>(
      label: l10n.ty3Weight,
      value: s.bookWeight,
      options: _weightOptions(l10n),
      onChanged: (v) => update((x) => x.copyWith(bookWeight: v)),
    ),
    const SizedBox(height: 6),
    const ReaderCardDivider(),
    ReaderSwitchRow(
      label: l10n.readerJustify,
      value: s.bookJustify,
      onChanged: (v) => update((x) => x.copyWith(bookJustify: v)),
    ),
    ReaderSwitchRow(
      label: l10n.fx4Hyphenation,
      description: l10n.fx4HyphenationDesc,
      value: bookHyphenates(s),
      onChanged: (v) =>
          update((x) => x.copyWith(bookHyphenation: _hyphenationFor(x, v))),
    ),
  ];
}

/// The stored hyphenation choice for turning it [on] under [s]: back to
/// auto when that already gives the wanted state (so it keeps following
/// justification), else the explicit choice.
BookHyphenation _hyphenationFor(AppSettings s, bool on) {
  if (s.bookJustify == on) return BookHyphenation.auto;
  return on ? BookHyphenation.on : BookHyphenation.off;
}

/// The finer controls as Settings rows (inside a [KaGroup]).
List<Widget> typographySettingsRows(
  BuildContext context,
  AppSettings s,
  TypographyUpdate update,
) {
  final l10n = AppLocalizations.of(context)!;
  return [
    for (final spec in typographySliders(context, s))
      SettingSlider(
        label: spec.label,
        value: spec.value,
        min: spec.min,
        max: spec.max,
        divisions: spec.divisions,
        valueLabel: spec.valueLabel,
        onChanged: (v) => update((x) => spec.apply(x, v), burst: true),
      ),
    SettingSegmented<BookIndent>(
      label: l10n.ty3Indent,
      description: l10n.ty3IndentDesc,
      value: s.bookIndent,
      options: _indentOptions(l10n),
      onChanged: (v) => update((x) => x.copyWith(bookIndent: v)),
    ),
    SettingSegmented<BookWeight>(
      label: l10n.ty3Weight,
      value: s.bookWeight,
      options: _weightOptions(l10n),
      onChanged: (v) => update((x) => x.copyWith(bookWeight: v)),
    ),
    SettingSwitch(
      label: l10n.uiBookJustify,
      description: l10n.uiBookJustifyDesc,
      value: s.bookJustify,
      onChanged: (v) => update((x) => x.copyWith(bookJustify: v)),
    ),
    SettingSwitch(
      label: l10n.fx4Hyphenation,
      description: l10n.fx4HyphenationDesc,
      value: bookHyphenates(s),
      onChanged: (v) =>
          update((x) => x.copyWith(bookHyphenation: _hyphenationFor(x, v))),
    ),
  ];
}

/// A label (and optional note) over a [KaSegmented], for the sheet.
class _SheetSegmentRow<T> extends StatelessWidget {
  const _SheetSegmentRow({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.description,
  });

  final String label;
  final String? description;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final desc = description;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: ka.ui(size: 14, weight: FontWeight.w500)),
          if (desc != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                desc,
                style: ka
                    .ui(size: 12.5, color: ka.inkMuted)
                    .copyWith(height: 1.3),
              ),
            ),
          const SizedBox(height: 8),
          KaSegmented<T>(
            value: value,
            options: options,
            height: 34,
            onChanged: (v) {
              Haptics.tick();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }
}

/// "Reset to defaults" for the book type (the page theme stays).
class TypographyResetButton extends StatelessWidget {
  const TypographyResetButton({
    super.key,
    required this.settings,
    required this.onReset,
  });

  final AppSettings settings;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final atDefaults = TypographyValues.defaults.matches(settings);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: KaButton(
          label: l10n.ty3ResetDefaults,
          icon: context.icons.history,
          style: KaButtonStyle.plain,
          onPressed: atDefaults ? null : onReset,
        ),
      ),
    );
  }
}
