import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'scene_break_pass.dart';

/// Final sweep: drops empty/whitespace blocks and blocks with no letters
/// or digits, keeping stray separators out of the token stream.
///
/// An ornament-only block ("* * *", "⁂", "❧", "#", "~") is a scene break,
/// not junk: it is dropped, but its meaning is kept as
/// [RawBlock.breakBefore] on the next block that survives. The pipeline's
/// [SceneBreakPass] normally does this earlier; repeating it here means
/// no format — and no pipeline that skips that pass — can lose a break.
class EmptyBlockPass implements CleanupPass {
  const EmptyBlockPass();

  static final RegExp _hasLetterOrDigit = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  );

  /// At least 8 visible characters, under 40% of them letters or digits.
  static bool _isNoise(String text) {
    final visible = text.replaceAll(' ', '').length;
    if (visible < 8) return false;
    final good = _hasLetterOrDigit.allMatches(text).length;
    return good < visible * 0.4;
  }

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = <RawBlock>[];
    var pendingBreak = false;
    for (final block in blocks) {
      final text = block.text.trim();
      if (text.isEmpty) continue;
      if (!_hasLetterOrDigit.hasMatch(text)) {
        // Only a break *between* content means anything.
        if (SceneBreakPass.isOrnament(text) && result.isNotEmpty) {
          pendingBreak = true;
        }
        continue;
      }
      if (_isNoise(text)) {
        // OCR'd illustrations and scanner speckle: mostly symbols.
        stats.suspiciousBlocks++;
        continue;
      }
      if (pendingBreak && block.kind != BlockKind.heading) {
        result.add(block.withStructure(breakBefore: true));
      } else {
        result.add(block);
      }
      pendingBreak = false;
    }
    return result;
  }
}
