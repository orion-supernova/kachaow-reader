import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/nav/home_tab.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import '../web_import/web_import_flow.dart';
import '../web_import/web_link.dart';
import 'import_flow.dart';
import 'import_service.dart';
import '../player/reader_dock.dart';

/// A file another app handed to Ka-Chaow ("Open in…", "Share", "Open
/// with"), already copied into the app's temp space by the native side
/// (ios/Runner/IncomingFilesPlugin.swift, android/…/IncomingFilesPlugin.kt).
@immutable
class IncomingFile {
  const IncomingFile({required this.name, this.path});

  /// The file's name as the sending app gave it.
  final String name;

  /// Where the copy lives; null when the native side couldn't read it.
  final String? path;

  /// Lowercase extension of [name], without the dot ('' if none).
  String get extension {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  bool get isSupported => kSupportedExtensions.contains(extension);

  /// Text shared from another app (a browser's "Share" on a page): the
  /// native side saves it as a small `.weblink` file holding the text.
  bool get isSharedLink => extension == kSharedLinkExtension;
}

/// Extension of the text files the native side writes for shared links
/// (ios/ShareExtension, android/…/IncomingFilesPlugin.kt).
const String kSharedLinkExtension = 'weblink';

/// The native side of incoming files: a queue the app drains once it is
/// ready, plus a nudge whenever new files arrive.
class IncomingFilesChannel {
  IncomingFilesChannel({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('kachaow/incoming_files') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'filesAvailable') _available.add(null);
    });
  }

  final MethodChannel _channel;
  final _available = StreamController<void>.broadcast();

  /// Fires when the native side has queued more files.
  Stream<void> get onAvailable => _available.stream;

  /// Takes what the native queue hasn't handed out yet. Each file stays in
  /// its own folder until the app deletes that folder after importing it;
  /// on Android, whatever is left then is offered again after a restart.
  /// Empty on platforms without the queue.
  Future<List<IncomingFile>> takePending() async {
    final List<Object?>? raw;
    try {
      raw = await _channel.invokeMethod<List<Object?>>('takePending');
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
    return [
      for (final e in raw ?? const <Object?>[])
        if (e is Map && e['name'] is String)
          IncomingFile(name: e['name'] as String, path: e['path'] as String?),
    ];
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    _available.close();
  }
}

/// Only phones receive files from other apps (the desktop builds declare
/// no document types).
bool get incomingFilesSupported =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid);

/// Listens for files sent from other apps and runs them through the same
/// import flow as the file picker: duplicate checks, the progress card,
/// the quality preview. One book opens in the reader once added; several
/// land in the library with the usual batch summary. Formats the importer
/// can't read get a friendly toast instead.
///
/// It lives in the home shell, so files that arrive during onboarding
/// (or before the first frame, on a cold start) simply wait in the native
/// queue until the library is up.
class IncomingFilesListener extends ConsumerStatefulWidget {
  IncomingFilesListener({
    super.key,
    required this.child,
    this.channel,
    bool? enabled,
  }) : enabled = enabled ?? incomingFilesSupported;

  final Widget child;

  /// Injected in tests; otherwise the platform channel.
  final IncomingFilesChannel? channel;

  /// Off where [incomingFilesSupported] is false.
  final bool enabled;

  @override
  ConsumerState<IncomingFilesListener> createState() =>
      _IncomingFilesListenerState();
}

