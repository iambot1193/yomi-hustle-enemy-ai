"""Valor atrasado por golpe: o que o golpe rende DEPOIS do turno que a sim enxerga.
uso: python delayed_value.py <out_dir> [<out_dir> ...]   (so partidas v4 x v4)
Por decisao propria (fora Continue): saldo = meu HP - HP dele.
  imed = saldo na proxima decisao propria - saldo agora   (o que a sim de 1 turno tenta prever)
  depois = saldo 4 decisoes adiante - saldo na proxima     (fora do horizonte)
  prev = dano previsto - tomado previsto (campo pred)
Residuo = depois(golpe) - depois medio do personagem. Residuo alto com prev baixo = horizonte subvaloriza.
"""
import json, os, sys, glob
from collections import defaultdict

K = 4
agg = defaultdict(lambda: [0, 0.0, 0.0, 0.0])   # (char, action) -> n, imed, depois, prev
base = defaultdict(lambda: [0, 0.0, 0.0])        # char -> n, imed, depois
games = 0
for d in sys.argv[1:]:
    sp = os.path.join(d, "summary.json")
    if not os.path.exists(sp):
        continue
    for r in json.load(open(sp, encoding="utf-8")).get("runs", []):
        if r.get("outcome") != "ok" or not r.get("result"):
            continue
        md = os.path.join(d, r["match_id"])
        try:
            o = json.load(open(os.path.join(md, "batch.json"), encoding="utf-8"))["opts"]
        except (OSError, ValueError, KeyError):
            continue
        if o.get("seat1", {}).get("engine") != "v4" or o.get("seat2", {}).get("engine") != "v4":
            continue
        games += 1
        seq = {1: [], 2: []}
        for l in open(os.path.join(md, "events.jsonl"), encoding="utf-8"):
            try:
                e = json.loads(l)
            except ValueError:
                continue
            if e.get("ev") == "decision" and e.get("hp"):
                seq[e["seat"]].append(e)
        for s in (1, 2):
            ch = r["result"]["p%d" % s]
            q = sorted(seq[s], key=lambda e: e["t"])
            for i in range(len(q) - K):
                e = q[i]
                if e["action"] == "Continue":
                    continue
                sal = lambda x: x["hp"][0] - x["hp"][1]
                imed = sal(q[i + 1]) - sal(e)
                depois = sal(q[i + K]) - sal(q[i + 1])
                p = e.get("pred") or [0, 0, 0]
                a = agg[(ch, e["action"])]
                a[0] += 1; a[1] += imed; a[2] += depois; a[3] += p[1] - p[2]
                b = base[ch]
                b[0] += 1; b[1] += imed; b[2] += depois

print(f"partidas v4 x v4: {games}, horizonte depois = {K - 1} decisoes")
for ch in sorted(base):
    n, im, dp = base[ch]
    bd = dp / n
    print(f"\n== {ch}: {n} decisoes, imed medio {im/n:+.1f}, depois medio {bd:+.1f}")
    rows = [(a, v) for (c, a), v in agg.items() if c == ch and v[0] >= 40]
    rows.sort(key=lambda x: -(x[1][2] / x[1][0] - bd))
    print(f"   {'golpe':24} {'n':>5} {'prev':>6} {'imed':>6} {'depois':>7} {'residuo':>8}")
    show = rows if len(rows) <= 10 else rows[:6] + rows[-4:]
    for j, (a, (n2, im2, dp2, pv)) in enumerate(show):
        if len(rows) > 10 and j == 6:
            print("   ...")
        print(f"   {a:24} {n2:5} {pv/n2:+6.1f} {im2/n2:+6.1f} {dp2/n2:+7.1f} {dp2/n2 - bd:+8.1f}")
