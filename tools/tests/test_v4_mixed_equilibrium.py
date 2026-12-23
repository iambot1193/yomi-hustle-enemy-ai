"""Build 43: the v4 decision rule -- the turn solved as a simultaneous game.

YOMI Hustle is simultaneous: both sides commit without seeing the other. v1 and
v3 treat it as an alternating turn -- predict the opponent's single best move,
then best-respond to it. Best-response to a point prediction is exploitable by
construction (rock-paper-scissors cycles and never settles), and every fix since
build 37 has been a patch on the LEEWAY DRAW, which is an arbitrary tie-break.

v4 keeps eval_move_v3 untouched and replaces only the FINAL step of v3's own
decision rule: get_best_move_v3's whole body (buckets, force_defense, idle-
defense prune, Burst coinflip -- everything) runs unchanged, on both seats, via
the shared `_v3_candidate_moves`. Only the last line changes: instead of a
random pick among whatever survived v3's leeway filtering, v4 builds the payoff
matrix between our surviving candidates and the opponent's, solves it with
regret matching, and samples from the equilibrium mixed strategy. User's
explicit call (2026-08-06) after an earlier top-K design that skipped v3's
three leeway patches -- this version inherits all of them.

Two halves here:
  * numeric -- the solver itself, ported 1:1 from _v4_solve_mixed, checked on
    matrices whose equilibrium is known by hand (RPS => uniform, dominance =>
    pure). This is the part that is actually easy to get silently wrong.
  * structural -- the wiring in the .gd, same style as the other tools/test_*.py.
"""

import re
import sys
from pathlib import Path

AI = Path(r"D:\dev\yomi hustle\mods\EnemyAI\AIController.gd")

ITERS = 200  # must match V4_REGRET_ITERS


EPS = 1e-9  # must match V4_REGRET_EPS
LETHAL = -1000.0  # must match V4_LETHAL


def strategy(regret):
    """Positive part normalized; uniform while nobody regrets anything."""
    total = sum(r for r in regret if r > EPS)
    if total > EPS:
        return [(r if r > EPS else 0.0) / total for r in regret]
    return [1.0 / len(regret)] * len(regret)


def solve_mixed(m, iters=ITERS):
    """Port of _v4_solve_mixed: regret matching in self-play, zero sum."""
    n = len(m)
    if n == 0:
        return []
    if n == 1:
        return [1.0]
    k = len(m[0])
    m = [[max(v, LETHAL) for v in row] for row in m]
    mean = sum(sum(row) for row in m) / float(n * k)
    m = [[v - mean for v in row] for row in m]
    regret_row = [0.0] * n
    regret_col = [0.0] * k
    sum_row = [0.0] * n
    for _ in range(iters):
        p = strategy(regret_row)
        q = strategy(regret_col)
        for i in range(n):
            sum_row[i] += p[i]
        u_row = [sum(m[i][j] * q[j] for j in range(k)) for i in range(n)]
        ev_row = sum(p[i] * u_row[i] for i in range(n))
        for i in range(n):
            regret_row[i] += u_row[i] - ev_row
        u_col = [sum(-m[i][j] * p[i] for i in range(n)) for j in range(k)]
        ev_col = sum(q[j] * u_col[j] for j in range(k))
        for j in range(k):
            regret_col[j] += u_col[j] - ev_col
    total = sum(sum_row)
    return [s / total if total > 0 else 1.0 / n for s in sum_row]


