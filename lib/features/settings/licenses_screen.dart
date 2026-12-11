import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/constants.dart';
import '../../core/format/letter_case.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_app_mark.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';

/// Settings › About › Licenses: every open-source package and bundled
/// typeface the app ships, gathered from [LicenseRegistry], grouped by
/// package, split into Fonts and Packages, searchable by name and by
/// licence text. Replaces the stock Material `LicensePage`.

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

/// The font families the app registers licences for (see `main.dart`), so
/// they land under Fonts even if their notice isn't recognisably OFL.
Set<String> get kBundledFontFamilies => {
  'OpenDyslexic',
  for (final (family, _) in kReadingFontLicenses) family,
};

/// One package (or typeface) and all the licence entries registered for it.
@immutable
class LicensePackage {
  const LicensePackage({
    required this.name,
    required this.entries,
    required this.kinds,
    required this.isFont,
    required this.haystack,
  });

  final String name;

  /// The registered entries, in registration order.
  final List<LicenseEntry> entries;

  /// Distinct short licence kinds detected across [entries] (e.g. `MIT`,
  /// `BSD-3-Clause`); empty when none was recognised.
  final List<String> kinds;

  /// A bundled typeface rather than a code package.
  final bool isFont;

  /// Lower-cased licence text, for search.
  final String haystack;

  int get entryCount => entries.length;

  /// Whether [query] (already lower-cased and trimmed) matches the name.
  bool nameMatches(String query) => name.toLowerCase().contains(query);

  /// Whether [query] matches the name or the licence text.
  bool matches(String query) =>
      query.isEmpty || nameMatches(query) || haystack.contains(query);
}

/// The registry's contents, sorted and split.
@immutable
class LicenseCatalog {
  const LicenseCatalog({required this.fonts, required this.packages});

  final List<LicensePackage> fonts;
  final List<LicensePackage> packages;

  bool get isEmpty => fonts.isEmpty && packages.isEmpty;
}

/// Best-effort short name (SPDX-style) for a licence text, or null when
/// it isn't recognised.
String? detectLicenseKind(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  bool has(String s) => t.contains(s);
  if (has('SIL OPEN FONT LICENSE')) return 'OFL-1.1';
  if (has('APACHE LICENSE')) {
    return has('VERSION 2.0') || has('2.0') ? 'Apache-2.0' : 'Apache';
  }
  if (has('MOZILLA PUBLIC LICENSE')) {
    return has('VERSION 2.0') || has('V. 2.0') ? 'MPL-2.0' : 'MPL';
  }
  if (has('GNU LESSER GENERAL PUBLIC LICENSE')) return 'LGPL';
  if (has('GNU GENERAL PUBLIC LICENSE')) return 'GPL';
  if (has('BOOST SOFTWARE LICENSE')) return 'BSL-1.0';
  if (has('THIS IS FREE AND UNENCUMBERED SOFTWARE')) return 'Unlicense';
  if (has('UNICODE, INC. LICENSE AGREEMENT') ||
      has('UNICODE LICENSE V3') ||
      has('UNICODE DATA FILES AND SOFTWARE')) {
    return 'Unicode';
  }
  if (has('THE FREETYPE PROJECT LICENSE')) return 'FTL';
  if (has('CREATIVE COMMONS')) return 'CC';
  if (has('REDISTRIBUTION AND USE IN SOURCE AND BINARY FORMS')) {
    return has('NEITHER THE NAME') ||
            has('ENDORSE OR PROMOTE PRODUCTS') ||
            has('MAY NOT BE USED TO ENDORSE')
        ? 'BSD-3-Clause'
        : 'BSD-2-Clause';
  }
  if (has('PERMISSION IS HEREBY GRANTED, FREE OF CHARGE')) return 'MIT';
  if (has('PERMISSION TO USE, COPY, MODIFY, AND/OR DISTRIBUTE THIS SOFTWARE') ||
      has(
        'PERMISSION TO USE, COPY, MODIFY, AND DISTRIBUTE THIS SOFTWARE FOR '
        'ANY PURPOSE WITH OR WITHOUT FEE',
      )) {
    return 'ISC';
  }
  if (has("PROVIDED 'AS-IS', WITHOUT ANY EXPRESS OR IMPLIED WARRANTY") ||
      has('PROVIDED "AS-IS", WITHOUT ANY EXPRESS OR IMPLIED WARRANTY')) {
    return 'Zlib';
  }
  if (has('PUBLIC DOMAIN')) return 'Public domain';
  return null;
}

/// Plain text of an entry: the raw text when it's the common
/// line-broken kind, else its paragraphs joined.
String _entryText(LicenseEntry e) => e is LicenseEntryWithLineBreaks
    ? e.text
    : e.paragraphs.map((p) => p.text).join('\n\n');

