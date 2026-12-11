import 'package:flutter/material.dart';

import '../../core/format/letter_case.dart';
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

/// The search well's state: its text, its focus, and what the trailing
/// button does. Kept apart from the widget so the behaviour is testable.
class SettingsSearchController extends ChangeNotifier {
  SettingsSearchController() {
    text.addListener(notifyListeners);
    focus.addListener(notifyListeners);
  }

  final TextEditingController text = TextEditingController();
  final FocusNode focus = FocusNode(debugLabel: 'Settings search');

  /// The trimmed query results are matched against.
  String get query => text.text.trim();

  bool get hasText => text.text.isNotEmpty;

  /// Searching: the field has the keyboard or still holds a query. The
  /// trailing close / Cancel button shows while this is true.
  bool get isActive => focus.hasFocus || hasText;

  /// Drops the keyboard but keeps the query and its results (tap outside,
  /// scroll, or the keyboard's search key).
  void dismissKeyboard() {
    if (focus.hasFocus) focus.unfocus();
  }

  /// The trailing button: the first tap clears the query (the keyboard
  /// stays up for a new one); on an empty field it closes search.
  void clearOrClose() {
    if (hasText) {
      text.clear();
    } else {
      close();
    }
  }

  /// Leaves search entirely: query gone, keyboard down, index back.
  void close() {
    if (hasText) text.clear();
    dismissKeyboard();
  }

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }
}

/// The search well atop Settings: a recessed rounded field with a glass
/// glyph. Tapping anywhere outside it drops the keyboard. While searching
/// it grows a way out that follows each platform's habit:
///
/// * iOS / macOS: an inline clear circle while there is text, plus a
///   "Cancel" button beside the field that clears and closes in one tap,
///   like a UISearchBar.
/// * Android and the rest: one close icon at the end of the field — the
///   first tap clears the text, the next closes search and the keyboard.
class SettingsSearchField extends StatelessWidget {
  const SettingsSearchField({
    super.key,
    required this.controller,
    this.hint,
    this.onSubmitted,
  });

  final SettingsSearchController controller;

  /// Placeholder; defaults to "Search settings".
  final String? hint;

  /// The keyboard's search key (after the keyboard is dropped).
  final ValueChanged<String>? onSubmitted;

  static bool _apple(BuildContext context) => switch (Theme.of(
    context,
  ).platform) {
    TargetPlatform.iOS || TargetPlatform.macOS => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final apple = _apple(context);
    final animate = !MediaQuery.disableAnimationsOf(context);

    final Widget trailing;
    if (apple) {
      trailing = controller.hasText
          ? _RoundIconButton(
              key: const ValueKey('settings-search-clear'),
              label: l10n.pv3SearchClear,
              onTap: controller.text.clear,
            )
          : const SizedBox(width: 12);
    } else {
      trailing = controller.isActive
          ? _RoundIconButton(
              key: const ValueKey('settings-search-close'),
              label: controller.hasText
                  ? l10n.pv3SearchClear
                  : l10n.pv3SearchClose,
              onTap: controller.clearOrClose,
            )
          : const SizedBox(width: 12);
    }

    // The shared editorial search line ([KaSearchField]); Settings only
    // brings its platform-specific way out.
    final field = KaSearchField(
      controller: controller.text,
      focusNode: controller.focus,
      hint: hint ?? l10n.pv3SearchHint,
      trailing: trailing,
      // Flutter leaves the keyboard up on a touch outside the field on
      // phones; Settings wants it gone.
      onTapOutside: (_) => controller.dismissKeyboard(),
      onSubmitted: (v) {
        controller.dismissKeyboard();
        onSubmitted?.call(v);
      },
    );

    final cancel = apple && controller.isActive
        ? KaPressable(
            key: const ValueKey('settings-search-cancel'),
            onTap: controller.close,
            semanticLabel: l10n.cancel,
            pressedScale: 1,
            haptic: false,
            hoverColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: KaA11y.minTarget(context),
              ),
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 2),
                child: Center(
                  widthFactor: 1,
                  child: ExcludeSemantics(
                    child: Text(
                      context.upper(l10n.cancel),
                      style: ka.smallCaps(size: 14, color: ka.ink),
                    ),
                  ),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    // One tap region: touching the buttons is not "outside" the field, so
    // the keyboard does not drop a beat before they act.
    return TextFieldTapRegion(
      child: Row(
        children: [
          Expanded(child: field),
          AnimatedSize(
            duration: animate
                ? const Duration(milliseconds: 220)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            child: cancel,
          ),
        ],
      ),
    );
  }
}

/// The way out at the end of the field: the system close mark.
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      KaCloseButton(tooltip: label, size: 12, onPressed: onTap);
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
