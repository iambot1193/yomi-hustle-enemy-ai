"""v3/v4 atualizam os paineis de botao antes de decidir; v1 nao.

Os candidatos saem de `button.is_visible()` do painel de cada lado, e o jogo
so atualiza os paineis em UILayer.on_player_actionable -- conectado DEPOIS da
IA (main.setup_game_deferred) e ainda esperando game_paused. Sem refresh a IA
decide com os botoes do turno anterior (build 47: 156/360 cardapios vazios,
palpite "Continue" errado 91x).

O que isto trava:
- make_move chama _refresh_buttons pros dois lados, antes de qualquer decisao
  (v4 e v1/v3), so com `optimized`;
- _refresh_buttons usa update_buttons(false) -- a funcao do proprio jogo -- com
  guarda de painel/lutador valido (no build de release, metodo em NIL mata o
  processo, ESTADO_ATUAL §2).

Run: python tools/tests/test_refresh_buttons.py
"""
import re
from pathlib import Path

AI = Path(r"D:\dev\yomi hustle\mods\EnemyAI\AIController.gd")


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
    src = AI.read_text(encoding="utf-8")
    mm = body_of(src, "make_move")
    m = re.search(r"if optimized:\n(\t\t_tr\(.*\)\n)?\t\t_refresh_buttons\(id\)\n(\t\t_tr\(.*\)\n)?\t\t_refresh_buttons\(target_player\.opponent\.id\)", mm)
    assert m, "refresh dos 2 paineis sumiu"
    i = m.start()
    assert i < mm.index("if use_v4:"), "refresh antes da v4"
    assert i < mm.index("_get_best_move("), "refresh antes da v1/v3"

    rb = body_of(src, "_refresh_buttons")
    assert "update_buttons(false)" in rb
    assert "is_instance_valid(ab)" in rb and "is_instance_valid(ab.fighter)" in rb

    # v1 crua (get_best_move) nao chama refresh por conta propria
    assert "_refresh_buttons" not in body_of(src, "get_best_move")
    print("test_refresh_buttons: OK")


if __name__ == "__main__":
    main()
