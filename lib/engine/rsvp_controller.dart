import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import '../models/token.dart';
import 'pacing.dart';
import 'rsvp_ticker.dart';
import 'speed_ramp.dart';

typedef RsvpTickerFactory = RsvpTicker Function(TickCallback onTick);

/// Drives Rapid Serial Visual Presentation: a vsync-locked accumulator
/// that advances through the token stream, honoring per-token pacing and a
/// resume speed ramp.
///
/// Timing is frame-quantized but *not* drift-prone: the leftover budget
/// carries across advances, so onset error averages out over any window.
/// The visible token is published through [currentIndex] (a lean
/// [ValueListenable]) so only the word painter repaints per word; playback
/// status changes notify listeners of the controller itself.
class RsvpController extends ChangeNotifier {
  RsvpController({
    required List<Token> tokens,
    required AppSettings settings,
    required RsvpTickerFactory tickerFactory,
    int startIndex = 0,
  }) : _tokens = tokens,
       _settings = settings,
       _pacing = PacingCalculator(settings),
       _index = startIndex.clamp(0, tokens.isEmpty ? 0 : tokens.length - 1) {
    _ticker = tickerFactory(_onTick);
    _currentIndex = ValueNotifier<int>(_index);
    _currentDurationMs = _tokens.isEmpty
        ? 0
        : _pacing.durationMillis(
            _tokens[_index],
            _settings.targetWpm.toDouble(),
          );
  }

  final List<Token> _tokens;
  AppSettings _settings;
  PacingCalculator _pacing;
  late final RsvpTicker _ticker;
  late final ValueNotifier<int> _currentIndex;

  int _index;
  bool _playing = false;
  bool _finished = false;

  Duration _lastElapsed = Duration.zero;
  double _budgetMs = 0;
  double _currentDurationMs = 0;

  SpeedRamp? _ramp;
  double _rampElapsedSec = 0;

  /// Invoked when the *user* changes settings through the controller (e.g. a
  /// WPM +/- press), so the host can write the change back to the persistent
  /// settings store. Not called for settings pushed in via [updateSettings]
  /// (which already come from that store), avoiding a feedback loop.
  void Function(AppSettings settings)? onUserSettingsChange;

  // ---- Public read surface -------------------------------------------

  /// The index of the currently displayed token. Listen to this for the
  /// word display; it fires exactly once per advance.
  ValueListenable<int> get currentIndex => _currentIndex;

  List<Token> get tokens => _tokens;
  int get index => _index;
  int get length => _tokens.length;
  bool get isPlaying => _playing;
  bool get isFinished => _finished;
  bool get isEmpty => _tokens.isEmpty;

  Token? get currentToken => _tokens.isEmpty ? null : _tokens[_index];

  double get progress => _tokens.length < 2 ? 0 : _index / (_tokens.length - 1);

  /// WPM currently in effect (drops during the resume ramp). Read this
  /// from a [currentIndex] listener for a live gauge.
  double get effectiveWpm {
    final ramp = _ramp;
    if (_playing && ramp != null && !ramp.isComplete(_rampElapsedSec)) {
      return ramp.wpmAt(_rampElapsedSec);
    }
    return _settings.targetWpm.toDouble();
  }

  AppSettings get settings => _settings;

  // ---- Playback controls ---------------------------------------------

  void play() {
    if (_tokens.isEmpty || _playing) return;
    // Resume ramp: rewind a few words and ease back up to speed.
    if (_finished) {
      _finished = false;
    } else {
      if (_settings.readingMode != ReaderMode.audio) {
        _index = (_index - _settings.lookbackWords).clamp(0, _tokens.length - 1);
        _currentIndex.value = _index;
      }
    }
    if (_settings.readingMode == ReaderMode.audio) {
      _playing = true;
      notifyListeners();
      return;
    }
    _ramp = SpeedRamp(
      targetWpm: _settings.targetWpm.toDouble(),
      rampSeconds: _settings.rampSeconds,
    );
    _rampElapsedSec = 0;
    _budgetMs = 0;
    _lastElapsed = Duration.zero;
    _currentDurationMs = _pacing.durationMillis(
      _tokens[_index],
      effectiveWpmAtRampStart(),
    );
    _playing = true;
    _ticker.start();
    notifyListeners();
  }

  double effectiveWpmAtRampStart() =>
      _ramp?.wpmAt(0) ?? _settings.targetWpm.toDouble();

