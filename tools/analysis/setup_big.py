"""§64b: regra de armar muda algo? A/B (setup_p1/p2) + controles A/A (aa_off_*, aa_on_*).
uso: python setup_big.py <out_dir> [<out_dir> ...]
A/B: forca (vitoria/HP) com IC 95%. A/A: ruido de assento + metricas de espetaculo (on x off).
"""
import json, os, sys, glob, re, math
from collections import Counter, defaultdict

SETUP = re.compile(r"Brandish|Shoot|StickyBomb|Lasso|Grab|Throw|Missile|ConfusingTouch")
rows = []
for out in sys.argv[1:]:
    for d in glob.glob(os.path.join(out, "*", "")):
        rp = os.path.join(d, "result.jsonl")
        if not os.path.exists(rp):
            continue
        res = [json.loads(l) for l in open(rp) if l.strip()][-1]
        var = json.load(open(os.path.join(d, "batch.json"))).get("variant", "")
        acts = {1: [], 2: []}
        for l in open(os.path.join(d, "events.jsonl")):
            e = json.loads(l)
            if e.get("ev") == "decision":
                acts[e.get("seat")].append(e.get("action", ""))
        rows.append(dict(var=var, res=res, acts=acts, ticks=res.get("ticks") or res.get("tick") or 0))

def ci(k, n):
    p = k / n
    h = 1.96 * math.sqrt(p * (1 - p) / n)
    return f"{100*p:.0f}% [{100*(p-h):.0f}-{100*(p+h):.0f}] (n={n})"

def show(acts):
    a = [x for x in acts if x]
    c = Counter(a)
    ent = -sum(v / len(a) * math.log2(v / len(a)) for v in c.values()) if a else 0
    return len(c), ent, c["Continue"] / max(1, len(a)), sum(v for k, v in c.items() if SETUP.search(k)) / max(1, len(a))

# A/B
ab = [r for r in rows if r["var"] in ("setup_p1", "setup_p2")]
k = 0; hp = []; pc = defaultdict(lambda: [0, 0, 0])
for r in ab:
    s = 1 if r["var"] == "setup_p1" else 2
    w = r["res"]["winner"]; k += w == s
    d = r["res"]["hp"]["p%d" % s] - r["res"]["hp"]["p%d" % (3 - s)]; hp.append(d)
    c = pc[r["res"]["p%d" % s]]; c[0] += 1; c[1] += w == s; c[2] += d
if ab:
    m = sum(hp) / len(hp); sd = math.sqrt(sum((x - m) ** 2 for x in hp) / max(1, len(hp) - 1))
    print(f"A/B com regra vence: {ci(k, len(ab))} | HP com-sem {m:.0f} +-{1.96*sd/math.sqrt(len(hp)):.0f}")
    for ch, (n, w, d) in sorted(pc.items()):
        print(f"  {ch:8} {w}/{n} ({100*w/n:.0f}%) HP {d/n:+.0f}")

# A/A: ruido (assento "novo" = p1 se _p1) + espetaculo
for tag in ("aa_off", "aa_on"):
    aa = [r for r in rows if r["var"].startswith(tag)]
    if not aa:
        continue
    kk = sum(r["res"]["winner"] == (1 if r["var"].endswith("p1") else 2) for r in aa)
    m = [show(r["acts"][1]) for r in aa] + [show(r["acts"][2]) for r in aa]
    avg = lambda i: sum(x[i] for x in m) / len(m)
    t = sorted(r["ticks"] for r in aa)
    print(f"{tag}: assento-rotulo vence {ci(kk, len(aa))} | ticks med {t[len(t)//2]} | golpes distintos/jogador {avg(0):.1f} | entropia {avg(1):.2f} | Continue {100*avg(2):.0f}% | setup {100*avg(3):.1f}%")
