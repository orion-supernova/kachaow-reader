import 'package:flutter/material.dart';

import '../format/letter_case.dart';
import '../haptics.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_ink.dart';
import 'ka_pressable.dart';

/// A single choice among more options than a [KaSegmented] holds (five
/// noise colours, six tints): the options as words in small capitals that
/// wrap from line to line, the chosen one in ink and led by the pivot dot,
/// the others muted behind a hollow dot. No pills, no fills.
class KaChoiceWords<T> extends StatelessWidget {
  const KaChoiceWords({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final target = KaA11y.minTarget(context);
    return Wrap(
      spacing: KaSpace.l,
      children: [
        for (final (v, label) in options)
          Semantics(
            button: true,
            selected: v == value,
            inMutuallyExclusiveGroup: true,
            label: label,
            excludeSemantics: true,
            child: KaPressable(
              haptic: false,
              pressedScale: 1,
              pressedOpacity: 0.55,
              onTap: onChanged == null || v == value
                  ? null
                  : () {
                      Haptics.tick();
                      onChanged!(v);
                    },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: target),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KaPivotDot(
                      size: KaRules.dot - 1,
                      hollow: v != value,
                      color: v == value ? ka.accent : ka.inkFaint,
                    ),
                    const SizedBox(width: KaSpace.s),
                    Text(
                      context.upper(label),
                      style: ka.smallCaps(
                        size: 13,
                        color: v == value ? ka.ink : ka.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
