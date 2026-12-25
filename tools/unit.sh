#!/bin/bash
# Exécute tests/<nom>.luau avec le banc d'essai, hors de Roblox (interpréteur luau).
# Usage : tools/unit.sh protocol | definitions
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
{ echo "local __harness = (function(...)"; cat tests/harness.luau; echo "end)()"; cat "tests/$1.luau"; } > "build/$1.entry.luau"
python3 tools/bundle.py default.project.json "build/$1.entry.luau" "build/$1.bundle.luau" &&
	luau -O2 -g1 --codegen "build/$1.bundle.luau" "${@:2}"
