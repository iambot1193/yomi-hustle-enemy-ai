"""Palpite da v3 com as mesmas correcoes da v4 (§38); v1 crua intocada.

A serie v4 x v3 do §40 (5x1) ficou confundida: a v4 tinha o palpite corrigido
(sem limit_by_difficulty, gate de combo certo) e a v3 nao. Para separar o efeito
da matriz do efeito do palpite, a v3 recebe as duas correcoes:
- gate: so pula o palpite quando ELE esta no NOSSO combo sem burst
  (`target_player.combo_count > 0`), nao quando ele combava a gente;
- limit_by_difficulty = `not optimized` (false na v3, true na v1).

Run: python tools/tests/test_v3_prediction_fix.py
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
    mm = body_of(AI.read_text(encoding="utf-8"), "make_move")

    # v1: gate antigo continua como default
    assert "var predict_opp = (target_player.opponent.bursts_available > 0 or target_player.opponent.combo_count <= 0)" in mm
    # v3: gate corrigido sobrescreve
    assert re.search(r"if optimized:\s*\n\s*predict_opp = not \(target_player\.combo_count > 0 and "
                     r"target_player\.opponent\.bursts_available <= 0\)", mm)
    assert "if predict_opp:" in mm
    # limit_by_difficulty = not optimized nas duas chamadas de palpite do oponente
    calls = re.findall(r"_get_best_move\(temp_extra, target_player\.opponent\.id, [^\n]*", mm)
    assert len(calls) == 2, calls
    for c in calls:
        args = [a.strip() for a in c.split("(", 1)[1].split(",")]
        # (extra, id, leeway, allow_leeway, limit_by_difficulty, randomise_burst, ...)
        assert args[4] == "not optimized", c
    print("test_v3_prediction_fix: OK")


if __name__ == "__main__":
    main()
