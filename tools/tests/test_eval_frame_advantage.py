"""Mirrors the frame-advantage scoring slice of AIController.eval_move.

Two bugs fixed together:
1. frame_advantage_modifier was computed with a distance-based damping and then
   never used -- the eval formula multiplied by the raw, undamped constant.
2. Below Hard difficulty the ghost opponent never gets a real read (stays
   "Continue" the whole simulation), so it's "ready" at tick 1 always. Any
   committed move with real recovery then reads as a huge, fake frame penalty
   against an opponent who paid nothing. Damped the same way as the existing
   distance_closed<50 case.
"""

FRAME_ADVANTAGE_MODIFIER = 20
DAMAGE_MODIFIER = 1


def eval_score(frame_advantage, damage, distance_closed, opponent_action, fixed):
    modifier = FRAME_ADVANTAGE_MODIFIER
    if fixed:
        if distance_closed < 50 or opponent_action == "Continue":
            modifier /= 10.0
    # pre-fix: modifier computed but discarded, raw constant used regardless
    used_modifier = modifier if fixed else FRAME_ADVANTAGE_MODIFIER
    return frame_advantage * used_modifier + damage * DAMAGE_MODIFIER


def main():
    # a real attack against an idling ghost opponent: opponent "ready" at tick 1,
    # evaluee ready only after ~18 ticks of startup+recovery, connects for 60 dmg,
    # doesn't close distance (already close: distance_closed < 50)
    attack = dict(frame_advantage=1 - 18, damage=60, distance_closed=10,
                  opponent_action="Continue")
    continue_move = dict(frame_advantage=0, damage=0, distance_closed=0,
                          opponent_action="Continue")

    pre_attack = eval_score(fixed=False, **attack)
    pre_continue = eval_score(fixed=False, **continue_move)
    assert pre_attack < pre_continue, (
        "pre-fix should reproduce the bug: attack loses to Continue (%s < %s is False)"
        % (pre_attack, pre_continue))

    post_attack = eval_score(fixed=True, **attack)
    post_continue = eval_score(fixed=True, **continue_move)
    assert post_attack > post_continue, (
        "post-fix: a connecting attack must beat standing still (%s > %s is False)"
        % (post_attack, post_continue))

    # Hard/Boss with a genuine opponent read (opponent_action != "Continue") and
    # far apart (distance_closed >= 50): undamped, unchanged behavior
    read_attack = dict(frame_advantage=-2, damage=30, distance_closed=80,
                        opponent_action="ParryHigh")
    assert eval_score(fixed=True, **read_attack) == eval_score(fixed=False, **read_attack), (
        "a real opponent read at range should be untouched by the fix")

    print("eval frame-advantage fix: ok")


if __name__ == "__main__":
    main()
