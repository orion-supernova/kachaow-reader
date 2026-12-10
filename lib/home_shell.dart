import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/nav/home_tab.dart';
import 'core/nav/ka_nav_bar.dart';
import 'core/theme/app_icons.dart';
import 'features/library/library_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/stats/stats_screen.dart';
import 'l10n/app_localizations.dart';

/// The app's top level: Library, Stats and Settings as sibling tabs.
///
///  * Phones get a [KaNavBar] along the bottom.
///  * Desktop (≥ [kDesktopBreakpoint]) keeps the library sidebar, which now
///    lists the three destinations alongside the collections.
///
/// The tabs sit in an [IndexedStack], so each keeps its scroll position and
/// state while hidden (animations in hidden tabs are paused via
/// [TickerMode]). There's deliberately no nested navigator: book detail,
/// the reader and settings sub-pages push onto the root navigator and cover
/// the tab bar.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(homeTabProvider);
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final isDesktop = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;

    final pages = IndexedStack(
      index: tab.index,
      children: [
        for (final t in HomeTab.values)
          TickerMode(
            enabled: t == tab,
            child: switch (t) {
              HomeTab.library => const LibraryScreen(),
              HomeTab.stats => const StatsScreen(),
              HomeTab.settings => const SettingsScreen(),
            },
          ),
      ],
    );

    final Widget shell = isDesktop
        ? Scaffold(
            body: Row(
              children: [
                const LibrarySidebar(),
                Expanded(child: pages),
              ],
            ),
          )
        : Scaffold(
            body: pages,
            bottomNavigationBar: KaNavBar(
              selectedIndex: tab.index,
              onSelected: (i) =>
                  ref.read(homeTabProvider.notifier).select(HomeTab.values[i]),
              items: [
                KaNavItem(
                  icon: icons.navLibrary,
                  activeIcon: icons.navLibraryActive,
                  label: l10n.uiNavLibrary,
                ),
                KaNavItem(
                  icon: icons.navStats,
                  activeIcon: icons.navStatsActive,
                  label: l10n.uiNavStats,
                ),
                KaNavItem(
                  icon: icons.navSettings,
                  activeIcon: icons.navSettingsActive,
                  label: l10n.uiNavSettings,
                ),
              ],
            ),
          );

    // System back on Stats/Settings returns to the library before it ever
    // leaves the app.
    return PopScope(
      canPop: tab == HomeTab.library,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          ref.read(homeTabProvider.notifier).select(HomeTab.library);
        }
      },
      child: HomeShellScope(child: shell),
    );
  }
}
