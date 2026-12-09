"""Le um jsonl do observador (mods/EnemyAI/Observer.gd) e imprime a partida
turno a turno + as metricas do docs/OBSERVADOR_PLANO.md §2.

    python tools\\analysis\\observe.py                      # ultimo arquivo de observer/
    python tools\\analysis\\observe.py <arquivo.jsonl>
    python tools\\analysis\\observe.py <arquivo> --resumo   # so as metricas
    python tools\\analysis\\observe.py <arquivo> --turno 37  # so um turno
"""
import json
import statistics
import sys
from pathlib import Path

OUT_DIR = Path(r"D:\dev\yomi hustle\observer")


def load(path):
    return [json.loads(l) for l in Path(path).read_text(encoding="utf-8").splitlines() if l.strip()]


def turns(events):
    """Agrupa em turnos: cada tick de abertura distinto abre um turno; tudo
    ate o proximo tick de abertura pertence a ele. Duas linhas "turn" no
    mesmo tick (P1 e P2 acionaveis em chamadas separadas) viram um turno so."""
    out = []
    for ev in events:
        if ev["ev"] == "turn":
            if out and out[-1]["t"] == ev["t"]:
                out[-1]["open"] = ev  # ultima versao do snapshot do tick
                continue
            out.append({"t": ev["t"], "open": ev, "events": []})
        elif out:
            out[-1]["events"].append(ev)
    return out


def ready_after(events, pid, tick):
    for ev in events:
        if ev["ev"] == "ready" and ev["p"] == pid and ev["t"] > tick:
            return ev["t"]
    return None


def turn_outcome(events, ts, i):
    """Delta hp e vantagem real do turno i. Fim da janela = abertura do
    proximo turno (ou match_end)."""
    tr = ts[i]
    start = {1: tr["open"]["p1"]["hp"], 2: tr["open"]["p2"]["hp"]}
    if i + 1 < len(ts):
        nxt = ts[i + 1]["open"]
        end = {1: nxt["p1"]["hp"], 2: nxt["p2"]["hp"]}
    else:
        me = next((e for e in events if e["ev"] == "match_end"), None)
        end = {1: int(me["hp"]["1"]), 2: int(me["hp"]["2"])} if me else start
    ready = {pid: ready_after(events, pid, tr["t"]) for pid in (1, 2)}
    return {"dhp": {pid: end[pid] - start[pid] for pid in (1, 2)}, "ready": ready}


# Janela da sim da IA (AIController.eval_move_v3): FRAMES_TO_SIMULATE=35 em
# difficulty>=2, 60% disso (21) abaixo; estende ate 70 so enquanto o proprio
# lado nao ficou pronto. Oponente que nao ficou pronto dentro da janela entra
# como "pronto no fim dela" -- a vantagem prevista e TRUNCADA por desenho
# (combo longo vira ~+15, nao +72). O real comparado passa pelo mesmo corte.
SIM_MAX = 70


def sim_horizon(difficulty):
    return 35 if (difficulty or 0) >= 2 else 21


def capped_adv(t0, r_self, r_opp, horizon):
    if r_self is None or r_opp is None:
        return None
    s, o = r_self - t0, r_opp - t0
    end = min(max(horizon, s), SIM_MAX)
    return min(o, end) - min(s, SIM_MAX)


def matrix_kind(m):
    """Por que a mista saiu como saiu. m[i][j] = nossa nota, nossa jogada i
    contra a dele j.
    - dominante: uma linha >= todas as outras em toda coluna (equilibrio puro
      legitimo -- a jogada dele nao muda nossa melhor resposta);
    - colunas iguais: toda linha constante (a sim nao distingue as jogadas
      dele -- ou o prazo da matriz estourou e repetiu a coluna 0);
    - conflito: o resto, onde mistura faz sentido."""
    if all(max(r) - min(r) < 1.0 for r in m):
        return "colunas iguais"
    for r in m:
        if all(r[j] >= o[j] for o in m for j in range(len(r))):
            return "dominante"
    return "conflito"


