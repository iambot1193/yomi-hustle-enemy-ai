extends "res://game.gd"

# ponytail: 2v1 and 2v2 support. Teams: [1,3] vs [2,4]. P1/P3 left side (human
# players), P2/P4 right side (AI). Spawn: P1(-d), P3(-2d), P2(+d), P4(+2d).
# Zero interaction within teams; full interaction across teams.
const TEAM_ALLIES = [[1, 3], [2, 4]]

func are_allies(id_a, id_b):
	if id_a == id_b:
		return false
	for team in TEAM_ALLIES:
		if id_a in team and id_b in team:
			return true
	return false

# TEAM_ALLIES as a flat {player_id: team_index} map, published on the Global
# autoload so code that has no way to reach this Game can still answer "are these
# two on the same side?" — see EnemyLocalCoop/BaseChar.gd, which guards the hit
# that actually lands. Metadata, because GDScript objects reject properties their
# script never declared. Its presence is also the "a coop match is running" flag,
# which is what keeps that guard inert in ordinary matches.
func _coop_publish_teams():
	var map = {}
	for team_index in range(TEAM_ALLIES.size()):
		for pid in TEAM_ALLIES[team_index]:
			map[pid] = team_index
	Global.set_meta("coop_teams", map)


var _coop_ui_done = false
var _coop_main = null
var _coop_buffed = false
# 2v1: the lone AI is outnumbered, so buff it. YOMI has no single "all stats"
# knob (damage is per-move state data), so the two real combat attributes get
# scaled: HP (set once at match start) and damage dealt (per-hit in MH_wrapped_hit).
const COOP_BOSS_MULT = 2.0
# Autoplay: bots take every seat. Read once in _ready — _coop_is_human runs per
# player per frame in the HUD, and that is no place for a find_parent().
var _coop_autoplay = false

func _ready():
	# ghosts publish it too: the AI must predict a world where allies can't hit
	# each other, otherwise it plans around friendly fire that never happens
	_coop_publish_teams()
	_coop_autoplay = _coop_option("autoplay", true)
	# ponytail: controllers only on the REAL game. AIController._ready queue_frees
	# itself the moment it sees game.is_ghost, so building one for each of the ~300
	# throwaway ghost Games per session was pure churn (plus a print per ghost).
	# Same class of waste already fixed for checkable_menu in AIController.gd.
	if not is_ghost:
		print("EnemyLocalCoop: 2v1 + 2v2 support", " (AUTOPLAY)" if _coop_autoplay else "")
		if _coop_autoplay:
			# every seat is a bot. boss_mode (2v1) only has P1/P2 — spawning
			# controllers for P3/P4 anyway left them connected to signals with no
			# target_player to resolve, spamming is_connected/set_owner errors on
			# every decision turn (that was the "infinite lag").
			var autoplay_ids = [1, 2] if _coop_boss_mode() else [1, 2, 3, 4]
			for pid in autoplay_ids:
				_coop_add_ai(pid)
		else:
			_coop_add_ai(2)
			# 2v2 (toggle off) adds the P4 AI too. In 2v1 it's skipped; even if it
			# were added it self-disables when no 4th player exists.
			if not _coop_boss_mode():
				_coop_add_ai(4)
	# Reconfigure MultiHustle's panel selectors so only the human players (P1 left,
	# P3 right) are shown/selectable. Deferred via player_actionable because the UI
	# selectors are built in main.MultiHustle_AddData() AFTER start_game returns.
	if not is_ghost:
		_coop_main = find_parent("Main")
		connect("player_actionable", self, "_coop_setup_ui")
	# sem ._ready(): Godot 3 ja chama o _ready do script base (call_multilevel);
	# chamar de novo rodava o do jogo 2x

# Vanilla connects 'parried' with the player bound as an argument
# (p1.connect("parried", self, "on_parry", [p1])) and on_parry(parrier) applies
# the parry freeze (super_freeze_ticks = 10, parry_freeze = true). MultiHustle's
# start_game reconnects WITHOUT the bind, so every parry raised "Method expected
# 1 arguments, but called with 0" and the freeze never ran. Rebind like vanilla.
func start_game(singleplayer, match_data):
	var started = .start_game(singleplayer, match_data) # main.gd tests the result (`is bool`)
	# players.values() can contain NIL. MultiHustle plants nulls in these maps and
	# Dictionary membership is true for a key whose VALUE is null -- the lesson
	# already applied everywhere else in this file, and missed right here.
	#
	# Dump 260721_161425 (build 49) caught it exactly: method is_connected, THREE
	# arguments, receiver NIL, faulting at the same 0x38 null-vtable read as the
	# update_data crashes. This loop is the only 3-argument is_connected in the
	# mod. AIController.setup_ghost_game calls ghost_game.start_game() for every
	# ghost it builds, so this ran on every AI decision of every match.
	for player in players.values():
		if not is_instance_valid(player):
			continue
		if player.is_connected("parried", self, "on_parry"):
			player.disconnect("parried", self, "on_parry")
		player.connect("parried", self, "on_parry", [player])
	return started

# Undo _coop_setup_ui when the match ends. Those selector dropdowns live under
# main.ui_layer (persistent), not under this Game — so the disabled P2/P4 items
# and the P3 right-panel swap stay stuck into the next match unless we restore
# them here. Re-enable every item and put the right panel back on P2 (MultiHustle's
# default), so leaving always returns to the plain P1/P2/P3/P4 selectors.
func _exit_tree():
	if is_ghost:
		return
	# match over: stop claiming a coop match is running
	if Global.has_meta("coop_teams"):
		Global.remove_meta("coop_teams")
	if not _coop_main or not is_instance_valid(_coop_main) or not is_instance_valid(_coop_main.ui_layer):
		return
	var sel = _coop_main.ui_layer.get("multiHustle_UISelectors")
	if not is_instance_valid(sel) or not sel.get("selects"):
		return
	for side in sel.selects.values():
		var dropdown = side[0]
		for i in range(dropdown.get_item_count()):
			dropdown.set_item_disabled(i, false)
	var right = sel.selects[2][0]
	right.select(1)          # P2 (MultiHustle default for the right panel)
	right._item_selected(1)

# Three straight crash dumps put the grappling hook on the stack, but every
# guard added to its script stayed silent — which reads either as "wrong call
# site" or as "our extension never got into its chain". Print the real chain of
# each object kind the first time one spawns; the hook's line settles it.
var _coop_obj_chains = {}
func on_object_spawned(obj):
	.on_object_spawned(obj)
	var f = obj.filename if obj.get("filename") else "<no filename>"
	if not _coop_obj_chains.has(f):
		_coop_obj_chains[f] = true
		print("EnemyLocalCoop: obj ", f, " chain = ", _coop_script_chain(obj))
	# Five full dumps, one signature: NIL.update_data(). Every projectile state
	# that moves its object calls `host.update_data()` with no guard
	# (DirProjectileDefault, MissileArcDefault, StickmanSummonKunai, Orb...), and
	# on a null host that is a process kill, not a script error. StateMachine
	# wires state.host once, from its own host, at init — so if that was null then,
	# it stays null and the object crashes the game the first time it ticks.
	# Every object in every game, real or ghost, is born through here, which makes
	# this the one place that covers sim-spawned projectiles too (the earlier
	# repair sat in fast_copy_to and only ever saw resync clones).
	_coop_fix_state_hosts(obj, "spawn " + f)

