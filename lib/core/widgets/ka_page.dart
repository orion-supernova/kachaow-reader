import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import '../ui/ka_a11y.dart';
import '../ui/ka_ink.dart';
import '../ui/ka_paper.dart';
import 'ka_back_button.dart';

/// The page frame for the shell's screens (Settings and its sub-pages,
/// Stats): a large editorial title signed with the accent "pivot" dot, a
/// slim bar that frosts over the content and picks up the small title once
/// the large one scrolls away, and a content column capped at [maxWidth] on
/// wide windows. A faint stage light of the accent pools behind the title
/// (the same light the library draws from a book's cover), so every top
/// level page shares one atmosphere.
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

  /// The large title's style, for pages that draw their own header.
  static TextStyle titleStyle(KaTheme ka) => ka
      .display(size: 38, weight: FontWeight.w500)
      .copyWith(letterSpacing: -0.9, height: 1.05);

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
              // The bar is the page itself, cut off by a rule: paper (or
              // ink) with its grain, not frosted glass.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: ka.hairline, width: KaRules.rule),
                  ),
                ),
                child: KaPaper(vignette: false, child: const SizedBox.expand()),
              ),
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
                        ? const Duration(milliseconds: 200)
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

    const glowHeight = 380.0;
    final glow = Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: top + glowHeight,
      child: ValueListenableBuilder<double>(
        valueListenable: _offset,
        builder: (context, o, child) {
          final d = o.clamp(0.0, glowHeight);
          return Opacity(
            opacity: 1 - d / glowHeight,
            child: Transform.translate(
              offset: Offset(0, -d * 0.35),
              child: child,
            ),
          );
        },
        child: KaLamplight(
          tone: widget.ambient ?? ka.accent,
          intensity: ka.isDark ? 0.42 : 0.3,
          focus: const Alignment(-0.8, -0.6),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: ka.canvas,
      body: Stack(
        children: [
          const Positioned.fill(child: KaPaper()),
          glow,
          Positioned.fill(child: scroll),
          Positioned(left: 0, right: 0, top: 0, child: bar),
        ],
      ),
    );
  }
}

/// The large page title: Fraunces cut at display size, signed with the
/// pivot dot (the reading pivot, the app's one saturated mark), an
/// optional intro line in italic serif, and optionally a double rule under
/// it all, like a masthead.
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
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final style = KaPage.titleStyle(ka);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(title, style: style),
              const Padding(
                padding: EdgeInsets.only(left: 3, bottom: 10),
                child: KaPivotDot(size: 8),
              ),
            ],
          ),
        ),
        if (intro != null && intro!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: KaSpace.s, right: KaSpace.s),
            child: Text(
              intro!,
              style: ka.serif(
                size: 15.5,
                color: ka.inkMuted,
                style: FontStyle.italic,
              ),
            ),
          ),
        if (rule)
          const Padding(
            padding: EdgeInsets.only(top: KaSpace.l, bottom: KaSpace.xs),
            child: KaRule.double(),
          ),
      ],
    );
  }
}
