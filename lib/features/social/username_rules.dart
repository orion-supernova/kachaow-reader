/// The username shape rules, mirrored from the server
/// (server/convex/convex/lib/social/username.ts) so the editor can answer
/// instantly while typing. The server stays the authority: it also checks
/// the reserved and profanity lists, and it alone claims.
abstract final class UsernameRules {
  static const min = 3;
  static const max = 20;

  /// Strips a leading `@` and surrounding spaces; Turkish ı / İ become i / I.
  static String displayForm(String input) => input
      .trim()
      .replaceFirst(RegExp(r'^@+'), '')
      .replaceAll('ı', 'i')
      .replaceAll('İ', 'I');

  /// Locale-independent lower case with the Turkish I family folded first.
  static String normalize(String input) =>
      displayForm(input).replaceAll(RegExp('[İIı]'), 'i').toLowerCase();

  /// The first shape rule [input] breaks (server reason codes), or null.
  static String? shapeProblem(String input) {
    final n = normalize(input);
    if (n.length < min) return 'too_short';
    if (n.length > max) return 'too_long';
    if (!RegExp(r'^[a-z0-9._]+$').hasMatch(n)) return 'invalid_chars';
    if (n.startsWith('.') || n.endsWith('.')) return 'dot_edge';
    if (n.contains('..')) return 'dot_double';
    return null;
  }
}
