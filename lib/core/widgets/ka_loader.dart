import 'package:flutter/material.dart';

import '../ui/ka_ink.dart';

/// The app's loader: the pivot dot breathing, a faint ring spreading from
/// it ([KaDotPulse]). Replaces the stock circular spinner everywhere. Under
/// reduce motion the dot holds still.
class KaLoader extends StatelessWidget {
  const KaLoader({super.key, this.size = 8, this.color});

  /// The dot's diameter.
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      KaDotPulse(size: size + 1, color: color);
}