# Put a real owner back on every state whose host is gone, and name the first
# offender per site so the log says WHAT was broken rather than just that
# something was.
#
# Why this is worth doing at all: ObjectState.process_hitboxes() opens with
# `host.update_data()`, unguarded, and it runs every tick for every active
# state. On a null host that is a native process kill in this build, not a
# script error. Guarding the call itself is impossible — our ObjectState
# extension is what froze the ghost simulation in build 43, and build 45's
# install audit showed why every other class-level guard was inert: the
# extension lands on the resource path, but a script that resolves its base by
# class_name (`Stickman.gd: extends Fighter`) reaches the pristine copy instead.
# game.gd is the only surface that actually runs, so the fix has to be to
# prevent the null rather than to survive it.
#
# Repairing here sticks, unlike the opponent wiring in fast_copy_to:
# StateMachine assigns state.host once at init and nothing rewrites it per
# tick, so process_opponents cannot undo this the way it undid that.
var _coop_host_fixed = {}
func _coop_fix_state_hosts(holder, site):
	if not is_instance_valid(holder):
		return
	var sm = holder.get("state_machine")
	if sm == null:
		return
	if not is_instance_valid(sm.host):
		sm.host = holder
	for s in sm.states_map.values():
		if is_instance_valid(s.host):
			continue
		s.host = holder
		if not _coop_host_fixed.has(site):
			_coop_host_fixed[site] = true
			print("EnemyLocalCoop: ", site, " [", holder.get("obj_name"),
				"] state ", s.name, " had null host — rewired")

# "res://a.gd <- res://b.gd <- ..." for a live object: its script, then each base
# up the chain. installScriptExtension works by take_over_path, so if our script
# actually got inserted it MUST appear here; if it doesn't, whatever sits in its
# place is the thing that outranked it.
func _coop_script_chain(o):
	if o == null or not is_instance_valid(o):
		return "<no object>"
	var out = []
	var s = o.get_script()
	while s != null and out.size() < 12:
		out.append(s.resource_path if s.resource_path else "<inline>")
		s = s.get_base_script()
	return PoolStringArray(out).join(" <- ")

# One AI seat. ai_id is an export, so setting it before add_child is enough: the
# Game is already inside the tree when _ready runs, so the child's own _ready (which
# copies ai_id into id) fires the moment it lands. This is what AIControllerP4.tscn
# used to be — an identical scene whose only difference was ai_id = 4.
func _coop_add_ai(pid):
	var c = preload("res://EnemyLocalCoop/AIController.tscn").instance()
	c.ai_id = pid
	add_child(c)

# Every toggle lives in the same ModOptions menu, so one reader serves them all.
func _coop_option(key, fallback):
	var m = find_parent("Main")
	if m and m.has_node("ModOptions"):
		var v = m.get_node("ModOptions").get_setting("_EnemyLocalCoopOptions", key)
		if v != null:
			return v
	return fallback

# 2v1 = single AI (P2). 2v2 = P2 + P4. Toggle defaults on (2v1).
func _coop_boss_mode():
	return _coop_option("boss_mode", true)

# Runs every turn (cheap, self-healing). Greys out the AI players (P2/P4) in both
# panel dropdowns so a human can't switch to them, and once, defaults the right
# panel to P3 (MultiHustle defaults it to P2). Left panel already defaults to P1.
var _coop_ext_checked = false

func _coop_setup_ui():
	var m = find_parent("Main")
	if not m or not is_instance_valid(m.ui_layer):
		return
	# One-time sanity check. Two guards installed as script extensions never
	# fired across whole sessions, which has two very different explanations:
	# they were never reached, or they were never installed. Ask the live
	# fighter whether it carries our methods and stop guessing.
	if not _coop_ext_checked and not players.empty():
		_coop_ext_checked = true
		var p = players.values()[0]
		if not is_instance_valid(p):
			return
		var hb = null
		if p.get("hitboxes") != null and p.hitboxes.size() > 0:
			hb = p.hitboxes[0]
		# DELETED: `p.has_method("_coop_patch_host")`. In Godot 3.x
		# GDScript::has_method() reads only that script's OWN member_functions and
		# does not walk the base chain — the fighter's script is Stickman.gd, so a
		# method living in our BaseChar.gd (its base) always reported false. It
		# printed "BaseChar=False Hitbox=False" for builds 11-17 with everything
		# correctly installed, and that false reading was written into ESTADO_ATUAL
		# as the decisive next step. A probe that cannot return true is worse than
		# no probe. The chains below are load-bearing; take_over_path makes an
		# installed extension report its PARENT's path, so a repeated path
		# ("Hitbox.gd <- Hitbox.gd") is what a working install looks like.
		# Direct membership test, and the one that settles it. has_method() lies
		# (GDScript::has_method reads only the script's own member_functions), but
		# Object.get() DOES walk the base chain — so asking for a variable only our
		# extension declares answers "is our script in this object" with no
		# inference. `_coop_ff_seen` is BaseChar.gd's, `_coop_warned` is Hitbox.gd's;
		# both are non-null when present (false != null in GDScript).
		print("EnemyLocalCoop: ours in fighter? ", p.get("_coop_ff_seen") != null,
			"  ours in hitbox? ", (hb.get("_coop_warned") != null if hb != null else "no hitbox"))
		print("EnemyLocalCoop: teams_meta=", Global.has_meta("coop_teams"))
		print("EnemyLocalCoop: fighter chain = ", _coop_script_chain(p))
		print("EnemyLocalCoop: hitbox  chain = ", _coop_script_chain(hb))
	# One-time HP buff for the lone 2v1 AI (P2). At match start hp == MAX_HEALTH,
	# so this sets it to COOP_BOSS_MULT (200%). Skipped in 2v2 (even teams).
	if not _coop_buffed and _coop_boss_mode():
		_coop_buffed = true
		if is_instance_valid(players.get(2)) and players[2].get("MAX_HEALTH") != null:
			players[2].hp = int(players[2].MAX_HEALTH * COOP_BOSS_MULT)

	var sel = m.ui_layer.get("multiHustle_UISelectors")
	if not is_instance_valid(sel) or not sel.get("selects"):
		return
	# Items are 0-based: P1=0, P2=1, P3=2, P4=3. Disable the AI ids on both sides —
	# in autoplay that is every seat, since no panel belongs to a person.
	for side in sel.selects.values():
		var dropdown = side[0]
		if _coop_autoplay:
			for i in range(dropdown.get_item_count()):
				dropdown.set_item_disabled(i, true)
			continue
		dropdown.set_item_disabled(1, true)      # P2 (AI)
		if players.has(4):
			dropdown.set_item_disabled(3, true)  # P4 (AI)
	if not _coop_ui_done:
		_coop_ui_done = true
		var right = sel.selects[2][0]
		right.select(2)          # visually show P3
		right._item_selected(2)  # swaps right panel to P3's buttons + HUD
#

# ponytail: each player keeps its OWN color now (team is shown by the floating
# tag above the head instead). No color override — falls back to MultiHustle's
# per-index defaults.

# ---------- Overhead HUD ----------
# Enemies (AI): mini health bar above the head — team-red fill that drains
# instantly plus a white "ghost" trail that shrinks slowly (classic fighting-
# game damage feedback), small HP number, a target square showing WHICH human
# it's hunting, and a "..." while its decision blocks the frame.
# Humans: no bar (their HP is on the top HUD) — instead a bouncing colored
# triangle + "P1"/"P3" tag so it's instantly obvious who is a person.
# Everything lives in WORLD space glued just above the sprite (like the game's
# own "Ready in" text): it shrinks/grows naturally with camera zoom instead of
# floating at a fixed screen spot. Sizes are in the game's small internal
# resolution — the window upscales ~3x, so keep constants tiny.
# ponytail: tune HEAD_OFFSET / HUD_SCALE / TRAIL_SPEED to taste.
const HEAD_OFFSET = 45
const HUD_SCALE = 0.5
const BAR_W = 64
const BAR_H = 8
const TRAIL_SPEED = 0.25   # ghost-trail shrink, full-bar fraction per second
const HUMAN_COLORS = {1: Color(0.25, 0.9, 1.0), 3: Color(1.0, 0.85, 0.25)}
var _coop_hud = {}         # id -> {"holder", "kind", ...bar or marker parts}
var _coop_popups = []      # floating damage numbers: [{node, t}]
var _coop_last_hp = {}     # id -> last seen hp (popup trigger)
var _coop_thinking = {}    # AI id -> deciding right now (shows "...")
var _coop_enraged = false  # 2v1 boss below half HP

