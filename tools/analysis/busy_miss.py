# Turnos em que o oponente estava ocupado (Continue forcado) e a sim errou o dano tomado.
# Uso: python tools/analysis/busy_miss.py -N   (ultimas N partidas do observer/)
import sys, glob, os
sys.path.insert(0, "tools/analysis")
import observe as ob
fs = sorted(glob.glob("observer/*.jsonl"), key=os.path.getmtime)[int(sys.argv[1]):]
tot = miss = hpl = 0
for f in fs:
    ev = ob.load(f); ts = ob.turns(ev)
    for i, tr in enumerate(ts):
        acts = {e["p"]: e for e in tr["events"] if e["ev"] == "act" and e["a"] != "Undo"}
        out = ob.turn_outcome(ev, ts, i)
        for pid, a in acts.items():
            ai = a.get("ai") or {}; sim = ai.get("sim"); o = acts.get(3 - pid)
            oo = tr["open"]["p%d" % (3 - pid)]
            if not sim or not o or o["a"] != "Continue" or not oo["busy"] or oo["hurt"]:
                continue
            tot += 1
            real = -out["dhp"][pid]
            if real - sim["dmg_taken"] > 30:
                miss += 1; hpl += real - sim["dmg_taken"]
                print(os.path.basename(f)[11:19], "t%d %s %s vs %s(f%d) sim -%d real -%d" % (tr["t"], ai["engine"], a["a"], oo["st"], oo["sf"], sim["dmg_taken"], real))
print("oponente ocupado em golpe: %d turnos, sim subestimou dano tomado em %d (%d hp)" % (tot, miss, hpl))
