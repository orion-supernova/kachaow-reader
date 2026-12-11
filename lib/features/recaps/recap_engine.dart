import 'dart:async';

import '../../models/token.dart';
import '../reader/reader_context.dart';
import 'recap_cache.dart';
import 'recap_channel.dart';
import 'recap_prompts.dart';
import 'recap_ranges.dart';

/// One recap to write.
class RecapRequest {
  const RecapRequest({
    required this.bookId,
    required this.bookTitle,
    required this.kind,
    required this.span,
    required this.tokens,
    required this.paragraphs,
    required this.language,
    required this.contextSize,
    this.chapterTitle,
    this.partial = false,
  });

  final String bookId;
  final String bookTitle;
  final RecapKind kind;

  /// What may be summarized: already clipped to what the reader has
  /// reached (see recap_ranges.dart). The engine never reads outside it.
  final TokenSpan span;
  final List<Token> tokens;
  final List<ParagraphSlice> paragraphs;
  final RecapLanguageOption language;

  /// The model's context window in tokens.
  final int contextSize;
  final String? chapterTitle;

  /// A chapter recap that stops where the reader is.
  final bool partial;
}

/// Progress of a recap, as the sheet shows it.
sealed class RecapUpdate {
  const RecapUpdate();
}

/// Reading the book in parts: [done] of [total] steps finished.
class RecapReading extends RecapUpdate {
  const RecapReading(this.done, this.total);
  final int done;
  final int total;
}

/// The final recap as it is being written.
class RecapWriting extends RecapUpdate {
  const RecapWriting(this.text);
  final String text;
}

class RecapDone extends RecapUpdate {
  const RecapDone(this.text, {required this.cached});
  final String text;

  /// Served from the cache, not written just now.
  final bool cached;
}

class RecapFailed extends RecapUpdate {
  const RecapFailed(this.failure);
  final RecapFailure failure;
}

/// Writes recaps with the on-device model, within its context window:
/// text that fits one request is summarized directly; longer text is cut
/// into chunks, each chunk summarized, the summaries merged level by level
/// until they fit, and the final recap written (streamed) from those.
/// Results and chunk summaries are cached per book and range.
class RecapEngine {
  RecapEngine({required this.model, required this.cache});

  final RecapModel model;
  final RecapCache cache;

  static int _ids = 0;
  String? _current;
  bool _cancelled = false;

  static const _chunkTokens = 220;
  static const _mergeTokens = 300;
  static const _finalTokens = 420;

  /// Stops the recap in flight (the stream then ends with
  /// [RecapFailure.cancelled]).
  void cancel() {
    _cancelled = true;
    final id = _current;
    if (id != null) model.cancel(id);
  }

  Stream<RecapUpdate> run(RecapRequest r, {bool useCache = true}) async* {
    _cancelled = false;
    final lang = r.language.code;
    final key = RecapCache.finalKey(r.kind, r.span, lang);
    if (useCache) {
      final hit = await cache.read(r.bookId, key);
      if (hit != null && hit.trim().isNotEmpty) {
        yield RecapDone(hit, cached: true);
        return;
      }
    }
    if (r.span.isEmpty) {
      yield const RecapFailed(RecapFailure.failed);
      return;
    }
    final updates = StreamController<RecapUpdate>();
    unawaited(
      _write(r, updates.add, useCache: useCache)
          .then((text) async {
            await cache.write(r.bookId, key, text);
            updates.add(RecapDone(text, cached: false));
          })
          .catchError((Object e) {
            updates.add(
              RecapFailed(
                _cancelled
                    ? RecapFailure.cancelled
                    : e is RecapException
                    ? e.failure
                    : RecapFailure.failed,
              ),
            );
          })
          .whenComplete(updates.close),
    );
    yield* updates.stream;
  }

