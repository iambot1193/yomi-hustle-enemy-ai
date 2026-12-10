"""A/B lado trocado. Soma varios lotes.
uso: python ab_report.py <out_dir> [<out_dir> ...]
Assento com a opcao = "holder" do run (filas do make_queue.py ab) ou variant setup_p1/setup_p2 (filas antigas).
Fila com "pair" (mesma semente, a opcao num lado e no outro): sai pair score e HP por par, +- 1 erro
padrao. E a medida principal (§80). Referencia: out/20261206-094914 = 0.555 +- 0.028 e HP +242 +- 69.
Tambem: % defesa (Parry/Block/Roll/Dodge) e % Continue nos turnos livres, com x sem opcao, por personagem.
"""
import json, math, os, sys
from collections import defaultdict, Counter

rows = []
dfn = lambda a: any(k in a for k in ("Parry", "Block", "Roll", "Dodge"))
beh = defaultdict(Counter)
pairs = defaultdict(list)
for d in sys.argv[1:]:
    s = json.load(open(os.path.join(d, "summary.json"), encoding="utf-8"))
    for r in s["runs"]:
        if r["outcome"] != "ok":
            continue
        res = r["result"]; cs = r.get("holder") or (1 if r["variant"] == "setup_p1" else 2); o = 3 - cs
        if r.get("pair"):  # empate = meio ponto, como no SPRT do run_batch.py
            pairs[d, r["pair"]].append((res["p%d" % cs], float(res["winner"] == cs) if res["winner"] in (1, 2) else 0.5,
                                        res["hp"]["p%d" % cs] - res["hp"]["p%d" % o]))
        rows.append((res["p%d" % cs], res["winner"] == cs, res["hp"]["p%d" % cs] - res["hp"]["p%d" % o]))
        ev = os.path.join(d, r["match_id"], "events.jsonl")
        if os.path.exists(ev):
            for l in open(ev, encoding="utf-8"):
                e = json.loads(l)
                if e.get("ev") != "decision" or e.get("combo"):
                    continue
                k = (res["p%d" % e["seat"]], "com" if e["seat"] == cs else "sem")
                beh[k]["n"] += 1; beh[k]["def"] += dfn(e["action"]); beh[k]["cont"] += e["action"] == "Continue"
n = len(rows); w = sum(r[1] for r in rows); p = w / n; se = math.sqrt(p * (1 - p) / n)
hp = [r[2] for r in rows]; m = sum(hp) / n; sd = (sum((x - m) ** 2 for x in hp) / max(1, n - 1)) ** .5
print(f"com opcao: {w}/{n} = {p:.0%} [{p-1.96*se:.0%}-{p+1.96*se:.0%}], HP {m:+.0f} +-{1.96*sd/n**.5:.0f}")
per = defaultdict(lambda: [0, 0])
for c, win, _ in rows:
    per[c][0] += win; per[c][1] += 1
print("por personagem com opcao:", {c: f"{a}/{b}" for c, (a, b) in sorted(per.items())})
full = [v for v in pairs.values() if len(v) == 2]
if len(full) > 1:
    def mse(xs):
        m = sum(xs) / len(xs); sd = (sum((x - m) ** 2 for x in xs) / max(1, len(xs) - 1)) ** .5
        return m, sd / len(xs) ** .5
    ps, pse = mse([(a[1] + b[1]) / 2 for a, b in full]); ph, phse = mse([a[2] + b[2] for a, b in full])
    print(f"pares {len(full)}: pair score {ps:.3f} +-{pse:.3f} (z {(ps - .5) / (pse or 1):.2f}), HP/par {ph:+.0f} +-{phse:.0f} (z {ph / (phse or 1):.2f})")
    for c in sorted({a[0] for a, _ in full}):
        v = [(a, b) for a, b in full if a[0] == c]
        print(f"  {c:7} pares {len(v):2} score {sum(a[1] + b[1] for a, b in v) / 2 / len(v):.2f} HP/par {sum(a[2] + b[2] for a, b in v) / len(v):+.0f}")
print("defesa% / Continue% (com x sem):")
for c in sorted({k[0] for k in beh}):
    out = []
    for v in ("com", "sem"):
        b = beh[(c, v)]
        out.append(f"{v} {b['def']/max(1,b['n']):.0%}/{b['cont']/max(1,b['n']):.0%}")
    print(f"  {c:7} " + "  ".join(out))
