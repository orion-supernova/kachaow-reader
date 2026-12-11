import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/log/tap_probe.dart';

void main() {
  group('summarizeHitPath', () {
    test('skips layout boxes, folds repeats and keeps six', () {
      final s = summarizeHitPath([
        'RenderParagraph',
        'RenderPadding',
        'RenderSemanticsGestureHandler',
        'RenderPointerListener',
        'RenderPointerListener',
        'RenderPointerListener',
        'RenderDecoratedBox',
        '_RenderInkFeatures',
        'RenderOffstage',
        'RenderIgnorePointer',
        'RenderFractionalTranslation',
        'RenderAbsorbPointer',
        'RenderStack',
        '_RenderTheater',
        'RenderView',
      ]);
      expect(s.take(6), [
        'RenderParagraph',
        'RenderSemanticsGestureHandler',
        'RenderPointerListener×3',
        'RenderOffstage',
        'RenderIgnorePointer',
        'RenderFractionalTranslation',
      ]);
      // Flagged layers past the cut still show after the ellipsis.
      expect(s.skip(6), ['…', 'RenderAbsorbPointer', '_RenderTheater']);
    });

    test('strips generics', () {
      expect(summarizeHitPath(['_RenderFoo<int>', 'RenderView']), [
        '_RenderFoo',
      ]);
    });
  });

  group('TapTracker', () {
    late DateTime now;
    late TapTracker tracker;
    var pointer = 0;

    setUp(() {
      now = DateTime(2026, 12, 12);
      tracker = TapTracker(clock: () => now);
    });

    TapEvent? tap({Offset at = const Offset(100, 200), double travel = 0}) {
      final p = ++pointer;
      tracker.handle(PointerDownEvent(pointer: p, position: at));
      if (travel > 0) {
        tracker.handle(
          PointerMoveEvent(pointer: p, position: at + Offset(travel, 0)),
        );
      }
      now = now.add(const Duration(milliseconds: 90));
      return tracker.handle(PointerUpEvent(pointer: p, position: at));
    }

    test('logs taps shortly after a navigation change', () {
      tracker.noteChange();
      final e = tap();
      expect(e?.reason, TapReason.afterNav);
      now = now.add(const Duration(seconds: 4));
      expect(tap(), isNull);
    });

    test('the third quiet tap in five seconds is a dead tap', () {
      expect(tap(), isNull);
      now = now.add(const Duration(seconds: 1));
      expect(tap(), isNull);
      now = now.add(const Duration(seconds: 1));
      final e = tap();
      expect(e?.reason, TapReason.dead);
      expect(e?.streak, 3);
      expect(tap()?.streak, 4);
    });

    test('a change between taps ends the streak', () {
      tap();
      tap();
      tracker.noteChange();
      now = now.add(const Duration(seconds: 4)); // past the nav window
      expect(tap(), isNull);
    });

    test('spread-out taps, drags and long presses are not taps', () {
      tap();
      now = now.add(const Duration(seconds: 6));
      tap();
      now = now.add(const Duration(seconds: 6));
      expect(tap(), isNull);
      expect(tap(travel: 40), isNull); // a drag
      final p = ++pointer;
      tracker.handle(PointerDownEvent(pointer: p));
      now = now.add(const Duration(seconds: 1));
      expect(tracker.handle(PointerUpEvent(pointer: p)), isNull);
    });

    test('reports at most the per-minute cap', () {
      tracker = TapTracker(clock: () => now, maxPerMinute: 2);
      tracker.noteChange();
      expect(tap(), isNotNull);
      expect(tap(), isNotNull);
      expect(tap(), isNull);
    });
  });

  testWidgets('owners name the route and the pointer blockers above a target', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>(debugLabel: 'dock7');
    await tester.pumpWidget(
      MaterialApp(
        home: Navigator(
          key: navKey,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => const Offstage(
              offstage: false,
              child: AbsorbPointer(child: Text('target')),
            ),
          ),
        ),
      ),
    );
    final target = tester.renderObject(find.text('target'));
    final owners = describeTapOwners(target);
    expect(owners, contains('Navigator(dock7)'));
    expect(owners, contains('route:MaterialPageRoute'));
    expect(owners, contains('AbsorbPointer'));
    expect(owners, isNot(contains('Offstage'))); // not switched on
    expect(
      owners.indexOf('Navigator(dock7)'),
      lessThan(owners.indexOf('AbsorbPointer')),
    );
  });
}
