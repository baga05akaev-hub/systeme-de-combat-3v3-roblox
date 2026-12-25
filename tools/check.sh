#!/bin/bash
# Analyse statique stricte avec l'API Roblox (rojo + luau-lsp).
# Usage : tools/check.sh [new] <dossiers…>     "new" utilise le nouveau solveur de types.
# ROBLOX_DEFS : chemin de globalTypes.d.luau (fourni par luau-lsp).
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
rojo sourcemap default.project.json --include-non-scripts -o build/sourcemap.json >/dev/null || exit 1
flags=()
if [ "$1" = "new" ]; then shift; flags=(--flag:LuauSolverV2=true); fi
result=$(luau-lsp analyze --defs="${ROBLOX_DEFS:-build/globalTypes.d.luau}" --sourcemap=build/sourcemap.json \
	--no-strict-dm-types "${flags[@]}" "${@:-src}" 2>&1 |
	grep -v '^\[INFO\]\|^\[WARN\]' | sed -E "s#$PWD/##; s# \[game[^]]*\]##" | awk 'NF && !seen[$0]++')
if [ -n "$result" ]; then echo "$result"; exit 1; fi
echo "Aucune erreur."
