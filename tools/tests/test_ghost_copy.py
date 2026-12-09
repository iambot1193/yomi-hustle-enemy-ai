"""fast_copy_to (copia do jogo real pro ghost) sem os furos da build <= 52.

Vanilla Game.copy_to/BaseObj.copy_to sincronizam current_tick e copiam as
variaveis dos states (ObjectState.copy_to). O fast_copy_to pulava os dois:
oponente ocupado no meio de golpe virava golpe "resetado" no ghost (sim previa
0 de dano tomado, real 33-203; 6/156 turnos em 10 partidas).

Run: python tools/tests/test_ghost_copy.py
"""
import re
from pathlib import Path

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
            out.append(line)
    assert out, "func %s not found" % name
    return "\n".join(l.split("#")[0] for l in out)


def main():
    src = GAME.read_text(encoding="utf-8")
    fc = body_of(src, "fast_copy_to")
    assert "game.current_tick = current_tick" in fc
    ff = body_of(src, "fighter_fast_copy")
    i = ff.index("copy_target.change_state(current_state.state_name, current_state.data)")
    j = ff.index("current_state.copy_to(copy_target.current_state())")
    k = ff.index("copy_target.current_state().current_tick = current_state.current_tick")
    assert i < j < k, "mesma ordem do vanilla: change_state, copia do state, current_tick"
    print("test_ghost_copy: OK")


if __name__ == "__main__":
    main()
