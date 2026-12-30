"""Compara os 2 lados de uma partida online de teste (queue_net.json): net_report.py <pasta do lote>"""
import glob
import json
import sys


def compare(a, b):
    """ticks em comum e os que diferem (a, b: {tick: estado})"""
    both = sorted(set(a) & set(b))
    return both, [t for t in both if a[t] != b[t]]


def main(run):
    sides = []
    for f in sorted(glob.glob(run + "/*/events.jsonl")):
        ev = []
        for line in open(f, encoding="utf-8"):
            try:
                ev.append(json.loads(line))
            except ValueError:
                pass
        for e in ev:
            if e["ev"].startswith("net_") and e["ev"] != "net_state":
                print(f[-17:-13], json.dumps(e, ensure_ascii=False)[:150])
        sides.append({e["t"]: e["s"] for e in ev if e["ev"] == "net_state"})
    if len(sides) != 2 or not all(sides):
        sys.exit("um dos lados nao chegou na luta")
    both, bad = compare(*sides)
    print("ticks em comum", len(both), "diferentes", len(bad), "ultimo", both[-1] if both else None)
    for t in bad[:3]:
        print(t, sides[0][t], sides[1][t])
    sys.exit(1 if bad or not both else 0)


if __name__ == "__main__":
    assert compare({1: "a", 2: "b"}, {2: "c", 3: "d"}) == ([2], [2])
    main(sys.argv[1])
