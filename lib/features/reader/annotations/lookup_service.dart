import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Look Up and Translate through the platform's own, offline-first tools.
///
/// Native side (`ka_chow_reader/lookup`):
///  * iOS — `UIReferenceLibraryViewController` (the system dictionary
///    panel); Translate uses the system translation sheet on iOS 17.4+.
///  * macOS — the Dictionary popover (`NSView.showDefinition`), falling
///    back to the Dictionary app via a `dict://` URL.
///  * Android — `ACTION_PROCESS_TEXT` (dictionary/translate apps), then
///    `ACTION_DEFINE`, then a web search.
///
/// Every method returns whether the platform handled the request. When the
/// platform has no implementation at all (desktop Linux/Windows, web) the
/// call reports false so the UI can say so instead of failing silently.
class LookupService {
  const LookupService();

  static const MethodChannel channel = MethodChannel('ka_chow_reader/lookup');

  /// Shows the system definition of [term]. [anchor] is the selection's
  /// rect in global logical coordinates — macOS pins its popover there and
  /// iPad anchors the dictionary popover to it.
  Future<bool> lookUp(String term, {Rect? anchor}) =>
      _invoke('lookUp', term, anchor);

  /// Translates [text] into [targetLanguage] (a BCP-47 code, the app's UI
  /// language by default).
  Future<bool> translate(String text, {Rect? anchor, String? targetLanguage}) =>
      _invoke('translate', text, anchor, targetLanguage: targetLanguage);

  Future<bool> _invoke(
    String method,
    String text,
    Rect? anchor, {
    String? targetLanguage,
  }) async {
    try {
      final ok = await channel.invokeMethod<bool>(method, {
        'text': text,
        'targetLanguage': ?targetLanguage,
        if (anchor != null) ...{
          'x': anchor.left,
          'y': anchor.top,
          'width': anchor.width,
          'height': anchor.height,
        },
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

final lookupServiceProvider = Provider<LookupService>(
  (ref) => const LookupService(),
);

/// Hands text to the platform share sheet. A function so tests can
/// replace it without a platform channel.
/// [origin] (global logical coordinates) anchors the iPad / macOS popover.
typedef ShareTextFn =
    Future<void> Function(String text, {String? subject, Rect? origin});

final shareTextProvider = Provider<ShareTextFn>(
  (ref) =>
      (String text, {String? subject, Rect? origin}) async {
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            subject: subject,
            sharePositionOrigin: origin,
          ),
        );
      },
);
