"""Memoria por situacao (ESTADO §100): golpe que custou caro com os dois no mesmo estado perde esse HP na nota."""
import re
from pathlib import Path

src = (Path(__file__).resolve().parents[2] / "mods" / "EnemyAI" / "AIController.gd").read_text(encoding="utf-8")
body = lambda n: re.search(r"^func %s\(.*?(?=^func |\Z)" % n, src, re.M | re.S).group(0)

# a chave leva o estado dos DOIS: sem o do rival a memoria valia pra tudo, e repetir em outra situacao rende +16
assert body("_situation").count(".state_name if") == 2
# so golpe do neutro, e a conta fecha antes da nova escolha
fim = body("_finish_move")
assert "combo_count + target_player.opponent.combo_count == 0" in fim and "_open_move = [_situation(queued_action)" in fim
mk = body("make_move")
assert mk.index("_traps[_open_move[0]] = cost if cost >= TRAP_HP else 0") < mk.index("_v4_decide(")
# as tres penalidades descontam a nossa jogada, nunca a prevista do rival com o mesmo nome
ev = body("_eval_move_v3_body")
assert "\tvar ours = id == target_player.id\n" in ev
for x in ("if ours and _action_fail_count.get(action, 0) >= 2:", "if ours and not _traps.empty():", "if ours and a == action:",
          "if (target_player if ours else target_player.opponent).feints > 0"):
    assert ev.count(x) == 1, x
assert '"TRAP_W"' in src, "sem isso nao da pra comparar com e sem na mesma luta"
print("test_trap: OK")
