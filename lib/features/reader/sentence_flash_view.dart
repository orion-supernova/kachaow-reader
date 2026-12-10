import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';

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
    for (var i = start; i <= end; i++) {
      spans.add(
        TextSpan(
          text: i == end ? tokens[i].text : '${tokens[i].text} ',
          style: i == index
              ? active
              : i < index
              ? read
              : base,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: LayoutBuilder(
        builder: (context, box) => Center(
          // A long sentence on a small phone scales down to fit the stage
          // rather than running off it (under the chrome, or the screen).
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              // A readable measure on wide screens.
              width: math.min(680, box.maxWidth),
              child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(children: spans),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
