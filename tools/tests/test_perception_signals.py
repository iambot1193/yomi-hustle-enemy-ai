"""Guards the pure-math/pure-logic parts of the 5 perception signals added to
AIController.gd on 2026-08-18 (wall pin, anti-air, whiff-punish window,
opponent tendency). Mirrors each condition without running Godot.

Run: python tools/test_perception_signals.py
"""


# --- 1. Wall pin risk (eval_move_v3) ---------------------------------------
def wall_pin_penalty(evaluee_wall_gap_end, margin, weight):
    if evaluee_wall_gap_end >= margin:
        return 0.0
    gap = max(0.0, min(evaluee_wall_gap_end, margin))
    return (1.0 - gap / margin) * weight


assert wall_pin_penalty(200.0, 100.0, 1.0) == 0.0  # far from wall: no penalty
assert wall_pin_penalty(0.0, 100.0, 1.0) == 1.0  # pinned: full penalty
assert abs(wall_pin_penalty(50.0, 100.0, 1.0) - 0.5) < 1e-9  # halfway: half
assert wall_pin_penalty(-20.0, 100.0, 1.0) == 1.0  # already clipping: clamp, not negative


# --- 2. Anti-air snapshot sign ----------------------------------------------
def opponent_airborne_falling_toward_me(opp_grounded, opp_vel_y, opp_y, me_y):
    return (not opp_grounded) and opp_vel_y > 0 and opp_y < me_y


# y grows downward (ceiling clamp convention) -- "above" means smaller y.
assert opponent_airborne_falling_toward_me(False, 5.0, -50.0, 0.0) is True
assert opponent_airborne_falling_toward_me(True, 5.0, -50.0, 0.0) is False  # grounded, not air
assert opponent_airborne_falling_toward_me(False, -5.0, -50.0, 0.0) is False  # rising, not falling
assert opponent_airborne_falling_toward_me(False, 5.0, 50.0, 0.0) is False  # below me, not above


# --- 3. Whiff punish window (end_tick) --------------------------------------
def opponent_whiff_punish_window(opp_free, opp_damage, opp_current_tick, opp_end_tick, me_combo_count):
    if opp_free:
        return False
    if opp_damage <= 0:
        return False
    return opp_current_tick > opp_end_tick and me_combo_count <= 0


assert opponent_whiff_punish_window(False, 40, 10, 8, 0) is True  # past end_tick, still stuck
assert opponent_whiff_punish_window(False, 40, 6, 8, 0) is False  # hitbox still live (mid-window)
assert opponent_whiff_punish_window(True, 40, 10, 8, 0) is False  # already free -> generic scan covers it
assert opponent_whiff_punish_window(False, 0, 10, 8, 0) is False  # not a damaging state
assert opponent_whiff_punish_window(False, 40, 10, 8, 1) is False  # we're mid-combo ourselves


# --- 4. end_tick aggregation (mirrors _state_frame_data's new field) -------
def end_tick_for(hitboxes):
    """hitboxes: [(start_tick, active_ticks), ...], mirrors the max-end reduction."""
    best = 0
    for start, active in hitboxes:
        s = start if start > 0 else 1
        end = s + (active if active > 0 else 1)
        if end > best:
            best = end
    return best


assert end_tick_for([(5, 5)]) == 10
assert end_tick_for([(5, 5), (5, 12)]) == 17  # multi-hitbox state: last one to expire wins
assert end_tick_for([]) == 0


# --- 5. Opponent tendency (defend rate + grab bonus gate) -------------------
def defend_rate(history):
    if not history:
        return 0.0
    defend = sum(1 for a in history if any(k in a for k in ("Block", "Parry", "Roll", "Dodge")))
    return defend / len(history)


def grab_bonus(action_name, defend_rate_value, threshold, weight):
    if "Grab" not in action_name:
        return 0.0
    if defend_rate_value <= threshold:
        return 0.0
    return weight * defend_rate_value


assert defend_rate([]) == 0.0  # no data yet -> no bias
assert defend_rate(["Punch", "Kick"]) == 0.0
assert defend_rate(["BlockHigh", "ParryLow", "Punch", "Punch"]) == 0.5
assert grab_bonus("AirGrab", 0.5, 0.4, 8.0) == 4.0
assert grab_bonus("AirGrab", 0.3, 0.4, 8.0) == 0.0  # below threshold: no bias
assert grab_bonus("Punch", 0.9, 0.4, 8.0) == 0.0  # not a grab: no bias

# --- 6. Move variety penalty (repeated real action, any bucket) -----------
def variety_penalty(action, recent_real_actions, penalty):
    return sum(1 for a in recent_real_actions if a == action) * penalty


assert variety_penalty("AirDashForward", [], 25.0) == 0.0  # no history yet
assert variety_penalty("AirDashForward", ["AirDashForward"], 25.0) == 25.0
assert variety_penalty("AirDashForward", ["AirDashForward", "AirDashForward"], 25.0) == 50.0  # 2x costs double
assert variety_penalty("Swipe", ["AirDashForward", "AirDashForward"], 25.0) == 0.0  # different action: no penalty


print("perception signals: ok")
