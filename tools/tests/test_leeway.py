"""Guards the leeway fix in AIController.gd (_decision_step / get_best_move).

The move pool is built by comparing a candidate's eval against the running best.
The window was `best * leeway`, which goes NEGATIVE once best is negative — and
best starts at -999999 and stays negative whenever every option is bad. That made
the replace-test always true and the append-test always false, so the pool held
exactly one move and _pick_move had nothing to choose between. Easy's 0.8 leeway,
whose whole job is picking loosely among mediocre (= negative) moves, did nothing.

Run: python tools/test_leeway.py
"""


def pool(evals, leeway, scale):
    """Mirror of the GDScript loop. `scale` is the old (best) or new (abs) window."""
    best, moves = -999999, []
    for e in evals:
        if best < e:
            if abs(best - e) >= scale(best) * leeway:
                moves = [e]
            best = e
        elif abs(best - e) <= scale(best) * leeway:
            moves.append(e)
    return moves


old = lambda b: b
new = abs

# Easy (0.8) among mediocre moves — the case the leeway exists for.
mediocre = [-100, -105, -95, -110, -98]
assert len(pool(mediocre, 0.8, old)) == 1, "old behaviour changed; test is stale"
assert len(pool(mediocre, 0.8, new)) > 1, "negative evals must still pool for variety"

# Positive evals already worked; the fix must not disturb them.
positive = [100, 105, 95, 110, 98]
assert pool(positive, 0.8, old) == pool(positive, 0.8, new)

# Boss (0.01) must stay near-deterministic whatever the sign.
assert len(pool(mediocre, 0.01, new)) == 1
assert len(pool(positive, 0.01, new)) == 1

# A single candidate always yields exactly that candidate.
assert pool([-42], 0.8, new) == [-42]

print("leeway: ok")
