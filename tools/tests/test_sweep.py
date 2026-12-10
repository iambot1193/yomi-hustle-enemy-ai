"""sweep.py: o culpado do crash e o ultimo "sweep" iniciado sem "sweep_ok".

Run: python tools/tests/test_sweep.py
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "batch"))
import sweep


def ev(kind, i, move, pos):
    return {"ev": kind, "i": i, "move": move, "pos": pos}


def main():
    # golpe 0 terminou nas duas posicoes, golpe 1 morreu na 2a posicao
    evs = [ev("sweep", 0, "A", "data"), ev("sweep_ok", 0, "A", "data"),
           ev("sweep", 0, "A", "chao0"), ev("sweep_ok", 0, "A", "chao0"),
           ev("sweep", 1, "B", "data"), ev("sweep_ok", 1, "B", "data"),
           ev("sweep", 1, "B", "chao0"), ev("sweep_ok", 1, "B", "chao0"),
           ev("sweep", 1, "B", "chao25")]
    c = sweep.culprit(evs)
    assert (c["i"], c["move"], c["pos"]) == (1, "B", "chao25"), c
    # morreu montando o painel
    c = sweep.culprit([ev("sweep", 2, "C", "data")])
    assert (c["i"], c["pos"]) == (2, "data"), c
    # tudo terminou: nao ha culpado (morte fora de golpe)
    assert sweep.culprit(evs[:4]) is None
    print("test_sweep: OK")


if __name__ == "__main__":
    main()
