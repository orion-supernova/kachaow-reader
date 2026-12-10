import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import 'book_typography.dart';
import 'paged/book_layout.dart';

/// Page numbers like a printed book's: "Page 9 of 212" for the whole book.
///
/// The paged surface lays the book out lazily, a section at a time, so for
/// a moment after opening (or after a font change re-flows it) only some
/// sections have real pages. Until the rest are set, totals are estimated
/// from the pages already laid out — tokens per page at the current
/// typography — and shown as "~212"; the estimate is held steady (see
/// [CalmCount]) and swapped for the exact count once pagination completes.
/// The scrolling surface has no pages at all, so it reports the same kind
/// of estimate, calibrated by the paged layout whenever one was set for the
/// same typography.

/// A page number or count, exact or estimated.
@immutable
class PageCount {
  const PageCount(this.value, {this.exact = true});

  final int value;
  final bool exact;

  /// "212", or "~212" for an estimate.
  String get label => exact ? '$value' : '~$value';

  @override
  bool operator ==(Object other) =>
      other is PageCount && other.value == value && other.exact == exact;

  @override
  int get hashCode => Object.hash(value, exact);

  @override
  String toString() => label;
}

/// Whole-book page numbers from a (possibly still paginating) [BookLayout].
class LayoutPageNumbers {
  LayoutPageNumbers(this.layout);

  final BookLayout layout;

  int _sectionEnd(int s) => s + 1 < layout.sections.length
      ? layout.sections[s + 1].startToken
      : layout.tokens.length;

  int _sectionTokens(int s) =>
      math.max(0, _sectionEnd(s) - layout.sections[s].startToken);

  /// Average tokens per page over the sections laid out so far.
  double? get tokensPerPage {
    var tokens = 0, pages = 0;
    for (var s = 0; s < layout.sections.length; s++) {
      final p = layout.pagesIfReady(s);
      if (p == null) continue;
      pages += p.length;
      tokens += _sectionTokens(s);
    }
    if (pages == 0 || tokens == 0) return null;
    return tokens / pages;
  }

  /// Pages of section [s]: real once laid out, else estimated.
  double _pagesOf(int s, double tpp) {
    final p = layout.pagesIfReady(s);
    if (p != null) return p.length.toDouble();
    return math.max(1.0, _sectionTokens(s) / tpp);
  }

  /// Pages in the whole book.
  PageCount? get total {
    final exact = layout.totalPages;
    if (exact != null) return PageCount(exact);
    final tpp = tokensPerPage;
    if (tpp == null) return null;
    var n = 0.0;
    for (var s = 0; s < layout.sections.length; s++) {
      n += _pagesOf(s, tpp);
    }
    return PageCount(n.round(), exact: false);
  }

  /// 1-based page of [ref] in the whole book.
  PageCount? pageOf(PageRef ref) {
    final g = layout.globalPageIndex(ref);
    if (g != null) return PageCount(g + 1);
    final tpp = tokensPerPage;
    if (tpp == null) return null;
    var n = 0.0;
    for (var s = 0; s < ref.section; s++) {
      n += _pagesOf(s, tpp);
    }
    return PageCount(n.round() + ref.page + 1, exact: false);
  }

  /// 0-based page of [token]: exact when its section and every one before
  /// it are laid out, else estimated.
  int? pageIndexOfToken(int token) {
    final exact = layout.pageOfTokenIfKnown(token);
    if (exact != null) return exact;
    final tpp = tokensPerPage;
    if (tpp == null || layout.sections.isEmpty) return null;
    final s = layout.sectionForToken(token);
    var n = 0.0;
    for (var i = 0; i < s; i++) {
      n += _pagesOf(i, tpp);
    }
    final pages = layout.pagesIfReady(s);
    if (pages != null) {
      // The section itself is laid out: its own page is exact.
      var lo = 0, hi = pages.length - 1;
      while (lo < hi) {
        final mid = (lo + hi + 1) >> 1;
        if (pages[mid].startToken <= token) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      return n.round() + lo;
    }
    final into = token - layout.sections[s].startToken;
    return (n + into / tpp).floor();
  }

  /// 0-based first page of [chapter], exact or estimated.
  int? chapterStartPage(int chapter) {
    final exact = layout.chapterStartPage(chapter);
    if (exact != null) return exact;
    if (chapter < 0 || chapter >= layout.chapters.length) return null;
    return pageIndexOfToken(layout.chapters[chapter].startToken);
  }
}

/// Pages per section of the book — the shape of a pagination — so page
/// numbers can be worked out where no layout is at hand (the scrolling
/// surface). Every section starts on a fresh page, like a chapter does.
@immutable
class PageFlow {
  /// [sectionStarts] and [sectionPages] run in step, one per section.
  const PageFlow({
    required this.sectionStarts,
    required this.sectionPages,
    required this.length,
  });

