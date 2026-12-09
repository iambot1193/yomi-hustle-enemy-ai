"""`parried`/`blocked` count OFFENSIVE failure; defensive success needs its own field.

Both signals are emitted by the DEFENDER, verified in the decompiled vanilla:
`BaseChar.block_hitbox()` runs on the fighter being hit and calls
`on_blocked_melee_attack()` on `self` (BaseChar.gd:1884 -> :2992), and the
`parried` signal is emitted by the parrier (BaseChar.gd:2048). game.gd binds
each fighter as the argument (`p1.connect("parried", self, "on_parry", [p1])`).

So `stats[action].parried` means "this action of mine got countered", not "I
parried". On a defensive action it is 0 by construction -- nobody parries a
parry. Reading that 0 as "the parry failed" produced a wrong conclusion twice:
once in this session (build 39: "ParryHigh 0/16, defense broken") and once in
ESTADO_ATUAL sec 27 error #5, which is built on the same field.

This test pins BOTH directions so the offensive and defensive halves can never
collapse back into one field.
"""

import re
import sys
from pathlib import Path

GAME = Path(r"D:\dev\yomi hustle\mods\EnemyAI\game.gd")


def body_of(src, name):
    """Lines of `func name(...)` up to the next top-level func."""
    out, inside = [], False
    for line in src.splitlines():
        if re.match(r"func %s\(" % re.escape(name), line):
            inside = True
            continue
        if inside:
            if line.startswith("func "):
                break
            out.append(line)
    assert out, "func %s not found in game.gd" % name
    return "\n".join(out)


def strip_comments(text):
    return "\n".join(l.split("#")[0] for l in text.splitlines())


def main():
    src = GAME.read_text(encoding="utf-8")

    for handler, actor, offensive, defensive in (
        ("on_parry", "parrier", "parried", "parry_ok"),
        ("on_block", "blocker", "blocked", "block_ok"),
    ):
        body = strip_comments(body_of(src, handler))

        # offensive half: recorded against the OPPONENT of the signal's sender
        off = re.search(
            r"_pending_action\.get\(%s\.opponent\.id\)" % actor, body)
        assert off, (
            "%s must look up %s.opponent.id for the offensive stat -- the "
            "signal comes from the defender, so the countered action belongs "
            "to the other fighter" % (handler, actor))
        assert re.search(r"\.%s = true" % offensive, body), \
            "%s must set .%s (action got countered)" % (handler, offensive)

        # defensive half: recorded against the sender itself
        dfn = re.search(r"_pending_action\.get\(%s\.id\)" % actor, body)
        assert dfn, (
            "%s must ALSO look up %s.id -- without it nothing measures whether "
            "the defense actually worked, and the offensive field reads 0 on "
            "every defensive action" % (handler, actor))
        assert re.search(r"\.%s = true" % defensive, body), \
            "%s must set .%s (defense succeeded)" % (handler, defensive)

        # and the two must not be the same lookup
        assert body.index("%s.opponent.id" % actor) != body.index("%s.id" % actor), \
            "%s: offensive and defensive stats must use different fighters" % handler

    # the fields survive into the per-action stats, not just the pending dict
    settle = strip_comments(body_of(src, "_settle_pending"))
    for field in ("parry_ok", "block_ok"):
        assert re.search(r"s\.%s \+= 1" % field, settle), \
            "_settle_pending must accumulate %s into the action stats" % field
        assert re.search(r'"%s":0' % field, src), \
            "%s missing from the stat struct initializer" % field

    print("test_defense_stats_direction: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
