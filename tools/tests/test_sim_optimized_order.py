"""get_best_move_optimized vs get_best_move (AIController.gd) -- mirrored.

The "IA simulada crua" (get_best_move, untouched) pays one eval_move (a full
ghost resync) per VARIANT of every candidate button -- Jump alone is 8. The
optimized version changes only the ORDER work happens in: phase 1 spends one
eval_move per BUTTON (its first variant) to rank candidates for free; phase 2
runs the exact same evaluate_button() -- unmodified, same precision -- only on
buttons that survive phase 1's leeway band. Nothing about how any individual
candidate is scored changes; only which candidates get the full treatment.

Three properties have to hold:

1. When the best variant of the best button is also its FIRST variant (the
   common case for single-variant buttons, i.e. most normal attacks), raw and
   optimized must agree on the final pick, and optimized must do it in fewer
   total simulations.
2. Leeway grouping still works: two buttons close enough in phase 1 both reach
   phase 2, and phase 2's own tie/leeway logic (copied verbatim from raw)
   picks among them the same way raw would.
3. The documented risk is real, not just prose: a button whose best variant is
   great but whose FIRST variant is bad can fall outside the phase-1 leeway
   band and get excluded -- this is the accepted tradeoff, and the test proves
   it actually happens with the real leeway math, not just asserts intent.
"""


def evaluate_button_all_variants(button, sim_calls):
    """evaluate_button(): exact simulation of every variant, unmodified."""
    best_score = -999999
    best_data = None
    for data, score in button["variants"]:
        sim_calls.append((button["name"], data))
        if score > best_score:
            best_score = score
            best_data = data
    return {"action": button["name"], "eval": best_score, "data": best_data}


def raw_get_best_move(buttons, leeway_percentage, allow_leeway, sim_calls):
    """get_best_move(): the untouched baseline, line for line."""
    moves = []
    best_score = -999999
    for button in buttons:
        evaluation = evaluate_button_all_variants(button, sim_calls)
        if best_score < evaluation["eval"]:
            if not allow_leeway or abs(best_score - evaluation["eval"]) >= best_score * leeway_percentage:
                moves = [evaluation]
            best_score = evaluation["eval"]
        elif allow_leeway and abs(best_score - evaluation["eval"]) <= best_score * leeway_percentage:
            moves.append(evaluation)
    return moves


def approx_eval_button(button, sim_calls):
    """_approx_eval_button(): one simulation, the first variant only."""
    data, score = button["variants"][0]
    sim_calls.append((button["name"], data))
    return score


def optimized_get_best_move(buttons, leeway_percentage, allow_leeway, sim_calls):
    """get_best_move_optimized(): phase 1 ranks cheap, phase 2 confirms exact."""
    approx_best = -999999
    approx = []
    for button in buttons:
        e = approx_eval_button(button, sim_calls)
        approx.append((button, e))
        if e > approx_best:
            approx_best = e

    moves = []
    best_score = -999999
    for button, e in approx:
        if allow_leeway:
            if abs(approx_best - e) > approx_best * leeway_percentage:
                continue
        elif e < approx_best:
            continue
        evaluation = evaluate_button_all_variants(button, sim_calls)
        if best_score < evaluation["eval"]:
            if not allow_leeway or abs(best_score - evaluation["eval"]) >= best_score * leeway_percentage:
                moves = [evaluation]
            best_score = evaluation["eval"]
        elif allow_leeway and abs(best_score - evaluation["eval"]) <= best_score * leeway_percentage:
            moves.append(evaluation)
    return moves


def btn(name, *variants):
    return {"name": name, "variants": list(variants)}


def main():
    # 1. jump has 8 variants, everything else has 1 -- and jump's best variant
    #    IS its first, so nothing gets hidden from phase 1.
    buttons = [
        btn("Jab", ("d", 20)),
        btn("Jump", ("up", 5), ("up-left", -3), ("up-right", -3), ("left", -8),
            ("right", -8), ("down-left", -10), ("down-right", -10), ("down", -12)),
        btn("Grab", ("fwd", 30)),
        btn("Fireball", ("d", 15)),
    ]

    raw_calls, opt_calls = [], []
    raw = raw_get_best_move(buttons, 0.0, False, raw_calls)
    opt = optimized_get_best_move(buttons, 0.0, False, opt_calls)

    assert raw == opt, (raw, opt)
    assert raw[0]["action"] == "Grab" and raw[0]["eval"] == 30

    # raw pays for all 8 Jump variants; optimized pays 1 in phase 1 and, since
    # Jump's approx (5) is not within 0 leeway of Grab's approx (30), never
    # revisits it in phase 2 -- strictly fewer total simulations
    assert len(raw_calls) == 1 + 8 + 1 + 1  # Jab + Jump(8) + Grab + Fireball
    assert len(opt_calls) < len(raw_calls), (len(opt_calls), len(raw_calls))
    print("agreement + fewer sims: ok (raw=%d, opt=%d)" % (len(raw_calls), len(opt_calls)))

    # 2. leeway grouping matches raw EXACTLY -- including its own quirk: a
    #    later find that's only within leeway of the OLD best updates
    #    best_score without resetting `moves`, so Cross (22) ends up as the
    #    best_score while Jab (20, found first) stays the sole entry in
    #    `moves`. That is raw's real behavior, order-dependent quirk and all,
    #    not an idealized "union of everything near the true max" -- phase 2
    #    reuses the exact same loop, so it has to reproduce it exactly too.
    buttons2 = [
        btn("Jab", ("d", 20)),
        btn("Cross", ("d", 22)),
        btn("Roundhouse", ("d", 5)),
    ]
    raw2 = raw_get_best_move(buttons2, 0.15, True, [])
    opt2 = optimized_get_best_move(buttons2, 0.15, True, [])
    assert raw2 == opt2, (raw2, opt2)
    assert [m["action"] for m in raw2] == ["Jab"], raw2
    print("leeway grouping matches raw, quirk included: ok")

    # 3. the documented risk, proven: Roll's best variant (a perfectly-timed
    #    dodge, eval 25) is its SECOND variant; its first variant (mistimed,
    #    eval -50) is what phase 1 sees, and -50 is outside a 0.15 leeway band
    #    around the best approx (Jab's 20) -- optimized misses the better move
    #    that raw would have found.
    buttons3 = [
        btn("Jab", ("d", 20)),
        btn("Roll", ("early", -50), ("timed", 25)),
    ]
    raw3 = raw_get_best_move(buttons3, 0.15, True, [])
    opt3 = optimized_get_best_move(buttons3, 0.15, True, [])
    assert any(m["action"] == "Roll" and m["eval"] == 25 for m in raw3), raw3
    assert not any(m["action"] == "Roll" for m in opt3), \
        "phase 1's first-variant approximation should have hidden Roll here"
    print("known risk (bad first variant hides a good button): confirmed, as documented")


if __name__ == "__main__":
    main()