class _IncomingFilesListenerState extends ConsumerState<IncomingFilesListener> {
  IncomingFilesChannel? _channel;
  bool _ownsChannel = false;
  StreamSubscription<void>? _sub;
  bool _busy = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    _channel = widget.channel;
    if (_channel == null) {
      _channel = IncomingFilesChannel();
      _ownsChannel = true;
    }
    _sub = _channel!.onAvailable.listen((_) => _drain());
    // Whatever arrived before this widget existed (a cold start).
    WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
  }

  @override
  Widget build(BuildContext context) => widget.child;

  @override
  void dispose() {
    _sub?.cancel();
    if (_ownsChannel) _channel?.dispose();
    super.dispose();
  }

  /// Imports everything queued; files arriving mid-import are picked up
  /// right after, one flow at a time.
  Future<void> _drain() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        final files = await _channel!.takePending();
        if (files.isEmpty || !mounted) continue;
        await _import(files);
      } while (_again && mounted);
    } finally {
      _busy = false;
    }
  }

  /// Imports [files], then deletes their copies: that is what takes them
  /// off the native queue. Done last, so if the app dies mid-import the
  /// files are offered again on the next launch (the duplicate check
  /// catches one that did make it in) rather than lost.
  Future<void> _import(List<IncomingFile> files) async {
    try {
      await _importCopies(files);
    } finally {
      for (final f in files) {
        if (f.path != null) unawaited(_deleteCopy(File(f.path!)));
      }
    }
  }

  Future<void> _importCopies(List<IncomingFile> allFiles) async {
    final l10n = AppLocalizations.of(context)!;
    // Shared links (a page from the browser's share sheet) arrive as small
    // text files; they go through the web article import instead.
    final links = allFiles.where((f) => f.isSharedLink).toList();
    final files = allFiles.where((f) => !f.isSharedLink).toList();
    if (links.isNotEmpty) {
      await _importLinks(links);
      if (files.isEmpty || !mounted) return;
    }

    final unreadable = files.where((f) => f.path == null).toList();
    final unsupported = files
        .where((f) => f.path != null && !f.isSupported)
        .toList();

    final picked = <PickedFile>[];
    for (final f in files) {
      if (f.path == null || !f.isSupported) continue;
      try {
        picked.add(
          PickedFile(name: f.name, bytes: await File(f.path!).readAsBytes()),
        );
      } catch (_) {
        unreadable.add(IncomingFile(name: f.name));
      }
    }
    if (!mounted) return;

    final problem = incomingProblemText(
      l10n,
      unsupported: unsupported,
      unreadable: unreadable,
    );
    if (picked.isEmpty) {
      if (problem != null) _toast(problem);
      return;
    }

    // The import shows over whatever is open; the library is where the
    // new book appears, so go back to it.
    ref.read(homeTabProvider.notifier).select(HomeTab.library);

    if (picked.length == 1) {
      final id = await importPickedFile(
        context,
        ref,
        picked.single,
        openExistingInReader: false,
      );
      if (problem != null && mounted) _toast(problem);
      if (id != null && mounted) await _openInReader(id);
    } else {
      await importPickedBatch(context, ref, picked);
      if (problem != null && mounted) _toast(problem);
    }
  }

  Future<void> _importLinks(List<IncomingFile> links) async {
    final l10n = AppLocalizations.of(context)!;
    final urls = <Uri>[];
    for (final f in links) {
      if (f.path == null) continue;
      try {
        final url = findWebLink(await File(f.path!).readAsString());
        if (url != null && !urls.contains(url)) urls.add(url);
      } catch (_) {}
    }
    if (!mounted) return;
    if (urls.isEmpty) {
      _toast(l10n.webSharedNoLink);
      return;
    }
    ref.read(homeTabProvider.notifier).select(HomeTab.library);
    for (final url in urls) {
      if (!mounted) return;
      final id = await importWebLink(
        context,
        ref,
        url,
        openExistingInReader: false,
      );
      if (id != null && mounted && urls.length == 1) await _openInReader(id);
    }
  }

  Future<void> _openInReader(String id) async {
    final book = await ref.read(libraryRepositoryProvider).getBook(id);
    if (book == null || !mounted) return;
    final nav = Navigator.of(context);
    // One reader at a time: close whatever was open over the library.
    nav.popUntil((r) => r.isFirst);
    if (ReaderDock.instance.open(book)) return;
    unawaited(nav.push(KaPageRoute(builder: (_) => ReaderScreen(book: book))));
  }

  void _toast(String message) =>
      KaToast.show(context, message: message, icon: context.icons.warning);

  static Future<void> _deleteCopy(File file) async {
    try {
      // The native side puts each file in its own folder; removing it is
      // the acknowledgement.
      await file.parent.delete(recursive: true);
    } catch (_) {}
  }
}

/// The toast for incoming files Ka-Chaow couldn't take, or null if there
/// were none.
String? incomingProblemText(
  AppLocalizations l10n, {
  required List<IncomingFile> unsupported,
  required List<IncomingFile> unreadable,
}) {
  final total = unsupported.length + unreadable.length;
  if (total == 0) return null;
  if (total > 1) {
    return [
      if (unsupported.isNotEmpty)
        l10n.incomingUnsupportedMany(unsupported.length),
      if (unreadable.isNotEmpty) l10n.dupBatchFailed(unreadable.length),
    ].join(' ');
  }
  return unsupported.isNotEmpty
      ? l10n.incomingUnsupported(unsupported.single.name)
      : l10n.incomingUnreadable(unreadable.single.name);
}
