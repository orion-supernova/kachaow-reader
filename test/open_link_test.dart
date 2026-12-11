import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/links/open_link.dart';
import 'package:kachaow_reader/features/pro/pro_config.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  group('opensExternally', () {
    test('web pages stay in the app', () {
      expect(opensExternally(Uri.parse(ProLinks.privacy)), isFalse);
      expect(opensExternally(Uri.parse(ProLinks.terms)), isFalse);
      expect(opensExternally(Uri.parse('http://example.com/help')), isFalse);
    });

    test('store pages, mail and other schemes go to the OS', () {
      expect(opensExternally(Uri.parse(ProLinks.appleManage)), isTrue);
      expect(opensExternally(Uri.parse(ProLinks.googleManage('p'))), isTrue);
      expect(opensExternally(Uri.parse('mailto:info@example.com')), isTrue);
      expect(opensExternally(Uri.parse('itms-apps://apps.apple.com')), isTrue);
    });
  });

  group('openLink', () {
    test('https opens in the in-app browser', () async {
      final calls = <LaunchMode>[];
      final ok = await openLink(
        Uri.parse(ProLinks.privacy),
        launch: (uri, mode) async {
          calls.add(mode);
          return true;
        },
      );
      expect(ok, isTrue);
      expect(calls, [LaunchMode.inAppBrowserView]);
    });

    test('falls back to the external browser when in-app fails', () async {
      final calls = <LaunchMode>[];
      final ok = await openLink(
        Uri.parse(ProLinks.terms),
        launch: (uri, mode) async {
          calls.add(mode);
          if (mode == LaunchMode.inAppBrowserView) throw Exception('no tab');
          return true;
        },
      );
      expect(ok, isTrue);
      expect(calls, [
        LaunchMode.inAppBrowserView,
        LaunchMode.externalApplication,
      ]);
    });

    test('a refused in-app launch also falls back', () async {
      final calls = <LaunchMode>[];
      await openLink(
        Uri.parse(ProLinks.terms),
        launch: (uri, mode) async {
          calls.add(mode);
          return mode == LaunchMode.externalApplication;
        },
      );
      expect(calls.last, LaunchMode.externalApplication);
    });

    test('subscription management goes straight to the store', () async {
      final calls = <LaunchMode>[];
      await openLink(
        Uri.parse(ProLinks.appleManage),
        launch: (uri, mode) async {
          calls.add(mode);
          return true;
        },
      );
      expect(calls, [LaunchMode.externalApplication]);
    });

    test('never throws; reports failure', () async {
      final ok = await openLink(
        Uri.parse(ProLinks.privacy),
        launch: (uri, mode) async => throw Exception('nothing'),
      );
      expect(ok, isFalse);
    });
  });
}
