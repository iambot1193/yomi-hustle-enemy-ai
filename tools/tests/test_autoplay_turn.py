"""Autoplay turn loop (EnemyAI, vanilla/no MultiHustle) -- mirrored.

With one AIController per seat, `player_actionable` is still ONE signal on the
game, so every controller wakes on every emit. Three things have to hold or the
match stops moving:

1. A seat that already submitted must not decide again -- its second decision
   would overwrite the move it already sent (that is the gate on
   `target_player.state_interruptable`).
2. Both seats must submit, or `is_waiting_on_player()` stays true forever
   (game.gd:1311 -- it is an OR over both fighters) and the game never ticks.
3. Submitting must clear state_interruptable, which is what
   Fighter.on_action_selected does (BaseChar.gd:2940). Submitting through
   ActionButtons.on_action_submitted reaches it via the panel's own
   action_selected signal (ActionButtons.gd:264).

Modelled here as the real order: the emit runs both controllers synchronously,
submissions are deferred to the end of the frame.
"""


class Fighter:
    def __init__(self, pid):
        self.id = pid
        self.state_interruptable = False
        self.queued_action = None


class Controller:
    """AIController with ai_id set -- autoplay on."""

    def __init__(self, fighter, move):
        self.target_player = fighter
        self.move = move
        self.queued_action = None
        self.decisions = 0
        self.autoplay = True

    def start_decision_thread(self, deferred):
        if self.autoplay and self.target_player and not self.target_player.state_interruptable:
            return  # not our turn
        self.decisions += 1
        self.queued_action = self.move
        deferred.append(self.auto_submit)

    def auto_submit(self):
        # on_action_submitted -> fighter.on_action_selected
        self.target_player.queued_action = self.queued_action
        self.target_player.state_interruptable = False


def turn(controllers, fighters):
    """One pass of game.process_tick's waiting branch, singleplayer."""
    deferred = []
    for f in fighters:
        f.state_interruptable = True  # game.gd:1457 / 1474 -- both become actionable
    for c in controllers:
        c.start_decision_thread(deferred)
    for call in deferred:  # idle frame
        call()
    return any(f.state_interruptable for f in fighters)  # is_waiting_on_player()


def main():
    p1, p2 = Fighter(1), Fighter(2)
    c1, c2 = Controller(p1, "Jab"), Controller(p2, "DashForward")

    waiting = turn([c1, c2], [p1, p2])
    assert not waiting, "both seats must submit or the game never ticks again"
    assert p1.queued_action == "Jab" and p2.queued_action == "DashForward", (
        p1.queued_action, p2.queued_action)
    assert c1.decisions == 1 and c2.decisions == 1, (c1.decisions, c2.decisions)

    # A second emit inside the same turn (the game emits once per fighter that
    # becomes actionable) must not make an already-submitted seat decide again.
    deferred = []
    for c in (c1, c2):
        c.start_decision_thread(deferred)
    assert deferred == [], "a seat that already submitted re-decided"
    assert c1.decisions == 1 and c2.decisions == 1, (c1.decisions, c2.decisions)

    # Next turn: both actionable again, both decide again.
    waiting = turn([c1, c2], [p1, p2])
    assert not waiting
    assert c1.decisions == 2 and c2.decisions == 2, (c1.decisions, c2.decisions)

    # Mid-combo: only one fighter is actionable this turn. The other must not be
    # forced to submit, and the actionable one still resolves its own turn.
    p1.state_interruptable = False
    p2.state_interruptable = True
    deferred = []
    for c in (c1, c2):
        c.start_decision_thread(deferred)
    for call in deferred:
        call()
    assert c1.decisions == 2, "a fighter that cannot act must not decide"
    assert c2.decisions == 3 and not p2.state_interruptable, "the actionable seat must submit"

    print("autoplay turn: ok")


if __name__ == "__main__":
    main()
