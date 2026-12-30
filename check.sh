#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
./install.sh "$tmp"
if ./install.sh "$tmp" 2>/dev/null; then exit 1; fi
niri validate -c "$tmp/.config/system1/niri/config.kdl"
mkdir -p "$tmp/.config/niri"
cp niri/entry.kdl "$tmp/.config/niri/config.kdl"
HOME="$tmp" niri validate -c "$tmp/.config/niri/config.kdl"
HOME="$tmp" niri validate -c "$tmp/.local/lib/niri-idle-bar/idle-cursor.kdl"
noctalia config validate "$tmp/.config/noctalia/system1.toml"
for v in Light Dark; do test -f "$tmp/.local/share/icons/System1-$v/scalable/apps/chatgpt.svg"; done
test -f "$tmp/.config/noctalia/palettes/System1.json"
for m in light dark; do
 XDG_CONFIG_HOME="$tmp/.config" src/system1-bg --snapshot 640 360 "$m" 12 "$tmp/$m.ppm"
 test -s "$tmp/$m.ppm"
done
if cmp -s "$tmp/light.ppm" "$tmp/dark.ppm"; then exit 1; fi
(cd "$tmp" && XDG_RUNTIME_DIR="$tmp" python3 -B "$OLDPWD/extras/idle/test_bar.py")
python3 - <<'PY'
from pathlib import Path
import json,tomllib,xml.etree.ElementTree as ET
for d in ('system1','apps','icons','extras'):
 for p in Path(d).rglob('*'):
  if p.suffix=='.toml':tomllib.loads(p.read_text())
  if p.suffix=='.json':json.loads(p.read_text())
  if p.suffix=='.svg':ET.parse(p)
  if p.suffix=='.py' or p.name=='ledctl':compile(p.read_text(),str(p),'exec')
for p in Path('apps/codex').glob('*.txt'):
 assert json.loads(p.read_text().split(':',1)[1])['variant']==p.stem
PY
echo 'Checks passed'