  /// From a layout: real page counts where sections are laid out, the
  /// estimate elsewhere.
  factory PageFlow.ofLayout(BookLayout layout) {
    final numbers = LayoutPageNumbers(layout);
    final tpp = numbers.tokensPerPage ?? 1;
    return PageFlow(
      sectionStarts: [for (final s in layout.sections) s.startToken],
      sectionPages: [
        for (var s = 0; s < layout.sections.length; s++)
          numbers._pagesOf(s, tpp),
      ],
      length: layout.tokens.length,
    );
  }

  /// Estimated from [tokensPerPage] (a full page's worth), each section's
  /// last page partly filled.
  factory PageFlow.estimate({
    required List<BookSection> sections,
    required int length,
    required double tokensPerPage,
  }) {
    final starts = [for (final s in sections) s.startToken];
    return PageFlow(
      sectionStarts: starts,
      sectionPages: [
        for (var i = 0; i < starts.length; i++)
          math
              .max(
                1,
                (((i + 1 < starts.length ? starts[i + 1] : length) -
                            starts[i]) /
                        tokensPerPage)
                    .ceil(),
              )
              .toDouble(),
      ],
      length: length,
    );
  }

  final List<int> sectionStarts;
  final List<double> sectionPages;
  final int length;

  int get total => math.max(1, sectionPages.fold(0.0, (a, b) => a + b).round());

  /// 0-based page showing [token].
  int pageIndexOf(int token) {
    if (sectionStarts.isEmpty) return 0;
    var s = 0;
    while (s + 1 < sectionStarts.length && sectionStarts[s + 1] <= token) {
      s++;
    }
    var before = 0.0;
    for (var i = 0; i < s; i++) {
      before += sectionPages[i];
    }
    final end = s + 1 < sectionStarts.length ? sectionStarts[s + 1] : length;
    final span = math.max(1, end - sectionStarts[s]);
    final int into = ((token - sectionStarts[s]) / span * sectionPages[s])
        .floor()
        .clamp(0, math.max(0, sectionPages[s].round() - 1));
    return math.min(total - 1, before.round() + into);
  }
}

/// Holds an estimate steady: a new estimate only replaces the shown one
/// when it differs by more than [tolerance] (a fraction), so a total that
/// is still being counted doesn't tick up and down as sections land. An
/// exact value always replaces it.
class CalmCount {
  CalmCount({this.tolerance = 0.04});

  final double tolerance;
  PageCount? _shown;

  PageCount? get shown => _shown;

  PageCount? settle(PageCount? next) {
    final shown = _shown;
    if (next == null) return shown;
    if (next.exact || shown == null || shown.exact) return _shown = next;
    final drift = (next.value - shown.value).abs() / math.max(1, shown.value);
    if (drift > tolerance) _shown = next;
    return _shown;
  }

  void reset() => _shown = null;
}

/// What a paged layout learned about the book at a given typography, kept
/// so the scrolling surface numbers its estimated pages the same way.
@immutable
class PageFlowMetrics {
  const PageFlowMetrics({
    required this.typography,
    required this.surface,
    required this.flow,
    required this.exact,
  });

  final BookTypography typography;

  /// The window the paged layout was set for.
  final Size surface;

  /// The layout's pages per section.
  final PageFlow flow;

  /// From a fully paginated book (else from the sections laid out so far).
  final bool exact;

