import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'ask_controller.dart' show AskStoreLike;
import 'ask_models.dart';

/// Each book's Ask conversation, kept on the device only: one small JSON
/// file per book under Application Support/ask/. The reader can clear it
/// from the sheet. Unreadable files read as an empty conversation.
class AskStore implements AskStoreLike {
  AskStore({Future<Directory> Function()? root, this.maxMessages = 80})
    : _root = root ?? _defaultRoot;

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/ask');

  final Future<Directory> Function() _root;

  /// Oldest messages beyond this are dropped.
  final int maxMessages;

  Future<File> _file(String bookId) async {
    final dir = await _root();
    final safe = bookId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return File('${dir.path}/$safe.json');
  }

  @override
  Future<List<AskMessage>> load(String bookId) async {
    try {
      final f = await _file(bookId);
      if (!await f.exists()) return const [];
      final json = jsonDecode(await f.readAsString());
      final list = (json as Map)['messages'] as List;
      return [for (final raw in list) ?AskMessage.fromJson(raw)];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(String bookId, List<AskMessage> messages) async {
    final kept = messages.length > maxMessages
        ? messages.sublist(messages.length - maxMessages)
        : messages;
    try {
      final f = await _file(bookId);
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'v': 1,
          'messages': [for (final m in kept) m.toJson()],
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // Keeping the conversation is best effort.
    }
  }

  @override
  Future<void> clear(String bookId) async {
    try {
      final f = await _file(bookId);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
