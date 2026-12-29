"""Toda simulacao nossa comeca como o turno do jogo comeca: os dois lutadores "ja escolheram" (ESTADO §99).

Game.tick liga state_interruptable nos dois a cada turno e so on_action_selected desliga. A sim enfileira a acao
direto; sem _sim_turn_taken, quem ia de "Continue" (atordoado, ou com golpe em andamento) valia como livre no tick 1.
"""
import re
from pathlib import Path

src = (Path(__file__).resolve().parents[2] / "mods" / "EnemyAI" / "AIController.gd").read_text(encoding="utf-8")


def body(name):
    code = re.search(r"^func %s\(.*?(?=^func )" % name, src, re.M | re.S).group(0)
    return "\n".join(line.split("#")[0] for line in code.splitlines())


reset = body("_sim_turn_taken")
assert "state_interruptable = false" in reset and "state_hit_cancellable = false" in reset
for name in ("_eval_move_v3_body", "_ext_value"):
    b = body(name)
    assert b.index("queued_action") < b.index("_sim_turn_taken(") < b.index("simulate_one_tick()"), name
# a crua e a regua de forca: segue como o motor original
assert "_sim_turn_taken" not in body("_eval_move_body")
print("test_sim_turn: OK")
