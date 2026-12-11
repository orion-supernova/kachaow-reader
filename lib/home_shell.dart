import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/nav/home_tab.dart';
import 'core/nav/ka_nav_bar.dart';
import 'core/theme/app_icons.dart';
import 'core/window/live_resize.dart';
import 'features/home_widget/home_widget_sync.dart';
import 'features/library/incoming_files.dart';
import 'features/library/library_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/social/friends_screen.dart';
import 'features/social/invite_links.dart';
import 'features/social/social_config.dart';
import 'features/social/social_glyphs.dart';
import 'features/stats/stats_screen.dart';
import 'l10n/app_localizations.dart';

/// The app's top level: Library, Stats, Friends (where accounts are
/// available) and Settings as sibling tabs.
///
///  * Phones get a floating [KaNavBar] capsule over the bottom of the tabs.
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
    final isDesktop = isDesktopLayout(context);
    // Friends appears only where accounts can be offered.
    final tabs = [
      for (final t in HomeTab.values)
        if (t != HomeTab.friends || SocialConfig.supported) t,
    ];
    final index = tabs.indexOf(tab).clamp(0, tabs.length - 1);

    final pages = IndexedStack(
      index: index,
      children: [
        for (final t in tabs)
          TickerMode(
            enabled: t == tab,
            child: switch (t) {
              HomeTab.library => const LibraryScreen(),
              HomeTab.stats => const StatsScreen(),
              HomeTab.friends => const FriendsScreen(),
              HomeTab.settings => const SettingsScreen(),
            },
          ),
      ],
    );

    final navBar = KaNavBar(
      selectedIndex: index,
      onSelected: (i) => ref.read(homeTabProvider.notifier).select(tabs[i]),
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
        if (tabs.contains(HomeTab.friends))
          KaNavItem(
            icon: context.navFriends,
            activeIcon: context.navFriendsActive,
            label: l10n.socialFriends,
          ),
        KaNavItem(
          icon: icons.navSettings,
          activeIcon: icons.navSettingsActive,
          label: l10n.uiNavSettings,
        ),
      ],
    );

    // On phones the tab bar floats over the tabs: they run to the bottom
    // edge (content scrolls under the glass) and see the bar's clearance as
    // bottom media padding, so SafeAreas and padded scroll views end above
    // it without knowing it exists.
    final clearance = isDesktop ? 0.0 : KaNavBar.clearance(context);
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
            resizeToAvoidBottomInset: false,
            body: Stack(
              children: [
                Positioned.fill(
                  child: Builder(
                    builder: (context) {
                      final mq = MediaQuery.of(context);
                      return MediaQuery(
                        data: mq.copyWith(
                          padding: mq.padding.copyWith(bottom: clearance),
                          viewPadding: mq.viewPadding.copyWith(
                            bottom: clearance,
                          ),
                        ),
                        child: pages,
                      );
                    },
                  ),
                ),
                Positioned(left: 0, right: 0, bottom: 0, child: navBar),
              ],
            ),
          );

    // System back on Stats/Settings returns to the library before it ever
    // leaves the app.
    return ValueListenableBuilder<bool>(
      valueListenable: WindowChrome.liveResize,
      builder: (context, _, _) => PopScope(
        canPop: tab == HomeTab.library,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            ref.read(homeTabProvider.notifier).select(HomeTab.library);
          }
        },
        child: HomeShellScope(
          bottomInset: clearance,
          // Books sent from other apps import once the library is up;
          // home-screen widgets are kept current and their taps answered;
          // friend invite links open the Friends tab.
          child: HomeWidgetSync(
            child: IncomingFilesListener(
              child: InviteLinkListener(child: shell),
            ),
          ),
        ),
      ),
    );
  }
}
