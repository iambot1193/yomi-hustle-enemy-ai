"""Build 41: the approach-risk term and the defense/DI bucket split.

Both fixes come from the 4 build-40 matches:

1. `DashForward` + `AirDashForward`: 52 uses, 0 damage dealt, net -385. The
   punish-risk term only fires on `frame_advantage < 0`, and a dash ends
   neutral, so walking into the opponent's range with no threat of our own was
   free -- and `APPROACH_NUDGE` still paid for it. The new term charges the
   same %HP read, with a fixed window, and must NOT double-charge the case the
   old term already covers (that is what the `frame_advantage >= 0` guard is
   for).

2. A successful block is also "Continue that took chip damage", so it landed in
   the `DesvioPorDI` bucket -- 4 `block_ok` were recorded inside it in build
   40. The 51%-of-damage-taken figure that ESTADO_ATUAL calls open error #1 was
   therefore mixing DI escapes with defense that worked.

Structural test on the source, same style as test_punish_risk.py: what breaks
here is which guard is present, not the arithmetic.
"""

import re
import sys
from pathlib import Path

ROOT = Path(r"D:\dev\yomi hustle\mods\EnemyAI")
AI = ROOT / "AIController.gd"
GAME = ROOT / "game.gd"


def body_of(src, name, keyword="func"):
    """Lines of `func name(...)` up to the next top-level func."""
    out, inside = [], False
    for line in src.splitlines():
        if re.match(r"%s %s\(" % (keyword, re.escape(name)), line):
            inside = True
            continue
        if inside:
            if line.startswith("func "):
                break
            out.append(line)
    assert out, "func %s not found" % name
    return "\n".join(out)


def strip_comments(text):
    return "\n".join(l.split("#")[0] for l in text.splitlines())


def main():
    ai_src = AI.read_text(encoding="utf-8")
    ev = strip_comments(body_of(ai_src, "_eval_move_v3_body"))

    # 1. the term exists and is normalized by MAX_HEALTH like the rest of the score
    assert re.search(r"approach_pct\s*=.*MAX_HEALTH", ev), \
        "approach risk must be %HP-normalized, not raw damage (same bug as build 38)"
    assert re.search(r"eval -= approach_pct \* APPROACH_RISK_WEIGHT", ev), \
        "approach risk must subtract the normalized value"

    # 2. it reuses the punish reader, with the fixed window (opponent is free,
    #    there is no frame disadvantage to measure)
    assert re.search(
        r"_best_available_punish_damage\([^)]*APPROACH_RISK_WINDOW\)", ev), \
        "approach risk must call _best_available_punish_damage with APPROACH_RISK_WINDOW"

    # 3. the guards. frame_advantage >= 0 is what keeps it from double-charging
    #    the frame_advantage < 0 case the old punish term already owns.
    guard = re.search(
        r"if \(damage_dealt == 0 and damage_taken == 0 and frame_advantage >= 0\s*\n"
        r"\s*and not evaluee_is_hit and not opponent_is_hit and distance_closed > 0\):",
        ev)
    assert guard, (
        "approach risk must fire only on a sterile approach: no damage either "
        "way, frame_advantage >= 0 (otherwise PUNISH_RISK_WEIGHT charges the "
        "same risk twice), neither side in a combo, and distance actually closed"
    )

    # 4. both knobs are logged per match, or the measurement cannot be read back
    cfg = re.search(r"const SCORE_CONFIG_VARS = \[(.*?)\]", ai_src, re.S).group(1)
    for knob in ("APPROACH_RISK_WEIGHT", "APPROACH_RISK_WINDOW"):
        assert re.search(r"^export var %s\b" % knob, ai_src, re.M), \
            "%s must be an export var so it is tunable in the options UI" % knob
        assert '"%s"' % knob in cfg, \
            "%s missing from SCORE_CONFIG_VARS -- jsonl would not record it" % knob

    # 5. the raw v1 engine stays the untouched control
    assert "APPROACH_RISK_WEIGHT" not in strip_comments(body_of(ai_src, "eval_move")), \
        "approach risk leaked into the raw v1 engine; it is the comparison baseline"

    # 6. defense chip no longer pollutes the DI bucket
    game_src = GAME.read_text(encoding="utf-8")
    settle = strip_comments(body_of(game_src, "_settle_pending"))
    assert re.search(
        r'if pending\.action == "Continue" and dmg_taken > 0 and \(pending\.block_ok or pending\.parry_ok\):'
        r'\s*\n\s*stat_key = "DefesaChip"',
        settle), (
        "a blocked/parried Continue must go to DefesaChip, not DesvioPorDI -- "
        "DesvioPorDI is the number open error #1 is measured with"
    )
    # DefesaChip's branch must come before PresoEmCombo/DesvioPorDI, or a
    # successful block/parry taken while already mid-combo would be silently
    # swallowed into PresoEmCombo and disappear from the report (2026-08-18).
    defesa_idx = settle.find('stat_key = "DefesaChip"')
    preso_idx = settle.find('stat_key = "PresoEmCombo"')
    desvio_idx = settle.find('stat_key = "DesvioPorDI"')
    assert -1 < defesa_idx < preso_idx < desvio_idx, (
        "branch order must be DefesaChip, then PresoEmCombo, then DesvioPorDI"
    )

    # 7. the report prints every synthetic bucket, and falls back to the used
    #    actions when the button panel is not mounted yet (match #1 of a session)
    keys = re.search(r"const _SYNTHETIC_STAT_KEYS = \[(.*?)\]", game_src).group(1)
    for key in ("DesvioPorDI", "DefesaChip", "PresoEmCombo"):
        assert '"%s"' % key in keys, "%s missing from _SYNTHETIC_STAT_KEYS" % key
    report = strip_comments(body_of(game_src, "_print_action_stats"))
    assert "if moves.empty():" in report, (
        "_print_action_stats needs the fallback: _all_moves reads visible "
        "buttons and returns [] at the end of the first match of a session"
    )
    assert "if not key in _SYNTHETIC_STAT_KEYS:" in report, \
        "the fallback must skip synthetic buckets or they print twice"

    print("test_approach_risk: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
