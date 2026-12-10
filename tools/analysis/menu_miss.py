"""§70c: erro previsto x real separado por "golpe real do oponente estava no cardapio previsto (v4.opp)?".
Precisa de lote com seat opt log_v4 (campo v4 no decision).
uso: python menu_miss.py <out_dir>
classes: dentro = oponente decidiu no mesmo tick e escolheu golpe do cardapio
         fora   = oponente decidiu no mesmo tick, golpe fora do cardapio
         preso  = oponente nao decidiu nesse tick (ocupado/combo)
"""
import json, os, sys, glob
from collections import defaultdict

out = sys.argv[1]
cls = defaultdict(lambda: [0, 0, 0, 0, 0])  # n, pred_d, real_d, pred_t, real_t
cell = [0, 0, 0, 0, 0]  # dentro, previsto da celula real (build 82+, campo v4.cell)
by_char = defaultdict(lambda: defaultdict(int))
for d in glob.glob(os.path.join(out, "*", "")):
    rp = os.path.join(d, "result.jsonl")
    if not os.path.exists(rp):
        continue
    res = [json.loads(l) for l in open(rp) if l.strip()][-1]
    ev = [json.loads(l) for l in open(os.path.join(d, "events.jsonl"))]
    dec = {s: [e for e in ev if e.get("ev") == "decision" and e.get("seat") == s and "hp" in e] for s in (1, 2)}
    at = {s: {e["t"]: e["action"] for e in dec[s]} for s in (1, 2)}
    for s in (1, 2):
        ch = res["p%d" % s]
        end = [res["hp"]["p%d" % s], res["hp"]["p%d" % (3 - s)]]
        for i, e in enumerate(dec[s]):
            v4 = e.get("v4")
            if not v4 or e.get("combo"):
                continue
            real = at[3 - s].get(e["t"])
            c = "preso" if real is None else ("dentro" if real in v4["opp"] else "fora")
            by_char[ch][c] += 1
            nxt = dec[s][i + 1]["hp"] if i + 1 < len(dec[s]) else end
            p = e.get("pred") or [0, 0, 0]
            row = cls[c]
            rd = e["hp"][1] - nxt[1]; rt = e["hp"][0] - nxt[0]
            row[0] += 1; row[1] += p[1]; row[2] += rd; row[3] += p[2]; row[4] += rt
            cv = (v4.get("cell") or {}).get(real)
            if cv:
                cell[0] += 1; cell[1] += cv[0]; cell[2] += rd; cell[3] += cv[1]; cell[4] += rt
print("classe: n | dado prev/real (razao) | tomado prev/real (media por decisao)")
for c, (n, pd, rd, pt, rt) in sorted(cls.items()):
    print(f"{c:6} {n:5} | {pd/n:6.1f} / {rd/n:6.1f} ({rd/max(pd,1e-9):.2f}) | {pt/n:6.1f} / {rt/n:6.1f}")
if cell[0]:
    n, pd, rd, pt, rt = cell
    print(f"celula {n:5} | {pd/n:6.1f} / {rd/n:6.1f} ({rd/max(pd,1e-9):.2f}) | {pt/n:6.1f} / {rt/n:6.1f}  <- dentro, previsto da coluna real")
print("\npor personagem (dentro/fora/preso):")
for ch, m in sorted(by_char.items()):
    print(f"{ch:10} {m['dentro']:4} {m['fora']:4} {m['preso']:4}")
