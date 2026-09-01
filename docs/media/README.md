# README media

Ten GIFs cut from three iPhone 17 simulator recordings made 2026-09-01. Nine
are under six seconds, because these are glances and a glance that doesn't loop
isn't one. `import-preview.gif` is the exception at 8.7 s: it has to carry a
whole flow, and the flow stops making sense if any of it is missing.

## Sources

| Tag | File | Length | Size |
|---|---|---|---|
| **A** | `Simulator Screen Recording - iPhone 17 - 2026-09-01 at 11.39.09.mov` | 58.0 s | 1206×2622, 60 fps nominal |
| **B** | `Simulator Screen Recording - iPhone 17 - 2026-09-01 at 11.39.39.mov` | 25.5 s | 1206×2622, 60 fps nominal |
| **C** | `Simulator Screen Recording - iPhone 17 - 2026-09-01 at 12.23.04.mov` | 9.1 s | 1206×2622, 60 fps nominal |

A is a reading tour: library → book detail → Word → Sentence → Book → Normal →
Audio → back. B is a settings tour: every settings screen, ending on the
narration voice picker. C is a single import, empty library to book card.

C is dense throughout (53–72 frames per second, no holes) — unlike A and B it
never sits still, so the VFR warning below doesn't bite. It runs uncut.

Originals are not in the repo. Keep them; the timestamps below are worthless
without them.

## The thing that will bite you: these recordings are VFR

The simulator recorder **emits no frames while the screen is static**. "60 fps"
is nominal. Clip A has a 4.75-second hole between 18.86 s and 23.62 s, and
several more elsewhere — those are the moments the reader sat paused.

This is not cosmetic. A first pass cut `sentence-mode.gif` from 19.0–25.6 s,
which looked correct on a contact sheet (the sheet's own `fps` filter had
helpfully duplicated the last real frame across the gap) and encoded to **2.0 s
of a single frozen frame**. Sampling by hand cannot catch this. Map the motion
first:

```bash
ffprobe -v error -select_streams v -show_entries frame=best_effort_timestamp_time \
  -of csv=p=0 in.mov | tr -d ',' | grep -v '^$' | awk '{print int($1)}' \
  | sort -n | uniq -c | awk '{printf "%s:%s ", $2, $1}'
```

One `second:framecount` pair per second. `60` is real motion; a missing second
is a frozen screen. Cut only inside the dense runs. For clip A those are
**4–9** (word mode), **23–27** (sentence), **33–38** (book), **42–44** (normal
scroll), and a deliberately sparse **45–51** (audio — the highlight only moves
once per spoken word, so ~8 fps is all that exists).

Because of the gaps, seek on the **input** (`-ss`/`-t` before `-i`) rather than
with the `trim` filter, and verify the encoded duration every time.

## Cutting recipe

Two-pass palette — one shared 256-colour palette per clip is what stops the
dark canvas banding into mud:

```bash
ffmpeg -y -ss START -t DUR -i in.mov \
  -vf "fps=R,scale=W:-1:flags=lanczos,palettegen=stats_mode=diff" pal.png
ffmpeg -y -ss START -t DUR -i in.mov -i pal.png -filter_complex \
  "[0:v]fps=R,scale=W:-1:flags=lanczos[c];\
   [c][1:v]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" out.gif
```

Then **verify what you produced, not your timings** — read the real frame
delays back out of the GIF, because a short encode is silent:

```bash
ffprobe -v error -show_entries format=duration -of csv=p=0 out.gif
ffmpeg -i out.gif -vf "fps=1.5,scale=120:-1,tile=9x1" -frames:v 1 check.png
```

`420 px` (≈2× the 230–300 px display width) at 12–14 fps for the reader clips.
The settings clips are pure scrolling, which defeats inter-frame diffing, so
they run `380 px` at 10 fps and are still the three heaviest files here.
Reducing the palette to 64 colours saves ~20% and costs visible banding — the
cost is motion, not colour depth. Not worth it.

## What shipped

