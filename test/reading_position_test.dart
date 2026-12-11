// The owner's phone report: in Guided (and the Ka-Chaow "Book" view), the
// sentence being read sat under the status bar, a red bar ran the whole
// height of the screen, the last lines were cut at the home indicator,
// and a "Position changed · Undo" pill appeared mid-reading. These pin
// every reading surface to the safe area of a 390×844 iPhone (59 / 34)
// and the current line to a comfortable height — in full screen too.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/book_typography.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/sentence_flash_view.dart';
import 'package:kachaow_reader/features/reader/sentence_window.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

import 'helpers/reader_harness.dart';

late AppLocalizations l10n;

/// Paragraphs of 300 words: each runs well past a phone screen.
final _longBook = harnessTokens(chapters: 2, paragraphs: 4, words: 300);

RsvpController _cursor(WidgetTester tester) =>
    tester.widget<GuidedBookView>(find.byType(GuidedBookView)).controller;

dynamic _guided(WidgetTester tester) =>
    tester.state(find.byType(GuidedBookView));

/// Whether the "Position changed · Undo" pill is up (1) or gone (0). It
/// leaves the tree once it has faded out.
double _undoOpacity(WidgetTester tester) =>
    find.text(l10n.jumpedPosition).evaluate().isEmpty ? 0 : 1;

Future<void> _play(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 100)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The current line: below the header band, in the upper-middle of the
/// visible page, and its sentence's rule no taller than the sentence.
void _expectComfortable(WidgetTester tester) {
  final view = tester.getRect(find.byType(GuidedBookView));
  expect(view.top, kPhoneInsets.top, reason: 'clear of the status bar');
  expect(view.bottom, kPhone.height - kPhoneInsets.bottom);
  final line = _guided(tester).debugActiveLine() as Rect;
  expect(
    line.top,
    greaterThanOrEqualTo(kBookHeaderBand),
    reason: 'not under the running head or the status bar',
  );
  expect(
    line.bottom,
    lessThanOrEqualTo(view.height * kGuidedFollowBottom + 1),
    reason: 'in the upper half, where the eye rests',
  );
  final (rule, paragraph) = _guided(tester).debugRule() as (Rect, double);
  expect(rule.top, greaterThanOrEqualTo(view.top + kBookHeaderBand - 40));
  expect(
    rule.height,
    lessThan(paragraph / 2),
    reason: 'the rule marks the sentence, not the whole paragraph',
  );
  expect(rule.height, lessThan(view.height / 2));
}

