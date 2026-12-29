"""pick(): uma luta por par (sem importar o lado), a maior; personagem novo primeiro; filtro por personagem.
report(): na varredura com --audit, o culpado e o golpe simulado ANTES da copia."""
import contextlib, io, json, os, sys, tempfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "batch"))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "analysis"))
from fid_replays import pick
from copy_report import harmless, report

F = [(10, "a", "Ninja", "Robot"), (30, "b", "Robot", "Ninja"), (20, "c", "Ninja", "Ninja"), (5, "d", "Alonso", "Robot")]
assert [f[1] for f in pick(F, 9)] == ["b", "d", "c"]  # d traz o Alonso, c nao traz ninguem novo
assert [f[1] for f in pick(F, 1)] == ["b"]
assert [f[1] for f in pick(F, 9, "Alonso")] == ["d"]
# posicao de caixa de golpe inativa nao conta; tamanho dela, e lista que alguem escreve, contam
assert harmless("1._hb0.pos_x") and harmless("2.Slash.throw_positions -> mesma lista") and harmless("1.frame_methods")
assert not harmless("1._hb0.width") and harmless("2.DashForward.data -> mesma lista") and not harmless("2._dado -> mesma lista") and not harmless("Orb#3._dono")
assert harmless("1.TimeEraseSuper.super_level") and not harmless("1.Super.super_level")
with tempfile.TemporaryDirectory() as d:
    os.mkdir(os.path.join(d, "1"))
    with open(os.path.join(d, "1", "batch.json"), "w") as f:
        json.dump({"p1": "A", "p2": "B"}, f)
    with open(os.path.join(d, "1", "events.jsonl"), "w") as f:
        for e in ({"move": "Awakening", "stale": {}}, {"move": "Grab", "stale": {"1._sprite": ["x", "y"], "1.max_tick": [1, 2]}}):
            f.write(json.dumps(dict(e, ev="sweep_ok", pos="chao25")) + "\n")
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        report(d)
assert "2 auditorias, 1 campos" in out.getvalue() and "depois de Awakening chao25" in out.getvalue(), out.getvalue()
print("test_fid_replays: OK")
