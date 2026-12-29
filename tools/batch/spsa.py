"""SPSA (fishtest-style) dos pesos de avaliacao da v4, em espelho (§91, ESTADO_ATUAL.md).

Cada rodada: R pares; cada par sorteia Delta (+-1 por peso), joga theta+cDelta x theta-cDelta
no mesmo personagem e semente, lados trocados (2 partidas). y = saldo de HP do lado theta+
somado nas 2 partidas / HP_SCALE (cortado em +-2). Gradiente g_i = y / (2 c Delta_i).
Pesos em escala log: valor = padrao * exp(x). DAMAGE_WEIGHT_DEALT fica fixo (ancora de escala).

  python tools/batch/spsa.py --rounds 22 --pairs 6 --jobs 6
Estado em tools/batch/out/spsa_state.json (retoma de onde parou se existir).

Varredura (§99), melhor que o SPSA quando o ruido e maior que o passo: cada peso so em 2 valores (RANGE), todos
mexidos juntos, contra a crua. Toda partida informa sobre todos os pesos; --fit diz o efeito de cada um com o erro.
  python tools/batch/spsa.py --screen 80 > fila.json      (80 combinacoes e o oposto de cada uma = 320 partidas)
  python tools/batch/run_batch.py fila.json --jobs 7 --procdump never
  python tools/batch/spsa.py --fit <pasta do lote> [outra ...]   (le tambem lote parcial)
"""
import argparse, glob, json, math, os, random, re, subprocess, sys, time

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
# --screen, (baixo, alto): do chute a mao (ate o 129) ao do SPSA (131), com folga dos 2 lados
RANGE = {
    "DAMAGE_WEIGHT_TAKEN": (2.0, 6.0),
    "FRAME_ADVANTAGE_MODIFIER_V3": (3, 8),
    "APPROACH_NUDGE": (1.3, 5.2),
    "PUNISH_BONUS": (10.0, 28.0),
    "COMBO_PROXIMITY_WEIGHT": (9.0, 36.0),
    "ESCAPE_WEIGHT": (9.0, 30.0),
    "BURST_RANGE_RISK_WEIGHT": (6.0, 20.0),
    "V4_OPP_MENU_SHARE": (0.25, 0.55),
    "EXT_W": (0.3, 1.2),
    "PUNISH_RISK_WEIGHT": (0.5, 2.0),
    "APPROACH_RISK_WEIGHT": (0.5, 2.0),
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


def opponent(engine):
    return {"engine": engine, "difficulty": 2}


def versus(ch, sd, pid, w, opp):
    """2 partidas, lados trocados, de w contra opp. holder = lado de w."""
    return [{"p1": ch, "p2": ch, "seed": sd, "pair": pid, "holder": h, "variant": "holder_p%d" % h,
             "seat1": seat(w) if h == 1 else opponent(opp), "seat2": opponent(opp) if h == 1 else seat(w),
             # crua_fresh: sem ela a crua no P1 joga com o menu do turno anterior e a v4 no P2 ganha de graca (§99)
             "vclock": True, "crua_fresh": True, "log_sv": False, "no_turn_ui": True} for h in (1, 2)]


def screen(n, base_seed):
    """Matriz de Hadamard: em 16 combinacoes por personagem (n = 80) nenhum peso anda junto com outro (ate 15 pesos)."""
    out = []
    for j in range(n):
        d = {p: bin(j // len(CHARS) & f).count("1") % 2 for f, p in enumerate(RANGE, 1)}
        for sg in (0, 1):
            w = {p: RANGE[p][d[p] ^ sg] for p in RANGE}
            out += versus(CHARS[j % len(CHARS)], base_seed + j, "s%d%s" % (j, "+-"[sg]), w, "crua")
    return out


def fit(dirs):
    import numpy as np
    X, hp, win, ch = [], [], [], []
    for p in sorted(q for d in dirs for q in glob.glob(os.path.join(d, "*", "result.jsonl"))):
        b = json.load(open(os.path.join(os.path.dirname(p), "batch.json"), encoding="utf-8"))
        r = json.loads(open(p, encoding="utf-8").readline())["hp"]
        h = 1 if "w" in b["opts"]["seat1"] else 2
        w = b["opts"]["seat%d" % h]["w"]
        dif = r["p%d" % h] - r["p%d" % (3 - h)]
        X.append([1 if w[k] == RANGE[k][1] else -1 for k in RANGE] + [int(b["p1"] == c) for c in CHARS])
        hp.append(2 * dif)
        win.append((dif > 0) + 0.5 * (dif == 0))
    X = np.array(X, float)
    inv = np.linalg.pinv(X.T @ X)
    print("%d partidas; v4 vence %.3f; HP/par %+.0f" % (len(hp), np.mean(win), np.mean(hp)))
    print("%-28s %13s %8s %8s %6s %8s %6s" % ("peso", "baixo..alto", "HP/par", "+-", "z", "vitoria", "z"))
    res = []
    for y in (np.array(hp, float), np.array(win, float)):
        beta = inv @ X.T @ y
        s2 = ((y - X @ beta) ** 2).sum() / (len(y) - len(beta))
        res.append((2 * beta, 2 * np.sqrt(s2 * np.diag(inv))))
    for i, k in enumerate(RANGE):
        (e, se), (v, sv) = [(r[0][i], r[1][i]) for r in res]
        print("%-28s %13s %+8.0f %8.0f %+6.1f %+8.3f %+6.1f" % (k, "%g..%g" % RANGE[k], e, se, e / se, v, v / sv))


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
    ap.add_argument("--screen", type=int, default=0, help="escreve na saida a fila da varredura com N sorteios")
    ap.add_argument("--fit", nargs="+", help="pastas do lote da varredura: efeito de cada peso")
    a = ap.parse_args()
    if a.screen:
        return print(json.dumps({"matches": screen(a.screen, a.base_seed)}, indent=1))
    if a.fit:
        return fit(a.fit)
    STATE_P = a.state
    x0 = json.load(open(a.init_from, encoding="utf-8"))["x"] if a.init_from else {}
    x0 = {k: x0.get(k, 0.0) for k in PARAMS}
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
                matches += versus(ch, sd, pid + "+", wp, a.opp) + versus(ch, sd, pid + "-", wm, a.opp)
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
