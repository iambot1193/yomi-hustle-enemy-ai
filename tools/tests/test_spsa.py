"""Varredura de pesos (spsa.py --screen): nenhum peso anda junto com outro, e o --fit acha o efeito plantado."""
import contextlib, io, json, os, random, re, sys, tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "batch"))
import spsa

q = spsa.screen(80, 1)
W = [m["seat%d" % m["holder"]]["w"] for m in q]
hi = [{k: 1 if w[k] == spsa.RANGE[k][1] else -1 for k in w} for w in W]
ks = list(spsa.RANGE)
assert len(q) == 320 and all("w" not in m["seat%d" % (3 - m["holder"])] for m in q)
for a in range(len(ks)):
    assert sum(h[ks[a]] for h in hi) == 0, ks[a]
    for b in range(a):
        assert sum(h[ks[a]] * h[ks[b]] for h in hi) == 0, (ks[a], ks[b])

random.seed(1)
with tempfile.TemporaryDirectory() as d:
    for i, (m, h) in enumerate(zip(q, hi)):
        dif = int(300 * h["PUNISH_BONUS"] + random.gauss(0, 500))  # alto - baixo = 600 por partida, 1200 por par
        p = os.path.join(d, str(i))
        os.makedirs(p)
        json.dump({"p1": m["p1"], "opts": m}, open(p + "/batch.json", "w"))
        json.dump({"hp": {"p%d" % m["holder"]: max(dif, 0), "p%d" % (3 - m["holder"]): max(-dif, 0)}}, open(p + "/result.jsonl", "w"))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        spsa.fit([d])
z = {l.split()[0]: (float(l.split()[2]), float(l.split()[4])) for l in out.getvalue().split("\n")[2:] if l}
assert abs(z["PUNISH_BONUS"][0] - 1200) < 350 and z["PUNISH_BONUS"][1] > 6, z["PUNISH_BONUS"]
assert sum(abs(v[1]) > 3 for k, v in z.items() if k != "PUNISH_BONUS") == 0, z
print("test_spsa: OK")
