"""Golpe que acerta de longe mas que a fase 1 da IA cortaria sem simular (ESTADO_ATUAL §97.3).

O corte da fase 1 (AIController._phase1_sweep) usa o alcance escrito no .tscn. Golpe que
teleporta ou move a hitbox por codigo acerta alem disso. A varredura longe mede o acerto real.

    python tools/batch/sweep.py --pos chao300 --pos ar300
    python tools/analysis/reach_check.py tools/batch/out/sweep-<data>
"""
import glob
import json
import os
import sys

MARGIN = 150  # ATTACK_MISS_MARGIN (oponente no chao)
BODY = 28     # soma aproximada das meias larguras (_gap)
DEFENSIVE = ("Block", "Parry", "Roll", "Dodge")


def cut_reason(name, kit, dx):
    """Por que a fase 1 cortaria este golpe a dx pixels, ou None."""
    st = kit.get("static") or {}
    if dx > 200 and kit.get("type") == 1:
        return "tipo Attack a mais de 200 px"
    if any(d in name for d in DEFENSIVE) or st.get("damage", 0) <= 0:
        return None
    if st["reach"] + MARGIN < dx - BODY - kit.get("adv", 0):
        return "alcance %d" % st["reach"]
    return None


def main(run):
    tested = hits = 0
    lost = []
    for f in sorted(glob.glob(os.path.join(run, "*", "events.jsonl"))):
        kit = {}
        for line in open(f, encoding="utf-8", errors="replace"):
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if e.get("ev") == "sweep_list":
                kit = e["kit"]
            if e.get("ev") != "sweep_ok" or e.get("skip"):
                continue
            tested += 1
            if not e["hit"]:
                continue
            hits += 1
            dx = abs(e["diag"]["e0"][0] - e["diag"]["o0"][0])
            why = cut_reason(e["move"], kit.get(e["move"], {}), dx)
            if why:
                lost.append((os.path.basename(os.path.dirname(f)), e["move"], e["pos"], e["dmg"], e["hit_t"], why))
    print("sims %d, acertos %d, acertos que a IA cortaria %d" % (tested, hits, len(lost)))
    for row in lost:
        print("  %s | %s | %s | dano %s | tick %s | corte: %s" % row)
    return lost


if __name__ == "__main__":
    k = {"type": 2, "adv": 0, "static": {"damage": 50, "reach": 60}}
    assert cut_reason("Slash", k, 300) and not cut_reason("Slash", k, 200) and not cut_reason("ParryHigh", k, 300)
    assert cut_reason("Jab", {"type": 1, "static": {"damage": 0, "reach": 0}}, 300)
    main(sys.argv[1])
