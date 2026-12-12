# App styles

Ka-Chaow Reader lets a reader choose how the whole app looks and moves: its
**app style**. A style is not a colour scheme. Colour themes (Atelier,
Obsidian, Velocity, and the reader's page themes) stay a separate, orthogonal
choice: every style works in every theme. A style decides shapes, depth,
surfaces, navigation, type pairing, label voice and motion.

This page is the contract for building one. Stage 1 shipped the engine and
two styles (Lamplit, the default, and Letterpress). Stage 2 adds the four
briefed below, one agent per style, each touching only its own files.

## How it works

```
AppSettings.appStyle (KaStyle)            persisted, default lamplit
        │
        ▼
KaTheme.resolve(themeId, appStyle)        lib/core/theme/ka_theme.dart
        │  palette (theme) + KaStyleData (style)
        ▼
KaTheme.style ──► tokens (KaStyleTokens)  shape · depth · lines · type · motion
              └─► skin   (KaSkin)         the visual face of every component
```

- **`KaStyle`** (`lib/models/app_settings.dart`): the enum of every style,
  implemented or briefed: `lamplit, letterpress, cutPaper, aura, kachaow,
  still`. All names and blurbs already exist in both languages
  (`styleCutPaper`, `styleCutPaperBlurb`, …), so a new style needs no copy.
- **`KaStyleData`** (`lib/core/theme/ka_style.dart`): `id`, `tokens`, `skin`.
  One `const` per style.
- **`KaStyleTokens`**: the numbers components and the base skin read.
  - `shape`: `control`, `card`, `sheet`, `popover`, `chip` radii, and
    `capsuleControls` (buttons, fields and tracks fully rounded).
  - `depth`: `shadow` (multiplies every `KaShadows`), `grain` (multiplies
    the theme's paper grain), `vignette`, `lamplight` (the warm glow behind
    page titles).
  - `lines`: `mode` (`ruled` draws rules, `soft` uses fading dividers
    between rows and space between sections, `none` uses space only) and
    `leaders` (dot leaders in contents rows).
  - `type`: `display` family plus Fraunces axes (`displaySoft`,
    `displayWonk`, `displayWeightShift`, `displayTracking`), the display
    face's optical size (`displayOpsz`: `KaOpticalSize.fraunces`, cut at
    1.5× the set size, by default; `KaOpticalSize.literata` follows the
    size; null leaves the axis alone), `ui` and `serif` families,
    `labelVoice` (`smallCaps`, `sentence`, `caps`), `labelItalic`
    (sentence-case labels in italic) and `italicNotes` (margin notes in
    italic serif or quiet UI type).
  - `motion`: `tempo` (multiplies every `KaMotion.duration`), `glide` (the
    spring curve of sliding indicators), `press` (the pressed scale).
- **`KaSkin`** (`lib/core/theme/ka_skin.dart`): one method per component
  face. Components keep everything that is not looks: semantics, keys,
  tooltips, targets (44pt), haptics, state and gestures. They hand the skin
  a small spec and place what it returns. Faces: `navBar` + `navBarExtent`,
  `pageBackground`, `pageTitle`, `pageBar`, `sectionHeader`, `rule`,
  `group`, `listRow`, `iconBadge`, `panel`, `heroPanel`, `figureRow`,
  `band`, `button` + `buttonPress`, `tabPress`, `iconButton`,
  `closeButton`,
  `segmented`, `switchFace`, `choiceWords`, `choiceFrame`, `tag`,
  `textAction`, `searchField`, `fieldDecoration` + `fieldText`, `sheet`,
  `grabber`, `sheetHeader`, `popover`, `menuRow`, `menuDivider`, `slip`,
  `dialogCard`, `progress`, `emptyState`.
- **`KaBaseSkin`** (`lib/core/theme/styles/base_skin.dart`): a complete,
  token-driven implementation of every face (soft, rounded, lit). A new
  style extends it and overrides only its signature faces; everything else
  follows its tokens for free.
- **`KaStyles`** (`lib/core/theme/styles/styles.dart`): the registry. A
  briefed style resolves to `null` (and the app falls back to Lamplit)
  until its file lands.
- **`KaLayerScope`**: sheets, popovers and dialogs mark their content
  `raised`, so a card face can become a well inside a sheet instead of a
  card on a card.
