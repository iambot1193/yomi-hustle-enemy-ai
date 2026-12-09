"""The sweep must sit ON simulate_one_tick, not on its callers.

Dump 260722_023018 (build modular-4-fastbudget) dies in
GrapplingHookDefault._tick -> obj_local_center(obj) -> NIL.update_data(), reached
from AIController's DIRECT ghost_game.simulate_one_tick() -- a path that runs
neither _process nor ghost_tick, the two places the repair had been installed.
That is the third caller in a row to be discovered the same way, so this test
pins the placement instead of the caller: the repair lives on the chokepoint.

Structural test on the source, because the thing that keeps breaking is WHERE the
call is, not what it does (test_ghost_objs_map_nulls covers what it does).
"""

import re
import sys
from pathlib import Path

GAME = Path(r"D:\dev\yomi hustle\mods\EnemyLocalCoop\game.gd")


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

    # 1. the chokepoint override exists and defers to the base
    sim = strip_comments(body_of(src, "simulate_one_tick"))
    assert "_coop_fix_objs_map_nulls_if_hook()" in sim, (
        "simulate_one_tick must sweep before the base runs -- this is the one "
        "path every dump so far has in common")
    assert ".simulate_one_tick()" in sim, "the override must call the base"
    assert sim.index("_coop_fix_objs_map_nulls_if_hook()") < sim.index(
        ".simulate_one_tick()"), "sweeping after the tick is too late for that tick"

    # 2. the gate: an ungated dict scan per simulated tick is what made the game
    #    'extremely laggy' the first time this fix was tried
    gate = strip_comments(body_of(src, "_coop_fix_objs_map_nulls_if_hook"))
    assert "grappling_hook" in gate, "the scan must stay gated on a live hook"
    assert "_coop_fix_objs_map_nulls()" in gate

    # 3. no caller-level copy left behind: _process reaches the crash THROUGH
    #    simulate_one_tick, so a sweep there is a redundant per-frame dict scan
    proc = strip_comments(body_of(src, "_process"))
    assert "_coop_fix_objs_map_nulls" not in proc, (
        "_process is covered by the override; drop the duplicate scan")

    # 4. silence must be meaningful: build 51 measured zero NILs, so the repair
    #    has to announce itself or 'crash survived' teaches us nothing
    fix = body_of(src, "_coop_fix_objs_map_nulls")
    assert "print(" in fix, "the repair must log the first NIL it ever fixes"

    print("simtick sweep placement: ok")


if __name__ == "__main__":
    sys.exit(main())
