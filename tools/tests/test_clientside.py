"""Os 3 pontos levantados por dev de mod (2026-12-10) nao podem voltar:

1. log em pasta de dev (D:/dev/...) so com _ai_dev_logs(); a pasta vem de fora do mod;
2. sem ._ready() / ._process() / ._physics_process(): Godot 3 ja chama o do script
   base (call_multilevel), chamar de novo roda o do jogo 2x;
3. online (Network.multiplayer_active) o game.gd passa direto pro vanilla: sem IA,
   sem Observer, sem o conserto de objs_map na partida real (dessincronia).

Run: python tools/tests/test_clientside.py
"""
import re
from pathlib import Path

MODS = Path(r"D:\dev\yomi hustle\mods")
GAME = MODS / "EnemyAI" / "game.gd"


def code(src):
    return "\n".join(l.split("#")[0] for l in src.splitlines())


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
    # 2. nenhum super em callback de motor, em nenhum mod
    for gd in list((MODS / "EnemyAI").glob("*.gd")) + list((MODS / "EnemyLocalCoop").glob("*.gd")):
        c = code(gd.read_text(encoding="utf-8"))
        for cb in ("_ready", "_process", "_physics_process", "_enter_tree", "_exit_tree", "_input"):
            assert not re.search(r"(^|\s)\.%s\(" % cb, c), "%s chama .%s() (Godot 3 ja chama o base)" % (gd.name, cb)

    g = GAME.read_text(encoding="utf-8")
    # 3. online = vanilla
    r = body_of(g, "_ready")
    assert r.index("if _ai_online():") < r.index("AIController.tscn"), "_ready sai antes de criar IA online"
    s = body_of(g, "simulate_one_tick")
    assert s.index("if _ai_online():") < s.index("_ai_fix_objs_map_nulls()"), "objs_map nao e mexido online"
    for fn in ("_process", "on_player_acted", "on_parry", "on_block", "_ai_on_game_won"):
        assert "_ai_online()" in body_of(g, fn), "%s sem guarda online" % fn
    assert "not _ai_online()" in body_of(g, "process_tick"), "revelacao nao segura turno online"

    # 1. log de dev so com flag
    assert "if _ai_dev_logs():" in r and r.index("if _ai_dev_logs():") < r.index("Observer.gd"), "Observer so em modo dev"
    assert "if not _ai_dev_logs():" in body_of(g, "_append_stats_file"), "stats so em modo dev"
    # quem assiste online tambem e online: o getter de multiplayer_active da false pra espectador
    on = body_of(g, "_ai_online")
    for x in ("Network.multiplayer_active", "SteamLobby.SPECTATING", "Network.relay_spectating"):
        assert x in on, "_ai_online sem " + x
    # nenhum caminho absoluto dentro do mod
    for gd in (MODS / "EnemyAI").glob("*.gd"):
        assert not re.search(r"(?<![A-Za-z])[A-Za-z]:[/\\\\](?!/)", code(gd.read_text(encoding="utf-8"))), gd.name + " com caminho absoluto"
    print("test_clientside: OK")


if __name__ == "__main__":
    main()
