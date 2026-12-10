#!/usr/bin/env python3
"""Narration track for the Listen preview video.

The video harness (preview_video_test.dart) speaks every utterance the
app's narrator sends to the speech engine with the macOS system voice
(Samantha / Yelda, the Apple system voices the free tier uses on iOS) into
build/marketing/video/tts/<locale>/, paces the on-screen highlight to each
clip, and logs start/end times on the video timeline (utterances.json).

  mix <video_dir> <out.wav>
      lays the clips on that timeline (cut where the user paused or changed
      speed) as one stereo 44.1 kHz track.
"""
import hashlib, json, os, subprocess, sys

FFMPEG = '/opt/homebrew/bin/ffmpeg'


def tts_dir(locale):
    d = os.path.join('build', 'marketing', 'video', 'tts', locale)
    os.makedirs(d, exist_ok=True)
    return d


def clip_path(locale, key):
    return os.path.join(tts_dir(locale), hashlib.sha1(key.encode()).hexdigest()[:16] + '.aiff')


def mix(video_dir, out):
    log = json.load(open(os.path.join(video_dir, 'utterances.json')))
    locale = log['locale']
    total = log['duration']
    args = [FFMPEG, '-y', '-v', 'error']
    filters, labels = [], []
    for i, u in enumerate(log['utterances']):
        args += ['-i', clip_path(locale, u['key'])]
        length = max(0.0, u.get('end', total) - u['start'])
        ms = int(round(u['start'] * 1000))
        filters.append(
            f'[{i}:a]aformat=sample_rates=44100:channel_layouts=stereo,'
            f'atrim=0:{length:.3f},afade=t=out:st={max(0, length - 0.06):.3f}:d=0.06,'
            f'adelay={ms}|{ms}[a{i}]')
        labels.append(f'[a{i}]')
    n = len(labels)
    filters.append(''.join(labels) + f'amix=inputs={n}:normalize=0,'
                   f'apad,atrim=0:{total:.3f},volume=1.0[out]')
    args += ['-filter_complex', ';'.join(filters), '-map', '[out]', '-ar', '44100', '-ac', '2', out]
    subprocess.check_call(args)


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'mix':
        mix(sys.argv[2], sys.argv[3])
