import '../../../l10n/app_localizations.dart';
import 'model_mirror.dart';

/// The line shown under a voice whose download failed: a friendly sentence
/// for a damaged archive, else the store's own short cause.
String modelDownloadErrorText(AppLocalizations l10n, String? stored) {
  if (stored == ArchiveIntegrityException.code) {
    return l10n.vinfraDownloadDamaged;
  }
  return stored ?? l10n.voiceDownloadFailed;
}