def metrics(events):
    ts = turns(events)
    start = next((e for e in events if e["ev"] == "match_start"), {})
    seats = start.get("seats") or {}
    pred_total = pred_hit = 0
    sim_rows = []
    by_engine = {}
    for i, tr in enumerate(ts):
        acts = {e["p"]: e for e in tr["events"] if e["ev"] == "act" and e["a"] != "Undo"}
        out = turn_outcome(events, ts, i)
        for pid, act in acts.items():
            ai = act.get("ai")
            if not ai:
                continue
            opp = 2 if pid == 1 else 1
            eng = by_engine.setdefault(ai.get("engine"), {"n": 0, "ms": [], "over": 0, "paths": {}})
            eng["n"] += 1
            eng["ms"].append(ai.get("ms", 0))
            eng["over"] += 1 if ai.get("over_budget") else 0
            if ai.get("v4_path"):
                eng["paths"][ai["v4_path"]] = eng["paths"].get(ai["v4_path"], 0) + 1
            if ai.get("matrix"):
                kind = matrix_kind(ai["matrix"])
                pure = max(p for _, p in ai["mix"]) >= 0.99
                eng.setdefault("matrix", {})
                key = "%s/%s" % (kind, "pura" if pure else "mista")
                eng["matrix"][key] = eng["matrix"].get(key, 0) + 1
            # 1. palpite: o que a IA achou que o oponente faria x o que ele fez
            if "opp_pred" in ai and opp in acts:
                pred_total += 1
                pred_hit += ai["opp_pred"] == acts[opp]["a"]
            # 2. simulacao: desfecho previsto x medido
            sim = ai.get("sim")
            if sim:
                r_self, r_opp = out["ready"][pid], out["ready"][opp]
                hz = sim_horizon((seats.get(str(pid)) or {}).get("difficulty"))
                sim_rows.append({
                    "fa_cap": (sim["frame_adv"], capped_adv(tr["t"], r_self, r_opp, hz)),
                    "dealt": (sim["dmg_dealt"], -out["dhp"][opp]),
                    "taken": (sim["dmg_taken"], -out["dhp"][pid]),
                    "fa": (sim["frame_adv"], (r_opp - r_self) if r_self is not None and r_opp is not None else None),
                    "pred_ok": opp in acts and ai.get("opp_pred") == acts[opp]["a"],
                })
    me = next((e for e in events if e["ev"] == "match_end"), None)
    return {"turns": ts, "pred": (pred_hit, pred_total), "sim": sim_rows, "engines": by_engine, "end": me}


def fmt_snap(s):
    return "%s f%s hp%s m%s b%s c%s%s%s" % (
        s["st"], s["sf"], s["hp"], s["meter"], s["bursts"], s["combo"],
        " HURT" if s["hurt"] else "", " busy" if s["busy"] else "")


def fmt_ai(ai):
    parts = [ai.get("engine", "?"), "%sms" % ai.get("ms")]
    if ai.get("v4_path"):
        parts.append(ai["v4_path"])
    if ai.get("over_budget"):
        parts.append("ESTOUROU")
    if "opp_pred" in ai:
        parts.append("palpite=%s" % ai["opp_pred"])
    if ai.get("escape_di"):
        parts.append("DI-fuga")
    sim = ai.get("sim")
    if sim:
        parts.append("sim +%s/-%s fa%+d" % (sim["dmg_dealt"], sim["dmg_taken"], sim["frame_adv"]))
    if ai.get("mix"):
        parts.append("mix=" + ",".join("%s:%.2f" % (a, p) for a, p in ai["mix"]))
    if ai.get("matrix"):
        parts.append("matriz[%s] eu=%s ele=%s %s" % (matrix_kind(ai["matrix"]), ai.get("my_moves"),
                                                    ai.get("opp_moves"), ai["matrix"]))
    return " ".join(parts)