# MH ghost loops queue ghost_ticks via call_deferred; when a ghost Game is
# torn down (viewport wipe / queue_free) those still fire on the detached
# zombie, simulating out-of-tree ("Timer was not added to the SceneTree"
# spam) with dangling refs. Never tick outside the tree.
func ghost_tick():
	if not is_inside_tree():
		return
	# The window the other two sweeps cannot see. StateMachine fills states_map
	# in init() and takes `host` from _enter_tree, so an object whose init runs
	# before it is in the tree gets a whole map of null-hosted states — and at
	# on_object_spawned time that map is still EMPTY, so the sweep there inspects
	# nothing and reports nothing. An object spawned mid-simulation (a projectile
	# fired by a candidate move) lives entirely between two resyncs, so
	# fast_copy_to never sees it either: it is destroyed and re-cloned before the
	# next one. Build 46 swept both other sites across a whole match and printed
	# nothing while still dying on NIL.update_data() — this is the gap that
	# result points at.
	# ...and the same window for `creator`, which is the last candidate standing.
	#
	# Of the 49 callers of obj_local_pos/obj_local_center, 16 are both unguarded
	# and touch their argument for the first time there -- the only shape that can
	# produce the dumps we have (BaseObj.gd:490, obj.update_data(), receiver NIL).
	# Build 48 ruled out the `host.opponent` majority by sweeping at two points
	# per tick and never firing once. What remains all passes `creator`:
	# Orb.get_target_pos:65, SparkBombDefault:47, SparkBombExplode:10.
	#
	# Build 49 already repairs creator, but only in fast_copy_to -- at resync. An
	# object spawned BY a candidate move lives entirely between two resyncs, so
	# that repair never sees it, and an orb or spark bomb is exactly such an
	# object. This is the same blind spot the state-host sweep above exists for.
	var stand_in = null
	for object in objects:
		if not is_instance_valid(object):
			continue
		_coop_fix_state_hosts(object, "sim-spawned")
		if is_instance_valid(object.get("creator")):
			continue
		var cname = object.get("creator_name")
		var owner_obj = objs_map.get(cname) if cname else null
		if not is_instance_valid(owner_obj):
			if stand_in == null:
				stand_in = _coop_any_ghost_fighter(self)
			owner_obj = stand_in
		if not is_instance_valid(owner_obj):
			continue
		object.creator = owner_obj
		if not _coop_sim_creator_fixed:
			_coop_sim_creator_fixed = true
			print("EnemyLocalCoop: sim-spawned '", object.obj_name,
				"' had NIL creator (name ", cname, ") — using ", owner_obj.obj_name)
	# Close the window process_opponents cannot.
	#
	# Dump 260721_160000 named update_data on a NIL receiver with SwordGuy.gd,
	# Gun.gd, Gun.tscn and the string '_frame_' on the crashing stack. A scan of
	# all 49 callers of obj_local_pos/obj_local_center leaves 16 that are both
	# unguarded AND touch their argument for the first time there -- the only
	# shape that can produce this dump -- and the overwhelming majority pass
	# `host.opponent`, three of them from SwordGuy's Shoot state
	# (Shoot.gdc:51/58/103, in get_bullet_distance and _frame_3/_frame_4).
	#
	# The repair in process_opponents runs once per tick, before states execute.
	# Its warning has never fired, so the opponent is valid at that instant and
	# becomes NIL somewhere between there and the frame callback. Repairing again
	# immediately before the ghost ticks brackets that window, and the site label
	# says which of the two caught it.
	_coop_fix_opponents("ghost tick")
	# Same repair the real _process got at 20:27 (see the doctrine comment on
	# _process below) — this used to be diagnostic-only (print, no fix), which
	# is why random_ai dumps still crashed here: the AI's ghost sim runs this
	# same ghost_tick, and printing a NIL doesn't stop update_data() from being
	# called on it one line later inside GrapplingHookDefault._tick (inert to
	# edit directly, §3). Fix BEFORE .ghost_tick() runs, same doctrine as
	# always: never erase, never insert null, stand-in is the cheap safe swap.
	#
	# Gated on a hook actually being alive: a ghost tick runs dozens of times
	# PER CANDIDATE MOVE during AI decisions (FRAMES_TO_SIMULATE), so an
	# unconditional full objs_map scan here — first version of this fix —
	# turned into hundreds of dict scans per turn and made the game "extremely
	# laggy". The `objects` scan below is the same cost the old diagnostic-only
	# version already paid every tick; only pay for the objs_map scan on the
	# rare frame where the actual crash trigger exists.
	_coop_fix_objs_map_nulls_if_hook()
	.ghost_tick()

# THE CRASH, §11.8 edition. Every dump — real match and ghost alike — dies under
# simulate_one_tick(), and the newest one (260722_023018) reaches it from
# AIController's DIRECT ghost_game.simulate_one_tick(), which touches neither
# _process nor ghost_tick(). That is why the sweep kept "not working": it was
# installed per-caller, and each new dump named a caller it wasn't in. This one
# override sits on the single chokepoint all three callers share — the ghost gets
# our script via set_script(Global.current_game.get_script()) (AIController:1072),
# so it applies there too. Sweep BEFORE the base runs, or it's too late for this tick.
func simulate_one_tick():
	_coop_fix_objs_map_nulls_if_hook()
	.simulate_one_tick()

# Gated on a hook actually being alive: this now runs on EVERY simulated tick
# (dozens per candidate move), and an unconditional objs_map scan here — the
# first version of this fix — made the game "extremely laggy". The `objects`
# scan is the cheap part; only pay for the dict scan on the frames where the
# only crash trigger the dumps ever named is actually on the field.
func _coop_fix_objs_map_nulls_if_hook():
	for object in objects:
		if is_instance_valid(object) and object.get("filename") != null \
				and "grappling_hook" in String(object.filename):
			_coop_fix_objs_map_nulls()
			return

func _process(delta):
	# The real-match sweep that used to live here is gone: the base _process gets
	# to the crash through simulate_one_tick(), which is now overridden above, so
	# this one was both redundant and an unconditional dict scan every frame.
	# sem ._process(delta): o do jogo base ja roda sozinho (call_multilevel)
	# ponytail: MultiHustle toggles `game_started` on/off every _process via
	# set_vanilla_game_started, so gating on it returned early forever. Gate on
	# stable facts: real game + fighters spawned.
	if is_ghost or players.empty():
		return
	_coop_update_hud(delta)
	_coop_update_popups(delta)
	_coop_update_enrage()
	_coop_auto_continue(delta)

# Same doctrine as ghost_tick's sweep: never erase a key, never leave a NIL —
# a stale stand-in misprices one hit, a NIL ends the match.
func _coop_fix_objs_map_nulls():
	var stand_in = null
	for key in objs_map.keys():
		if objs_map[key] == null:
			if stand_in == null:
				stand_in = _coop_any_ghost_fighter(self)
			if stand_in != null:
				objs_map[key] = stand_in
				# One-shot: build 51 measured ZERO NILs here, so if this line never
				# prints and the crash survives, the NIL does NOT come from objs_map
				# and this whole repair is the wrong tree (§2.4). Silence is data.
				if not _coop_ghostmap_fixed:
					_coop_ghostmap_fixed = true
					print("EnemyLocalCoop: objs_map['", key, "'] was NIL — repaired with ",
						stand_in.obj_name, " (ghost=", is_ghost, ")")

