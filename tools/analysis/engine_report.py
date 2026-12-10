import json, sys, glob, os, statistics as st

run = sys.argv[1]
by = {"v4": [], "crua": []}
wins = {"v4": 0, "crua": 0}
games = 0
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    eng = {s: cfg["opts"]["seat%d" % s]["engine"] for s in (1, 2)}
    res = os.path.join(d, "result.jsonl")
    if os.path.exists(res):
        r = json.loads(open(res, encoding="utf-8").readline())
        games += 1
        w = eng.get(r["winner"], "empate")
        wins[w] = wins.get(w, 0) + 1
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "decision" and e.get("sims"):
            by[eng[e["seat"]]].append(e)

print("partidas com resultado", games, "vitorias", wins)
for k, d in by.items():
    if not d:
        continue
    ms = sorted(e["ms"] for e in d)
    p = lambda q: ms[min(len(ms) - 1, int(len(ms) * q))]
    print("==", k, "decisoes", len(d), "ms med", st.median(ms), "p90", p(.9), "p99", p(.99), "max", ms[-1],
          ">1500", sum(m > 1500 for m in ms), ">3000", sum(m > 3000 for m in ms))
    print("   sims med", st.median(e["sims"] for e in d), "ticks/sim med",
          round(st.median(e["ticks"] / e["sims"] for e in d if e.get("ticks")), 1))
    c = [e["copy_us"] for e in d if e.get("copy_us")]
    sims = sum(e["sims"] for e in d if e.get("copy_us"))
    keys = ("total", "objs", "o_clean", "o_new", "o_copy", "fighters")
    print("   copia ms/sim", {x: round(sum(q.get(x, 0) for q in c) / sims / 1000, 2) for x in keys},
          "obj/sim", round(sum(q.get("n_obj", 0) for q in c) / sims, 2), "fx/sim", round(sum(q.get("n_fx", 0) for q in c) / sims, 2))
