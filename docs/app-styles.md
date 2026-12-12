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
  both throw hard shadows and drift away as the page scrolls.
- **Sheets** rise as a big card with a hand-cut top edge over a second,
  accent-coloured sheet whose own cut shows 9pt above it. The grabber is a
  short slot cut into the paper. Floating sheets, popovers and slips are
  cards with a hard shadow; toasts lie a fraction of a degree askew.
- **Shape:** 6pt radii; the ticket notch on the main button, ink buttons,
  the hero, dialogs, slips and icon badges.
- **Type:** Fraunces WONK 1, SOFT 0, +100 weight. Hanken Grotesk, buttons
  at 700. Labels in `caps` voice, set on **paper tags**: little slips of
  stock at a slight angle (group headers, eyebrows, the section action,
  the red "You left off here" tag on the hero). Notes in muted sans, not
  italic.
- **Buttons:** primary is a red ticket on a deeper red shadow; while
  pressed it **drops onto its shadow** (translate 3pt, no scale). Ink is
  an ink ticket, tonal a kraft card that drops 2pt.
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

### 4. Aura (`aura`, brief)

*Light and glass.* Built for the dark themes first; in Atelier it becomes
frosted milk glass.

- **Navigation:** a floating orb rail. Three or four round glass buttons
  in a short floating row with gaps; the current one holds a soft glowing
  light (accent radial gradient) that flows to the next as a liquid blob
  (a metaball morph between the two circles).
- **Surfaces:** frosted glass (`BackdropFilter` blur 24, a 6% white fill
  and a 1pt inner highlight along the top edge). Cards float over a slowly
  shifting aurora behind page titles (the lamplight token, drawn as two
  soft colour fields of the accent and the book's cover tone). The aurora
  is still under reduce motion and never in the reader.
- **Shape:** large radii (28pt cards, 36pt sheets), capsule controls.
- **Type:** display in a light weight (Fraunces wght −150, SOFT 100,
  tracking 0.6), UI in Hanken Grotesk, labels in sentence case at 0.8
  opacity.
- **Buttons:** primary is a glowing capsule (accent fill with an outer
  glow of the same colour); press dims the glow rather than scaling.
- **Lines:** `none`.
- **Motion:** tempo 1.15, long eased glides, no overshoot.
- **Reader chrome:** two frosted strips that blur the page beneath.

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

### 6. Still (`still`, brief, optional)

*Almost nothing but the words.* For readers who want the app to disappear.

- **Navigation:** no visible bar at rest: three words at the bottom edge,
  the current one in ink, the others at 35%. A hairline appears under the
  current word only while the finger is down.
- **Surfaces:** none. Groups are space and type; sheets are the canvas
  colour with a faint top shadow and no grabber shape (a short gap).
- **Shape:** zero radii, no outlines.
- **Type:** everything in one serif (Literata or the reader's own font):
  display, UI and labels; labels in sentence case, muted.
- **Lines:** `none`.
- **Depth:** shadow 0.3, grain 0, no lamplight, no vignette.
- **Motion:** tempo 1.2, fades only (no slides, no springs).
- **Reader chrome:** text only, no band colour.

## Checks for a style

- `flutter analyze`: 0 errors, 0 warnings.
- `flutter test` green, including `test/style_contract_test.dart` and
  `test/design_literals_test.dart` (the literal baseline only goes down).
- `flutter test tool/screenshots/ui_review_shots_test.dart --plain-name
  "style <name>"` writes `docs/ui-review/styles/<name>_<light|dark>_*.png`.
- Look at every screenshot in both themes and at 200% text.