# Autoplay has nobody to press Space, and MultiHustle's own "everyone chose,
# now go" step (SpacebarControl.gd -> uilayer.ContinueAll()) needs exactly that
# keypress even after every AI already auto-submitted its own turn — that's
# the "stuck waiting for space" hang. Call the same function it calls, on a
# cheap interval instead of every frame.
var _coop_continue_timer = 0.0
var _coop_autoplay_paused = false
func _coop_auto_continue(delta):
	if not _coop_autoplay:
		return
	# Match over: on the results screen that same ContinueAll is a REMATCH, and at
	# 0.2s intervals it restarts the game faster than a bot can take one turn. Log
	# of 04:41 (build simtick-objsmap): 28 decisions, then ACH_CHESS unlocks, then
	# 13 start_games back to back with ZERO decisions — which on screen is fighters
	# frozen mid-animation, i.e. "the AI got stuck dashing/blocking forever".
	# Stopping means the results screen waits for a human click; that is the right
	# side to fail on — a pause is visible, a restart loop looks like a freeze.
	for p in players.values():
		if is_instance_valid(p) and p.hp <= 0:
			if not _coop_autoplay_paused:
				_coop_autoplay_paused = true
				print("EnemyLocalCoop: match over (", p.id, " at 0 hp) — auto-continue paused")
			return
	_coop_autoplay_paused = false
	_coop_continue_timer += delta
	if _coop_continue_timer < 0.2:
		return
	_coop_continue_timer = 0.0
	if _coop_main and is_instance_valid(_coop_main) and is_instance_valid(_coop_main.ui_layer) \
			and _coop_main.ui_layer.has_method("ContinueAll"):
		_coop_main.ui_layer.ContinueAll()

# Called by AIController around its blocking decision.
func coop_thinking(pid, on):
	_coop_thinking[pid] = on

func _coop_is_human(id):
	# autoplay: nobody is a person, so every fighter gets the AI treatment (health
	# bar + target square instead of the "this one is you" marker)
	return not _coop_autoplay and id in TEAM_ALLIES[0]

# Where the fighter VISUALLY is. get_hurtbox_center() proved unreliable for
# this (elements clustered mid-map) — the sprite's global transform is where
# the stickman actually renders, so anchor to it; get_pos() is the fallback.
func _coop_world_pos(p):
	if p.get("sprite") != null and is_instance_valid(p.sprite):
		return p.sprite.global_position
	var gp = p.get_pos()
	return Vector2(gp.x, gp.y)

func _coop_update_hud(delta):
	for id in players.keys():
		var p = players[id]
		if not is_instance_valid(p) or not p.has_method("get_hurtbox_center"):
			continue
		if not _coop_hud.has(id) or not is_instance_valid(_coop_hud[id].holder):
			_coop_make_hud(id)
		var e = _coop_hud[id]
		e.holder.global_position = _coop_world_pos(p) + Vector2(0, -HEAD_OFFSET)
		e.holder.scale = Vector2(HUD_SCALE, HUD_SCALE)
		var hp = int(max(0, p.hp))
		var prev = _coop_last_hp.get(id, hp)
		if hp < prev:
			_coop_spawn_popup(p, prev - hp, id)
		_coop_last_hp[id] = hp
		if e.kind == "bar":
			e.maxhp = max(e.maxhp, hp)   # self-corrects for the 2x boss buff
			var ratio = clamp(hp / float(e.maxhp), 0.0, 1.0)
			e.trail = ratio if ratio >= e.trail else max(ratio, e.trail - delta * TRAIL_SPEED)
			e.fill.rect_size.x = BAR_W * ratio
			e.trail_rect.rect_size.x = BAR_W * e.trail
			e.num.text = str(hp)
			var tid = p.opponent.id if is_instance_valid(p.opponent) else 0
			e.target.color = HUMAN_COLORS.get(tid, Color(1, 1, 1))
			e.think.visible = _coop_thinking.get(id, false)
		else:
			# human marker: gentle bounce so the eye finds it
			e.holder.position.y += sin(OS.get_ticks_msec() * 0.004) * 3

func _coop_make_hud(id):
	# derefs players[id] twice below (maxhp, add_child); the caller validated it,
	# but a NIL here is a process kill, not a missing bar
	if not is_instance_valid(players.get(id)):
		return
	var holder = Node2D.new()
	holder.z_as_relative = false
	holder.z_index = 1000
	var e = {"holder": holder}
	if _coop_is_human(id):
		e.kind = "marker"
		var col = HUMAN_COLORS.get(id, Color(1, 1, 1))
		var tri = Polygon2D.new()
		tri.polygon = PoolVector2Array([Vector2(-10, -14), Vector2(10, -14), Vector2(0, 2)])
		tri.color = col
		holder.add_child(tri)
		var lbl = Label.new()
		lbl.text = "P" + str(id)
		lbl.rect_position = Vector2(-11, -34)
		lbl.add_color_override("font_color", col)
		lbl.add_color_override("font_color_shadow", Color(0, 0, 0))
		lbl.add_constant_override("shadow_offset_x", 1)
		lbl.add_constant_override("shadow_offset_y", 1)
		holder.add_child(lbl)
	else:
		e.kind = "bar"
		e.maxhp = int(max(players[id].MAX_HEALTH, players[id].hp))
		e.trail = 1.0
		var bg = ColorRect.new()
		bg.color = Color(0.08, 0.08, 0.08, 0.85)
		bg.rect_size = Vector2(BAR_W + 4, BAR_H + 4)
		bg.rect_position = Vector2(-(BAR_W + 4) / 2.0, -(BAR_H + 4) / 2.0)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(bg)
		var trail = ColorRect.new()
		trail.color = Color(1, 1, 1, 0.9)
		trail.rect_size = Vector2(BAR_W, BAR_H)
		trail.rect_position = Vector2(2, 2)
		trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(trail)
		var fill = ColorRect.new()
		fill.color = Color(0.85, 0.15, 0.2)
		fill.rect_size = Vector2(BAR_W, BAR_H)
		fill.rect_position = Vector2(2, 2)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(fill)
		var num = Label.new()
		num.align = Label.ALIGN_CENTER
		num.rect_min_size = Vector2(BAR_W + 4, 14)
		num.rect_position = Vector2(-(BAR_W + 4) / 2.0, -(BAR_H / 2.0) - 20)
		num.add_color_override("font_color", Color(1, 1, 1))
		num.add_color_override("font_color_shadow", Color(0, 0, 0))
		num.add_constant_override("shadow_offset_x", 1)
		num.add_constant_override("shadow_offset_y", 1)
		holder.add_child(num)
		# target square: tinted with the color of the human this AI is hunting
		var target = ColorRect.new()
		target.rect_size = Vector2(8, 8)
		target.rect_position = Vector2(-(BAR_W + 4) / 2.0 - 12, -4)
		target.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(target)
		var think = Label.new()
		think.text = "..."
		think.visible = false
		think.rect_position = Vector2((BAR_W + 4) / 2.0 + 4, -10)
		think.add_color_override("font_color", Color(1, 1, 1))
		think.add_color_override("font_color_shadow", Color(0, 0, 0))
		holder.add_child(think)
		e.fill = fill
		e.trail_rect = trail
		e.num = num
		e.target = target
		e.think = think
	players[id].add_child(holder)
	_coop_hud[id] = e

# Floating "-N" that rises and fades where the hit landed. Red when an ALLY got
# hurt (bad news), warm yellow when an enemy did (good news).
func _coop_spawn_popup(p, amount, id):
	var holder = Node2D.new()
	holder.z_as_relative = false
	holder.z_index = 1001
	var lbl = Label.new()
	lbl.text = "-" + str(amount)
	lbl.rect_position = Vector2(-16, -8)
	lbl.add_color_override("font_color", Color(1, 0.35, 0.35) if _coop_is_human(id) else Color(1, 0.95, 0.5))
	lbl.add_color_override("font_color_shadow", Color(0, 0, 0))
	lbl.add_constant_override("shadow_offset_x", 1)
	lbl.add_constant_override("shadow_offset_y", 1)
	holder.add_child(lbl)
	# ponytail: jitter WITHOUT the global RNG. rand_range() here consumed from the
	# engine-wide generator inside the live match's _process, at a rate set by frame
	# timing and damage events — the one thing a deterministic replay/rollback game
	# must never have. Cycling the offset looks the same and reads nothing.
	holder.global_position = _coop_world_pos(p) + Vector2((_coop_popups.size() % 5) * 6 - 12, -30)
	holder.scale = Vector2(0.7, 0.7)
	$Players.add_child(holder)
	_coop_popups.append({"node": holder, "t": 0.0})

