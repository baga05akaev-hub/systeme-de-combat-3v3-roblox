#!/usr/bin/env python3
"""Assemble les modules du projet en un seul fichier Luau exécutable hors de Roblox.

Usage : bundle.py <projet Rojo> <script d'entrée> <sortie>
Chaque module garde son arborescence (script.Parent, game:GetService...), ce qui permet
d'exécuter la simulation telle quelle avec l'interpréteur `luau`.
"""
import json
import pathlib
import re
import sys

project_path, entry_path, output_path = map(pathlib.Path, sys.argv[1:4])
root = project_path.parent
project = json.loads(project_path.read_text(encoding="utf8"))
modules: list[tuple[list[str], str]] = []


def add_module(path: list[str], file: pathlib.Path) -> None:
    source = file.read_text(encoding="utf8")
    modules.append((path, re.sub(r"^export type", "type", source, flags=re.M)))


def walk(path: list[str], folder: pathlib.Path) -> None:
    for item in sorted(folder.iterdir()):
        if item.is_dir():
            walk(path + [item.name], item)
        elif item.name in ("init.luau", "init.server.luau", "init.client.luau"):
            add_module(path, item)
        elif item.suffix == ".luau" and not re.search(r"\.(server|client)\.luau$", item.name):
            add_module(path + [item.stem], item)


def visit(path: list[str], node: dict) -> None:
    if "$path" in node and (root / node["$path"]).is_dir():
        walk(path, root / node["$path"])
    for name, child in node.items():
        if not name.startswith("$"):
            visit(path + [name], child)


visit([], project["tree"])

out = ["""--!nolint
local __root = {}
local __sources, __cache = {}, {}
local function __node(path)
	local node = __root
	for _, name in path do
		local child = rawget(node, name)
		if not child then
			child = { Name = name, Parent = node }
			node[name] = child
		end
		node = child
	end
	return node
end
local game = { GetService = function(_, name) return __root[name] end }
local function require(node)
	local cached = __cache[node]
	if cached ~= nil then return cached end
	local loader = __sources[node]
	if not loader then error("module introuvable : " .. tostring(node and node.Name), 2) end
	local result = loader(node)
	__cache[node] = result
	return result
end
local warn = function(...) print("[warn]", ...) end
"""]
for path, source in modules:
    names = ", ".join(json.dumps(name) for name in path)
    out.append(f"__sources[__node({{ {names} }})] = function(script)\n{source}\nend\n")
out.append(entry_path.read_text(encoding="utf8"))
output_path.write_text("\n".join(out), encoding="utf8")
