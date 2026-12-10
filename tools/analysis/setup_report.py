"""§64 A/B bonus de armar: placar nova x sem regra + uso dos golpes de setup/agarrao.
uso: python setup_report.py <out_dir>
variant setup_p1 = assento 1 com a regra; setup_p2 = assento 2.
"""
import json, os, sys, glob, re
from collections import Counter, defaultdict

WATCH = re.compile(r"Grab|Throw|Brandish|Shoot|StickyBomb|Lasso|ConfusingTouch|Missile|TimeSplitter|JukeCharge")

out = sys.argv[1]
wins = Counter(); hp = defaultdict(list); n = 0
avail = {True: Counter(), False: Counter()}
chose = {True: Counter(), False: Counter()}
ms = {True: [], False: []}
per_char = defaultdict(lambda: [0, 0])
for d in sorted(glob.glob(os.path.join(out, "*", ""))):
    ev_p = os.path.join(d, "events.jsonl"); res_p = os.path.join(d, "result.jsonl")
    if not os.path.exists(res_p):
        continue
    res = [json.loads(l) for l in open(res_p) if l.strip()][-1]
    evs = [json.loads(l) for l in open(ev_p) if l.strip()]
    var = next((e.get("variant") for e in evs if e.get("variant")), None)
    if var is None:
        cfg = os.path.join(d, "batch.json")
        var = json.load(open(cfg)).get("variant") if os.path.exists(cfg) else None
    new_seat = 1 if var == "setup_p1" else 2
    n += 1
    w = res["winner"]
    side = "new" if w == new_seat else ("old" if w else "draw")
    wins[side] += 1
    hpn = res["hp"]["p%d" % new_seat]; hpo = res["hp"]["p%d" % (3 - new_seat)]
    hp["diff"].append(hpn - hpo)
    char_new = res["p%d" % new_seat]
    per_char[char_new][0] += 1
    per_char[char_new][1] += (w == new_seat)
    for e in evs:
        if e.get("ev") != "decision":
            continue
        is_new = e.get("seat") == new_seat
        for a in e.get("avail") or []:
            if WATCH.search(a):
                avail[is_new][a] += 1
        a = e.get("action", "")
        if WATCH.search(a):
            chose[is_new][a] += 1
        if "ms" in e:
            ms[is_new].append(e["ms"])

med = lambda x: sorted(x)[len(x) // 2] if x else None
print(f"partidas {n} | nova {wins['new']} x {wins['old']} sem regra (empate {wins['draw']}) | HP nova-sem media {sum(hp['diff'])/max(1,n):.0f}")
print("por personagem com a regra (vitorias/partidas):", {k: f"{v[1]}/{v[0]}" for k, v in sorted(per_char.items())})
print(f"decisao mediana ms: nova {med(ms[True])} sem {med(ms[False])}")
keys = sorted(set(chose[True]) | set(chose[False]) | {k for k in avail[True] if avail[True][k] > 20})
print(f"{'golpe':22} {'nova esc/disp':>14} {'sem esc/disp':>14}")
for k in keys:
    print(f"{k:22} {chose[True][k]:>6}/{avail[True][k]:<7} {chose[False][k]:>6}/{avail[False][k]:<7}")
