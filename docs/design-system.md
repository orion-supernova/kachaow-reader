# Design system

Ka-Chaow's interface in one idea: **the book is the light source.** The
screen is a dark (or paper) room, and whatever you are reading lights it.
The cover's own colour pools behind the home screen, every top-level page
shares a faint stage light, and in Speed mode a soft spotlight falls on the
one place words appear. Chrome is glass that floats over the page and melts
away when you read. The red ORP pivot (the letter your eye fixes on in
Speed mode) is the brand mark: it signs every page title, marks progress
and the one primary action, and nothing else is saturated.

Benchmarks for polish: Apple Books and ElevenReader. The look is our own:
bold, literary (Fraunces titles), a little playful (the pivot dot, the cover
fan, the stage light), never noisy.

The code lives in `lib/core/theme/ka_tokens.dart` (tokens),
`lib/core/theme/ka_theme.dart` (colour identities) and `lib/core/ui/`
(components, exported together from `ka_ui.dart`).

## Principles

1. **The page comes first.** Nothing moves, glows or pulses while you read.
   Chrome appears when asked for and leaves quickly. Ambient light sits
   behind content and never lowers text contrast.
2. **One light, one accent.** Colour comes from the book (cover tone) or
   from the single accent. The accent is a spice: one primary action per
   screen, selection, progress, the pivot dot.
3. **Paper, cards, glass, overlays.** Four depths, each rarer than the one
   below. Most of a screen is flat paper.
4. **Motion explains, it doesn't decorate.** Things arrive from where they
   come from, settle on a decelerating curve, and leave faster than they
   came. Reduce motion turns all of it off.
5. **Same everywhere.** Every screen is built from the same tokens and
   components, so a change in one place restyles every screen.
6. **Everyone can read it.** AA contrast for every text tier, 44pt targets,
   layouts that reflow at 200% text, VoiceOver and TalkBack labels on every
   control, iPhone SE width up to tablets.

## Tokens

### Colour (`KaTheme`)

Three identities: Atelier (light paper), Obsidian (dark) and Velocity
(dark, cooler). Components only use the token names: `canvas`, `surface`,
`surfaceRaised`, `ink`, `inkMuted`, `inkFaint`, `accent`, `accentFill`
(the accent deepened until white text on it passes AA), `hairline`, `fill`,
`readerCanvas`, `readerInk`. Helpers in `ka_tokens.dart`: `accentSoft`
(selected washes), `pressWash`, `scrim`.

`test/theme_contrast_test.dart` keeps `inkMuted` and `inkFaint` at AA on
`canvas` and `surface` in every identity.

**Ambient light.** `KaAmbientGlow.lightFor(tone, theme)` turns any colour
(a cover tone, the accent) into a light for the canvas: deep and rich on
dark canvases (lightness 0.18–0.22, so the hue shows through saturation
without lifting the background under light text), a pale 0.8–0.88 tint on
paper. `KaAmbientGlow.budget` then caps how strongly it shows: the largest
alpha at which `inkMuted` on the lit canvas and on a recessed field over it
still holds AA, `ink` holds 7:1 and, unless a screen has no faint-tier text
inside the light (the library hero), `inkFaint` holds AA too, and so does
any colour passed in `keepLegible` (onboarding keeps its accent eyebrow and
Skip button there). The light can make a screen warmer, never harder to
read; `test/design_system_test.dart` checks it against a spread of cover
colours in every identity.

Atelier's `inkFaint` is `#6C6457` (5.2:1 on the canvas). It was `#736B5E`
(4.7:1), which left so little headroom over AA that a guarded light could
reach only about 0.1 alpha and barely showed on paper; now a guarded light
keeps a budget above 0.2 for typical covers (tested).

### Type scale (`KaTypeScale` on `KaTheme`)

| Token | Face | Size | Use |
| --- | --- | --- | --- |
| `largeTitle` | Fraunces 600 | 34 | Screen titles, signed with the pivot dot (`KaLargeTitle`) |
| `displayHero` | Fraunces 600 | 30 | A book on its own stage (home hero, onboarding) |
| `title1` | Fraunces 600 | 26 | Empty-state lines, paywall headings |
| `title2` | Hanken 700 | 20 | Section titles ("Jump back in") |
| `title3` | Hanken 700 | 17 | Titles inside a card |
| `headline` | Hanken 600 | 17 | Sheet titles, row titles that lead |
| `body` | Hanken 400 | 16 | Body copy |
| `callout` | Hanken 400 | 15 | Supporting text, muted |
| `subhead` | Hanken 500 | 14 | Secondary labels |
| `footnote` | Hanken 400 | 13 | Captions, counts |
| `caption` | Hanken 500 | 12 | The smallest text |
| `eyebrow()` | Hanken 700, tracked | 11.5 | "CONTINUE READING" |
| `numeral(size)` | Hanken 700, tabular | any | Big figures: streaks, minutes, WPM |

