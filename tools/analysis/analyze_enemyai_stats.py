"""Agrega D:\\dev\\yomi hustle\\enemyai_stats.jsonl (um JSON por partida,
gravado por EnemyAI/game.gd::_append_stats_file) numa visao consolidada.

    python tools\\analysis\\analyze_enemyai_stats.py                # todas as partidas
    python tools\\analysis\\analyze_enemyai_stats.py --last 10       # so as ultimas N
"""
import json
import sys
import os

STATS_FILE = r"D:\dev\yomi hustle\enemyai_stats.jsonl"

def load(path):
    records = []
    if not os.path.exists(path):
        print("nenhum dado ainda em", path)
        return records
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                records.append(json.loads(line))
    return records

def aggregate(records, seat):
    agg = {}
    forgotten_counts = {}
    for r in records:
        for action, s in r.get(seat, {}).items():
            a = agg.setdefault(action, {"count": 0, "dmg_dealt": 0, "dmg_taken": 0, "hit": 0, "parried": 0, "blocked": 0, "frame_adv": 0})
            for k in a:
                a[k] += s.get(k, 0)
        for move in r.get(seat + "_forgotten", []):
            forgotten_counts[move] = forgotten_counts.get(move, 0) + 1
    return agg, forgotten_counts

def report(records, seat):
    agg, forgotten = aggregate(records, seat)
    total_matches = len(records)
    print("=== %s (%d partidas) ===" % (seat.upper(), total_matches))
    for action, s in sorted(agg.items(), key=lambda kv: -kv[1]["count"]):
        dmg_avg = (s["dmg_dealt"] / float(s["hit"])) if s["hit"] else 0
        fa_avg = (s["frame_adv"] / float(s["count"])) if s["count"] else 0
        print("  %-24s %4dx | dmg dado %6d (%5.1f avg) | counters tomados %3d | dmg tomado durante %5d | frame adv medio %+5.1f" %
              (action, s["count"], s["dmg_dealt"], dmg_avg, s["parried"], s["dmg_taken"], fa_avg))
    print("  -- esquecidos (em quantas das %d partidas nunca foi tentado) --" % total_matches)
    for move, n in sorted(forgotten.items(), key=lambda kv: -kv[1]):
        if n == total_matches:
            print("  %-24s NUNCA usado (0/%d)" % (move, total_matches))
        else:
            print("  %-24s esquecido em %d/%d" % (move, n, total_matches))

def main():
    last = None
    if "--last" in sys.argv:
        last = int(sys.argv[sys.argv.index("--last") + 1])
    path = STATS_FILE
    if "--file" in sys.argv:
        path = sys.argv[sys.argv.index("--file") + 1]
    records = load(path)
    if last:
        records = records[-last:]
    if not records:
        return
    print("Total de partidas analisadas:", len(records))
    for r in records:
        print("  partida #%s: hp final p1=%s p2=%s" % (
            r.get("match"), r.get("hp_final", {}).get("p1"), r.get("hp_final", {}).get("p2")))
    print()
    report(records, "p2")

def demo():
    fake = [
        {"match": 1, "p2": {"Punch": {"count": 5, "dmg_dealt": 50, "dmg_taken": 0, "hit": 5, "parried": 0, "blocked": 0, "frame_adv": 0}},
         "p2_forgotten": ["Grab"], "hp_final": {"p1": 1500, "p2": 0}},
    ]
    agg, forgotten = aggregate(fake, "p2")
    assert agg["Punch"]["count"] == 5
    assert forgotten["Grab"] == 1
    print("demo ok")

if __name__ == "__main__":
    if "--demo" in sys.argv:
        demo()
    else:
        main()
