# §62 metrica de show por variante: variedade, Continue, mistura por tipo, duracao, pausa por turno.
import json, sys, glob, os, statistics as st
from collections import defaultdict, Counter
T = {0: "Mov", 1: "Atk", 2: "Spc", 3: "Sup", 4: "Def"}
agg = defaultdict(lambda: {"n": 0, "cont": 0, "types": Counter(), "var": [], "ticks": [], "gap": [], "ok": 0, "runs": 0})
for d in sorted(glob.glob(os.path.join(sys.argv[1], "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    a = agg[cfg["variant"]]; a["runs"] += 1
    menus, used = {}, defaultdict(set)
    last_w = None; ev = []
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        e = json.loads(line); ev.append(e)
        if e["ev"] == "menu":
            menus[str(e["seat"])] = e["menu"]
        if e["ev"] == "match_end":
            a["ticks"].append(e["t"]); a["ok"] += 1
    ws = sorted(e["w"] for e in ev if e["ev"] == "decision" and e.get("w"))
    a["gap"] += [y - x for x, y in zip(ws, ws[1:]) if y - x < 5000]
    for e in ev:
        if e["ev"] != "decision":
            continue
        s = str(e["seat"]); a["n"] += 1
        if e["action"] == "Continue":
            a["cont"] += 1
        else:
            a["types"][T.get(menus.get(s, {}).get(e["action"]), "?")] += 1
        used[s].add(e["action"])
    for s, m in menus.items():
        a["var"].append(len(used[s] & set(m)) / max(len(m), 1))
for v, a in agg.items():
    n = max(a["n"], 1); nt = max(sum(a["types"].values()), 1)
    print("%-10s ok %d/%d | luta %ss | Continue %.0f%% | kit usado %.0f%% | tipos %s | intervalo entre decisoes med %s ms"
          % (v, a["ok"], a["runs"], round(st.median(a["ticks"]) / 60, 1) if a["ticks"] else None, 100 * a["cont"] / n,
             100 * st.mean(a["var"]) if a["var"] else 0,
             " ".join("%s %.0f%%" % (k, 100 * c / nt) for k, c in a["types"].most_common()),
             st.median(a["gap"]) if a["gap"] else None))