| GIF | Src | Start | Dur | fps | Size | Shows |
|---|---|---|---|---|---|---|
| `rsvp-word.gif` | A | 3.7 | 4.2 s | 14 | 181 K | Hero. Paused word → play → chrome fades → the title flashes through the pivot |
| `sentence-mode.gif` | A | 23.5 | 5.8 s | 12 | 273 K | A held sentence with the pivot walking it, then the sentence advancing |
| `book-view.gif` | A | 33.0 | 5.0 s | 12 | 390 K | The real page, active paragraph boxed, highlight walking word by word |
| `audio-mode.gif` | A | 45.2 | 6.0 s | 10 | 383 K | Cover art, transport controls, highlight tracking the narration |
| `mode-switch.gif` | A | 29.6 | 4.4 s | 12 | 436 K | The mode picker over Sentence, switching to Book, landing mid-paragraph |
| `settings-reading.gif` | B | 2.2 | 3.3 s | 10 | 1.0 M | Reading-modes settings with the live sample word showing the pivot |
| `pacing-weights.gif` | B | 6.4 | 3.7 s | 10 | 1.2 M | Target speed, then the five pacing multipliers at their defaults |
| `appearance.gif` | B | 11.6 | 3.3 s | 10 | 1.0 M | Themes, colour overlays, icon set, reading font, bionic bolding |
| `voices.gif` | B | 22.6 | 2.6 s | 10 | 501 K | Five neural voices at 64 MB with play-sample buttons, then system voices |
| `import-preview.gif` | C | 0.0 | 8.7 s | 12 | 848 K | Empty library → "Opening file browser…" → the document picker → "Reading & repairing…" → the preview counts. One continuous take |

Total 6.2 MB.

## Left on the floor, and why

- **A 8.0–9.4** — the hero originally ran here. It flashes `Copyright`, `©`,
  `2020`. A lone © glyph reads as a rendering bug rather than the engine doing
  its job, so the hero now stops on "Dinniman" and the title-page sequence
  plays as a title card instead.
- **A 9.5–13.8, 19.0–23.5, 28, 41, 54** — frozen screens. Not slow: *absent*.
  See the VFR section.
- **A 42–45** — Normal mode. Correct behaviour, but it is a page of text being
  scrolled by hand, and a GIF of that sells nothing.
- **A 51–58** — switching back to Word, then the book detail screen showing
  session stats of `0m / 58 / 1`. Those numbers are from making this recording,
  so they read as "nobody has ever used this".
- **B 0–2.2, and every return to the Settings index** — the tour backs out to
  the settings list between screens. Each settings GIF opens already on its
  own screen.
- **B 15.0–22.6** — the Sound and Wellbeing screens. Both are short toggle
  lists that one FAQ sentence covers better than a loop.

- **C 2.85–5.45 — cut once, now restored.** This is the iOS document picker,
  and removing it was a mistake. The toast says "Opening file browser…" and
  then no browser opens: the GIF jumps straight to "Reading & repairing…" and
  reads as a dropped frame rather than a step. The stated reason was also
  wrong on the facts — the picker honours dark mode, so it is not light chrome
  against a dark app. What is true is that it lists a second unrelated local
  file, `monkeyhub-report-…`, with a legible thumbnail. Re-record with a clean
  Recents if that matters; do not cut the picker back out to hide it.

- **C 7.5–9.06** — the preview sheet, already fully drawn and not moving. The
  last frame is held for 0.75 s with `tpad` instead.
Find a dialog by luma rather than by eye — it dims or brightens the whole
frame, and sampling at 1 fps steps right over a two-second sheet:

```bash
ffmpeg -i in.mov -vf "fps=20,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null -
```

Sustained YAVG below the surrounding frames means something is covering the app.

## Still to record

The import is now covered by C. What is left:

- **The stats screen** — streak, the 14-day chart, per-book time. It appears in
  none of the three recordings, and it is the one surface that argues the app
  is used more than once.
- **A theme switch caught mid-change** — Obsidian → Atelier → Velocity. The
  static `appearance.gif` shows the control but never the payoff, which is the
  whole app restyling in one tap.
- **A PDF import** — C imports a clean EPUB, so the preview shows no repair
  tally at all (the tile is behind `if (quality.totalRepairs > 0)`). A
  scanned-layout PDF with running headers and footnote markers would return a
  large, non-round number and make the repair claim visible rather than merely
  stated. Same recipe as C, picker and all; clear Recents first.

## Re-recording notes

These are **simulator** captures. Real-device footage would be better — a real
status bar and rounded corners read as a shipped app. If you re-record on
device, the timestamps in this file are void; re-run the motion map first.