  void pause() {
    if (!_playing) return;
    _playing = false;
    _ticker.stop();
    _budgetMs = 0;
    _ramp = null;
    notifyListeners();
  }

  void toggle() => _playing ? pause() : play();

  /// Jump to an absolute token index (scrubbing / resume).
  void seekTo(int index) {
    if (_tokens.isEmpty) return;
    _index = index.clamp(0, _tokens.length - 1);
    _finished = false;
    _budgetMs = 0;
    _currentDurationMs = _pacing.durationMillis(_tokens[_index], effectiveWpm);
    _currentIndex.value = _index;
  }

  /// Rewind to the first token of the current sentence (or the previous
  /// sentence if already at the start of this one).
  void rewindSentence() {
    if (_tokens.isEmpty) return;
    final current = _tokens[_index];
    var target = _index - current.indexInSentence;
    if (target == _index && target > 0) {
      // Already at a sentence start: step to the previous sentence start.
      final prev = _tokens[target - 1];
      target = (target - 1) - prev.indexInSentence;
    }
    seekTo(target);
  }

  /// Skip to the first token of the next sentence.
  void skipSentence() {
    if (_tokens.isEmpty) return;
    final current = _tokens[_index];
    final target = _index + (current.sentenceLength - current.indexInSentence);
    seekTo(target);
  }

  void adjustWpm(int delta) => setTargetWpm(_settings.targetWpm + delta);

  void setTargetWpm(int wpm) {
    final clamped = wpm.clamp(50, 1500);
    if (clamped == _settings.targetWpm) return;
    final next = _settings.copyWith(targetWpm: clamped);
    updateSettings(next);
    // Write-through so the persisted settings stay the single source of truth
    // (otherwise a later settings change would revert the WPM).
    onUserSettingsChange?.call(next);
  }

  /// Applies new settings live; pacing recomputes without touching the
  /// position.
  void updateSettings(AppSettings settings) {
    _settings = settings;
    _pacing = PacingCalculator(settings);
    final ramp = _ramp;
    if (ramp != null) {
      _ramp = SpeedRamp(
        targetWpm: settings.targetWpm.toDouble(),
        rampSeconds: settings.rampSeconds,
      );
      // The new ramp eases from its own start; carrying the old elapsed
      // time over would skip part (or all) of the ease.
      _rampElapsedSec = 0;
    }
    if (_tokens.isNotEmpty) {
      _currentDurationMs = _pacing.durationMillis(
        _tokens[_index],
        effectiveWpm,
      );
    }
    notifyListeners();
  }

  // ---- Frame loop -----------------------------------------------------

  void _onTick(Duration elapsed) {
    if (_settings.readingMode == ReaderMode.audio) return;
    final dt = elapsed - _lastElapsed;
    _lastElapsed = elapsed;
    if (dt <= Duration.zero) return;
    _accumulate(dt.inMicroseconds / 1000.0);
  }

  /// Advances playback by [dtMs] of wall-clock time. Exposed for tests so
  /// the frame loop can be exercised deterministically without a vsync.
  @visibleForTesting
  void debugAccumulate(double dtMs) => _accumulate(dtMs);

  void _accumulate(double dtMs) {
    if (!_playing) return;
    final ramp = _ramp;
    if (ramp != null) {
      _rampElapsedSec += dtMs / 1000.0;
      if (ramp.isComplete(_rampElapsedSec)) _ramp = null;
    }

    _budgetMs += dtMs;
    var guard = 0;
    while (_playing && _budgetMs >= _currentDurationMs) {
      _budgetMs -= _currentDurationMs; // carry the remainder — no drift
      if (!_advance()) break;
      // Cap catch-up after a long stall (e.g. app was backgrounded) so we
      // don't fast-forward through a chunk of text.
      if (++guard >= 4) {
        _budgetMs = 0;
        break;
      }
    }
  }

  /// Moves to the next token; returns false at the end of the stream.
  bool _advance() {
    if (_index >= _tokens.length - 1) {
      _playing = false;
      _finished = true;
      _ticker.stop();
      notifyListeners();
      return false;
    }
    _index++;
    _currentDurationMs = _pacing.durationMillis(_tokens[_index], effectiveWpm);
    _currentIndex.value = _index;
    return true;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _currentIndex.dispose();
    super.dispose();
  }
}
