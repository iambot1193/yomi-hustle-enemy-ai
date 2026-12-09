# §58 testes 1+2: painel ligado x no_turn_ui -- trava por turno, decisao, Continue, sims e resultado.
import json, sys, glob, os, statistics as st
from collections import defaultdict
run = sys.argv[1]
agg = defaultdict(lambda: defaultdict(list))
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    a = agg[cfg["variant"]]
    res = os.path.join(d, "result.jsonl")
    if os.path.exists(res):
        r = json.loads(open(res, encoding="utf-8").readline())
        a["match_s"].append(r.get("match_s", 0)); a["tick"].append(r["tick"])
    else:
        a["fail"].append(1)
    seen = set()
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        if '"decision"' not in line:
            continue
        e = json.loads(line)
        a["ms"].append(e["ms"]); a["cont"].append(e["action"] == "Continue"); a["sims"].append(e.get("sims") or 0)
        tp = e.get("tp")
        if tp and e["t"] not in seen:
            seen.add(e["t"]); a["trava"].append(tp["sub_first"] + tp["last_decide"])
med = lambda x: round(st.median(x), 1) if x else None
for v, a in agg.items():
    n = len(a["ms"])
    print("%-8s partidas %d falhas %d | trava/turno med %s ms | decisao med %s | Continue %.1f%% | sims med %s | s/tick %s"
          % (v, len(a["tick"]), len(a["fail"]), med(a["trava"]), med(a["ms"]), 100 * sum(a["cont"]) / max(n, 1),
             med(a["sims"]), round(sum(a["match_s"]) / max(sum(a["tick"]), 1), 3)))
