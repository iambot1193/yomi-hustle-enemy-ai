import json, sys, glob, os, statistics as st
from collections import defaultdict

run = sys.argv[1]
res = defaultdict(lambda: {"n": 0, "win": 0, "hp": [], "fail": 0})
ms_by = defaultdict(list)
cp = defaultdict(float)
sims = 0
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    o = cfg["opts"]
    cap = {s: o["seat%d" % s].get("max_ms", 1500) for s in (1, 2)}
    low = 1 if cap[1] < cap[2] else 2
    var = cfg.get("variant")
    rp = os.path.join(d, "result.jsonl")
    if os.path.exists(rp):
        r = json.loads(open(rp, encoding="utf-8").readline())
        R = res[var]
        R["n"] += 1
        R["win"] += r["winner"] == low
        R["hp"].append(r["hp"]["p%d" % low] - r["hp"]["p%d" % (3 - low)])
    else:
        res[var]["fail"] += 1
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "decision" and e.get("sims"):
            ms_by[cap[e["seat"]]].append(e["ms"])
            if e.get("copy_us"):
                sims += e["sims"]
                for k in ("total", "o_copy", "o_init", "o_new"):
                    cp[k] += e["copy_us"].get(k, 0)

for var, R in sorted(res.items()):
    hp = R["hp"]
    print(var, "partidas", R["n"], "falhas", R["fail"], "| vitorias do prazo menor", R["win"],
          "| HP(menor-1500) media", round(st.mean(hp)) if hp else None, "mediana", st.median(hp) if hp else None)
for cap, ms in sorted(ms_by.items()):
    ms.sort()
    print("prazo", cap, "decisoes", len(ms), "med", st.median(ms), "p90", ms[int(len(ms) * .9)], "max", ms[-1])
if sims:
    print("copia ms/sim", {k: round(v / sims / 1000, 2) for k, v in cp.items()})
