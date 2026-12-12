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
    `displayWonk`, `displayWeightShift`, `displayTracking`), `ui` and
    `serif` families, `labelVoice` (`smallCaps`, `sentence`, `caps`) and
    `italicNotes` (margin notes in italic serif or quiet UI type).
  - `motion`: `tempo` (multiplies every `KaMotion.duration`), `glide` (the
    spring curve of sliding indicators), `press` (the pressed scale).
- **`KaSkin`** (`lib/core/theme/ka_skin.dart`): one method per component
  face. Components keep everything that is not looks: semantics, keys,
  tooltips, targets (44pt), haptics, state and gestures. They hand the skin
  a small spec and place what it returns. Faces: `navBar` + `navBarExtent`,
  `pageBackground`, `pageTitle`, `pageBar`, `sectionHeader`, `rule`,
  `group`, `listRow`, `iconBadge`, `panel`, `heroPanel`, `figureRow`,
  `band`, `button` + `buttonPress`, `iconButton`, `closeButton`,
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
  one line; never `TextOverflow.ellipsis` on a control label.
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

### 3. Cut Paper (`cutPaper`, brief)

*Layers of coloured paper, cut with scissors and stacked.* Depth comes from
real offsets, not blur.

- **Navigation:** a paper tab strip at the bottom. Each tab is a cut card
  of a different stock colour (derived from the theme: canvas, a tint of
  the accent, a tint of ink); the current one is pulled up by 8pt and its
  label sits on it. Switching slides the old one down and the new one up
  (two staggered moves, `motion.glide`).
- **Surfaces:** every card is a sheet of paper with a hard, offset shadow
  (0, 3) of 100% opacity in a darker stock, no blur. Groups are a stack of
  two sheets slightly rotated (±0.6°) under the top one. Sheets rise as a
  big card with a hand-cut edge (gently irregular top, 2–4pt, not a torn
  deckle).
- **Shape:** small radii (6pt) with one corner cut diagonally on hero
  cards and buttons (a ticket notch).
- **Type:** display in Fraunces WONK 1, SOFT 0, heavier (+100). UI in
  Hanken Grotesk. Labels in `caps` voice (Hanken 700, tracked), set on
  little paper tags.
- **Buttons:** primary is a solid accent card with the offset shadow; on
  press it drops onto its shadow (translate 0, 3; no scale).
- **Lines:** `none`. Separation by stock colour and offset only.
- **Motion:** tempo 0.9, with tiny settle rotations on cards entering.
- **Reader chrome:** a top band of a darker stock with a cut bottom edge;
  the bottom band likewise. Static.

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
  the light, a sheen across its top third). Press dims it (opacity), with
  no scale. Tonal is a glass capsule; ink keeps its solid fill.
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
- Primary press dims the whole capsule. Dimming only the glow needs a
  pressed state in `KaButtonSpec` (see the missing hooks below).

Missing hooks (for the engine):

- **Home background.** The library home draws its own `KaPaper` and
  `LibraryAmbience` instead of `KaSkin.pageBackground`, so the aurora
  appears on `KaPage` screens (Settings, Stats) but not on the home page.
  A `pageBackground` call there (with the cover tone as `ambient`) would
  put the drifting aurora behind "Library" too.
- **Pressed state for faces.** `KaButtonSpec` has no `pressed`, so a face
  cannot dim just its glow. The nav tab's press (scale 0.94) is fixed in
  `KaNavBar` and cannot be turned into a glow change.

### 5. Ka-Chaow! (`kachaow`, brief)

*A comic book.* Loud, fast and fun; the name of the app made visible.

- **Navigation:** a bold bottom bar of speech-bubble tabs. The current tab
  is a filled bubble with a tail pointing down at the edge of the screen;
  switching pops it (scale 0.8 → 1.06 → 1) with a halftone burst behind
  it for 200ms (no sparkles: dots, not stars).
- **Surfaces:** panels with thick ink outlines (2.5pt) and a hard drop
  shadow (4, 4) in ink, slightly skewed headers. Hero panels get a halftone
  dot field in the cover's colour fading across one corner.
- **Shape:** 10pt radii, outlines everywhere, chunky controls (48pt
  segmented tracks).
- **Type:** display in Fraunces at heavy weight (+250), WONK 1, tight
  tracking; labels in `caps` voice. Consider a condensed sans for labels if
  one is already bundled; do not add a font without asking.
- **Buttons:** primary is an accent block with an ink outline and hard
  shadow; press shoves it into its shadow (translate 4, 4).
- **Lines:** `ruled`, but thick ink rules, not hairlines.
- **Motion:** tempo 0.75, snappy springs with overshoot (`glide` with a
  strong back curve).
- **Reader chrome:** a top caption box (yellowed stock, ink outline) for
  the title; the bottom band as a strip of buttons in outlined boxes.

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

Missing skin hooks (worked around inside the skin):

- `KaNavBarSpec` carries no scroll or idle signal, so the bar cannot
  recede while the page scrolls; it recedes by being words on a mist.
- `ka.display()` sets Fraunces' optical size only; feature titles set
  through it get Literata's default optical size (12), not one matched
  to their size. A per-family `opsz` in the type scale would fix it.
- `ka.label()` in the sentence voice is the UI family at weight 600;
  Still would set labels in italic (as its own faces do).

## Checks for a style

- `flutter analyze`: 0 errors, 0 warnings.
- `flutter test` green, including `test/style_contract_test.dart` and
  `test/design_literals_test.dart` (the literal baseline only goes down).
- `flutter test tool/screenshots/ui_review_shots_test.dart --plain-name
  "style <name>"` writes `docs/ui-review/styles/<name>_<light|dark>_*.png`.
- Look at every screenshot in both themes and at 200% text.
