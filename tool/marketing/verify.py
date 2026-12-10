#!/usr/bin/env python3
"""Checks every exported asset against its store spec."""
import glob, json, os, subprocess, sys
from PIL import Image

root = sys.argv[1]
SPECS = {
    'app_store/iphone_6.9': (1320, 2868),
    'app_store/ipad_13': (2064, 2752),
    'google_play/phone': (1080, 1920),
}
bad = []
for sub, size in SPECS.items():
    for p in sorted(glob.glob(f'{root}/{sub}/*/*.png')):
        im = Image.open(p)
        if im.size != size or im.mode != 'RGB':
            bad.append(f'{p}: {im.size} {im.mode}')
for p, size in [(f'{root}/google_play/icon_512.png', (512, 512))] + [
        (f, (1024, 500)) for f in glob.glob(f'{root}/google_play/feature_graphic_*.png')]:
    im = Image.open(p)
    if im.size != size or 'A' in im.mode:
        bad.append(f'{p}: {im.size} {im.mode}')
for p in sorted(glob.glob(f'{root}/app_store/app_preview/*.mp4')):
    info = json.loads(subprocess.check_output([
        '/opt/homebrew/bin/ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', p]))
    v = [s for s in info['streams'] if s['codec_type'] == 'video'][0]
    a = [s for s in info['streams'] if s['codec_type'] == 'audio']
    dur = float(info['format']['duration'])
    want = (1200, 1600) if '_ipad_' in p else (886, 1920)
    size = os.path.getsize(p)
    ok = ((v['width'], v['height']) == want and v['codec_name'] == 'h264'
          and v['r_frame_rate'] == '30/1' and a and a[0]['codec_name'] == 'aac'
          and a[0]['channels'] == 2 and 15 <= dur <= 30 and size < 10_000_000)
    print(f"{os.path.basename(p)}: {v['width']}x{v['height']} {v['codec_name']} {v['r_frame_rate']} "
          f"audio={a[0]['codec_name'] if a else None}/{a[0]['channels'] if a else 0}ch "
          f"{dur:.1f}s {size/1e6:.2f}MB {'OK' if ok else 'FAIL'}")
    if not ok:
        bad.append(p)
n = len(glob.glob(f'{root}/**/*.png', recursive=True))
print(f'{n} PNGs checked')
if bad:
    sys.exit('FAILED:\n' + '\n'.join(bad))
print('all assets OK')
