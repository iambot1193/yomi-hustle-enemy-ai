"""Why fast_copy_to's ghost-player guard had to stop using Dictionary.has().

Four full crash dumps, one signature: NIL.update_data(). GDScript's has() asks
"is this key present", not "is there an object there" -- a key mapped to null
passes it, and the very next line calls a method on NIL, which this Godot build
turns into a process kill rather than a script error.

Mirrors the guard shapes, not the engine: has() is Python's `in`,
is_instance_valid(x) is "x is not None" (freed objects can't be modelled here,
but the null case is the one that crashed).
"""


def old_guard(players, index):
    """if not game.players.has(index): continue"""
    return index in players


def new_guard(players, index):
    """if not is_instance_valid(game.players.get(index)): continue"""
    return players.get(index) is not None


def main():
    # the ghost as MultiHustle can leave it: key present, value null
    ghost = {1: "fighter1", 2: None, 3: "fighter3"}

    # the bug: the old guard waves the null through, so gf.update_data() ran on NIL
    assert old_guard(ghost, 2), "test is vacuous -- has() must accept the null key"
    assert ghost[2] is None, "index 2 must hold null for this to reproduce"

    # the fix: only a real object gets past
    assert not new_guard(ghost, 2), "null player must not pass the new guard"

    # and nothing else changed: real fighters still pass, missing keys still skip
    for index in (1, 3):
        assert old_guard(ghost, index) and new_guard(ghost, index), (
            "index %d is a live fighter and must pass both guards" % index)
    for index in (4, 99):
        assert not old_guard(ghost, index) and not new_guard(ghost, index), (
            "index %d is absent and must fail both guards" % index)

    print("players null guard: ok")


if __name__ == "__main__":
    main()
