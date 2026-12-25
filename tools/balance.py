#!/usr/bin/env python3
"""Cherche les PV et attaques qui rapprochent chaque mob de 50 % de victoires. N'écrit aucun fichier.

Usage : balance.py <itérations> <combats par itération>
"""
import re, subprocess, sys, os, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
text = (root/'src/shared/Config/MobDefinitions.luau').read_text()
stats = {}
for m in re.finditer(r'\t(\w+) = \{\n\t\tName.*?Health = (\d+), Attack = (\d+)', text, re.S):
    stats[m[1]] = [float(m[2]), float(m[3])]
base = {k: list(v) for k, v in stats.items()}
iterations, count = int(sys.argv[1]), sys.argv[2]
seed = 1
for i in range(iterations):
    sets = ';'.join(f'Mob.{k}.Stats.Health={v[0]:.0f};Mob.{k}.Stats.Attack={v[1]:.1f}' for k, v in stats.items())
    out = subprocess.run([sys.executable, str(root/'tests/stats.py'), str(seed), count, 'random', '--court', '--set', sets], capture_output=True, text=True).stdout
    seed += int(count)
    line = next(l for l in out.splitlines() if l.startswith('victoires %'))
    rates = {a: float(b) for a, b in re.findall(r'(\w+) (\d+)', line.split(':', 1)[1])}
    print(i, line); print('  ', next(l for l in out.splitlines() if 'premier KO' in l), next(l for l in out.splitlines() if 'durée' in l))
    for k, r in rates.items():
        f = 1 + (50 - r) / 100 * 0.55 * (0.8 if i > 1 else 1)
        stats[k][0] *= f ** 0.5; stats[k][1] *= f ** 0.5
for k, v in stats.items():
    print(k, 'PV %.0f (%+.0f%%)' % (v[0], (v[0]/base[k][0]-1)*100), 'ATK %.1f (%+.0f%%)' % (v[1], (v[1]/base[k][1]-1)*100))