/// Per-package summary computed (possibly off the UI isolate) from plain
/// (packages, text) records: (name, entry indices, kinds, haystack).
typedef _Summary = (String, List<int>, List<String>, String);

List<_Summary> _summarise(List<(List<String>, String)> raw) {
  final indices = <String, List<int>>{};
  final kindOf = <int, String?>{};
  for (var i = 0; i < raw.length; i++) {
    final (packages, text) = raw[i];
    kindOf[i] = detectLicenseKind(text);
    for (final p in packages.toSet()) {
      (indices[p] ??= []).add(i);
    }
  }
  return [
    for (final MapEntry(key: name, value: idx) in indices.entries)
      (
        name,
        idx,
        [
          ...{
            for (final i in idx)
              if (kindOf[i] != null) kindOf[i]!,
          },
        ],
        idx.map((i) => raw[i].$2.toLowerCase()).join('\n'),
      ),
  ];
}

/// Groups [entries] by package, merging every entry registered for the
/// same name, and splits fonts from packages. A package is a font when its
/// name is in [fontFamilies] or all its licences are OFL.
Future<LicenseCatalog> buildLicenseCatalog(
  List<LicenseEntry> entries, {
  Set<String>? fontFamilies,
}) async {
  final fonts = fontFamilies ?? kBundledFontFamilies;
  final raw = [for (final e in entries) (e.packages.toList(), _entryText(e))];
  final size = raw.fold<int>(0, (n, r) => n + r.$2.length);
  // The engine's NOTICES run to megabytes; scan them off the UI isolate.
  final summaries = size > 200000 && !kIsWeb
      ? await compute(_summarise, raw)
      : _summarise(raw);
  final fontList = <LicensePackage>[];
  final packageList = <LicensePackage>[];
  for (final (name, idx, kinds, haystack) in summaries) {
    final isFont =
        fonts.contains(name) ||
        (kinds.isNotEmpty && kinds.every((k) => k == 'OFL-1.1'));
    final pkg = LicensePackage(
      name: name,
      entries: [for (final i in idx) entries[i]],
      kinds: kinds,
      isFont: isFont,
      haystack: haystack,
    );
    (isFont ? fontList : packageList).add(pkg);
  }
  int byName(LicensePackage a, LicensePackage b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  fontList.sort(byName);
  packageList.sort(byName);
  return LicenseCatalog(fonts: fontList, packages: packageList);
}

/// Collects the whole [LicenseRegistry] stream and builds the catalog.
Future<LicenseCatalog> loadLicenseCatalog({Set<String>? fontFamilies}) async {
  final entries = await LicenseRegistry.licenses.toList();
  return buildLicenseCatalog(entries, fontFamilies: fontFamilies);
}

// ---------------------------------------------------------------------------
// List screen
// ---------------------------------------------------------------------------

class LicensesScreen extends StatefulWidget {
  const LicensesScreen({super.key, this.fontFamilies});

  /// Overrides [kBundledFontFamilies] (tests).
  final Set<String>? fontFamilies;

  @override
  State<LicensesScreen> createState() => _LicensesScreenState();
}

class _LicensesScreenState extends State<LicensesScreen> {
  late final Future<LicenseCatalog> _catalog = loadLicenseCatalog(
    fontFamilies: widget.fontFamilies,
  );
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(LicensePackage pkg) {
    Navigator.of(context).push(
      KaPageRoute<void>(builder: (_) => LicenseDetailScreen(package: pkg)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<LicenseCatalog>(
      future: _catalog,
      builder: (context, snap) {
        final catalog = snap.data;
        return KaPage(
          title: l10n.fx4LicensesTitle,
          intro: l10n.fx4LicensesIntro,
          children: [
            _LicensesHeader(catalog: catalog),
            if (catalog == null)
              const _LoadingState()
            else if (catalog.isEmpty)
              _EmptyState(title: l10n.fx4LicensesNone)
            else ...[
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: _LicenseSearchField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              ..._results(context, catalog),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _results(BuildContext context, LicenseCatalog catalog) {
    final l10n = AppLocalizations.of(context)!;
    final q = _query.trim().toLowerCase();
    final fonts = catalog.fonts.where((p) => p.matches(q)).toList();
    final packages = catalog.packages.where((p) => p.matches(q)).toList();
    if (fonts.isEmpty && packages.isEmpty) {
      return [
        _EmptyState(
          title: l10n.fx4LicensesEmptyTitle,
          body: l10n.fx4LicensesEmptyBody(_query.trim()),
        ),
      ];
    }
    Widget group(String header, List<LicensePackage> list) => KaGroup(
      header: header,
      dividerIndent: 66,
      children: [
        for (final p in list)
          _LicenseRow(
            package: p,
            textMatch: q.isNotEmpty && !p.nameMatches(q),
            onTap: () => _open(p),
          ),
      ],
    );
    return [
      if (fonts.isNotEmpty) group(l10n.fx4LicensesSectionFonts, fonts),
      if (packages.isNotEmpty) group(l10n.fx4LicensesSectionPackages, packages),
    ];
  }
}

/// The app's card: mark, name, version, and what's inside.
class _LicensesHeader extends StatelessWidget {
  const _LicensesHeader({required this.catalog});

  final LicenseCatalog? catalog;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final c = catalog;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: ka.surface,
          borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
        ),
        child: Row(
          children: [
            const KaAppMark(size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kAppName, style: ka.display(size: 20)),
                  const SizedBox(height: 3),
                  Text(
                    l10n.fx4LicensesVersion(kAppVersion),
                    style: ka
                        .ui(size: 13, color: ka.inkMuted)
                        .copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  if (c != null && !c.isEmpty) ...[
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (c.packages.isNotEmpty)
                          _CountPill(
                            l10n.fx4LicensesPackageCount(c.packages.length),
                          ),
                        if (c.fonts.isNotEmpty)
                          _CountPill(l10n.fx4LicensesFontCount(c.fonts.length)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      ),
      child: Text(
        label,
        style: ka
            .ui(size: 12, weight: FontWeight.w600, color: ka.inkMuted)
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// The recessed search well (mirrors Settings' own search field).
class _LicenseSearchField extends StatelessWidget {
  const _LicenseSearchField({
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(13),
      ),
      padding: const EdgeInsetsDirectional.only(start: 12),
      child: Row(
        children: [
          Icon(context.icons.search, size: 18, color: ka.inkMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              cursorColor: ka.accent,
              style: ka.ui(size: 16),
              decoration: InputDecoration(
                hintText: l10n.fx4LicensesSearchHint,
                hintStyle: ka.ui(size: 16, color: ka.inkFaint),
                hintMaxLines: 1,
                filled: false,
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            KaPressable(
              onTap: () {
                controller.clear();
                onChanged('');
              },
              tooltip: l10n.fx4LicensesSearchClear,
              semanticLabel: l10n.fx4LicensesSearchClear,
              pressedScale: 0.85,
              hoverColor: Colors.transparent,
              child: SizedBox(
                width: 40,
                height: 44,
                child: Center(
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: ka.inkFaint.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      context.icons.close,
                      size: 11,
                      color: ka.surfaceRaised,
                    ),
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}

/// The leading tile: "Aa" set in the typeface itself for fonts, the
/// package's initial for code.
class _LicenseGlyph extends StatelessWidget {
  const _LicenseGlyph({required this.package});

  final LicensePackage package;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final name = package.name.trim();
    final font = package.isFont;
    final label = font
        ? 'Aa'
        : (name.isEmpty ? '?' : String.fromCharCode(name.runes.first))
              .toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: font
              ? ka.accent.withValues(alpha: dark ? 0.13 : 0.08)
              : ka.fill,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: font
              ? TextStyle(
                  fontFamily: package.name,
                  fontSize: 17,
                  height: 1.1,
                  color: ka.accent,
                )
              : ka.ui(size: 16, weight: FontWeight.w700, color: ka.inkMuted),
        ),
      ),
    );
  }
}

/// A small tonal tag with the detected licence kind.
class _KindTag extends StatelessWidget {
  const _KindTag(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: ka
            .ui(size: 11.5, weight: FontWeight.w600, color: ka.inkMuted)
            .copyWith(letterSpacing: 0.15, height: 1.2),
      ),
    );
  }
}

String _kindLabel(LicensePackage p, AppLocalizations l10n) {
  if (p.kinds.isEmpty) return l10n.fx4LicenseKindOther;
  if (p.kinds.length <= 2) return p.kinds.join(' · ');
  return '${p.kinds.take(2).join(' · ')} +${p.kinds.length - 2}';
}

class _LicenseRow extends StatelessWidget {
  const _LicenseRow({
    required this.package,
    required this.textMatch,
    required this.onTap,
  });

  final LicensePackage package;

  /// The search hit the licence text, not the name.
  final bool textMatch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final sub = textMatch
        ? l10n.fx4LicensesTextMatch
        : l10n.fx4LicensesEntryCount(package.entryCount);
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 9, 12, 9),
          child: Row(
            children: [
              _LicenseGlyph(package: package),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      package.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 15.5, weight: FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka
                          .ui(size: 12.5, color: ka.inkMuted)
                          .copyWith(
                            height: 1.3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _KindTag(_kindLabel(package, l10n)),
              const SizedBox(width: 6),
              Transform.flip(
                flipX: Directionality.of(context) == TextDirection.rtl,
                child: Icon(
                  context.icons.chevronRight,
                  size: 16,
                  color: ka.inkFaint.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 72),
      child: Column(
        children: [
          const KaLoader(),
          const SizedBox(height: 14),
          Text(
            l10n.fx4LicensesLoading,
            style: ka.ui(size: 14, color: ka.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.title, this.body});

  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: ka.fill, shape: BoxShape.circle),
            child: Icon(context.icons.search, size: 24, color: ka.inkFaint),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: ka.ui(size: 17, weight: FontWeight.w700),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail screen
// ---------------------------------------------------------------------------

/// One package's licence texts, set for reading: a comfortable measure,
/// paragraph indents and centred lines as the licence lays them out, and
/// selectable so a passage can be copied.
class LicenseDetailScreen extends StatefulWidget {
  const LicenseDetailScreen({super.key, required this.package});

  final LicensePackage package;

  @override
  State<LicenseDetailScreen> createState() => _LicenseDetailScreenState();
}

class _LicenseDetailScreenState extends State<LicenseDetailScreen> {
  List<List<LicenseParagraph>>? _paragraphs;

  @override
  void initState() {
    super.initState();
    unawaited(_parse());
  }

  Future<void> _parse() async {
    // Paragraph splitting is lazy and can be heavy for the engine's
    // notices; do it as a scheduled task, like the stock page.
    final out = <List<LicenseParagraph>>[];
    for (final e in widget.package.entries) {
      out.add(
        await SchedulerBinding.instance.scheduleTask(
          e.paragraphs.toList,
          Priority.animation,
        ),
      );
      if (!mounted) return;
    }
    setState(() => _paragraphs = out);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final pkg = widget.package;
    final paragraphs = _paragraphs;
    final intro =
        '${_kindLabel(pkg, l10n)} · '
        '${l10n.fx4LicensesEntryCount(pkg.entryCount)}';
    return KaPage(
      title: pkg.name,
      intro: intro,
      children: [
        if (pkg.isFont) _FontSpecimen(family: pkg.name),
        if (paragraphs == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 72),
            child: Center(child: KaLoader()),
          )
        else
          // One child per licence so the page lays out lazily: some
          // packages carry dozens of long notices.
          for (var i = 0; i < paragraphs.length; i++)
            SelectionArea(
              child: _LicenseTextCard(
                caption: paragraphs.length > 1
                    ? l10n.fx4LicensesEntryOf(i + 1, paragraphs.length)
                    : null,
                paragraphs: paragraphs[i],
                ka: ka,
              ),
            ),
      ],
    );
  }
}

/// A line of the typeface itself, so the font page shows what it credits.
class _FontSpecimen extends StatelessWidget {
  const _FontSpecimen({required this.family});

  final String family;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        decoration: BoxDecoration(
          color: ka.surface,
          borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Aa',
              style: TextStyle(
                fontFamily: family,
                fontSize: 44,
                height: 1.1,
                color: ka.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.fx4LicensesFontSpecimen,
              style: TextStyle(
                fontFamily: family,
                fontSize: 18,
                height: 1.4,
                color: ka.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LicenseTextCard extends StatelessWidget {
  const _LicenseTextCard({
    required this.caption,
    required this.paragraphs,
    required this.ka,
  });

  final String? caption;
  final List<LicenseParagraph> paragraphs;
  final KaTheme ka;

  @override
  Widget build(BuildContext context) {
    final body = ka.ui(size: 14.5, color: ka.ink).copyWith(height: 1.6);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (caption != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 7),
              child: Text(
                context.upper(caption!),
                style: ka
                    .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
                    .copyWith(letterSpacing: 0.6),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            decoration: BoxDecoration(
              color: ka.surface,
              borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
            ),
            // Licence texts are English prose laid out left-to-right with
            // their own indents, whatever the app's direction.
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final p in paragraphs)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: 10,
                            left: p.indent == LicenseParagraph.centeredIndent
                                ? 0
                                : 16.0 * p.indent.clamp(0, 6),
                          ),
                          child: Text(
                            p.text,
                            textAlign:
                                p.indent == LicenseParagraph.centeredIndent
                                ? TextAlign.center
                                : TextAlign.start,
                            style: p.indent == LicenseParagraph.centeredIndent
                                ? body.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: ka.inkMuted,
                                  )
                                : body,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
