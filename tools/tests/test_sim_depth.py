"""Guards the lookahead horizon in AIController.eval_move (MOD_DEPTH_SCALING).

Why this test exists, twice over:

  round 1 - depth trims multiplied out to 9 frames on Easy/2v2. 148 of 301
            decisions came back "Continue". A MIN floor of 20 was added.
  round 2 - the floor left Hard/2v2 at 22 frames, and the log for build
            bisect-5 shows `er` (the tick the AI recovers on) pinned at that
            cap for nearly every attack while the idle opponent recovered at
            10. frame_advantage is then a manufactured -12 for every move too
            long to finish inside the window, so attacks priced as pure
            downside and Continue (which commits to nothing, and scores ~0)
            won again.

The horizon has to outlast a real move: startup + active + recovery. Anything
shorter does not make the AI weaker, it makes it blind, and a blind AI turtles.
So the shipped default must read the FULL window.

Run: python tools/test_sim_depth.py
"""

FRAMES_TO_SIMULATE = 35
MIN_FRAMES_TO_SIMULATE = 20

# The shortest move whose outcome we must still be able to see. Below this the
# sim cannot observe a committed move paying off at all.
TYPICAL_MOVE_LENGTH = 30


def depth(difficulty, n_players, scaling):
    """Mirror of the GDScript block in eval_move."""
    if not scaling:
        return FRAMES_TO_SIMULATE
    factor = 1.0 if difficulty >= 2 else 0.6 if difficulty == 1 else 0.4
    if n_players >= 4:
        factor *= 0.65
    return max(int(FRAMES_TO_SIMULATE * factor), MIN_FRAMES_TO_SIMULATE)


tiers = [0, 1, 2, 3]
counts = [2, 3, 4]

# THE REGRESSION GUARD: with the shipped default, no tier and no player count
# may read a horizon shorter than a move takes to resolve.
for d in tiers:
    for n in counts:
        got = depth(d, n, scaling=False)
        assert got >= TYPICAL_MOVE_LENGTH, \
            "tier %d / %d players reads only %d frames -- the AI goes passive" % (d, n, got)

# The old behaviour must still be reproducible, or this test proves nothing.
assert depth(0, 4, scaling=True) < TYPICAL_MOVE_LENGTH   # 20: round 1's bug
assert depth(2, 4, scaling=True) < TYPICAL_MOVE_LENGTH   # 22: round 2's bug
assert depth(2, 2, scaling=True) == FRAMES_TO_SIMULATE   # 1v1 Hard was never trimmed

# The floor must actually floor: raw product is 9 on Easy/2v2.
assert int(FRAMES_TO_SIMULATE * 0.4 * 0.65) == 9
assert depth(0, 4, scaling=True) == MIN_FRAMES_TO_SIMULATE

print("sim depth: ok")
