# Design direction: Lamplit, and the app styles

Ka-Chaow should feel like a well-made book in a warm room, not a generic
mobile app. **The book is the interface**: books are real objects with a
spine, a block of pages and a shadow, they stand on shelves and open from
their cover. Around them the app is now a choice of **app styles**
(Settings → Display → App style), each a complete look with its own shapes,
depth, navigation, type pairing and motion. Colour themes (Atelier,
Obsidian, Velocity) stay a separate choice and work in every style.
[App styles](app-styles.html) is the engine and the brief for each style.

**Lamplit** is the default. It merges the warmth of the first design
(soft rounded surfaces, depth, the red pill) with Ink & Light's objects,
type and motion: a reading nook lit by the book you are reading.

- **No boxes, no line clutter.** Content sits on soft cushions (raised
  colour and a soft contact shadow); inside sheets the same cards become
  wells. Rows are parted by faint fading dividers, sections by space. No
  hairline frames, no ruled panels.
- **Light from the book.** The "You left off here" spread sits on a hero
  cushion washed with the cover's colour and lit from the book's corner;
  page titles keep the lamp glow.
- **Soft type.** Fraunces with its SOFT axis at 100 (rounded terminals) for
  display, Hanken Grotesk for the interface, labels in sentence case
  (never shouted small capitals). Margin notes stay in italic serif.
- **Capsules.** Buttons, fields, segmented tracks and switches are
  capsules. The primary action is a red pill with a soft glow.
- **The ribbon dock.** The tab bar floats above the bottom edge as a softly
  lit capsule, icon over label; a red swallowtail ribbon bookmark stands
  out of its top edge over the current tab, and moves (tucking into the
  pages, travelling, rising again) when you change tabs.

**Letterpress** keeps the previous Ink & Light system as a style: printed
pages, hairline rules, small capitals, torn-paper sheets and the running
foot of words. Its description is in the component notes below, which
describe Letterpress faces where they differ.

The brand mark is still the **red pivot dot**, the letter your eye fixes
on in Speed mode, used with restraint: one dot per idea. There are no
sparkles, stars or crowns anywhere. The assistant is a note in the margin
(the Ask mark). Pro is a printer's seal (the Ka-Chaow seal).

## The one rule: change it in one place

Every decision has one source of truth, and feature code composes shared
pieces rather than rebuilding them.

