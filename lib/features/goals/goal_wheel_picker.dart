import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'goal_providers.dart';

/// A vertical number wheel in the app's own style: a soft recessed band
/// marks the selection, numbers in tabular Hanken Grotesk fade and shrink
/// with distance (no 3D drum, no Cupertino chrome), the unit sits fixed
/// inside the band. Flick or drag to spin; it settles on a value with a
/// selection tick.
///
/// Keyboard: ↑/↓ step by one, Page Up/Down by ten. Mouse wheel and
/// trackpad scroll spin it on desktop. Screen readers get it as an
/// adjustable value.
class KaWheelPicker extends StatefulWidget {
  const KaWheelPicker({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.unit,
    this.semanticLabel,
    this.visibleItems = 5,
    this.itemExtent = 46,
    this.autofocus = false,
  }) : assert(min <= max);

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// Fixed label beside the selected value ("min/day").
  final String? unit;
  final String? semanticLabel;

  /// Odd number of rows shown.
  final int visibleItems;
  final double itemExtent;
  final bool autofocus;

  @override
  State<KaWheelPicker> createState() => _KaWheelPickerState();
}

class _KaWheelPickerState extends State<KaWheelPicker> {
  late final FixedExtentScrollController _scroll = FixedExtentScrollController(
    initialItem: _indexOf(widget.value),
  );
  late int _value = widget.value.clamp(widget.min, widget.max);
  final _focus = FocusNode(debugLabel: 'KaWheelPicker');

  int _indexOf(int v) => v.clamp(widget.min, widget.max) - widget.min;