func _coop_update_popups(delta):
	var alive = []
	for pp in _coop_popups:
		if not is_instance_valid(pp.node):
			continue
		pp.t += delta
		if pp.t >= 1.0:
			pp.node.queue_free()
			continue
		pp.node.position.y -= 35 * delta
		pp.node.modulate.a = 1.0 - pp.t
		alive.append(pp)
	_coop_popups = alive

# 2v1 boss enrage: below half of its (buffed) HP the boss tints red and hits
# 25% harder (applied in MH_wrapped_hit). One-way switch per match.
func _coop_update_enrage():
	if _coop_enraged or not _coop_buffed or not players.has(2):
		return
	var p = players[2]
	if is_instance_valid(p) and p.hp <= int(p.MAX_HEALTH * COOP_BOSS_MULT * 0.5):
		_coop_enraged = true
		p.modulate = Color(1, 0.5, 0.5)

# Root-cause ally guard: EVERY hit in MultiHustle — melee, throws, projectiles,
# lasers, object-vs-object — funnels through MH_wrapped_hit to actually apply.
# One guard here blocks all of it between allies, no matter the source, so no
# per-resolution-function copies are needed. `host` is the attacker (a Fighter,
# or an object whose owner is host.fighter_owner); both fighters and objects
# carry `.id` = their player index, which is what are_allies compares.
func MH_wrapped_hit(hitbox, target):
	if not is_instance_valid(hitbox) or not is_instance_valid(target):
		return null
	var host = hitbox.host
	# THE CRASH. Confirmed from a full crash dump: access violation reading
	# 0x38 inside Variant::call_ptr, calling `is_in_group` with one String
	# argument on a NIL value — i.e. MultiHustle's own
	#     if host.is_in_group("Fighter"):        (MultiHustle/game.gd:930,
	#                                             mechanics/Hitbox.gd:6)
	# run on a hitbox whose host is null. This Godot build does NOT turn a
	# method call on null into a script error there; it is a hard null deref
	# that kills the process. Vanilla Hitbox.hit() derefs host a dozen more
	# times, so there is no safe way to resolve such a hit at all.
	# The old guard here detected exactly this case and then called the base
	# anyway — handing the null host straight into the deref it was trying to
	# avoid. A hostless hitbox has no attacker to attribute damage to, so drop
	# the hit. Our AI ghost runs hit resolution thousands of times per decision,
	# which is why this went from "rare" to "every few rounds".
	if not is_instance_valid(host):
		_coop_warn_hostless(hitbox)
		return null
	var attacker = host
	if not host.is_in_group("Fighter") and host.get("fighter_owner"):
		attacker = host.fighter_owner
	if attacker and target.get("id") != null and are_allies(attacker.id, target.id):
		return null
	# 2v1 buff: the lone AI (P2) deals COOP_BOSS_MULT damage. Scale the reused
	# hitbox's damage just for this hit and restore it, so it doesn't compound
	# across frames. Only active once _coop_buffed (i.e. boss_mode) is set.
	if _coop_buffed and attacker and attacker.get("id") == 2 and hitbox.get("damage") != null:
		var orig_damage = hitbox.damage
		# enraged boss (below half HP) hits 25% harder on top of the base buff
		hitbox.damage = int(orig_damage * COOP_BOSS_MULT * (1.25 if _coop_enraged else 1.0))
		var result = .MH_wrapped_hit(hitbox, target)
		hitbox.damage = orig_damage
		return result
	return .MH_wrapped_hit(hitbox, target)

# Clash is the one interaction that does NOT go through MH_wrapped_hit — it's
# resolved (screen fx + penalty) inside apply_hitboxes_internal directly. Skip
# that whole pair for allies so two teammates swinging near each other never
# clash. Also cheaply short-circuits their melee/throw resolution.
func apply_hitboxes_internal(playerhitboxpair: Array):
	var px1 = playerhitboxpair[0][0]
	var px2 = playerhitboxpair[1][0]
	# a pair with a freed participant can't be resolved by the base either
	if not is_instance_valid(px1) or not is_instance_valid(px2):
		return
	if are_allies(px1.id, px2.id):
		return
	.apply_hitboxes_internal(playerhitboxpair)

# The one is_in_group("Fighter") on a possibly-null value that no guard reaches.
# Vanilla get_colliding_hitbox (game.gd:1259) resolves the victim as
#     var host = hurtbox.get_parent()
#     if host is ObjectState: host = host.host      # <- can be null
# and normally `host.is_grounded()` on the next line would fault first and loudly.
# But that call sits inside a ternary that is skipped when the hurtbox is itself a
# Hitbox (hitbox-vs-hitbox clash), so on that one path the null survives down to
# `host.is_in_group("Fighter")` at :1277 and kills the process. Resolve the victim
# the same way the base does: no host means nothing to collide with.
# ponytail: NO type annotations on this override, and none anywhere else in this
# file. `-> Hitbox` named a class_name, and class names resolve through a global
# index that every mod rewrites — so at parse time `Hitbox` was the vanilla script
# while the base method's signature said `Hitbox.gd` (MultiHustle's extension).
# GDScript can't prove those are the same type and refuses to compile the file:
#     Parse Error: The returned value type (Hitbox) doesn't match the
#     function return type (Hitbox.gd)          <- game.gd:457, autoplay-15 log
# A script that doesn't compile has no base script, so installScriptExtension
# prints "Missing dependencies" and installs NOTHING. One decorative annotation
# silently disabled the entire extension. GDScript needs none of them.
func get_colliding_hitbox(hitboxes, hurtbox):
	if not is_instance_valid(hurtbox):
		return null
	var victim = hurtbox.get_parent()
	if victim is ObjectState:
		victim = victim.host
	if not is_instance_valid(victim):
		return null
	return .get_colliding_hitbox(hitboxes, hurtbox)

# Same crash, real-game path. Vanilla reclaim_disabled_husks() (game.gd:655) does
# `objs_map.erase(object.obj_name)` when a spent projectile husk is detached — but
# a HitboxData still carrying that name resolves to null in BaseChar's unguarded
# `objs_map[hitbox.host]`, and the next line calls a method on it. Put the names
# back. The husk itself is still a valid object, and once it is finally freed the
# entry degrades to a harmless "deleted object" script error rather than a NIL
# dereference that kills the process.
func reclaim_disabled_husks():
	var before = objs_map.duplicate()
	.reclaim_disabled_husks()
	for key in before:
		if not objs_map.has(key) and is_instance_valid(before[key]):
			objs_map[key] = before[key]

# Names are assigned as "<obj_name>_HB_<i>" (BaseObj.setup_hitbox_names), so this
# identifies which object produced a hostless hitbox. Once per name, so a
# recurring one can't flood the log.
var _coop_hostless_seen = {}
func _coop_warn_hostless(hitbox):
	var key = str(hitbox.name)
	if _coop_hostless_seen.has(key):
		return
	_coop_hostless_seen[key] = true
	print("EnemyLocalCoop: dropped hit from hostless hitbox '", key, "' (ghost=", is_ghost, ")")

# apply_hitboxes_objects calls consume_throw_by AFTER MH_wrapped_hit for throw
# hitboxes — so a throw-projectile between allies would still tech/consume even
# though the hit itself is blocked above. Guard the consumption too so allied
# throw-objects have literally zero effect on each other. thrower is a Fighter
# or object; both carry .id.
func consume_throw_by(thrower, throwee, is_tech):
	# is_instance_valid, not != null: a freed node is not null, and calling
	# .get() on one is the same class of hazard as the crash above
	if is_instance_valid(thrower) and is_instance_valid(throwee) and thrower.get("id") != null and throwee.get("id") != null and are_allies(thrower.id, throwee.id):
		return
	.consume_throw_by(thrower, throwee, is_tech)

# Code for faster deep copy 