def print_turn(events, ts, i):
    tr = ts[i]
    o = tr["open"]
    dist = abs(int(float(o["p1"]["x"])) - int(float(o["p2"]["x"])))
    print("T%-3d t=%-5d who=%s dist=%d" % (i + 1, tr["t"], o["who"], dist))
    print("   P1 " + fmt_snap(o["p1"]))
    print("   P2 " + fmt_snap(o["p2"]))
    for ob in o.get("objs") or []:
        print("   obj %s (P%s) %s" % (ob["n"], ob["owner"], ob["st"]))
    for e in tr["events"]:
        if e["ev"] == "act":
            line = "   > P%d %s %s" % (e["p"], e["a"], json.dumps(e["d"]) if e["d"] else "")
            if e.get("ai"):
                line += "  [" + fmt_ai(e["ai"]) + "]"
            print(line)
        elif e["ev"] in ("parry", "block"):
            print("   ! %s por P%s t=%s" % (e["ev"], e["by"], e["t"]))
        elif e["ev"] in ("clash", "undo"):
            print("   ! %s t=%s" % (e["ev"], e["t"]))
    out = turn_outcome(events, ts, i)
    r = out["ready"]
    fa = (r[2] - r[1]) if r[1] is not None and r[2] is not None else None
    print("   = dhp P1 %+d P2 %+d | pronto P1 t=%s P2 t=%s | vantagem P1 %s" % (
        out["dhp"][1], out["dhp"][2], r[1], r[2], "%+d" % fa if fa is not None else "?"))


def print_summary(m):
    me = m["end"]
    if me:
        ok = me["acts"] == me["frames"]
        print("fim: venceu P%s | hp %s | acts %s frames %s %s | %s turnos | custo observador %.1f ms (%.2f ms/turno)" % (
            me["winner"], me["hp"], me["acts"], me["frames"], "OK" if ok else "DIVERGE",
            me["turns"], me["obs_cost_us"] / 1000, me["obs_cost_us"] / 1000 / max(me["turns"], 1)))
        print("replay: %s" % me.get("replay"))
    for eng, e in m["engines"].items():
        ms = sorted(e["ms"])
        print("motor %s: %d decisoes | ms mediana %s p90 %s max %s | estourou %d | caminhos %s" % (
            eng, e["n"], statistics.median(ms), ms[int(len(ms) * 0.9)] if ms else "-", ms[-1] if ms else "-",
            e["over"], e["paths"] or "-"))
        if e.get("matrix"):
            print("  matriz (tipo/resultado): %s" % e["matrix"])
    hit, tot = m["pred"]
    print("palpite do oponente: %d/%d acertos (%.0f%%)" % (hit, tot, 100.0 * hit / tot if tot else 0))
    rows = m["sim"]
    if rows:
        for key, label in (("dealt", "dano dado"), ("taken", "dano tomado"), ("fa", "vantagem crua"),
                           ("fa_cap", "vantagem *")):
            pairs = [r[key] for r in rows if r[key][1] is not None]
            exact = sum(1 for p, a in pairs if p == a)
            err = statistics.mean(abs(p - a) for p, a in pairs) if pairs else 0
            print("sim %-11s: %d/%d exatos, erro medio %.1f" % (label, exact, len(pairs), err))
        good = [r for r in rows if r["pred_ok"]]
        print("  * cortada na janela da sim (21/35 frames) -- e o que a IA de fato compara")
        print("  so turnos com palpite certo (%d): dano dado exato %d, vantagem* exata %d, |erro|<=2 %d" % (
            len(good), sum(1 for r in good if r["dealt"][0] == r["dealt"][1]),
            sum(1 for r in good if r["fa_cap"][1] is not None and r["fa_cap"][0] == r["fa_cap"][1]),
            sum(1 for r in good if r["fa_cap"][1] is not None and abs(r["fa_cap"][0] - r["fa_cap"][1]) <= 2)))


def main(argv):
    skip = argv.index("--turno") + 1 if "--turno" in argv else -1
    args = [a for i, a in enumerate(argv) if not a.startswith("--") and i != skip]
    path = Path(args[0]) if args else max(OUT_DIR.glob("*.jsonl"), key=lambda p: p.stat().st_mtime)
    events = load(path)
    m = metrics(events)
    print("arquivo:", path)
    start = next((e for e in events if e["ev"] == "match_start"), {})
    print("build %s | chars %s | assentos %s" % (start.get("build"), start.get("chars"), start.get("seats")))
    ts = m["turns"]
    if "--turno" in argv:
        n = int(argv[argv.index("--turno") + 1])
        print_turn(events, ts, n - 1)
        return
    if "--resumo" not in argv:
        for i in range(len(ts)):
            print_turn(events, ts, i)
    print("-" * 70)
    print_summary(m)


if __name__ == "__main__":
    main(sys.argv[1:])
