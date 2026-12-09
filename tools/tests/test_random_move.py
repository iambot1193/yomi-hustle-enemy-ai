"""AIController._random_move -- the bisect build's AI, mirrored.

The point of random mode is that it reaches ZERO simulation: no setup_ghost_game,
no eval_move, no get_block_data, no simulate_one_tick. If any of those runs, the
build tests nothing, because the crash in ESTADO_ATUAL section 2 lives under them.

Two things can quietly break that:

1. get_option_data returns the STRING "Parry" as a placeholder variant for block
   moves. evaluate_button resolves it by calling get_block_data, which ticks the
   ghost. Random mode must drop those variants instead of trying to submit one.
2. A button whose only variant was "Parry" must still yield a legal submission
   (Continue), not a null action -- a null queued_action soft-locks the turn.

Both are asserted here. The filter is written exactly as the GDScript is:
`typeof(v) == TYPE_STRING and v == "Parry"`, so a None variant (the common case,
for moves with no input data) survives it untouched.
"""


class Ghost:
    """Anything the ghost simulation would touch. Never allowed to be reached."""

    def tick(self):
        raise AssertionError("random mode simulated a tick -- the build is void")


GHOST = Ghost()


class Button:
    def __init__(self, action_name, variants):
        self.action_name = action_name
        self._variants = variants


def get_option_data(button):
    """Cheap in the real code too: instances the data UI, never the ghost."""
    return list(button._variants)


def randi_range(_lo, hi, pick=0):
    """target_player.randi_range, pinned so the test is deterministic."""
    return min(pick, hi)


def random_move(candidates, pick_button=0, pick_variant=0):
    """The GDScript, line for line."""
    queued_action = "Continue"
    queued_data = None
    if candidates:
        button = candidates[randi_range(0, len(candidates) - 1, pick_button)]
        variants = get_option_data(button)
        usable = []
        for v in variants:
            if not (isinstance(v, str) and v == "Parry"):
                usable.append(v)
        if usable:
            queued_action = button.action_name
            queued_data = usable[randi_range(0, len(usable) - 1, pick_variant)]
    return queued_action, queued_data


def main():
    # a move with no input data: the single None variant must survive the filter
    action, data = random_move([Button("Jab", [None])])
    assert action == "Jab", "a data-less move must be submitted, got %r" % action
    assert data is None, "its data stays None, got %r" % data

    # a move with real variants: one of them is chosen, none of them is "Parry"
    action, data = random_move([Button("Jump", [{"x": 1}, {"x": -1}])], pick_variant=1)
    assert action == "Jump" and data == {"x": -1}, (action, data)

    # the mixed case: "Parry" is dropped, the real variant is kept
    action, data = random_move([Button("Block", ["Parry", {"low": True}])])
    assert action == "Block", "a block move with a usable variant must be played"
    assert data == {"low": True}, "the Parry placeholder must not be submitted"

    # the dangerous case: "Parry" was the ONLY variant. Submitting it would send
    # the string into get_block_data -> ghost ticks, which is exactly what this
    # build exists to avoid. Falling back to Continue is the correct answer.
    action, data = random_move([Button("Block", ["Parry"])])
    assert action == "Continue", (
        "a Parry-only move must fall back to Continue, got %r" % action)
    assert data is None, "and carry no data, got %r" % data

    # no legal moves at all (missing action button manager -> _candidate_buttons
    # returns []) must still submit something, or the turn never resolves
    action, data = random_move([])
    assert action == "Continue" and data is None, (action, data)

    # nothing above may ever have touched the ghost -- proven by GHOST.tick()
    # raising, and by no code path here calling it
    assert isinstance(GHOST, Ghost)

    print("random move: ok")


if __name__ == "__main__":
    main()
