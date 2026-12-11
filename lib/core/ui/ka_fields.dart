import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../haptics.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_ink.dart';
import 'ka_marks.dart';
import 'ka_pressable.dart';

/// The close control: a drawn ink "×" (two crossed nib strokes, see
/// [KaMark.close]) in a full 44pt target, no grey disc behind it. With
/// [word] it reads "Close" in small capitals before the mark, for sheets
/// where the word helps (a long form, the first sheet a reader meets).
///
/// Every sheet, panel and dismissible surface closes through this; never
/// draw a close button locally.
class KaCloseButton extends StatelessWidget {
  const KaCloseButton({
    super.key,
    this.onPressed,
    this.tooltip,
    this.word,
    this.size = 15,
    this.color,
  });

  /// Defaults to popping the current route.
  final VoidCallback? onPressed;

  /// Spoken and hover label; the platform's "Close" by default.
  final String? tooltip;

  /// The word shown before the mark ("Close"); null = the mark alone.
  final String? word;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final label =
        tooltip ?? MaterialLocalizations.of(context).closeButtonTooltip;
    final ink = color ?? ka.ink;
    final target = KaA11y.minTarget(context);
    return KaPressable(
      onTap: () {
        Haptics.tick();
        (onPressed ?? () => Navigator.of(context).maybePop())();
      },
      pressedScale: 0.86,
      tooltip: label,
      semanticLabel: label,
      hoverColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: target, minHeight: target),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (word != null) ...[
              const SizedBox(width: KaSpace.s),
              ExcludeSemantics(
                child: KaSmallCaps(word!, color: ink, maxLines: 1),
              ),
              const SizedBox(width: KaSpace.s),
            ],
            KaMark.close(size: size, color: ink),
            if (word != null) const SizedBox(width: KaSpace.s),
          ],
        ),
      ),
    );
  }
}

/// The search field, set like a line you write on: a rule underneath (a
/// hairline at rest, an ink rule while you type), the hint in italic
/// serif, and the pivot dot at the start of the line — a ring at rest that
/// fills while the field has focus or text, so the dot is where your words
/// will go. The clear control is the system's [KaCloseButton].
///
/// Every search in the app (library, settings, the reader's search,
/// licences, the classics catalog) is this field; results below it are
/// set as an index (see `KaIndexRow`).
class KaSearchField extends StatefulWidget {
  const KaSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.clearLabel,
    this.autofocus = false,
    this.trailing,
    this.onTapOutside,
    this.large = false,
  });

  final TextEditingController controller;
  final String hint;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// After the text is cleared by the clear control. By default the field
  /// clears itself and reports '' through [onChanged].
  final VoidCallback? onClear;

  /// The clear control's spoken label.
  final String? clearLabel;
  final bool autofocus;

  /// Replaces the clear control (Settings shows a platform-specific way
  /// out). Null = the clear mark while there is text.
  final Widget? trailing;
  final TapRegionCallback? onTapOutside;

  /// A larger line, for a page whose main act is searching.
  final bool large;

  @override
  State<KaSearchField> createState() => _KaSearchFieldState();
}

class _KaSearchFieldState extends State<KaSearchField> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
  }

  @override
  void didUpdateWidget(KaSearchField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_changed);
      _focus.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.clear();
    if (widget.onClear != null) {
      widget.onClear!();
    } else {
      widget.onChanged?.call('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final size = widget.large ? 20.0 : 17.0;
    final scaler = MediaQuery.textScalerOf(context);
    final minH = math.max(
      KaA11y.minTarget(context),
      scaler.scale(size) * 1.4 + 16,
    );
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final active = _focus.hasFocus || value.text.isNotEmpty;
        final trailing =
            widget.trailing ??
            (value.text.isNotEmpty
                ? KaCloseButton(
                    key: const ValueKey('ka-search-clear'),
                    tooltip: widget.clearLabel,
                    size: 12,
                    color: ka.inkMuted,
                    onPressed: _clear,
                  )
                : const SizedBox(width: KaSpace.s));
        return AnimatedContainer(
          duration: KaMotion.duration(context, KaMotion.quick),
          constraints: BoxConstraints(minHeight: minH),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? ka.ink : ka.hairline,
                width: active ? KaRules.rule : KaRules.rule * 0.8,
              ),
            ),
          ),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: KaMotion.duration(context, KaMotion.quick),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: KaPivotDot(
                  key: ValueKey(active),
                  size: widget.large ? 9 : 8,
                  hollow: !active,
                  color: active ? ka.accent : ka.inkMuted,
                ),
              ),
              const SizedBox(width: KaSpace.m),
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  autofocus: widget.autofocus,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  onTapOutside: widget.onTapOutside,
                  textInputAction: TextInputAction.search,
                  cursorColor: ka.accent,
                  cursorWidth: 2,
                  style: ka.serif(size: size),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    hintText: widget.hint,
                    hintMaxLines: 1,
                    hintStyle: ka.serif(
                      size: size,
                      color: ka.inkMuted,
                      style: FontStyle.italic,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: KaSpace.m,
                    ),
                  ),
                ),
              ),
              trailing,
            ],
          ),
        );
      },
    );
  }
}
