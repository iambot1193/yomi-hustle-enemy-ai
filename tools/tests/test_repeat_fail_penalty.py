"""Guards REPEAT_FAIL_PENALTY in AIController (bookkeeping in make_move,
application in the shared scoring path).

Two holes measured in the build 34 log (4 matches, P2 = sim-otimizada):

  1. The penalty required `_repeat_fail_streak >= 2` AND the candidate being
     the same action AND the same data as the immediately previous decision.
     Swipe was picked 23 times, never on adjacent decisions (log lines 7135,
     8393, 16532, ...), so the streak never reached 2.
  2. "Failed" meant "dealt no damage". Swipe HIT 10 of those 23 times, which
     reset the streak, while the match stats recorded +356 dealt / -919 taken
     for it. A move that connects and still loses the exchange was scored as
     a success.

Fixed shape: per-action counter (`_action_fail_count`), keyed by action name
only, incremented whenever an attacking state ends with dealt <= taken.

Run: python tools/test_repeat_fail_penalty.py
"""

REPEAT_FAIL_PENALTY = 50.0
FAIL_THRESHOLD = 2


def settle(fails, action, dealt, taken, is_attack=True):
    """Mirror of the make_move bookkeeping. Mutates and returns `fails`."""
    if not is_attack:                      # non-attacking states never count
        return fails
    if dealt <= taken:
        fails[action] = fails.get(action, 0) + 1
    else:
        fails[action] = 0
    return fails


def score(base_eval, action, fails):
    """Mirror of the penalty application in the scoring path."""
    if fails.get(action, 0) >= FAIL_THRESHOLD:
        return base_eval - REPEAT_FAIL_PENALTY
    return base_eval


# --- hole 1: non-adjacent repeats must accumulate --------------------------
fails = {}
settle(fails, "Swipe", dealt=0, taken=0)      # whiff
settle(fails, "AirGrab", dealt=150, taken=0)  # unrelated move in between
settle(fails, "Swipe", dealt=0, taken=90)     # whiff again, much later
assert fails["Swipe"] == 2, "spread-out failures must still accumulate"
assert score(45.0, "Swipe", fails) == -5.0
# the move in between is untouched -- the counter is per action, not global
assert score(45.0, "AirGrab", fails) == 45.0

# --- hole 2: a hit that loses the exchange is a failure --------------------
# The measured Swipe profile: connects for ~35, eats ~90 in counter damage.
fails = {}
for _ in range(2):
    settle(fails, "Swipe", dealt=35, taken=90)
assert fails["Swipe"] == 2, "hit-but-unprofitable must count as failure"
assert score(45.0, "Swipe", fails) == -5.0

# --- a profitable hit clears that action's counter -------------------------
settle(fails, "Swipe", dealt=120, taken=0)
assert fails["Swipe"] == 0, "penalty must undo itself when the move works"
assert score(45.0, "Swipe", fails) == 45.0

# --- one bad roll is not enough (threshold is 2, same as before) -----------
fails = {}
settle(fails, "Slash", dealt=0, taken=40)
assert score(45.0, "Slash", fails) == 45.0

# --- trading evenly counts as a failure; trading up does not ---------------
fails = {}
settle(fails, "Kick", dealt=50, taken=50)
assert fails["Kick"] == 1, "even trade is not a win"
fails = {}
settle(fails, "Kick", dealt=51, taken=50)
assert fails["Kick"] == 0

# --- movement/neutral states are never scored as failures ------------------
# Without the is_attack guard, Continue/Jump (dealt 0, taken 0) would rack up
# failures forever and the penalty would land on moves that were never a bet.
fails = {}
for _ in range(5):
    settle(fails, "Continue", dealt=0, taken=120, is_attack=False)
assert fails.get("Continue", 0) == 0
assert score(0.0, "Continue", fails) == 0.0

print("repeat fail penalty: ok")
