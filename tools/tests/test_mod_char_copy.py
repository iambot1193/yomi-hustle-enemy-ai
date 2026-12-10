"""Personagem de mod vai pelo copy_to vanilla, nao pelo fast_copy_to (build 115).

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
    c = body_of(game, "ai_copy_to_ghost")
    i = c.index("if fast and not ai_has_mod_char():")
    j = c.index("fast_copy_to(ghost)")
    k = c.index("copy_to(ghost)", j + 1)
    a = c.index("_ai_ready_audio(ghost.p1)")
    assert i < j < k < a, "fast so sem mod; senao copy_to + audio (build 109)"
    s = body_of(AI.read_text(encoding="utf-8"), "setup_ghost_game")
    assert "game.ai_copy_to_ghost(ghost_game, experimental_speedup, CHAR_VARS > 0)" in s, "IA usa o mesmo ponto"
    assert "fast_copy_to" not in s and ".copy_to(" not in s, "nenhuma copia por fora"
    print("test_mod_char_copy: OK")


if __name__ == "__main__":
    main()
