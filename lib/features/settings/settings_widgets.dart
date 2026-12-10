import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';

/// Titled group of settings rows with a hairline divider header.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.footer,
  });

  final String title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return KaGroup(header: title, footer: footer, children: children);
  }
}

class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    this.description,
    required this.child,
    this.stacked = false,
  });

  final String label;
  final String? description;
  final Widget child;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    // Several description strings are deliberately blank in the ARB files;
    // a blank one must not leave an empty line's worth of gap.
    final desc = description;
    final hasDescription = desc != null && desc.trim().isNotEmpty;
    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: ka.ui(size: 15.5, weight: FontWeight.w500)),
        if (hasDescription)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              desc,
              style: ka
                  .ui(size: 12.5)
                  .copyWith(color: ka.inkMuted, height: 1.3),
            ),
          ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        stacked ? 14 : 10,
        16,
        stacked ? 12 : 10,
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [labelColumn, const SizedBox(height: 12), child],
            )
          : Row(
              children: [
                Expanded(child: labelColumn),
                const SizedBox(width: 16),
                child,
              ],
            ),
    );
  }
}

class SettingSwitch extends StatelessWidget {
  const SettingSwitch({
    super.key,
    required this.label,
    this.description,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingRow(
      label: label,
      description: description,
      child: KaSwitch(value: value, onChanged: onChanged, semanticLabel: label),
    );
  }
}

class SettingSlider extends StatelessWidget {
  const SettingSlider({
    super.key,
    required this.label,
    this.description,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.valueLabel,
    required this.onChanged,
  });

  final String label;
  final String? description;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SettingRow(
      stacked: true,
      label: label,
      description: description,
      child: Row(
        children: [
          Expanded(
            child: KaSlider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              semanticLabel: label,
              semanticValue: valueLabel,
              onChanged: onChanged,
            ),
          ),
          const SizedBox(width: 8),
          // A floor, not a fixed width: "1000 wpm" (or "1000 kelime/dk")
          // used to wrap inside a fixed 56pt box. Short values keep the old
          // alignment; long ones take what they need on one line.
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56),
            child: Text(
              valueLabel,
              textAlign: TextAlign.right,
              maxLines: 1,
              softWrap: false,
              style: ka
                  .ui(size: 14, weight: FontWeight.w600, color: ka.inkMuted)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single choice among a few options. Up to three options render as a
/// segmented control; with more, the segments get too narrow on a 320pt
/// phone (and in Turkish), so the options wrap as a row of pill chips.
class SettingSegmented<T> extends StatelessWidget {
  const SettingSegmented({
    super.key,
    required this.label,
    this.description,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String? description;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  /// Above this many options the control switches to wrapping chips.
  static const maxSegments = 3;

  @override
  Widget build(BuildContext context) {
    return SettingRow(
      stacked: true,
      label: label,
      description: description,
      child: options.length > maxSegments
          ? SettingChoiceChips<T>(
              value: value,
              options: options,
              onChanged: onChanged,
            )
          : KaSegmented<T>(
              value: value,
              options: options,
              onChanged: onChanged,
            ),
    );
  }
}

/// Wrapping single-choice pills, in the same language as the library's
/// collection chips: hairline outline at rest, accent fill when selected.
class SettingChoiceChips<T> extends StatelessWidget {
  const SettingChoiceChips({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (v, l) in options)
          Semantics(
            button: true,
            selected: v == value,
            inMutuallyExclusiveGroup: true,
            child: KaPressable(
              haptic: false,
              onTap: v == value
                  ? null
                  : () {
                      Haptics.tick();
                      onChanged(v);
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: v == value ? ka.accent : ka.fill,
                  borderRadius: BorderRadius.circular(KaTheme.radiusPill),
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    l,
                    style: ka
                        .ui(
                          size: 13,
                          weight: v == value
                              ? FontWeight.w600
                              : FontWeight.w500,
                        )
                        .copyWith(color: v == value ? Colors.white : ka.ink),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A tappable row that opens something (a page, a sheet): label, optional
/// description and trailing value, and a chevron.
class SettingNavRow extends StatelessWidget {
  const SettingNavRow({
    super.key,
    required this.label,
    this.description,
    this.value,
    required this.onTap,
  });

  final String label;
  final String? description;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      pressedScale: 1,
      pressedOpacity: 0.55,
      onTap: onTap,
      child: SettingRow(
        label: label,
        description: description,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value != null) ...[
              Text(value!, style: ka.ui(size: 15, color: ka.inkMuted)),
              const SizedBox(width: 6),
            ],
            Icon(
              context.icons.chevronRight,
              size: 16,
              color: ka.inkFaint.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

/// A read-only label/value row (e.g. the app version).
class SettingValueRow extends StatelessWidget {
  const SettingValueRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SettingRow(
      label: label,
      child: SelectableText(
        value,
        style: ka
            .ui(size: 15, color: ka.inkMuted)
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