- **Hooks the specs carry** so a face never has to guess:
  - `KaPageBackgroundSpec.home` / `.cover`: the library home asks for the
    page background too, lit by the resume book's cover tone (`cover`)
    or the accent. The base skin keeps the home's book light
    (`homeBackground`: the cover's colour pooled behind the hero);
    Aura's aurora, Cut Paper's masthead paper and Ka-Chaow!'s halftone
    light come up behind "Library" in the book's colour.
  - `KaButtonSpec.pressed` (0 at rest … 1 held, eased): a face moves a
    part of itself under the finger (a block onto its shadow, a dimming
    glow) and returns no scale or fade from `buttonPress`. Never watch
    the pointer in a skin.
  - `tabPress`: the tab bar's press (scale and fade; 0.94 / 0.7 in the
    base skin).
  - `KaBandSpec.role` (`header`, `readerTitle`, `readerFoot`): what a band
    is for. `KaBand` also publishes it (`KaBandScope`), and
    `KaIconButtonSpec.band` tells an icon button's face it sits in the
    reader's action bar.
  - `KaHeroPanelSpec.eyebrowTone`: the hero eyebrow's colour role
    (`accent`, the stage's flag, by default; or `neutral`).
- **`KaHeading`**: use it in skins for any title a component announces as
  a heading.

Shared and kept across styles: the 3D books (`ka_book.dart`), the
book-opening route (`ka_book_route.dart`), the micro-animations (dot pulse,
dot reveal, entrances), the marks (`ka_marks.dart`: the Ask mark, the Pro
seal). Styles may tune them through tokens (tempo, shadow), not replace
them.

### What the reader sees

Settings → Display → **App style**: a row of live miniatures
(`KaStylePreview`, `lib/core/ui/ka_style_preview.dart`), each a real page
built from the real components in that style and the reader's own theme.
Choosing one changes the app at once; `KaStyleShift`
(`lib/core/ui/ka_style_shift.dart`) keeps a picture of the old app and opens
the new one out of the tapped miniature as a widening, soft-edged circle.
Under reduce motion it simply changes. Styles are free for everyone.

## Adding a style (stage 2)

Touch only these:

1. `lib/core/theme/styles/<name>.dart`: `const KaStyleData <name>Style`.
2. `lib/core/theme/styles/<name>_skin.dart`: `class <Name>Skin extends
   KaBaseSkin` with the signature faces. Private painters and widgets live
   here too.
3. One line in `styles.dart`: replace the style's `null` with its data.

Never edit `lib/features/`, other styles, or the component files. If a
face you need is missing from `KaSkin`, stop and say so (it goes into the
engine for everyone, with a baseline in `KaBaseSkin`).

### Rules every skin keeps

- **Semantics stay with components.** Skins paint. Wrap any title a spec
  asks to announce in `KaHeading`; never add buttons or tap handlers.
- **Targets.** The component sizes the hit area. A face may be drawn
  smaller, never larger than the space it is given.
- **Large text.** Faces grow with text up to 200% (nav labels clamp at
  160%). Use `FittedBox(fit: BoxFit.scaleDown)` where a label must stay on
  one line (style picker names do); never `TextOverflow.ellipsis` on a
  control label. Search hints wrap (up to three lines) instead.
- **Reduce motion.** Use `KaMotion.duration(context, …)`: it returns zero
  under reduce motion and applies the style's tempo. Never animate while
  reading (reader chrome bands are static faces).
- **Every theme.** Read colours from `KaTheme` (`ink`, `inkMuted`,
  `canvas`, `surfaceRaised`, `accent`, `accentFill`, `hairline`, …). No
  colour literals except pure black or white for light and shadow.
- **No sparkles, no underlined text, no vendor names.**
- **Tests.** `test/style_contract_test.dart` renders the gallery and the
  key screens in every available style × every theme, checks headings,
  labels, targets and reduce motion. A style is done when it passes and
  its screenshots are in `docs/ui-review/styles/`.

## The styles

### 1. Lamplit (default, shipped)

*A reading nook lit by the book.* The warmth of the original app (soft
cards, the red pill, depth) with Ink & Light's objects, type and motion.

- **Navigation:** the ribbon dock. A floating capsule with icon and label
  tabs; a red swallowtail ribbon bookmark stands out of its top edge over
  the current tab. Changing tabs, the ribbon tucks into the pages, travels
  and rises over the new one with a slight sway.
- **Surfaces:** cushions on the page (raised colour, soft contact shadow),
  wells inside sheets. The resume spread is a hero cushion washed with the
  cover's colour and lit from the book's corner.
- **Shape:** capsule controls, 22pt cards, 30pt sheets.
- **Type:** Fraunces SOFT 100, WONK 0; Hanken Grotesk; labels in sentence
  case (Hanken 600).
- **Lines:** none as structure. Faint fading dividers between rows only.
- **Motion:** standard tempo; a slightly bouncier glide.
- **Reader chrome:** canvas bands with a soft shadow toward the page.

### 2. Letterpress (shipped)

*Ink & Light, kept as a choice.* A printed page: hairline rules, true small
capitals, the pivot dot as the only saturated mark, torn-paper sheets,
square shoulders, a running-foot tab bar of small-caps words with a gliding
dot. Fully implemented in `letterpress_skin.dart`; it is the reference for
how far a skin can go.

### 3. Cut Paper (`cutPaper`, shipped)

*Layers of coloured paper, cut with scissors and stacked.* Depth comes from
real offsets, never blur. Files: `cut_paper.dart` (tokens),
`cut_paper_skin.dart` (faces), `cut_paper/paper.dart` (the stocks, the
ticket shape, hand-cut edges, the settle) and `cut_paper/tab_strip.dart`
(the tab bar).

- **The box of paper** (`PaperStocks`): every colour is mixed from the
  theme, so each theme gets its own stocks: `card` (the plain sheet),
  `blush` (a tint of the accent), `slate` (a tint of ink, grey kraft),
  `deep` (a strong accent stock for backing sheets), a `recess` for slots
  cut into the paper, and `shadowOn(under)`: the paper underneath a shade
  darker, at full opacity, never blurred.
- **Navigation: a pocket of index cards.** Three layers at the foot of the
  screen: a back board with a hand-cut top edge, one card per destination
  standing in front of it (blush, slate, plain; each leaning a little,
  never twice the same way), and a pocket of darker kraft across the
  bottom holding them. Icon and label sit side by side on each card. The
  chosen card is pulled up 10pt, straightens, and its corner is
  **dog-eared in red** (the reader's own way of keeping a place; the
  style's answer to Lamplit's ribbon). Switching, the old card drops into
  the pocket first and the new one rises after it on the glide, a touch
  too far, and settles. Under reduce motion it simply changes.
- **Surfaces:** cards are stock with a hard (0, 3) shadow. Groups are a
  card on two more sheets (slate and blush) set ±0.7° askew, so the
  stack's colours peek out at the edges; inside a sheet a group is a single
  slate card on a (0, 2) shadow. The resume spread is a **ticket** (the top
  corner cut off on the diagonal) on a stack of a sheet in the cover's own
  colour and one of blush; it lands from a slight tilt when it appears.
  Figures are cards of alternating stocks, each a hair askew. Panels that
  are choices are chosen by an accent card behind them (their shadow turns
  red and they lift 2pt), with a paper check square.
- **Page masthead:** in place of lamplight, top-level pages get a big
  piece of paper in the ambient colour (accent or the book's cover) cut
  with a few crooked straight strokes, over a smaller piece of kraft;
  both throw hard shadows and drift away as the page scrolls. The home
  page gets it too, cut from the colour of the book you are reading.
- **Sheets** rise as a big card with a hand-cut top edge over a second,
  accent-coloured sheet whose own cut shows 9pt above it. The grabber is a
  short slot cut into the paper. Floating sheets, popovers and slips are
  cards with a hard shadow; toasts lie a fraction of a degree askew.
- **Shape:** 6pt radii; the ticket notch on the main button, ink buttons,
  the hero, dialogs, slips and icon badges.
- **Type:** Fraunces WONK 1, SOFT 0, +100 weight. Hanken Grotesk, buttons
  at 700. Labels in `caps` voice, set on **paper tags**: little slips of
  stock at a slight angle (group headers, eyebrows, the section action,
  the red "You left off here" tag on the hero; red for the hero's
  `eyebrowTone` accent, kraft for neutral). Notes in muted sans, not
  italic.
- **Buttons:** primary is a red ticket on a deeper red shadow; while
  pressed it **drops onto its shadow** (translate 3pt, no scale, through
  `KaButtonSpec.pressed`: the card travels, its shadow stays). Ink is an
  ink ticket, tonal a kraft card that drops 2pt.
- **Controls:** tracks and search are recesses (a slot with its top edge
  in shade); the segment thumb and switch knob are little paper cards;
  chosen words are red slips lifted 2pt; progress is a strip of red paper
  in a slot, its end cut on the diagonal.
- **Lines:** `none`. Menus part sections with a strip of kraft.
- **Motion:** tempo 0.9; glide `Cubic(0.25, 1.18, 0.4, 1)`; cards that
  appear (the hero, dialogs) settle from a tilt once. Nothing loops.
- **Reader chrome:** the bands are a darker stock than the page, their
  page-facing edge cut by hand with the cut's thickness showing. Static.

Deviations from the brief: the tab cards carry icon and label side by
side and are lifted 10pt (8pt read as a wobble, not a choice); the chosen
card is marked by the red dog-ear rather than by its label alone; group
under-sheets lean 0.7° and are offset a few points so they read at a
glance; the masthead paper replaces the lamplight; tab labels stay in
sentence case (caps are kept for tags, so the bar never becomes a row of
capital words).

### 4. Aura (`aura`, shipped)

*Light and glass.* The app is a pane of frosted glass with light moving
behind it, and the book you are reading colours the room. Built for the
dark themes first. In Atelier it becomes milk glass. Files:
`aura.dart`, `aura_skin.dart`, `aura/aura_glass.dart` (materials, the
aurora), `aura/orb_rail.dart` (the tab bar).

- **Navigation: the orb rail.** A short floating row of round glass orbs
  (64pt, growing with text to 160%), each a tab with its glyph over its
  name. One `BackdropFilter` clipped to the union of the orbs frosts what
  scrolls beneath. The current orb holds a drop of glowing accent light.
  Changing tabs, the drop flows: its head leaves first, the tail stretches
  after it in a metaball neck across the gap (never more than half a slot
  behind, so it never tears), and both merge inside the new orb. Each
  face turns from muted ink to white as the light reaches it, so a label
  is never white on bare glass. No overshoot. Under reduce motion it
  simply moves.
- **Surfaces.** Two kinds of glass, chosen by cost:
  - *frosted* (blur 24 under a tint, a bright edge along the top): only
    chrome that appears once per screen over moving content. The rail,
    the compact page bar, sheets, popovers, dialogs, the reader's bands;
  - *painted* (a vertical wash, lighter where the light falls, and a
    one-point top edge; no blur): cards, groups, figures, fields, toasts,
    so a long list never pays for a filter per item.
- **Light.** Behind `KaPage` titles, an aurora: the page's light and a
  companion hue (red pools with magenta, green with teal, blue with
  violet) drifting round each other. It repaints about twelve times a
  second, stops once scrolled away, and is still under reduce motion, in
  miniatures and never in the reader. The "You left off here" stage is lit
  from inside by the cover's tone and its companion (static), with the
  same two colours spilling out beneath it as a halo. The pivot dot
  becomes a point of light (a glowing dot) after page titles, in the
  hero's eyebrow and at the head of every progress line.
- **Shape:** 28pt cards, 36pt sheets, 26pt popovers, capsule controls.
  Icon badges, close buttons and empty-state marks are round orbs.
- **Type:** Fraunces wght −150, SOFT 100, WONK 0, tracking 0.6; Hanken
  Grotesk; labels in sentence case; asides in muted sans (no italics).
- **Buttons:** primary is a glowing capsule (accent fill, an outer glow of
  the light, a sheen across its top third). Press dims its glow (to a
  quarter, through `KaButtonSpec.pressed`), with no scale. Tonal is a
  glass capsule and ink keeps its solid fill; both dim (opacity) on press.
  Tabs dim without scaling (`tabPress`).
- **Selection is light.** Chosen choices, frames and toggled icon buttons
  get a lit ring (a crisp accent line with a soft halo, drawn as a stroke
  so it never floods the glass). The switch track glows when on. The
  segmented thumb is a brighter glass lens.
- **Lines:** `none`. Groups part rows by space.
- **Motion:** tempo 1.15, glide `Cubic(0.22, 1, 0.36, 1)`, press 1.
- **Reader chrome:** frosted strips of the page's own colour that blur
  the text beneath, with a faint fading light edge toward the page.
  Static.

Deviations from the brief:

- The brief's 6% white glass is kept for the dark themes on painted
  glass. Frosted chrome uses a stronger tint (62 to 90% of the surface)
  so labels keep AA over bright covers scrolling beneath.
- Cards are painted, not blurred (`BackdropFilter` only on chrome; see
  above).
- Labels stay in `inkMuted` (no extra 0.8 opacity), for contrast.

The home page asks for its background too, so the aurora drifts behind
"Library" in the colour of the book you are reading.

### 5. Ka-Chaow! (`kachaow`, shipped)

*A comic book.* Loud, fast and fun; the name of the app made visible.
Every screen reads as a comic page: panels inked by hand, captions that
say where you are, titles that shout, light printed as dots.
Implemented in `kachaow.dart`, `kachaow_skin.dart` and `kachaow/`
(`kachaow_ink.dart`: ink, stock, halftone, panels, bubbles, brush strokes;
`bubble_bar.dart`: the tab bar).

- **Navigation: the bubble bar.** A floating comic panel (2.5pt ink line,
  hard 4,4 shadow). Resting tabs are a glyph over a capitalised word; the
  current one speaks up as a filled speech bubble (the AA accent fill,
  white glyph and word, inked) whose tail breaks out through the panel's
  lower edge toward the screen edge. Changing tabs, the new bubble pops
  (0.8 → 1.06 → 1) out of a burst of two rings of halftone dots that fly
  out and shrink away (dots, never stars). Under reduce motion it simply
  changes.
- **Panels.** Every card and group is a panel: paper, a 2.5pt ink line
  that is slightly hand-drawn (corners a point or two off true, seeded so
  a panel keeps its shape) and a hard, unblurred (4, 4) shadow in ink (a
  lifted ink on dark themes, where black would vanish). Inside sheets the
  shadow shortens to (3, 3). Rows are parted by tapering brush strokes,
  not rules.
- **Captions.** A group's header is lettered in capitals on a yellowed
  caption box (the accent turned to a warm yellow: pale on light themes,
  deep ochre on dark ones), tilted a touch and overlapping the top edge of
  the panel it names. The hero's eyebrow ("You left off here") is the
  same, bigger; so are sheet eyebrows. Toasts are caption boxes too.
- **The hero.** A heavier panel (3pt line, 5,5 shadow) with a halftone
  burst in the cover's colour behind the book, thick behind the object and
  gone before the text.
- **Page light.** The lamplight becomes a halftone field in the page's
  ambient colour, densest in the top corner, drifting away as you scroll.
- **Titles.** Fraunces at +250 weight, WONK 1, SOFT 50, tight; page and
  section titles lean forward (a skew from the baseline) over a print-offset
  shadow in the accent. Sheet titles lean half as far (they often wrap).
- **Buttons.** Blocks with an ink line on a hard shadow: primary on the AA
  accent fill, ink on ink with an accent shadow, tonal on the caption
  stock. Under a finger the block shoves down onto its shadow (translate
  4, 4). Labels are capitals (Hanken 800, tracked) that shrink rather than
  clip; buttons grow with large text.
- **Controls.** Segmented tracks are 48pt inked panels with an accent
  block that springs across with overshoot; switches are inked squares
  with a white block knob; choice words are inked chips; tags are tiny
  inked boxes; icon buttons that are filled or on are inked discs on a hard
  shadow; the progress bar is a chunky inked bar with newsprint dots in the
  empty stretch.
- **Overlays.** Sheets rise with a thick ink line over the top and down
  the shoulders, a hard shadow above, a chunky ink grabber. Popovers and
  dialogs are panels; a dialog's or empty state's glyph sits in a yellow
  disc printed with accent dots.
- **Shape:** 10pt radii (16 on the bar, 20 on sheets), no capsules.
- **Type:** caps label voice; notes in muted sans (no italic serif).
- **Lines:** `ruled`, drawn as ink: brush strokes between rows, 3pt
  section rules, a 3 + 1.2pt double rule.
- **Motion:** tempo 0.75, glide `Cubic(0.34, 1.7, 0.5, 1)` (strong
  overshoot).
- **Reader chrome:** the top band (`KaBandRole.readerTitle`) is a caption
  strip (the page's paper yellowed halfway to the caption stock) inked off
  from the page with a 2.5pt line; the foot is the page's paper under the
  same line, its icon buttons a strip of outlined boxes in the glyph's own
  ink (`KaIconButtonSpec.band`). Static.

**Deviations from the brief.** Headers lean (a skew) instead of being
rotated, so they stay crisp and aligned to the grid. Group headers became
captions overlapping their panels, which carries the comic far more than a
skewed heading would. The hero's dots burst from behind the book rather
than fading across a far corner, so they never sit under the quote. No
condensed sans is bundled, so labels use Hanken Grotesk 800 in capitals.
Block buttons shove onto their shadow through `KaButtonSpec.pressed`.

The home page asks for its background too, so the halftone light falls
behind "Library" in the colour of the book you are reading.

### 6. Still (`still`, shipped)

*Almost nothing but the words.* For readers who want the app to
disappear around the book: a quiet, well-made object (a cloth notebook, a
river stone), not an empty screen. Implemented in `still.dart` and
`still_skin.dart`.

- **The still point.** The one saturated mark left in the app is a single
  red dot over the place you are: the tab you are on, the choice you made,
  the chosen menu row, the head of every progress line. It never travels:
  it fades out where it was and in where it lands.
- **Navigation:** no bar. Three words at the bottom edge in Literata, the
  current one in ink (medium) with the still point over it, the others in
  muted ink. Behind them the page thins into its own colour (a mist of
  the canvas), so what scrolls underneath dissolves instead of meeting an
  edge. Changing tabs cross-fades the words and the point.
- **Surfaces:** none on the page. Groups are an italic header, rows and
  air; panels are their words; figures stand side by side with no wells;
  the "You left off here" spread is the book and its passage on the bare
  page, led by the point and an italic eyebrow. The page itself is lit
  like daylight on paper (a shade brighter at the top), never textured.
- **Stones of tone:** what you touch is a soft rounded field of ink at
  6–9% (search, text fields, the chosen segment or word, tonal buttons);
  no outlines anywhere (a focused field alone shows a faint ink edge).
- **Buttons:** the primary is a solid stone of ink with the label in
  paper colour (cream on the dark themes); destructive primaries are the
  accent. Presses dim (opacity), never scale.
- **Sheets** rise as square leaves of the page's paper with a soft shadow
  above them and a short gap instead of a grabber; popovers, toasts and
  dialogs are rounded (14pt) with their own, theme-aware lift.
- **Shape:** 14pt controls, square cards and sheets (there are no cards),
  4pt chips. Switches are pebbles: off, a pale stone in a faint hollow;
  on, the hollow fills with ink.
- **Type:** Literata everywhere (display, interface, labels, notes), with
  its optical size following the point size in the skin's faces (titles
  at 40pt are cut fine, light weight 300). Labels and asides in italic,
  muted; sentence case. Icons in category badges become the glyph alone,
  in muted ink.
- **Lines:** `none`. Progress is a stroke of ink, faint where it began and
  full at the present, ending in the point.
- **Depth:** shadow 0.3, grain 0, no lamplight, no vignette.
- **Motion:** tempo 1.2, fades only (colours, the point, the chosen
  stone); no slides, springs or scale.
- **Reader chrome:** words on the page: the bands take the page's colour
  and mist into the text toward it, with no strip, rule or shadow.

Deviations from the brief, on purpose:

- *Unselected tabs at 35% ink* would fail AA contrast; they use the muted
  ink (AA in every theme) and the point marks the current one.
- *A hairline under the current word while pressed* would underline UI
  text; the press dims the word instead (the tab's own press feel).
- *Zero radii* everywhere read as the boxy, square editorial look; with no
  cards left, only touchable things have a shape, and they are softened
  (14pt). Sheets keep the square top of the brief.
- *No surfaces at all* left choices hard to read; chosen segments, words
  and plan panels gather a faint stone of tone (fading in), and chosen
  pictures lift a little (a halo of ink on the dark themes).

Through the shared hooks: `ka.display()` cuts Literata at the size it
is set (`displayOpsz: KaOpticalSize.literata`), so feature titles match
the skin's own; `ka.label()` sets its sentence-case labels in italic
(`labelItalic`); tabs dim without scaling (`tabPress`). The home page
keeps the book's light behind the stage (`homeBackground`), not the
daylight of the other pages.

Missing skin hook (worked around inside the skin):

- `KaNavBarSpec` carries no scroll or idle signal, so the bar cannot
  recede while the page scrolls; it recedes by being words on a mist.

## Checks for a style

- `flutter analyze`: 0 errors, 0 warnings.
- `flutter test` green, including `test/style_contract_test.dart` and
  `test/design_literals_test.dart` (the literal baseline only goes down).
- `flutter test tool/screenshots/ui_review_shots_test.dart --plain-name
  "style <name>"` writes `docs/ui-review/styles/<name>_<light|dark>_*.png`.
- Look at every screenshot in both themes and at 200% text.