def numeric():
    # 1. rock-paper-scissors: the one game where best-response provably cycles
    #    forever and only a mixed strategy is stable. Equilibrium is uniform.
    rps = [[0, -1, 1],
           [1, 0, -1],
           [-1, 1, 0]]
    p = solve_mixed(rps)
    for x in p:
        assert abs(x - 1.0 / 3) < 0.05, "RPS equilibrium must be ~uniform, got %s" % p

    # 2. a dominated row must get ~no weight: mixing is not the goal, it is what
    #    the matrix asks for. When one option is simply better, v4 must be as
    #    sharp as the argmax it replaces.
    dominant = [[10, 10, 10],
                [0, 0, 0]]
    p = solve_mixed(dominant)
    assert p[0] > 0.95, "a dominating row must take almost all the weight, got %s" % p

    # 3. scale invariance: eval_move_v3's scale has no meaning of its own, so
    #    adding a constant to the whole matrix (or to a whole column) must not
    #    move the solution. If this breaks, the mixture silently depends on how
    #    big the score numbers happen to be that turn.
    shifted = [[v + 500 for v in row] for row in rps]
    a, b = solve_mixed(rps), solve_mixed(shifted)
    for x, y in zip(a, b):
        assert abs(x - y) < 1e-9, "adding a constant changed the mixture: %s vs %s" % (a, b)
    # (a per-COLUMN constant is NOT invariant, and must not be: making one of
    # his options uniformly worse for him means he stops playing it, which
    # legitimately changes our mixture. Checked here so nobody "fixes" it.)
    col_shift = [[v + (100 if j == 1 else 0) for j, v in enumerate(row)] for row in rps]
    c = solve_mixed(col_shift)
    assert c[2] < 0.05, (
        "column 1 became terrible for him, so he abandons it and our answer to "
        "it (row 2) must lose weight; got %s" % c)

    # 4. probabilities, not scores: must sum to 1 and never go negative, or
    #    _v4_sample walks off the end of the list.
    for m in (rps, dominant, [[-5, -900], [-900, -5]]):
        p = solve_mixed(m)
        assert abs(sum(p) - 1.0) < 1e-9, "mixture must sum to 1: %s" % p
        assert all(x >= 0 for x in p), "no negative probability: %s" % p

    # 5. (§95) one lethal cell (-999999) must not blind the solver to the other rows.
    #    Real matrix, build 130: without the floor row 0 (+267 everywhere) got 0.56
    #    and the all-zero row got 0.44.
    p = solve_mixed([[267.2, 267.2, 267.2], [94, -999999, 94], [0, 0, 0]])
    assert p[0] > 0.95, "lethal cell poisoned the mixture: %s" % p

    print("  numeric: OK (RPS uniform, dominance pure, scale invariant, lethal cell)")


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


