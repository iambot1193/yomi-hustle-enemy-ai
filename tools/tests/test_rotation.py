"""Mirrors the candidate-list rotation in AIController._candidate_buttons.

Godot 3.5 Array.slice(begin, end) is INCLUSIVE of end, unlike Python. Getting
that wrong silently drops or duplicates a move, which is invisible in play --
the AI just never considers some button and nobody can tell why.

Why this exists: measured 11 candidates per decision (up to 26) with only 8.4
priced before the clock cuts the search -- 32% of decisions truncated, and the
sim-depth floor pushes that higher. Without rotation the cut always drops the
same tail.
"""


def godot_slice(a, begin, end):
    """Godot 3.5 Array.slice: end is inclusive."""
    return a[begin:end + 1]


def rotate(out, cand_offset):
    """The GDScript, transcribed:

        if out.size() > 1:
            var k = _cand_offset % out.size()
            if k > 0:
                out = out.slice(k, out.size() - 1) + out.slice(0, k - 1)
    """
    if len(out) > 1:
        k = cand_offset % len(out)
        if k > 0:
            out = godot_slice(out, k, len(out) - 1) + godot_slice(out, 0, k - 1)
    return out


def main():
    # a real candidate list from the log, AI 4 (17 of 60 buttons)
    base = ["ParryHigh", "Roll", "Telekinesis", "FlameWave", "Liftoff",
            "MagicMissile", "Gust", "WindForce", "VileClutch", "ConfusingTouch",
            "Wait", "DashForward", "DashBackward", "Jump", "ChargeDash",
            "SuperJump", "Continue"]
    n = len(base)

    # every rotation is a permutation: nothing lost, nothing duplicated
    for off in range(n * 3):
        r = rotate(list(base), off)
        assert len(r) == n, "offset %d changed length: %d != %d" % (off, len(r), n)
        assert sorted(r) == sorted(base), "offset %d lost/duped a move: %s" % (off, r)

    # rotation is the one we mean: offset k starts the list at element k
    for off in range(n):
        assert rotate(list(base), off)[0] == base[off % n], "offset %d started wrong" % off

    # the point: at the measured budget every move is reached within n turns,
    # instead of the tail never being priced at all
    budget = 8  # evals/decision measured in build 26
    seen = set()
    for turn in range(n):
        seen.update(rotate(list(base), turn + 1)[:budget])
    assert seen == set(base), "never evaluated in %d turns: %s" % (n, set(base) - seen)

    # a fixed prefix (the old behaviour) provably cannot do that
    assert set(base[:budget]) != set(base), "test is vacuous -- budget covers the list"

    # degenerate sizes must not crash or reorder
    assert rotate([], 5) == []
    assert rotate(["only"], 5) == ["only"]

    print("rotation: ok")


if __name__ == "__main__":
    main()
