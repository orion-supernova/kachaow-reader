# Ka-Chaow Reader — design brief (Dec 2026 overhaul)

The owner's verdict: the app "looks too Androidy". The goal is **one custom
design system, a single source of truth for every platform** (iOS, iPadOS,
Android, macOS, Windows, Linux). It must not imitate Apple, and it must not be
Material. It is Ka-Chaow's own identity: clean, simple, calm, yet attractive
and distinctive. Apple Books, Things 3, Craft, Linear and Arc are references
for the *quality bar* and craft, not looks to copy. Every screen looks and
behaves the same on every platform, except where input differs: hover,
cursor and keyboard on desktop, touch sizes on mobile. Wherever the notes
below mention iOS patterns ("large title", "inset grouped"), read them as
"our version of that idea", styled by the Ka tokens.

## The kit (use it — don't reinvent)

`lib/core/ui/ka_ui.dart` exports:

| Widget | Replaces |
| --- | --- |
| `KaPressable` | `InkWell`, `InkResponse`, `GestureDetector`+ripple. Press = ease-down scale/dim, hover wash + click cursor on desktop, keyboard activation. |
| `KaButton` (`primary`, `ink`, `tonal`, `plain`; `large`, `expand`, `destructive`) | `ElevatedButton`, `FilledButton`, `TextButton`, `OutlinedButton`, FABs |
| `KaIconButton` (round, soft fill, 44pt target, tooltip, `selected`) | `IconButton` |
| `KaSwitch` | `Switch` |
| `KaSlider` (thin track, white knob, optional `leading`/`trailing` icons) | `Slider` |
| `KaSegmented<T>` (sliding thumb) | `SegmentedButton`, `ToggleButtons` |
| `KaGlass` (backdrop blur + tint + hairline) | opaque app bars / bottom bars that float over content |
| `KaGroup` + `KaListRow` + `KaIconBadge` (inset grouped lists) | `ListTile`, `Card` lists, divider-heavy lists |
| `showKaSheet`, `KaGrabber`, `KaSheetHeader` | raw `showModalBottomSheet` with Material drag handle |

`KaTheme` tokens: `canvas`, `surface`, `surfaceRaised`, `ink`, `inkMuted`,
`inkFaint`, `accent`, `hairline`, `fill` (recessed-control wash),
`readerCanvas`, `readerInk`. Radii: `radiusCard` 14, `radiusGroup` 14,
`radiusSheet` 26, `radiusPill` 30. Theme already disables ripples
(`NoSplash`), uses Cupertino page transitions everywhere and bouncing
scroll physics.

If a control you need is missing from the kit, build it **inside your own
files** (or as a new file under `lib/core/ui/` with a name unique to your
area). Do not edit the existing kit files: other agents depend on them.

## Rules of the look

* **No stock Material chrome in UI code**: no ripples, FABs, `AppBar`
  with Material title styling, `SnackBar`, `AlertDialog`, `ListTile`,
  `Chip`, `PopupMenuButton` with Material look, `CircularProgressIndicator`
  spinners where a calmer indicator fits. `Scaffold`/`Material` as plain
  containers are fine.
* **Typography**: Fraunces (`ka.display`) only for big editorial titles
  (screen large titles ~32–34pt, book titles). Hanken Grotesk (`ka.ui`) for
  everything else, with clear weights (600–700 for titles, 500 for row
  labels, 400 for body). Avoid Space Mono (`ka.mono`) for ordinary
  metadata — it reads "techy"; use `ka.ui` with
  `FontFeature.tabularFigures()` for numbers. Keep mono only where the
  Velocity identity deliberately wants it.
* **Large-title headers** like iOS: the title flush left at the page
  gutter, round `KaIconButton`s on the right. On scroll, a compact glass
  bar may fade in with the small title.
* **Spacing**: 20pt page gutters on phones, 8pt grid, generous vertical
  rhythm. Max content width on wide screens (~720 for lists/settings).
* **Colour**: the accent is a spice, not a sauce — one primary action per
  screen, selection states, progress. Neutral fills (`ka.fill`) for
  secondary controls. No hairline-outlined boxes everywhere: prefer soft
  filled surfaces and shadows sparingly.
* **Motion**: 180–320 ms, `easeOutCubic` / springy `easeOutBack` for small
  pops. Respect `MediaQuery.disableAnimations`.
* **Desktop (macOS)**: hover states, click cursors, keyboard focus, no
  touch-only affordances; content widths capped.
* Both light (Atelier) and dark (Obsidian, Velocity) identities must look
  great. Check both.
* Accessibility: 44pt targets, semantics labels, contrast AA, text scaling
  up to 1.3×.

## Workflow for each area

1. Render your screens with the harness:
   `flutter test tool/screenshots/shots_test.dart` writes PNGs to
   `build/shots/`. Copy it to `tool/screenshots/<area>_shots_test.dart` and
   extend it for your own surfaces (sheets, dialogs, states), then **look at
   the PNGs** (Read tool) before and after your changes, in light and dark.
2. Keep behaviour intact. All existing tests must pass (`flutter test`);
   update finders in tests only when you replaced a widget type
   (e.g. `Switch` → `KaSwitch`), never weaken what a test checks.
3. `flutter analyze` must show no errors or warnings.
4. Strings: never hard-code user-facing text. Add keys to **both**
   `lib/l10n/app_en.arb` and `lib/l10n/app_tr.arb` by appending a block at
   the **end** of the file with the key prefix given to your area, then run
   `flutter gen-l10n --arb-dir lib/l10n --output-dir lib/l10n --template-arb-file app_en.arb --output-localization-file app_localizations.dart`.
   Don't reformat the ARB files.
5. Don't run `dart format` on files you didn't change.
6. Commit on your branch with clear messages, ending with
   `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
