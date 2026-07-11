import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_icons.dart';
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
    final iconStyle = ref.watch(settingsProvider.select((s) => s.iconStyle));
    final ka = KaTheme.forId(themeId);
    final tint = irlenOverlayColor(irlenTint);

    return MaterialApp(
      title: 'Ka-Chaow Reader',
      debugShowCheckedModeBanner: false,
      theme: buildThemeData(ka),
      home: const LibraryScreen(),
      builder: (context, child) {
        return AppIconScope(
          icons: AppIconSet(iconStyle),
          // Fixed-height captions and gauges tolerate at most ~1.3× system
          // text scale; beyond that they'd overflow their boxes.
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.0,
            maxScaleFactor: 1.3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ?child,
                GrainOverlay(opacity: ka.grainOpacity),
                if (tint != null)
                  IgnorePointer(child: ColoredBox(color: tint)),
              ],
            ),
          ),
        );
      },
    );
  }
}
