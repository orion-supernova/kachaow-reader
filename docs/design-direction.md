# Design direction: Ink & Light

Ka-Chaow should feel like a well-made book, not a mobile app. **The book is
the interface.** Screens are set like printed pages: big display type and
numerals, small capitals for labels, hairline rules, a wider inner margin
than outer, notes in the margin, the odd drop cap. Books are real objects
with a spine, a block of pages and a shadow, and they stand on shelves.
The surface is a material: **ink** in the dark themes (warm blacks with a
fine grain), **paper** in the light theme (warm stock with fibres). A desk
lamp (the cover's colour pooled behind the content) is the only light.

The brand mark is the **red pivot dot**, the letter your eye fixes on in
Speed mode. It is the cursor in a search line, the end of every progress
line, the selected tab, the active segment, the point of the Ask mark, the
dot in the Pro seal and the loading pulse. Use it with restraint: one dot
per idea, never decoration.

There are no sparkles, stars or crowns anywhere. The assistant is a note
in the margin (the Ask mark). Pro is a printer's seal (the Ka-Chaow seal).

This page replaces the "glass" direction in [Design system](design-system.html)
for everything outside the reader. Tokens there still apply.

## The one rule: change it in one place

Every decision has one source of truth, and feature code composes shared
pieces rather than rebuilding them.

| Decision | Source of truth |
| --- | --- |
| Colour | `KaTheme` (`lib/core/theme/ka_theme.dart`): `canvas`, `surface`, `surfaceRaised`, `ink`, `inkMuted`, `inkFaint`, `hairline`, `accent` |
| Type | `KaTypeScale` on `KaTheme` (`ka_tokens.dart`): `display()`, `displayXL`, `displayNumeral()`, `smallCaps()`, `marginNote`, `serif()`, `ui()` |
| Space, grid | `KaSpace` steps, `KaGrid.inner/outer/section`, `KaRules` (rule weights, dot size) |
| Radius | `KaRadius` (`button` = 3: printed corners, not pills) |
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
component in the current theme. Debug builds open it from Settings → About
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
(`KaButton`, `KaIconButton`, `KaGlassIconButton`, `ReaderTopButton`);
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
leading, onTap, semanticLabel})`, a title, a dotted leader and a folio (a
page number, a percentage, New), with hairlines between entries.

### Lists and headers (`ka_surfaces.dart`, `ka_states.dart`)

| Component | When to use |
| --- | --- |
| `KaGroup({header, footer, children})` | A ruled list: small-caps header and section rule, hairlines between rows, footer as a margin note. No card behind it |
| `KaListRow({title, subtitle, value, leading, trailing, onTap})` | A row in a group: serif title, value in italic serif, small chevron |
| `KaIconBadge({icon or mark, color})` | A row's leading glyph: ink glyph with a coloured dot (not a tinted tile) |
| `KaSectionHeader({title, detail, actionLabel, onAction})` | A section on a page: display title, rule, margin-note detail, small-caps action with the dot |
| `KaLargeTitle` (`lib/core/widgets/ka_page.dart`) | A page title: display type, the dot, optional double rule |
| `KaPage` | The page scaffold: paper, lamplight, large title, compact bar on scroll (paper and a rule, no blur), back |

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

- **Tab bar** (`KaNavBar`): the tab names as small-caps words over a top
  rule on paper; the red dot slides to sit above the chosen tab. Each tab
  is a labelled button with its selected state; the bar grows with text
  size (clamped at 1.6×) and reserves the home indicator. Phones only; wide
  windows keep the sidebar.
- **Open the book** (`KaBookOpenRoute`, `bookOpenRoute()` in
  `reader_dock.dart`): from a registered cover (`KaBookOrigin`), the book
  lifts, its cover swings open on the spine and the page spreads to fill
  the screen; closing plays it back. Under reduce motion, or with no cover
  on screen, it fades. Nothing animates once the reader is open.

## Motion

- Signature: the dot. It slides between tabs and segments, pulses while
  loading, leads a primary label, ends every progress line.
- Pages turn: top-level surfaces cross-fade and slide a little, like
  turning a leaf; books open from their cover.
- Sheets rise on the emphasized curve and drop faster than they came.
- Reduce motion: every transition becomes a fade or appears at once;
  pulses stand still.
- Never animate while someone is reading.

## Home and library

- **You left off here.** The book you were reading, as an object beside the
  sentence where you stopped, set in that book's reading font: the words
  you've read in ink, the pivot dot where you are, what follows in muted
  ink. Title in display type, author as a margin note, a dot progress line,
  then **Continue** (primary) and **Listen** (plain). Tapping the cover or
  Continue opens the book. At large text sizes the spread stacks.
- **Shelves.** Jump back in and Recently added are shelves of book objects
  on a plank, with title and progress set under each.
- **The bookcase.** All books is a grid of book objects; each row stands on
  one plank (the tiles carry their stretch of shelf into the gap).
- **Collections** are words in small caps with their colour dot; the
  chosen one is led by the red dot.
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

## Guidance for phase 2

Use the components above; don't rebuild them. In particular:

- **Reader modes.** The reading surface itself stays as it is (no grain on
  the page, nothing moving while reading). Restyle the chrome: the glass
  circles (`ReaderTopButton`, `KaGlassIconButton`) become bare ink glyphs
  on a paper band with a rule, the mode picker and Aa sheet become
  `KaSheet` panels with `KaSheetHeader`, `KaSegmented` and `KaSwitch`.
  The contents list should be a `KaIndexRow` index with folios (today the
  current chapter is a tinted rounded card: make it the dot plus ink
  instead). In Read mode, move the "more" (…) button from the top right
  to the bottom right, into the action bar beside full screen.
- **Stats.** Big numbers in `ka.displayNumeral`, labels in small caps,
  charts drawn as ink lines ending in the dot, hairlines instead of cards.
  The streak badge's ring is already a hairline.
- **Onboarding.** Book objects and drop caps; `KaButton` primary for the
  one way forward; no illustrations with gradients.
- **Paywall.** The hero capsule and the tier picker already use the seal.
  Replace the rounded tinted tier cards with ruled panels; feature lists
  with `KaIconBadge`. The night panel takes the ink theme for its
  contents (`NightPanel` wraps them in it).
- **Settings.** Groups are already `KaGroup` and rows `KaListRow`; the Pro
  card is still a rounded night card; make it a ruled panel with the seal.
  `SettingChoiceChips` should become `KaSegmented` or small-caps words.
- **Social and clubs.** Avatars as ink monograms in a ring; lists as
  `KaGroup`; invitations as `KaSheet` with `KaSheetHeader`.
- **Sheets and dialogs.** All through `showKaSheet` / `showReaderPanel`
  and `showKaDialog`. Menus anchored to a button (`showReaderChoiceMenu`,
  `showLineGuideMenu`, the mode picker, `showLibraryMenu`) are still their
  own popovers: give them the `KaSheet(deckle: false)` material.
- Before adding a widget to a feature, check the gallery. If a pattern
  appears twice, it belongs in `lib/core/ui/`.

## What is not migrated yet

- Literals: the baseline lists them per file (colours mostly in covers,
  charts, celebration art and the paywall; durations in reader motion).
- The reader chrome (glass buttons, action bar, mode picker, Aa sheet,
  contents rows), stats, onboarding, paywall layout, settings previews,
  social and clubs layouts: they compose the new components where they
  use shared ones, but their own layouts are unchanged.
- Anchored popover menus (listed above) keep their own rounded cards.
