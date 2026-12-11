import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../library/cover_generator.dart';
import '../social/social_widgets.dart';
import 'club_models.dart';

/// Small pieces the club screens share.

/// "42%" (Turkish "%42"), with one decimal below 10 ("0.5%").
String pctLabel(AppLocalizations l10n, double pct) {
  final p = pct.clamp(0, 100).toDouble();
  final n = p >= 10 || p == p.roundToDouble()
      ? '${p.round()}'
      : NumberFormat('0.0', l10n.localeName).format(p);
  return l10n.clubPct(n);
}

/// Where a post sits, for its header: "Chapter 3 · 42%", "The Letter ·
/// 42%" or just "42%".
String postPlaceLabel(AppLocalizations l10n, ClubPost post) {
  final pct = pctLabel(l10n, post.positionPct);
  final title = post.chapterTitle;
  if (title != null && title.isNotEmpty) return '$title · $pct';
  final index = post.chapterIndex;
  if (index != null) return '${l10n.clubChapter(index + 1)} · $pct';
  return pct;
}

/// Where a group of hidden posts sits: a chapter number or a rough place,
/// never anything that could spoil.
String aheadPlaceLabel(AppLocalizations l10n, AheadGroup group) {
  final index = group.chapterIndex;
  if (index != null) return l10n.clubChapter(index + 1);
  return l10n.clubAroundPct(pctLabel(l10n, group.fromPct));
}

/// The colour a club's book lights its page with: the generated jacket's
/// own colour, so the club page and the book's cover agree.
Color clubTone(ClubBook? book, KaTheme ka) {
  if (book == null) return ka.accent;
  final (palette, _) = coverDesignFor(book.title, book.author);
  return palette.paper;
}

/// A club's mark: its emoji or its initials as a monogram, ringed in the
/// colour of its book's jacket.
class ClubBadge extends StatelessWidget {
  const ClubBadge({
    super.key,
    required this.name,
    this.emoji,
    this.book,
    this.size = 44,
  });

  final String name;
  final String? emoji;
  final ClubBook? book;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (palette, _) = book == null
        ? (kCoverPalettes[stableCoverHash(name) % kCoverPalettes.length], null)
        : coverDesignFor(book!.title, book!.author);
    // The club's monogram, ringed in its book's jacket colour.
    return KaMonogram(
      text: emoji ?? SocialAvatar.initialsOf(name),
      color: palette.paper,
      size: size,
    );
  }
}

/// Everyone's place in the club book on one calm bar: small avatars along
/// a track, yours ringed in the accent. Hidden progress and not-started
/// members sit in a quiet row under it. Screen readers get one sentence.
class ClubProgressBar extends StatelessWidget {
  const ClubProgressBar({super.key, required this.members});

  final List<ClubMember> members;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final placed = [
      for (final m in members)
        if (m.finished || m.progressPct != null) m,
    ]..sort((a, b) => _pct(a).compareTo(_pct(b)));
    final quiet = [
      for (final m in members)
        if (!m.finished && m.progressPct == null) m,
    ];
    final summary = [
      for (final m in members)
        m.finished
            ? l10n.clubMemberFinished(m.person.name)
            : m.progressHidden && !m.me
            ? l10n.clubMemberReading(m.person.name)
            : m.progressPct == null
            ? l10n.clubMemberNotStarted(m.person.name)
            : l10n.clubMemberAt(m.person.name, pctLabel(l10n, m.progressPct!)),
    ].join(', ');
    const avatar = 26.0;
    return Semantics(
      label: summary,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: avatar + 22,
              child: LayoutBuilder(
                builder: (context, c) {
                  final w = c.maxWidth - avatar;
                  // Avatars on the same spot step up so all stay visible.
                  final lanes = <double>[];
                  final children = <Widget>[];
                  for (final m in placed) {
                    final x = (_pct(m) / 100) * w;
                    var lane = 0;
                    while (lane < lanes.length &&
                        (x - lanes[lane]).abs() < avatar * 0.7) {
                      lane++;
                    }
                    if (lane == lanes.length) {
                      lanes.add(x);
                    } else {
                      lanes[lane] = x;
                    }
                    children.add(
                      Positioned(
                        left: x,
                        bottom: 10 + (lane.clamp(0, 2)) * 8.0,
                        child: SocialAvatar(
                          name: m.person.name,
                          seed: m.person.userId,
                          size: avatar,
                          highlight: m.me,
                        ),
                      ),
                    );
                  }
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: avatar / 2,
                        right: avatar / 2,
                        bottom: 4,
                        child: const KaRule.section(),
                      ),
                      ...children,
                    ],
                  );
                },
              ),
            ),
            if (quiet.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.clubNotStartedLine(
                  quiet
                      .map((m) => m.me ? l10n.clubYou : m.person.name)
                      .join(', '),
                ),
                style: ka.marginNoteSmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  static double _pct(ClubMember m) => m.finished ? 100 : (m.progressPct ?? 0);
}

/// An unread count: the pivot dot and the number beside it, in ink.
class UnreadDot extends StatelessWidget {
  const UnreadDot({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const KaPivotDot(),
        const SizedBox(width: KaSpace.xs + 2),
        Text(
          count > 99 ? '99+' : '$count',
          style: ka.tabular(ka.smallCaps(size: 13, color: ka.ink)),
        ),
      ],
    );
  }
}

/// A one-line explanation with an optional action, for offline and error
/// states inside a page.
class ClubNotice extends StatelessWidget {
  const ClubNotice({super.key, required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: ka.serif(
              size: 15.5,
              color: ka.inkMuted,
              style: FontStyle.italic,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            KaButton(
              label: action!,
              style: KaButtonStyle.tonal,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}
