import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/log/nav_log_observer.dart';
import 'core/theme/app_icons.dart';
import 'core/theme/ka_theme.dart';
import 'core/ui/ka_style_shift.dart';
import 'features/goals/goal_notifications.dart';
import 'features/onboarding/startup_gate.dart';
import 'features/player/reader_dock.dart';
import 'features/support/screen_capture.dart';
import 'home_shell.dart';
import 'l10n/app_localizations.dart';
import 'providers.dart';

/// Logs the app navigator's pushes and pops (the reader dock logs its own).
final _rootLogObserver = LogNavigatorObserver('root');

class KaChowApp extends ConsumerWidget {
  const KaChowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeId = ref.watch(settingsProvider.select((s) => s.themeId));
    final appStyle = ref.watch(settingsProvider.select((s) => s.appStyle));
    final irlenTint = ref.watch(settingsProvider.select((s) => s.irlenTint));
    final iconStyle = ref.watch(settingsProvider.select((s) => s.iconStyle));
    final localeCode = ref.watch(settingsProvider.select((s) => s.localeCode));
    final followSystem = ref.watch(
      settingsProvider.select((s) => s.followSystemLanguage),
    );
    // The palette (theme) worn in the app style: two independent choices.
    final ka = KaTheme.resolve(themeId, appStyle);
    final tint = irlenOverlayColor(irlenTint);

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [ReaderDock.instance.rootObserver, _rootLogObserver],
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: buildThemeData(ka),
      scrollBehavior: const KaScrollBehavior(),
      // null = follow the device; the resolution below keeps the stored
      // language (voices, sample book, reminders) in step with it.
      locale: appLocaleOf(followSystem: followSystem, localeCode: localeCode),
      localeListResolutionCallback: (locales, _) =>
          resolveAppLocale(ref, locales),
      // First launch shows onboarding before the library.
      home: const AppStartGate(home: HomeShell()),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('tr')],
      builder: (context, child) {
        return AppIconScope(
          icons: AppIconSet(iconStyle),
          // Fixed-height captions and gauges tolerate at most ~1.3× system
          // text scale; beyond that they'd overflow their boxes.
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.0,
            maxScaleFactor: 1.3,
            // A change of app style opens out of the preview you chose.
            child: KaStyleShift(
              style: appStyle,
              // The boundary "Report an issue" captures the screen from.
              child: RepaintBoundary(
                key: appScreenKey,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // WidgetsApp's root text style is a red, double-yellow-
                    // underlined error style, shown by any text that isn't
                    // under a Material (overlays, custom routes, dialogs). Give
                    // everything a real default so that can never surface.
                    if (child != null)
                      DefaultTextStyle(
                        style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                          decoration: TextDecoration.none,
                        ),
                        // Books open in the reader dock, a layer above every
                        // route, so a book being listened to can shrink to
                        // the mini-player and keep playing.
                        child: ReaderDockHost(child: child),
                      ),
                    if (tint != null)
                      IgnorePointer(child: ColoredBox(color: tint)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
