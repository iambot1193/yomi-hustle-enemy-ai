"""Cardapio da v4 = top-K por nota, sem a janela de leeway relativo da v3.

Medido pelo observador (2 partidas, 318 decisoes, build 45): o cardapio do
oponente saiu com 1 jogada em 295/318 -- a janela `abs(best - eval) <= best *
leeway` e <= 0 quando a melhor nota e <= 0 (42% das decisoes) e ~9 pontos na
mediana positiva. A matriz mista rodou 2 vezes.

O que isto trava:
- _v4_menu passa V4_MENU_K pra _v3_candidate_moves;
- a v3 (get_best_move_v3) continua chamando SEM menu_k (default 0 = intocada);
- com menu_k > 0 a fase 2 pula a janela de leeway e acumula tudo;
- o corte de K usa slice inclusivo do Godot 3 (slice(0, K-1) = K itens).

Run: python tools/tests/test_v4_menu_topk.py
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


def leeway_menu(evals, leeway):
    """O filtro da fase 2 da v3, em Python, pra documentar o colapso."""
    moves, best = [], -999999
    for e in evals:
        if best < e:
            if abs(best - e) >= best * leeway:
                moves = [e]
            best = e
        elif abs(best - e) <= best * leeway:
            moves.append(e)
    return moves


def main():
    src = AI.read_text(encoding="utf-8")

    assert re.search(r"export var V4_MENU_K = [2-9]", src)
    assert "V4_MENU_K, deadline_ms)" in body_of(src, "_v4_menu"), "_v4_menu deve passar V4_MENU_K e o prazo"
    v3 = body_of(src, "get_best_move_v3")
    call = re.search(r"_v3_candidate_moves\(([^)]*)\)", v3).group(1)
    assert "menu_k" not in call and "V4_MENU_K" not in call and call.count(",") == 8, \
        "v3 tem que chamar sem menu_k (comportamento intocado): %s" % call

    cand = body_of(src, "_v3_candidate_moves")
    assert "slice(0, menu_k - 1)" in cand, "slice do Godot 3 e inclusivo"
    loop = cand.split("for a in approx:")[1]
    assert loop.index("if menu_k > 0:") < loop.index("elif allow_leeway:"), "menu_k pula a janela de leeway"
    assert re.search(r"if menu_k > 0:\s*\n\s*moves\.append\(evaluation\)\s*\n\s*continue", loop)

    # build 47: prazo unico da decisao v4 (build 46: cada cardapio tinha o
    # proprio teto de MAX_DECISION_MS -> mediana 833 ms, 111/348 estouros)
    assert "if deadline_ms >= 0:" in cand and "_decision_deadline_ms = deadline_ms" in cand
    dec = body_of(src, "_v4_decide")
    assert "V4_OPP_MENU_SHARE" in dec and "V4_MY_MENU_SHARE" in dec
    assert dec.index("V4_OPP_MENU_SHARE") < dec.index("V4_MY_MENU_SHARE") < dec.index("_v4_payoff_matrix(")
    shares = [float(x) for x in re.findall(r"export var V4_(?:OPP|MY)_MENU_SHARE = ([0-9.]+)", src)]
    assert len(shares) == 2 and 0 < shares[0] < shares[1] < 1, shares
    # sem tempo na fase 2, v4 entra com a nota da fase 1 em vez de cortar o cardapio
    assert "moves.append({\"action\": a.button.action_name" in loop.split("elif allow_leeway:")[0]

    # build 49: cardapio do oponente sem limit_by_difficulty e com o gate certo
    # (build 48: longe, 52/52 cardapios [Continue]; follow-up de combo dele
    # previsto como Continue porque opponent.combo_count > 0 e ELE combando)
    opp_call = re.search(r"_v4_menu\(extra, opp_id, ([^\n]*)", dec).group(1)
    # (leeway, allow_leeway, limit_by_difficulty, randomise_burst, ...)
    args = [x.strip() for x in opp_call.split(",")]
    assert args[2] == "false", "limit_by_difficulty do cardapio dele tem que ser false: %s" % args
    assert "var opp_stuck = target_player.combo_count > 0 and target_player.opponent.bursts_available <= 0" in dec
    assert dec.index("if not opp_stuck:") < dec.index("_v4_menu(extra, opp_id")

    # o colapso que motivou a mudanca, em numeros
    assert leeway_menu([-120, -125, -130], 0.2) == [-120], "nota negativa: so o melhor passa"
    assert leeway_menu([0, -1, -5], 0.2) == [0], "nota 0: janela 0, so empate exato passa"
    assert leeway_menu([0, 0], 0.2) == [0, 0]
    assert len(leeway_menu([45, 30, 34], 0.2)) == 1, "mediana positiva: janela de ~9 pontos"

    print("test_v4_menu_topk: OK")


if __name__ == "__main__":
    main()
