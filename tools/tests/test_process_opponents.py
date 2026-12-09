"""Why process_opponents needed an override, after wiring opponents at resync
had already failed to stop the crash.

MultiHustle/game.gd:1376 runs every tick, ghost included:

    player.opponent = players[current_opponent_indicies[index]]

A Dictionary miss yields NIL in GDScript, so an index naming a player this game
does not have assigns a NULL opponent -- and it does so AFTER any repair done at
resync time, which is exactly why fixing it there changed nothing.

Downstream: BaseChar.add_penalty does obj_local_center(opponent) unguarded, and
BaseObj.obj_local_center's first act is opponent.update_data(). On NIL that is a
process kill, not a script error.
"""


def valid(x):
    return x is not None


def mh_process_opponents(players, indices):
    """MultiHustle's version: unguarded lookup, so a missing id assigns null."""
    for index in players:
        if not valid(players[index]):
            continue
        players[index]["opponent"] = players.get(indices[index])  # NIL on a miss
    return players


def coop_process_opponents(players, indices):
    """Ours: call the base, then never leave a live fighter holding NIL."""
    mh_process_opponents(players, indices)
    for index in players:
        p = players[index]
        if not valid(p) or valid(p["opponent"]):
            continue
        for other in players.values():
            if valid(other) and other is not p:
                p["opponent"] = other
                break
    return players


def ghost():
    # a 2v2 ghost that failed to build P4
    return {
        1: {"id": 1, "opponent": "stale"},
        2: {"id": 2, "opponent": "stale"},
        3: {"id": 3, "opponent": "stale"},
    }


def main():
    # P3 was told to target P4 (a human retarget), but the ghost has no P4
    indices = {1: 2, 2: 1, 3: 4}

    # the bug: the tick-time assignment overwrites good state with NIL
    broken = mh_process_opponents(ghost(), indices)
    assert broken[3]["opponent"] is None, (
        "test is vacuous -- the base must produce the null")
    assert valid(broken[1]["opponent"]), "P1's index is present, must stay valid"

    # resync-time repair is not enough: a later tick re-breaks it
    repaired = ghost()
    repaired[3]["opponent"] = repaired[1]          # what the resync fix did
    assert mh_process_opponents(repaired, indices)[3]["opponent"] is None, (
        "the tick must be able to undo a resync-time repair -- that is the point")

    # the fix: after our override, nobody holds NIL, whatever the indices say
    fixed = coop_process_opponents(ghost(), indices)
    for index, p in fixed.items():
        assert valid(p["opponent"]), "P%d left holding NIL" % index
        assert p["opponent"] is not p, "P%d became its own opponent" % index

    # and a present index still wins over the fallback
    assert fixed[1]["opponent"]["id"] == 2, "P1 must still face P2: %s" % fixed[1]
    assert fixed[2]["opponent"]["id"] == 1, "P2 must still face P1: %s" % fixed[2]

    # --- fighters reachable only through objs_map -----------------------------
    # GroundFire._tick (Robo's flamethrower puddle) is the one candidate where
    # vanilla is provably wrong rather than merely unguarded:
    #
    #     var fighter = host.get_fighter()
    #     if fighter:
    #         var opponent = fighter.opponent
    #         var local_pos = host.obj_local_pos(opponent).x   # :17  uses it
    #         if opponent != null and ...                      # :18  checks it
    #
    # The check exists one line after the use, and obj_local_pos opens with
    # obj.update_data() -- a process kill on NIL. host.get_fighter() need not
    # return anything in `players`, so sweeping players alone leaves it exposed.
    def obj_local_pos(obj):
        if obj is None:
            raise AssertionError("PROCESS KILLED: NIL.update_data(0 args)")
        return {"x": 0}

    def ground_fire_tick(fighter):
        """Vanilla, guard misplacement and all."""
        opponent = fighter["opponent"]
        local_pos = obj_local_pos(opponent)["x"]      # line 17
        return valid(opponent) and abs(local_pos) < 100   # line 18, too late

    players = ghost()
    orphan = {"id": 9, "opponent": None}              # not in players
    objs_map = {"P1": players[1], "5": orphan}

    try:
        ground_fire_tick(orphan)
    except AssertionError as e:
        assert "PROCESS KILLED" in str(e), e
    else:
        raise AssertionError("a NIL opponent must be lethal at line 17")

    # ours: repair every fighter reachable through objs_map, not just players
    for key, o in objs_map.items():
        if valid(o) and not valid(o["opponent"]):
            for other in players.values():
                if valid(other) and other is not o:
                    o["opponent"] = other
                    break
    assert valid(orphan["opponent"]), "the objs_map-only fighter must be repaired"
    assert ground_fire_tick(orphan) is not None, "and the tick must survive"

    print("process_opponents guard: ok")


if __name__ == "__main__":
    main()
