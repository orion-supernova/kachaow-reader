import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The home shell's top-level destinations, in bar order.
enum HomeTab { library, stats, settings }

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
class HomeShellScope extends InheritedWidget {
  const HomeShellScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeShellScope>() != null;

  @override
  bool updateShouldNotify(HomeShellScope oldWidget) => false;
}
