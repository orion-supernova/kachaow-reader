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
import 'data/repositories/cover_paths.dart';
import 'providers.dart';

bool get _isDesktop =>
    !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['OpenDyslexic'], ofl);
  });

  // Native pdfium, used to render PDF cover thumbnails.
  pdfrxFlutterInitialize();

  if (_isDesktop) {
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

  final prefs = await SharedPreferences.getInstance();
  await CoverPaths.init();

  runApp(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: const KaChowApp(),
    ),
  );
}
