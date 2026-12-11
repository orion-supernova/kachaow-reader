import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/token.dart';
import '../../providers.dart';

/// The words around where a reader stopped: what they last read
/// ([before], ending just before their position) and the words that wait
/// for them ([after], from their position to the end of that sentence).
class LeftOffPassage {
  const LeftOffPassage({
    required this.before,
    required this.after,
    required this.truncatedStart,
  });

  final String before;
  final String after;

  /// The passage starts mid-sentence (show a leading ellipsis).
  final bool truncatedStart;

  bool get isEmpty => before.trim().isEmpty && after.trim().isEmpty;
}

/// Most words shown before the stopping point.
const int _maxBefore = 34;

/// Most words shown after it.
const int _maxAfter = 16;

/// The passage at [position] in [tokens]: from the start of the sentence
/// before the reader's (when theirs has barely begun) up to [position],
/// then on to the end of their sentence. Headings are skipped: a passage is
/// prose.
LeftOffPassage? passageAt(List<Token> tokens, int position) {
  if (tokens.isEmpty) return null;
  final at = position.clamp(0, tokens.length - 1);
  bool heading(int i) => tokens[i].flags & TokenFlags.heading != 0;
  bool endsSentence(int i) => tokens[i].flags & TokenFlags.sentenceEnd != 0;

  // Back to the start of the current sentence.
  var start = at;
  while (start > 0 && !endsSentence(start - 1) && !heading(start - 1)) {
    start--;
  }
  // Barely into it: take the previous sentence too, for context.
  if (at - start < 8 && start > 0 && !heading(start - 1)) {
    var s = start - 1;
    while (s > 0 && !endsSentence(s - 1) && !heading(s - 1)) {
      s--;
    }
    start = s;
  }
  var truncated = false;
  if (at - start > _maxBefore) {
    start = at - _maxBefore;
    truncated = true;
  }
  var end = at;
  while (end < tokens.length - 1 &&
      !endsSentence(end) &&
      !heading(end + 1) &&
      end - at < _maxAfter) {
    end++;
  }
  String join(int from, int to) => [
    for (var i = from; i < to; i++)
      if (!heading(i)) tokens[i].text,
  ].join(' ');
  final passage = LeftOffPassage(
    before: join(start, at),
    after: join(at, end + 1),
    truncatedStart: truncated,
  );
  return passage.isEmpty ? null : passage;
}

/// The passage where the reader of book `id` stopped at token `position`,
/// read from the book's token cache (null when it can't be read: the
/// spread then shows the title in its place).
final leftOffPassageProvider = FutureProvider.autoDispose
    .family<LeftOffPassage?, (String, int)>((ref, key) async {
      final (id, position) = key;
      try {
        final tokens = await ref.read(tokenCacheStoreProvider).read(id);
        return passageAt(tokens, position);
      } catch (_) {
        return null;
      }
    });