Reading text is a separate user choice (Literata by default, nine more)
and is never set by these tokens.

### Space and radius

`KaSpace`: a 4pt grid (2, 4, 8, 12, 16, 20, 24, 32, 40). Gutters are 16pt
under 360pt width, 20pt on phones, 28pt on tablets (`KaSpace.gutterFor`).
Sections sit 32pt apart.

`KaRadius`: xs 6 (tags), sm 10, md 14 (rows, fields), lg 22, xl 28 (hero
cards), sheet 26, pill, and cover 6 (printed jackets are barely rounded).

### Elevation (`KaElevation`, `KaShadows`)

| Step | What | Shadow |
| --- | --- | --- |
| `flat` | The canvas, text, covers' surroundings | none |
| `raised` | Cards, tiles | `KaShadows.card` |
| `floating` | Tab bar, mini-player, reader chrome, glass buttons | `KaShadows.float` |
| `overlay` | Sheets, menus, dialogs | deep, wide |

Dark identities use deeper, wider shadows so depth still reads.
`KaShadows.book` is a printed book's shadow (tight contact shadow plus a
long soft one), and `KaShadows.glow` sits under the primary action.

### Glass (`KaGlass`, `KaGlassRecipe`)

Glass is only for things that float over content. It is a backdrop blur, a
tint of the raised surface, and a **lit rim**: a hairline stroked with a
gradient, bright along the top edge and settling to a plain hairline below,
so the pane reads as a material with thickness. Three recipes:

| Recipe | Blur | Opacity (light / dark) | Use |
| --- | --- | --- | --- |
| `chrome` | 18 | 0.74 / 0.62 | Round buttons and capsules over the page |
| `panel` | 26 | 0.82 / 0.74 | The tab bar, control cards |
| `bar` | 24 | 0.82 / 0.80 | Edge-to-edge compact title bars |

## Motion

All durations go through `KaMotion.duration(context, d)`, which returns
zero under reduce motion.

| Token | Value | Use |
| --- | --- | --- |
| `instant` | 90 ms | Press feedback |
| `quick` | 160 ms | Small fades, icon swaps, leaving |
| `base` | 240 ms | Most transitions, mode switches |
| `slow` | 340 ms | Selection indicators, entrances |
| `page` | 420 ms | Sheets rising, big moves |
| `chromeIn` / `chromeOut` | 280 / 200 ms | Reader chrome arriving / melting away |
| `ambient` | 900 ms | Light changing colour |
| `stagger(i)` | 45 ms × i, at most 360 ms | Content assembling top to bottom |

Curves: `standard` (ease-out cubic) for settling, `emphasized`
(0.2, 0, 0, 1) for big moves, `exit` (ease-in cubic) for leaving, `pop`
(ease-out back) for things appearing under the finger, and `glide`
(a hair of overshoot) for selection indicators sliding between places.

Patterns:

* **Entrance** (`KaEntrance`): fade in while rising 14pt, staggered by
  index. Plays once; never changes layout.
* **Fade through** (`KaFadeThrough`): swapping a surface in place. The old
  one fades out quickly, the new one fades in while settling from 98.5%
  scale, a focus pull. Used between reading modes, so switching modes
  feels like the same book coming into focus another way. Book pages only
  fade: the Scroll and Pages handoff reads line positions on screen, which
  a scale would skew.
* **Chrome**: arrives on `emphasized` over `chromeIn`, leaves on `exit`
  over `chromeOut`, sliding a few points toward its edge.
* **Sheets** rise on `emphasized` over `page` and drop on `exit`.
* **Press**: every tappable thing eases down (scale and dim) instead of a
  ripple (`KaPressable`).

## Haptics (`Haptics`)

Five intents, used the same way everywhere: `tap` (opening something),
`tick` (a discrete value changes: segments, switches, slider detents, WPM
steps), `press` (significant moments: play, long-press menus, bookmarks),
`success` (rare, earned: a purchase, a finished book) and `boundary` (a
control hits its limit, such as the slowest or fastest speed).

## Components

Everything below is in `lib/core/ui/`, exported by `ka_ui.dart`.

* **`KaAmbientGlow`**: the stage light. Two overlapping radial pools of a
  colour (and a warmer echo of it), dissolving into the canvas, strength
  capped by its legibility budget. Decorative only: no touch, no
  semantics.
