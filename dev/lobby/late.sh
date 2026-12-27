#!/bin/sh
# Three copies of the made-up game: two in a match, and one that comes into the lobby while it runs, is asked about the
# mods and goes in with a yes, without an answer, or with a no (project/late.gd). About a minute.
#   dev/lobby/late.sh <Godot 4.7.1 editor> <release template> <unpacked DefiladeSE folder>
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cargo build -q --manifest-path "$here/../../Cargo.toml" -p dmm-core --features lobby-mods --example lobby_mods
put=${CARGO_TARGET_DIR:-$here/../../target}/debug/examples/lobby_mods
cp -r "$here/project" "$dir/project"
HOME="$dir/home" "$1" --headless --path "$dir/project" --export-pack Linux "$dir/game.pck" >"$dir/export.log" 2>&1 || cat "$dir/export.log"
unset XDG_DATA_HOME
mkdir "$dir/sync" "$dir/tmp"
for me in 21 22 23; do
  mkdir -p "$dir/$me/home"
  cp "$2" "$dir/$me/game"
  chmod +x "$dir/$me/game"
  cp "$dir/game.pck" "$dir/$me/game.pck"
  cp -r "$here/mods" "$dir/$me/mods"
  cp -r "$3" "$dir/$me/mods/DefiladeSE"
  touch "$dir/$me/Defilade.exe" "$dir/$me/Defilade.pck"
  APPDATA="$dir/$me/appdata" "$put" "$dir/$me"
  sed -i 's/^const PATIENCE_MS := .*/const PATIENCE_MS := 3000/' "$dir/$me/mods/dmm_lobby/main.gd"
done
for me in 21 22 23; do
  HOME="$dir/$me/home" APPDATA="$dir/$me/appdata" TMPDIR="$dir/tmp" timeout 150 "$dir/$me/game" --headless -- --who=late --me=$me --sync="$dir/sync" >"$dir/$me.log" 2>&1 &
done
wait
bad=0
for me in 21 22 23; do
  grep -E '^(ok|FAILED|late:)|SCRIPT ERROR|Parse Error' "$dir/$me.log" | sed "s/^/$me  /"
  grep -q '^late: All good' "$dir/$me.log" || { bad=1; tail -n 15 "$dir/$me.log"; }
done
exit $bad
