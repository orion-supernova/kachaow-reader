import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Final sweep: drops empty/whitespace blocks and blocks with no letters
/// at all (stray page furniture like "* * *" survives earlier passes),
/// keeping genuine separators out of the token stream.
class EmptyBlockPass implements CleanupPass {
  const EmptyBlockPass();

  static final RegExp _hasLetterOrDigit = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  );

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    return [
      for (final block in blocks)
        if (block.text.trim().isNotEmpty &&
            _hasLetterOrDigit.hasMatch(block.text))
          block,
    ];
  }
}