# ponytail: pure measurement, no behaviour. The decision log showed ~45ms of
# resync per candidate move, which is what limits the AI to 2-3 candidates
# inside a playable freeze budget. Before optimising any of it, find out which
# part it actually is — guessing has cost this project several wrong fixes.
# AIController resets this per decision and prints the breakdown.
# ponytail: MONOTONIC. Never reset this — it is shared by every AIController on this
# Game, and them each zeroing it is exactly what made these numbers meaningless under
# autoplay. Each controller snapshots it around its own fast_copy_to call and keeps
# the delta (AIController.setup_ghost_game).
var coop_prof = {"fighters": 0, "objects": 0, "cleanup": 0}
var _coop_opp_fallback = false
var _coop_creator_fixed = false
var _coop_ghostmap_fixed = false
var _coop_sim_creator_fixed = false

# THE CRASH. Full chain, every link read in the source:
#   1. MultiHustle/game.gd:1376 (process_opponents, run from tick() EVERY tick,
#      ghost included) does
#          player.opponent = players[current_opponent_indicies[index]]
#      with no guard. A Dictionary miss yields NIL in GDScript, so an index
#      pointing at a player this game doesn't have assigns a NULL opponent.
#   2. BaseChar.add_penalty (:2827) then does `obj_local_center(opponent)` with
#      no guard of its own — and sadness penalties fire on every whiffed move.
#   3. BaseObj.obj_local_center's first act is `obj.update_data()`: the ONE
#      update_data in the codebase whose receiver is touched for the first time
#      there, which is why six crash dumps all named that exact method with a
#      NIL receiver. Any earlier deref would have faulted under another name.
#   4. NIL.update_data() in this release build is not a script error. It reads
#      through a null vtable at 0x38 and kills the process.
# Wiring the opponents at resync was not enough: this runs after that and
# overwrites it on the first simulated tick, which is why that build still died.
# Same doctrine as objs_map below — be TOTAL: any fighter beats NIL. A wrong
# opponent misprices one throwaway simulation; a NIL ends the match.
func process_opponents():
	.process_opponents()
	_coop_fix_opponents("process_opponents")

# Nobody holds a NIL opponent. Called from two places on purpose -- see
# ghost_tick for why one is not enough.
#
# The objs_map pass exists because of GroundFire._tick (Robo's flamethrower
# puddle), which is the one candidate where vanilla is provably wrong rather
# than merely unguarded:
#
#     var fighter = host.get_fighter()
#     if fighter:
#         var opponent = fighter.opponent
#         var local_pos = host.obj_local_pos(opponent).x     # :17  uses it
#         if opponent != null and ...                        # :18  checks it
#
# The author knew opponent could be null -- they wrote the check -- and put it
# one line after the use. obj_local_pos opens with obj.update_data()
# (BaseObj.gd:480), which on NIL is a process kill, not a script error.
#
# host.get_fighter() need not return anything in `players`, so sweeping players
# alone cannot cover it. Sweeping the fighters reachable through objs_map does.
func _coop_fix_opponents(site):
	for index in players:
		_coop_repair_opponent(players[index], site, "P" + str(index))
	for key in objs_map:
		var o = objs_map[key]
		if is_instance_valid(o) and o.is_in_group("Fighter"):
			_coop_repair_opponent(o, site, str(key))

func _coop_repair_opponent(p, site, label):
	if not is_instance_valid(p) or is_instance_valid(p.opponent):
		return
	for other in players.values():
		if is_instance_valid(other) and other != p:
			p.opponent = other
			if not _coop_opp_fallback:
				_coop_opp_fallback = true
				print("EnemyLocalCoop: ", site, ": ", label,
					" opponent was NIL — using P", other.id)
			return

