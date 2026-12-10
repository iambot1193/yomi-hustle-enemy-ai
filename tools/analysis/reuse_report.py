# §58 teste 3 velocidade: base x obj_reuse -- copia por simulacao (ms) e decisao.
import json, sys, glob, os, statistics as st
from collections import defaultdict
run = sys.argv[1]
agg = defaultdict(lambda: {"cp": defaultdict(int), "sims": 0, "ms": [], "res": 0})
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    v = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))["variant"]
    a = agg[v]
    a["res"] += os.path.exists(os.path.join(d, "result.jsonl"))
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        if '"decision"' not in line:
            continue
        e = json.loads(line)
        if not e.get("sims") or not e.get("copy_us"):
            continue
        a["sims"] += e["sims"]; a["ms"].append(e["ms"])
        for k, x in e["copy_us"].items():
            a["cp"][k] += x
for v, a in agg.items():
    s = max(a["sims"], 1)
    print("%-6s partidas ok %d | decisao med %s | sims %d | ms/sim:" % (v, a["res"], st.median(a["ms"]) if a["ms"] else None, a["sims"]),
          {k: round(a["cp"][k] / s / 1000, 2) for k in ("total", "objs", "o_new", "o_copy", "o_init", "o_clean")},
          "obj/sim", round(a["cp"]["n_obj"] / s, 2), "reuse/sim", round(a["cp"]["n_reuse"] / s, 2))
