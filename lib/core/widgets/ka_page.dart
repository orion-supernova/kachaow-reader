import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants.dart';
import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import '../ui/ka_a11y.dart';
import 'ka_back_button.dart';

/// The page frame for the shell's screens (Settings and its sub-pages,
/// Stats): a large title signed with the accent "pivot" dot, a slim bar
/// that picks up the small title once the large one scrolls away, and a
/// content column capped at [maxWidth] on wide windows. A faint stage
/// light of the accent pools behind the title (the same light the library
/// draws from a book's cover), so every top level page shares one
/// atmosphere. The background, title and bar are the style's
/// ([KaSkin.pageBackground], [KaSkin.pageTitle], [KaSkin.pageBar]).
///
/// The back button appears whenever the route can pop. Bottom padding
/// follows the media padding, which inside the home shell already includes
/// the floating tab bar, so content scrolls under the bar and still ends
/// clear of it.
class KaPage extends StatefulWidget {
  const KaPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.intro,
    this.maxWidth = 720,
    this.ambient,
  });

  /// The colour of the light behind the title; the accent by default.
  final Color? ambient;

  final String title;

  /// The page body, top to bottom.
  final List<Widget> children;

  /// Round buttons on the trailing side of the bar.
  final List<Widget> actions;

  /// A short line under the title.
  final String? intro;

  final double maxWidth;

  /// Height of the slim bar under the status bar.
  static const double barHeight = 52;

  /// The large title's type, for pages that draw their own header.
  static TextStyle titleStyle(KaTheme ka) => ka
      .display(size: 36, weight: FontWeight.w600)
      .copyWith(
        letterSpacing: -0.7 * ka.tokens.type.displayTracking,
        height: 1.05,
      );

  /// Horizontal gutter for a page of [width]: 20 on phones, centring the
  /// capped column on wide windows.
  static double gutter(double width, [double maxWidth = 720]) =>
      width >= kDesktopBreakpoint ? math.max(40, (width - maxWidth) / 2) : 20;

  @override
  State<KaPage> createState() => _KaPageState();
}

class _KaPageState extends State<KaPage> {
  bool _compact = false;
  final _offset = ValueNotifier<double>(0);

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    _offset.value = n.metrics.pixels;
    final compact = n.metrics.pixels > 46;
    if (compact != _compact) setState(() => _compact = compact);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final mq = MediaQuery.of(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final hasBar = canPop || widget.actions.isNotEmpty;
    return LayoutBuilder(
      builder: (context, c) => _build(context, ka, mq, canPop, hasBar, c),
    );
  }

  Widget _build(
    BuildContext context,
    KaTheme ka,
    MediaQueryData mq,
    bool canPop,
    bool hasBar,
    BoxConstraints c,
  ) {
    // Measured from the page's own width: beside the desktop sidebar the
    // window is wider than the page.
    final gutter = KaPage.gutter(c.maxWidth, widget.maxWidth);
    final top = mq.padding.top;
    final animate = !mq.disableAnimations;

    final scroll = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(height: top + (hasBar ? KaPage.barHeight : 18)),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter + 2, 4, gutter, 0),
            sliver: SliverToBoxAdapter(
              child: KaLargeTitle(
                title: widget.title,
                intro: widget.intro,
                rule: true,
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              6,
              gutter,
              mq.padding.bottom + 36,
            ),
            sliver: SliverList.list(children: widget.children),
          ),
        ],
      ),
    );

    final bar = SizedBox(
      height: top + KaPage.barHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _compact ? 1 : 0,
              duration: KaMotion.duration(context, KaMotion.quick),
              // The bar's backdrop is the style's: the page cut off by a
              // rule, or the page lifted on a soft shadow.
              child: ka.skin.pageBar(context, KaPageBarSpec(compact: _compact)),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              math.max(8, gutter - 14),
              top,
              math.max(8, gutter - 14),
              0,
            ),
            child: Row(
              children: [
                if (canPop) const KaBackButton(),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: animate
                        ? KaMotion.duration(context, KaMotion.swift)
                        : Duration.zero,
                    child: _compact
                        ? Text(
                            widget.title,
                            key: const ValueKey('compact'),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ka.display(
                              size: 18,
                              weight: FontWeight.w500,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                ...widget.actions,
                // Keep the compact title centred against a lone back button.
                if (canPop && widget.actions.isEmpty)
                  SizedBox(width: KaA11y.minTarget(context)),
              ],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: ka.canvas,
      body: Stack(
        children: [
          Positioned.fill(
            child: ka.skin.pageBackground(
              context,
              KaPageBackgroundSpec(
                ambient: widget.ambient ?? ka.accent,
                scroll: _offset,
              ),
            ),
          ),
          Positioned.fill(child: scroll),
          Positioned(left: 0, right: 0, top: 0, child: bar),
        ],
      ),
    );
  }
}

/// The large page title, signed with the pivot dot (the reading pivot,
/// the app's one saturated mark), an optional intro line, and optionally
/// closed like a masthead ([rule]: a double rule in Letterpress, space in
/// Lamplit). The face is the style's ([KaSkin.pageTitle]).
class KaLargeTitle extends StatelessWidget {
  const KaLargeTitle({
    super.key,
    required this.title,
    this.intro,
    this.rule = false,
  });

  final String title;
  final String? intro;

  /// Close the masthead with a double rule.
  final bool rule;

  @override
  Widget build(BuildContext context) => KaTheme.of(context).skin.pageTitle(
    context,
    KaPageTitleSpec(title: title, intro: intro, rule: rule),
  );
}
