import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../engine/rsvp_controller.dart';
import '../../models/token.dart';
import 'speech_engine.dart';
import 'tts_service.dart';

/// Drives audio-mode narration: speaks the sentence at the cursor, follows
/// word boundaries, advances on finish, and re-speaks after external jumps.
///
/// Extracted from the reader widget so the whole advance loop is unit-
/// testable — a wrong-sentence regression here once shipped and survived
/// multiple fixes precisely because none of this could run under test.
///
/// Invariants this class maintains:
///  * The advance target comes from the sentence that was actually SPOKEN
///    (`tokenIndices.last + 1`), never from the live cursor — progression is
///    strictly monotonic by construction.
///  * Word-boundary seeks land inside the spoken sentence's token range and
///    never trigger a restart; only seeks OUTSIDE the range (transport
///    buttons, scrubber, undo, remote commands) re-speak.
///  * Every utterance carries a requestId; events from superseded requests
///    are ignored.
class AudioNarrator {
  AudioNarrator({
    required this.controller,
    required this.engine,
    required this.isActive,
    required this.speechRate,
    required this.locale,
    this.onSentenceAdvanced,
  }) {
    _wordSub = engine.onWordBoundary.listen(_onWordBoundary);
    _finishSub = engine.onFinish.listen(_onFinish);
    _errorSub = engine.onError.listen(_onError);
    controller.currentIndex.addListener(_onCursorMoved);
  }

  final RsvpController controller;
  final SpeechEngine engine;

  /// Whether the reader is currently in audio mode (settings are the
  /// reader's concern, not the narrator's).
  final bool Function() isActive;

  /// TTS rate (unclamped; the narrator clamps to the engine's range).
  final double Function() speechRate;

  /// BCP-47-ish locale code for the voice.
  final String Function() locale;

  /// Fired whenever the narrator moved the cursor to a new sentence (for
  /// the lock-screen position readout).
  final VoidCallback? onSentenceAdvanced;

  StreamSubscription? _wordSub;
  StreamSubscription? _finishSub;
  StreamSubscription? _errorSub;

  SpokenSentence? _current;
  bool _speaking = false;
  int _requestSerial = 0;
  int? _activeRequestId;

  /// The sentence currently being narrated, if any (visible for tests).
  @visibleForTesting
  SpokenSentence? get currentSentence => _current;

  /// Speaks the sentence under the cursor. No-op while a request is live.
  Future<void> start() async {
    if (_speaking) return;
    if (controller.currentToken == null) return;

    final requestId = ++_requestSerial;
    _activeRequestId = requestId;
    _speaking = true;

    // Anchor at the CURSOR TOKEN. (The historical same-sentence loop:
    // passing token.sentenceIndex — a sentence ordinal — anchored at
    // whatever token sat at that position near the start of the book.)
    final spoken = SpokenSentence.build(controller.tokens, controller.index);
    _current = spoken;

    await engine.prepare(locale());
    if (_activeRequestId != requestId || !controller.isPlaying) return;

    final didSpeak = await engine.speak(
      text: spoken.text,
      rate: speechRate().clamp(0.1, 2.5),
      requestId: requestId,
    );

    if (!didSpeak && _activeRequestId == requestId) {
      _invalidate();
      controller.pause();
    }
  }

  /// Stops speech and invalidates the live request (pause, mode exit).
  void stop() {
    engine.stop();
    _invalidate();
  }

  void _invalidate() {
    _requestSerial++;
    _activeRequestId = null;
    _speaking = false;
    _current = null;
  }

  void _onWordBoundary(TtsWordBoundary wb) {
    if (!isActive() || !controller.isPlaying) return;
    if (wb.requestId != _activeRequestId) return;
    final spoken = _current;
    if (spoken != null) {
      controller.seekTo(spoken.findTokenIndexForCharOffset(wb.start));
    }
  }

