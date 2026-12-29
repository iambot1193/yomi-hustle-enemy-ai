"""O cardapio previsto do rival nao conta com saida de emergencia (ESTADO §99); o nosso conta.

Preso, o rival so tem Burst / WhiffInstantCancel no painel, e a IA jogava contra uma fuga que quase nunca vem.
"""
import re
from pathlib import Path

src = (Path(__file__).resolve().parents[2] / "mods" / "EnemyAI" / "AIController.gd").read_text(encoding="utf-8")
assert re.search(r'^const OPP_HATCHES = \["Burst", "WhiffInstantCancel"\]', src, re.M)
sweep = re.search(r"^func _phase1_sweep\(.*?(?=^func )", src, re.M | re.S).group(0)
skip = re.search(r"for button in ctx\.buttons\.buttons:.*?"
                 r"\t\tif id != target_player\.id and button\.action_name in OPP_HATCHES:\n\t\t\tcontinue\n", sweep, re.S)
assert skip and "_approx_eval_button" not in skip.group(0), "tem que pular antes de simular, e so no cardapio do rival"
assert src.count("OPP_HATCHES") == 3, "definicao, este pulo e o golpe nosso que conta pra armadilha (test_trap.py)"
print("test_opp_hatches: OK")
