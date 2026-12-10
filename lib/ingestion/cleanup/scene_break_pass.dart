import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Turns ornament-only blocks — "* * *", "***", "⁂", "❦", "~", "#", a lone
/// dash — into a [RawBlock.breakBefore] flag on the next real block, so
/// the reader can draw its own scene-break marker instead of flashing
/// asterisks as words. Works for every format: a line in TXT/PDF, a
/// paragraph in EPUB/DOCX.
///
/// Must run before line merging (the flag has to land on the first line
/// of the following paragraph, which becomes that paragraph's metadata)
/// and before [EmptyBlockPass] (which would otherwise just delete the
/// ornament and lose the break).
class SceneBreakPass implements CleanupPass {
  const SceneBreakPass();

  // Asterisms, fleurons, dingbats, dashes, tildes, hashes, bullets, dots.
  static final RegExp _ornament = RegExp(
    '^[\\s*·•∙⋅~#§⁂※❦❧☙✻✽✱✶✷✸✦✧◆◇♦○●■□▪▫◊†‡—–\\-_=.°]+\$',
  );
  static final RegExp _hasMark = RegExp('[*·•∙⋅~#§⁂※❦❧☙✻✽✱✶✷✸✦✧◆◇♦○●■□▪▫◊†‡—–\\-_=.]');

  /// True for a block that is nothing but a scene-break ornament.
  static bool isOrnament(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 24) return false;
    if (!_ornament.hasMatch(t) || !_hasMark.hasMatch(t)) return false;
    // A lone "." or "-" is too ambiguous (stray punctuation).
    final core = t.replaceAll(' ', '');
    if (core.length == 1 && (core == '.' || core == '-' || core == '_')) {
      return false;
    }
    return true;
  }

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = <RawBlock>[];
    var pending = false;
    var seenContent = false;
    for (final block in blocks) {
      if (block.kind != BlockKind.heading && isOrnament(block.text)) {
        // Only between content: a leading ornament (title page flourish)
        // has nothing to separate.
        if (seenContent) pending = true;
        continue;
      }
      if (block.text.trim().isNotEmpty) seenContent = true;
      if (pending && block.text.trim().isNotEmpty) {
        pending = false;
        if (block.kind != BlockKind.heading) {
          result.add(block.withStructure(breakBefore: true));
          continue;
        }
      }
      result.add(block);
    }
    return result;
  }
}
