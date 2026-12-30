#!/usr/bin/env bash
# Copy to a clean home or a staging directory. Never replace existing configs.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
root=${1:-"$HOME"}
[[ "$root" = /* && "$root" != / ]] || { echo 'Expected an absolute home directory' >&2; exit 2; }
targets=(
 .config/system1 .config/noctalia/system1.toml .config/noctalia/palettes/System1.json
 .config/fontconfig/conf.d/50-system1.conf .local/share/fonts/system1
 .local/share/icons/System1-Dark .local/share/icons/System1-Light
 .local/lib/niri-idle-bar .local/lib/niri-pip
)
for unit in services/*.service; do targets+=(".config/systemd/user/${unit##*/}"); done
for path in "${targets[@]}"; do
    if [[ -e "$root/$path" || -L "$root/$path" ]]; then
        echo "Already exists: $root/$path. Use an empty staging directory." >&2
        exit 1
    fi
done
[[ -x src/system1-bg && -x extras/idle/idle-events && -f build/noctalia/base.sha256 ]] || ./build.sh
for path in "${targets[@]}"; do mkdir -p "$root/$(dirname "$path")"; done
s="$root/.config/system1"
cp -a system1 "$s"
install -m755 src/system1-bg "$s/bin/"
cp -a build/icons "$s/"
cp -a build/noctalia/. "$s/noctalia/"
cp -a services/*.service "$root/.config/systemd/user/"
cp -a fonts "$root/.local/share/fonts/system1"
cp -a fontconfig/50-system1.conf "$root/.config/fontconfig/conf.d/"
cp -a extras/pip "$root/.local/lib/niri-pip"
mkdir "$root/.local/lib/niri-idle-bar"
cp -a extras/idle/{bar.py,idle-events,idle-cursor.kdl} "$root/.local/lib/niri-idle-bar/"
cp -a niri "$s/niri"
sed -i 's|include "../system1/niri.kdl"|include "../niri.kdl"|' "$s/niri/config.kdl"
ln -s ../system1/overlay.toml "$root/.config/noctalia/system1.toml"
ln -s ../../system1/noctalia/System1.json "$root/.config/noctalia/palettes/System1.json"
for variant in Dark Light; do
    ln -s "../../../.config/system1/icons/System1-$variant" "$root/.local/share/icons/System1-$variant"
done
printf 'Installed under %s. Follow README.md to activate.\n' "$root"
