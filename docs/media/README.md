# README media

Four GIFs, referenced from the root `README.md`. None of them exist yet — the
slots are deliberately live so the page completes itself the moment the files
land here.

## House rules for cutting these

Two-pass palette, always. One shared 256-colour palette across the clip is what
keeps the reader's dark canvas from banding into mud:

```bash
ffmpeg -y -i in.mov -filter_complex \
  "[0:v]trim=START:END,setpts=PTS-STARTPTS[t];\
   [t]fps=14,scale=600:-1:flags=lanczos[c];\
   [c]split[s0][s1];[s0]palettegen=stats_mode=diff[p];\
   [s1][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" out.gif
```

`scale=600` is roughly 2× the 300px display width used in the README. 14 fps.
Keep every clip under 9 seconds.

Before trimming, find any dimming overlay by measurement rather than by eye —
iOS permission sheets and modals drop the frame luma, and sampling by hand at
1 fps steps straight over a two-second dialog:

```bash
ffmpeg -i in.mov -vf "fps=20,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null -
```

Sustained YAVG below the surrounding frames means something is covering the app.

Then verify the *output*, not your timings:

```bash
ffmpeg -i out.gif -vf "fps=1.2,scale=120:-1,tile=9x1" -frames:v 1 check.png
```

Record on a real device, portrait, in the Obsidian theme. The status bar and
rounded corners are what make it read as a shipped app instead of a simulator.

---

## Shot list

### 1. `rsvp-word.gif` — hero, top of README

**Why it's first:** it's the one thing a screenshot cannot convey. A still of
word mode is a single word on a black screen. The whole product is in the
motion.

**Setup:** a book already imported, opened at a paragraph with visible variety —
a long word, a comma, a full stop. Target speed 300 wpm so the beat is legible
rather than a blur. Crosshairs on, ORP highlight on. Focus mode on play, so the
chrome clears itself.

**Record (~8 s):**
1. Hold 1 s on the paused word with the chrome visible.
2. Tap to play. Chrome fades; words start moving.
3. Let it run through at least one full stop so the 2.2× beat is visible — the
   pause is the point.
4. Tap to pause. Chrome returns.

**Cut:** start ~0.5 s before the play tap, end ~0.5 s after the chrome returns.

---

### 2. `book-view.gif` — the swipe-down reveal

**Why:** this is the first-run "oh" moment, and it's the transition no
competitor screenshots — the page physically rising to meet the finger.

**Setup:** word mode, paused, mid-chapter. Book highlight granularity set to
word.

**Record (~7 s):**
1. Hold ~1 s on the paused word.
2. Swipe down slowly enough that the rubber-band drop is visible, and commit.
3. Once the page settles, tap play and let the highlight walk 2–3 lines,
   including one auto-scroll.

**Cut:** stop as soon as the second auto-scroll would begin. This is a glance.

---

### 3. `import-repair.gif` — the receipt

**Why:** the argument that Ka-Chaow respects your files. It's a claim in prose
and proof on screen.

**Setup:** a genuinely ugly PDF — a scanned-layout academic paper with running
headers, page numbers and footnote markers is ideal, because the repair tally
comes back large and non-round. Start on an empty-ish library or a collection
so the new book's arrival is legible.

**Record (~9 s):**
1. Tap the import button.
2. **Cut out the entire system file picker.** It's OS chrome, it dims the app,
   and it names directories you may not want on the internet. Measure it with
   the YAVG command above rather than guessing.
3. Resume on "Reading & repairing…".
4. Hold on the import preview long enough to read the numbers — words,
   sentences, paragraphs, repairs. This is the frame people will pause on.
5. Tap Add to library, and land on the book card appearing.

**Cut:** two segments concatenated around the picker, e.g.
`trim=0:1.4` + `trim=6.7:13.2`. Re-measure; the picker will not take the same
time twice.

---

### 4. `audio-voice.gif` — auditioning and narration

**Why:** "you can hear a voice before paying for a 64 MB download" is a
sentence people skim. Watching it happen takes two seconds.

**Setup:** Settings → Narration voice, with at least one neural voice not yet
downloaded so the sample-vs-download distinction is visible. Have a different
neural voice already downloaded for the second half.

**Record (~9 s):**
1. Scroll to the NEURAL VOICES section.
2. Tap Play sample on an undownloaded voice — the point is that the row is
   playable without the download.
3. Cut to the reader in Audio mode, playing, with the highlight following the
   narration for a line or two.

**Cut:** two segments. Drop any download progress bar — it's dead air and the
duration depends on the tester's connection.

**Note:** GIFs are silent. Consider a small speaker glyph or a caption in the
README line above it, or the sample-playing beat will read as a dead tap.

---

## Deliberately not filmed

- **The system file picker** (shot 3). OS chrome, and it exposes local
  directory names.
- **Download progress bars** (shot 4). Wall-clock dependent, and a GIF that
  loops mid-download looks broken.
- **The empty library state.** It's an honest screen but a bad first frame —
  a product tour should not open on nothing.
- **Settings scrolling in general.** There are a lot of sliders. A GIF of
  someone scrolling past sliders sells nothing; shot 4 enters Settings already
  at the section that matters.

## When files land here

Record source clips as `docs/media/src/<name>.mov` (gitignored — they're large).
Log each finished GIF below with its source file and exact trim timestamps, so
a future re-record knows what to look for.

| GIF | Source clip | Trim | Notes |
|---|---|---|---|
| `rsvp-word.gif` | — | — | not yet recorded |
| `book-view.gif` | — | — | not yet recorded |
| `import-repair.gif` | — | — | not yet recorded |
| `audio-voice.gif` | — | — | not yet recorded |
