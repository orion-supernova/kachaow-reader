import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../engine/rsvp_controller.dart';
import '../../models/token.dart';
import 'speech_engine.dart';
import 'tts_service.dart';

/// Drives audio-mode narration: speaks from the cursor to the end of its
/// sentence, follows word boundaries, advances on finish, and re-speaks
/// after external jumps.
///
/// Extracted from the reader widget so the whole advance loop is unit-
/// testable — a wrong-sentence regression here once shipped and survived
/// multiple fixes precisely because none of this could run under test.
///
/// Invariants this class maintains:
///  * Narration starts AT the cursor. Since word boundaries drag the cursor
///    along, pause/resume continues from the word that was cut off rather
///    than replaying the sentence.
///  * The advance target comes from the utterance that was actually SPOKEN
///    (`tokenIndices.last + 1`), never from the live cursor — progression is
///    strictly monotonic by construction.
///  * Word-boundary seeks land inside the spoken token range and never
///    trigger a restart; only seeks OUTSIDE the range (transport buttons,
///    scrubber, undo, remote commands) re-speak.
///  * Every utterance carries a requestId; events from superseded requests
///    are ignored.
///  * A speed change applies to the sentence being spoken, not just the
///    next one: engines that can retime live audio
///    ([LiveRateControl]) do so at once; otherwise the narrator
///    re-queues the rest of the sentence at the new rate exactly at the
///    next word boundary — the word just finished is not repeated and the
///    word about to start is not skipped.
///  * Engines that render their own audio ([UtterancePlanning]) get short
///    consecutive sentences of one paragraph as ONE utterance (better
///    intonation, no clipped three-word sentences). The rules above hold
///    unchanged: an utterance is still built from the cursor, and its
///    token range is what the advance and the seeks are measured against.
///  * Pausing after the voice has finished an utterance but before the
///    pause that follows it has played out resumes at the NEXT utterance,
///    not by repeating the last word.
class AudioNarrator {
  AudioNarrator({
    required this.controller,
    required this.engine,
    required this.isActive,
    required this.speechRate,
    required this.locale,
    this.onSentenceAdvanced,
    this.rateSettle = const Duration(milliseconds: 150),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now {
    _wordSub = engine.onWordBoundary.listen(_onWordBoundary);
    _finishSub = engine.onFinish.listen(_onFinish);
    _errorSub = engine.onError.listen(_onError);
    controller.currentIndex.addListener(_onCursorMoved);
    // WPM edits (the +/- buttons, settings) notify the controller; check
    // whether the narration rate moved.
    controller.addListener(_checkRate);
  }

  final RsvpController controller;
  final SpeechEngine engine;

  /// Sentences a [SpeechPrefetch] engine is asked to prepare ahead.
  static const prefetchDepth = 2;

  /// Whether the reader is currently in audio mode (settings are the
  /// reader's concern, not the narrator's).
  final bool Function() isActive;

  /// Engine-neutral speech rate (see `speechRateForWpm`; 0.5 = 175 WPM).
  /// Unclamped; the engines clamp to their own ranges. Read live: a change
  /// while speaking is applied to the current sentence (see class docs).
  final double Function() speechRate;

  /// A requeued rate change waits until the rate has been stable this long,
  /// so a burst of +/- taps restarts the voice once, not once per tap.
  final Duration rateSettle;
  final DateTime Function() _now;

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

  /// The rate the live utterance is playing at (null when idle).
  double? _spokenRate;

  /// A rate change waiting for the next word boundary, and when it was
  /// last edited (the settle clock).
  double? _pendingRate;
  DateTime? _pendingSince;
  bool _applyingLiveRate = false;

  /// True while the narrator itself moves the cursor (word boundaries).
  bool _selfSeek = false;

  /// The engine reported the end of the voice in the live utterance (only
  /// the trailing pause is left).
  bool _spokenThrough = false;

  bool get _groups {
    final eng = engine;
    return eng is UtterancePlanning &&
        (eng as UtterancePlanning).groupsShortSentences;
  }

  SpokenSentence _build(int index) => SpokenSentence.build(
    controller.tokens,
    index,
    groupShortSentences: _groups,
  );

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

    // Speak from the CURSOR to the end of its sentence — never from the
    // sentence start, or every pause/resume would replay words already
    // heard. (The historical same-sentence loop: passing a sentence ordinal
    // here anchored at whatever token sat at that position in the book.)
    final spoken = _build(controller.index);
    _current = spoken;
    _spokenThrough = false;

    await engine.prepare(locale());
    if (_activeRequestId != requestId || !controller.isPlaying) return;

    final rate = speechRate();
    _spokenRate = rate;
    _pendingRate = null;
    _pendingSince = null;
    final didSpeak = await engine.speak(
      text: spoken.text,
      rate: rate,
      requestId: requestId,
      breakAfter: spoken.breakAfter,
    );

    if (!didSpeak && _activeRequestId == requestId) {
      _invalidate();
      controller.pause();
      return;
    }
    if (didSpeak && _activeRequestId == requestId) _prefetchNext(spoken, rate);
  }

  /// Lets engines that synthesize audio ([SpeechPrefetch]) prepare the
  /// sentences that [_onFinish] will speak next, so they start without a
  /// gap. Looks [prefetchDepth] sentences ahead, one after another (a
  /// short sentence can finish before a cloud synthesis of the next one
  /// would). Texts are built exactly as [start] will build them.
  ///
  /// The look-ahead runs in order and stops as soon as the listener pauses,
  /// jumps or changes speed ([_invalidate] bumps [_prefetchEpoch]), so a
  /// metered cloud engine is never asked for sentences that will be thrown
  /// away. The next sentence's own [_prefetchNext] picks up from there.
  void _prefetchNext(SpokenSentence spoken, double rate) {
    final eng = engine;
    if (eng is! SpeechPrefetch || spoken.tokenIndices.isEmpty) return;
    // Two sentences ahead: a short sentence ("No.") plays for less time
    // than the next one takes to synthesize, so one-ahead still left gaps.
    var next = spoken.tokenIndices.last + 1;
    final upcomingList = <SpokenSentence>[];
    while (upcomingList.length < prefetchDepth && next < controller.length) {
      final upcoming = _build(next);
      if (upcoming.tokenIndices.isEmpty) break;
      if (upcoming.text.trim().isNotEmpty) upcomingList.add(upcoming);
      next = upcoming.tokenIndices.last + 1;
    }
    if (upcomingList.isEmpty) return;
    final epoch = _prefetchEpoch;
    unawaited(() async {
      for (final upcoming in upcomingList) {
        if (_prefetchEpoch != epoch) return;
        try {
          await (eng as SpeechPrefetch).prefetch(
            upcoming.text,
            rate,
            breakAfter: upcoming.breakAfter,
          );
        } catch (_) {}
      }
    }());
  }

  /// Bumped whenever queued look-ahead becomes stale (stop, jump, error).
  int _prefetchEpoch = 0;

  /// Stops speech and invalidates the live request (pause, mode exit).
  /// If the voice had already finished the utterance (only its trailing
  /// pause was left), the cursor moves on to the next one so a resume
  /// doesn't repeat the last word.
  void stop() {
    final spoken = _current;
    final through = _spokenThrough && spoken != null;
    engine.stop();
    _invalidate();
    if (through && spoken.tokenIndices.isNotEmpty) {
      final next = spoken.tokenIndices.last + 1;
      if (next < controller.length) {
        _selfSeek = true;
        try {
          controller.seekTo(next);
        } finally {
          _selfSeek = false;
        }
      }
    }
  }

  /// The speech rate may have moved without the controller noticing (the
  /// listening speed lives outside it): apply it like a speed change.
  void rateChanged() => _checkRate();

  /// The voice changed while speaking: cut the old voice off and carry on
  /// from the cursor with the new one. No-op when idle.
  void restartForNewVoice() {
    if (!_speaking || !isActive() || !controller.isPlaying) return;
    _restart();
  }

  /// Stops without the end-of-utterance advance (a re-speak from the
  /// cursor follows immediately).
  void _restart() {
    engine.stop();
    _invalidate();
    unawaited(start());
  }

  void _invalidate() {
    _requestSerial++;
    _prefetchEpoch++;
    _activeRequestId = null;
    _speaking = false;
    _current = null;
    _spokenThrough = false;
    _spokenRate = null;
    _pendingRate = null;
    _pendingSince = null;
  }

  /// Notices a rate edit while speaking. Live-retiming engines get it at
  /// once; for the rest it is parked until the next word boundary.
  void _checkRate() {
    if (!_speaking || !isActive() || !controller.isPlaying) return;
    final spokenRate = _spokenRate;
    if (spokenRate == null) return;
    final rate = speechRate();
    if ((rate - spokenRate).abs() < 1e-6) {
      // Back where it started (e.g. + then -): nothing to do.
      _pendingRate = null;
      _pendingSince = null;
      return;
    }
    if (_pendingRate != null && (rate - _pendingRate!).abs() < 1e-6) return;
    _pendingRate = rate;
    _pendingSince = _now();
    if (engine is LiveRateControl) unawaited(_applyLiveRate(rate));
  }

  Future<void> _applyLiveRate(double rate) async {
    if (_applyingLiveRate) return;
    _applyingLiveRate = true;
    final requestId = _activeRequestId;
    try {
      final applied = await trySetLiveRate(engine, rate);
      if (applied && requestId == _activeRequestId) {
        _spokenRate = rate;
        if (_pendingRate == rate) {
          _pendingRate = null;
          _pendingSince = null;
        }
      }
    } catch (_) {
      // Leave it pending: the boundary path re-queues instead.
    } finally {
      _applyingLiveRate = false;
    }
    // A newer edit that arrived while this one was in flight.
    final pending = _pendingRate;
    if (pending != null && pending != rate && requestId == _activeRequestId) {
      unawaited(_applyLiveRate(pending));
    }
  }

  void _onWordBoundary(TtsWordBoundary wb) {
    if (!isActive() || !controller.isPlaying) return;
    if (wb.requestId != _activeRequestId) return;
    final spoken = _current;
    if (spoken == null) return;
    // An end-of-voice marker (offset past the last word): the utterance has
    // been heard in full; only its pause is left.
    if (wb.start >= spoken.text.length) {
      _spokenThrough = true;
      return;
    }
    final token = spoken.findTokenIndexForCharOffset(wb.start);
    _selfSeek = true;
    try {
      controller.seekTo(token);
    } finally {
      _selfSeek = false;
    }
    _maybeRequeueForRate();
  }

  /// At a word boundary — the previous word is done, this one is just
  /// starting — re-speak the rest of the sentence from here at the new
  /// rate. Live-retiming engines never get here (their rate already
  /// matches), so this is the system-TTS path.
  void _maybeRequeueForRate() {
    final pending = _pendingRate;
    final since = _pendingSince;
    if (pending == null || since == null || _applyingLiveRate) return;
    // Re-read: the setting may have moved again since it was parked.
    final rate = speechRate();
    if (_spokenRate != null && (rate - _spokenRate!).abs() < 1e-6) {
      _pendingRate = null;
      _pendingSince = null;
      return;
    }
    if (_now().difference(since) < rateSettle) return;
    // The cursor already sits on the word that is starting; start() speaks
    // from the cursor.
    _restart();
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
  /// undo, remote next/previous, lock-screen 15 s skips): any cursor move
  /// the narrator didn't make itself re-speaks from the new spot — even
  /// one that lands inside the sentence being spoken (a 15 s rewind within
  /// a long sentence must still be heard again). Word-boundary seeks are
  /// flagged as the narrator's own; its advance runs while [_current] is
  /// null — neither triggers this.
  void _onCursorMoved() {
    if (_selfSeek) return;
    if (!isActive() || !controller.isPlaying) return;
    final spoken = _current;
    if (spoken == null || spoken.tokenIndices.isEmpty) return;
    _restart();
    onSentenceAdvanced?.call();
  }

  void dispose() {
    controller.removeListener(_checkRate);
    controller.currentIndex.removeListener(_onCursorMoved);
    _wordSub?.cancel();
    _finishSub?.cancel();
    _errorSub?.cancel();
    _invalidate();
  }
}

/// One utterance as handed to the TTS engine — a sentence (from the cursor
/// to its end), or, for engines that want it, a run of short sentences of
/// one paragraph — with the mapping from spoken character offsets back to
/// global token indices for the live highlight.
class SpokenSentence {
  final String text;
  final List<int> tokenIndices;
  final List<int> charStartOffsets;
  final List<int> charEndOffsets;

  /// What follows the utterance in the book (sets the pause after it).
  final SpeechBreak breakAfter;

  SpokenSentence({
    required this.text,
    required this.tokenIndices,
    required this.charStartOffsets,
    required this.charEndOffsets,
    this.breakAfter = SpeechBreak.sentence,
  });

  /// Sentences are joined while the utterance is shorter than this...
  static const int groupBelowChars = 90;

  /// ...and as long as the joined utterance stays within this.
  static const int groupMaxChars = 240;

  /// Builds the utterance running from [cursorIndex] — a TOKEN index into
  /// [allTokens], NOT a sentence ordinal — to the end of its sentence.
  ///
  /// Speech always starts AT the cursor, never at the sentence start: word
  /// boundaries walk the cursor along as the sentence is spoken, so a pause
  /// leaves it on the word being said and resuming picks up exactly there.
  /// Sentences are contiguous in the stream, so this walks forward from the
  /// cursor instead of scanning the whole book (books are large, and this
  /// runs once per utterance).
  ///
  /// With [groupShortSentences], while the utterance is short (under
  /// [groupBelowChars]) the next sentence joins it if it belongs to the
  /// same paragraph, isn't a heading, and the whole stays within
  /// [groupMaxChars]. The result depends only on the tokens and the
  /// cursor, so a prefetch built the same way matches.
  factory SpokenSentence.build(
    List<Token> allTokens,
    int cursorIndex, {
    bool groupShortSentences = false,
  }) {
    final first = cursorIndex.clamp(0, allTokens.length - 1);
    var last = _sentenceEnd(allTokens, first);
    if (groupShortSentences && !allTokens[first].isHeading) {
      var chars = _chars(allTokens, first, last);
      while (chars < groupBelowChars && last + 1 < allTokens.length) {
        final nextStart = last + 1;
        final next = allTokens[nextStart];
        final prev = allTokens[last];
        if (next.paragraphIndex != prev.paragraphIndex ||
            next.isParagraphStart ||
            next.isHeading ||
            next.hasSectionBreakBefore ||
            next.breaksLineBefore) {
          break;
        }
        final nextEnd = _sentenceEnd(allTokens, nextStart);
        final more = _chars(allTokens, nextStart, nextEnd) + 1;
        if (chars + more > groupMaxChars) break;
        chars += more;
        last = nextEnd;
      }
    }

    final buffer = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];
    final indices = <int>[];
    for (var i = first; i <= last; i++) {
      if (i > first) buffer.write(' ');
      starts.add(buffer.length);
      buffer.write(allTokens[i].text);
      ends.add(buffer.length);
      indices.add(i);
    }

    return SpokenSentence(
      text: buffer.toString(),
      tokenIndices: indices,
      charStartOffsets: starts,
      charEndOffsets: ends,
      breakAfter: _breakAfter(allTokens, last),
    );
  }

  static int _sentenceEnd(List<Token> tokens, int from) {
    final sentenceIndex = tokens[from].sentenceIndex;
    var last = from;
    while (last < tokens.length - 1 &&
        tokens[last + 1].sentenceIndex == sentenceIndex) {
      last++;
    }
    return last;
  }

  static int _chars(List<Token> tokens, int from, int to) {
    var n = 0;
    for (var i = from; i <= to; i++) {
      n += tokens[i].text.length + (i > from ? 1 : 0);
    }
    return n;
  }

  static SpeechBreak _breakAfter(List<Token> tokens, int last) {
    final token = tokens[last];
    if (token.isHeading) return SpeechBreak.heading;
    if (last + 1 >= tokens.length) return SpeechBreak.paragraph;
    final next = tokens[last + 1];
    if (next.hasSectionBreakBefore || next.isHeading) {
      return SpeechBreak.section;
    }
    if (next.paragraphIndex != token.paragraphIndex || next.isParagraphStart) {
      return SpeechBreak.paragraph;
    }
    return SpeechBreak.sentence;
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
