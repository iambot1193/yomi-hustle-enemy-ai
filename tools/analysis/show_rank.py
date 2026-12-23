"""Ordena as partidas de um lote pela mais bonita de assistir (nota de espetaculo).

    python tools/analysis/show_rank.py tools/batch/out/<rodada> [...]

Nota = soma de 6 partes de 0 a 1 (cada uma sai na linha): combo mais longo, golpes diferentes,
supers, trocas de lideranca, final apertado e ritmo (dano por segundo). So vale partida que
terminou; nocaute conta como final completo.
Mostra tambem o .replay que o jogo gravou, pra abrir no menu Replays ou no media/record.py.
"""
import glob
import json
import os
import sys

REPLAYS = os.path.join(os.environ.get("APPDATA", ""), "YourOnlyMoveIsHUSTLE", "replay")


def rate(dec, menus, hp_end, ticks):
    """dec = eventos decision em ordem; menus = {assento: {golpe: tipo}} (3 = super)"""
    acts = [(e["seat"], e["action"]) for e in dec if e["action"] != "Continue"]
    lead = [s for s in ((e["hp"][0] > e["hp"][1]) - (e["hp"][0] < e["hp"][1]) for e in dec) if s]
    supers = sum(menus.get(s, {}).get(a) == 3 for s, a in acts)
    full = max(max(e["hp"]) for e in dec)
    lost = 2 * full - sum(max(0, h) for h in hp_end)
    cap = lambda x: max(0.0, min(1.0, x))
    return {
        "combo": cap(max(e.get("combo") or 0 for e in dec) / 12.0),
        "variedade": cap(len(set(acts)) / 70.0),
        "supers": cap(supers / 15.0),
        "viradas": cap(sum(a != b for a, b in zip(lead, lead[1:])) / 8.0),
        "final": (0.5 if min(hp_end) <= 0 else 0.0) + 0.5 * cap(1 - max(hp_end) / full),
        "ritmo": cap(lost / full / (ticks / 60.0) * 12),
    }


def replay_of(end_time):
    """O jogo grava enemyai_<data>.replay no fim da luta: o mais perto do result.jsonl."""
    near = [(abs(os.path.getmtime(f) - end_time), f) for f in glob.glob(os.path.join(REPLAYS, "enemyai_*.replay"))]
    return min(near)[1] if near and min(near)[0] < 5 else None


def main(runs):
    out = []
    for d in (os.path.dirname(f) for r in runs for f in glob.glob(os.path.join(r, "*", "result.jsonl"))):
        res = json.loads(open(os.path.join(d, "result.jsonl"), encoding="utf-8").readline())
        ev = [json.loads(l) for l in open(os.path.join(d, "events.jsonl"), encoding="utf-8", errors="replace") if l.startswith("{")]
        dec = [e for e in ev if e["ev"] == "decision" and e.get("hp")]
        if not dec:
            continue
        r = rate(dec, {e["seat"]: e["menu"] for e in ev if e["ev"] == "menu"}, [res["hp"]["p1"], res["hp"]["p2"]], res["tick"])
        out.append((sum(r.values()), res, r, replay_of(os.path.getmtime(os.path.join(d, "result.jsonl"))), d))
    for n, res, r, rep, d in sorted(out, key=lambda x: -x[0]):
        print("%.2f %-10s %s x %s | hp %d x %d, %d s | %s | %s" % (
            n, res["match_id"], res["p1"], res["p2"], res["hp"]["p1"], res["hp"]["p2"], res["tick"] / 60,
            " ".join("%s %.1f" % kv for kv in r.items()), rep and os.path.basename(rep)))


if __name__ == "__main__":
    a = [{"seat": 1, "action": "Continue", "hp": [1000, 1000], "combo": 0}, {"seat": 1, "action": "X", "hp": [1000, 900], "combo": 12},
         {"seat": 2, "action": "Y", "hp": [500, 900], "combo": 0}]
    r = rate(a, {1: {"X": 3}}, [0, 100], 600)
    assert r["combo"] == 1 and r["viradas"] == 0.125 and r["supers"] == 1 / 15.0 and r["final"] == 0.95, r
    main(sys.argv[1:])
