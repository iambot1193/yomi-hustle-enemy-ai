"""SPSA (fishtest-style) dos pesos de avaliacao da v4, em espelho (§91, ESTADO_ATUAL.md).

Cada rodada: R pares; cada par sorteia Delta (+-1 por peso), joga theta+cDelta x theta-cDelta
no mesmo personagem e semente, lados trocados (2 partidas). y = saldo de HP do lado theta+
somado nas 2 partidas / HP_SCALE (cortado em +-2). Gradiente g_i = y / (2 c Delta_i).
Pesos em escala log: valor = padrao * exp(x). DAMAGE_WEIGHT_DEALT fica fixo (ancora de escala).

  python tools/batch/spsa.py --rounds 22 --pairs 6 --jobs 6
Estado em tools/batch/out/spsa_state.json (retoma de onde parou se existir).
"""
import argparse, json, math, os, random, re, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, "out", "spsa_state.json")  # --state troca
CHARS = ["Cowboy", "Ninja", "Robot", "Wizard", "Mutant"]
# nome: (padrao, minimo, maximo, inteiro)
PARAMS = {
    "DAMAGE_WEIGHT_TAKEN": (2.0, 0.3, 12, False),
    "FRAME_ADVANTAGE_MODIFIER_V3": (4, 1, 20, True),
    "APPROACH_NUDGE": (3.0, 0.3, 20, False),
    "PUNISH_BONUS": (14.0, 1, 60, False),
    "COMBO_PROXIMITY_WEIGHT": (9.0, 1, 40, False),
    "ESCAPE_WEIGHT": (15.0, 1, 60, False),
    "BURST_RANGE_RISK_WEIGHT": (10.0, 1, 40, False),
    # METER_BAR_COST e BURST_COST sairam (§95): so valem com RES_COST > 0, que e 0 -- nas 2
    # rodadas do §91 eram ruido puro (BURST_COST foi de 40 a 78,8 sem efeito nenhum)
    "V4_OPP_MENU_SHARE": (0.4, 0.1, 0.9, False),
    "EXT_W": (1.0, 0.25, 4, False),
}
HP_SCALE = 1000.0


def values(x, d=None, c=0.0):
    out = {}
    for k, (dv, lo, hi, it) in PARAMS.items():
        v = min(hi, max(lo, dv * math.exp(x[k] + (c * d[k] if d else 0.0))))
        out[k] = int(round(v)) if it else round(v, 4)
    return out


def seat(w):
    return {"engine": "v4", "difficulty": 2, "w": w}


def run_queue(matches, jobs, tag):
    for m in matches:
        m.update({"vclock": True, "log_sv": False, "no_turn_ui": True})
    qp = os.path.join(HERE, "queues", "spsa_%s.json" % tag)
    json.dump({"matches": matches}, open(qp, "w", encoding="utf-8"), indent=1)
    p = subprocess.run([sys.executable, os.path.join(HERE, "run_batch.py"), qp, "--jobs", str(jobs),
                        "--procdump", "never"], capture_output=True, text=True, encoding="utf-8", errors="replace")
    m = re.findall(r"BATCH DONE (.+?) \{", p.stdout)
    if not m:
        print(p.stdout[-2000:], p.stderr[-2000:]); sys.exit("run_batch falhou")
    return json.load(open(os.path.join(m[-1], "summary.json"), encoding="utf-8")), m[-1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rounds", type=int, default=22)
    ap.add_argument("--pairs", type=int, default=6)
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--a", type=float, default=0.15)
    ap.add_argument("--c", type=float, default=0.25)
    ap.add_argument("--base-seed", type=int, default=20000)
    ap.add_argument("--opp", default="", help="crua = theta+ e theta- jogam cada um contra a crua (4 partidas por Delta)")
    ap.add_argument("--state", default=STATE)
    ap.add_argument("--init-from", default="", help="estado de outro SPSA: comeca do x final dele")
    a = ap.parse_args()
    STATE_P = a.state
    x0 = json.load(open(a.init_from, encoding="utf-8"))["x"] if a.init_from else {k: 0.0 for k in PARAMS}
    st = json.load(open(STATE_P, encoding="utf-8")) if os.path.exists(STATE_P) else \
        {"x": dict(x0), "round": 0, "log": [], "opp": a.opp}
    rng = random.Random(12345 + st["round"])
    while st["round"] < a.rounds:
        k = st["round"]
        ak = a.a / (k + 1 + 5) ** 0.602 * (6) ** 0.602  # a no 1o passo = a.a
        matches, deltas = [], {}
        for j in range(a.pairs):
            d = {p: rng.choice((-1, 1)) for p in PARAMS}
            sd = a.base_seed + k * 100 + j
            ch = CHARS[(k * a.pairs + j) % len(CHARS)]
            pid = "r%d-%d" % (k, j); deltas[pid] = d
            wp, wm = values(st["x"], d, a.c), values(st["x"], d, -a.c)
            if a.opp:  # holder = lado theta; sinal: "+" ou "-" no pair
                for sg, w in (("+", wp), ("-", wm)):
                    for h in (1, 2):
                        o = {"engine": a.opp, "difficulty": 2}
                        matches.append({"p1": ch, "p2": ch, "seed": sd, "pair": pid + sg, "holder": h,
                                        "variant": "holder_p%d" % h, "seat1": seat(w) if h == 1 else o,
                                        "seat2": o if h == 1 else seat(w)})
                continue
            for h in (1, 2):
                matches.append({"p1": ch, "p2": ch, "seed": sd, "pair": pid, "holder": h, "variant": "holder_p%d" % h,
                                "seat1": seat(wp if h == 1 else wm), "seat2": seat(wm if h == 1 else wp)})
        t0 = time.time()
        summ, rd = run_queue(matches, a.jobs, "%sr%d" % (a.opp, k))
        hp = {}
        for r in summ["runs"]:
            if r["outcome"] != "ok":
                continue
            h = r["holder"]; res = r["result"]
            hp.setdefault(r["pair"], []).append(res["hp"]["p%d" % h] - res["hp"]["p%d" % (3 - h)])
        g = {p: 0.0 for p in PARAMS}; ys = []
        if a.opp:  # y = (HP theta+ x crua) - (HP theta- x crua), 2 partidas cada
            hp = {pid: hp.get(pid + "+", []) + [-z for z in hp.get(pid + "-", [])]
                  for pid in deltas if len(hp.get(pid + "+", [])) == 2 and len(hp.get(pid + "-", [])) == 2}
        for pid, v in hp.items():
            if len(v) != (4 if a.opp else 2):
                continue
            y = max(-2.0, min(2.0, sum(v) / HP_SCALE)); ys.append(y)
            for p in PARAMS:
                g[p] += y / (2 * a.c * deltas[pid][p])
        n = len(ys)
        if n:
            for p in PARAMS:
                st["x"][p] = max(-1.6, min(1.6, st["x"][p] + ak * g[p] / n))
        st["log"].append({"round": k, "dir": rd, "pairs_ok": n, "y": [round(y, 3) for y in ys], "ak": round(ak, 4),
                          "x": {p: round(v, 4) for p, v in st["x"].items()}, "w": values(st["x"]),
                          "min": round((time.time() - t0) / 60, 1)})
        st["round"] = k + 1
        json.dump(st, open(STATE_P, "w", encoding="utf-8"), indent=1)
        print("ROUND", k, "pairs", n, "y", [round(y, 2) for y in ys], "w", json.dumps(values(st["x"])), flush=True)
    print("SPSA DONE", json.dumps(values(st["x"])))


if __name__ == "__main__":
    main()
