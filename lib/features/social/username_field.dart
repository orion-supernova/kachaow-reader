import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'convex_client.dart';
import 'social_api.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';
import 'username_rules.dart';
import '../../core/theme/ka_pigments.dart';

/// What the field knows about the handle typed so far.
enum UsernameHint { empty, checking, available, yours, taken, invalid, error }

/// A `@handle` field with a live availability line: shape rules answer at
/// once on the device, then (after ~300 ms of quiet) the server says
/// available / taken / not allowed. Only a hint: the claim is the real
/// check. Suggestions, when given, sit under it as tappable chips.
class UsernameField extends ConsumerStatefulWidget {
  const UsernameField({
    super.key,
    required this.controller,
    this.onChanged,
    this.suggestions = const [],
    this.autofocus = false,
  });

  final TextEditingController controller;

  /// Called with the current hint whenever it changes.
  final ValueChanged<UsernameHint>? onChanged;
  final List<String> suggestions;
  final bool autofocus;

  static const debounce = KaMotion.beat;

  @override
  ConsumerState<UsernameField> createState() => _UsernameFieldState();
}

class _UsernameFieldState extends ConsumerState<UsernameField> {
  Timer? _debounce;
  UsernameHint _hint = UsernameHint.empty;
  String? _reason;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    if (widget.controller.text.isNotEmpty) _changed();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _debounce?.cancel();
    super.dispose();
  }

  void _set(UsernameHint hint, [String? reason]) {
    if (!mounted) return;
    if (hint == _hint && reason == _reason) return;
    setState(() {
      _hint = hint;
      _reason = reason;
    });
    widget.onChanged?.call(hint);
  }

  String _last = '';

  void _changed() {
    final text = widget.controller.text;
    if (text == _last) return;
    _last = text;
    _debounce?.cancel();
    final seq = ++_seq;
    if (text.trim().isEmpty) return _set(UsernameHint.empty);
    final shape = UsernameRules.shapeProblem(text);
    if (shape != null) return _set(UsernameHint.invalid, shape);
    _set(UsernameHint.checking);
    _debounce = Timer(UsernameField.debounce, () => _check(text, seq));
  }

  Future<void> _check(String text, int seq) async {
    try {
      final r = await ref
          .read(socialApiProvider)
          .checkUsername(
            text,
            deviceId: ref.read(socialPrivacyProvider).deviceId,
          );
      if (seq != _seq) return;
      _set(switch (r.status) {
        UsernameStatus.available => UsernameHint.available,
        UsernameStatus.yours => UsernameHint.yours,
        UsernameStatus.taken => UsernameHint.taken,
        UsernameStatus.invalid => UsernameHint.invalid,
      }, r.reason);
    } on ConvexException catch (e) {
      if (seq != _seq) return;
      _set(
        UsernameHint.error,
        e.code == 'rate_limited' ? 'rate_limited' : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final (String line, Color color, IconData? icon) = switch (_hint) {
      UsernameHint.empty => (l10n.socialUsernameRules, ka.inkMuted, null),
      UsernameHint.checking => (l10n.socialUsernameChecking, ka.inkMuted, null),
      UsernameHint.available => (
        l10n.socialUsernameAvailable,
        KaPigments.sea,
        context.icons.check,
      ),
      UsernameHint.yours => (
        l10n.socialUsernameYours,
        KaPigments.sea,
        context.icons.check,
      ),
      UsernameHint.taken => (
        l10n.socialUsernameTaken,
        ka.accent,
        context.icons.error,
      ),
      UsernameHint.invalid => (
        usernameReasonText(l10n, _reason),
        ka.accent,
        context.icons.error,
      ),
      UsernameHint.error => (
        _reason == 'rate_limited'
            ? l10n.socialErrRateLimited
            : l10n.socialErrOffline,
        ka.inkMuted,
        null,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          autofocus: widget.autofocus,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          keyboardType: TextInputType.visiblePassword,
          inputFormatters: usernameInputFormatters,
          style: ka.ui(size: 16),
          decoration: socialFieldDecoration(
            ka,
            hint: l10n.socialUsernameHint,
            prefixText: '@',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(icon, size: 15, color: color),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  line,
                  style: ka.ui(size: 13, color: color).copyWith(height: 1.35),
                ),
              ),
            ],
          ),
        ),
        if (widget.suggestions.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in widget.suggestions)
                KaPressable(
                  onTap: () {
                    widget.controller.text = s;
                    widget.controller.selection = TextSelection.collapsed(
                      offset: s.length,
                    );
                  },
                  pressedScale: 0.95,
                  // A suggestion is a word with a hollow dot, like a plain
                  // button: tap to take it.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const KaPivotDot(size: KaRules.dot - 1, hollow: true),
                        const SizedBox(width: KaSpace.xs + 2),
                        Text('@$s', style: ka.serif(size: 15)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
