/// The Line Guide's look and behaviour choices, and the Read-mode bottom
/// bar's readout. Kept apart from [AppSettings] so the settings file only
/// carries the fields.
library;

/// How the Line Guide marks the lines being read.
///
///  * [dim] — the band stays lit, the rest of the page fades toward the
///    paper (Apple Books' Line Guide, Immersive Reader's line focus).
///  * [tint] — a soft highlighter wash behind the band; the rest of the
///    page is left alone (Kindle's and Helperbird's tinted ruler).
///  * [underline] — a slim rule under the current line, like a finger or
///    a card held under it (BeeLine-style tracking, the classic "ruler").
///  * [window] — a reading window: the rest of the page frosts and dims
///    softly, the band stays sharp.
enum LineGuideStyle { dim, tint, underline, window }

/// The colour of a tinted band or an underline. Each has a light-paper and
/// a dark-paper value, so it reads on every theme.
enum LineGuideTint { yellow, blue, green, rose, neutral }

/// Where the band lands after a page turn.
///
///  * [top] — back to the first lines of the new page (forward turns),
///    like moving a card back up to the top.
///  * [samePlace] — the same height on the page it was on, so the eye
///    never has to move.
enum LineGuideNewPage { top, samePlace }

/// What the Read-mode bottom bar shows under the scrubber. Tapping the
/// readout cycles through these, like Kindle's footer.
///
///  * [pages] — "Page 9 of 212" over "3 pages left in chapter".
///  * [time] — "6 min left in chapter" over "3 h 10 min left in book".
///  * [percent] — "42%" over the chapter title.
enum PageReadout { pages, time, percent }

/// The Line Guide's own auto-advance speed bounds (0 = follow the reading
/// pace).
const int kLineGuideMinWpm = 80;
const int kLineGuideMaxWpm = 600;

/// Band padding bounds, in logical pixels above and below the lines.
const double kLineGuideMaxPadding = 14;
