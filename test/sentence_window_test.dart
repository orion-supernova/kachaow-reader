// The Listen card and the sentence flash keep the word being read in view,
// however long the sentence, however big the text, whatever the window.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/sentence_window.dart';

const _words = 90;

/// A long sentence with word [focus] marked, and its character range.
(TextSpan, TextRange) _sentence(int focus) {
  final spans = <TextSpan>[];
  var offset = 0;
  var range = TextRange.empty;
  for (var i = 0; i < _words; i++) {
    final word = 'word$i';
    if (i == focus) range = TextRange(start: offset, end: offset + word.length);
    final text = i == _words - 1 ? word : '$word ';
    offset += text.length;
    spans.add(
      TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 16.5,
          height: 1.5,
          color: i == focus ? const Color(0xFFFF0000) : const Color(0xFF000000),
        ),
      ),
    );
  }
  return (TextSpan(children: spans), range);
}

Future<void> _pump(
  WidgetTester tester, {
  required int focus,
  required Size box,
  double scale = 1,
  int? maxLines,
}) async {
  final (text, range) = _sentence(focus);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints.loose(box),
            child: SentenceWindow(text: text, focus: range, maxLines: maxLines),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The focus word's rect on screen, and the window's visible rect.
(Rect, Rect) _focusAndWindow(WidgetTester tester, int focus) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(
      of: find.byType(SentenceWindow),
      matching: find.byType(RichText),
    ),
  );
  final (_, range) = _sentence(focus);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: range.start, extentOffset: range.end),
  );
  final local = boxes.first.toRect();
  final word = MatrixUtils.transformRect(paragraph.getTransformTo(null), local);
  final window = tester.getRect(find.byType(SentenceWindow));
  return (word, window);
}

void main() {
  for (final (name, box, scale) in [
    ('iPhone SE card', const Size(287, 130), 1.0),
    ('huge text', const Size(287, 200), 2.4),
    ('landscape, one line of room', const Size(560, 30), 1.0),
    ('iPad', const Size(560, 500), 1.0),
  ]) {
    testWidgets('$name: every word of a long sentence is shown in turn', (
      tester,
    ) async {
      for (var focus = 0; focus < _words; focus += 3) {
        await _pump(tester, focus: focus, box: box, scale: scale, maxLines: 6);
        final (word, window) = _focusAndWindow(tester, focus);
        expect(
          window.contains(word.center),
          isTrue,
          reason: 'word $focus at $word, window $window',
        );
        expect(window.height, lessThanOrEqualTo(box.height + 0.5));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the window keeps one height through the sentence', (
    tester,
  ) async {
    final heights = <double>{};
    for (var focus = 0; focus < _words; focus += 7) {
      await _pump(tester, focus: focus, box: const Size(287, 130));
      heights.add(tester.getSize(find.byType(SentenceWindow)).height);
    }
    expect(heights, hasLength(1));
  });

  testWidgets('a sentence that fits is laid out whole, unclipped', (
    tester,
  ) async {
    await _pump(tester, focus: 3, box: const Size(2000, 400));
    expect(find.byType(ShaderMask), findsNothing);
  });
}
