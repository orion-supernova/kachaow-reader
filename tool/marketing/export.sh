#!/usr/bin/env bash
# Copies the rendered marketing assets into the store_assets folder (outside
# git) with store-friendly names, builds the 512 px Play icon and the
# listing copy, and verifies every size.
#
#   tool/marketing/export.sh [dest]   (default: ../store_assets)
set -euo pipefail
cd "$(dirname "$0")/../.."
DEST=${1:-../store_assets}
B=build/marketing
for l in en tr; do
  loc=$([[ $l == en ]] && echo en-US || echo tr)
  for pair in "iphone69:app_store/iphone_6.9" "ipad13:app_store/ipad_13" "play_phone:google_play/phone"; do
    src=${pair%%:*}; dst=$DEST/${pair#*:}/$loc
    mkdir -p "$dst"
    cp $B/$src/$l/*.png "$dst/"
  done
  mkdir -p "$DEST/google_play"
  cp $B/play_feature/$l/feature_graphic.png "$DEST/google_play/feature_graphic_1024x500_$loc.png"
done
# Play icon: the full-bleed iOS master (opaque, Google applies the mask).
sips -z 512 512 ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png \
  --out "$DEST/google_play/icon_512.png" >/dev/null
if [[ -d $B/video/out ]]; then
  mkdir -p "$DEST/app_store/app_preview"
  cp $B/video/out/*.mp4 "$DEST/app_store/app_preview/"
fi
python3 tool/marketing/listing.py "$DEST/listing.md"
python3 tool/marketing/verify.py "$DEST"
python3 tool/marketing/readme.py "$DEST"
