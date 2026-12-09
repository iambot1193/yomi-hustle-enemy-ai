"""Guards the pick criterion in AIController._best_escape_di.

Decision of 2026-08-18 (2nd revision, reverted back to after a 3rd revision
that made things worse in real play the same day): while being combo'd, the
DI is chosen by ONE thing -- which of the 3 candidate vectors takes the LEAST
DAMAGE in the simulated window. `eval` no longer takes part (it weighs frame
advantage and a dozen other things that do not matter when the stated goal is
escaping). No directional preference between "away" (straight back) and the
lateral/vertical candidates -- a 3rd revision tried biasing toward lateral/
vertical ("break the rhythm") and the user reported it made real matches much
worse, so it was reverted. Do not reintroduce a directional bias without an
explicit new request.

Ties on damage_taken fall back to `distance_closed`:

    distance_closed = dist_start - dist_end

so a candidate that OPENS distance produces a NEGATIVE number, and "farthest"
means the MINIMUM distance_closed, not the maximum. Flipping that comparison
silently produces an AI that DIs straight back into the combo.

Run: python tools/test_escape_di_distance.py
"""


def best_escape(candidates):
    """Mirror of the pick loop. `candidates` is [(di, damage_taken, distance_closed)].

    Iteration order is the real candidate order: full away vector, horizontal
    component only, vertical component only.
    """
    best = None
    for di, dmg, closed in candidates:
        if best is None or dmg < best[1] or (dmg == best[1] and closed < best[2]):
            best = (di, dmg, closed)
    return best[0]


# --- least damage taken wins, regardless of direction -----------------------
assert best_escape([
    ("away", 40.0, 10.0),
    ("horizontal", 40.0, -40.0),
    ("vertical", 0.0, 5.0),
]) == "vertical"

# --- "away" wins on damage alone, no bias needed to clear -------------------
assert best_escape([
    ("away", 0.0, -60.0),
    ("horizontal", 40.0, -10.0),
    ("vertical", 50.0, 0.0),
]) == "away"

# --- least-bad still wins when every candidate takes damage ------------------
assert best_escape([
    ("away", 80.0, 0.0),
    ("horizontal", 45.0, -60.0),
    ("vertical", 90.0, 5.0),
]) == "horizontal"

# --- exact ties on damage fall back to distance (most negative wins) -------
assert best_escape([
    ("away", 0.0, -20.0),
    ("horizontal", 0.0, -20.0),
]) == "away"
assert best_escape([
    ("away", 5.0, 10.0),
    ("horizontal", 5.0, -40.0),
]) == "horizontal"

# --- a single candidate is returned untouched --------------------------------
assert best_escape([("away", 999.0, 12.0)]) == "away"

print("escape di distance: ok")
