#!/bin/sh
# Tries the mod inspector (crates/dmm-core/inspector) in a release build of Godot like the game's own,
# with DefiladeSE, made-up mods and the stand-in game of dev/live. The manager's own code tells it about
# the mods.
#   dev/inspector/run.sh <Godot 4.7.1 editor> <release template> <unpacked DefiladeSE folder> [folder for pictures] [picture to put behind]
# DefiladeSE isn't in this repository. Needs a screen, or xvfb-run. Everything else happens in a
# temporary folder.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
pictures=
if [ -n "${4:-}" ]; then mkdir -p "$4"; pictures=$(cd "$4" && pwd); fi
game="$dir/steamapps/common/Defilade"
user="$dir/home/.local/share/godot/app_userdata/Load now test"
proton="$dir/steamapps/compatdata/5246700/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata"
mkdir -p "$game/mods/dmm_live" "$game/mods_disabled" "$user" "$proton"
ln -s "$user" "$proton/Defilade"
touch "$game/Defilade.exe" "$game/Defilade.pck"
echo '{"disabled_mods": ["night_battles"], "settings": {"night_battles": {"moon": false}}}' > "$user/defiladese_config.json"
cp -r "$here/../live/project" "$dir/project"
cp "$here/main.gd" "$dir/project/main.gd"
cp -r "$3" "$game/mods/DefiladeSE"
cp -r "$here/mods/"* "$game/mods"
mv "$game/mods/bigger_maps" "$game/mods_disabled"
cp "$here/../../crates/dmm-core/live/"*.gd "$game/mods/dmm_live"
echo '{"id": "dmm_live", "priority": -1500000}' > "$game/mods/dmm_live/mod.json"
cargo run -q --manifest-path "$here/../../Cargo.toml" -p dmm-core --example tell_inspector -- "$game"
unset XDG_DATA_HOME
cp "$2" "$game/game"
chmod +x "$game/game"
HOME="$dir/home" "$1" --headless --path "$dir/project" --export-pack Linux "$game/game.pck" >"$dir/export.log" 2>&1 || cat "$dir/export.log"
screen=
[ -n "${DISPLAY:-}" ] || screen="xvfb-run -a -s '-screen 0 2560x1440x24'"
code=0
HOME="$dir/home" eval "$screen" timeout 150 '"$game/game"' --rendering-driver opengl3 --audio-driver Dummy -- '"--pictures=$pictures"' '"--behind=${5:-}"' >"$dir/out.log" 2>&1 || code=$?
grep -E '^(ok|FAILED|All good|[0-9]+ failed|DefiladeSE)' "$dir/out.log" || true
# A release build tells of mistakes in running scripts only in its own code, if at all.
grep -iE 'error|inspector' "$dir/out.log" | grep -v broken_script | head -20 || true
[ "$code" = 0 ] || echo "Exit code $code"
exit "$code"
