/// Prompts and language choice for on-device recaps. Kept apart from the
/// engine so they can be tuned (and tested) without touching the flow.
///
/// Bump [kRecapPromptVersion] whenever a prompt changes meaning: cached
/// recaps from older prompts are then regenerated instead of reused.
const int kRecapPromptVersion = 1;

/// What a recap is for: the reopen card or a chapter.
enum RecapKind { previously, chapter }

/// A language the on-device model can write in.
class RecapLanguageOption {
  const RecapLanguageOption({
    required this.code,
    required this.name,
    required this.englishName,
  });

  /// ISO 639 language code ("en", "tr").
  final String code;

  /// The language's name in the app's own language, for the UI.
  final String name;

  /// Its English name, for the prompt.
  final String englishName;
}

/// The language a recap will be written in.
class RecapLanguageChoice {
  const RecapLanguageChoice({
    required this.option,
    required this.bookLanguage,
    required this.fellBack,
  });

  final RecapLanguageOption option;

  /// The book's own language code, when known.
  final String? bookLanguage;

  /// True when the book's language isn't one the model supports, so the
  /// recap is in another one (the UI says so).
  final bool fellBack;
}

/// The primary language subtag of a BCP-47 tag: "pt-BR" → "pt",
/// "tr_TR" → "tr"; null for empty or unknown tags.
String? primaryLanguage(String? tag) {
  if (tag == null) return null;
  final code = tag.trim().split(RegExp('[-_]')).first.toLowerCase();
  if (code.isEmpty || code == 'und' || code == 'mul') return null;
  // Norwegian Bokmål and Nynorsk both read as "no" to the model.
  if (code == 'nb' || code == 'nn') return 'no';
  return code;
}

/// Picks the recap language: the book's language when the model supports
/// it; otherwise the device's (then English, then whatever is supported),
/// marked as a fallback so the UI can say why.
RecapLanguageChoice pickRecapLanguage({
  required String? bookLanguage,
  required String deviceLanguage,
  required List<RecapLanguageOption> supported,
}) {
  final options = supported.isNotEmpty
      ? supported
      : const [
          RecapLanguageOption(
            code: 'en',
            name: 'English',
            englishName: 'English',
          ),
        ];
  RecapLanguageOption? find(String? code) {
    final c = primaryLanguage(code);
    if (c == null) return null;
    for (final o in options) {
      if (primaryLanguage(o.code) == c) return o;
    }
    return null;
  }

  final book = primaryLanguage(bookLanguage);
  final own = find(book);
  if (own != null) {
    return RecapLanguageChoice(
      option: own,
      bookLanguage: book,
      fellBack: false,
    );
  }
  final fallback = find(deviceLanguage) ?? find('en') ?? options.first;
  return RecapLanguageChoice(
    option: fallback,
    bookLanguage: book,
    // Unknown book language: nothing to apologise for.
    fellBack: book != null,
  );
}

/// The system instructions every recap request carries.
String recapInstructions(String languageName) =>
    'You help a reader remember a book they are reading. '
    'You summarize only the text you are given. '
    'Never guess, predict or mention anything that happens after it. '
    'Never add facts that are not in the text. '
    'Write plain prose: no headings, no lists, no markdown, no preamble. '
    'Always write in $languageName.';

/// A first-pass summary of one chunk of the book.
String chunkPrompt({
  required String bookTitle,
  required String text,
  required String languageName,
}) =>
    'Summarize this passage from the book "$bookTitle" in 3 to 5 sentences, '
    'in $languageName. Keep the names of people and places, and the key '
    'events in the order they happen.\n\n'
    'PASSAGE:\n$text';

/// Merges consecutive partial summaries into one (an intermediate level of
/// the hierarchy, when they don't fit one request together).
String mergePrompt({
  required String bookTitle,
  required List<String> summaries,
  required String languageName,
}) =>
    'These are summaries of consecutive parts of the book "$bookTitle", '
    'in reading order. Merge them into one summary of 4 to 6 sentences, '
    'in $languageName, keeping the order of events.\n\n'
    '${_numbered(summaries)}';

/// The answer the reader sees, from either the raw text (a short range) or
/// the partial summaries (a long one).
String finalPrompt({
  required RecapKind kind,
  required String bookTitle,
  required String? chapterTitle,
  required String languageName,
  bool partial = false,
  String? text,
  List<String>? summaries,
}) {
  final what = switch (kind) {
    RecapKind.previously =>
      'Write a short "previously" recap of 4 to 6 sentences, in '
          '$languageName, so a reader coming back to "$bookTitle" after a '
          'break remembers where the story is. End with where the text '
          'stops, without guessing what comes next.',
    RecapKind.chapter =>
      'Write a recap of ${chapterTitle == null ? 'this part' : 'the chapter "$chapterTitle"'} '
          'of "$bookTitle" in 5 to 7 sentences, in $languageName: who it '
          'is about and what happens${partial ? ', up to where the text '
                    'stops (the reader is still in the middle of it)' : ', and how it ends'}.',
  };
  if (summaries != null) {
    return '$what\n\nUse these summaries of its parts, in reading order:\n\n'
        '${_numbered(summaries)}';
  }
  return '$what\n\nTEXT:\n${text ?? ''}';
}

String _numbered(List<String> items) => [
  for (var i = 0; i < items.length; i++) '${i + 1}. ${items[i].trim()}',
].join('\n\n');
