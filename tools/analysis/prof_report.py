import json, sys, glob, os, statistics as st

run = sys.argv[1]
dec = []
for f in glob.glob(os.path.join(run, "*", "events.jsonl")):
    for line in open(f, encoding="utf-8"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "decision" and e.get("copy_us") is not None and e.get("sims"):
            e["match"] = os.path.basename(os.path.dirname(f))
            dec.append(e)

def med(xs):
    return round(st.median(xs), 1) if xs else None

def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(len(xs) * p))] if xs else None

for seat, name in ((1, "P1 v4"), (2, "P2 v3")):
    d = [e for e in dec if e["seat"] == seat]
    if not d:
        continue
    print("==", name, "decisoes", len(d))
    ms = [e["ms"] for e in d]
    print("ms med/p90/max", med(ms), pct(ms, .9), max(ms), "| >1500:", sum(m > 1500 for m in ms))
    print("sims med", med([e["sims"] for e in d]), "| ticks/sim med", med([e["ticks"] / e["sims"] for e in d if e.get("ticks")]))
    tot_ms = sum(ms); copy_ms = sum(e["copy_us"].get("total", 0) for e in d) / 1000
    print("copia %% do total", round(100 * copy_ms / tot_ms, 1))
    keys = sorted({k for e in d for k in e["copy_us"]})
    per_sim = {k: sum(e["copy_us"].get(k, 0) for e in d) / sum(e["sims"] for e in d) / 1000 for k in keys}
    print("copia ms/sim:", {k: round(v, 2) for k, v in sorted(per_sim.items(), key=lambda kv: -kv[1])})
    sim_ms = (tot_ms - copy_ms) / sum(e["ticks"] for e in d if e.get("ticks"))
    print("tick ghost ms (sim+avaliacao, sem copia)", round(sim_ms, 3))
    # fases: opp, esc, me (v4), resto
    for ph in ("opp", "esc", "me"):
        xs = [e["phase"][ph] for e in d if ph in e.get("phase", {})]
        if xs:
            print("fase ate", ph, "ms med", med([x[0] for x in xs]), "sims med", med([x[1] for x in xs]))
    opp_share = [e["phase"]["opp"][1] / e["sims"] for e in d if "opp" in e.get("phase", {})]
    print("fracao sims na previsao do oponente med", med(opp_share))
    # caminhos acima do prazo: qual fase estourou
    slow = sorted([e for e in d if e["ms"] > 1500], key=lambda e: -e["ms"])[:8]
    for e in slow:
        ph = e.get("phase", {})
        marks = [(k, ph[k][0]) for k in ("opp", "esc", "me") if k in ph]
        print("  lenta", e["match"], "t", e["t"], e["action"], e["ms"], "ms sims", e["sims"], "ticks", e.get("ticks"), marks)
