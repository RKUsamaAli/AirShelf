#!/usr/bin/env bash
# Generates a small test library for the dev server and the web tests.
# Needs ffmpeg. Usage: scripts/make-fixtures.sh [OUT_DIR]   (default: .fixtures/media)
set -euo pipefail
OUT="${1:-$(cd "$(dirname "$0")/.." && pwd)/.fixtures/media}"
rm -rf "$OUT"
mkdir -p "$OUT/Camera" "$OUT/Trips/Paris" "$OUT/Trips/Rome" "$OUT/Videos"

img() { # name size color text
  ffmpeg -v error -y -f lavfi -i "color=c=$3:s=$2,drawtext=text='$4':fontcolor=white:fontsize=64:x=(w-tw)/2:y=(h-th)/2" \
    -frames:v 1 -q:v 3 "$1" 2>/dev/null || ffmpeg -v error -y -f lavfi -i "color=c=$3:s=$2" -frames:v 1 -q:v 3 "$1"
}

for i in $(seq -w 1 24); do img "$OUT/Camera/IMG_00$i.jpg" 1200x900 "0x$(printf '%02x' $((10#$i*9)))6699" "Camera $i"; done
for i in 1 2 3 4 5; do img "$OUT/Trips/Paris/paris_$i.jpg" 900x1200 "0x99$(printf '%02x' $((i*40)))33" "Paris $i"; done
for i in 1 2 3; do img "$OUT/Trips/Rome/rome_$i.png" 1000x1000 "0x3344$(printf '%02x' $((i*60)))" "Rome $i"; done
img "$OUT/Trips/trip_cover.jpg" 1200x800 orange "Trips"
img "$OUT/loose.jpg" 800x800 purple "Loose"

# H.264 + AAC, 12 s, keyframe every second so seeking is exact.
ffmpeg -v error -y -f lavfi -i "testsrc2=s=1280x720:r=30:d=12" -f lavfi -i "sine=f=440:d=12" \
  -c:v libx264 -preset veryfast -g 30 -pix_fmt yuv420p -c:a aac -shortest -movflags +faststart "$OUT/Videos/clip_h264.mp4"
# HEVC (hvc1), 4 s: Chrome/Firefox need the H.264 conversion path.
ffmpeg -v error -y -f lavfi -i "testsrc=s=640x360:r=25:d=4" -c:v libx265 -preset ultrafast -tag:v hvc1 \
  -pix_fmt yuv420p -x265-params log-level=error "$OUT/Videos/clip_hevc.mp4"
# Larger file (~20 MB) for range/seek tests near the end.
ffmpeg -v error -y -f lavfi -i "testsrc2=s=1920x1080:r=30:d=30" -c:v libx264 -preset ultrafast -b:v 5M -g 30 \
  -pix_fmt yuv420p -movflags +faststart "$OUT/Videos/big_seek.mp4"

# Spread the modification times so "newest first" is meaningful.
n=0
find "$OUT" -type f | sort | while read -r f; do
  n=$((n+1)); t=$((1767225600 + n * 3600))
  perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1]' "$t" "$f"   # portable on macOS and Linux
done
echo "Fixtures in $OUT"
find "$OUT" -type f | wc -l
