"""§65: dano previsto (media dos sims da acao escolhida) x dano real ate a proxima decisao do mesmo assento.
uso: python pred_real.py <out_dir> [char]
"""
import json, os, sys, glob
from collections import defaultdict

out = sys.argv[1]; only = sys.argv[2] if len(sys.argv) > 2 else None
tot = defaultdict(lambda: [0, 0, 0, 0, 0])  # n, pred_d, real_d, pred_t, real_t
act = defaultdict(lambda: [0, 0, 0, 0, 0])
for d in glob.glob(os.path.join(out, "*", "")):
    rp = os.path.join(d, "result.jsonl")
    if not os.path.exists(rp):
        continue
    res = [json.loads(l) for l in open(rp) if l.strip()][-1]
    ev = [json.loads(l) for l in open(os.path.join(d, "events.jsonl"))]
    for s in (1, 2):
        ch = res["p%d" % s]
        dec = [e for e in ev if e.get("ev") == "decision" and e.get("seat") == s and "hp" in e]
        end = [res["hp"]["p%d" % s], res["hp"]["p%d" % (3 - s)]]
        for i, e in enumerate(dec):
            nxt = dec[i + 1]["hp"] if i + 1 < len(dec) else end
            rd = e["hp"][1] - nxt[1]; rt = e["hp"][0] - nxt[0]
            p = e.get("pred") or [0, 0, 0]
            for row in (tot[ch], act[(ch, e["action"])]):
                row[0] += 1; row[1] += p[1]; row[2] += rd; row[3] += p[2]; row[4] += rt
print("char: n | previsto dado/real dado | previsto tomado/real tomado (media por decisao)")
for ch, (n, pd, rd, pt, rt) in sorted(tot.items()):
    print(f"{ch:7} {n:5} | {pd/n:6.1f} / {rd/n:6.1f} | {pt/n:6.1f} / {rt/n:6.1f}")
print("\ngolpes (n>=8):")
for (ch, a), (n, pd, rd, pt, rt) in sorted(act.items(), key=lambda x: -x[1][0]):
    if n >= 8 and (only is None or ch == only):
        print(f"{ch:7} {a:24} {n:4} | dado {pd/n:6.1f} / {rd/n:6.1f} | tomado {pt/n:6.1f} / {rt/n:6.1f}")