def structural():
    src = AI.read_text(encoding="utf-8")

    # the iteration count in the source must match the one this file just tested
    iters = re.search(r"export var V4_REGRET_ITERS = (\d+)", src)
    assert iters and int(iters.group(1)) == ITERS, \
        "V4_REGRET_ITERS changed; re-check the numeric assertions above against it"

    lethal = re.search(r"const V4_LETHAL = (-[\d.]+)", src)
    assert lethal and float(lethal.group(1)) == LETHAL, "V4_LETHAL changed; re-check case 5"

    solve = strip_comments(body_of(src, "_v4_solve_mixed"))
    assert solve.count("max(m[i][j], V4_LETHAL)") == 2, "floor must apply to the mean AND to the cells"
    # the average strategy is the one that converges, never the last iterate --
    # the classic way to get regret matching subtly wrong
    assert "sum_row[i] += p[i]" in solve, \
        "must accumulate the AVERAGE strategy; the last iterate does not converge"
    assert re.search(r"u \+= -m\[i\]\[j\] \* p\[i\]", solve), \
        "opponent payoff must be -M (zero sum) or both sides maximize the same thing"

    strat = strip_comments(body_of(src, "_v4_strategy"))
    assert "1.0 / regret.size()" in strat, \
        "with no positive regret the strategy must fall back to uniform, not to zeros"

    sample = strip_comments(body_of(src, "_v4_sample"))
    assert "target_player.randi_range" in sample and "randf" not in sample, \
        "sampling must use the game's deterministic RNG or replay desyncs"

    # ------------------------------------------------------------------
    # user's explicit design (2026-08-06): v4 is the WHOLE v3 body, matrix
    # only replaces the final random pick. Verify that literally: get_best_move_v3
    # must be a thin wrapper around _v3_candidate_moves (so behavior for
    # existing v1/v3 callers is byte-identical to before the refactor), and
    # _v3_candidate_moves must still contain the three leeway-draw patches --
    # v4 inherits them because it calls the SAME function, not a stripped copy.
    # ------------------------------------------------------------------
    v3_wrapper = strip_comments(body_of(src, "get_best_move_v3"))
    assert re.search(r"var moves = _v3_candidate_moves\(", v3_wrapper), \
        "get_best_move_v3 must delegate candidate generation to _v3_candidate_moves"
    assert "randi_range" in v3_wrapper, \
        "get_best_move_v3 must still do its own random pick over the returned moves"

    candidates = strip_comments(body_of(src, "_v3_candidate_moves"))
    for patched in ("force_defense", "active_moves", "randomise_burst"):
        assert patched in candidates, (
            "%s must stay inside _v3_candidate_moves -- the user's build-43 "
            "redesign has v4 inherit ALL of v3's leeway patches by sharing this "
            "function, not by skipping them" % patched
        )
    assert "return moves" in candidates, \
        "_v3_candidate_moves must return the list, not collapse it with a pick"

    # v4 must not re-implement any of those patches itself -- it reaches them
    # only by calling the shared candidate function, never duplicates the logic.
    # "randomise_burst" itself is excluded: it legitimately shows up as a
    # pass-through parameter name in _v4_menu/_v4_decide, only the two LOCAL
    # variables the patches build (force_defense, active_moves) would prove a
    # reimplementation.
    decide = strip_comments(body_of(src, "_v4_decide"))
    menu = strip_comments(body_of(src, "_v4_menu"))
    for patched in ("force_defense", "active_moves"):
        assert patched not in decide and patched not in menu, (
            "%s duplicated outside _v3_candidate_moves -- v4 must reach v3's "
            "patches by calling the shared function, never reimplement them" % patched
        )
    assert "_v3_candidate_moves(" in menu, \
        "_v4_menu must call the shared v3 candidate pipeline, not a separate top-K"

    # the escape-DI gate fixed in build 42 must survive in v4, with the same read
    assert "target_player.opponent.combo_count > 0" in decide, \
        "v4 must keep the corrected 'I am being comboed' read for the escape DI"
    # no candidates left => same fallback as v3, never a free untested Continue
    assert "_best_escape_di" in decide, "v4 must keep the v3 empty-list fallback"

    # Build 49 (2026-10-30): the opponent-menu gate and limit_by_difficulty NO
    # LONGER mirror make_move. Both were bugs copied from it, measured by the
    # observer on build 48: `opponent.combo_count > 0` means HE is comboing US
    # (same reading as §27 #2), so his follow-ups were predicted as Continue; and
    # limit_by_difficulty=true at Medium kept only type-1 moves, which are cut at
    # dist > 200 -- far away, 52/52 opponent menus came out [Continue]. Stuck for
    # real = HIM inside OUR combo with no burst. make_move keeps the old gate.
    assert "var opp_stuck = target_player.combo_count > 0 and target_player.opponent.bursts_available <= 0" in decide
    assert "target_player.opponent.combo_count <= 0" not in decide,         "the inverted make_move gate must not come back into _v4_decide"
    # ponytail (2026-08-06): allow_leeway here must be a hardcoded `true`, NOT
    # make_move's own `difficulty>=2` (build-43 postmortem: that gate silently
    # disabled the matrix at difficulty<2). limit_by_difficulty is now false too.
    assert re.search(r"_v4_menu\(extra, opp_id, 0\.2, true, false, false", decide),         "opponent menu: allow_leeway true, limit_by_difficulty false"
    assert "difficulty>=2" not in decide, \
        "difficulty-gated allow_leeway must not appear anywhere in _v4_decide"
    assert '0.5 if difficulty == 0 else 0.15 if difficulty == 1 else 0.01' in decide, \
        "v4 must use the same self_leeway formula as make_move"
    assert re.search(r"_v4_menu\(extra, id, self_leeway, true, false, true", decide), \
        "self menu must use the same leeway/difficulty args make_move's own " \
        "self-move call uses"

    # trivial case: nothing to mix on either side degrades to the same single
    # candidate an argmax would give, without paying for a 1x1 solve
    assert re.search(r"my_moves\.size\(\) == 1 or opp_moves\.size\(\) == 1", decide), \
        "a 1-candidate side must short-circuit instead of solving a degenerate matrix"

    matrix = strip_comments(body_of(src, "_v4_payoff_matrix"))
    # column 0 is opp_moves[0], the exact opponent move used to compute
    # my_moves in the first place -- same deterministic call, reusing it is free.
    assert re.search(r"if j == 0:\s*\n\s*row\.append\(my_moves\[i\]\.eval\)", matrix), \
        "column 0 must reuse the eval already computed against opp_moves[0], not re-simulate"
    assert re.search(r"if _clock_ms\(\) > deadline_ms:\s*\n\s*row\.append\(my_moves\[i\]\.eval\)", matrix), \
        "on budget overrun the cell must fall back to the column-0 value; a hole reads as 0 and distorts the equilibrium"

    # dead code check: the old top-K design must be fully gone
    for gone in ("V4_MATRIX_K", "_v4_top_k", "_v4_refine", "_v4_sort_desc"):
        assert gone not in src, "%s is dead code from the pre-redesign top-K approach" % gone

    # the seat's engine lands in the jsonl, so a v3 build and a v4 build can be
    # told apart later without guessing from _BUILD_TAG
    cfg = strip_comments(body_of(src, "get_score_config"))
    assert 'cfg["engine"]' in cfg, "the engine tag must reach enemyai_stats.jsonl"

    print("  structural: OK")


def main():
    numeric()
    structural()
    print("test_v4_mixed_equilibrium: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
