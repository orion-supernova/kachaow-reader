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
- **Reader chrome:** the top band is a caption strip (the page's paper
  yellowed halfway to the caption stock) inked off from the page with a
  2.5pt line; the foot is the page's paper under the same line. Static.

**Deviations from the brief.** Headers lean (a skew) instead of being
rotated, so they stay crisp and aligned to the grid. Group headers became
captions overlapping their panels, which carries the comic far more than a
skewed heading would. The hero's dots burst from behind the book rather
than fading across a far corner, so they never sit under the quote. The
reader's bottom icon buttons stay unboxed (the skin cannot tell them from
other plain icon buttons); boxed faces are reserved for icon buttons that
are filled or on. No condensed sans is bundled, so labels use Hanken
Grotesk 800 in capitals.

**Missing hooks.** `KaButtonSpec` has no pressed state: the shove is drawn
by the face watching the pointer with a `Listener` (it never claims the
gesture), and `buttonPress` returns no scale or fade for block buttons. A
`pressed` field on the spec would let the face drop the listener. A band
cannot tell the reader's title strip from other pinned headers except by
its edge and an opaque colour.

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
