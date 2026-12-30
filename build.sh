#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
python=${PYTHON:-python3}
"$python" -c 'from PIL import Image; from fontTools.ttLib import TTFont'
pkg-config --exists wayland-client wayland-egl egl glesv2 wayland-protocols
test -r /usr/share/noctalia/assets/fonts/noctalia-tabler.ttf
test -d /usr/share/icons/breeze
make -C src
./extras/idle/build.sh
"$python" src/build-icons.py
for variant in Dark Light; do
    cp -a "icons/System1-$variant/." "build/icons/System1-$variant/"
done
"$python" src/pixel-icons.py
sha256sum /usr/share/noctalia/assets/fonts/noctalia-tabler.ttf > build/noctalia/base.sha256
noctalia config validate "$PWD/system1/overlay.toml"
niri validate -c "$PWD/niri/config.kdl"