  Future<String> _write(
    RecapRequest r,
    void Function(RecapUpdate) emit, {
    required bool useCache,
  }) async {
    final maxChars = maxChunkChars(r.contextSize);
    final chunks = chunkSpan(
      r.tokens,
      r.paragraphs,
      r.span,
      maxChars: maxChars,
    );
    if (chunks.isEmpty) throw const RecapException(RecapFailure.failed);
    if (chunks.length == 1) {
      emit(const RecapReading(0, 1));
      try {
        return await _final(r, emit, text: chunks.single.text);
      } on RecapException catch (e) {
        if (e.failure != RecapFailure.context) rethrow;
        // The estimate was off for this text: go the long way.
      }
    }
    // Hierarchical: chunk summaries, merged until they fit one request.
    var total = chunks.length + 1;
    var done = 0;
    emit(RecapReading(done, total));
    final summaries = <String>[];
    var blocked = 0;
    for (final chunk in chunks) {
      _check();
      try {
        summaries.addAll(
          await _summarizeChunk(r, chunk, maxChars, useCache: useCache),
        );
      } on RecapException catch (e) {
        // A passage the safety filters won't touch is left out rather than
        // sinking the whole recap.
        if (e.failure != RecapFailure.guardrail &&
            e.failure != RecapFailure.refusal) {
          rethrow;
        }
        blocked++;
      }
      emit(RecapReading(++done, total));
    }
    if (summaries.isEmpty) {
      throw RecapException(
        blocked > 0 ? RecapFailure.guardrail : RecapFailure.failed,
      );
    }
    var level = summaries;
    while (_joinedLength(level) > maxChars) {
      _check();
      final groups = groupForCombine(level, maxChars);
      if (groups.length >= level.length) {
        // Nothing merges any more (each summary is huge): keep the tail
        // that fits, nearest the reader's position.
        level = _tailThatFits(level, maxChars);
        break;
      }
      total += groups.where((g) => g.length > 1).length;
      emit(RecapReading(done, total));
      final next = <String>[];
      for (final g in groups) {
        _check();
        if (g.length == 1) {
          next.add(g.single);
          continue;
        }
        next.add(
          await _generate(
            r,
            prompt: mergePrompt(
              bookTitle: r.bookTitle,
              summaries: g,
              languageName: r.language.englishName,
            ),
            maxTokens: _mergeTokens,
          ),
        );
        emit(RecapReading(++done, total));
      }
      level = next;
    }
    _check();
    return _final(r, emit, summaries: level);
  }

  /// Summaries of one chunk: one, or several when the chunk turns out too
  /// long for the model and is split in halves.
  Future<List<String>> _summarizeChunk(
    RecapRequest r,
    RecapChunk chunk,
    int maxChars, {
    required bool useCache,
    int depth = 0,
  }) async {
    final key = RecapCache.chunkKey(chunk.span, r.language.code);
    if (useCache) {
      final hit = await cache.read(r.bookId, key);
      if (hit != null && hit.trim().isNotEmpty) return [hit];
    }
    try {
      final text = await _generate(
        r,
        prompt: chunkPrompt(
          bookTitle: r.bookTitle,
          text: chunk.text,
          languageName: r.language.englishName,
        ),
        maxTokens: _chunkTokens,
      );
      await cache.write(r.bookId, key, text);
      return [text];
    } on RecapException catch (e) {
      if (e.failure != RecapFailure.context || depth >= 3) rethrow;
      final half = (chunk.text.length / 2).ceil();
      final parts = chunkSpan(
        r.tokens,
        r.paragraphs,
        chunk.span,
        maxChars: half,
      );
      return [
        for (final p in parts)
          ...await _summarizeChunk(
            r,
            p,
            half,
            useCache: useCache,
            depth: depth + 1,
          ),
      ];
    }
  }

  Future<String> _final(
    RecapRequest r,
    void Function(RecapUpdate) emit, {
    String? text,
    List<String>? summaries,
  }) {
    return _generate(
      r,
      prompt: finalPrompt(
        kind: r.kind,
        bookTitle: r.bookTitle,
        chapterTitle: r.chapterTitle,
        languageName: r.language.englishName,
        partial: r.partial,
        text: text,
        summaries: summaries,
      ),
      maxTokens: _finalTokens,
      onPartial: (t) => emit(RecapWriting(t)),
    );
  }

  Future<String> _generate(
    RecapRequest r, {
    required String prompt,
    required int maxTokens,
    void Function(String)? onPartial,
  }) async {
    _check();
    final id = 'recap-${++_ids}';
    _current = id;
    try {
      final text = await model.generate(
        id: id,
        instructions: recapInstructions(r.language.englishName),
        prompt: prompt,
        maxTokens: maxTokens,
        onPartial: onPartial,
      );
      _check();
      if (text.trim().isEmpty) throw const RecapException(RecapFailure.failed);
      return text.trim();
    } finally {
      if (_current == id) _current = null;
    }
  }

  void _check() {
    if (_cancelled) throw const RecapException(RecapFailure.cancelled);
  }

  static int _joinedLength(List<String> items) =>
      items.fold<int>(0, (n, s) => n + s.length + 6);

  static List<String> _tailThatFits(List<String> items, int maxChars) {
    final out = <String>[];
    var size = 0;
    for (final s in items.reversed) {
      if (out.isNotEmpty && size + s.length + 6 > maxChars) break;
      out.insert(0, s.length > maxChars ? s.substring(0, maxChars) : s);
      size += s.length + 6;
    }
    return out;
  }
}
