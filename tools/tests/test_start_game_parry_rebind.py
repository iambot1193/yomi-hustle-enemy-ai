"""The parry rebind in game.gd's start_game override, and the NIL it stepped on.

Build 32 added this override for a real bug: MultiHustle's start_game reconnects
`parried` WITHOUT the bind argument vanilla passes, so on_parry(parrier) was
never called and parry freeze-frames were silently missing from every MultiHustle
match. The rebind is correct and must stay.

What it got wrong was the loop guard. `players.values()` can contain NIL --
MultiHustle writes nulls into these maps, and Dictionary membership is true for a
key whose value is null. In this Godot 3.5.1 release build a method call on NIL
is not a script error: it reads through a null vtable at 0x38 and kills the
process. AIController.setup_ghost_game calls ghost_game.start_game() for every
ghost it builds, so the bad line ran on every AI decision.

Dump 260721_161425 named it exactly: method is_connected, THREE arguments,
receiver NIL -- and this loop holds the only 3-argument is_connected in the mod.
"""


def valid(x):
    return x is not None


class Fighter:
    def __init__(self, pid):
        self.id = pid
        self.connections = []

    # a method call on a live object is fine
    def is_connected(self, signal, target, method):
        return (signal, target, method) in [c[:3] for c in self.connections]

    def connect(self, signal, target, method, binds=None):
        self.connections.append((signal, target, method, tuple(binds or ())))

    def disconnect(self, signal, target, method):
        self.connections = [c for c in self.connections
                            if c[:3] != (signal, target, method)]


def call_on(obj, name, *args):
    """Godot 3.5 release semantics: a method call on NIL kills the process."""
    if obj is None:
        raise SystemExit("PROCESS KILLED: NIL.%s(%d args)" % (name, len(args)))
    return getattr(obj, name)(*args)


def mh_start_game(players, game):
    """MultiHustle's version: reconnects parried with NO bind."""
    for p in players.values():
        if valid(p):
            p.connections = [c for c in p.connections if c[0] != "parried"]
            p.connect("parried", game, "on_parry")
    return players


def coop_start_game(players, game, guard):
    """Ours: rebind WITH the player bound, skipping anything that is not there."""
    mh_start_game(players, game)
    for p in players.values():
        if guard and not valid(p):
            continue
        if call_on(p, "is_connected", "parried", game, "on_parry"):
            call_on(p, "disconnect", "parried", game, "on_parry")
        call_on(p, "connect", "parried", game, "on_parry", [p])
    return players


def ghost_players():
    # a 2v2 ghost where P4 failed to build: the key EXISTS, the value is null
    return {1: Fighter(1), 2: Fighter(2), 3: Fighter(3), 4: None}


def main():
    game = object()

    # the map really does look "complete" to a has()-style check
    players = ghost_players()
    assert 4 in players, "test is vacuous -- the key must be present"
    assert players[4] is None, "test is vacuous -- its value must be null"

    # --- the bug: unguarded, the NIL entry kills the process ------------------
    try:
        coop_start_game(ghost_players(), game, guard=False)
    except SystemExit as e:
        assert "is_connected(3 args)" in str(e), "wrong call faulted: %s" % e
    else:
        raise AssertionError("unguarded loop must die -- that is the dump we have")

    # --- the fix: guarded, it survives ---------------------------------------
    fixed = coop_start_game(ghost_players(), game, guard=True)

    # --- and the rebind it exists for still happens ---------------------------
    # one parried connection per live fighter, carrying the bind MultiHustle drops
    for pid, p in fixed.items():
        if not valid(p):
            continue
        parried = [c for c in p.connections if c[0] == "parried"]
        assert len(parried) == 1, "P%d has %d parried connections" % (pid, len(parried))
        assert parried[0][3] == (p,), (
            "P%d lost the bind -- on_parry takes 1 argument and would error" % pid)

    print("start_game parry rebind: ok")


if __name__ == "__main__":
    main()