  @override
  void didUpdateWidget(KaWheelPicker old) {
    super.didUpdateWidget(old);
    if (widget.value != _value && _scroll.hasClients) {
      _value = widget.value.clamp(widget.min, widget.max);
      _scroll.jumpToItem(_indexOf(_value));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onSelected(int index) {
    final v = widget.min + index;
    if (v == _value) return;
    _value = v;
    Haptics.tick();
    widget.onChanged(v);
    setState(() {});
  }

  void _step(int by) {
    final target = (_value + by).clamp(widget.min, widget.max);
    if (target == _value) return;
    final still = MediaQuery.disableAnimationsOf(context);
    if (still || (target - _value).abs() > 12) {
      _scroll.jumpToItem(_indexOf(target));
    } else {
      _scroll.animateToItem(
        _indexOf(target),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      _step(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _step(1);
    } else if (k == LogicalKeyboardKey.pageUp) {
      _step(-10);
    } else if (k == LogicalKeyboardKey.pageDown) {
      _step(10);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final ext = widget.itemExtent;
    final height = ext * widget.visibleItems;
    final count = widget.max - widget.min + 1;
    final half = (widget.visibleItems - 1) / 2;
    final unitStyle = ka.ui(size: 15, weight: FontWeight.w600, color: ka.inkMuted);

    return Semantics(
      label: widget.semanticLabel,
      value: '$_value${widget.unit == null ? '' : ' ${widget.unit}'}',
      increasedValue: '${math.min(widget.max, _value + 1)}',
      decreasedValue: '${math.max(widget.min, _value - 1)}',
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      slider: true,
      child: Focus(
        focusNode: _focus,
        autofocus: widget.autofocus,
        onKeyEvent: _onKey,
        onFocusChange: (_) => setState(() {}),
        child: ExcludeSemantics(
          child: SizedBox(
            height: height,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The selection band: a recessed pill, a hair brighter on
                // keyboard focus.
                Container(
                  height: ext,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: ka.fill,
                    borderRadius: BorderRadius.circular(ext / 2),
                    // Only for keyboard users: a touch leaves no ring.
                    border:
                        _focus.hasFocus &&
                            FocusManager.instance.highlightMode ==
                                FocusHighlightMode.traditional
                        ? Border.all(color: ka.accent.withValues(alpha: 0.6))
                        : null,
                  ),
                ),
                ScrollConfiguration(
                  // Mouse drag spins it too, not just touch.
                  behavior: ScrollConfiguration.of(context).copyWith(
                    scrollbars: false,
                    dragDevices: PointerDeviceKind.values.toSet(),
                  ),
                  child: ShaderMask(
                    // Rows fade into the surface at the top and bottom.
                    shaderCallback: (r) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0xFF000000),
                        Color(0xFF000000),
                        Color(0x00000000),
                      ],
                      stops: [0, 0.3, 0.7, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: ListWheelScrollView.useDelegate(
                      controller: _scroll,
                      itemExtent: ext,
                      // Nearly flat: a gentle curve, not a drum.
                      diameterRatio: 3.2,
                      perspective: 0.0015,
                      squeeze: 1,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: _onSelected,
                      childDelegate: ListWheelChildBuilderDelegate(
                        childCount: count,
                        builder: (context, i) => _WheelRow(
                          controller: _scroll,
                          index: i,
                          extent: ext,
                          reach: half,
                          label: '${widget.min + i}',
                          onTap: () => _scroll.animateToItem(
                            i,
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.unit != null)
                  // The unit rides in the band, beside the numbers.
                  IgnorePointer(
                    child: Row(
                      children: [
                        const Spacer(),
                        // Room for the centred number (up to 3 digits).
                        const SizedBox(width: 72),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 6),
                            child: Text(
                              widget.unit!,
                              maxLines: 1,
                              overflow: TextOverflow.fade,
                              softWrap: false,
                              style: unitStyle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One number on the wheel, styled by its live distance from the band.
class _WheelRow extends StatelessWidget {
  const _WheelRow({
    required this.controller,
    required this.index,
    required this.extent,
    required this.reach,
    required this.label,
    required this.onTap,
  });

  final FixedExtentScrollController controller;
  final int index;
  final double extent;
  final double reach;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final offset = controller.hasClients
              ? controller.offset / extent
              : controller.initialItem.toDouble();
          final d = (index - offset).abs();
          final t = (d / math.max(1, reach)).clamp(0.0, 1.0);
          final selected = d < 0.5;
          return Center(
            child: Transform.scale(
              scale: 1 - 0.22 * t,
              child: Text(
                label,
                textScaler: TextScaler.linear(
                  MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.15),
                ),
                style: ka
                    .ui(
                      size: 26,
                      weight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: Color.lerp(ka.ink, ka.inkFaint, t),
                    )
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      height: 1,
                    ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The daily-goal wheel with its caption and unit: the one goal editor,
/// used inline on the celebration screen and inside [showGoalPickerSheet].
class DailyGoalWheel extends StatelessWidget {
  const DailyGoalWheel({
    super.key,
    required this.value,
    required this.onChanged,
    this.autofocus = false,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaWheelPicker(
      value: value,
      min: kMinDailyGoal,
      max: kMaxDailyGoal,
      unit: l10n.gl4PickerUnit,
      semanticLabel: l10n.gl4PickerTitle,
      onChanged: onChanged,
      autofocus: autofocus,
    );
  }
}

/// Opens the daily-goal editor as a sheet (Stats, Settings) and saves on
/// confirm. Returns the saved goal, or null if dismissed.
Future<int?> showGoalPickerSheet(BuildContext context, WidgetRef ref) {
  Haptics.tap();
  final initial = ref.read(settingsProvider).dailyGoalMinutes;
  return showKaSheet<int>(
    context,
    builder: (context) => _GoalPickerSheet(initial: initial),
  );
}

class _GoalPickerSheet extends ConsumerStatefulWidget {
  const _GoalPickerSheet({required this.initial});

  final int initial;

  @override
  ConsumerState<_GoalPickerSheet> createState() => _GoalPickerSheetState();
}

class _GoalPickerSheetState extends ConsumerState<_GoalPickerSheet> {
  late int _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.gl4PickerTitle,
              onClose: () => Navigator.of(context).pop(),
              closeTooltip: l10n.gl4Close,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Text(
                l10n.gl4PickerHint,
                style: ka
                    .ui(size: 13.5, color: ka.inkMuted)
                    .copyWith(height: 1.4),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: DailyGoalWheel(
                value: _value,
                autofocus: true,
                onChanged: (v) => setState(() => _value = v),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: KaButton(
                label: l10n.gl4SaveGoal,
                expand: true,
                large: true,
                onPressed: () {
                  saveDailyGoal(ref, _value);
                  Navigator.of(context).pop(_value);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
