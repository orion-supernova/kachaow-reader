/// The top-2000 English words (Norvig / Google Web Trillion Word Corpus).
/// Doubles as the plausibility dictionary for the dehyphenation pass.
class FrequencySet {
  FrequencySet(Iterable<String> words)
    : _words = {for (final w in words) w.trim().toLowerCase()}..remove('');

  factory FrequencySet.fromAssetText(String text) =>
      FrequencySet(text.split('\n'));

  factory FrequencySet.empty() => FrequencySet(const []);

  final Set<String> _words;

  bool contains(String word) => _words.contains(word);

  /// Checks the token's letter core (lowercased, punctuation stripped).
  bool containsToken(String token) {
    final core = token.toLowerCase().replaceAll(_nonLetter, '');
    return core.isNotEmpty && _words.contains(core);
  }

  static final RegExp _nonLetter = RegExp(r"[^a-zà-öø-ÿ']");

  int get length => _words.length;
}
