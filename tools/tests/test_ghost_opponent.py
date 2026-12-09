"""Why the ghost's opponent wiring had to become total.

BaseChar.add_penalty does `obj_local_center(opponent)`, and BaseObj's
obj_local_center calls `obj.update_data()` before touching obj any other way.
On a NIL opponent that is a process kill, not a script error -- and sadness
penalties fire on every whiffed move, so a ghost fighter left without an
opponent takes the match down within a few simulated ticks.

The old loop skipped the assignment when the intended opponent was missing,
which is precisely the case that leaves the NIL in place.
"""


def valid(x):
    """is_instance_valid, as far as this model goes."""
    return x is not None


def wire_old(real, ghost):
    """if not valid(...): continue  -- leaves whatever was there."""
    for index in real:
        if not valid(ghost.get(index)):
            continue
        want = ghost.get(real[index]["opponent"])
        if not valid(want):
            continue
        ghost[index]["opponent"] = want["id"]
    return ghost


def wire_new(real, ghost):
    """total: any ghost fighter beats NIL."""
    for index in real:
        gf = ghost.get(index)
        if not valid(gf):
            continue
        want = ghost.get(real[index]["opponent"])
        if valid(want):
            gf["opponent"] = want["id"]
        elif not valid(gf["opponent"]):
            for oid, other in ghost.items():
                if valid(other) and other is not gf:
                    gf["opponent"] = other["id"]
                    break
    return ghost


def fresh_ghost():
    # P2 failed to build; P1 and P3 are fresh, so their opponent is still unset
    return {
        1: {"id": 1, "opponent": None},
        2: None,
        3: {"id": 3, "opponent": None},
    }


def main():
    # the real match: P1 and P3 both fight P2, P2 fights P1
    real = {1: {"opponent": 2}, 2: {"opponent": 1}, 3: {"opponent": 2}}

    # the bug: P2 is missing from the ghost, so nobody gets wired and the
    # null opponent survives into the simulation
    old = wire_old(real, fresh_ghost())
    assert old[1]["opponent"] is None, "test is vacuous -- old wiring must leave the null"

    # the fix: no live ghost fighter is left without an opponent
    new = wire_new(real, fresh_ghost())
    for index, gf in new.items():
        if gf is None:
            continue
        assert valid(gf["opponent"]), "P%d left with a null opponent" % index
        assert gf["opponent"] != gf["id"], "P%d ended up as its own opponent" % index

    # and when the intended opponent IS present, it still wins over the fallback
    full = {1: {"id": 1, "opponent": None}, 2: {"id": 2, "opponent": None},
            3: {"id": 3, "opponent": None}}
    wired = wire_new(real, full)
    assert wired[1]["opponent"] == 2 and wired[3]["opponent"] == 2, (
        "the real opponent must be preferred: %s" % wired)
    assert wired[2]["opponent"] == 1, "P2 must still face P1: %s" % wired

    print("ghost opponent wiring: ok")


if __name__ == "__main__":
    main()