  void _onFinish(int? requestId) {
    if (!isActive() || !controller.isPlaying) return;
    if (requestId != _activeRequestId) return;

    final spoken = _current;
    _speaking = false;
    _current = null;
    _activeRequestId = null;

    // Advance past the sentence that was actually spoken — not from the
    // live cursor, which word boundaries may have left anywhere.
    final nextIndex = (spoken != null && spoken.tokenIndices.isNotEmpty)
        ? spoken.tokenIndices.last + 1
        : controller.index + 1;
    if (nextIndex < controller.length) {
      // _current is null here, so the cursor listener below knows this seek
      // is the narrator's own advance and must not restart speech.
      controller.seekTo(nextIndex);
      start();
    } else {
      // Finished the book.
      controller.pause();
      controller.seekTo(controller.length - 1);
    }
    onSentenceAdvanced?.call();
  }

  void _onError(String _) {
    _invalidate();
    controller.pause();
  }

  /// Detects EXTERNAL jumps while narrating (transport buttons, scrubber,
  /// undo, remote next/previous): any cursor position outside the spoken
  /// sentence's token range re-speaks from the new spot. Word-boundary
  /// seeks stay inside the range; the narrator's own advance runs while
  /// [_current] is null — neither triggers this.
  void _onCursorMoved() {
    if (!isActive() || !controller.isPlaying) return;
    final spoken = _current;
    if (spoken == null || spoken.tokenIndices.isEmpty) return;
    final i = controller.index;
    if (i >= spoken.tokenIndices.first && i <= spoken.tokenIndices.last) {
      return;
    }
    stop();
    start();
    onSentenceAdvanced?.call();
  }

  void dispose() {
    controller.currentIndex.removeListener(_onCursorMoved);
    _wordSub?.cancel();
    _finishSub?.cancel();
    _errorSub?.cancel();
    _invalidate();
  }
}

/// One sentence as handed to the TTS engine, with the mapping from spoken
/// character offsets back to global token indices for the live highlight.
class SpokenSentence {
  final String text;
  final List<int> tokenIndices;
  final List<int> charStartOffsets;
  final List<int> charEndOffsets;

  SpokenSentence({
    required this.text,
    required this.tokenIndices,
    required this.charStartOffsets,
    required this.charEndOffsets,
  });

  /// Builds the sentence around [anchorIndex] — a TOKEN index into
  /// [allTokens], NOT a sentence ordinal. Sentences are contiguous in the
  /// stream, so this walks outward from the anchor instead of scanning the
  /// whole book (this runs once per spoken sentence, and books are large).
  factory SpokenSentence.build(List<Token> allTokens, int anchorIndex) {
    final anchor = anchorIndex.clamp(0, allTokens.length - 1);
    final sentenceIndex = allTokens[anchor].sentenceIndex;
    var first = anchor;
    while (first > 0 && allTokens[first - 1].sentenceIndex == sentenceIndex) {
      first--;
    }
    var last = anchor;
    while (last < allTokens.length - 1 &&
        allTokens[last + 1].sentenceIndex == sentenceIndex) {
      last++;
    }
    final sentenceTokens = <Token>[
      for (var i = first; i <= last; i++) allTokens[i],
    ];
    final sentenceGlobalIndices = <int>[for (var i = first; i <= last; i++) i];

    final buffer = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];

    for (int i = 0; i < sentenceTokens.length; i++) {
      if (i > 0) buffer.write(' ');
      final start = buffer.length;
      buffer.write(sentenceTokens[i].text);
      final end = buffer.length;
      starts.add(start);
      ends.add(end);
    }

    return SpokenSentence(
      text: buffer.toString(),
      tokenIndices: sentenceGlobalIndices,
      charStartOffsets: starts,
      charEndOffsets: ends,
    );
  }

  int findTokenIndexForCharOffset(int offset) {
    for (int i = 0; i < charStartOffsets.length; i++) {
      if (offset >= charStartOffsets[i] && offset <= charEndOffsets[i]) {
        return tokenIndices[i];
      }
    }
    if (tokenIndices.isEmpty) return 0;
    for (int i = 0; i < charStartOffsets.length; i++) {
      if (offset < charStartOffsets[i]) {
        return tokenIndices[i];
      }
    }
    return tokenIndices.last;
  }
}
