# Accessibility

What the app checks, what was fixed in the December 2026 audit, and what is
still open. The automated checks live in `test/accessibility_test.dart`
(plus the older `test/theme_contrast_test.dart` and
`test/reader_layout_sweep_test.dart`).

## How it is checked

| Area | How |
| --- | --- |
| Tap targets | Flutter's `androidTapTargetGuideline` (48dp) on library, settings, stats, book details and five onboarding steps, in Atelier, Obsidian and Velocity; `iOSTapTargetGuideline` (44pt) with the platform set to iOS; the paywall at ×1.3 text. |
| Labels | `labeledTapTargetGuideline` on the same screens. |
| Text contrast | `textContrastGuideline` (WCAG AA, 4.5:1, or 3:1 for large text) on the same screens in all three identities. Token-level contrast (ink tiers, page themes, highlights) stays in `theme_contrast_test.dart`. White on the accent fill is tested per identity. |
| Large text | Every screen above at ×1.3 and ×2.0 must lay out without an overflow. The reader keeps its own sweep at ×1.6 (`reader_layout_sweep_test.dart`). |
| Screen reader semantics | Widget tests for the reader (page actions, the flash stage, the title heading, the screen-reader card) and the library (tabs and book cards activate). |
| Reduced motion | Reviewed by hand: every animation reads `MediaQuery.disableAnimations`. |

Physical VoiceOver / TalkBack / Switch Control passes still need a person
with a device (see "Still open").

## Platform minimums

`KaA11y.minTarget(context)` (`lib/core/ui/ka_a11y.dart`) is 44pt on iOS and
macOS, 48dp on Android. The shared controls use it: `KaIconButton`,
`KaButton` (the capsule stays 44 tall, its hit area grows), `KaSlider`,
`KaSegmented` (the track stays 36, each segment's hit band grows), the
onboarding chips and top bar, the settings search, the toast action, the
streak badge, the paywall close and links, and the reader's mode button,
progress readout, position scrubber and sleep timer chip. `KaTapTarget`
grows a small control's hit area without changing how it looks.

## Fixed

**Screen reader activation**
- Tab bar items, theme picker swatches, highlight colour buttons, notebook
  filters, the Line Guide status, book pictures, the goal toast, the
  "Edit goal" pill, library book cards and the continue-reading card were
  wrapped in `Semantics(excludeSemantics: true)`, which also dropped their
  tap. VoiceOver could focus them but not open them (TalkBack and Switch
  Control could not either). Each now declares `onTap` itself. Book cards
  also expose their menu ("More options") as an action.
- Button text was read twice ("Restore purchases, Restore purchases",
  "Skip, Skip") because `KaButton` gave a label and kept the visible text.
  The text is now excluded.
- The streak badge was two nodes, a label without an action and an action
  without a label. It is one button now.

**Reader**
- The reader's keyboard `Focus` was a semantics node that swallowed the
  title line, the Listen title and the sentence card into one element. It
  no longer takes part in semantics, and the title line is its own heading.
- Paged Read: the page is one element with its words, "Next page" and
  "Previous page" actions (listed by the VoiceOver rotor, Switch Control and
  Voice Control) besides the three-finger scroll. Activation shows the
  controls. Before, the raw tap was exposed too, and a synthesized tap lands
  at the page's corner, which turned the page back.
- Scroll Read: the tap layer is no longer an unlabelled node. With the
  controls away it reads "Show controls".
- Chapter headings in scroll Read and Guided are headings, so the headings
  rotor jumps chapter to chapter.
- Ka-Chaow flash (word and sentence) and Guided: the stage is one element
  (`StageSemantics`). Paused, it reads the sentence at the cursor. Playing,
  it says "Playing" and stays quiet. It has "Previous sentence", "Next
  sentence" and "Open Book view" actions, and the new sentence is announced
  after a step. Activation plays or pauses, and honours the scrub lock.
- RSVP with a screen reader: words flash at hundreds a minute, faster than
  any screen reader can speak, and a live region per word would drown it.
  So when VoiceOver or TalkBack is on, the flash stage shows a short card
  ("Ka-Chaow is a visual mode") that offers Listen, which reads the book
  aloud at the reader's pace. "Stay here" keeps Ka-Chaow for the session,
  for people who read the screen with some sight.
- "Swipe down · Book" reads as "Open Book view", because a screen reader
  user doesn't make the swipe.
- Slider values: the reading speed and the light sliders announce steps in
  the same words as their value ("275 wpm", "60%") instead of
  "275.0".

**Contrast**
- The selected tab's label was accent red on the accent pill (3.5:1 in
  Obsidian). The label is now ink, and the filled accent glyph marks the
  selection.
- White text on the ORP red is 4.1:1 in Obsidian and Velocity.
  `KaTheme.accentFill` is the same red a shade deeper where needed
  (4.5:1). Primary buttons and selected chips use it. In Atelier it is the
  accent unchanged.
- The settings search placeholder moved from the faint tier to the muted
  tier (the faint tier dipped under AA on the field's tinted fill).

**Large text**
- Onboarding steps with a demo now scroll as a whole above ×1.2, instead of
  overflowing by 300 to 600 points. The demos themselves (pictures of the
  app) grow up to ×1.3. The page-theme strip grows with its labels. The
  reminder mock drops its clock when there is no room.
- The paywall's Restore · Terms · Privacy row wraps at larger text, instead
  of scaling the text back down.
- The book details metadata rows, the continue-reading card's percentage
  and the reader's speed figure give way under large text.
- Tab bar labels grow up to ×1.3, like the system tab bars. The tab's name
  is still read in full.

**Reduced motion** (already in place, verified): the page curl becomes a
fade, celebrations hold still, the paywall and onboarding cross-fade
instead of sliding, and the segmented thumb and the nav pill jump instead
of gliding. The flash itself is the content of Ka-Chaow, not decoration, so
it is not changed. Guided and Read are the calm alternatives, one tap away
in the mode picker.

**Keyboard and switch access** (already in place, verified): arrow keys,
Page Up / Down and Space turn pages or step sentences. ⌘/Ctrl+1–4 pick the
mode, M opens the mode picker, T opens contents, F opens search, and Esc
leaves full screen. Every `KaPressable` is focusable and activates with
Enter or Space.

## Still open

- **Device passes.** Run VoiceOver (iPhone), TalkBack (Pixel) and Switch
  Control once through import, reading in each mode, and the paywall. The
  widget tests check the semantics tree, not the spoken experience.
- **Read mode's bottom bar.** The Pages / Scroll toggle is 28pt tall and the
  page readout 39pt. Growing them changes the bar's height, which the layout
  tests pin. Both have other routes (the S key, the reader sheet, tapping
  the readout's text).
- **Selection menu.** The highlight colour and action buttons are 38–40pt,
  inside a compact floating menu over the text.
- **Line Guide status** in the title line is about 28pt tall.
- **Page turns with VoiceOver.** After "Next page" the new page is not read
  on its own. Read-all (two-finger swipe down) continues normally.
- **Generic settings sliders** still preview a step as a raw number
  ("1.5"). They announce the spelled-out value once the slider moves.
- **Paywall at default text size.** On very narrow phones, or with long
  translations, the link row scales down to fit one line and its targets
  shrink below 44pt.
- **Android-only 48dp** is not applied to a few one-off controls that are
  44 tall by design (collection chips, the selection handles' hit width).
- **Text contrast on tinted chips** (accent text on accent wash: toast
  action, sleep-timer countdown) is not covered by the automated tester,
  which only matches plain text nodes.
