"""§79: V calculado pela IA (evento decision "v", build 87+) x V do Python nas features do sv.
uso: python value_check.py <ValueModel.gd> <out_dir> [<out_dir> ...]
Diferenca rara = arredondamento do JSON do jogo cruzando um limiar; frequente = feature errada.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from value_fit import EXPORT, FULL_NAMES, fighter_feats, gd_predict, load_gd  # noqa: E402

c = load_gd(sys.argv[1])
idx = [FULL_NAMES.index(n) for n in EXPORT]
n = bad = 0
worst = (0.0, None)
for d in sys.argv[2:]:
    for r in json.load(open(os.path.join(d, "summary.json"), encoding="utf-8"))["runs"]:
        if r.get("outcome") != "ok":
            continue
        for line in open(os.path.join(d, r["match_id"], "events.jsonl"), encoding="utf-8"):
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if e.get("ev") != "decision" or e.get("v") is None or not e.get("sv"):
                continue
            me, op = e["sv"]["me"], e["sv"]["op"]
            fm, fo = fighter_feats(me), fighter_feats(op)
            full = fm + fo + [fm[0] - fo[0], abs(float(me["x"]) - float(op["x"])), float(me["y"]) - float(op["y"]), 0.0]
            vp = gd_predict(c, [full[i] for i in idx])
            diff = abs(vp - e["v"])
            n += 1
            bad += diff > 1e-6
            if diff > worst[0]:
                worst = (diff, {"match": r["match_id"], "t": e["t"], "seat": e["seat"], "jogo": e["v"], "py": vp})
print("decisoes com v: %d; |jogo - python| > 1e-6 em %d (%.2f%%); pior %s" % (n, bad, 100.0 * bad / max(1, n), worst))
