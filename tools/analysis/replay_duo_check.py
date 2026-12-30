"""Replay do 2v2 confere com a luta original? replay_duo_check.py <lote de replays> (variant = rep:HHMMSS/partida)"""
import glob
import json
import os
import sys

OUT = os.path.join(os.path.dirname(__file__), "..", "batch", "out")


def end(path):
    """(tick, vida dos 4) do evento duo_end, ou None"""
    last = None
    for line in open(path, encoding="utf-8"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "duo_end":
            last = (e["t"], e["hp"])
    return last


def main(run):
    bad = 0
    for d in sorted(glob.glob(os.path.join(run, "*", ""))):
        v = json.load(open(d + "batch.json"))["variant"]
        if not v.startswith("rep:"):
            continue
        hhmmss, match = v[4:].split("/")
        orig = glob.glob(os.path.join(OUT, "*-" + hhmmss, match, "events.jsonl"))[0]
        a, b = end(orig), end(d + "events.jsonl") if os.path.exists(d + "events.jsonl") else None
        bad += a != b or a is None
        print("IGUAL    " if a == b and a else "DIFERENTE", v, a, b if a != b else "")
    print("diferentes", bad)
    return bad


if __name__ == "__main__":
    sys.exit(1 if main(sys.argv[1]) else 0)
