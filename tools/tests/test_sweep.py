"""sweep.py: culpado do crash = ultimo "sweep" sem "sweep_ok"; posicao so vale se existir no mod;
soma por estado, miras testadas e ataques sem acerto; --new so pega quem nao tem varredura
completa; nome do personagem sai do batch.json (a pasta troca espaco por _).

Run: python tools/tests/test_sweep.py
"""
import json
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "..", "batch"), os.path.join(HERE, "..", "analysis")]
import kit_audit
import sweep


def ev(kind, i, move, pos, **kw):
    return dict({"ev": kind, "i": i, "move": move, "pos": pos}, **kw)


def main():
    # golpe 0 terminou, golpe 1 morreu na 2a posicao
    evs = [ev("sweep", 0, "A", "data"), ev("sweep_ok", 0, "A", "data"),
           ev("sweep", 0, "A", "chao10"), ev("sweep_ok", 0, "A", "chao10"),
           ev("sweep", 1, "B", "data"), ev("sweep_ok", 1, "B", "data"),
           ev("sweep", 1, "B", "chao10"), ev("sweep_ok", 1, "B", "chao10"),
           ev("sweep", 1, "B", "chao25")]
    c = sweep.culprit(evs)
    assert (c["i"], c["move"], c["pos"]) == (1, "B", "chao25"), c
    # mesma posicao, 2a mira: a 1a ja fechou (i, pos), o culpado continua sendo a 2a
    c = sweep.culprit(evs[:8] + [ev("sweep", 1, "B", "chao10", v=3)])
    assert (c["pos"], c["v"]) == ("chao10", 3), c
    # morreu montando o painel
    assert sweep.culprit([ev("sweep", 2, "C", "data")])["pos"] == "data"
    # tudo terminou: nao ha culpado (morte fora de golpe)
    assert sweep.culprit(evs[:4]) is None

    # a tabela do mod e a unica fonte dos rotulos
    table = sweep.positions()
    assert {"chao", "ar", "anti", "cima", "esq", "canto", "defende", "apara", "ataca", "contra", "caido"} == set(table), table
    assert sweep.expand_pos(["chao"]) == ["chao10", "chao25", "chao60", "chao120"]
    assert sweep.expand_pos(["chao300", "esq25"]) == ["chao300", "esq25"]
    assert "defende25" in sweep.expand_pos(["apara"])  # sem ele nao ha tempo de parry
    try:
        sweep.expand_pos(["chao0"])  # rotulo que o --help antigo ensinava
    except SystemExit:
        pass
    else:
        raise AssertionError("posicao inexistente passou")

    rep = {"ok": 0, "hits": 0, "skips": 0, "groups": {}, "tested": {}, "aims": {}, "leaks": {}}
    sweep.coverage([ev("sweep_ok", 0, "A", "data", skip=True, n=3),
                    ev("sweep_ok", 0, "A", "chao10", v=0, data="d0", hit=True, blk=-1),
                    ev("sweep_ok", 0, "A", "chao10", v=1, data="d1", hit=False, blk=-1),
                    ev("sweep_ok", 0, "A", "esq25", v=2, data="espelhada", hit=False, blk=-1, leak={"jogo.time": ["3719", "3919"]}),
                    ev("sweep_ok", 0, "A", "defende25", v=0, data="d0", hit=False, blk=4)], rep)
    assert (rep["ok"], rep["hits"], rep["skips"]) == (4, 1, 1), rep
    assert rep["groups"] == {"chao": [2, 1, 0], "esq": [1, 0, 0], "defende": [1, 0, 1]}, rep
    assert rep["leaks"] == {"jogo.time": [1, "A", ["3719", "3919"]]}, rep  # simular A mudou o relogio da partida real
    assert rep["tested"] == {"A": True} and rep["aims"]["A"] == [3, {"d0", "d1"}], rep

    with tempfile.TemporaryDirectory() as tmp:
        def save(path, obj):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            json.dump(obj, open(path, "w"))
        save(os.path.join(tmp, "sweep-1", "relatorio.json"), [
            {"char": "Completo", "n": 60, "ok": 9, "base": True}, {"char": "UmGolpe", "n": 60, "ok": 9, "base": False},
            {"char": "Antigo", "n": 60, "ok": 9}, {"char": "AntigoUmGolpe", "n": 1, "ok": 9}, {"char": "Falhou", "n": None, "ok": 0, "base": True}])
        out, sweep.rb.OUT = sweep.rb.OUT, tmp
        assert sweep.swept_before() == {"Completo", "Antigo"}, sweep.swept_before()
        sweep.rb.OUT = out
        save(os.path.join(tmp, "sweep-1", "Seigen_UNLSH-1", "batch.json"), {"p1": "Seigen_UNLSH"})
        open(os.path.join(tmp, "sweep-1", "Seigen_UNLSH-1", "events.jsonl"), "w").close()
        assert [c for c, _ in kit_audit.per_char(os.path.join(tmp, "sweep-1"))] == ["Seigen_UNLSH"]
    print("test_sweep: OK")


if __name__ == "__main__":
    main()