| Decision | Source of truth |
| --- | --- |
| Colour | `KaTheme` (`lib/core/theme/ka_theme.dart`): `canvas`, `surface`, `surfaceRaised`, `ink`, `inkMuted`, `inkFaint`, `hairline`, `accent` |
| App style | `KaTheme.style` (`ka_style.dart`): tokens (shape, depth, lines, type, motion) and a skin (`ka_skin.dart`, `styles/`) that draws every component. Features never name a style |
| Type | `KaTypeScale` on `KaTheme` (`ka_tokens.dart`): `display()`, `displayXL`, `displayNumeral()`, `label()` (the style's label voice), `marginNote`, `serif()`, `ui()`. Use `context.labelCase(text)` with `label()`; `smallCaps()` is Letterpress's voice, not for features |
| Space, grid | `KaSpace` steps, `KaGrid.inner/outer/section`, `KaRules` (rule weights, dot size) |
| Radius | the style's `shape` tokens (`ka.tokens.shape`); `KaRadius` for fixed objects |
| Motion | `KaMotion` durations and curves; `KaMotion.duration(context, …)` honours reduce motion |
| Material | `KaPaper` (grain from one cached tile), `KaLamplight` |
| Icons | `context.icons` (`app_icons.dart`) for everyday glyphs; `KaMark` (`ka_marks.dart`) for the app's own marks |

`test/design_literals_test.dart` holds the line. It counts design literals
(`Color(0x…)`, `TextStyle(`, `fontSize:`, `EdgeInsets.all(<number>)`,
`Icons.*`, `Duration(milliseconds:`) in every file under `lib/features/`
and fails if any file gains one. The recorded counts in
`test/fixtures/design_literals_baseline.json` are the documented allowlist
of what isn't migrated yet; they only go down. After migrating literals
away, lower them with
`UPDATE_DESIGN_BASELINE=1 flutter test test/design_literals_test.dart`.

The component gallery (`lib/core/ui/ka_gallery.dart`) shows every shared
component in the current theme, in any app style (the switch at its top). Debug builds open it from Settings → About
→ Component gallery; the screenshot harness renders it in both themes
(`docs/ui-review/*_50_gallery_*.png`). Add new components there.

## Material

- **Ink (dark).** Canvas `#13110E`, surface `#1B1814`, raised `#231F1A`,
  ink `#F3ECDF`. Warm, never blue-black.
- **Paper (light).** Canvas `#F3EDE1`, surface `#F9F5EC`, raised `#FDFAF3`,
  ink `#1B1712`.
- **Contrast.** Ink on every surface is at least 13.9:1, muted ink at least
  6.9:1, faint ink at least 5.2:1. Body text uses ink or muted ink (AAA);
  faint is for incidental labels only.
- **Grain.** `KaPaper` tiles one 192px image drawn once per theme
  (`KaGrain.tile`), scaled to the device pixel ratio, behind a
  `RepaintBoundary`. No shaders run per frame. The reader page sets its own
  grain to zero: the text you read is never on texture.
- **Lamplight.** `KaLamplight(tone:)` pools the cover's colour, warmed a
  little toward amber, behind the content and fades out before anything
  in the faint tier.

## Type

- **Display** (Fraunces, optical size follows the point size): titles,
  book names, big numbers. `ka.display(size:)`, `ka.displayXL`,
  `ka.displayNumeral(size)`.
- **Small capitals** (Literata true small caps, tracked): every label,
  eyebrow, tab, tag and section header. Always through `KaSmallCaps` or
  `ka.smallCaps()` with `context.upper(text)` (Turkish needs the dotted
  capital İ before the font sets it small).
- **Serif text** (Literata): passages, values in lists, hints in search
  lines. `ka.serif()`.
- **Margin notes** (Literata italic, muted): authors, footers, small
  asides. `KaMarginNote`.
- **Interface sans** (Hanken Grotesk): button labels and dense controls
  only. `ka.ui()`.
- Never underline UI text (`app.dart` guards Flutter's fallback style).

## Components

All live in `lib/core/ui/` and are exported from `ka_ui.dart` unless noted.

### Ink: rules, dots, labels (`ka_ink.dart`)

| Component | API | When to use |
| --- | --- | --- |
| `KaRule` | `KaRule()`, `.hairline()`, `.section()`, `.double()`, `.dotted()` | Hairline between rows; section rule under a header; double rule under a page title; dotted rule ending in the dot to close a block of marginalia |
| `KaPivotDot` | `KaPivotDot({size, color, hollow})` | The brand mark. Selection, the active item, the start of a primary label. Hollow = available but not chosen |
| `KaDotProgress` | `KaDotProgress({value, color, track, thickness, dot, onArt})` | Every progress line. Ends in the dot |
| `KaDotPulse` / `KaLoader` | `KaDotPulse({size, color, semanticLabel})` | Loading. A breathing dot; still under reduce motion |
| `KaDotReveal` | `KaDotReveal({child, origin, delay, duration})` | A reveal that grows from a dot (signature micro-interaction) |
| `KaSmallCaps` | `KaSmallCaps(text, {color, size, dot, header})` | Labels, eyebrows, section names |
| `KaMarginNote` | `KaMarginNote(text, {tick})` | An aside: author, footer, a short note |
| `KaDropCap` | `KaDropCap({text, style, lines, capColor})` | The opening of an editorial passage (an About text, an empty state's story). Never for labels. Not inside intrinsic-size parents |

### Marks (`ka_marks.dart`)

`KaMark(kind, {size, color, filled, semanticLabel})` with
`KaMark.ask()`, `.seal()`, `.ultra()`, `.close()`. Drawn on a 24-unit grid
at the regular icon weight; colour from `IconTheme` unless given.

| Mark | Meaning | Where |
| --- | --- | --- |
| Ask (page with a pencilled question, red dot) | The assistant | Reader top bar, Ask sheet header and empty state, recaps, any feature the assistant writes |
| Seal (ring, serif K, red dot) | Pro | `ProBadge`, paywall, Pro card, locked features; `filled: true` = you have it |
| Ultra seal (scalloped edge) | Ultra | `ProBadge(ultra: true)`, the tier picker |
| Close (two tapered nib strokes) | Close, dismiss, clear | `KaCloseButton`, the reader's close-book button |

To change a mark, change its painter in `ka_marks.dart`: every use follows.
Buttons that take an `IconData` take a `glyph:` widget for marks
(`KaButton`, `KaIconButton`, `ReaderTopButton`);
`KaIconBadge` takes `mark:`; `ProFeatureCopy` carries an optional `mark`.

### Buttons and controls (`ka_controls.dart`, `ka_fields.dart`)

| Component | API | When to use |
| --- | --- | --- |
| `KaButton` primary | `KaButton(label:, onPressed:)` | The one main action on a screen: an ink block with the red dot leading the label. One per screen |
| `KaButton` ink | `style: KaButtonStyle.ink` | A second solid action that must not compete with the primary (no dot) |
| `KaButton` tonal | `style: KaButtonStyle.tonal` | A ruled outline: secondary actions with weight (Write again, Ask about…) |
| `KaButton` plain | `style: KaButtonStyle.plain` | A word with a hollow dot: quiet secondary actions (Listen, Add to collection, Try a free classic). Never underlined |
| `KaIconButton` | `KaIconButton(icon:, tooltip:, onPressed:, glyph:, filled:, selected:)` | A bare ink glyph; `filled` adds a fine ring over art; `selected` puts the dot under it |
| `KaCloseButton` | `KaCloseButton({onPressed, tooltip, word, size, color})` | The only close control. Drawn ×, or the word in small caps (`word:`) with the mark. 44pt target, labelled; defaults to `maybePop` |
| `KaSegmented` | `KaSegmented(value:, options:, onChanged:)` | 2–4 exclusive choices: words over a hairline, the dot glides under the chosen one |
| `KaSwitch` | `KaSwitch(value:, onChanged:)` | On/off: an inked capsule; on fills with ink and carries the red dot |
| `KaTag` | `KaTag(label:, tone:)` | Small-caps status words (New, Finished). `onArt` tones keep a fill over covers |

### Search (`ka_fields.dart`)

`KaSearchField({controller, hint, focusNode, onChanged, onSubmitted,
onClear, clearLabel, autofocus, trailing, onTapOutside, large})`: a line
you write on. A hairline rule turns to ink while active, the pivot dot is
the active marker (hollow at rest), text and hint are serif (hint italic),
and the clear control is `KaCloseButton` (key `ka-search-clear`). Every
search uses it: library, settings (with its platform way out as
`trailing`), the reader's search sheet, licenses.

Results are set as an **index**: `KaIndexRow({title, subtitle, folio,
leading, trailing, onTap, semanticLabel})`, a title, a dotted leader and a
folio (a page number, a percentage, New), with hairlines between entries.
For a table of contents, `current: true/false` reserves a margin and puts
the pivot dot beside the entry you're in (never a tinted card),
`currentLabel` adds a small-caps "You're here" under it, `depth` indents
sub-chapters and `dense` tightens long lists.

Text fields that aren't searches use `kaFieldDecoration(ka, …)` and
`kaFieldText(ka)` (`ka_text_field.dart`): no fill, a hairline that turns to
an ink rule on focus, an italic serif hint. Choices with more than three
options are `KaChoiceWords` (`ka_choice_words.dart`): small-caps words that
wrap, the pivot dot under the chosen one.

### Lists and headers (`ka_surfaces.dart`, `ka_states.dart`)

| Component | When to use |
| --- | --- |
| `KaGroup({header, footer, children})` | A ruled list: small-caps header and section rule, hairlines between rows, footer as a margin note. No card behind it |
| `KaListRow({title, subtitle, value, leading, trailing, onTap})` | A row in a group: serif title, value in italic serif, small chevron |
| `KaIconBadge({icon or mark, color})` | A row's leading glyph: ink glyph with a coloured dot (not a tinted tile) |
| `KaSectionHeader({title, detail, actionLabel, onAction})` | A section on a page: display title, rule, margin-note detail, small-caps action with the dot |
| `KaLargeTitle` (`lib/core/widgets/ka_page.dart`) | A page title: display type, the dot, optional double rule |
| `KaPage` | The page scaffold: paper, lamplight, large title, compact bar on scroll (paper and a rule, no blur), back |

### Panels, figures, slips (`ka_panel.dart`)

| Component | When to use |
| --- | --- |
| `KaRuledPanel({child, eyebrow, mark, selected, onTap})` | Instead of a rounded card: a section rule on top (double when `selected`), a small-caps eyebrow led by the dot, a hairline under. Plans, stats sections, the Pro card, social cards |
| `KaFigure({value, label, note})` / `KaFigureRow({figures})` | A number set as a figure: display numeral over a small-caps label; a row of them divided by vertical hairlines |
| `KaChoiceFrame({child, selected, label, badge})` | A visual choice (a page theme, a font, a Line Guide style): a hairline frame that turns to an ink rule when chosen, the name under it and the pivot dot under that. Give the child its own height |
| `KaSlip({child, liveRegion})` | A small piece of raised paper laid on the page: toasts, undo, hints, the search term in the reader, notices |
| `KaBand({child, edge})` | A paper band with a rule on one edge: the reader's title line and action bar, the library's pinned header |
| `KaMonogram({text, seed, highlight})` (`ka_monogram.dart`) | A person or club: ink initials (or an emoji) in a ring of a pigment chosen from the seed; `highlight` gives a heavy ring and the dot |

### Menus and popovers (`ka_popover.dart`)

Anything anchored to a button opens with `showKaPopover(context, anchor:,
builder:)` or, for a list of choices, `showKaMenu(context, anchor:,
items:)`. The material is `KaPopover`: raised paper with square shoulders
(`KaSheet(deckle: false)`) and a float shadow. A menu is `KaMenu` of
`KaMenuItem({value, label, icon, selected, destructive})`: serif rows with
hairlines between, the pivot dot on the chosen one, a section rule before
destructive ones. `KaMenuRow` is one row for hand-built menus.
`KaAnchoredLayout` places the panel: it grows away from the anchor (above
it in the lower half of the screen, aligned to its nearer edge). Used by
the reader's choice menus, the Line Guide menu, the mode picker and the
library's menus. Reduce motion shows them at once.

### States (`ka_states.dart`)

`KaEmptyState({title, message, icon, art, action, compact})`: a glyph in
an ink ring with the dot, a display title (announced as a heading), the
message in italic serif, an optional action. Loading is `KaLoader` (the
dot pulse). Errors use `KaEmptyState` with an action to retry.

### Sheets (`ka_surfaces.dart`)

Every sheet goes through `showKaSheet(context, builder:)` (phones) or
`showReaderPanel` (the reader; it floats as a panel on wide windows and
calls `showKaSheet` on phones). The material is `KaSheet`: raised paper or
ink with grain, a **deckled (torn) top edge** with a soft shadow, and a
tear line of two short rules instead of a grey grabber. Floating panels
use `KaSheet(deckle: false)`: square shoulders and a straight edge.

The header is `KaSheetHeader({title, eyebrow, onClose, trailing, rule})`:
an optional small-caps eyebrow, the title in display type, `KaCloseButton`
at the end, a section rule under it. Don't add a `KaGrabber` yourself:
`KaSheet` draws it (`showKaSheet(grabber: false)` to leave it out).

### Books (`ka_book.dart`, `lib/features/library/cover_art.dart`)

| Component | When to use |
| --- | --- |
| `KaBookObject({cover, tilt, lift, radius, shadow, pages})` | Any cover shown as a book: contact shadow, page block on the fore-edge, spine shading, lamplight sheen. `tilt` turns it on its spine (0.1–0.2 for a hero) |
| `BookCoverArt` / `BookCoverHero` | A library book's cover on a `KaBookObject`, with its generated or real art, progress and hero tag. `BookCoverHero` registers the cover as an origin for the book-open transition |
| `KaShelfPlank({overhang})` | The board books stand on (a lit top and a front edge) |
| `KaShelf({itemCount, bookBuilder, captionBuilder})` | A horizontal shelf of books over one plank |

### Navigation (`lib/core/nav/`)

- **Tab bar** (`KaNavBar`): drawn by the style (`KaSkin.navBar`). Lamplit:
  the ribbon dock. Letterpress: the tab names as small-caps words over a
  top rule with the red dot sliding above the chosen tab. In every style
  each tab is a labelled button with its selected state, at least 44pt;
  the bar grows with text size (clamped at 1.6×) and reserves the home
  indicator; `KaNavBar.clearance` says how much of the bottom edge it
  covers. Phones only; wide windows keep the sidebar.
- **Open the book** (`KaBookOpenRoute`, `bookOpenRoute()` in
  `reader_dock.dart`): from a registered cover (`KaBookOrigin`), the book
  lifts, its cover swings open on the spine and the page spreads to fill
  the screen; closing plays it back. Under reduce motion, or with no cover
  on screen, it fades. Nothing animates once the reader is open.

## Motion

- Signature (Lamplit): the ribbon travelling between tabs, thumbs gliding
  in segmented tracks, switches filling. (Letterpress: the dot sliding
  between tabs and segments.) The dot still pulses while loading.
- Changing the app style opens the new style out of the preview you
  touched (`KaStyleShift`); under reduce motion it simply changes.
- Each style sets a tempo (`motion.tempo`) that scales every duration.
- Pages turn: top-level surfaces cross-fade and slide a little, like
  turning a leaf; books open from their cover.
- Sheets rise on the emphasized curve and drop faster than they came.
- Reduce motion: every transition becomes a fade or appears at once;
  pulses stand still.
- Never animate while someone is reading.

## Home and library

- **You left off here.** On a hero panel (`KaHeroPanel`, lit by the
  cover's colour in Lamplit). The book you were reading, as an object
  beside the sentence where you stopped, set in that book's reading font: the words
  you've read in ink, the pivot dot where you are, what follows in muted
  ink. Title in display type, author as a margin note, a dot progress line,
  then **Continue** (primary) and **Listen** (plain). Tapping the cover or
  Continue opens the book. At large text sizes the spread stacks.
- **Shelves.** Jump back in and Recently added are shelves of book objects
  on a plank, with title and progress set under each.
- **The bookcase.** All books is a grid of book objects; each row stands on
  one plank (the tiles carry their stretch of shelf into the gap).
- **Collections** are labels with their colour dot (in the style's label
  voice); the chosen one is led by the red dot.
- **Search** is the editorial line; results are an index.
- **Empty library.** Three generated books on a shelf, a display title, the
  invitation opened with a drop cap, one primary "Add your first book", a
  plain "Try a free classic", the formats as a line of small capitals.

## Book detail

The title page of a fine edition: the book tilted under its own lamplight,
its facts (format, pages, chapters, language) as marginalia beside it; the
title in the largest display type; the author as a margin note; the
progress line with time left; one primary action; a plain "Add to
collection"; collections as words with dots; "Your reading" as display
numerals between hairlines; About with a drop cap; Details as a ruled list.

## The reader

The reading surface stays as it is: no grain on the page, nothing moving
while you read. The chrome is set like a book's running head and foot:

- **Title line.** A paper band with a rule under it: the book's title in
  small caps, a small dot, the chapter in italic serif. Bare ink glyphs at
  the ends (no glass circles), a few points down so a drag from the very
  top edge still turns the page.
- **Action bar.** A paper band with a rule over it, the same in every mode.
  The mode (glyph, small-caps name and a chevron) on the left; contents,
  Aa, bookmark, full screen and **more (…)** on the right, the more glyph
  last. The scrubber is a hairline with ink fill and the pivot dot as its
  knob (hollow when locked); the readout is italic serif figures.
- **Mode picker, choice menus, Line Guide menu** are popovers (above).
- **Aa, the reader menu, contents, search** are `KaSheet` panels with
  `KaSheetHeader`, `KaSegmented`, `KaSwitch` and `KaChoiceFrame`. Contents
  is a `KaIndexRow` index with the dot in the margin beside the current
  chapter and "You're here" under it; bookmarks and notes are ruled index
  entries, never tinted cards. Notes filter by small-caps "All" and the
  ink dots, ringed in ink when chosen.
- **Listen and Speed** follow the same bands and glyphs. The narrated
  sentence sits between two rules on the page; the cover is the book
  object, turned a little on its spine. Notices (Take a break, the
  screen-reader notice, undo, hints) are `KaSlip`s.

## Other screens

- **Settings index.** The reading categories (Reading, Pages, Pacing,
  Audio) open the page as one unheaded group, since each row names itself;
  Goals, App (Display, language), Social, Getting started and Support
  follow under their headers, About last on its own. No header repeats the
  name of the only row beneath it.
- **Display** opens with **App style** (live miniatures of each style),
  then Theme.
- **Library.** The pinned header turns to solid paper within a few points
  of scrolling, with a band rule under it, so books never show through.
- **Stats.** Sections are `KaRuledPanel`s; numbers are figures; the goal
  ring is an ink ring with the dot; the 7/14-day chart is stems ending in
  dots with a dotted goal line labelled in the margin; the heatmap is a
  dot calendar.
- **Paywall and Pro.** Plans, tiers and notices are ruled panels with the
  seal; the compare table uses filled and hollow dots; benefits use
  `KaIconBadge`. The Pro card in Settings is a ruled panel with the seal.
- **Settings.** Category pages open with their blurb; values are italic
  serif; choices are `KaSegmented` (up to three) or `KaChoiceWords`.
- **Onboarding.** Paper plates with hairline frames for the demos, choices
  as ruled rows with the dot, a dotted progress line, drop caps on the
  welcome and first-book steps, the sample book standing on a shelf.
- **Social and clubs.** `KaMonogram` avatars and badges, ruled panels for
  cards, writing-line fields, the dot plus a number for unread counts.
- **Ask** is a note in the margin: a writing line with the dot, your
  question in italic serif ruled off at the side, quick prompts as an index.
- **Toasts** are slips; dialogs use the shared field style.

Before adding a widget to a feature, check the gallery. If a pattern
appears twice, it belongs in `lib/core/ui/`.

## What is not migrated yet

- Literals: 42 remain (from 451). They are timers in logic (playback,
  notifications, the page-turn physics), book typography sizes that follow
  the reader's own settings, and text painted at fixed sizes inside the
  settings previews and celebration art.
- `GoalHistoryCard` (Milestones), `TryItPill` and `PreviewCard` in the
  settings previews are still rounded.
- The account, profile-setup and club screens use the shared pieces but
  keep their own layouts.
- `KaGlass` is left only on the mini player, which floats over moving
  content. The glass button (`KaGlassIconButton`) is gone.
