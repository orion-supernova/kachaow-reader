// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_client.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_providers.dart';
import 'package:kachaow_reader/features/settings/voice_tiers/studio_devices_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _device(String id, String name, {bool current = false}) => {
  'id': id,
  'name': name,
  'lastSeenAt': '2026-12-10T12:00:00.000Z',
  'current': current,
};

void main() {
  group('TtsQuota', () {
    test('reads plan, tiers and minutes from the server', () {
      final q = TtsQuota.fromJson({
        'plan': 'lifetime',
        'tier': 'pro',
        'cloudAsk': {'limit': 0, 'used': 0, 'remaining': 0},
        'limit': 40000,
        'used': 4000,
        'remaining': 36000,
        'resetsAt': '2027-01-01T00:00:00.000Z',
        'charsPerMinute': 900,
        'tiers': [
          {'id': 'standard', 'weight': 1},
          {'id': 'premium', 'weight': 2},
        ],
      })!;
      expect(q.plan, ProPlan.lifetime);
      expect(q.tier, ProTier.pro);
      expect(q.cloudAsk!.limit, 0);
      expect(q.creditsLeft, 40);
      expect(q.minutesLeft(StudioVoiceTier.standard), 40);
      expect(q.minutesLeft(StudioVoiceTier.premium), 20);
      expect(q.minutesTotal(StudioVoiceTier.standard), 44);
    });

    test('header updates keep the plan and weights they lack', () {
      final full = TtsQuota.fromJson({
        'plan': 'subscription',
        'limit': 100000,
        'used': 0,
        'tiers': [
          {'id': 'premium', 'weight': 3},
        ],
      })!;
      final fromHeaders = TtsQuota.fromHeaders({
        'x-quota-limit': '100000',
        'x-quota-remaining': '27000',
      })!;
      final merged = fromHeaders.mergedWith(full);
      expect(merged.remaining, 27000);
      expect(merged.plan, ProPlan.subscription);
      expect(merged.minutesLeft(StudioVoiceTier.premium), 10);
    });
  });

  group('device errors', () {
    test('a 409 device_limit carries the devices', () {
      final e = ElevenLabsClient.errorFrom(
        409,
        jsonEncode({
          'error': {
            'code': 'device_limit',
            'message': 'x',
            'max': 5,
            'devices': [_device('a' * 32, 'Pixel 8')],
          },
        }),
      );
      expect(e.kind, ElevenLabsErrorKind.deviceLimit);
      expect(e.maxDevices, 5);
      expect(e.devices!.single.name, 'Pixel 8');
    });

    test('device_removed carries when it may rejoin', () {
      final e = ElevenLabsClient.errorFrom(
        403,
        jsonEncode({
          'error': {
            'code': 'device_removed',
            'message': 'x',
            'retryAt': '2027-01-10T12:00:00.000Z',
          },
        }),
      );
      expect(e.kind, ElevenLabsErrorKind.deviceRemoved);
      expect(e.retryAt, DateTime.utc(2027, 1, 10, 12));
    });

    test('the proxy headers carry the install id and an ASCII name', () async {
      final auth = ProxyAuth(
        baseUrl: Uri.parse('https://proxy.invalid'),
        appUserId: () async => 'rc',
        deviceId: () async => 'install-1234',
        deviceName: () async => 'Pixel 8 ✨',
      );
      final h = (await auth.headers())!;
      expect(h[TtsProxyConfig.deviceIdHeader], 'install-1234');
      expect(h[TtsProxyConfig.deviceNameHeader], 'Pixel 8 ');
    });
  });

  group('Your devices screen', () {
    late List<Map<String, Object?>> devices;
    late List<http.Request> requests;
    late bool allowRemove;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          elevenLabsAuthProvider.overrideWithValue(
            ProxyAuth(
              baseUrl: Uri.parse('https://proxy.invalid'),
              appUserId: () async => 'rc-user',
              deviceId: () async => 'install-0001',
            ),
          ),
          elevenLabsHttpProvider.overrideWithValue(
            MockClient((req) async {
              requests.add(req);
              if (req.url.path == '/devices') {
                return http.Response(
                  jsonEncode({'devices': devices, 'max': 5}),
                  200,
                );
              }
              if (req.url.path == '/devices/remove') {
                if (!allowRemove) {
                  return http.Response(
                    jsonEncode({
                      'error': {'code': 'device_not_allowed', 'message': 'x'},
                    }),
                    403,
                  );
                }
                final id = (jsonDecode(req.body) as Map)['id'];
                devices = devices.where((d) => d['id'] != id).toList();
                return http.Response(
                  jsonEncode({'devices': devices, 'max': 5}),
                  200,
                );
              }
              return http.Response('{}', 404);
            }),
          ),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
            builder: (context, child) => AppIconScope(
              icons: AppIconSet(c.read(settingsProvider).iconStyle),
              child: child!,
            ),
            home: const StudioDevicesScreen(),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    setUp(() {
      requests = [];
      allowRemove = true;
    });

    testWidgets('lists devices, marks this one, removes after confirming', (
      tester,
    ) async {
      devices = [
        _device('a' * 32, 'iPhone16,1', current: true),
        _device('b' * 32, 'Pixel 8'),
      ];
      await pump(tester);
      expect(find.text('iPhone16,1 · This device'), findsOneWidget);
      expect(find.text('Pixel 8'), findsOneWidget);
      expect(find.textContaining('up to 5 devices'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('remove-${'b' * 32}')));
      await tester.pumpAndSettle();
      expect(find.text('Remove Pixel 8?'), findsOneWidget);
      await tester.tap(find.text('Remove').last);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final remove = requests.singleWhere(
        (r) => r.url.path == '/devices/remove',
      );
      expect(jsonDecode(remove.body), {'id': 'b' * 32});
      expect(remove.headers[TtsProxyConfig.deviceIdHeader], 'install-0001');
      expect(find.text('Pixel 8'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a device that was turned away sees the list, not Remove', (
      tester,
    ) async {
      devices = [
        for (var i = 0; i < 5; i++) _device('$i' * 32, 'Phone $i'),
      ];
      await pump(tester);
      expect(find.text('Phone 0'), findsOneWidget);
      expect(find.byKey(const ValueKey('devices-full')), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      expect(
        find.text('Devices can be removed only from a device on this list.'),
        findsOneWidget,
      );
    });

    testWidgets('a refused removal explains who may remove', (tester) async {
      devices = [
        _device('a' * 32, 'iPhone16,1', current: true),
        _device('b' * 32, 'Pixel 8'),
      ];
      allowRemove = false;
      await pump(tester);
      await tester.tap(find.byKey(ValueKey('remove-${'b' * 32}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Devices can be removed only from a device on this list.'),
        findsOneWidget,
      );
      expect(find.text('Pixel 8'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
