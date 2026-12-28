#!/bin/bash
# guard.sh <output.dll>: builds the guard in ../guard, with its doors, for the trial.
set -e
about="$(mktemp -d)/about.o"
${WINDRES:-windres} "$(dirname "$0")/guard.rc" "$about" # who made it and what it is, under Properties
${CXX:-g++} -std=c++17 -O2 -Wno-cast-function-type -shared -static -o "$1" "$(dirname "$0")/../guard/guard.cpp" "$about" \
  -lws2_32 -lshell32 -lole32 -lgdi32 -liphlpapi
