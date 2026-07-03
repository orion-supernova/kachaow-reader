import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../models/token.dart';
import '../../models/token_codec.dart';

/// Stores tokenized books as flat binary files under the app support
/// directory: `<support>/books/<bookId>.tokens`. Books are parsed exactly
/// once at import; reopening deserializes the cache.
class TokenCacheStore {
  Directory? _booksDir;

  Future<Directory> _dir() async {
    if (_booksDir != null) return _booksDir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}books');
    await dir.create(recursive: true);
    return _booksDir = dir;
  }

  Future<File> fileFor(String bookId) async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}$bookId.tokens');
  }

  Future<void> write(String bookId, List<Token> tokens) async {
    final file = await fileFor(bookId);
    await file.writeAsBytes(TokenCodec.encode(tokens), flush: true);
  }

  Future<List<Token>> read(String bookId) async {
    final file = await fileFor(bookId);
    final bytes = await file.readAsBytes();
    return TokenCodec.decode(Uint8List.fromList(bytes));
  }

  Future<void> delete(String bookId) async {
    final file = await fileFor(bookId);
    if (await file.exists()) await file.delete();
  }

  /// Directory for cover images, side by side with token caches.
  Future<Directory> coversDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}covers');
    await dir.create(recursive: true);
    return dir;
  }
}
