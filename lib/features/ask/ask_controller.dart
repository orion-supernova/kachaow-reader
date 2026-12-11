import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/db/app_database.dart' show Book;
import '../../models/token.dart';
import '../reader/paged/book_layout.dart';
import '../reader/reader_context.dart';
import '../recaps/recap_cache.dart';
import 'ask_context.dart';
import 'ask_engine.dart';
import 'ask_models.dart';
import 'ask_prompts.dart';
import 'ask_quota.dart';
import 'ask_tier.dart';

/// The book Ask talks about: what the reader screen already holds.
class AskBook {
  const AskBook({
    required this.id,
    required this.title,
    required this.tokens,
    required this.paragraphs,
    required this.chapters,
    this.author,
    this.language,
    this.cover,
  });

  final String id;
  final String title;
  final String? author;

  /// The language the book's file declares (BCP-47), if any.
  final String? language;
  final List<Token> tokens;
  final List<ParagraphSlice> paragraphs;
  final List<BookChapter> chapters;

  /// The library row, for the cover colours behind the sheet.
  final Book? cover;
}

/// Where the conversation stands.
enum AskPhase {
  /// Loading the conversation and checking the models.
  checking,

  /// Ready for a question.
  ready,

  /// Nothing can answer here ([AskController.blocker] says why).
  blocked,

  /// Waiting for the first words of an answer.
  thinking,

  /// The answer is streaming in ([AskController.streaming]).
  answering,
}

/// One book's Ask conversation: the messages, the answer being written,
/// the engine choice and the free allowance. The sheet listens to it.
class AskController extends ChangeNotifier {
  AskController({
    required this.book,
    required this.position,
    required this.native,
    required this.cloud,
    required this.store,
    required this.recaps,
    required this.quota,
    required this.tier,
  });

  final AskBook book;

  /// The reader's position now (exclusive): the context never reaches it.
  final int Function() position;
  final AskNativeModel native;
  final AskCloud cloud;
  final AskStoreLike store;
  final RecapCache recaps;
  final AskQuota quota;
  final AskTier Function() tier;

  static int _ids = 0;

  List<AskMessage> _messages = const [];
  List<AskMessage> get messages => _messages;

  AskPhase _phase = AskPhase.checking;
  AskPhase get phase => _phase;

  AskBlocker? _blocker;
  AskBlocker? get blocker => _blocker;

  String _streaming = '';

  /// The answer as written so far.
  String get streaming => _streaming;

  AskFailure? _failure;

  /// Why the last question got no answer (cleared by the next one).
  AskFailure? get failure => _failure;

  bool _outOfQuestions = false;

  /// A free reader asked past today's allowance.
  bool get outOfQuestions => _outOfQuestions;

  AskNativeAvailability _native = AskNativeAvailability.none;
  bool _cloudAvailable = false;
  String? _currentId;
  AskEngineKind? _currentEngine;
  bool _stopped = false;
  bool _disposed = false;
  AskQuickPrompt? _lastQuick;

  bool get busy => _phase == AskPhase.thinking || _phase == AskPhase.answering;

  /// Questions left today; null when unlimited.
  int? get remaining => quota.remaining(tier());

  void _set(VoidCallback change) {
    change();
    if (!_disposed) notifyListeners();
  }

  /// Loads the conversation and checks which models can answer.
  Future<void> start() async {
    final saved = await store.load(book.id);
    if (_disposed) return;
    _messages = saved;
    await refresh();
  }

  /// Checks the models again (after Settings, or "Check again").
  Future<void> refresh() async {
    if (busy) return;
    _set(() => _phase = AskPhase.checking);
    final native = await this.native.availability();
    final cloudOk = tier().cloud ? await cloud.available() : false;
    if (_disposed) return;
    _native = native;
    _cloudAvailable = cloudOk;
    final plan = planAskEngines(
      native: native,
      cloudAvailable: cloudOk,
      tier: tier(),
      idealChars: 0,
    );
    _set(() {
      _blocker = plan.blocker;
      _phase = plan.canAsk ? AskPhase.ready : AskPhase.blocked;
    });
  }

  /// Asks [question] (a quick prompt's localized text with [quick]).
  /// Returns false when nothing was sent.
  Future<bool> send(String question, {AskQuickPrompt? quick}) async {
    final q = question.trim();
    if (q.isEmpty || busy || _phase == AskPhase.checking) return false;
    if (!quota.canAsk(tier())) {
      _set(() => _outOfQuestions = true);
      return false;
    }
    final asked = AskMessage(role: AskRole.reader, text: q, at: DateTime.now());
    _set(() {
      _messages = [..._messages, asked];
      _failure = null;
      _outOfQuestions = false;
    });
    unawaited(store.save(book.id, _messages));
    _lastQuick = quick;
    return _answer(q, quick);
  }

  /// Asks the last unanswered question again.
  Future<bool> retry() async {
    if (busy || _messages.isEmpty || _messages.last.role != AskRole.reader) {
      return false;
    }
    if (!quota.canAsk(tier())) {
      _set(() => _outOfQuestions = true);
      return false;
    }
    _set(() => _failure = null);
    return _answer(_messages.last.text, _lastQuick);
  }

