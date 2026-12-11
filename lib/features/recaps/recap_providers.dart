import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart' show sharedPrefsProvider;
import 'recap_cache.dart';
import 'recap_channel.dart';

/// The on-device model bridge (iOS only; elsewhere it reports unsupported).
final recapModelProvider = Provider<RecapModel>((ref) => RecapChannel());

final recapCacheProvider = Provider<RecapCache>((ref) => RecapCache());

/// Where Apple Intelligence stands, with language names in the app's
/// language (the family argument). Invalidate it when the app comes back
/// to the foreground: the reader may have just turned it on.
final recapAvailabilityProvider =
    FutureProvider.family<RecapAvailability, String>(
      (ref, displayLanguage) => ref
          .read(recapModelProvider)
          .availability(displayLanguage: displayLanguage),
    );

/// The furthest token the reader has reached in a book (exclusive): what
/// recaps may cover. It only grows, so jumping back to reread an early
/// chapter keeps the later chapters you have read recappable, while a
/// chapter you never got to stays locked (no spoilers).
final recapReachProvider = NotifierProvider.family<RecapReach, int, String>(
  RecapReach.new,
);

class RecapReach extends Notifier<int> {
  RecapReach(this.bookId);

  final String bookId;

  String get _key => 'recaps.reach.$bookId';

  @override
  int build() {
    try {
      return ref.read(sharedPrefsProvider).getInt(_key) ?? 0;
    } catch (_) {
      return 0; // No prefs (some tests).
    }
  }

  /// Records that the reader has read up to [token].
  void reach(int token) {
    if (token <= state) return;
    state = math.max(state, token);
    try {
      ref.read(sharedPrefsProvider).setInt(_key, state);
    } catch (_) {}
  }
}
