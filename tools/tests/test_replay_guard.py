"""AIController._start_decision_thread's replay guard -- mirrored.

Symptom reported live: autoplay stutters mid-replay, as if the AI is trying to
decide while the match is just being watched back. Root cause, read from the
vanilla game.gd process_tick: replay/rewind reconstructs a match by re-running
tick() from a recorded point while ReplayManager.playback is true, and
player_actionable never fires during that stretch. But the SAME line that
notices the reconstruction caught up to its target tick also clears
ReplayManager.playback -- so on the very next tick, ordinary live turn logic
resumes on the SAME Game node the replay viewer is using, with our
AIControllers still attached. If a fighter is interruptable at that
reconstructed instant, player_actionable fires for real and a full
Hard-difficulty ghost search kicks off -- mid-replay.

The fix checks ReplayManager.playback / resimulating / replaying_ingame at the
top of _start_decision_thread, before anything else. It has to hold even
though replaying_ingame is cleared moments later in the SAME synchronous call
stack (game.gd:1487, right after the emit) -- Godot signals call connected
handlers synchronously, so our handler runs and returns before that reset
executes.
"""

PLAYBACK, RESIMULATING, REPLAYING_INGAME = "playback", "resimulating", "replaying_ingame"


def start_decision_thread(replay_manager, decisions):
    """The guard, first line of the real function."""
    if replay_manager.get(PLAYBACK) or replay_manager.get(RESIMULATING) or replay_manager.get(REPLAYING_INGAME):
        return
    decisions.append(1)


def main():
    # each flag alone blocks a decision -- any one of the three means "this
    # turn came from replay/rewind machinery, not a live match"
    for flag in (PLAYBACK, RESIMULATING, REPLAYING_INGAME):
        decisions = []
        start_decision_thread({flag: True}, decisions)
        assert decisions == [], "flag %r alone must block the decision" % flag

    # all three off -- the ordinary live-match case -- decides normally
    decisions = []
    start_decision_thread({PLAYBACK: False, RESIMULATING: False, REPLAYING_INGAME: False}, decisions)
    assert decisions == [1], "a genuine live turn must not be blocked"

    # the exact bug scenario: replay just caught up, playback cleared, but
    # replaying_ingame hasn't been reset yet (still same call stack as the
    # emit) -- must still block
    decisions = []
    start_decision_thread({PLAYBACK: False, RESIMULATING: False, REPLAYING_INGAME: True}, decisions)
    assert decisions == [], "mid-replay handoff (playback just cleared) must still block"

    print("replay guard: ok")


if __name__ == "__main__":
    main()
