"""Personagem de mod vai pelo copy_to vanilla, nao pelo fast_copy_to (build 115); da 2a copia do
turno em diante, sem recopiar estado que ninguem mexeu (build 138).

fast_copy_to e parcial (state atual + state_variables). Mod que guarda referencia
fora disso fica com nulo no ghost e mata o processo: dump 2026-12-10, Diavolo
AirGrab -> CollisionBox.get_overlap, ACCESS VIOLATION 0x38.

Run: python tools/tests/test_mod_char_copy.py
"""
import re
from pathlib import Path

AI = Path(r"D:\dev\yomi hustle\mods\EnemyAI\AIController.gd")
GAME = Path(r"D:\dev\yomi hustle\mods\EnemyAI\game.gd")


def body_of(src, name):
    out, inside = [], False
    for line in src.splitlines():
        if re.match(r"func %s\(" % re.escape(name), line):
            inside = True
            continue
        if inside:
            if line.startswith("func "):
                break
            out.append(line.split("#")[0])
    assert out, "func %s not found" % name
    return "\n".join(out)


def main():
    game = GAME.read_text(encoding="utf-8")
    g = body_of(game, "ai_has_mod_char")
    assert 'begins_with("res://characters/")' in g, "vanilla = cena em res://characters/"
    assert "p1" in g and "p2" in g, "checa os dois lados"
    c = body_of(game, "_ai_copy_to_ghost")
    i = c.index("if fast and not ai_has_mod_char():")
    j = c.index("fast_copy_to(ghost, pool)")
    k = c.index("\tcopy_to(ghost)")
    a = c.index("_ai_ready_audio(ghost.p1)")
    assert i < j < k < a, "fast so sem mod; senao copy_to + audio (build 109)"
    assert c.index("_ai_slim_map(p2, ghost.p2)") < k < c.index("p2.state_machine.states_map = maps[1]") < a, "mapa de verdade volta"
    assert c.index("objects = []") < k < c.index("objects = field") < c.index("clean_objects()") < a, "lista de objetos do jogo real volta"
    m = body_of(game, "_ai_slim_map")
    assert "_ai_same_ticks(a, b)" in m and "a != sm.state" in m and \
        'if not same or a.get("interrupt_into") != b.get("interrupt_into"):' in m, "o que conta como mexido"
    s = body_of(AI.read_text(encoding="utf-8"), "setup_ghost_game")
    assert "game.ai_copy_to_ghost(ghost_game, experimental_speedup)" in s, "IA usa o mesmo ponto"
    assert "fast_copy_to" not in s and ".copy_to(" not in s, "nenhuma copia por fora"
    print("test_mod_char_copy: OK")


if __name__ == "__main__":
    main()