void main() {
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  for (final fullscreen in [false, true]) {
    final label = fullscreen ? ' (full screen)' : '';
    testWidgets('Guided keeps the current line comfortably placed while it '
        'plays through a page-tall paragraph$label', (tester) async {
      await pumpHarnessReader(
        tester,
        tokens: _longBook,
        startToken: 420,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.book,
          targetWpm: 600,
          fullscreenHintSeen: true,
        ),
      );
      if (fullscreen) {
        await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
        await settleFrames(tester);
      }
      _expectComfortable(tester);
      final c = _cursor(tester);
      // Play: tap the page (in full screen the first tap lifts the veil).
      await tester.tapAt(const Offset(195, 300));
      await tester.pump();
      if (!c.isPlaying) {
        await tester.tapAt(const Offset(195, 300));
        await tester.pump();
      }
      expect(c.isPlaying, isTrue);
      final from = c.index;
      // ~25 lines of reading at 600 wpm: the line must have been followed.
      for (var i = 0; i < 4; i++) {
        await _play(tester, const Duration(seconds: 4));
        _expectComfortable(tester);
        expect(
          _undoOpacity(tester),
          0,
          reason: 'following the reading is not a jump',
        );
      }
      expect(c.index, greaterThan(from + 100));
      c.pause();
      await settleFrames(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tap on the paragraph being read resumes; it never rewinds '
      'or offers an undo', (tester) async {
    await pumpHarnessReader(
      tester,
      tokens: _longBook,
      startToken: 480,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
        fullscreenHintSeen: true,
      ),
    );
    final c = _cursor(tester);
    expect(c.isPlaying, isFalse);
    final line = _guided(tester).debugActiveLine() as Rect;
    final view = tester.getRect(find.byType(GuidedBookView));
    // Right on the line being read, inside its (screen-filling) paragraph.
    await tester.tapAt(Offset(195, view.top + line.center.dy));
    await tester.pump();
    expect(c.isPlaying, isTrue, reason: 'the tap plays');
    expect(c.index, greaterThanOrEqualTo(480), reason: 'no rewind');
    await tester.pump(const Duration(milliseconds: 300));
    expect(_undoOpacity(tester), 0);
    c.pause();
    await settleFrames(tester);
  });

  testWidgets('a tap on another paragraph is a genuine jump, with undo', (
    tester,
  ) async {
    await pumpHarnessReader(
      tester,
      startToken: 200,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
        fullscreenHintSeen: true,
      ),
    );
    final c = _cursor(tester);
    final view = tester.getRect(find.byType(GuidedBookView));
    final line = _guided(tester).debugActiveLine() as Rect;
    expect(line.top, greaterThan(kBookHeaderBand + 120));
    // Near the top of the page: an earlier paragraph.
    await tester.tapAt(Offset(195, view.top + kBookHeaderBand + 12));
    await settleFrames(tester);
    expect(c.index, lessThan(200));
    expect(_undoOpacity(tester), 1);
  });

  for (final (name, tweak) in <(String, AppSettings Function(AppSettings))>[
    (
      'Read · scroll',
      (s) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: PageTurnStyle.scroll,
      ),
    ),
    (
      'Guided',
      (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
      ),
    ),
  ]) {
    for (final fullscreen in [false, true]) {
      testWidgets('$name lays its text inside the safe area'
          '${fullscreen ? ' (full screen)' : ''}', (tester) async {
        await pumpHarnessReader(
          tester,
          startToken: 300,
          tweak: (s) => tweak(s).copyWith(fullscreenHintSeen: true),
        );
        if (fullscreen) {
          await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
          await settleFrames(tester);
        }
        final list = tester.getRect(find.byType(ListView));
        expect(list.top, greaterThanOrEqualTo(kPhoneInsets.top));
        expect(
          list.bottom,
          lessThanOrEqualTo(kPhone.height - kPhoneInsets.bottom),
        );
        if (name == 'Read · scroll') {
          final scroll = tester.state(find.byType(NormalBookView)) as dynamic;
          final (_, y) = scroll.debugReadingLine() as (int, double);
          expect(
            y,
            greaterThanOrEqualTo(kPhoneInsets.top + kBookHeaderBand - 0.5),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final size in [kPhone, const Size(320, 568)]) {
    testWidgets('a long sentence flash fits a ${size.width.round()}pt '
        'phone', (tester) async {
      // One 120-word sentence.
      final tokens = Tokenizer(FrequencySet(const ['the'])).tokenize([
        RawBlock(
          '${[for (var w = 0; w < 120; w++) 'extraordinary$w'].join(' ')}.',
        ),
      ]);
      await pumpHarnessReader(
        tester,
        tokens: tokens,
        size: size,
        insets: size == kPhone ? kPhoneInsets : const EdgeInsets.only(top: 20),
        startToken: 10,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.sentence,
          fullscreenHintSeen: true,
        ),
      );
      final stage = tester.getRect(find.byType(SentenceFlashView));
      // Too long to shrink legibly: a window onto the sentence that
      // follows the current word (the text inside it scrolls and is
      // clipped to it), or else the whole sentence, scaled down.
      final window = find.byType(SentenceWindow);
      final text = tester.getRect(
        window.evaluate().isNotEmpty
            ? window
            : find.descendant(
                of: find.byType(SentenceFlashView),
                matching: find.byType(RichText),
              ),
      );
      expect(text.top, greaterThanOrEqualTo(stage.top));
      expect(text.bottom, lessThanOrEqualTo(stage.bottom));
      expect(tester.takeException(), isNull);
    });
  }
}
