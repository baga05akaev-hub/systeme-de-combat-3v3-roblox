#!/usr/bin/env python3
"""Réduit l'API publique de Roblox (API-Dump.json) aux informations utiles aux tests hors Studio.

Usage : api_subset.py <API-Dump.json> <sortie.json>
"""
import json
import sys

dump = json.load(open(sys.argv[1], encoding="utf8"))
classes = {}
for entry in dump["Classes"]:
    tags = [t for t in entry.get("Tags", []) if isinstance(t, str)]
    info = {"S": entry["Superclass"], "P": {}, "M": {}, "E": []}
    if "NotCreatable" in tags:
        info["N"] = True
    if "Service" in tags:
        info["V"] = True
    if "Deprecated" in tags:
        info["D"] = True
    for member in entry["Members"]:
        mtags = [t for t in member.get("Tags", []) if isinstance(t, str)]
        security = member.get("Security", "None")
        read = security["Read"] if isinstance(security, dict) else security
        write = security["Write"] if isinstance(security, dict) else security
        if read not in ("None",) and member["MemberType"] == "Property":
            continue
        if member["MemberType"] != "Property" and security != "None":
            continue
        name = member["Name"]
        if member["MemberType"] == "Property":
            value = member["ValueType"]
            flags = ""
            if "ReadOnly" in mtags or write != "None":
                flags += "r"
            if "NotScriptable" in mtags:
                flags += "h"
            if "Deprecated" in mtags:
                flags += "d"
            kind = {"Enum": "E:", "Class": "C:"}.get(value["Category"], "") + value["Name"]
            info["P"][name] = [kind, flags]
        elif member["MemberType"] == "Function":
            info["M"][name] = "d" if "Deprecated" in mtags else ""
        elif member["MemberType"] == "Event":
            info["E"].append(name)
    classes[entry["Name"]] = info
json.dump(classes, open(sys.argv[2], "w", encoding="utf8"), separators=(",", ":"), ensure_ascii=False)
