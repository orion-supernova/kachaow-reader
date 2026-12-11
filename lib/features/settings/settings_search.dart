import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';

/// Settings search: every row's name and one-liner, so typing "warm" or
/// "pause" finds the knob and jumps straight to it.

/// One searchable setting.
@immutable
class SettingsSearchEntry<C> {
  const SettingsSearchEntry({
    required this.category,
    required this.label,
    this.description,
    this.jumpTo,
    this.advanced = false,
  });

  /// The sub-page it lives on.
  final C category;

  /// The row's label as shown.
  final String label;
  final String? description;

  /// The row to land on, when [label] itself only shows once something is
  /// switched on (e.g. "Pivot position" lands on "Highlight pivot letter").
  final String? jumpTo;

  /// Lives behind the page's Advanced section.
  final bool advanced;

  /// The row label to scroll to.
  String get target => jumpTo ?? label;
}

/// Lower-cased, Turkish-aware, accent-tolerant form for matching.
String normalizeForSearch(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase()
    .replaceAll('̇', '')
    .replaceAll('ı', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ç', 'c')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u');

/// The entries matching [query] (every word must appear in the label,
/// description or category name), best first: label hits before
/// description hits.
List<SettingsSearchEntry<C>> searchSettings<C>(
  List<SettingsSearchEntry<C>> index,
  String query,
  String Function(C) categoryName,
) {
  final words = normalizeForSearch(
    query,
  ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final scored = <(int, SettingsSearchEntry<C>)>[];
  final seen = <(C, String)>{};
  for (final e in index) {
    final label = normalizeForSearch(e.label);
    final hay =
        '$label ${normalizeForSearch(e.description ?? '')} '
        '${normalizeForSearch(categoryName(e.category))}';
    if (!words.every(hay.contains)) continue;
    if (!seen.add((e.category, e.label))) continue;
    final score = words.every(label.contains)
        ? (label.startsWith(words.first) ? 0 : 1)
        : 2;
    scored.add((score, e));
  }
  scored.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, e) in scored) e];
}

/// The search well atop Settings: a recessed rounded field with a glass
/// glyph and a clear button.
class SettingsSearchField extends StatelessWidget {
  const SettingsSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      // A floor, not a fixed height: large text grows the field.
      constraints: BoxConstraints(minHeight: KaA11y.minTarget(context)),
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(13),
      ),
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          Icon(context.icons.search, size: 18, color: ka.inkMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              cursorColor: ka.accent,
              style: ka.ui(size: 16),
              decoration: InputDecoration(
                hintText: l10n.pv3SearchHint,
                // inkMuted: the faint tier dips under AA on the field's
                // tinted fill.
                hintStyle: ka.ui(size: 16, color: ka.inkMuted),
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
              tooltip: l10n.pv3SearchClear,
              semanticLabel: l10n.pv3SearchClear,
              pressedScale: 0.85,
              hoverColor: Colors.transparent,
              child: SizedBox(
                width: KaA11y.minTarget(context),
                height: KaA11y.minTarget(context),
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

/// Briefly lights up the row a search jumped to: a soft accent wash that
/// fades out.
class SettingsSpotlight extends StatefulWidget {
  const SettingsSpotlight({super.key, required this.child});

  final Widget child;

  @override
  State<SettingsSpotlight> createState() => _SettingsSpotlightState();
}

class _SettingsSpotlightState extends State<SettingsSpotlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) return;
      _c.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        // Up quickly, hold, then fade.
        final v = _c.value;
        final a = v < 0.12
            ? v / 0.12
            : v < 0.5
            ? 1.0
            : 1 - (v - 0.5) / 0.5;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: ka.accent.withValues(alpha: 0.14 * a.clamp(0.0, 1.0)),
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
