import 'ask_context.dart';
import 'ask_models.dart';

/// Prompts for Ask. The on-device models get one self-contained request
/// per question (instructions + context + recent conversation + the
/// question); the cloud gets the same pieces and builds its own request
/// (server/convex/convex/lib/ask/handlers.ts keeps the same rules).

/// The three ready-made questions on an empty conversation.
enum AskQuickPrompt {
  summarizeSoFar,
  chapterPoints,
  explainRecent;

  /// A note for the model on what the (localized) question refers to.
  String get hint => switch (this) {
    summarizeSoFar =>
      'Summarize the whole book so far, from the earlier chapters to where '
          'the reader is now, in a short paragraph or a few bullet-like lines.',
    chapterPoints =>
      'List the main points of the current chapter so far, as 3 to 5 short '
          'lines starting with "• ".',
    explainRecent =>
      'Explain the last passage of the current chapter text, the part just '
          'before the reader’s position: what happens or what it means.',
  };
}

/// The standing instructions: spoiler safety first.
String askInstructions({required String title, String? author}) {
  final book = author == null || author.trim().isEmpty
      ? '"$title"'
      : '"$title" by $author';
  return 'You are a calm, friendly reading companion inside an e-reader app. '
      'The reader is partway through $book. '
      'You are given only the parts of the book the reader has reached, and '
      'that text stops exactly where the reader is. '
      'Never reveal, hint at or guess anything that happens after that point, '
      'even if you know this book. If asked about later events, say kindly '
      'that you only know the pages the reader has reached so far. '
      'Base your answers on the given text. If the answer is not in it, say '
      'so briefly instead of inventing details. '
      'Keep answers short and clear, a few sentences at most. Plain text, no '
      'markdown symbols, no headings. '
      'Answer in the same language as the reader’s question.';
}

/// The question as sent, with a quick prompt's note for the model.
String askQuestionText(String question, AskQuickPrompt? quick) =>
    quick == null ? question : '$question\n\n(${quick.hint})';

/// The recent conversation that fits [maxChars], oldest first; each answer
/// clipped so one long reply can't crowd out the rest.
List<AskMessage> askRecentHistory(List<AskMessage> history, int maxChars) {
  final out = <AskMessage>[];
  var size = 0;
  for (final m in history.reversed) {
    final text = m.text.length > 700 ? '${m.text.substring(0, 700)}…' : m.text;
    if (size + text.length + 12 > maxChars) break;
    out.insert(
      0,
      AskMessage(role: m.role, text: text, at: m.at, engine: m.engine),
    );
    size += text.length + 12;
  }
  return out;
}

/// The whole request for an on-device model.
String askPrompt({
  required AskContext context,
  required List<AskMessage> history,
  required String question,
}) {
  final b = StringBuffer()
    ..writeln("THE BOOK SO FAR (up to the reader's position):")
    ..writeln()
    ..writeln(
      context.isEmpty
          ? '(The reader has not read anything yet.)'
          : context.render(),
    )
    ..writeln();
  if (history.isNotEmpty) {
    b.writeln('THE CONVERSATION SO FAR:');
    for (final m in history) {
      b.writeln('${m.role == AskRole.reader ? 'Reader' : 'You'}: ${m.text}');
    }
    b.writeln();
  }
  b
    ..writeln("THE READER'S QUESTION:")
    ..write(question);
  return b.toString();
}