* **`KaEdgeFade`**: content dissolving into the canvas under floating chrome
  (under the tab bar, under the reader's title line).
* **`KaEntrance`**, **`KaFadeThrough`**: the motion patterns above.
* **`KaEmptyState`**: art or a glyph on a soft disc, a Fraunces line, one
  sentence and at most one action. Empty states invite, they never scold.
* **`KaSectionHeader`**: a section title (a heading for screen readers), an
  optional quiet count, an optional text action.
* **`KaTag`**: small label pills ("New", "Finished", formats), with tones
  for sitting on paper or on cover art.
* **`KaGlass`**: a glass pane, left only on the mini player (see
  [Design direction](design-direction.html) for its replacements).
* **`KaButton`** (primary, ink, tonal, plain): the primary is lit from
  above (its fill settles a shade deeper toward the foot, never lighter
  than `accentFill`, so white text keeps AA) and glows softly in the
  accent.
* **`KaIconButton`**, **`KaSwitch`**, **`KaSlider`**, **`KaSegmented`**
  (its thumb glides with the `glide` curve; in dark identities it is a lit
  pane of the raised surface), **`KaGroup`** and **`KaListRow`**,
  **`showKaSheet`**, **`KaSkeleton`**, **`KaPressable`**.
* **`KaPage`** (in `lib/core/widgets/`): the frame for top-level pages
  (Stats, Settings and its sub-pages): the signed large title, a frosted
  compact bar on scroll, and a faint accent stage light behind the title.
* **`KaNavBar`**: the floating glass tab bar. Content fades into the
  canvas before it reaches the bar.

## Screens

### Home (Library)

* The top of the library glows in the colour of the book you're reading
  (`LibraryAmbience`), drifting up and fading with a gentle parallax as you
  scroll.
* The continue-reading hero lost its card: the book sits directly in that
  light, with a larger cover that casts a soft bloom of its own colour
  (a glow on dark canvases, a coloured shadow on paper), the title in
  `displayHero`, and full-height Continue and Listen buttons. At large text
  sizes (or on very narrow screens) it stacks: cover above, words centred
  below, so nothing is cut to "Darkn…".
* The large title is signed with the pivot dot like every other page, and
  at large text sizes it moves below the actions and may wrap instead of
  being cut to "Libr…".
* Grid tiles wear their state on the cover: a progress sliver along the
  foot (as on the shelves), a red "New" tag or a quiet "Finished" tag in
  the corner. The caption is just title and author, which removed the
  floating status row that left uneven gaps.
* Shelves and the grid use `KaSectionHeader`. "No results" is a
  `KaEmptyState`.
* Content fades into the canvas under the floating tab bar.

### Reader

* **Read**: the title line's scrim now melts into the page over 30pt with
  an eased ramp instead of a hard 14pt edge.
* **Mode switches** use `KaFadeThrough` (a focus pull, no sliding).
* **Chrome** arrives on `chromeIn`/`emphasized` and melts away on
  `chromeOut`/`exit`.
* **Speed (single word)**: a static spotlight (`SpeedStageLight`) centred on
  the reticle, a faint warmth of the accent at its core and, on dark
  canvases, the corners settling into shadow. While playing with the chrome away, one hairline
  along the bottom edge shows the distance travelled
  (`StageProgressLine`). The WPM steppers give a `boundary` haptic at the
  slowest and fastest speeds.

### Stats

* The page shares the accent stage light (via `KaPage`).
* The chart's goal label is now a small accent tab at the line's leading
  end; it used to slide under today's bar at the far end.

## Before and after

`docs/ui-review/` holds the current screenshots (light and dark), produced
by `flutter test tool/screenshots/ui_review_shots_test.dart`. The harness
now also covers book detail, Stats, an iPhone SE width, 200% text and the
reader's Read, Listen, Speed (word and sentence, idle and playing) and mode
picker states.

| Area | Before | After |
| --- | --- | --- |
| Home hero | A bordered card with a tinted gradient inside the page | The book on its own stage, lit by its cover colour |
| Home at 200% text | "Libr…", "Darkn…", "CONTINUE REA…" | Title wraps below actions, hero stacks, nothing cut |
| Grid | Status row pinned to the caption bottom, uneven gaps | State on the cover, two-line caption |
| Tab bar | Content ran hard into the glass | Content dissolves into the canvas first |
| Glass | Flat hairline outline | Lit rim, three standard recipes |
| Primary button | Flat accent fill | Settles a shade deeper at its foot, soft accent glow (both themes) |
| Speed stage | Flat canvas | Spotlight on the reticle, ambient progress hairline |
| Mode switch | Plain cross-fade | Focus pull (fade through) |
| Stats chart | "goal" label hidden under today's bar | Legible accent tab |
| Library at 150%+ text | Shelf titles cut to one line, grid captions "Darkn…" | One column of rows: a small cover beside a title that wraps in full (`librarySingleColumn`) |
| Book detail | Blurred cover wash, plain display title | Stage light in the cover's tone (`KaAmbientGlow`, as strong as muted text allows; the facts line is muted), `displayHero` title, details rise in (`KaEntrance`), smaller cover at large text |
| Onboarding | Shared restyle only | Each step lights the room in its own colour (drifts, snaps under reduce motion), `displayHero` headlines, words rise in |

## Still to do

* Carry the cover-tone light into the reader's Read chrome (a faint tint of
  the book's colour in the title line's glass).
* Shared-element transition from the home hero's cover into the reader.
* Adopt `KaEntrance` and `KaSectionHeader` in the remaining feature screens
  as they are next touched.
