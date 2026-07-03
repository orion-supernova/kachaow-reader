import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import 'reader_context.dart';

/// Dimmed lines of surrounding text above and below the RSVP word, giving
/// spatial orientation that plain RSVP lacks ("isolation load"). Rebuilds
/// only when the sentence changes, not every word.
class GhostContext extends StatelessWidget {
  const GhostContext({
    super.key,
    required this.tokens,
    required this.sentenceIndex,
    required this.settings,
    required this.above,
  });

  final List<Token> tokens;
  final int sentenceIndex;
  final AppSettings settings;

  /// Whether this instance renders the line(s) above (previous sentence)
  /// or below (next sentence) the word.
  final bool above;

  @override
  Widget build(BuildContext context) {
    if (settings.ghostLines <= 0) return const SizedBox(height: 24);
    final ka = KaTheme.of(context);
    final targetSentence = above ? sentenceIndex - 1 : sentenceIndex + 1;
    final text = ReaderContext.sentenceText(tokens, targetSentence);
    final style = TextStyle(
      fontFamily: kSerifFamily,
      fontSize: settings.readingFontSize * 0.34,
      color: ka.ghostInk,
      height: 1.3,
    );

    return SizedBox(
      height: 24,
      child: text.isEmpty
          ? null
          : ShaderMask(
              shaderCallback: (rect) => LinearGradient(
                begin: above ? Alignment.bottomCenter : Alignment.topCenter,
                end: above ? Alignment.topCenter : Alignment.bottomCenter,
                colors: [ka.ghostInk, ka.ghostInk.withValues(alpha: 0)],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: style,
                ),
              ),
            ),
    );
  }
}
