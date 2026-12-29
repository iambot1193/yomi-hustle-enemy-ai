"""Auditoria de 2026-12-20 (ESTADO §95): um check por bug corrigido.

Run: python tools/tests/test_audit_2026_12_20.py
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AI = (ROOT / "mods/EnemyAI/AIController.gd").read_text(encoding="utf-8")
GAME = (ROOT / "mods/EnemyAI/game.gd").read_text(encoding="utf-8")


def body_of(src, name):
    m = re.search(r"^func %s\(.*?(?=^func |\Z)" % re.escape(name), src, re.M | re.S)
    assert m, "func %s not found" % name
    return "\n".join(l.split("#")[0] for l in m.group(0).splitlines())


def data_shape():
    """quick_data_lookup: marcador "Parry" (texto) e Grab (mesmas chaves, outra ordem) passam."""
    b = body_of(AI, "_match_data_shape")
    assert '"ParryHigh":["Parry"]' in AI
    assert b.index('v is String and v == "Parry"') < b.index("shape.duplicate(true)"), \
        "marcador virava o padrao do painel: todo parry com timing 1 (builds 111-133)"
    assert "keys() ==" not in b, "comparacao com ordem joga fora toda variante do Grab"
    assert "keys() !=" not in body_of(AI, "verify_data_structure"), "mesma armadilha"
    o = body_of(AI, "get_option_data")
    assert "if not (vanilla_panel and option in quick_data_lookup):" in o, \
        "lookup ja esta no formato vanilla; em combo o SuperJump 'homing' virava direcao fixa"
    assert "v.size() == shape.size() and v.has_all(shape.keys())" in b


def lethal_di():
    """A DI que morre na sim tem que perder da que sobrevive."""
    b = body_of(AI, "_eval_move_v3_body")
    for ret in re.findall(r"return (\{.*-999999.*\})", b):
        assert '"damage_taken"' in ret, "_best_escape_di compara damage_taken"


def easy_vs_human():
    """Easy contra humano = motor simples, igual ao autoplay (rodava a v4 sem erro proposital)."""
    b = body_of(AI, "_decide")
    i = b.index('engine == "frame"')
    assert "autoplay" not in b[b.rindex("\n", 0, i):b.index("_frame_data_move()")]
    assert "\tif autoplay:\n\t\tif engine" not in b
    f = body_of(AI, "_frame_data_move")
    assert f.index("_refresh_buttons(id)") < f.index("_candidate_buttons()"), "painel do turno anterior"
    assert "_lacks_data(" in f, "data nulo em golpe com painel mata o processo"


def ghost_copy():
    f = body_of(GAME, "fast_copy_to")
    assert not re.search(r"objs_map\[.*\] = null", f), "vanilla nao preenche mais objs_map com null; a chave pode ser de objeto vivo"
    r = body_of(GAME, "_ai_resync_fighters")
    assert f.index("fighter_fast_copy(p2, game.p2)") < f.index("_ai_resync_fighters(game)") and \
        r.index("_copy_state_variables_to(") < r.index("_ai_sync_cache(pair[0], pair[1])"), \
        "depois dos 2 change_state: variaveis e corpo reais de novo (_enter mexe nos dois lados)"
    v = body_of(GAME, "_ai_copy_char_vars")
    assert "dst.set(n, null)" in v and "dst.get(n) is Object" not in v, \
        "copy_to vanilla libera os objetos do ghost: referencia da sim anterior nao pode ficar"
    assert "ghost_game.prediction_enabled = true" in body_of(AI, "setup_ghost_game")
    assert "return .start_game(" in body_of(GAME, "start_game"), "main.gd testa o retorno"
    c = body_of(GAME, "_ai_copy_to_ghost")
    assert c.index("_ai_reset_ghost_vars(") < c.index("fast_copy_to(ghost, pool)"), \
        "get_block_data para quando ghost_blocked_melee_attack != -1: valor da sim anterior = timing errado"
    g = body_of(GAME, "_ai_reset_ghost_vars")
    assert 'begins_with("ghost_")' in g and "typeof(v) != TYPE_OBJECT" in g, "ghost_game do Goon e o ghost do jogo real"
    assert c.index("\tcopy_to(ghost)") < c.index("_ai_resync_fighters(ghost)"), "personagem de mod: idem (build 141)"
    g = body_of(AI, "setup_ghost_game")
    assert "ghost_game.set_process(false)" in g and "ghost_game.set_physics_process(false)" in g, \
        "vanilla tica o ghost sozinho entre as decisoes"


def tools():
    with tempfile.TemporaryDirectory() as d:
        bad = os.path.join(d, "bad.gd")
        open(bad, "w").write("func a():\n\tfoo((1)\n")
        r = subprocess.run([sys.executable, str(ROOT / "tools/build/gdcheck.py"), bad], capture_output=True)
        assert r.returncode != 0, "deploy.ps1 so para com exit != 0"
    sys.path.insert(0, str(ROOT / "tools/batch"))
    import run_batch as rb
    src = (ROOT / "tools/batch/sweep.py").read_text(encoding="utf-8")
    assert '"procdump": a.dumps' in src and rb.want_procdump({"procdump": False}, 1, "retry") is False


if __name__ == "__main__":
    for t in (data_shape, lethal_di, easy_vs_human, ghost_copy, tools):
        t()
    print("test_audit_2026_12_20: OK")
