"""Why the state-host sweep had to move to fast_copy_to and cover fighters.

ObjectState.process_hitboxes() opens with an unguarded `host.update_data()` and
runs every tick for every active state. CharState extends ObjectState, so this
is as true of a FIGHTER state as of a projectile state -- and on a null host it
is a native process kill in this build, not a script error.

The repair shipped in build 40 sat in on_object_spawned. Fighters are not born
through there, which is why its print never fired across a full session that
still ended in the same NIL.update_data() crash.

Build 45's install audit ruled out the alternative of guarding the call itself:
the extension does land on the resource path, but a script resolving its base by
class_name (`Stickman.gd: extends Fighter`) reaches the pristine copy, so a
guard in our BaseChar/ObjectState extension is never on the path that executes.
"""


def valid(x):
    return x is not None


class State:
    def __init__(self, name, host):
        self.name = name
        self.host = host


class Holder:
    """A fighter or an object: anything with a state machine."""

    def __init__(self, name, state_hosts):
        self.obj_name = name
        self.states = [State("S%d" % i, h) for i, h in enumerate(state_hosts)]

    def tick(self):
        """What process_hitboxes() does. A null host here is a process kill."""
        for s in self.states:
            if not valid(s.host):
                raise SystemExit("PROCESS KILLED: %s.%s host is NIL" %
                                 (self.obj_name, s.name))
        return True


def obj_local_center_arg(obj):
    """BaseObj.obj_local_center:490 -- obj.update_data(), fatal on NIL."""
    if obj is None:
        raise SystemExit("PROCESS KILLED: NIL.update_data(0 args)")
    return True


_reported = set()   # mirrors the mod's _coop_host_fixed: one line per site, ever


def fix_state_hosts(holder, log, site):
    """The mod's _coop_fix_state_hosts.

    Repairs EVERY broken state but names only the first one per site -- a
    projectile with 30 null-hosted states must not print 30 lines into a log
    that is already the only diagnostic channel we have.
    """
    if not valid(holder):
        return
    for s in holder.states:
        if valid(s.host):
            continue
        s.host = holder
        if site not in _reported:
            _reported.add(site)
            log.append("%s %s" % (site, s.name))


def main():
    # --- 1. the spawn-time repair cannot see fighters at all -----------------
    fighter = Holder("P3", [object(), None])       # one state wired, one not
    spawned_objects = []                           # fighters never spawn as objects
    log = []
    for obj in spawned_objects:
        fix_state_hosts(obj, log, "spawn")
    assert log == [], "build 40's repair should have had nothing to work on"
    try:
        fighter.tick()
    except SystemExit as e:
        pass
    else:
        raise AssertionError("test is vacuous -- the null must be lethal")

    # --- 2. sweeping at resync covers it -------------------------------------
    log = []
    fix_state_hosts(fighter, log, "real P3")
    assert log == ["real P3 S1"], "the broken state must be named, once: %s" % log
    assert fighter.tick(), "after the sweep the tick must survive"

    # --- 3. the repair is not undone by the per-tick code --------------------
    # process_opponents rewrites player.opponent every tick, which is what made
    # the build 41 resync fix useless. state.host has no such writer: StateMachine
    # assigns it once at init. So ticking must not re-break what we just fixed.
    for _ in range(5):
        assert fighter.tick()
    assert all(valid(s.host) for s in fighter.states), "host must stay repaired"

    # --- 4. a freed host is not the same as a null one -----------------------
    # Godot tracks deleted objects: calling a method on one is a graceful script
    # error. Only NIL is fatal. The sweep still repairs both, but the log must
    # not claim a second offender when there is none.
    # a fresh site proves the silence comes from the holder being healthy, not
    # merely from the once-per-site dedup
    log = []
    fix_state_hosts(fighter, log, "ghost P3")
    assert log == [], "an already-healthy holder must produce no new output"

    # --- 5. a holder that is itself gone must not be dereferenced ------------
    log = []
    fix_state_hosts(None, log, "ghost P4")
    assert log == [], "a missing holder is skipped, not crashed on"

    # --- 6. spawn time is too early: states_map is still empty ---------------
    # StateMachine fills states_map in init() and reads `host` from _enter_tree.
    # on_object_spawned fires before init(), so the sweep there sees nothing to
    # inspect -- which is why build 46 printed zero warnings and crashed anyway.
    projectile = Holder("Fireball", [])            # spawned: no states yet
    log = []
    fix_state_hosts(projectile, log, "spawn")
    assert log == [], "nothing to sweep at spawn time -- that is the bug"

    projectile.states = [State("S0", None), State("S1", None)]  # init() ran
    try:
        projectile.tick()
    except SystemExit:
        pass
    else:
        raise AssertionError("post-init null hosts must still be lethal")

    # the per-tick sweep on the ghost is the only thing that can reach it
    log = []
    fix_state_hosts(projectile, log, "sim-spawned")
    assert log == ["sim-spawned S0"], "must name the first offender only: %s" % log
    assert projectile.tick(), "after the per-tick sweep the object must survive"

    # --- 7. creator has the identical blind spot, and it is the last suspect ---
    # Of the 49 callers of obj_local_pos/obj_local_center, 16 are unguarded AND
    # touch their argument for the first time there. Build 48 ruled out the
    # host.opponent majority. What is left all passes `creator`:
    # Orb.get_target_pos:65, SparkBombDefault:47, SparkBombExplode:10 -- and
    # obj_local_center opens with obj.update_data(), fatal on NIL.
    #
    # Build 49 repairs creator only at resync. An orb spawned BY a candidate
    # move never survives to a resync, so that repair cannot reach it.
    orb = Holder("Orb", [object()])
    orb.creator = None
    orb.creator_name = "P3"
    objs_map = {"P3": Holder("P3", [])}

    def fix_creator(obj, om, log, site, seen=set()):
        if valid(obj.creator):
            return
        obj.creator = om.get(obj.creator_name)
        if not valid(obj.creator):
            return
        if site not in seen:
            seen.add(site)
            log.append("%s %s" % (site, obj.obj_name))

    log = []
    fix_creator(orb, objs_map, log, "resync")       # never runs for this orb
    assert log == ["resync Orb"], "model check: the repair itself works"

    orb2 = Holder("Orb", [object()])
    orb2.creator = None
    orb2.creator_name = "P3"
    assert not valid(orb2.creator), "a mid-sim orb reaches the tick unrepaired"
    try:
        obj_local_center_arg(orb2.creator)
    except SystemExit:
        pass
    else:
        raise AssertionError("a NIL creator must be lethal at obj_local_center")

    log = []
    fix_creator(orb2, objs_map, log, "sim-spawned")
    assert log == ["sim-spawned Orb"], "the per-tick sweep must name it: %s" % log
    assert obj_local_center_arg(orb2.creator), "after repair the call survives"

    print("state host sweep: ok")


if __name__ == "__main__":
    main()
