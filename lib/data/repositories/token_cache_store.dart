import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../../models/token.dart';
import '../../models/token_codec.dart';

/// Stores tokenized books as flat binary files under the app support
/// directory: `<support>/books/<bookId>.tokens`. Books are parsed exactly
/// once at import; reopening deserializes the cache.
///
/// Encoding and decoding a whole book takes long enough to drop frames, so
/// both run (together with the file I/O) on a short-lived background
/// isolate. Writes go to a temp file that is renamed into place, so a crash
/// mid-write can never leave a truncated cache behind.
class TokenCacheStore {
  /// [booksDir] overrides the support-directory location (tests).
  TokenCacheStore({Directory? booksDir}) : _booksDir = booksDir;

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
    final path = (await fileFor(bookId)).path;
    await Isolate.run(() {
      final tmp = File('$path.tmp');
      tmp.writeAsBytesSync(TokenCodec.encode(tokens), flush: true);
      tmp.renameSync(path);
    });
  }

  Future<List<Token>> read(String bookId) async {
    final path = (await fileFor(bookId)).path;
    return Isolate.run(() => TokenCodec.decode(File(path).readAsBytesSync()));
  }

  /// Moves the cache written under [fromId] into [toId]'s place in one
  /// atomic rename, replacing whatever was there. "Replace" stages the new
  /// tokens under a scratch id first, so the book's current cache stays
  /// intact until the library row has been updated to match.
  Future<void> promote(String fromId, String toId) async {
    final from = await fileFor(fromId);
    await from.rename((await fileFor(toId)).path);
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
