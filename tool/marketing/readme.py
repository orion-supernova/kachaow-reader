#!/usr/bin/env python3
"""Writes store_assets/README.md: every exported file with its size and content."""
import glob, json, os, subprocess, sys
from PIL import Image

root = sys.argv[1]

SCENES = {
    '01_kachaow': ('Ka-Chaow mode (RSVP word on its red focus letter), Obsidian',
                   'One word. Full focus.', 'Tek kelime, tam odak.'),
    '02_modes': ('Reading-mode picker: Read, Listen, Guided, Ka-Chaow, Atelier',
                 'Four ways to read.', 'Nasıl istersen öyle oku.'),
    '03_guided': ('Guided mode highlighting a sentence on the page, Obsidian',
                  'Let the page lead.', 'Bırak, sayfa yol göstersin.'),
    '04_read': ('Read mode page (justified, hyphenated), Atelier',
                'Reads like paper.', 'Kâğıt gibi sayfalar.'),
    '05_listen': ('Listen mode: cover, spoken sentence with word highlight, speed + sleep timer, Obsidian',
                  'Listen along.', 'Dinleyerek oku.'),
    '06_typography': ('Themes & Settings sheet: page themes, text size, reading fonts, Atelier',
                      'Make it yours.', 'Sayfanı kendine göre ayarla.'),
    '07_goals': ('Daily-goal celebration with the week\'s streak, Obsidian',
                 'Build a reading habit.', 'Okumayı alışkanlık yap.'),
    '08_library': ('Library with Continue reading and generated covers (public-domain titles), Atelier',
                   'Bring any book.', 'Tüm kitapların tek yerde.'),
}

VIDEOS = {
    'kachaow': 'Ka-Chaow RSVP playing, speed raised live, then switch to Guided mode and play',
    'listen': 'Listen mode narrating with word highlight (system voice audio), live speed change, 15-min sleep timer',
    'goals': 'Library, Stats (goal ring, streaks, 14-day chart), then the daily-goal celebration',
}


def png_rows(sub):
    rows = []
    for p in sorted(glob.glob(f'{root}/{sub}/*/*.png')):
        rel = os.path.relpath(p, root)
        sid = os.path.basename(p)[:-4]
        w, h = Image.open(p).size
        loc = p.split('/')[-2]
        desc, en, tr = SCENES[sid]
        rows.append(f'| `{rel}` | {w}×{h} | {desc} | “{tr if loc == "tr" else en}” |')
    return rows


out = ['# Ka-Chaow Reader 1.0.28 · Store assets', '',
       'Generated from the real app widgets by the harnesses in `tool/marketing/` '
       '(branch `wt/marketing`). Regenerate with:', '',
       '```',
       'flutter test tool/marketing/marketing_shots_test.dart   # screenshots + feature graphic',
       'tool/marketing/make_videos.sh                           # app previews',
       'tool/marketing/export.sh ../store_assets                # copy, icon, listing, verify',
       '```', '',
       'All PNGs are opaque RGB (no alpha). Sample text is the app\'s own onboarding sampler '
       '(Aesop\'s fables, public domain, retold in EN/TR); the library shows public-domain '
       'classics with the app\'s generated covers. `privacy-facts.md` is maintained separately.', '',
       '## Copy', '', '- `listing.md`: App Store + Google Play listing text, EN and TR, with character counts.', '']

for sub, title, note in [
    ('app_store/iphone_6.9', 'App Store · iPhone 6.9" screenshots',
     'App rendered as a 440×956 pt iPhone (Pro Max class) at 3×, framed.'),
    ('app_store/ipad_13', 'App Store · iPad 13" screenshots',
     'App laid out as an 834×1112 pt iPad (real iPad layout, not a stretched phone), framed on the 13" canvas.'),
    ('google_play/phone', 'Google Play · phone screenshots',
     'App rendered as a 448×996 dp Android phone, framed (9:16).'),
]:
    out += [f'## {title}', '', note, '', '| File | Size | Screen | Caption |', '|---|---|---|---|']
    out += png_rows(sub) + ['']

out += ['## Google Play · graphics', '', '| File | Size | Content |', '|---|---|---|']
for p in sorted(glob.glob(f'{root}/google_play/*.png')):
    w, h = Image.open(p).size
    rel = os.path.relpath(p, root)
    what = ('App icon (full-bleed square from the iOS 1024 master; Play applies its own mask)'
            if 'icon' in p else
            'Feature graphic: icon, name, tagline and the Ka-Chaow focus word'
            + (' (Turkish tagline)' if p.endswith('_tr.png') else ' (English tagline)'))
    out.append(f'| `{rel}` | {w}×{h} | {what} |')
out.append('')

out += ['## App Store · app previews', '',
        'H.264 High, 30 fps, yuv420p, stereo AAC 44.1 kHz, each under 10 MB. Frames are rendered '
        'from the real app widgets driven by real taps (30 fps frame-by-frame), not a simulator '
        'screen recording. Captions are short red pills. Ka-Chaow and Goals have a silent stereo '
        'track; Listen carries the narration spoken by the Apple system voice (Samantha / Yelda), '
        'timed to the on-screen highlight. Set the poster frame in App Store Connect.', '',
        '| File | Size | Length | MB | Content |', '|---|---|---|---|---|']
for p in sorted(glob.glob(f'{root}/app_store/app_preview/*.mp4')):
    info = json.loads(subprocess.check_output([
        '/opt/homebrew/bin/ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', p]))
    v = [s for s in info['streams'] if s['codec_type'] == 'video'][0]
    name = os.path.basename(p)
    kind = name.split('_')[0]
    loc = 'TR' if name.endswith('_tr.mp4') else 'EN'
    dev = 'iPad 13"' if '_ipad_' in name else 'iPhone 6.9"'
    out.append(f'| `{os.path.relpath(p, root)}` | {v["width"]}×{v["height"]} | '
               f'{float(info["format"]["duration"]):.1f} s | {os.path.getsize(p)/1e6:.1f} | '
               f'{dev}, {loc}: {VIDEOS[kind]} |')
out.append('')
out += ['## Notes', '',
        '- Order the screenshots 01→08; the first three carry the story (Ka-Chaow, four modes, Guided).',
        '- Upload the iPhone 6.9" and iPad 13" sets; App Store Connect scales them down for smaller devices.',
        '- Play phone screenshots are 9:16 (1080×1920). The Play icon is opaque; Play applies the rounded mask.',
        '- Videos are frame renders of the real widgets, not simulator recordings; if App Review asks for '
        'captured footage, re-record the same flows on a simulator with `xcrun simctl io <udid> recordVideo`.',
        '- Captions avoid vendor names and promise nothing not in 1.0 (no Studio Voices; see listing.md).',
        '']
open(f'{root}/README.md', 'w').write('\n'.join(out))
print('wrote README.md')
