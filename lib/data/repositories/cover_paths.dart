import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

/// Resolves stored cover references to files on disk.
///
/// The books table stores only the cover's *file name*; the directory is
/// resolved fresh at every launch because the app container's absolute path
/// is not stable — iOS moves the container to a new UUID on every app
/// update, which orphans any stored absolute path (covers vanished after a
/// TestFlight update). Legacy rows that still hold a full path are repaired
/// transparently by resolving just their basename.
class CoverPaths {
  static String? _dir;

  /// Resolves and creates the covers directory. Called once at startup;
  /// a no-op on web, where covers aren't stored.
  static Future<void> init() async {
    if (kIsWeb) return;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}covers');
    await dir.create(recursive: true);
    _dir = dir.path;
  }

  /// The absolute path for a stored cover reference (a file name, or a
  /// legacy absolute path), or null when there is no cover or [init] hasn't
  /// run (web, tests).
  static String? resolve(String? stored) {
    final dir = _dir;
    if (stored == null || stored.isEmpty || dir == null) return null;
    final name = stored.split(RegExp(r'[/\\]')).last;
    return '$dir${Platform.pathSeparator}$name';
  }
}
