#!/usr/bin/env bash
# Full automated check stack. Exit 0 = ship-ready to hand to a human.
set -u
G=${GODOT:-$HOME/Desktop/GameDev/Godot_v4.4.1-stable_linux.x86_64}
cd "$(dirname "$0")"
"$G" --headless --path . --import >/dev/null 2>&1 || { echo "IMPORT FAIL"; exit 1; }
"$G" --headless --path . -s res://addons/gut/gut_cmdln.gd -gdir=res://test -ginclude_subdirs -gexit 2>&1 | grep -vE '^\s*$'
exit "${PIPESTATUS[0]}"
