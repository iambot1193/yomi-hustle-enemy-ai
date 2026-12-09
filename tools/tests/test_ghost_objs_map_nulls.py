"""Why sweeping only the REAL objs_map left the crash alive.

MultiHustle/game.gd:103, inside its fast_copy_to, does

    game.objs_map[str(game.objs_map.size() + 1)] = null

for every object it cannot clone into the ghost. The key is a running number, so
it exists ONLY on the ghost -- iterating the real map to repair the ghost never
visits it, and a pooled ghost keeps the NIL for its whole lifetime.

GrapplingHookDefault._tick walks that dictionary directly:

    for obj_name in host.objs_map:
        var obj = host.objs_map[obj_name]
        ...
        var obj_pos = host.obj_local_center(obj)

and BaseObj.obj_local_center:490 opens with obj.update_data() -- a native process
kill on NIL in this release build. Dump 260721_162131 is that call: update_data,
0 args, receiver NIL, grappling_hook.gd innermost, with 'object_data' and
'state_data' (the keys update_data writes) still in the frame from the
self.update_data() one line above it.
"""


def valid(x):
    return x is not None


class Fighter:
    def __init__(self, name):
        self.obj_name = name


def update_data(obj):
    """BaseObj.update_data, reached as obj.update_data() -- fatal on NIL."""
    if obj is None:
        raise SystemExit("PROCESS KILLED: NIL.update_data(0 args)")
    return True


def obj_local_center(obj):
    """BaseObj.obj_local_center:487. Line 488 touches self, 490 touches obj."""
    return update_data(obj)


def hook_tick(objs_map):
    """GrapplingHookDefault._tick, the vanilla loop, guard and all.

    This one is SAFE, and proving that is the point: it checks `obj != null`
    before calling obj_local_center, so a NIL in the map cannot reach
    update_data through here. An earlier draft of this test asserted the
    opposite and failed, which is what killed the theory that the hook loop was
    the 260721_162131 crash. Kept as a regression guard: if the sweep below is
    ever justified by "the hook needs it", this is the counter-example.
    """
    for name in list(objs_map):
        obj = objs_map[name]
        if obj is not None:
            obj_local_center(obj)
    return True


def is_in_group(obj, group):
    """A method call, so NIL is fatal here exactly as update_data is."""
    if obj is None:
        raise SystemExit("PROCESS KILLED: NIL.is_in_group(1 arg)")
    return group == "Fighter"


def resolve_hitbox_host(objs_map, host_name):
    """BaseChar.gd's pattern, unguarded in six places (:1387, :1565, :1631,
    :1720, :1814, :2169):

        var host = objs_map[hitbox.host]
        var projectile = not host.is_in_group("Fighter")

    HitboxData stores the host as a NAME, not a reference, so this is a plain
    Dictionary index -- and a miss OR a null value both yield NIL. This is the
    consumer the sweep actually protects.
    """
    return is_in_group(objs_map.get(host_name), "Fighter")


def real_map():
    return {"P1": Fighter("P1"), "P2": Fighter("P2")}


def ghost_map():
    # what MultiHustle leaves behind: the real names, plus numeric keys holding
    # NIL for objects it could not clone
    m = {"P1": Fighter("P1"), "P2": Fighter("P2")}
    m["3"] = None
    m["4"] = None
    return m


def old_repair(real, ghost, stand_in):
    """What the mod did: walk the REAL map's keys only."""
    for key in real:
        if key not in ghost or ghost[key] is None:
            ghost[key] = stand_in
    return ghost


def new_repair(real, ghost, stand_in):
    """Ours now: the real map's keys, then the ghost's own."""
    old_repair(real, ghost, stand_in)
    nulled = 0
    for key in list(ghost.keys()):
        if ghost[key] is None:
            ghost[key] = stand_in
            nulled += 1
    return ghost, nulled


def main():
    stand_in = Fighter("P2")

    # the NIL really is unreachable from the real map -- that is the whole bug
    g = old_repair(real_map(), ghost_map(), stand_in)
    assert g["3"] is None, "test is vacuous -- the old repair must miss it"
    assert valid(g["P1"]), "keys shared with the real map were fine all along"

    # the grappling hook is NOT the victim: its loop checks obj != null first,
    # so it walks straight past the planted NILs. This is what disproved the
    # theory that the ghost map explained dump 260721_162131.
    assert hook_tick(g), "the hook loop guards its own null and must survive"

    # the victim is any consumer that indexes the map WITHOUT a guard, which is
    # what BaseChar does in six places -- and that call is fatal on NIL
    try:
        resolve_hitbox_host(g, "3")
    except SystemExit as e:
        assert "is_in_group" in str(e), "wrong call faulted: %s" % e
    else:
        raise AssertionError("an unguarded index into a NIL entry must die")

    # the fix: no NIL survives, and the count is reported
    fixed, nulled = new_repair(real_map(), ghost_map(), stand_in)
    assert nulled == 2, "both planted NILs must be counted, got %d" % nulled
    assert all(valid(v) for v in fixed.values()), "no NIL may remain: %s" % fixed
    # The stand-in is a ghost FIGHTER, so the caller reads the hit as melee
    # rather than projectile. That is the documented trade and it must stay
    # visible: a mispriced throwaway simulation beats a dead process.
    assert resolve_hitbox_host(fixed, "3") is True, (
        "after the sweep the unguarded consumer resolves to the fighter stand-in")
    assert hook_tick(fixed), "and the guarded consumer still works"

    # never erase: doctrine is that a missing key is as fatal as a NIL, since a
    # Dictionary miss yields NIL too
    assert set(fixed) == {"P1", "P2", "3", "4"}, (
        "keys must be preserved, not deleted: %s" % sorted(fixed))

    # a clean ghost reports nothing, so the log stays quiet when all is well
    _clean, none_found = new_repair(real_map(), real_map(), stand_in)
    assert none_found == 0, "a healthy ghost must not report a repair"

    print("ghost objs_map nulls: ok")


if __name__ == "__main__":
    main()
