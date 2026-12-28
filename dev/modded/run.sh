#!/bin/sh
# Modded Multiplayer without the game: our real scripts on a made-up game and a made-up Steam. Needs only Godot 4.7.1
# (the editor's program) and, without a screen, xvfb-run.
#   dev/modded/run.sh <Godot> page <page> [state] [1280x720]     opens one page to look at and click through
#   dev/modded/run.sh <Godot> pictures <folder> [page]           pictures of every page and state, small and large
#   dev/modded/run.sh <Godot> states                             which pages and states there are
#   dev/modded/run.sh <Godot> [part of a name] [folder]          all tries, or some; with pictures
# Everything else happens in a temporary folder. KEEP=1 leaves it there and says where.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
godot=$1
what=${2:-}
dir=$(mktemp -d)
[ -n "${KEEP:-}" ] && echo "$dir" || trap 'rm -rf "$dir"' EXIT
cp -r "$here/project" "$dir/project"
mkdir "$dir/scripts" "$dir/logs"
cp "$here"/../../crates/dmm-core/lobby/*.gd "$dir/scripts/"
for script in "$here"/../../crates/dmm-core/lobby/modded/*.gd; do
  [ -e "$script" ] || continue
  cp "$script" "$dir/scripts/modded_$(basename "$script")"
done
screen=
[ -n "${DISPLAY:-}" ] || screen="xvfb-run -a -s '-screen 0 1920x1080x24'"
# go <name> <shared folder> <more>...: one copy of the game. Says how it went, and is wrong if a script had a mistake.
go() {
  name=$1 shared=$2
  shift 2
  mkdir -p "$dir/home-$name"
  code=0
  HOME="$dir/home-$name" XDG_DATA_HOME="$dir/home-$name" eval "timeout ${LONGEST:-120} $screen \"\$godot\" --path \"\$dir/project\" --rendering-driver opengl3 --audio-driver Dummy -- \"--scripts=\$dir/scripts\" \"--shared=\$dir/steam-\$shared\" \"\$@\"" >"$dir/logs/$name.log" 2>&1 || code=$?
  grep -E '^(FAILED|ok|All good|[0-9]+ of)|SCRIPT ERROR|Parse Error|^ {6}|^ +at: .*\.gd' "$dir/logs/$name.log" | { [ -n "${QUIET:-}" ] && grep -v '^ok' || cat; } || true
  grep -hE 'SCRIPT ERROR|Parse Error' "$dir/steam-$shared"/*.log 2>/dev/null && code=1
  if grep -qE 'SCRIPT ERROR|Parse Error' "$dir/logs/$name.log"; then code=1; fi
  [ $code = 0 ] || { echo "FAILED  $name (ended with $code)"; touch "$dir/bad"; }
}
states() {
  grep -oE '"[a-z]+": \[.*\]' "$dir/project/states.gd" | head -6 | tr -d '",[]:' | while read -r page all; do
    for state in $all; do echo "$page $state"; done
  done
}
case "$what" in
  states) states ;;
  page) LONGEST=86400 go page page --do=page "--page=$3" ${4:+"--state=$4"} "--size=${5:-1600x900}" --stay ;;
  pictures)
    mkdir -p "$3"
    out=$(cd "$3" && pwd)
    states | grep "^${4:-}" >"$dir/list"
    n=0
    while read -r page state; do
      for size in 1280x720 1920x1080; do
        QUIET=1 go "$page-$state-$size" "$page-$state-$size" --do=page "--page=$page" "--state=$state" "--size=$size" "--shot=$out" </dev/null &
        n=$((n + 1))
        [ $((n % ${AT_ONCE:-4})) != 0 ] || wait
      done
    done <"$dir/list"
    wait
    ls "$out"
    ;;
  *)
    n=0
    for try in "$here"/project/try_*.gd; do
      name=$(basename "$try" .gd)
      case "$name" in *"$what"*) ;; *) continue ;; esac
      go "$name" "$name" "--do=$name" ${3:+"--shot=$3"} ${SIZE:+"--size=$SIZE"} &
      # Not all at once: some of them take times.
      n=$((n + 1))
      [ $((n % ${AT_ONCE:-4})) != 0 ] || wait
    done
    wait
    ;;
esac
[ ! -e "$dir/bad" ]
