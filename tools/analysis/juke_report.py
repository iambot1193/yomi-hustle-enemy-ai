"""§65 juke: Mutant com todas as direcoes (juke_new) x so lado-pra-frente (juke_old).
uso: python juke_report.py <out_dir>
"""
import json, os, sys, glob, math
from collections import defaultdict, Counter

rows = defaultdict(list); dirs = defaultdict(Counter); juk = defaultdict(lambda: [0, 0])
for d in glob.glob(os.path.join(sys.argv[1], "*", "")):
    rp = os.path.join(d, "result.jsonl")
    if not os.path.exists(rp):
        continue
    r = [json.loads(l) for l in open(rp) if l.strip()][-1]
    var = json.load(open(os.path.join(d, "batch.json"))).get("variant", "")
    kind, s = var.rsplit("_p", 1)
    s = int(s)  # assento do Mutant testado (juke_new/old) ou do novo (mirror)
    rows[kind].append((r["winner"] == s, r["hp"]["p%d" % s], r["hp"]["p%d" % (3 - s)], r["p%d" % (3 - s)]))
    for l in open(os.path.join(d, "events.jsonl")):
        e = json.loads(l)
        if e.get("ev") == "decision" and e.get("seat") == s:
            juk[kind][0] += 1
            j = e.get("juke")
            if j:
                juk[kind][1] += 1
                dirs[kind]["%+d,%+d" % (j["x"], j["y"])] += 1
for k, v in sorted(rows.items()):
    n = len(v); w = sum(x[0] for x in v)
    opp = [x[2] for x in v]; m = sum(opp) / n
    sd = math.sqrt(sum((x - m) ** 2 for x in opp) / max(1, n - 1))
    print(f"{k:12} n={n} vence {w} | HP proprio med {sorted(x[1] for x in v)[n//2]} | HP oponente media {m:.0f} +-{1.96*sd/math.sqrt(n):.0f} | juke {juk[k][1]}/{juk[k][0]} decisoes")
    print("   direcoes:", dict(dirs[k].most_common(8)))
    by = defaultdict(list)
    for x in v:
        by[x[3]].append(x[2])
    print("   HP oponente por oponente:", {o: round(sum(h) / len(h)) for o, h in sorted(by.items())})
