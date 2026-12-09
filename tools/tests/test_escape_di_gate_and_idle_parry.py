"""Build 42: the escape-DI gate direction, and defense that fires with no threat.

Both come from ESTADO_ATUAL's open-error list plus the build-40 match data.

1. `combo_count` counts the combo a fighter is DEALING -- eval_move_v3 reads it
   that way (`evaluee_is_hit = opponent.combo_count > 0`). So the escape-DI gate
   in make_move, written as `target_player.combo_count > 0`, meant "I am
   comboing", the exact opposite of "I am being comboed". Measured on build 34:
   0 of 124 decisions in a Hurt* state passed the gate, and 61 of 216 neutral
   decisions paid three extra simulations for nothing (open error #2).

   The raw v1 engine keeps the old condition on purpose -- it is the comparison
   control, and the user's standing rule is not to improve it.

2. Build 40: `ParryHigh` 15 uses, 10 with zero damage taken in the window --
   parry against nothing. The fix drops purely defensive candidates from a
   leeway TIE when nothing threatens, which is the same coinflip mechanism that
   already got Burst and Continue fixed. It must never fire while being comboed
   (there, defending is escaping) and must never empty the list.

Structural test on the source, same style as the other tools/test_*.py here.
"""

import re
import sys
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
    return "\n".join(out)


def strip_comments(text):
    return "\n".join(l.split("#")[0] for l in text.splitlines())


def main():
    src = AI.read_text(encoding="utf-8")
    make = strip_comments(body_of(src, "make_move"))

    # 1. the gate reads "opponent is comboing" for v3, keeps the old read for v1
    gate = re.search(
        r"var being_comboed = \(target_player\.opponent\.combo_count > 0\) if optimized "
        r"else \(target_player\.combo_count > 0\)", make)
    assert gate, (
        "escape-DI gate must be being_comboed = opponent.combo_count > 0 for the "
        "optimized seat only; target_player.combo_count is 'I am comboing', the "
        "inverted read that made the gate never fire in hitstun"
    )
    # 2026-08-18: gate widened on the optimized seat to also fire on predicted/
    # committed threat, not just "already being combo'd" -- in_attack_range
    # must itself be gated by `optimized` so the raw v1 control is untouched.
    assert re.search(
        r"var in_attack_range = optimized and \(", make), (
        "in_attack_range must be gated by `optimized` -- v1 is the comparison "
        "control and must not gain the widened trigger"
    )
    assert re.search(
        r"if being_comboed or in_attack_range:\s*\n\s*var escape = _best_escape_di\(", make), \
        "the escape-DI call must sit behind being_comboed OR in_attack_range"

    # 2. idle-defense pruning in v3, with all three guards. Build 43 moved
    #    get_best_move_v3's whole body into _v3_candidate_moves (a thin wrapper
    #    now does only the final random pick) so v4 can share it -- the patch
    #    lives here now, unchanged.
    best = strip_comments(body_of(src, "_v3_candidate_moves"))
    prune = re.search(
        r"if not force_defense and moves\.size\(\) > 1 and not threatened "
        r"and opponent\.combo_count <= 0:", best)
    assert prune, (
        "idle-defense prune must require: no forced defense, an actual leeway "
        "tie (size>1), no threat at all, and not being comboed -- defending "
        "mid-combo IS the escape, that is what ESCAPE_WEIGHT pays for"
    )
    assert re.search(r"if not active_moves\.empty\(\):\s*\n\s*moves = active_moves", best), \
        "prune must never empty the candidate list"
    # it prunes by the same name-based helper the rest of the file uses, so
    # Burst (not named defensively) stays in the draw
    prune_body = best[prune.end():prune.end() + 400]
    assert "_is_defensive(m.action)" in prune_body, \
        "prune must filter with _is_defensive, so Burst/DefensiveBurst stay in"

    # 3. `threatened` is the OR of reactive and predicted -- the whole point of
    #    using it here instead of reactive_threat.confirmed (dead filter, §28.3).
    #    Build 43 moved the header out of get_best_move_v3 into _decision_ctx so
    #    v4 can build it for both seats; the fact under test is unchanged.
    ctx = strip_comments(body_of(src, "_decision_ctx"))
    assert re.search(
        r"\"threatened\": reactive_threat\.threatened \\\s*\n\s*or _predicted_attack_threat\(",
        ctx), "threatened must stay reactive OR predicted for the prune to be live"
    assert "threatened = ctx.threatened" in best, \
        "_v3_candidate_moves must read the same threatened the ctx computed"

    # 4. the raw v1 engine stays the untouched control
    v1 = strip_comments(body_of(src, "get_best_move"))
    assert "active_moves" not in v1, \
        "idle-defense prune leaked into the raw v1 engine; it is the baseline"

    print("test_escape_di_gate_and_idle_parry: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
