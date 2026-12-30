"""Sensor de loop: IA presa no mesmo golpe ou num ciclo curto de golpes.

    python tools/analysis/loop_report.py tools/batch/out/<run>   # todas as lutas do lote
    python tools/analysis/loop_report.py                         # auto-teste

Le events.jsonl (uma decisao por linha). Ciclo = 1 a 4 golpes repetidos em seguida, cobrindo pelo
menos MIN_DECISIONS decisoes do mesmo assento. Classe:
  forcado   = so Continue, levando combo ou no meio do proprio golpe: nao e escolha da IA
  andando   = mesmo golpe, encurtando a distancia ate o alvo
  produtivo = o rival perdeu vida durante o ciclo
  SUSPEITO  = repetiu sem tirar vida: ler a luta (match_id, assento e ticks vao na linha)
Lutador morto (vida 0) nao conta.
# ponytail: compara so o nome do golpe, nao a direcao; andar pra frente varias vezes aparece aqui.
"""
import glob
import json
import os
import sys

MIN_DECISIONS = 8
MIN_REPEATS = 3
MAX_CYCLE = 4
APPROACH = 100  # distancia encurtada


def find_loops(decs):
    """decs: decisoes de UM assento, em ordem. Devolve [(inicio, fim, ciclo)]."""
    acts = [d["action"] for d in decs]
    out, i = [], 0
    while i < len(acts):
        best = None
        for n in range(1, MAX_CYCLE + 1):
            j = i + n
            while j < len(acts) and acts[j] == acts[j - n]:
                j += 1
            size = j - i
            if size >= MIN_DECISIONS and size >= n * MIN_REPEATS and (best is None or size > best[1] - i):
                best = (i, j, acts[i:i + n])
        if best:
            out.append(best)
            i = best[1]
        else:
            i += 1
    return out


def classify(decs, cycle):
    if cycle == ["Continue"] and all(d.get("hurt") or d.get("busy") for d in decs):
        return "forcado"
    if decs[-1]["hp"][1] < decs[0]["hp"][1]:
        return "produtivo"
    if len(cycle) == 1 and "dx" in decs[0] and abs(decs[0]["dx"]) - abs(decs[-1]["dx"]) >= APPROACH:
        return "andando"
    return "SUSPEITO"


def report(run_dir):
    rows = []
    for path in sorted(glob.glob(os.path.join(run_dir, "*", "events.jsonl"))):
        seats = {}
        for line in open(path, encoding="utf-8"):
            try:
                e = json.loads(line)
            except ValueError:
                continue  # ultima linha cortada por crash
            if e.get("ev") == "decision" and e.get("hp") and e["hp"][0] > 0:
                seats.setdefault(e["seat"], []).append(e)
        for seat, decs in sorted(seats.items()):
            for a, b, cycle in find_loops(decs):
                part = decs[a:b]
                rows.append({"match": os.path.basename(os.path.dirname(path)), "seat": seat, "n": b - a, "cycle": cycle,
                             "ticks": [part[0]["t"], part[-1]["t"]], "kind": classify(part, cycle),
                             "foe": sorted({d.get("foe", 0) for d in part}), "dx": [part[0].get("dx"), part[-1].get("dx")]})
    return rows


def demo():
    def d(names, foe=None, hurt=False):
        return [{"action": n, "t": i, "hp": [100, (foe or [100] * len(names))[i]], "hurt": hurt} for i, n in enumerate(names)]
    x = d(["A", "B"] * 5)
    assert find_loops(x) == [(0, 10, ["A", "B"])] and classify(x, ["A", "B"]) == "SUSPEITO"
    assert find_loops(d(list("ABCDEFGHIJ"))) == []
    assert find_loops(d(["A"] * 7)) == []
    y = d(["A"] * 8, foe=[100 - i for i in range(8)])
    assert classify(y, ["A"]) == "produtivo"
    assert classify(d(["Continue"] * 9, hurt=True), ["Continue"]) == "forcado"
    z = d(["A"] * 8)
    for i, e in enumerate(z):
        e["dx"] = 500 - 50 * i
    assert classify(z, ["A"]) == "andando"
    print("loop_report: OK")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        demo()
    else:
        for r in report(sys.argv[1]):
            print("LOOP %-9s luta %s assento %s ticks %s-%s: %dx %s" % (r["kind"], r["match"], r["seat"], *r["ticks"], r["n"], " > ".join(r["cycle"])),
                  "| alvo", r["foe"], "distancia", r["dx"])
