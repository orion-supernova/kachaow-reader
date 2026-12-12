import 'package:flutter/material.dart';

import '../haptics.dart';
import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';
import 'ka_a11y.dart';
import 'ka_pressable.dart';

/// A single choice among more options than a [KaSegmented] holds (five
/// noise colours, six tints): options that wrap from line to line. The
/// face is the style's ([KaSkin.choiceWords]): small-capital words led by
/// the pivot dot in Letterpress, soft chips in Lamplit.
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
    final index = options.indexWhere((o) => o.$1 == value);
    return KaTheme.of(context).skin.choiceWords(
      context,
      KaChoiceWordsSpec(
        labels: [for (final o in options) o.$2],
        index: index,
        target: KaA11y.minTarget(context),
        option: (i, face) {
          final (v, label) = options[i];
          return Semantics(
            button: true,
            selected: i == index,
            inMutuallyExclusiveGroup: true,
            label: label,
            excludeSemantics: true,
            child: KaPressable(
              haptic: false,
              pressedScale: 1,
              pressedOpacity: 0.55,
              onTap: onChanged == null || i == index
                  ? null
                  : () {
                      Haptics.tick();
                      onChanged!(v);
                    },
              child: face,
            ),
          );
        },
      ),
    );
  }
}
