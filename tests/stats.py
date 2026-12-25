#!/usr/bin/env python3
"""Lance des centaines de combats en parallèle et résume équilibre, rythme et chorégraphie.
Usage : stats.py [première graine] [nombre] [random|mirror|3v2|2v1|1v3...] [--court]
        [--set "Config.Battle.TimeLimit=80;Mob.Kaien.Stats.Attack=100"]"""
import collections
import os
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
short = "--court" in sys.argv
overrides = ""
if "--set" in sys.argv:
    index = sys.argv.index("--set")
    overrides = sys.argv[index + 1]
    del sys.argv[index:index + 2]
argv = [a for a in sys.argv[1:] if not a.startswith("--")]
first = int(argv[0]) if argv else 1
amount = int(argv[1]) if len(argv) > 1 else 400
mode = argv[2] if len(argv) > 2 else "random"
work = pathlib.Path(os.environ.get("COMBAT_TMP", root / "build"))
work.mkdir(exist_ok=True)
entry, bundle = work / f"stats.{os.getpid()}.entry.luau", work / f"stats.{os.getpid()}.bundle.luau"
entry.write_text("local __harness = (function(...)\n" + (root / "tests/harness.luau").read_text() + "\nend)()\n"
                 + (root / "tests/stats.luau").read_text())
subprocess.run([sys.executable, root / "tools/bundle.py", root / "default.project.json", entry, bundle], check=True)
workers = min(4, os.cpu_count() or 1)
share = amount // workers
procs = [subprocess.Popen(["luau", "-O2", "-g1", "--codegen", str(bundle), "-a", str(first + i * share), str(share), mode, overrides],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for i in range(workers)]
S, L, V, other = collections.defaultdict(lambda: collections.defaultdict(float)), collections.defaultdict(list), [], []
for p in procs:
    out, _ = p.communicate()
    for line in out.splitlines():
        parts = line.split("\t")
        if parts[0] == "S":
            S[parts[1]][parts[2]] += float(parts[3])
        elif parts[0] == "L":
            L[parts[1]].append(float(parts[2]))
        elif parts[0] == "V":
            V.append(parts[1])
        elif line.strip():
            other.append(line)
D = S["divers"]
n = D["combats"] or 1


def quantiles(values):
    v = sorted(values)
    q = lambda p: v[min(len(v) - 1, int(p * len(v)))]
    return f"min {v[0]:.2f}  p10 {q(.1):.2f}  med {q(.5):.2f}  p90 {q(.9):.2f}  max {v[-1]:.2f}"


def show(title, table, divisor=1.0, fmt="{:.2f}"):
    items = sorted(table.items(), key=lambda kv: -kv[1])
    print(f"{title} : " + " · ".join(f"{k} " + fmt.format(v / divisor) for k, v in items))


print(f"{int(n)} combats ({mode}), {D['secondes'] / max(1, D['pas']) * 1e6:.1f} µs/pas")
show("camp vainqueur", S["camp"], 1, "{:.0f}")
show("fins", S["fin"], 1, "{:.0f}")
for name, values in L.items():
    print(f"  {name:13s}", quantiles(values))
show("victoires %", {k: S["victoires"][k] / v * 100 for k, v in S["parties"].items()}, 1, "{:.0f}")
show("survivants du vainqueur %", S["survivants"], n / 100, "{:.0f}")
if D["premier KO"]:
    print(f"victoire après le premier KO : {D['premier KO puis victoire'] / D['premier KO'] * 100:.0f} % · "
          f"changements d'avantage/combat : {D['LeadChanges'] / n:.2f}")
if not short:
    show("configurations %", S["Configs"], sum(S["Configs"].values()) / 100, "{:.0f}")
    show("états %", S["States"], D["Samples"] / 100, "{:.1f}")
    show("évènements/combat", S["Counts"], n, "{:.1f}")
    show("synergies/combat", S["Synergies"], n)
    show("moments/combat", S["Moments"], n)
    show("capacités/combat/mob", S["Slots"], n * 6 / 9, "{:.1f}")
    print(f"immobile {D['Idle'] / D['Samples'] * 100:.1f}% · en mouvement {D['Moving'] / D['Samples'] * 100:.0f}% · "
          f"en l'air {D['Airborne'] / D['Samples'] * 100:.1f}% · vitesse {D['Speed'] / D['Samples']:.1f} · "
          f"distance au centre {D['Center'] / D['Samples']:.1f} · écart {D['Spread'] / max(1, D['SpreadSamples']):.1f} · "
          f"chevauchement/combat {D['Overlap'] / n:.2f} · entassement {D['Clump'] / max(1, D['SpreadSamples']) * 100:.1f}% · "
          f"rotations rapides/combat {D['FastTurn'] / n:.2f}")
    keys = ["Damage", "Taken", "Healing", "Absorbed", "Guarded", "Kills", "Assists", "Actions", "Dodges", "PerfectDodges",
            "Parries", "Intercepts", "Interrupts", "Saves", "Ultimates", "UltimatesInterrupted", "Synergies", "Clashes",
            "TargetSwitches", "Unstuck"]
    for mob in sorted(S["parties"]):
        table = S["fiche:" + mob]
        print(f"{mob:10s}", " · ".join(f"{k} {table[k] / S['parties'][mob]:.1f}" for k in keys if table.get(k)))
entry.unlink()
bundle.unlink()
print(f"INVARIANTS : {len(V)} violation(s)")
for text in V[:10]:
    print("  ", text)
for text in other[:20]:
    print("!!", text)
sys.exit(1 if V or other else 0)
