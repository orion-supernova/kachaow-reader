import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/grain_overlay.dart';
import 'core/theme/ka_theme.dart';
import 'features/library/library_screen.dart';
import 'providers.dart';

class KaChowApp extends ConsumerWidget {
  const KaChowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeId = ref.watch(settingsProvider.select((s) => s.themeId));
    final irlenTint = ref.watch(settingsProvider.select((s) => s.irlenTint));
    final ka = KaTheme.forId(themeId);
    final tint = irlenOverlayColor(irlenTint);

    return MaterialApp(
      title: 'KaChow Reader',
      debugShowCheckedModeBanner: false,
      theme: buildThemeData(ka),
      home: const LibraryScreen(),
      builder: (context, child) {
        return Stack(
          fit: StackFit.expand,
          children: [
            ?child,
            GrainOverlay(opacity: ka.grainOpacity),
            if (tint != null) IgnorePointer(child: ColoredBox(color: tint)),
          ],
        );
      },
    );
  }
}
