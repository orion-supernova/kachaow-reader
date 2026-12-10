import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/notifications/notifications.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/goals/celebration.dart';
import 'package:kachaow_reader/features/goals/celebration_art.dart';
import 'package:kachaow_reader/features/goals/celebration_screen.dart';
import 'package:kachaow_reader/features/goals/goal_notifications.dart';
import 'package:kachaow_reader/features/goals/goal_providers.dart';
import 'package:kachaow_reader/features/goals/goal_toast.dart';
import 'package:kachaow_reader/features/goals/goal_wheel_picker.dart';
import 'package:kachaow_reader/features/goals/share_card.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNotifications implements AppNotifications {
  final shown = <(String, String, String?)>[];
  int permissionRequests = 0;

  @override
  Future<void> init() async {}

  @override
  Future<bool> isAllowed() async => true;

  @override
  Future<bool> hasAsked() async => permissionRequests > 0;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required AppNotificationChannel channel,
    String? payload,
  }) async => shown.add((title, body, payload));

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Future<String?> takeLaunchPayload() async => null;
}

DayTotal _today(int minutes) => DayTotal(
  dayKey: StatsRepository.dayKeyOf(DateTime.now()),
  seconds: minutes * 60,
  words: 0,
);

Celebration _goal({int minutes = 24, int streak = 3}) => Celebration(
  kind: CelebrationKind.dailyGoal,
  dayKey: StatsRepository.dayKeyOf(DateTime.now()),
  at: DateTime.now(),
  minutes: minutes,
  goalMinutes: 20,
  streak: streak,
);

