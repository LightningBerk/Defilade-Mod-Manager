#!/bin/sh
# The whole way of a first modded lobby, from Play to the match, as a player goes it: with the real window
# of the manager (a test version, see DMM_TEST_NEWER), and a made-up game and Steam. The host's copy plays by itself.
#   dev/first/run.sh <Godot 4.7.1 editor> <release template> <unpacked DefiladeSE folder> [folder for pictures] [part of a way's name]
# Linux only. Needs webkit2gtk-driver, xvfb, openbox and wmctrl. DefiladeSE isn't in this repository.
# SCREEN=3200x2000 GDK_SCALE=2 makes the pictures of the manager twice as sharp.
# Everything happens in a temporary folder. KEEP=1 leaves it there and says where.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../..
cargo build -q --manifest-path "$root/Cargo.toml" --features lobby-mods
cargo build -q --manifest-path "$root/Cargo.toml" -p dmm-core --features lobby-mods --example lobby_mods
dir=$(mktemp -d)
[ -z "${4:-}" ] || mkdir -p "$4"
[ -n "${KEEP:-}" ] && echo "$dir" || trap 'rm -rf "$dir"' EXIT
cp -r "$here/../lobby/project" "$dir/project"
cp -r "$here"/project/* "$dir/project"
HOME="$dir/home" "$1" --headless --path "$dir/project" --import >"$dir/export.log" 2>&1 || true
HOME="$dir/home" "$1" --headless --path "$dir/project" --export-pack Linux "$dir/game.pck" >>"$dir/export.log" 2>&1 || { cat "$dir/export.log"; exit 1; }
# The same with the menu and the lobbies of dev/modded.
cp -r "$here/../modded/project" "$dir/modded"
cp "$here"/project/hands.gd "$here"/project/export_presets.cfg "$here"/project/project.godot "$here"/modded/main.gd "$dir/modded"
HOME="$dir/home" "$1" --headless --path "$dir/modded" --import >>"$dir/export.log" 2>&1 || true
HOME="$dir/home" "$1" --headless --path "$dir/modded" --export-pack Linux "$dir/modded.pck" >>"$dir/export.log" 2>&1 || { cat "$dir/export.log"; exit 1; }
bin=${CARGO_TARGET_DIR:-$root/target}/debug
export DMM_TRY="$dir" DMM_TEMPLATE="$2" DMM_EXTENDER="$3" DMM_PICTURES="${4:-}" DMM_APP="$bin/defilade-mod-manager" DMM_PUT="$bin/examples/lobby_mods" DMM_MODS="$here/../lobby/mods"
# Each way sees only its own programs, because the manager looks for any running Defilade.
try() {
  code=0
  DMM_WAY=$1 unshare --user --map-root-user --pid --fork --mount-proc "$here/screen.sh" >"$dir/way-$1.log" 2>&1 || code=$?
  cat "$dir/way-$1.log"
  echo $code >"$dir/way-$1.code"
}
running=0
for way in $(node "$here/play.mjs" list "${5:-}"); do
  try "$way" &
  running=$((running + 1))
  [ $((running % ${AT_ONCE:-3})) != 0 ] || wait
done
wait
! grep -qv '^0$' "$dir"/way-*.code
