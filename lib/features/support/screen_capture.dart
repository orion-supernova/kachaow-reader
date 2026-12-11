import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/log/logger.dart';
import 'screenshot_compress.dart';

/// The boundary around the whole app (set in `KaChowApp`'s builder), so
/// "Report an issue" can offer a picture of the screen the reader was on.
final GlobalKey appScreenKey = GlobalKey(debugLabel: 'appScreen');

/// The app's current screen as a report-ready JPEG, or null when it can't
/// be captured (no boundary, or it hasn't painted yet).
Future<Uint8List?> captureAppScreen() async {
  final boundary = appScreenKey.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary || !boundary.attached) return null;
  try {
    final view = appScreenKey.currentContext!;
    final dpr = View.of(view).devicePixelRatio;
    final ui.Image image = await boundary.toImage(
      pixelRatio: math.min(dpr, 2.0),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final (w, h) = (image.width, image.height);
    image.dispose();
    if (data == null) return null;
    return await compressRgba(data.buffer.asUint8List(), w, h);
  } catch (error) {
    Log.w('report', 'screen capture failed', {'error': error.runtimeType});
    return null;
  }
}
