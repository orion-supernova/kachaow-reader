import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/log/log.dart';
import 'core/pro/pro.dart';
import 'core/theme/ka_theme.dart';
import 'core/window/live_resize.dart';
import 'data/repositories/cover_paths.dart';
import 'features/goals/goal_notifications.dart';
import 'features/player/reader_dock.dart';
import 'features/support/report_outbox.dart';
import 'features/reader/page_numbers.dart';
import 'features/pro/paywall_screen.dart';
import 'providers.dart';

bool get _isDesktop =>
    !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

void main() {
  // Errors nobody awaited land in the diagnostic log (see core/log/).
  runZonedGuarded(_main, logZoneError);
}

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Diagnostics first, so startup problems are recorded too.
  installErrorCapture();
  await initLogFiles();
  TapProbe.rootNavigatorKey = rootNavigatorKey;
  TapProbe.instance.contextFields = () => {
    'dock': ReaderDock.instance.state.name,
  };
  installRuntimeDiagnostics();

  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['OpenDyslexic'], ofl);
  });
  // The bundled reading fonts, each under its own SIL OFL notice.
  LicenseRegistry.addLicense(() async* {
    for (final (family, file) in kReadingFontLicenses) {
      final ofl = await rootBundle.loadString('assets/fonts/licenses/$file');
      yield LicenseEntryWithLineBreaks([family], ofl);
    }
  });
  // The bundled hyphenation patterns (hyph-utf8), one notice per language.
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString(
      'assets/data/hyphenation_licenses.txt',
    );
    for (final notice in text.split('\n=====\n')) {
      yield LicenseEntryWithLineBreaks(const [
        'hyph-utf8 hyphenation patterns',
      ], notice.trim());
    }
  });

  // Native pdfium, used to render PDF cover thumbnails.
  pdfrxFlutterInitialize();

  if (_isDesktop) {
    // The Mac runner draws the content under a transparent titlebar (no
    // jump when full screen toggles); learn the inset to keep clear.
    if (Platform.isMacOS) await WindowChrome.init();
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      title: 'Ka-Chaow Reader',
      minimumSize: Size(420, 560),
      size: Size(1120, 760),
      center: true,
    );
    unawaited(
      windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      }),
    );
  }

  // Ka-Chaow Pro: the real paywall behind ProPaywall.ensure().
  ProPaywall.presenter = presentProPaywall;

  final prefs = await SharedPreferences.getInstance();
  await CoverPaths.init();
  // The learnt reading pace ("N min left") carries over between sessions.
  ReadingPace.defaultStore = PrefsReadingPaceStore(prefs);

  final container = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
  );
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const _WindowCanvasSync(
        child: WindowTitlebarInset(child: KaChowApp()),
      ),
    ),
  );
  // Issue reports written offline go out now and whenever the app returns.
  installReportRetry(container.read(reportOutboxProvider));
  // Goal / streak notifications, and opening their celebration on tap.
  installGoalNotifications(prefs);
}

/// Keeps the native window's background in the theme's canvas colour, so
/// a resize or the full-screen animation never flashes black or grey
/// around the Flutter view.
class _WindowCanvasSync extends ConsumerWidget {
  const _WindowCanvasSync({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (_isDesktop) {
      final themeId = ref.watch(settingsProvider.select((s) => s.themeId));
      unawaited(WindowChrome.setCanvasColor(KaTheme.forId(themeId).canvas));
    }
    return child;
  }
}
