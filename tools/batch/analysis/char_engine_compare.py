"""Mesmo personagem, motores diferentes (partidas com o mesmo motor nos 2 assentos, sem opcao 'w').
uso: python char_engine_compare.py <Personagem> <out_dir> [<out_dir> ...]
Vitorias/HP por motor e por oponente; distribuicao de golpes nos turnos livres (fora combo); maiores diferencas.
"""
import json, math, os, sys
from collections import defaultdict, Counter

char, dirs = sys.argv[1], sys.argv[2:]
dfn = lambda a: any(k in a for k in ("Parry", "Block", "Roll", "Dodge"))
res_by = defaultdict(list)          # eng -> [(opp, win, hpdiff)]
acts = defaultdict(Counter)         # eng -> golpe -> n
for d in dirs:
    for r in json.load(open(os.path.join(d, "summary.json")))["runs"]:
        if r["outcome"] != "ok":
            continue
        cfg = json.load(open(os.path.join(d, r["match_id"], "batch.json"), encoding="utf-8"))["opts"]
        e1, e2 = cfg["seat1"], cfg["seat2"]
        if e1["engine"] != e2["engine"] or e1.get("w") or e2.get("w"):
            continue
        res = r["result"]
        seats = [s for s in (1, 2) if res["p%d" % s] == char]
        if len(seats) != 1:
            continue
        s, o, eng = seats[0], 3 - seats[0], e1["engine"]
        res_by[eng].append((res["p%d" % o], res["winner"] == s, res["hp"]["p%d" % s] - res["hp"]["p%d" % o]))
        for l in open(os.path.join(d, r["match_id"], "events.jsonl"), encoding="utf-8"):
            try:
                e = json.loads(l)
            except ValueError:
                continue
            if e.get("ev") == "decision" and e["seat"] == s and not e.get("combo"):
                acts[eng][e["action"]] += 1

for eng, rows in sorted(res_by.items()):
    n = len(rows); w = sum(r[1] for r in rows); hp = sum(r[2] for r in rows) / n
    per = defaultdict(lambda: [0, 0])
    for opp, win, _ in rows:
        per[opp][0] += win; per[opp][1] += 1
    a = acts[eng]; t = sum(a.values())
    print(f"== {eng}: {w}/{n} = {w/n:.0%}, HP medio {hp:+.0f}, por oponente {dict((k, f'{x}/{y}') for k, (x, y) in sorted(per.items()))}")
    print(f"   decisoes livres {t}, defesa {sum(v for k, v in a.items() if dfn(k))/max(1,t):.0%}, Continue {a['Continue']/max(1,t):.0%}")
    a2 = Counter({k: v for k, v in a.items() if k != "Continue"}); t2 = max(1, sum(a2.values()))
    print(f"   sem Continue ({t2}): defesa {sum(v for k, v in a2.items() if dfn(k))/t2:.0%}; top:", ", ".join(f"{k} {v/t2:.0%}" for k, v in a2.most_common(12)))
engs = sorted(acts)
if len(engs) >= 2:
    x, y = engs[0], engs[1]
    for e in engs:
        acts[e].pop("Continue", None)
    tx, ty = sum(acts[x].values()), sum(acts[y].values())
    diff = sorted(set(acts[x]) | set(acts[y]), key=lambda k: -abs(acts[x][k] / tx - acts[y][k] / ty))
    print(f"maiores diferencas ({x} - {y}):", ", ".join(f"{k} {acts[x][k]/tx - acts[y][k]/ty:+.1%}" for k in diff[:15]))