void main() {
  late _FakeNotifications notifications;
  late SharedPreferences prefs;
  late StreamController<List<DayTotal>> totals;

  setUp(() async {
    notifications = _FakeNotifications();
    AppNotifications.instance = notifications;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    totals = StreamController<List<DayTotal>>.broadcast();
  });

  tearDown(() => totals.close());

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    bool reduceMotion = false,
    List<DayTotal> initial = const [],
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        dayTotalsProvider.overrideWith((ref) async* {
          yield initial;
          yield* totals.stream;
        }),
        booksProvider.overrideWith((ref) => Stream.value(const <Book>[])),
        ...extra,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.atelier),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  group('wheel picker', () {
    testWidgets('dragging picks a value; keys and semantics step it', (
      tester,
    ) async {
      var value = 20;
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => DailyGoalWheel(
                value: value,
                autofocus: true,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      );
      expect(find.text('min/day'), findsOneWidget);

      // Two rows up = two minutes more.
      await tester.drag(find.text('20'), const Offset(0, -92));
      await tester.pumpAndSettle();
      expect(value, 22);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(value, 23);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(value, 13);

      final semantics = tester.ensureSemantics();
      final node = tester.getSemantics(find.byType(KaWheelPicker));
      expect(node.value, '13 min/day');
      expect(node.label, 'Daily reading goal');
      tester.binding.performSemanticsAction(
        ui.SemanticsActionEvent(
          type: ui.SemanticsAction.increase,
          viewId: tester.view.viewId,
          nodeId: node.id,
        ),
      );
      await tester.pumpAndSettle();
      expect(value, 14);
      semantics.dispose();
    });

    testWidgets('clamps to its range', (tester) async {
      var value = kMinDailyGoal;
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => DailyGoalWheel(
                value: value,
                autofocus: true,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(value, kMinDailyGoal);
    });

    testWidgets('the goal sheet saves and asks for notifications once', (
      tester,
    ) async {
      final c = await pump(
        tester,
        Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Center(
              child: GestureDetector(
                onTap: () => showGoalPickerSheet(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Daily reading goal'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save goal'));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).dailyGoalMinutes, 16);
      expect(find.text('Daily reading goal'), findsNothing);
      expect(notifications.permissionRequests, 1);
    });
  });

  group('celebration screen', () {
    testWidgets('animates in, counts up, then adjusts the goal inline', (
      tester,
    ) async {
      final c = await pump(
        tester,
        CelebrationScreen(celebration: _goal()),
        initial: [_today(24)],
      );
      expect(find.text('Goal reached'), findsOneWidget);
      expect(find.text('DAILY GOAL'), findsOneWidget);
      // Mid-flight: confetti painting, the number still counting.
      await tester.pump(const Duration(milliseconds: 1400));
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ConfettiPainter,
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('24'), findsOneWidget);
      expect(find.text('minutes read today'), findsOneWidget);
      // After the moment, notification permission is asked (once).
      expect(notifications.permissionRequests, 1);

      await tester.tap(find.text('Adjust goal'));
      await tester.pumpAndSettle();
      expect(find.byType(KaWheelPicker), findsOneWidget);
      // From the default 15, five rows up.
      await tester.drag(find.byType(KaWheelPicker), const Offset(0, -46 * 5.0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(KaWheelPicker), findsNothing);
      expect(c.read(settingsProvider).dailyGoalMinutes, 20);
      expect(find.text('Goal saved: 20 min a day'), findsOneWidget);
    });

    testWidgets('reduced motion shows the moment at rest, no confetti', (
      tester,
    ) async {
      await pump(
        tester,
        CelebrationScreen(celebration: _goal()),
        initial: [_today(24)],
        reduceMotion: true,
      );
      await tester.pump();
      expect(find.text('24'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ConfettiPainter,
        ),
        findsNothing,
      );
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('streak milestone variant', (tester) async {
      await pump(
        tester,
        CelebrationScreen(
          celebration: Celebration(
            kind: CelebrationKind.streak,
            dayKey: StatsRepository.dayKeyOf(DateTime.now()),
            at: DateTime.now(),
            streak: 30,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('A month of reading'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.text('days in a row'), findsOneWidget);
    });

    testWidgets('Share renders a card image and hands it over', (
      tester,
    ) async {
      Uint8List? sent;
      String? text;
      await pump(
        tester,
        CelebrationScreen(celebration: _goal()),
        initial: [_today(24)],
        extra: [
          shareImageProvider.overrideWithValue((png, t, {origin}) async {
            sent = png;
            text = t;
          }),
        ],
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Share'));
      for (var i = 0; i < 20 && sent == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(sent, isNotNull);
      // PNG signature.
      expect(sent!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(text, contains('Goal reached'));
    });
  });

  testWidgets('share card renders at 1080×1350', (tester) async {
    await pump(tester, const SizedBox());
    final view = tester.view;
    final size = await tester.runAsync(() async {
      final png = await renderShareCard(
        const ShareCardData(
          kind: CelebrationKind.dailyGoal,
          eyebrow: 'Daily goal',
          headline: 'Goal reached',
          dateLabel: 'Jul 11',
          bookTitle: 'Dune',
          bookAuthor: 'Frank Herbert',
          stats: [('24', 'min today'), ('5', 'day streak')],
        ),
        ka: KaTheme.obsidian,
        view: view,
      );
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      return Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
    });
    expect(size, const Size(1080, 1350));
  });

  group('in-reader layer', () {
    Widget layer(ValueNotifier<int> position) => Scaffold(
      body: Stack(
        children: [
          const SizedBox.expand(),
          GoalCelebrationLayer(
            bookId: 'b1',
            bookTitle: 'Dune',
            position: position,
            length: 1000,
          ),
        ],
      ),
    );

    testWidgets('reaching the goal shows one toast, once a day', (
      tester,
    ) async {
      final position = ValueNotifier(100);
      addTearDown(position.dispose);
      final c = await pump(tester, layer(position), initial: [_today(5)]);
      c.read(settingsProvider.notifier).update(
        (s) => s.copyWith(dailyGoalMinutes: 15),
      );
      await tester.pump();
      expect(find.byType(GoalToast), findsNothing);

      totals.add([_today(15)]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Daily goal reached'), findsOneWidget);
      expect(find.text('15 min today · Tap to celebrate'), findsOneWidget);

      // More reading the same day: nothing new.
      totals.add([_today(25)]);
      await tester.pump();
      await tester.pump(GoalCelebrationLayer.showFor);
      await tester.pumpAndSettle();
      expect(find.byType(GoalToast), findsNothing);
      expect(c.read(celebrationsProvider), hasLength(1));
      expect(notifications.shown, isEmpty);
    });

    testWidgets('tapping the toast opens the celebration', (tester) async {
      final position = ValueNotifier(100);
      addTearDown(position.dispose);
      final c = await pump(tester, layer(position));
      c.read(settingsProvider.notifier).update(
        (s) => s.copyWith(dailyGoalMinutes: 10),
      );
      totals.add([_today(12)]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byType(GoalToast));
      await tester.pumpAndSettle();
      expect(find.byType(CelebrationScreen), findsOneWidget);
      expect(find.text('Goal reached'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('in the background it notifies instead', (tester) async {
      final position = ValueNotifier(100);
      addTearDown(position.dispose);
      final c = await pump(tester, layer(position));
      c.read(settingsProvider.notifier).update(
        (s) => s.copyWith(dailyGoalMinutes: 10),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      totals.add([_today(11)]);
      await tester.pump();
      expect(find.byType(GoalToast), findsNothing);
      expect(notifications.shown, hasLength(1));
      final (title, body, payload) = notifications.shown.single;
      expect(title, 'Daily goal reached');
      expect(body, '11 minutes of reading today. Nicely done.');
      final key = Celebration.keyFromPayload(payload!);
      expect(c.read(celebrationsProvider).single.key, key);
    });

    testWidgets('reaching the last page celebrates the book once', (
      tester,
    ) async {
      final position = ValueNotifier(100);
      addTearDown(position.dispose);
      final c = await pump(tester, layer(position));
      position.value = 999;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Book finished'), findsOneWidget);
      // Back and forth again: no second celebration.
      position.value = 500;
      position.value = 999;
      await tester.pump(GoalCelebrationLayer.showFor);
      await tester.pumpAndSettle();
      expect(
        c
            .read(celebrationsProvider)
            .where((x) => x.kind == CelebrationKind.bookFinished),
        hasLength(1),
      );
    });

    testWidgets('a book reopened at its end does not re-celebrate', (
      tester,
    ) async {
      final position = ValueNotifier(999);
      addTearDown(position.dispose);
      await pump(tester, layer(position));
      position.value = 998;
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(GoalToast), findsNothing);
    });
  });

  testWidgets('a notification payload opens its celebration', (tester) async {
    final c = _goal();
    CelebrationLedger(prefs).record(c);
    await pump(tester, const Scaffold(body: Text('home')));
    openCelebrationFromPayload(prefs, c.payload);
    await tester.pumpAndSettle();
    expect(find.byType(CelebrationScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    // Unknown payloads are ignored.
    openCelebrationFromPayload(prefs, '{"celebration":"goal:1"}');
    await tester.pumpAndSettle();
    expect(find.byType(CelebrationScreen), findsOneWidget);
  });
}