  Future<bool> _answer(String question, AskQuickPrompt? quick) async {
    _stopped = false;
    _set(() {
      _phase = AskPhase.thinking;
      _streaming = '';
    });
    final pos = position();
    var summaries = const <AskSummary>[];
    try {
      summaries = askSummariesFrom(
        await recaps.entries(book.id),
        position: pos,
      );
    } catch (_) {
      // Recaps are a bonus: without them earlier chapters come as text.
    }
    AskContext contextFor(AskEngineKind kind) => buildAskContext(
      tokens: book.tokens,
      paragraphs: book.paragraphs,
      chapters: book.chapters,
      position: pos,
      budgetChars: askContextBudget(kind, _contextTokens(kind)),
      summaries: summaries,
    );
    final probe = contextFor(AskEngineKind.onDevice);
    final plan = planAskEngines(
      native: _native,
      cloudAvailable: _cloudAvailable,
      tier: tier(),
      idealChars: probe.idealChars,
    );
    if (!plan.canAsk) {
      _set(() {
        _blocker = plan.blocker;
        _phase = AskPhase.blocked;
      });
      return false;
    }
    // Everything but the question just asked.
    final earlier = _messages.sublist(0, _messages.length - 1);
    final text = askQuestionText(question, quick);
    AskFailure failure = AskFailure.failed;
    for (final engine in plan.order) {
      if (_stopped || _disposed) break;
      final context = engine == AskEngineKind.onDevice
          ? probe
          : contextFor(engine);
      try {
        final answer = await _run(engine, context, earlier, text);
        if (_disposed) return false;
        if (answer.trim().isEmpty) throw const AskException(AskFailure.failed);
        await _finish(answer, engine);
        await quota.record();
        return true;
      } on AskException catch (e) {
        failure = e.failure;
        if (_stopped || e.failure == AskFailure.cancelled) {
          await _keepPartial();
          return false;
        }
        // An engine that failed before writing anything may hand over.
        if (e.failure.tryNext && _streaming.isEmpty) continue;
        break;
      }
    }
    if (_disposed) return false;
    _set(() {
      _failure = failure;
      _phase = AskPhase.ready;
      _streaming = '';
    });
    return false;
  }

  int _contextTokens(AskEngineKind kind) => switch (kind) {
    AskEngineKind.onDevice => _native.onDeviceContext,
    AskEngineKind.privateCloud => _native.privateCloudContext,
    AskEngineKind.cloud => 0,
  };

  Future<String> _run(
    AskEngineKind engine,
    AskContext context,
    List<AskMessage> earlier,
    String question,
  ) async {
    void onPartial(String t) {
      if (_disposed || _stopped || t.isEmpty) return;
      _set(() {
        _streaming = t;
        _phase = AskPhase.answering;
      });
    }

    _currentEngine = engine;
    if (engine == AskEngineKind.cloud) {
      return cloud.ask(
        AskCloudRequest(
          question: question,
          context: context.isEmpty ? '' : context.render(),
          title: book.title,
          author: book.author,
          history: askRecentHistory(earlier, 12000),
        ),
        onPartial: onPartial,
      );
    }
    final id = 'ask-${++_ids}';
    _currentId = id;
    try {
      return await native.generate(
        id: id,
        engine: engine,
        instructions: askInstructions(title: book.title, author: book.author),
        prompt: askPrompt(
          context: context,
          history: askRecentHistory(
            earlier,
            engine == AskEngineKind.onDevice ? 900 : 5000,
          ),
          question: question,
        ),
        maxTokens: engine == AskEngineKind.onDevice ? 450 : 800,
        onPartial: onPartial,
      );
    } finally {
      if (_currentId == id) _currentId = null;
    }
  }

  Future<void> _finish(String answer, AskEngineKind engine) async {
    final reply = AskMessage(
      role: AskRole.companion,
      text: answer.trim(),
      at: DateTime.now(),
      engine: engine,
    );
    _set(() {
      _messages = [..._messages, reply];
      _streaming = '';
      _phase = AskPhase.ready;
    });
    await store.save(book.id, _messages);
  }

  /// A stopped answer keeps what was written so far.
  Future<void> _keepPartial() async {
    final partial = _streaming.trim();
    if (partial.isNotEmpty) {
      await _finish('$partial…', _currentEngine ?? AskEngineKind.onDevice);
    } else {
      _set(() {
        _phase = AskPhase.ready;
        _streaming = '';
      });
    }
  }

  /// Stops the answer being written.
  void stop() {
    if (!busy) return;
    _stopped = true;
    final id = _currentId;
    if (id != null) native.cancel(id);
    if (_currentEngine == AskEngineKind.cloud) cloud.cancel();
  }

  /// Forgets this book's conversation.
  Future<void> clear() async {
    stop();
    _set(() {
      _messages = const [];
      _failure = null;
      _streaming = '';
    });
    await store.clear(book.id);
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    super.dispose();
  }
}

/// What the controller needs from storage ([AskStore] on the device; a
/// memory one in tests).
abstract class AskStoreLike {
  Future<List<AskMessage>> load(String bookId);
  Future<void> save(String bookId, List<AskMessage> messages);
  Future<void> clear(String bookId);
}
