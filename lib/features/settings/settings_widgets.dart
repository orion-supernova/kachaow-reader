import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';

/// Titled group of settings rows with a hairline divider header.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        Row(
          children: [
            Text(
              title.toUpperCase(),
              style: ka
                  .ui(size: 11, weight: FontWeight.w700)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Divider(color: ka.hairline, height: 1)),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: ka.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ka.hairline),
          ),
          child: Column(children: children),
        ),
      ],
    );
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
    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: ka.ui(size: 14, weight: FontWeight.w500)),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              description!,
              style: ka
                  .ui(size: 11.5)
                  .copyWith(color: ka.inkMuted, height: 1.35),
            ),
          ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, stacked ? 16 : 10, 16, stacked ? 18 : 10),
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
      child: Switch(
        value: value,
        onChanged: (v) {
          Haptics.tick();
          onChanged(v);
        },
      ),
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
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              // Tick only when the snapped value actually moves, so a drag
              // feels like detents rather than a continuous buzz.
              onChanged: (v) {
                if (v != value) Haptics.tick();
                onChanged(v);
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 56,
            child: Text(
              valueLabel,
              textAlign: TextAlign.right,
              style: ka.mono(size: 13).copyWith(color: ka.ink),
            ),
          ),
        ],
      ),
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    return SettingRow(
      stacked: true,
      label: label,
      description: description,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final (v, l) in options) ButtonSegment(value: v, label: Text(l)),
        ],
        selected: {value},
        onSelectionChanged: (s) {
          Haptics.tick();
          onChanged(s.first);
        },
      ),
    );
  }
}
