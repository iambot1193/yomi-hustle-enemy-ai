"""Guards MOD_MOVE_VARIETY in AIController.get_best_move / make_move.

The bug: the search is one ply deep, stateless, and above Easy the leeway is
0.01 ("always play the single best move"). A repeating position therefore
produces a repeating move forever. Caught in the build modular-1-sync log:

    AI 3 ... AirDash2(11) AirDash2(11) AirDash2(11) ...

11 legal options each turn, same pick three turns running. Note this is NOT a
scoring error -- the score repeated because the situation repeated -- so it
survives any amount of reweighting or rewriting the search. Only memory of our
own recent moves fixes it.

Run: python tools/test_move_variety.py
"""

REPEAT_PENALTY = 25.0
REPEAT_MEMORY = 3


def choose(evals, recent, variety):
    """Mirror of the penalty + argmax. `evals` is {move: base_eval}."""
    best, best_move = None, None
    for move in evals:                     # insertion order = candidate order
        e = evals[move]
        if variety:
            e -= REPEAT_PENALTY * sum(1 for m in recent if m == move)
        if best is None or e > best:
            best, best_move = e, move
    return best_move


def play(evals, turns, variety, cand_total=2):
    """Run N turns, feeding each pick back into memory as make_move does."""
    recent, out = [], []
    for _ in range(turns):
        pick = choose(evals, recent, variety)
        out.append(pick)
        if variety and cand_total > 1:     # forced picks are not recorded
            recent.append(pick)
            del recent[:-REPEAT_MEMORY]
    return out


# The measured case: one move is best by a small margin. Without variety it is
# played forever; with variety the AI rotates instead of looping.
close = {"AirDash2": 40.0, "UpwardSwipeAir": 30.0, "Fall": 28.0}
assert play(close, 4, variety=False) == ["AirDash2"] * 4, "old behaviour changed; test is stale"
assert len(set(play(close, 4, variety=True))) > 1, "must not repeat one move every turn"

# A genuinely dominant move must survive the scratch and still be played -- the
# penalty is a tie-breaker, not a ban.
dominant = {"Kill": 500.0, "Whiff": -20.0}
assert play(dominant, 4, variety=True) == ["Kill"] * 4

# A-B-A-B is a loop too, and REPEAT_MEMORY 3 has to see far enough to break it.
two = {"A": 40.0, "B": 39.0, "C": 20.0}
assert "C" in play(two, 6, variety=True)

# Forced turns (one legal button) must not be recorded: otherwise a stretch of
# hitstun fills the memory with Continue and the penalty lands on the one move
# that was never a choice.
forced = play({"Continue": 0.0}, 5, variety=True, cand_total=1)
assert forced == ["Continue"] * 5

# With only one candidate the penalty cannot change the outcome either way.
assert choose({"Continue": 0.0}, ["Continue"] * 3, variety=True) == "Continue"

print("move variety: ok")