  bool matches(BookTypography t, Size size) =>
      t == typography &&
      (size.width - surface.width).abs() < 1 &&
      (size.height - surface.height).abs() < 1;
}

/// The text block a page of [surface] would have (paged mode's frame:
/// header and footer bands, a ~70-character measure at most), for
/// estimating pages where there are none.
Size estimatedPageTextBlock(
  Size surface,
  AppSettings s, {
  EdgeInsets padding = EdgeInsets.zero,
}) {
  final spread = showsSpread(s.pageSpread, surface);
  final width = spread ? surface.width / 2 : surface.width;
  final margin = bookPageMargin(
    s,
    width,
    spread: spread,
    insets: spread ? EdgeInsets.zero : padding,
  );
  const header = kBookHeaderBand, footer = kBookFooterBand;
  final height =
      surface.height - padding.top - padding.bottom - header - footer;
  return Size(math.max(40, width - margin * 2), math.max(40, height));
}

/// Tokens a page holds at [style] in a [block]-sized text block,
/// measured, not guessed: the face's real average character width over a
/// sample of the book's own words, the book's own average word length.
double estimateTokensPerPage({
  required List<Token> tokens,
  required TextStyle style,
  required TextScaler scaler,
  required Size block,
  double paragraphGapLines = 0.45,
}) {
  if (tokens.isEmpty) return 1;
  // A sample from the middle of the book, past any front matter.
  final from = tokens.length ~/ 3;
  final sample = StringBuffer();
  var chars = 0, words = 0, paragraphs = 0;
  int? lastPara;
  for (var i = from; i < tokens.length && words < 400; i++) {
    final t = tokens[i];
    if (sample.isNotEmpty) sample.write(' ');
    sample.write(t.text);
    chars += t.text.length + 1;
    words++;
    if (t.paragraphIndex != lastPara) {
      paragraphs++;
      lastPara = t.paragraphIndex;
    }
  }
  final painter = TextPainter(
    text: TextSpan(text: sample.toString(), style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final charWidth = painter.width / math.max(1, sample.length);
  final lineHeight = painter.preferredLineHeight;
  painter.dispose();
  final charsPerLine = block.width / math.max(0.5, charWidth);
  final wordsPerLine = charsPerLine / math.max(1.0, chars / words);
  // Each paragraph leaves a ragged last line (half a line on average) and
  // a gap after it.
  final wordsPerParagraph = words / math.max(1, paragraphs);
  final linesPerParagraph =
      wordsPerParagraph / math.max(1.0, wordsPerLine) + 0.5 + paragraphGapLines;
  final lines = block.height / math.max(1.0, lineHeight);
  final paragraphsPerPage = lines / linesPerParagraph;
  return math.max(1.0, paragraphsPerPage * wordsPerParagraph);
}

/// The reader's self-paced reading speed, learnt from how long pages and
/// scrolls actually take (like Kindle's time-left), starting from what was
/// learnt in earlier sessions — or, the first time, from the lifetime
/// average or a typical adult pace.
///
/// Learning is an exponential moving average whose step shrinks as
/// evidence piles up (½ for the very first page, settling at
/// [_minWeight]), so a few odd pages can't swing a pace built over weeks.
/// Glances, walk-aways and impossible paces are ignored outright; once the
/// pace is established, samples far from it (a skim, a stare) are too.
/// The learnt pace stays within [kMinLearntWpm]–[kMaxLearntWpm].
///
/// With a [ReadingPaceStore] (by default [ReadingPace.defaultStore], set
/// at start-up) the pace survives restarts: it's written as it's learnt
/// and read back when the next book opens. A pace left untouched for
/// [staleAfter] is trusted less, so it re-learns quickly.
class ReadingPace extends ChangeNotifier {
  ReadingPace({
    double initial = kTypicalReadingWpm,
    ReadingPaceStore? store,
    this.mode = 'read',
    DateTime Function()? now,
  }) : _wpm = initial,
       _store = store ?? defaultStore,
       _now = now ?? DateTime.now {
    final saved = _store?.read(mode);
    if (saved != null && saved.samples >= minTrustedSamples) {
      _wpm = saved.wpm.clamp(kMinLearntWpm, kMaxLearntWpm);
      final stale = _now().difference(saved.updatedAt) > staleAfter;
      _samples = stale
          ? math.min(saved.samples, minTrustedSamples)
          : saved.samples;
      _seeded = true;
      _restored = true;
    }
  }

  /// Where paces are kept unless a pace is given its own store. Set once
  /// at start-up; null (tests, by default) keeps paces in memory only.
  static ReadingPaceStore? defaultStore;

  /// A saved pace needs this many observed samples to be trusted.
  static const minTrustedSamples = 3;

  /// After this long without new samples a saved pace re-learns quickly.
  static const staleAfter = Duration(days: 60);

  static const double _minWeight = 0.08;

  /// Which reading the pace belongs to (kept separately per mode).
  final String mode;

  final ReadingPaceStore? _store;
  final DateTime Function() _now;
  double _wpm;
  bool _seeded = false;
  bool _restored = false;
  int _samples = 0;

  double get wpm => _wpm;

  /// Samples observed so far (including those of earlier sessions).
  int get samples => _samples;

  /// Whether the pace was read back from an earlier session.
  bool get restored => _restored;

  /// A starting pace (e.g. the lifetime average), before anything has
  /// been observed. Engine paces run fast, so it is clamped to a
  /// plausible self-paced range. Ignored once a pace has been learnt.
  void seed(double? wpm) {
    if (_seeded || _samples > 0 || wpm == null || wpm <= 0) return;
    _seeded = true;
    // No notification: seeding happens while the reader builds, and the
    // readout picks the value up on its next rebuild.
    _wpm = wpm.clamp(150.0, 350.0);
  }

  /// [words] were read in [dwell]. Glances (under 2 s) and walk-aways
  /// (over 5 min), and paces no one reads at, are ignored.
  void observe({required int words, required Duration dwell}) {
    if (words <= 0) return;
    final secs = dwell.inMilliseconds / 1000;
    if (secs < 2 || secs > 300) return;
    final sample = words / secs * 60;
    if (sample < 60 || sample > 1000) return;
    // An established pace ignores skims and stares.
    if (_samples >= 5 && (sample > _wpm * 2.5 || sample < _wpm * 0.4)) {
      return;
    }
    final weight = _samples == 0
        ? 0.5
        : math.max(_minWeight, 1 / (_samples + 2));
    _wpm = (_wpm * (1 - weight) + sample * weight).clamp(
      kMinLearntWpm,
      kMaxLearntWpm,
    );
    _samples++;
    _save();
    notifyListeners();
  }

  void _save() {
    if (_samples < minTrustedSamples) return;
    _store?.write(
      mode,
      PaceSnapshot(wpm: _wpm, samples: _samples, updatedAt: _now()),
    );
  }

  /// Minutes to read [words] at this pace (at least 1 for any words).
  int minutesFor(int words) {
    if (words <= 0) return 0;
    return math.max(1, (words / math.max(1, _wpm)).round());
  }
}

/// Bounds of a learnt self-paced pace, in words per minute.
const double kMinLearntWpm = 80;
const double kMaxLearntWpm = 700;

/// A learnt pace, as stored.
@immutable
class PaceSnapshot {
  const PaceSnapshot({
    required this.wpm,
    required this.samples,
    required this.updatedAt,
  });

  final double wpm;
  final int samples;
  final DateTime updatedAt;

  Map<String, Object> toJson() => {
    'wpm': wpm,
    'n': samples,
    'at': updatedAt.toIso8601String(),
  };

  static PaceSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final wpm = json['wpm'], n = json['n'];
    final at = DateTime.tryParse('${json['at']}');
    if (wpm is! num || n is! int || at == null) return null;
    if (!wpm.isFinite || wpm <= 0 || n < 0) return null;
    return PaceSnapshot(wpm: wpm.toDouble(), samples: n, updatedAt: at);
  }
}

/// Keeps learnt paces between sessions, one per reading mode.
abstract class ReadingPaceStore {
  PaceSnapshot? read(String mode);
  void write(String mode, PaceSnapshot pace);
}

/// [ReadingPaceStore] on SharedPreferences (this device's reader).
class PrefsReadingPaceStore implements ReadingPaceStore {
  PrefsReadingPaceStore(this._prefs);

  final SharedPreferences _prefs;

  static String keyFor(String mode) => 'reader.learntPace.v1.$mode';

  @override
  PaceSnapshot? read(String mode) {
    final raw = _prefs.getString(keyFor(mode));
    if (raw == null) return null;
    try {
      return PaceSnapshot.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  void write(String mode, PaceSnapshot pace) {
    _prefs.setString(keyFor(mode), jsonEncode(pace.toJson()));
  }
}

/// A typical adult's silent reading pace for prose.
const double kTypicalReadingWpm = 238;

/// "<1 min", "12 min", "3 h", "3 h 5 min".
String formatReadingTime(AppLocalizations l10n, int minutes) {
  if (minutes < 1) return l10n.lg3LessThanMinute;
  if (minutes < 60) return l10n.lg3Minutes(minutes);
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? l10n.lg3Hours(h) : l10n.lg3HoursMinutes(h, m);
}
