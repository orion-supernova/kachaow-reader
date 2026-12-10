#!/usr/bin/env bash
# Renders the App Store preview videos (frames from preview_video_test.dart)
# and encodes them: H.264 High, 30 fps, yuv420p, stereo AAC 44.1 kHz.
# The Listen video gets a narration track (system voice, see narration.py);
# the others get a silent stereo track (App Store requires an audio track).
#
#   tool/marketing/make_videos.sh [video names…]   (default: all)
#   OUT=../store_assets/app_preview tool/marketing/make_videos.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
FFMPEG=/opt/homebrew/bin/ffmpeg
OUT=${OUT:-build/marketing/video/out}
mkdir -p "$OUT"
ALL="kachaow_iphone_en kachaow_iphone_tr kachaow_ipad_en kachaow_ipad_tr listen_iphone_en listen_iphone_tr goals_iphone_en goals_iphone_tr"
NAMES=${*:-$ALL}

render() { MKT_VIDEOS=$1 flutter test tool/marketing/preview_video_test.dart >/dev/null; }

for name in $NAMES; do
  dir=build/marketing/video/$name
  echo "== $name"
  render "$name"
  audio=()
  if [[ $name == listen_* ]]; then
    python3 tool/marketing/narration.py mix "$dir" "$dir/narration.wav"
    audio=(-i "$dir/narration.wav")
  else
    audio=(-f lavfi -i "anullsrc=channel_layout=stereo:sample_rate=44100")
  fi
  if [[ $name == *_ipad_* ]]; then size=1200:1600; else size=886:1920; fi
  "$FFMPEG" -y -v error -framerate 30 -start_number 1 -i "$dir/f%05d.png" "${audio[@]}" \
    -vf "scale=$size:flags=lanczos,format=yuv420p" -r 30 \
    -c:v libx264 -profile:v high -level 4.0 -preset slow -crf 21 -maxrate 3M -bufsize 6M \
    -c:a aac -b:a 128k -ar 44100 -ac 2 -shortest -movflags +faststart \
    "$OUT/$name.mp4"
  ls -lh "$OUT/$name.mp4"
done
