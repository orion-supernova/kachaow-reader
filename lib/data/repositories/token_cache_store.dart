import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../../models/book_figure.dart';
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
  /// intact until the library row has been updated to match. The book's
  /// figure pack moves with it (and a new text without pictures drops the
  /// old one's).
  Future<void> promote(String fromId, String toId) async {
    final from = await fileFor(fromId);
    await from.rename((await fileFor(toId)).path);
    try {
      final figures = await figuresFileFor(fromId);
      final target = await figuresFileFor(toId);
      if (await figures.exists()) {
        await figures.rename(target.path);
      } else if (await target.exists()) {
        await target.delete();
      }
    } catch (_) {
      // Pictures are an extra: the text has already moved into place.
    }
  }

  Future<void> delete(String bookId) async {
    final file = await fileFor(bookId);
    if (await file.exists()) await file.delete();
    try {
      final figures = await figuresFileFor(bookId);
      if (await figures.exists()) await figures.delete();
    } catch (_) {}
  }

  // ---- Figures ------------------------------------------------------------

  /// `<support>/books/<bookId>.figs` — the book's illustrations (see
  /// [FigureCodec]). Books imported before pictures were kept, and books
  /// without any, have none.
  Future<File> figuresFileFor(String bookId) async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}$bookId.figs');
  }

  /// Stores [figures] for [bookId] (atomically, like the tokens). An empty
  /// list removes any pack the book had.
  Future<void> writeFigures(String bookId, List<IngestedFigure> figures) async {
    final path = (await figuresFileFor(bookId)).path;
    if (figures.isEmpty) {
      final f = File(path);
      if (await f.exists()) await f.delete();
      return;
    }
    // Streamed straight from the figures' own buffers with async I/O on
    // this isolate: no concatenated copy of the pack, and no copy of every
    // picture into a worker isolate (an illustrated book's pictures run
    // to hundreds of MB). Only the small index is built in memory.
    final tmp = File('$path.tmp');
    final raf = await tmp.open(mode: FileMode.write);
    try {
      for (final chunk in FigureCodec.encodeChunks(figures)) {
        await raf.writeFrom(chunk);
      }
      await raf.flush();
    } catch (_) {
      await raf.close();
      try {
        await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    await raf.close();
    await tmp.rename(path);
  }

  /// The figures stored for [bookId]: only their index is read — each
  /// picture's bytes are read when it is first shown. Never throws: a
  /// missing, foreign or damaged pack reads as a book without pictures.
  Future<StoredFigures> readFigures(String bookId) async {
    try {
      final file = await figuresFileFor(bookId);
      if (!await file.exists()) return StoredFigures.none;
      final raf = await file.open();
      try {
        final length = await raf.length();
        final header = await raf.read(FigureCodec.headerBytes);
        final (count, indexLength) = FigureCodec.decodeHeader(header);
        if (FigureCodec.headerBytes + indexLength > length) {
          return StoredFigures.none;
        }
        final index = await raf.read(indexLength);
        if (index.length < indexLength) return StoredFigures.none;
        final figures = FigureCodec.decodeIndex(
          index,
          count,
          fileLength: length,
        );
        return figures.isEmpty
            ? StoredFigures.none
            : StoredFigures(file.path, figures);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return StoredFigures.none;
    }
  }

  /// Directory for cover images, side by side with token caches.
  Future<Directory> coversDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}covers');
    await dir.create(recursive: true);
    return dir;
  }
}

/// A book's figure index and the pack file holding their images.
class StoredFigures {
  const StoredFigures(this.path, this.figures);

  static const none = StoredFigures(null, []);

  final String? path;
  final List<BookFigure> figures;

  bool get isEmpty => path == null || figures.isEmpty;
}