func fast_copy_to(game):
	if not game_started:
		return
	var _t = OS.get_ticks_msec()

	# MultiHustle's process_opponents re-forces player.opponent from these
	# indices every simulated tick, so the ghost must share them or evals
	# retarget the wrong fighter after one tick.
	game.current_opponent_indicies = current_opponent_indicies.duplicate(true)

	# ponytail: generalized from hardcoded p1/p2 to every player, so this fast
	# path (fighter_fast_copy per player) replaces MultiHustle's copy_to (full
	# vanilla Fighter.copy_to deep copy) for 3-4 player coop — this per-eval
	# copy was the dominant cost of each AI decision.
	# THE CRASH, take three. Four full dumps, all NIL.update_data(): Dictionary.has()
	# is true for a key whose VALUE is null, so a ghost player that failed to build
	# passed this guard and `gf.update_data()` below ran on NIL — a native process
	# kill, not a script error. MultiHustle plants exactly such nulls (its copy_to
	# writes `objs_map[...] = null` for disabled objects), so "key exists" was never
	# the question; "is there an object" is. is_instance_valid answers that and
	# covers freed fighters too.
	for index in players.keys():
		# both sides, not just the ghost: players[index] can be NIL too, and
		# pf.chara below would kill the process exactly like start_game did.
		if not is_instance_valid(game.players.get(index)) or not is_instance_valid(players[index]):
			continue
		var pf = players[index]
		var gf = game.players[index]
		pf.chara.copy_to(gf.chara)
		gf.update_data()
		fighter_fast_copy(pf, gf)
		gf.hp = pf.hp
	# THE CRASH, found. BaseChar.add_penalty (BaseChar.gd:2827) does
	#     var opp_pos = obj_local_center(opponent)
	# and BaseObj.obj_local_center's first act is `obj.update_data()` — the only
	# update_data in the codebase whose receiver is touched for the FIRST time
	# there, which is why five dumps all named that method with a NIL receiver
	# (any earlier deref would have faulted under a different name). Sadness
	# penalties fire on every whiffed move, so a ghost fighter with a null
	# opponent kills the process within a few simulated ticks.
	# The old code skipped the assignment when the intended opponent was missing,
	# which LEFT the null in place. Same doctrine already used for objs_map below:
	# be TOTAL — any ghost fighter beats NIL. A wrong opponent misprices one
	# throwaway simulation; a NIL ends the match.
	for index in players.keys():
		var gf = game.players.get(index)
		if not is_instance_valid(gf):
			continue
		var want = null
		var real = players.get(index)
		if is_instance_valid(real) and is_instance_valid(real.opponent):
			want = game.players.get(real.opponent.id)
		if is_instance_valid(want):
			gf.opponent = want
		elif not is_instance_valid(gf.opponent):
			for other in game.players.values():
				if is_instance_valid(other) and other != gf:
					gf.opponent = other
					if not _coop_opp_fallback:
						_coop_opp_fallback = true
						print("EnemyLocalCoop: ghost P", index,
							" had no opponent — fell back to P", other.id)
					break
	# The half of the surface the spawn-time repair cannot see. Fighters are not
	# born through on_object_spawned, and CharState extends ObjectState, so a
	# fighter state with a null host crashes on process_hitboxes() exactly like a
	# projectile state does. Both sides get swept: a null on the real fighter is
	# the source, a null only on the ghost means the resync produced it.
	for index in players.keys():
		_coop_fix_state_hosts(players[index], "real P" + str(index))
		_coop_fix_state_hosts(game.players.get(index), "ghost P" + str(index))

	coop_prof.fighters += OS.get_ticks_msec() - _t
	_t = OS.get_ticks_msec()
	clean_objects()

	# ponytail: ghost game is reused between evals now. remove_child + queue_free
	# (not free): immediate free() hard-crashes the engine (refs still held this
	# frame), but a queued-free zombie left in the tree keeps its name and forces
	# Godot to auto-rename the next eval's clone ("3" -> "@3@73588"), breaking
	# the key-based hitbox lookups ("3_HB_0") and crashing. Detach now, free at
	# frame end.
	# CRASH FIX 3: iterate COPIES. remove_child fires tree_exited synchronously,
	# whose handler (_on_obj_exit_tree, connected by on_object_spawned) erases
	# the object from this very array mid-iteration — skipping the next element.
	# The skipped clones were never freed and, after clear(), leaked as live
	# in-tree zombies (hitboxes and all) on the reused ghost, hundreds per
	# decision, until the engine died (c0000005 same offset + RADAR mem leak).
	for object in game.objects.duplicate():
		if is_instance_valid(object):
			if object.get_parent():
				object.get_parent().remove_child(object)
			object.queue_free()
	for fx in game.effects.duplicate():
		if is_instance_valid(fx):
			if fx.get_parent():
				fx.get_parent().remove_child(fx)
			fx.queue_free()
	# sweep any zombies already orphaned in the ghost scene by the bug above:
	# everything under objects_node/fx_node must die with this resync anyway
	for orphan in game.objects_node.get_children() + game.fx_node.get_children():
		if is_instance_valid(orphan):
			orphan.get_parent().remove_child(orphan)
			orphan.queue_free()
	game.objects.clear()
	game.active_objects.clear() # simulation iterates this one; _on_obj_exit_tree never cleans it
	game.effects.clear()
	coop_prof.cleanup += OS.get_ticks_msec() - _t
	_t = OS.get_ticks_msec()
	# THE CRASH, take two — confirmed from the second full dump (same signature:
	# `is_in_group("Fighter")` on a NIL value). A Hitbox's DATA stores its host
	# as a NAME, not a reference (HitboxData.gd: `self.host = state.host.obj_name`),
	# and BaseChar.gd resolves it with a completely unguarded
	#     var host = objs_map[hitbox.host]
	#     var projectile = not host.is_in_group("Fighter")
	# in six places (increment_opponent_combo:1565, launched_by:1631,
	# block_hitbox:1814, emit_hit_by_signal:1387, _is_self_hit:2169,
	# can_counter_hitbox:1720). Wiping objs_map here meant any hitbox still
	# referencing a name we did not re-register — a disabled projectile, one
	# with no scene filename — resolved to null, and the next line called a
	# method on it. Vanilla copy_to never clears this map, and it must not be
	# cleared: every fighter and object shares this one Dictionary by reference.
	#
	# Note a freed object left in the map is SAFE: Godot 3.5 tracks deleted
	# objects, so calling a method on one is a graceful "deleted object" script
	# error. Only a MISSING (or null) entry is fatal. So: never erase, never
	# insert null — stale keys are the cheap price of not crashing.
	# ponytail: entries accumulate for the length of a match (one per spawned
	# object name, a few bytes each); prune only if a long match ever shows it.
	for index in game.players.keys():
		if is_instance_valid(game.players[index]):
			game.objs_map["P" + str(index)] = game.players[index]
	# ponytail: mirror vanilla copy_to — sync the monotonic spawn counter and
	# preserve obj_name, else on_object_spawned renumbers clones on the reused
	# ghost ("3" becomes "4") and state hitbox lookups ("3_HB_0") crash.
	game.objs_spawned_count = objs_spawned_count
	for object in objects:
		if not is_instance_valid(object):
			continue
		# Vanilla skips disabled objects, but then their NAME is never registered
		# in the ghost's objs_map and a hitbox still referencing it resolves to
		# null — the crash described above. Clone a disabled object the first
		# time its name is missing, purely so the name resolves; `disabled` is a
		# copied state variable (BaseObj.state_variables), so the clone stays
		# inert in the simulation, and the entry persists from then on.
		if object.disabled and game.objs_map.has(object.obj_name):
			continue
		# script-spawned objects can lack a scene filename — load("") gives null
		# and .instance() on it error-cascades mid-clone. Skipping the clone is
		# fine; skipping the NAME is what kills the process (see below).
		var packed = load(object.filename) if object.filename else null
		if packed == null:
			_coop_register_stand_in(game, object)
			continue
		var new_obj = packed.instance()
		new_obj.obj_name = object.obj_name
		game.on_object_spawned(new_obj)
		object.copy_to(new_obj)
		# Full dump 260721_112430: NIL.update_data() killed the process with
		# grappling_hook/StickyBomb/StateMachine on the crashing stack — an
		# ObjectState ticking with a null host calls host.update_data() (e.g.
		# DirProjectileDefault._tick) and that's a native crash, not a script
		# error. StateMachine wires state.host from its OWN host at init; if that
		# was null at wiring time the states stay null forever. Repair after the
		# clone and say so, so the log names the object if it ever happens.
		_coop_fix_state_hosts(new_obj, "ghost clone")
	# ponytail: the loop above only registers names still present in `objects`.
	# Every OTHER name the live match knows — a husk reclaim_disabled_husks put
	# back, an object detached since — is absent over here, and a HitboxData still
	# carrying it resolves to NIL on the ghost. That is the crash, in the one place
	# the mod fully owns. Make the ghost's map total with respect to the real one.
	# The stand-in is always a GHOST fighter: BaseChar.launched_by writes
	# host.hitlag_ticks, so a real fighter here would let the simulation reach back
	# out and mutate the live match.
	var ghost_stand_in = _coop_any_ghost_fighter(game)
	if ghost_stand_in != null:
		for key in objs_map:
			if not game.objs_map.has(key) or game.objs_map[key] == null:
				game.objs_map[key] = ghost_stand_in
		# ...and now the ghost's OWN keys, which the loop above cannot reach.
		#
		# MultiHustle/game.gd:103, in its fast_copy_to, does
		#     game.objs_map[str(game.objs_map.size() + 1)] = null
		# for every object it fails to clone. That key exists ONLY on the ghost, so
		# iterating the real map never visits it, and the ghost's map keeps the NIL
		# for as long as the ghost is pooled and reused.
		#
		# GrapplingHookDefault._tick walks exactly this dictionary:
		#     for obj_name in host.objs_map:
		#         var obj = host.objs_map[obj_name]
		#         ...
		#         var obj_pos = host.obj_local_center(obj)
		# and obj_local_center's first act on its argument is obj.update_data()
		# (BaseObj.gd:490) -- a native process kill on NIL. Dump 260721_162131 is
		# that call exactly: update_data, 0 args, receiver NIL, with
		# grappling_hook.gd innermost on the stack and 'object_data'/'state_data'
		# (the keys update_data itself writes) still sitting in the frame from the
		# self.update_data() one line above.
		#
		# Doctrine as everywhere else here: never erase a key, never leave a NIL.
		# A stale stand-in misprices one throwaway simulation; a NIL ends the match.
		var nulled = 0
		for key in game.objs_map.keys():
			if game.objs_map[key] == null:
				game.objs_map[key] = ghost_stand_in
				nulled += 1
		if nulled > 0 and not _coop_ghostmap_fixed:
			_coop_ghostmap_fixed = true
			print("EnemyLocalCoop: ghost objs_map had ", nulled,
				" NIL entr(y/ies) absent from the real map — replaced with ",
				ghost_stand_in.obj_name)

	# Nobody holds a NIL creator, and this has to run AFTER the total map fill
	# above -- which is the bug. BaseObj.copy_to resolves `creator` through
	# objs_map[creator_name], and the clone loop runs BEFORE the map is complete,
	# so an object cloned early whose creator's name only arrives later resolves
	# to NIL and keeps it for the whole simulation.
	#
	# That NIL is lethal in the same one-line way as the others: of the 16
	# unguarded first-touch callers of obj_local_pos/obj_local_center, the ones
	# that are not `host.opponent` all pass `creator` -- Orb.get_target_pos:65,
	# SparkBombDefault:47, SparkBombExplode:10 -- and obj_local_center's first act
	# on its argument is obj.update_data(). Build 48 ruled out the opponent half
	# by sweeping it at both process_opponents and ghost_tick and never once
	# firing, in a match that still died on NIL.update_data().
	for object in game.objects:
		if not is_instance_valid(object) or is_instance_valid(object.get("creator")):
			continue
		var cname = object.get("creator_name")
		var fixed_creator = game.objs_map.get(cname) if cname else null
		if not is_instance_valid(fixed_creator):
			fixed_creator = ghost_stand_in
		if not is_instance_valid(fixed_creator):
			continue
		object.creator = fixed_creator
		if not _coop_creator_fixed:
			_coop_creator_fixed = true
			print("EnemyLocalCoop: ghost object '", object.obj_name,
				"' had NIL creator (name ", cname, ") — using ",
				fixed_creator.obj_name)

	game.camera.limit_left = camera.limit_left
	game.camera.limit_right = camera.limit_right
	coop_prof.objects += OS.get_ticks_msec() - _t

