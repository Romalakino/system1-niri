#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
mkdir -p build
rsvg-convert src/crane.svg -o build/crane.png
magick build/crane.png -alpha extract -depth 8 system1/assets/bird.pgm
export XDG_CONFIG_HOME="$PWD" SYSTEM1_TIME=29
for mode in light dark; do
    hour=12
    if [[ "$mode" == dark ]]; then hour=23; fi
    src/system1-bg --snapshot 1280 720 "$mode" "$hour" build/preview.ppm
    magick build/preview.ppm -strip "previews/$mode.png"
    src/system1-bg --snapshot 1920 1080 "$mode" "$hour" build/full.ppm
    file=day
    if [[ "$mode" == dark ]]; then file=night; fi
    magick build/full.ppm -strip "apps/sddm/system1/$file.png"
done
cp apps/sddm/system1/night.png apps/firefox/chrome/night.png
SYSTEM1_SCENE=saver SYSTEM1_TIME=7 src/system1-bg --snapshot 1280 720 dark 23 build/saver.ppm
magick build/saver.ppm -strip previews/saver.png
