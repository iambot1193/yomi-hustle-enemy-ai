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
    j = ff.index("map[n].copy_to(copy_target.state_machine.states_map[n])")
    sl = body_of(src, "_ai_slim_map")
    assert "_ai_slim_map(copy_from, copy_target)" in ff and all("a.%s == b.%s" % (v, v) in sl for v in ("start_tick", "current_real_tick", "exit_tick")), \
        "state ja saido fica com valor da sim anterior e _previous_state() le (build 142)"
    k = ff.index("copy_target.current_state().current_tick = current_state.current_tick")
    assert i < j < k, "mesma ordem do vanilla: change_state, copia do state, current_tick"
    assert "_AI_TOUCHED[n]" in sl, "faisca do Wizard vaza de uma sim pra outra"
    # ghost reaproveitado: o copy_to vanilla assume um novo (build 145)
    c = body_of(src, "ai_copy_to_ghost")
    assert c.index("_ai_sync_history(pair[0], pair[1])") < c.index("fast_copy_to(ghost, pool)"), \
        "sem isso o historico de estados crescia 32 por copia"
    assert "states_stack.clear()" in body_of(src, "_ai_sync_history")
    m = body_of(src, "_ai_sync_machine")
    assert "if wrong.name != a.name:" in m and "a.copy_data(), false, false)" in m and "sm.queued_states = from" in m, \
        "Seigen grimblade: o _enter da copia recusa e o ghost fica em Wait (build 148)"
    r = body_of(src, "_ai_resync_fighters")
    assert "_ai_sync_machine(pair[0], pair[1])" in r
    assert "for n in _AI_LOOSE:" in r and '_AI_LOOSE = ["throw_pos_x", "throw_pos_y", "busy_interrupt", "buffered_global_hitlag"]' in src, \
        "agarrao usa a posicao do agarrao anterior; hitlag do ultimo acerto simulado"
    o = body_of(src, "_ai_copy_objects")
    assert o.index("o.copy_to(x)") < o.index("o.state_machine.states_map = full") \
        < o.index("o._copy_state_variables_to(x)") < o.index("_ai_copy_char_vars(o, x)"), \
        "o _enter da copia reescreve variavel do objeto: re-sincroniza depois"
    assert "_ai_copy_objects(game, pool)" in fc and "_ai_copy_objects(ghost, pool)" in c, "uma copia so"
    n = body_of(src, "_ai_char_var_names")
    assert '"res://characters/BaseChar.gd" if f is Fighter else "res://obj/BaseObj.gd"' in n, \
        "anjo do Archangel tem hp proprio: com a lista do BaseChar o dano simulado sobrava pra sim seguinte"
    assert "p.usage & PROPERTY_USAGE_EDITOR" in n, "damage_taken_modifier muda no meio da luta e nao esta em state_variables"
    assert "f.get_script() if st else f.filename" in n, "a mesma .gd serve a cenas com extra_state_variables diferentes"
    assert "_ai_touched.get(to, from.state_machine.states_map)" in m and '"res://characters/states/CharState.gd"' in n, \
        "WallSlam.dir nasce nula, o copy_to do estado nao leva: a vitima ia pra parede oposta"
    assert "last_x_states(" not in src.replace("last_x_states() do vanilla", ""), "last_x_states() chama Array.reverse(): mata o jogo"
    assert fc.index("_ai_copy_objects(game, pool)") < fc.index("_ai_resync_fighters(game)"), \
        "variavel de estado que aponta pra objeto precisa do par novo em objs_map (o velho ja foi pra fila de free)"
    print("test_ghost_copy: OK")


if __name__ == "__main__":
    main()
