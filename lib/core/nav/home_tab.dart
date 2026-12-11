import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The home shell's top-level destinations, in bar order. Friends is shown
/// only where accounts are available (see `SocialConfig.supported`).
enum HomeTab { library, stats, friends, settings }

/// Which [HomeTab] the shell shows. Session state only — the app always
/// opens on the library.
class HomeTabNotifier extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.library;

  void select(HomeTab tab) => state = tab;
}

final homeTabProvider = NotifierProvider<HomeTabNotifier, HomeTab>(
  HomeTabNotifier.new,
);

/// Marks a subtree as living inside the home shell, so entry points that
/// would otherwise push a screen (the streak badge → Stats, the library
/// header → Settings) switch tabs instead. Outside the shell — a test, or a
/// screen pushed on its own — [of] returns false and they push as before.
///
/// On phones the shell's tab bar floats over the tabs, so the shell also
/// publishes how much of the bottom edge it covers ([bottomInset]). Tabs
/// get the same clearance as `MediaQuery.padding.bottom`, so a scroll view
/// that pads by the media padding already scrolls clear of the bar.
class HomeShellScope extends InheritedWidget {
  const HomeShellScope({super.key, required super.child, this.bottomInset = 0});

  /// Height of floating shell chrome over the bottom of the tabs (the tab
  /// bar plus its gap and the system inset); 0 on desktop.
  final double bottomInset;

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeShellScope>() != null;

  /// The floating chrome's clearance, or 0 outside the shell.
  static double bottomInsetOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<HomeShellScope>()
          ?.bottomInset ??
      0;

  @override
  bool updateShouldNotify(HomeShellScope oldWidget) =>
      oldWidget.bottomInset != bottomInset;
}
