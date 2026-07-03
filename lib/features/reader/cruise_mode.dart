import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import 'reader_context.dart';

/// A calm, self-paced scrollable reading view sharing the RSVP position.
/// Opened by swiping down while paused, to let the reader regress freely
/// through context. Tapping a paragraph moves the RSVP cursor there.
class CruiseMode extends StatefulWidget {
  const CruiseMode({
    super.key,
    required this.controller,
    required this.settings,
    required this.title,
  });

  final RsvpController controller;
  final AppSettings settings;
  final String title;

  @override
  State<CruiseMode> createState() => _CruiseModeState();
}

class _CruiseModeState extends State<CruiseMode> {
  late final List<ParagraphSlice> _paragraphs;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _paragraphs = ReaderContext.paragraphs(widget.controller.tokens);
    _scroll = ScrollController();
    // Jump near the current paragraph after first layout.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
  }

  void _scrollToCurrent() {
    final index = widget.controller.index;
    final paraIndex = _paragraphs
        .indexWhere((p) => p.contains(index))
        .clamp(0, 1 << 30);
    if (!_scroll.hasClients) return;
    // Approximate offset; each paragraph averages a few lines.
    final target = (paraIndex * 120).toDouble().clamp(
      0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.jumpTo(target.toDouble());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final currentIndex = widget.controller.index;

    return Scaffold(
      backgroundColor: ka.readerCanvas,
      appBar: AppBar(
        backgroundColor: ka.readerCanvas,
        title: Text(
          'Cruise · ${widget.title}',
          style: ka
              .ui(size: 14, weight: FontWeight.w500)
              .copyWith(color: ka.inkMuted),
        ),
        leading: IconButton(
          icon: Icon(Icons.close_rounded, color: ka.inkMuted),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 120),
          itemCount: _paragraphs.length,
          itemBuilder: (context, i) {
            final para = _paragraphs[i];
            final isCurrent = para.contains(currentIndex);
            return _ParagraphTile(
              slice: para,
              settings: widget.settings,
              highlighted: isCurrent,
              ka: ka,
              onTap: () {
                widget.controller.seekTo(para.startToken);
                Navigator.of(context).pop();
              },
            );
          },
        ),
      ),
    );
  }
}

class _ParagraphTile extends StatelessWidget {
  const _ParagraphTile({
    required this.slice,
    required this.settings,
    required this.highlighted,
    required this.ka,
    required this.onTap,
  });

  final ParagraphSlice slice;
  final AppSettings settings;
  final bool highlighted;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = slice.isHeading
        ? settings.readingFontSize * 0.62
        : settings.readingFontSize * 0.44;
    final style = readingTextStyle(
      settings.readingFont,
      size: size,
      color: highlighted ? ka.readerInk : ka.inkMuted,
      weight: slice.isHeading ? FontWeight.w700 : FontWeight.w400,
      height: 1.55,
    );

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: highlighted ? ka.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: highlighted
              ? Border(left: BorderSide(color: ka.accent, width: 2.5))
              : null,
        ),
        child: Text(slice.text, style: style),
      ),
    );
  }
}