# An object we could not clone into the ghost must STILL leave a resolvable name
# behind. Confirmed from all five crash dumps: the faulting instruction is the
# "method not found" path of Variant::call_ptr, called as is_in_group("Fighter")
# on a value of type NIL. Godot's release build has no null check there — it is
# inside #ifdef DEBUG_ENABLED — so `objs_map[missing_name].is_in_group(...)`
# (BaseChar.gd:1388/1566/1632/1815) is a hard process kill, not a script error.
# Note the asymmetry that makes this so easy to get wrong: a method call on a
# null OBJECT is checked and returns a clean error; only a NIL is fatal, and a
# Dictionary miss yields exactly NIL.
#
# The stand-in is the GHOST's own fighter for that object's id — never the real
# one, because BaseChar.launched_by writes host.hitlag_ticks and would reach back
# out of the simulation into the live match. The hit then reads as melee instead
# of projectile, the same trade _coop_patch_host already makes in BaseChar.gd.
func _coop_register_stand_in(game, object):
	if game.objs_map.has(object.obj_name) and game.objs_map[object.obj_name] != null:
		return
	var oid = object.get("id")
	if oid != null and game.players.has(oid) and is_instance_valid(game.players[oid]):
		game.objs_map[object.obj_name] = game.players[oid]
		return
	# ponytail: this function USED to end here, which made it best-effort — an
	# object with no id, or one whose owner the ghost never built, left the name
	# unregistered and the process died on the next lookup. Registration must be
	# TOTAL: any ghost fighter beats NIL. A wrong host misprices one hit inside a
	# throwaway simulation; a NIL kills the game.
	var fallback = _coop_any_ghost_fighter(game)
	if fallback != null:
		game.objs_map[object.obj_name] = fallback

# Any live fighter belonging to `game` — used as the last-resort objs_map value so
# a name never resolves to NIL. Callers must pass the GHOST, never the real match.
func _coop_any_ghost_fighter(game):
	for p in game.players.values():
		if is_instance_valid(p):
			return p
	return null


# Deep copy one fighter's values into a target Fighter object.
func fighter_fast_copy(copy_from, copy_target):
	
	# BASE OBJECT COPY, WITH CHANGES
	
	if not copy_from.initialized:
		copy_from.init()
	var current_state = copy_from.current_state()

	copy_target.state_machine.starting_state = current_state.name
	copy_target.spawn_data = current_state.copy_data()
	copy_target.set_pos(copy_from.get_pos().x, copy_from.get_pos().y)
	# same has()-vs-null trap as the ghost-player guard: a name mapped to null
	# would install a null creator, which the projectile scripts deref unguarded
	if copy_from.creator_name and is_instance_valid(copy_target.objs_map.get(copy_from.creator_name)):
		copy_target.creator = copy_target.objs_map[copy_from.creator_name]
	copy_target.init()
	copy_target.update_data()
	for variable in copy_from.state_variables:
		var v = copy_from.get(variable)
		if v is Array or v is Dictionary:
			copy_target.set(variable, v.duplicate(true))
		else :
			copy_target.set(variable, copy_from.get(variable))
	

	#Initial here takes 0.001s
	
	copy_target.change_state(current_state.state_name, current_state.data)


	
	# I'm pretty sure this loop is never actually used, but it sure does take a while....
	
	#for state in copy_target.state_machine.states_map:
	#	copy_from.state_machine.states_map[state].copy_to(copy_target.state_machine.states_map[state]) 
	

	# ponytail: fighter_fast_copy is now called repeatedly on a reused ghost
	# fighter (not a fresh one), so these must clear before repopulating or
	# they grow unbounded every call and eventually crash the ghost sim.
	copy_target.state_machine.states_stack.clear()
	for state in copy_from.state_machine.states_stack:
		# modded chars can push runtime-created states the fresh ghost lacks
		if copy_target.state_machine.states_map.has(state.name):
			copy_target.state_machine.states_stack.append(copy_target.state_machine.states_map[state.name])

	copy_target.current_state().current_tick = current_state.current_tick

	


	copy_target.stage_width = copy_from.stage_width





	copy_target.chara.update_grounded()


	copy_target.update_data()
	copy_target.sprite.rotation = copy_from.sprite.rotation
	copy_target.set_facing(copy_from.get_facing_int())
	var pos = copy_from.get_pos()
	# modded chars can grow extra hitboxes on the live fighter that the fresh
	# ghost fighter doesn't have — only walk the shared range
	for i in range(min(copy_from.hitboxes.size(), copy_target.hitboxes.size())):
		copy_target.hitboxes[i].hit_objects = copy_from.hitboxes[i].hit_objects.duplicate()
		if copy_from.hitboxes[i].active:
			copy_target.hitboxes[i].activate()
			copy_target.hitboxes[i].tick = copy_from.hitboxes[i].tick
			copy_target.hitboxes[i].enabled = copy_from.hitboxes[i].enabled
			copy_from.hitboxes[i].copy_to(copy_target.hitboxes[i])
			copy_target.hitboxes[i].update_position(pos.x, pos.y)
	copy_from.hurtbox.copy_to(copy_target.hurtbox)
	copy_target.projectile_invulnerable = copy_from.projectile_invulnerable
	copy_target.invulnerable = copy_from.invulnerable

	copy_from.chara.copy_to(copy_target.chara)
	copy_target.set_facing(copy_from.get_facing_int())



	copy_target.state_machine.queued_states.clear()
	copy_target.state_machine.queued_data.clear()
	for state in copy_from.state_machine.queued_states:
		copy_target.state_machine.queued_states.append(state)
	for datum in copy_from.state_machine.queued_data:
		copy_target.state_machine.queued_data.append(datum)
		

	for state in copy_target.state_machine.states_map:
		if copy_from.state_machine.states_map.has(state):
			copy_from.state_machine.states_map[state].copy_hurtbox_states(copy_target.state_machine.states_map[state])
		


	
	copy_target.logic_rng = BetterRng.new()
	copy_target.logic_rng_static = BetterRng.new()
	
	copy_target.logic_rng.seed = copy_from.logic_rng_seed
	copy_target.logic_rng_static.seed = copy_from.logic_rng_static_seed
	
	copy_target.logic_rng.state = copy_from.logic_rng.state
	copy_target.logic_rng_static.state = copy_from.logic_rng_static.state
	
	
	
	# BASE FIGHTER COPY
	

	copy_target.got_parried = copy_from.got_parried
	copy_target.colliding_with_opponent = copy_from.colliding_with_opponent
	copy_target.has_hyper_armor = copy_from.has_hyper_armor
	copy_target.has_projectile_armor = copy_from.has_hyper_armor
	copy_target.has_projectile_armor = copy_from.has_projectile_armor
	copy_target.blockstun_ticks = copy_from.blockstun_ticks
	copy_target.blocked_hitbox_plus_frames = copy_from.blocked_hitbox_plus_frames
	copy_target.stance = copy_from.stance
	copy_target.current_state().interrupt_frames = current_state.interrupt_frames.duplicate(true)
	copy_target.update_data()

	var facing = copy_from.get_facing_int()
	copy_target.set_facing(facing, true)

	copy_target.update_data()

# ponytail: DELETED fast_start_game (was here, ~190 lines). Dead code inherited
# from the 1v1 EnemyAI mod: nothing in this mod, in MultiHustle, or in the ghost
# path called it (setup_ghost_game uses start_game). It also built P1/P2 only and
# set objs_map = {P1, P2} — a 2-player map that, had anything ever reached it in a
# 2v1/2v2 match, produced exactly the missing-name NIL this build is chasing.
