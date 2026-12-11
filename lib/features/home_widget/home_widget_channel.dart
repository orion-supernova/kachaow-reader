import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'home_widget_link.dart';
import 'home_widget_snapshot.dart';

/// The native side of the home-screen widgets (`kachaow/home_widget`):
///
///  * `update` stores the snapshot where the widgets read it and asks the
///    system to redraw them (ios/Runner/HomeWidgetPlugin.swift,
///    android/…/HomeWidgetPlugin.kt);
///  * taps on a widget queue a link natively; Dart drains it with
///    `takePendingLink` once the app is ready and is nudged with
///    `linkAvailable` while running. A cold start and a tap while running
///    take the same path, like incoming files.
///
/// A plain channel rather than the home_widget package: the snapshot is
/// one JSON blob both platforms read as is, the cover thumbnail reuses the
/// shared App Group code (`ListenAppGroup`), and taps arrive through the same queue
/// pattern as books shared from other apps. The package would add its own
/// storage keys, a background callback engine and a URL scheme handler we
/// don't need.
class HomeWidgetChannel {
  HomeWidgetChannel({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('kachaow/home_widget') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'linkAvailable') _links.add(null);
    });
  }

  final MethodChannel _channel;
  final _links = StreamController<void>.broadcast();

  /// Fires when a widget tap has queued a link.
  Stream<void> get onLinkAvailable => _links.stream;

  /// Hands [snapshot] to the widgets. False where there are none (desktop,
  /// tests) or the write failed.
  Future<bool> update(HomeWidgetSnapshot snapshot) async {
    try {
      final ok = await _channel.invokeMethod<bool>('update', {
        'json': jsonEncode(snapshot.toJson()),
        'bookId': snapshot.book?.id,
        'coverPath': snapshot.book?.coverPath,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// The link of the latest widget tap not handled yet, if any.
  Future<HomeWidgetLink?> takePendingLink() async {
    try {
      final raw = await _channel.invokeMethod<String>('takePendingLink');
      return raw == null ? null : HomeWidgetLink.parse(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    _links.close();
  }
}
