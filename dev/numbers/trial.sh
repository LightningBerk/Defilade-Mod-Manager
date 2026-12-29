#!/bin/sh
# Runs the example try_numbers, which tries a copy of the real game, with the stand-in game:
#   dev/numbers/trial.sh <Godot 4.7.1 editor> <its Linux release template> <unpacked DefiladeSE> [<results>]
# The third is the folder with DefiladeSE's library and its mods folder, which isn't in
# this repository. Needs a screen, or xvfb-run. Many names are missing in the stand-in, so the
# lines about those fail here. Set APP to a built app to have it asked, too.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
results=$(realpath -m "${4:-$dir/results}")
export HOME="$dir/home" XDG_DATA_HOME="$dir/home/share"
(cd "$here/../.." && HOME=$(getent passwd "$(id -u)" | cut -d: -f6) cargo build -q -p dmm-core --example try_numbers)
game="$dir/copy/game"
# Where the app looks for the player's folder of a Windows game, and where Godot has it.
user="$dir/compatdata/5246700/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Defilade"
mkdir -p "$game" "$dir/copy/data" "$user" "$HOME/share/godot/app_userdata"
ln -s "$user" "$HOME/share/godot/app_userdata/Defilade"
cp -r "$here/project" "$dir/project"
sed -i 's/^config\/name=.*/config\/name="Defilade"/' "$dir/project/project.godot"
"$1" --headless --path "$dir/project" --import >/dev/null 2>&1
"$1" --headless --path "$dir/project" --export-pack Linux "$game/Defilade.pck" >/dev/null 2>&1
cp "$2" "$game/Defilade.exe"
chmod +x "$game/Defilade.exe"
cp -r "$3/mods" "$game/mods"
cp "$3/libsentry.windows.release.x86_64.dll" "$game/mods/DefiladeSE/dmm-loader.dll"
printf 'MZ made-up library' > "$game/libsentry.windows.release.x86_64.dll"
cp "$here/../../target/debug/examples/try_numbers" "$dir/"
[ -z "${APP:-}" ] || cp "$APP" "$dir/defilade-mod-manager"
screen=
[ -n "${DISPLAY:-}" ] || screen="xvfb-run -a"
$screen "$dir/try_numbers" "$dir/copy" "$results" --rendering-driver opengl3 --audio-driver Dummy
