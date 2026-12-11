import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/nav/home_tab.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../data/repositories/cover_paths.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import 'home_widget_channel.dart';
import 'home_widget_link.dart';
import 'home_widget_snapshot.dart';
import '../player/reader_dock.dart';

/// Only phones have home-screen widgets.
bool get homeWidgetsSupported =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid);

/// The widgets' interface text in the app's current language.
HomeWidgetLabels homeWidgetLabels(AppLocalizations l10n) => HomeWidgetLabels(
  continueLabel: l10n.widgetContinue,
  emptyTitle: l10n.widgetEmptyTitle,
  emptyBody: l10n.widgetEmptyBody,
  openLibrary: l10n.widgetOpenLibrary,
  minuteUnit: l10n.widgetMinuteUnit,
  goalMet: l10n.widgetGoalMet,
  noStreak: l10n.widgetNoStreak,
  streakDays: l10n.statsStreakDays,
);

/// Keeps the home-screen widgets current and answers their taps.
///
/// Lives in the home shell beside [IncomingFilesListener]: whenever the
/// reading log, the daily goal, the library or the app language changes,
/// a fresh [HomeWidgetSnapshot] goes to the native side (debounced, and
/// only when it actually differs). A tap on "Continue" opens that book in
/// the reader, which resumes in the mode it was last read in; a book that
/// has since been deleted lands on the library instead.
class HomeWidgetSync extends ConsumerStatefulWidget {
  HomeWidgetSync({super.key, required this.child, this.channel, bool? enabled})
    : enabled = enabled ?? homeWidgetsSupported;

  final Widget child;

  /// Injected in tests; otherwise the platform channel.
  final HomeWidgetChannel? channel;
  final bool enabled;

  @override
  ConsumerState<HomeWidgetSync> createState() => _HomeWidgetSyncState();
}

class _HomeWidgetSyncState extends ConsumerState<HomeWidgetSync>
    with WidgetsBindingObserver {
  static const _debounce = Duration(milliseconds: 800);

  HomeWidgetChannel? _channel;
  bool _ownsChannel = false;
  StreamSubscription<void>? _linkSub;
  Timer? _timer;
  String? _lastSent;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    _channel = widget.channel;
    if (_channel == null) {
      _channel = HomeWidgetChannel();
      _ownsChannel = true;
    }
    WidgetsBinding.instance.addObserver(this);
    _linkSub = _channel!.onLinkAvailable.listen((_) => _drainLinks());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drainLinks();
      _push();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _linkSub?.cancel();
    if (widget.enabled) WidgetsBinding.instance.removeObserver(this);
    if (_ownsChannel) _channel?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The app language may have changed (the labels are translated).
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // Back in front: the day may have turned while away.
      case AppLifecycleState.resumed:
        _schedule();
      // Going away: write what's pending now, before the app is suspended.
      case AppLifecycleState.paused || AppLifecycleState.inactive:
        if (_timer?.isActive ?? false) _push();
      default:
    }
  }

  void _schedule() {
    if (!widget.enabled) return;
    _timer?.cancel();
    _timer = Timer(_debounce, _push);
  }

  Future<void> _push() async {
    _timer?.cancel();
    final channel = _channel;
    if (channel == null || !mounted) return;
    final totals = ref.read(dayTotalsProvider).value;
    final books = ref.read(booksProvider).value;
    // Until both have loaded, the widgets keep showing their last snapshot
    // rather than a falsely empty one.
    if (totals == null || books == null) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    final snapshot = HomeWidgetSnapshot.build(
      totals: totals,
      goalMinutes: ref.read(settingsProvider).dailyGoalMinutes,
      books: books,
      now: DateTime.now(),
      labels: homeWidgetLabels(l10n),
      coverPathOf: (b) => CoverPaths.resolve(b.coverPath),
    );
    final json = jsonEncode(snapshot.toJson());
    if (json == _lastSent) return;
    if (await channel.update(snapshot)) _lastSent = json;
  }

  Future<void> _drainLinks() async {
    final link = await _channel?.takePendingLink();
    if (link == null || !mounted) return;
    await _open(link);
  }

  Future<void> _open(HomeWidgetLink link) async {
    final nav = Navigator.of(context);
    final id = link.bookId;
    final book = id == null
        ? null
        : await ref.read(libraryRepositoryProvider).getBook(id);
    if (!mounted) return;
    // One reader at a time: close whatever was open over the shell.
    nav.popUntil((r) => r.isFirst);
    ref.read(homeTabProvider.notifier).select(HomeTab.library);
    if (book != null) {
      if (!ReaderDock.instance.open(book)) {
        unawaited(
          nav.push(KaPageRoute(builder: (_) => ReaderScreen(book: book))),
        );
      }
    } else if (id != null) {
      KaToast.show(
        context,
        message: AppLocalizations.of(context)!.widgetBookGone,
        icon: context.icons.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.enabled) {
      ref.listen(dayTotalsProvider, (_, _) => _schedule());
      ref.listen(booksProvider, (_, _) => _schedule());
      ref.listen(
        settingsProvider.select((s) => (s.dailyGoalMinutes, s.localeCode)),
        (_, _) => _schedule(),
      );
    }
    return widget.child;
  }
}
