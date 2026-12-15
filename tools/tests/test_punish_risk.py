"""The punish-risk term and the coinflip filter, pinned where they broke.

Four regressions, all measured in real matches on builds 37/38, all in code
added the same day:

1. `_punish_table` is reset per decision. It started life as a plain array
   (`= null`), became a dict keyed by fighter id, and the reset site was left
   at `null` -- `null.has()` is a METHOD CALL ON NIL, which the release build
   of Godot 3.5.1 turns into a process kill, not a script error (see
   ESTADO_ATUAL sec 2). gdcheck does not catch it. This is the expensive one.

2. The coinflip filter must require `damage > 0` before trusting `startup`.
   `_state_frame_data` returns startup 0 (not 999) for a state with no
   damaging hitbox, so every movement option read as "instant, wins any race"
   and survived a filter meant to drop it. Log of build 38 still had
   `['ParryHigh','DoubleJump'] => DoubleJump` twice because of this.

3. The punish penalty is normalized by MAX_HEALTH. The rest of eval_move_v3
   scores damage in %HP; the first version used raw HP, so fearing a 100
   damage punish cost -50 while landing 100 damage paid +26.7 -- attack rate
   fell 71% -> 65%.

4. The penalty does not fire while the opponent is inside our combo
   (`opponent_is_hit`): in hitstun they cannot punish, and charging for it
   discouraged continuing the combo, the AI's main damage source.

Structural test on the source: what keeps breaking is which guard is present,
not the arithmetic.
"""

import re
import sys
from pathlib import Path

AI = Path(r"D:\dev\yomi hustle\mods\EnemyAI\AIController.gd")


def body_of(src, name):
    """Lines of `func name(...)` up to the next top-level func."""
    out, inside = [], False
    for line in src.splitlines():
        if re.match(r"func %s\(" % re.escape(name), line):
            inside = True
            continue
        if inside:
            if line.startswith("func "):
                break
            out.append(line)
    assert out, "func %s not found in AIController.gd" % name
    return "\n".join(out)


def strip_comments(text):
    return "\n".join(l.split("#")[0] for l in text.splitlines())


def main():
    src = AI.read_text(encoding="utf-8")
    code = strip_comments(src)

    # 1. every assignment to _punish_table is a dict, never null
    assigns = re.findall(r"_punish_table\s*=\s*(\S+)", code)
    assert assigns, "_punish_table never assigned -- cache gone?"
    for value in assigns:
        assert value == "{}", (
            "_punish_table assigned %r; must be {} -- it is read with .has(), "
            "and a method call on NIL kills the process in the release build" % value
        )

    # the reset has to happen per decision, i.e. inside make_move
    assert "_punish_table = {}" in strip_comments(body_of(src, "make_move")), \
        "_punish_table not reset in make_move -- stale moveset across decisions"

    # 2. coinflip filter trusts startup only for moves that actually hit.
    #    Build 43 moved get_best_move_v3's body into _v3_candidate_moves (a
    #    thin wrapper now does only the final random pick) so v4 can share it.
    best = strip_comments(body_of(src, "_v3_candidate_moves"))
    assert "safe_moves" in best, "force_defense filter missing from _v3_candidate_moves"
    guard = re.search(r"cand_info\.damage > 0 and cand_info\.startup <", best)
    assert guard, (
        "coinflip filter must gate on cand_info.damage > 0 before startup; "
        "without it _state_frame_data's startup-0 fallback lets movement pass"
    )

    # the table build applies the same rule
    table = strip_comments(body_of(src, "_punish_table_for"))
    assert "info.damage > 0" in table, \
        "_punish_table_for must skip states with no damaging hitbox"

    # 3 + 4. penalty is %HP-normalized and skipped mid-combo
    ev = strip_comments(body_of(src, "_eval_move_v3_body"))
    fire = re.search(r"if frame_advantage < 0 and not opponent_is_hit:", ev)
    assert fire, (
        "punish penalty must be gated on `frame_advantage < 0 and not "
        "opponent_is_hit` -- an opponent in our combo cannot punish"
    )
    assert re.search(r"punish_pct\s*=.*MAX_HEALTH", ev), \
        "punish damage must be normalized by MAX_HEALTH like the rest of the score"
    assert re.search(r"eval -= punish_pct \* PUNISH_RISK_WEIGHT", ev), \
        "penalty must apply the normalized value, not raw damage"

    # window argument exists, so the term is a gradient and not a cliff
    dmg_fn = strip_comments(body_of(src, "_best_available_punish_damage"))
    assert "startup <= window" in dmg_fn, (
        "_best_available_punish_damage must filter by the disadvantage window; "
        "without it -1 frame costs the same as -30"
    )
    assert re.search(r"_best_available_punish_damage\([^)]*-frame_advantage\)", ev), \
        "the disadvantage window passed must be -frame_advantage"

    # 5. the raw baseline engine stays raw -- it is the comparison control
    for untouched in ("get_best_move", "evaluate_button", "eval_move"):
        assert re.search(r"^func %s\(" % untouched, src, re.M), \
            "baseline func %s missing -- v1 must stay intact as the control" % untouched
    assert "PUNISH_RISK_WEIGHT" not in strip_comments(body_of(src, "eval_move")), \
        "punish risk leaked into the raw v1 engine; it is the untouched baseline"

    print("test_punish_risk: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
