import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import 'sentence_window.dart';

/// The smallest a sentence is scaled down to fit the stage before it is
/// shown as a window that follows the current word instead.
const double kMinSentenceScale = 0.7;

/// Sentence-at-a-time RSVP: the whole current sentence is shown as wrapped
/// text, with the word currently under the pace cursor emphasized in the
/// accent colour. The controller still advances token-by-token, so the
/// sentence dwells for the sum of its word durations before the next one
/// appears — letting the reader take it in as a phrase rather than a strobe
/// of single words.
class SentenceFlashView extends StatelessWidget {
  const SentenceFlashView({
    super.key,
    required this.tokens,
    required this.currentIndex,
    required this.settings,
  });

  final List<Token> tokens;
  final int currentIndex;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    if (tokens.isEmpty) return const SizedBox.expand();

    final index = currentIndex.clamp(0, tokens.length - 1);
    final sentenceIndex = tokens[index].sentenceIndex;

    // Bounds of the current sentence within the stream.
    var start = index;
    while (start > 0 && tokens[start - 1].sentenceIndex == sentenceIndex) {
      start--;
    }
    var end = index;
    while (end < tokens.length - 1 &&
        tokens[end + 1].sentenceIndex == sentenceIndex) {
      end++;
    }

    final base = readingTextStyle(
      settings.readingFont,
      size: settings.readingFontSize * 0.62,
      color: ka.inkMuted,
      weight: FontWeight.w400,
      height: 1.5,
    );
    // Only the colour changes on the active word — never the weight — so the
    // sentence never reflows or shifts words to a new line as it advances.
    final active = base.copyWith(color: ka.accent);
    // Words already flashed settle to full ink; those to come wait in the
    // muted tone, so the sentence reads as a line being travelled.
    final read = base.copyWith(color: ka.readerInk);

    final spans = <TextSpan>[];
    var offset = 0;
    var focus = TextRange.empty;
    for (var i = start; i <= end; i++) {
      final text = i == end ? tokens[i].text : '${tokens[i].text} ';
      if (i == index) {
        focus = TextRange(start: offset, end: offset + tokens[i].text.length);
      }
      offset += text.length;
      spans.add(
        TextSpan(
          text: text,
          style: i == index
              ? active
              : i < index
              ? read
              : base,
        ),
      );
    }

    final sentence = TextSpan(children: spans);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: LayoutBuilder(
        builder: (context, box) {
          // A readable measure on wide screens.
          final width = math.min(680.0, box.maxWidth);
          if (!width.isFinite || !box.maxHeight.isFinite) {
            return Center(
              child: RichText(textAlign: TextAlign.center, text: sentence),
            );
          }
          final painter = TextPainter(
            text: sentence,
            textAlign: TextAlign.center,
            textDirection: Directionality.of(context),
          )..layout(maxWidth: width);
          final height = painter.height;
          painter.dispose();
          // A long sentence on a small phone scales down to fit the stage
          // rather than running off it (under the chrome, or the screen) —
          // but only so far: past that it would be too small to read, so
          // it keeps its size and shows the lines around the current word,
          // following it down the sentence.
          if (height * kMinSentenceScale <= box.maxHeight) {
            return Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: width,
                  child: RichText(textAlign: TextAlign.center, text: sentence),
                ),
              ),
            );
          }
          return Center(
            child: SizedBox(
              width: width,
              child: SentenceWindow(
                text: sentence,
                focus: focus,
                textScaler: TextScaler.noScaling,
              ),
            ),
          );
        },
      ),
    );
  }
}
