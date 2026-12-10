import 'dart:async';
import 'dart:math' as math;

import '../constants.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The desktop window's chrome, as the macOS runner reports it.
///
/// The Mac window draws its content under a transparent titlebar (see
/// `macos/Runner/MainFlutterWindow.swift`), so entering or leaving full
/// screen never shifts the content by the titlebar's height. In exchange
/// the app keeps a constant [titlebarInset] clear at the top for the
/// traffic lights — in full screen too, so nothing moves when it toggles.
///
/// On other platforms nothing is reported: the inset stays 0 and
/// [liveResize] stays false.
class WindowChrome {
  WindowChrome._();

  static const MethodChannel _channel = MethodChannel('kachaow/window');

  /// Height kept clear at the top of the window for the titlebar (logical
  /// pixels). 0 until [init] hears from the runner.
  static final ValueNotifier<double> titlebarInset = ValueNotifier(0);

  /// True from the start of a live resize or full-screen transition until
  /// it ends. Layout decisions that would flip mid-animation (a sidebar
  /// breakpoint, a grid's column count) can hold still while it is set.
  static final ValueNotifier<bool> liveResize = ValueNotifier(false);

  static Color? _canvas;

  /// Clears [liveResize] should the end of a transition never be reported
  /// (AppKit has no notification for a full-screen attempt that failed).
  static Timer? _liveResizeFallback;

  /// Connects to the macOS runner. Safe to call on any platform.
  static Future<void> init() async {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'liveResize':
          final active = call.arguments == true;
          liveResize.value = active;
          _liveResizeFallback?.cancel();
          if (active) {
            _liveResizeFallback = Timer(
              const Duration(seconds: 3),
              () => liveResize.value = false,
            );
          }
        case 'titlebarInset':
          titlebarInset.value = (call.arguments as num).toDouble();
      }
    });
    try {
      final inset = await _channel.invokeMethod<num>('titlebarInset');
      titlebarInset.value = inset?.toDouble() ?? 0;
    } on MissingPluginException {
      // Not the macOS runner.
    }
  }

  /// Paints the window behind the Flutter view in the app's canvas colour,
  /// so a resize or the full-screen animation never flashes another
  /// colour (the view's default is black, the window's system grey).
  static Future<void> setCanvasColor(Color color) async {
    if (color == _canvas) return;
    _canvas = color;
    try {
      await _channel.invokeMethod<void>('setCanvasColor', color.toARGB32());
    } on MissingPluginException {
      // Not the macOS runner.
    }
  }
}

/// Adds [WindowChrome.titlebarInset] to the top safe-area padding below
/// it, so every [SafeArea], app bar and `MediaQuery.paddingOf` keeps the
/// traffic lights clear. Wrap it above the app (the root [View] provides
/// the [MediaQuery] that `MaterialApp` uses).
class WindowTitlebarInset extends StatelessWidget {
  const WindowTitlebarInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: WindowChrome.titlebarInset,
      child: child,
      builder: (context, inset, child) {
        if (inset <= 0) return child!;
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(
            padding: data.padding.copyWith(
              top: math.max(data.padding.top, inset),
            ),
            viewPadding: data.viewPadding.copyWith(
              top: math.max(data.viewPadding.top, inset),
            ),
          ),
          child: child!,
        );
      },
    );
  }
}

/// A width breakpoint that doesn't flicker: once on one side it stays
/// there until the width is [hysteresis] past the line, and it holds still
/// entirely while [resolve] is told the window is mid-resize.
///
/// ```dart
/// final _desktop = StableBreakpoint(kDesktopBreakpoint);
/// // in build:
/// final isDesktop = _desktop.resolve(
///   MediaQuery.sizeOf(context).width,
///   frozen: WindowChrome.liveResize.value,
/// );
/// ```
class StableBreakpoint {
  StableBreakpoint(this.breakpoint, {this.hysteresis = 32});

  final double breakpoint;
  final double hysteresis;
  bool? _above;

  /// Whether [width] counts as at or above the breakpoint.
  bool resolve(double width, {bool frozen = false}) {
    final above = _above;
    if (above == null) return _above = width >= breakpoint;
    if (frozen) return above;
    final half = hysteresis / 2;
    if (above && width < breakpoint - half) return _above = false;
    if (!above && width >= breakpoint + half) return _above = true;
    return above;
  }
}

/// The app-wide phone/desktop split, shared by the shell and the library
/// so both flip together, with hysteresis and frozen during a live resize.
final StableBreakpoint desktopLayoutBreakpoint = StableBreakpoint(
  kDesktopBreakpoint,
);

/// Whether [context] should use the desktop (sidebar) layout.
bool isDesktopLayout(BuildContext context) => desktopLayoutBreakpoint.resolve(
  MediaQuery.sizeOf(context).width,
  frozen: WindowChrome.liveResize.value,
);
