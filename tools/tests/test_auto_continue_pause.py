"""Autoplay must stop pressing ContinueAll once the match is over.

Log godot 2026-07-22 04:41 (build simtick-objsmap): 28 normal decisions, then
'unlocked achievement: ACH_CHESS', then the start_game banner 13 times in a row
(lines 909..1716) with ZERO 'took ...ms | picked' lines between them. Nothing
else in the mod presses a button on a timer, and the only interval that matches
is _coop_auto_continue's 0.2s. On the results screen ContinueAll is a rematch,
so the mod was restarting the match faster than a bot finishes a turn (~250ms
per decision plus the first ghost build) -- on screen: fighters stuck in the
pose they spawned in, reported as "the AI froze dashing/blocking".

Reported as an AI bug; it is not. The AI decided normally right up to the last
live tick. The pause below fails the other way (results screen waits for a
human), which is visible instead of looking like a hang.
"""


class Fighter:
    def __init__(self, pid, hp):
        self.id = pid
        self.hp = hp


class Game:
    """The gate as game.gd implements it, over a fake 0.2s _process."""

    def __init__(self, players):
        self.players = players
        self.timer = 0.0
        self.paused = False
        self.presses = 0

    def auto_continue(self, delta, autoplay=True):
        if not autoplay:
            return
        for p in self.players:
            if p is not None and p.hp <= 0:
                self.paused = True
                return
        self.paused = False
        self.timer += delta
        if self.timer < 0.2:
            return
        self.timer = 0.0
        self.presses += 1


def run(game, seconds, dt=1.0 / 60.0):
    for _ in range(int(seconds / dt)):
        game.auto_continue(dt)
    return game.presses


def main():
    # live match: the press must keep happening, or autoplay hangs waiting for a
    # spacebar nobody will ever hit (the reason this function exists at all)
    live = Game([Fighter(1, 1500), Fighter(2, 1326)])
    assert run(live, 2.0) >= 9, "a live match must still be advanced: %d" % live.presses

    # somebody died: not one more press, at any point
    over = Game([Fighter(1, 1500), Fighter(2, 0)])
    assert run(over, 5.0) == 0, "no rematch may be triggered after a KO"
    assert over.paused, "and the pause must be observable in the log"

    # a match that ends mid-run stops pressing from that moment on
    g = Game([Fighter(1, 1500), Fighter(2, 900)])
    run(g, 1.0)
    before = g.presses
    assert before > 0
    g.players[1].hp = 0
    run(g, 3.0)
    assert g.presses == before, "presses continued after the KO: %d -> %d" % (
        before, g.presses)

    # rematch resets hp, so the gate must release on its own -- otherwise the
    # next autoplay match hangs forever waiting for the spacebar
    g.players[1].hp = 1500
    run(g, 1.0)
    assert g.presses > before, "the gate must release when hp comes back"

    # a freed player entry is not a KO (is_instance_valid guard, ESTADO §4)
    holes = Game([None, Fighter(2, 1500)])
    assert run(holes, 1.0) > 0, "a null slot must not read as match over"

    print("auto-continue pause: ok")


if __name__ == "__main__":
    main()
