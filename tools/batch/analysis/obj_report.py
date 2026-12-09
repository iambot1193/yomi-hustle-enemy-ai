import json, sys, glob, os, statistics as st
from collections import Counter, defaultdict

run = sys.argv[1]
chk = []
dec = defaultdict(list)
for d in sorted(glob.glob(os.path.join(run, "*", ""))):
    cfg = json.load(open(os.path.join(d, "batch.json"), encoding="utf-8"))
    var = cfg.get("variant")
    for line in open(os.path.join(d, "events.jsonl"), encoding="utf-8"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "copy_check":
            e["match"] = os.path.basename(os.path.dirname(d))
            chk.append(e)
        elif e.get("ev") == "decision" and e.get("sims"):
            dec[var].append(e)

if chk:
    det = [e for e in chk if e["v1"] == e["v2"]]
    print("copy_check: n", len(chk), "| vanilla==vanilla", len(det), "| entre os deterministicos, fast==vanilla",
          sum(e["fast"] == e["v1"] for e in det))
    bad = [e for e in det if e["fast"] != e["v1"]]
    by_obj = Counter()
    tot_obj = Counter()
    for e in det:
        for o in set(e["objs"]):
            tot_obj[o] += 1
            if e["fast"] != e["v1"]:
                by_obj[o] += 1
    print("por objeto (diferentes/total):", {o: "%d/%d" % (by_obj[o], tot_obj[o]) for o in tot_obj})
    for e in bad[:12]:
        print("  dif", e["match"], "t", e["t"], e["action"], "vs", e["opp"], "v", e["v1"], "fast", e["fast"], e["objs"])
    nd = [e for e in chk if e["v1"] != e["v2"]]
    for e in nd[:5]:
        print("  nao-det", e["match"], e["action"], e["v1"], e["v2"], e["objs"])

for var, d in dec.items():
    ms = sorted(e["ms"] for e in d)
    sims = sum(e["sims"] for e in d)
    c = [e["copy_us"] for e in d if e.get("copy_us")]
    print("==", var, "decisoes", len(d), "ms med", st.median(ms), "p90", ms[int(len(ms) * .9)], "max", ms[-1],
          "| ms/sim", round(sum(ms) / sims, 1),
          "| o_copy ms/sim", round(sum(q.get("o_copy", 0) for q in c) / sims / 1000, 2),
          "| copia total ms/sim", round(sum(q.get("total", 0) for q in c) / sims / 1000, 2),
          "| obj/sim", round(sum(q.get("n_obj", 0) for q in c) / sims, 2))
