# Escada de dificuldade (§58): por variante, vitorias do assento de dificuldade maior e HP (maior - menor).
import json, sys, glob, os, statistics as st
from collections import defaultdict
run = sys.argv[1]
rows = defaultdict(list)
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    res = os.path.join(d, "result.jsonl")
    if not os.path.exists(res):
        rows[cfg["variant"]].append(None)
        continue
    r = json.loads(open(res, encoding="utf-8").readline())
    dif = {s: cfg["opts"]["seat%d" % s].get("difficulty", 2) for s in (1, 2)}
    hi = 1 if dif[1] > dif[2] else 2
    lo = 3 - hi
    rows[cfg["variant"]].append((r["winner"] == hi, r["hp"]["p%d" % hi] - r["hp"]["p%d" % lo]))
for v, xs in rows.items():
    ok = [x for x in xs if x]
    if not ok:
        print(v, "sem resultado"); continue
    print("%-16s partidas %d falhas %d | maior ganhou %d | HP(maior-menor) media %d mediana %d"
          % (v, len(ok), len(xs) - len(ok), sum(w for w, _ in ok), st.mean(h for _, h in ok), st.median(h for _, h in ok)))
