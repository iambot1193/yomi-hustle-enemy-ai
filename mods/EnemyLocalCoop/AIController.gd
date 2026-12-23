extends Node2D

# ============================================================================
# MODULES — one switch per behaviour. Turn one off and only that behaviour
# stops; nothing else in the file reads these except at its own site.
# ============================================================================
# The AI works with EVERY module off: that bare mode is the original workshop
# AI (price every legal move one ply deep, play the best one). Each module adds
# one thing on top. So when a build misbehaves, switch them off from the bottom
# up — the first one whose removal fixes it is the culprit, and the AI still
# plays while you bisect.
#
#   MOD_PREDICT_OPPONENT   guess the opponent's move first, then answer it.
#                          Hard/Boss only. Costs a full second pass.
#   MOD_DEEP_PASS          Boss only: re-read the opponent against the move we
#                          just chose, then choose again. A third and fourth pass.
#   MOD_DEPTH_SCALING      simulate fewer frames on low tiers / in 2v2.
#                          OFF: every tier reads the full FRAMES_TO_SIMULATE.
#                          This one is why the AI turtled — see eval_move.
#   MOD_VARIANT_CAP        cap how many input variants of one move get priced
#                          (Jump alone fans out into 8).
#   MOD_CANDIDATE_ROTATION rotate which move gets priced first each turn, so a
#                          search cut short by the clock doesn't always drop the
#                          same tail of the move list.
#   MOD_LATENCY_BUDGET     stop pricing once MAX_DECISION_MS is spent and play
#                          the best move found so far. OFF = price everything,
#                          however long it takes.
export var MOD_PREDICT_OPPONENT = true
# ponytail: DEFAULT OFF. This is passes 3 and 4 of four, so at Boss it doubles
# the cost of every decision — with four bots that was measured as roughly half
# of a ~3.5s per-turn freeze — and it buys the least: a re-read of the opponent
# against a move we already chose. Turn it on for a slower, slightly sharper Boss.
export var MOD_DEEP_PASS = false
# ponytail: DEFAULT OFF, and this is the "defesa infinita" fix. With it on, Easy
# in 2v2 read 35 * 0.4 * 0.65 = 9 frames ahead, floored to 20 — shorter than most
# attacks take to start up, connect and recover. So the sim never saw a hit land:
# every attack priced as pure downside, "Continue" scored ~0 and won, and four
# fighters stood still. Depth is not the knob to trim; it has no headroom.
export var MOD_DEPTH_SCALING = false
export var MOD_VARIANT_CAP = true
export var MOD_CANDIDATE_ROTATION = true
export var MOD_LATENCY_BUDGET = true
#   MOD_MOVE_VARIETY       remember our own last few moves and dock a candidate
#                          that repeats one. Without it a repeating position
#                          gives a repeating move forever — see get_best_move.
export var MOD_MOVE_VARIETY = true
# In eval points. Evals in play run roughly -30..+30, so this is big enough to
# lose a tie and small enough that a genuinely dominant move still wins.
export var REPEAT_PENALTY = 25.0
# How many of our own past moves count. 3 breaks the A-A-A and A-B-A-B loops
# without stopping a move from coming back a few turns later.
export var REPEAT_MEMORY = 3
var _recent_moves = []

var target_player = null
# ponytail: which player this controller drives. Set per-instance in the .tscn
# (AIController.tscn = 2, AIControllerP4.tscn = 4) so one script covers both the
# 2v1 lone AI (P2) and the 2v2 second AI (P4). Assigned into `id` in _ready.
export var ai_id = 2
var id = 0

var queued_action = null
var queued_data = null
var queued_extra = null

var ghost_game = null
var main = null
var ai_viewport = null   # private home for ghost_game; MH wipes %GhostViewport
var game = null
var action_buttons_cache = {}
# move name -> possible input data, rebuilt each decision (see get_option_data)
var option_data_cache = {}

# ponytail: HARD LATENCY BUDGET. Every candidate move costs a full ghost resync
# (all fighters deep-copied, all objects recloned) plus a simulation, so the
# decision cost scales with moves x input-variants x passes and can hit seconds —
# which reads as the game freezing every turn. Once the budget is spent the
# button loop stops and the AI plays the best move it has found so far, which is
# always a valid answer. Raise for a smarter but slower AI.
# The budget is PER PASS, not per decision: Easy/Normal make a single pass, so
# they are bounded by this number, while Hard/Boss buy their extra
# opponent-reading passes at the same price each. A per-decision budget would
# let the opponent sweep eat it all and leave the AI one candidate move for its
# own turn — the pass that actually matters.
# Per pass, then split across the bots sharing the frame (see _out_of_time).
# 400 / 4 bots = 100ms a pass, so a 2-pass turn costs ~800ms of freeze for the
# whole lobby instead of the ~3.5s that 220-per-bot-per-pass actually bought.
export var MAX_DECISION_MS = 400
var _pass_start_ms = 0
var _eval_count = 0
var _cand_total = 0
var _cand_offset = 0
var _coop_cands_dumped = false
var _resync_ms = 0
# ponytail: _sim_ticks summed BOTH simulation loops -- eval_move's lookahead and
# get_block_data's parry probe -- so "ticks per eval" never measured lookahead
# depth and I read it wrong for several builds. Split, and record where the
# lookahead loop actually stops: if it breaks on both-fighters-actionable well
# before frames_to_simulate, then the depth cap is not what bounds the horizon
# and no amount of raising it will change how the AI plays.
var _sim_ticks = 0        # kept: total, so old log lines stay comparable
var _sim_ticks_eval = 0   # lookahead loop only
var _sim_ticks_block = 0  # get_block_data probe only
var _eval_depth_cap = 0   # frames_to_simulate the lookahead was allowed
var _eval_loops = 0       # lookahead loops run; ticks_eval/loops vs cap tells the story
# This controller's own share of the resync cost, accumulated as deltas in
# setup_ghost_game. Per-controller on purpose — see the note there.
var _prof = {"fighters": 0, "objects": 0, "cleanup": 0}

func _prof_reset():
	_prof = {"fighters": 0, "objects": 0, "cleanup": 0}

func _prof_breakdown():
	return " [fighters " + str(_prof.fighters) + " objs " + str(_prof.objects) + " clean " + str(_prof.cleanup) + "]"

# How many AI controllers share this Game, and therefore this frame. Counted
# once; controllers for absent players free themselves before any decision runs,
# and a stale-high count only makes the budget more conservative.
var _ai_share = 0
func _ai_count():
	if _ai_share <= 0:
		var g = get_parent()
		if not is_instance_valid(g):
			return 1
		for c in g.get_children():
			if c.get("ai_id") != null:
				_ai_share += 1
		_ai_share = int(max(1, _ai_share))
	return _ai_share

func _out_of_time():
	# MAX_DECISION_MS is a budget PER PASS, and every bot on the Game spends it
	# in the same frame. At Boss that is 4 passes each, so four bots meant
	# 16 x MAX_DECISION_MS of freeze in one turn — measured ~3.5s, which is the
	# lag. Divide by the number of bots so the constant means what its name says:
	# milliseconds of freeze per turn, not per bot per pass.
	return OS.get_ticks_msec() - _pass_start_ms > MAX_DECISION_MS / _ai_count()

# To check UIElements against to see if they have the same script as the 3 default ones
# ponytail: lazy. As a member initializer this instanced a whole scene for EVERY
# AIController ever created — including the one our game.gd adds to each of the
# ~300 throwaway ghost Games MultiHustle builds per session, which self-destruct
# in _ready and never touch it. The instance is not a child of anything, so those
# never got freed: ~300 orphaned Control trees per session. Only the real
# controller ever reaches get_data_structure, so build it there.
var checkable_menu = null

func _checkable_menu():
	if not is_instance_valid(checkable_menu):
		checkable_menu = preload("res://EnemyLocalCoop/AICheckableUIData.tscn").instance()
	return checkable_menu

var difficulty = 1
# Diagnostic bisect (ESTADO_ATUAL §2). Set from ModOptions in _ready. See _random_move.
var random_ai = false
# ponytail: perf measurement toggle — prints each decision's wall-clock time,
# flip off once tuning is done. Use this number to judge if the Hard/Boss
# tiers need the variant-cap/sim_factor trims or if the redundant-pass cut
# already made them fast enough.
export var log_decision_time = true
var experimental_speedup = true
var trash_talk = false
var generate_messages = false



export  var _c_AI_variables = 0
# Frames simulated when evaluating a move
export var FRAMES_TO_SIMULATE = 35
# never read shallower than this, whatever difficulty/player-count scaling says
export var MIN_FRAMES_TO_SIMULATE = 20
# States to not simulate
export var states_to_ignore = ["Taunt", "DefensiveBurst"] 
# Stop eval immediately if a move causes hp to drop below 0
export var prevent_self_destruction = true 
# Amount to multiply the super level of a move by at evaluation. 
export var SUPER_MODIFIER = -0.5
# Amount to multiply the distance a move closes by at evaluation
export var DISTANCE_MODIFIER = 0.1
# Amount to multiply the damage a move does by at evaluation
export var DAMAGE_MODIFIER = 1
# Amount by which to multiply the frame advantage a move causes at evaluation
export var FRAME_ADVANTAGE_MODIFIER = 20

# Variables for /em messages
export var TICKS_BETWEEN_MESSAGES = 500
var ticks_at_last_message = 0
var starters = []
var successors = {}
var rng
var lines = []

# Modifiers for the eval of specific moves. 
# Key is the name of a state, value is a dictionary of operation and amount.
# Use either + or * operators with the given amount. 
# This modifier is the last applied thing to a move eval.
# Place the operation inside a key of "positive" or "negative" to have it only
# fire when the eval is already positive or negative.
var state_specific_modifiers = {
										"WhiffInstantCancel": {"operation": "*", "amount":0},
										"InstantCancel": {"operation": "*", "amount":0},
										"Roll": {"operation": "*", "amount":0.5},
										"Burst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										"DefensiveBurst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										"OffensiveBurst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										}
										
var quick_data_lookup = {
	"SuperJump":["homing"],
	"Grab":{"Dash":[true, false], "Direction":[{"x":1, "y":0}, {"x":-1, "y":0}], "Jump":[false]},
	#"DashForward":{"AutoCorrect":[true], "Distance":[{"x":0}, {"x":100}, {"x":50}]},
	"ParryHigh":["Parry"],
	"Jump":[{"x":0, "y":-100}, {"x":-87, "y":-50}, {"x":87, "y":-50}, #Largest jump in directions
		{"x":45, "y":-89}, {"x":-54, "y":-84}, #Diagonal
		{"x":0, "y":-69}, {"x":-60, "y":-35}, {"x":60, "y":-35}], #Short hops
}


var multihustle = false


func _ready():
	
	game = get_parent()

	if game.is_ghost:
		#game.disconnect("player_actionable", self, "_start_decision_thread")
		self.queue_free()
	else:
		if main == null:
			main = find_parent("Main")
		if !multihustle and main.has_method("MultiHustle_AddData"):
			print("AI: Multihustle detected!")
			multihustle = true
			
		# ponytail: AI drives P2, the lone enemy. In MultiHustle's 3-player spawn,
		# P1 (-d) and P3 (-2d) both land on the left while P2 (+d) sits alone on
		# the right — so P1+P3 are the human allies (see ALLY_IDS in game.gd) and
		# P2 is the AI. This node drives P2 (2v1) or P4 (2v2) per its ai_id. No
		# target_player dropdown; only difficulty/perf/chat come from ModOptions.
		id = ai_id

		# UNSTICK. ReplayManager is an autoload, so this flag outlives the match.
		# It is set around a decision to keep the engine quiet, and anything that
		# leaves it true (an aborted function, a match torn down mid-decision)
		# poisons EVERY LATER MATCH in the session: a log with five match starts
		# showed the first one playing normally and the four after it dead —
		# controllers built and connected, but player_actionable never fired again,
		# so no turn ever became actionable. Clearing it here costs nothing when it
		# is already false and rescues the session when it is not.
		# ponytail: this is a hypothesis-driven guard, not a proven root cause — the
		# stall was never reproduced under a debugger. If the dead-match symptom
		# survives this line, the flag was innocent; delete it and look elsewhere.
		ReplayManager.resimulating = false

		# Difficulty from ModOptions dropdown (index 0-3 = Easy/Medium/Hard/Boss maps
		# straight onto the tier scale). trash_talk/generate_messages stay off.
		var ModOptions = main.get_node("ModOptions")
		if ModOptions != null:
			var difficulty_int = ModOptions.get_setting("_EnemyLocalCoopOptions", "difficulty")
			if difficulty_int != null:
				difficulty = difficulty_int
			var rnd = ModOptions.get_setting("_EnemyLocalCoopOptions", "random_ai")
			if rnd != null:
				random_ai = rnd
		if random_ai:
			print("EnemyLocalCoop: AI ", id, " RANDOM MODE (no ghost simulation)")

		# fast_copy_to now loops every player (fighter_fast_copy each) and syncs
		# current_opponent_indicies, so the fast path is safe under MultiHustle.
		# If ghost predictions ever look corrupted, flip experimental_speedup to
		# false to fall back to MultiHustle's slow full copy_to.

		game.connect("player_actionable", self, "_start_decision_thread")
		
		if trash_talk: # Train babbler
			rng = BetterRng.new()
			
			var file = File.new()
			file.open("res://EnemyLocalCoop/messages.txt", file.READ)
			var content = file.get_as_text()
			
			lines = content.split("\n")

			for x in lines:
				var line = x.to_lower().split(" ")
				line.append("EOL")
				if len(line) >= 3:
					starters.append(line[0])

					for word_idx in range(0, len(line)-1):
						if line[word_idx] in successors:
							successors[line[word_idx]].append(line[word_idx+1])
						else:
							successors[line[word_idx]] = [line[word_idx+1]]






func _exit_tree():
	# ghost_game lives under Main's persistent GhostViewport, not under this
	# match's Game — release it when the match (and this controller) ends.
	if ghost_game and is_instance_valid(ghost_game):
		ghost_game.queue_free()
		ghost_game = null
	# never entered the tree, so nothing frees it with the match — orphan leak.
	# queue_free, not free: we are inside tree teardown here and an immediate
	# free is the exact hazard this whole hunt has been about.
	if is_instance_valid(checkable_menu):
		checkable_menu.queue_free()
		checkable_menu = null

func debug_print(message):
	# Uncomment this for a "thought process" breakbown
	#print(message)
	pass

		
func _start_decision_thread():

	if !target_player:
		target_player = get_parent().get_player(id)
		if target_player:
			target_player.connect("action_selected", self, "_edit_queue")
			print("AI: Controller ready!")
			_make_move_visible()
		else:
			print("AI: Disabled")
			get_parent().disconnect("player_actionable", self, "_start_decision_thread")
			self.queue_free()
	else:
		_make_move_visible()

# Flip the "..." on this AI's overhead bar around the decision.
func _make_move_visible():
	var g = get_parent()
	if g and g.has_method("coop_thinking"):
		g.coop_thinking(id, true)
	if random_ai:
		_random_move()
	else:
		make_move()
	if g and g.has_method("coop_thinking"):
		g.coop_thinking(id, false)

# Diagnostic mode. Picks a legal move at random and submits it, touching NONE of
# the simulation machinery: no setup_ghost_game, no eval_move, no get_block_data,
# no simulate_one_tick, so no ghost Game is ever instanced. The whole crash in
# ESTADO_ATUAL §2 sits under those calls — if it still happens with this on, the
# stack recovered from the dump is not the whole story and §2.6's mitigation would
# have been useless anyway. Everything else about the mod (teams, HUD, submit path)
# runs unchanged, so this isolates exactly one variable.
func _random_move():
	var prep = _prepare_decision()
	queued_action = "Continue"
	queued_data = null
	queued_extra = prep.extra_out
	# limit_by_difficulty false: the full legal move list, same set the search sees
	var cands = _candidate_buttons(id, false)
	if not cands.empty():
		var button = cands[target_player.randi_range(0, cands.size() - 1)]
		var variants = get_option_data(button.action_name, prep.extra,
			button.state.data_ui_scene if button.state != null else null, game.get_player(id))
		# "Parry" is a placeholder that only get_block_data can resolve, and that
		# ticks the ghost — the one thing this mode exists to avoid. Drop it and
		# fall through to Continue if it was the only variant.
		var usable = []
		for v in variants:
			if not (typeof(v) == TYPE_STRING and v == "Parry"):
				usable.append(v)
		if not usable.empty():
			queued_action = button.action_name
			queued_data = usable[target_player.randi_range(0, usable.size() - 1)]
	target_player.queued_action = queued_action
	target_player.queued_data = queued_data
	if multihustle:
		call_deferred("_auto_submit")
	if log_decision_time:
		print("EnemyLocalCoop: AI ", id, " random -> ", queued_action,
			" (of ", cands.size(), " candidates)")

# ============================================================================
# Incremental decision engine — "think while the human thinks"
# ============================================================================
# A decision costs one full ghost resync per candidate move, and a resync cannot
# be split in half, so doing them all at once freezes the game for as long as it
# takes. The turn structure hands us the fix for free: the human spends seconds
# picking a move, and the real match state is frozen for that whole window —
# exactly the state the resync copies. So evaluate candidates a few per frame
# during that window and the work lands in time that was already idle.
#
# The frame cost is therefore ONE evaluation, not the whole search. Today that
# is still ~90ms (a visible dip while the menu is open, instead of a dead
# freeze); nearly all of it is the resync, so making the resync cheap is what
# turns this smooth — this engine gets faster for free when that lands.
#
# The AI submits its turn only when it is done, and the turn cannot resolve
# until it does, so nothing races ahead of the answer. If the humans have
# already submitted, we speed up: the turn is now waiting on us.
# ============================================================================
# The incremental "think across frames" engine used to live here. REMOVED.
# ============================================================================
# It spread a decision over frames to avoid freezing, and cost two turn-breaking
# bugs to do it:
#   1. Only its LAST stage picked our own move; on Hard/Boss the first stage is
#      an opponent read, and the 3000ms wall clock always expired inside it, so
#      every bot submitted the provisional "Continue" -- the "defesa infinita".
#   2. It toggled the ReplayManager.resimulating global every frame instead of
#      once per decision, a stall vector that outlives the match (see _ready).
# And it was never needed: measured 8 evals = 58ms of resync + 176 sim ticks,
# roughly 150ms of real work, which it stretched over 3069ms of wall clock.
# Synchronous is both simpler and, in wall-clock terms, ~20x faster. The freeze
# it was built to prevent is bounded instead by MAX_DECISION_MS per pass.
func _edit_queue(_action, _data, _extra):
	target_player.queued_action = queued_action
	target_player.queued_data = queued_data
	target_player.queued_extra = queued_extra

# Confirms the AI player's turn through the same path a human "Go" click uses,
# so the turn advances without anyone touching P2's UI. on_action_submitted
# emits action_selected -> fighter.on_action_selected (records input, marks the
# turn done); _edit_queue also fires and re-applies the same queued values.
func _auto_submit():
	var manager = Network.multihustle_action_button_manager
	if manager == null or not is_instance_valid(manager):
		return
	var ai_buttons = manager.action_buttons_left.get(id)
	if not is_instance_valid(ai_buttons):
		ai_buttons = manager.action_buttons_right.get(id)
	if is_instance_valid(ai_buttons):
		ai_buttons.on_action_submitted(queued_action, queued_data, queued_extra)
	
# Everything a decision needs before any simulation: who to target, and the DI
# that goes out with the move. Cheap, and identical for both the synchronous and
# the incremental path, so they share it.
func _prepare_decision():
	option_data_cache.clear()   # fighter state changed since last decision
	if game == null:
		game = get_parent()
	if multihustle:
		var closest_dist = 999999
		var closest_opponent = target_player.opponent
		for player in game.players.values():
			# ponytail: was comparing against `self` (the AIController node, never
			# equal to a Fighter) instead of target_player — distance-to-self is
			# always 0, so the AI would always "target" itself and never a real
			# opponent. Never triggered before since the old mod defaulted to
			# target_player Off.
			# ponytail: skip allies too — in 2v2 the AI's closest player is its own
			# teammate (P2 at +d neighbours P4 at +2d), so without this the AI targets
			# its partner and the ally-guard eats the hit, wasting the turn.
			if player != target_player and not game.are_allies(id, player.id):
				var opponent_dist = sqrt(pow(player.get_pos().x - target_player.get_pos().x, 2) + pow(player.get_pos().y - target_player.get_pos().y, 2))
				if opponent_dist < closest_dist:
					closest_opponent = player
					closest_dist = opponent_dist
		target_player.opponent = closest_opponent
		debug_print("AI of ID " + str(id) + " chooses to target player ID " + str(target_player.opponent.id))
	var ai_pos = target_player.get_pos()
	var opponent_pos = target_player.opponent.get_pos()
	var di = di_as_percentage_int_vec(Vector2(ai_pos.x - opponent_pos.x, ai_pos.y - opponent_pos.y).normalized())
	return {
		"di": di,
		"extra": {"DI":di, "feint":false, "prediction":-1, "reverse":false},
		# ponytail: "opponent" key makes MultiHustle's process_opponents respect the
		# AI's closest-target pick every tick — without it, it forces the AI back onto
		# its default opponent (P1) each frame, ignoring the choice above.
		"extra_out": {"DI":di, "feint":false, "prediction":-1, "reverse":false,
			"opponent":target_player.opponent.id},
	}

# Decicion making code. Calls ActionSelected
func make_move():

	var decision_start_ms = OS.get_ticks_msec()
	_eval_count = 0
	_resync_ms = 0
	_sim_ticks = 0
	# these three used to be zeroed by the deleted incremental engine, so with it
	# gone they only ever grew and the depth figure in the log became meaningless
	_sim_ticks_eval = 0
	_sim_ticks_block = 0
	_eval_loops = 0
	_cand_total = 0
	_cand_offset += 1          # walks MOD_CANDIDATE_ROTATION's window each turn
	_prof_reset()
	var prep = _prepare_decision()
	var di = prep.di
	var temp_extra = prep.extra
	ReplayManager.resimulating = true # Not strictly necessary but stops Godot errors
	debug_print("============================================================")


	var choice = {"action":"Continue", "data":null}
	var opponent_action = choice.action
	var opponent_data = choice.data

	# MODULE: MOD_PREDICT_OPPONENT. A SECOND full pass over every move, so it
	# doubles the cost of a decision — only Hard/Boss pay for it. Below that the
	# AI assumes the opponent continues, which is what a weaker player does anyway.
	# NOTE this pass feeds eval_move's frame-advantage damping: when the assumed
	# opponent action is "Continue" the ghost opponent idles and is "ready" at tick
	# 1 every time, which would read as a huge frame disadvantage for any committed
	# move. eval_move damps the weight in that case rather than trusting it.
	var do_opp_sweep = MOD_PREDICT_OPPONENT and difficulty >= 2
	if do_opp_sweep and (target_player.bursts_available > 0 or target_player.opponent.combo_count <= 0):
		choice = get_best_move(temp_extra, target_player.opponent.id, 0.2, difficulty>=2, true, false)
		opponent_action = choice.action
		opponent_data = choice.data

	
	debug_print("Choosing " +opponent_action+" with data " + str(opponent_data))
	debug_print("++++++++++++++++++++++++++++++++++++++++++++++++++++")
	
	# Next, pick your own move
	
	# ponytail: easy (tier 0, post difficulty-shift) gets a huge leeway so it
	# picks semi-randomly among mediocre moves; tune 0.5 up/down to taste
	var self_leeway = 0.8 if difficulty == 0 else 0.15 if difficulty == 1 else 0.01
	# ponytail: Boss no longer excludes type-0 moves for itself either — false
	# for every tier now, all difficulties pick from the full move list
	choice = get_best_move(temp_extra, id, self_leeway, true, false, true, opponent_action, opponent_data)
	target_player.queued_action = choice.action
	target_player.queued_data = choice.data
	
	# MODULE: MOD_DEEP_PASS (Boss only) — passes 3 and 4: re-read the opponent
	# against the move we just picked, then pick again knowing that answer.
	# ponytail: if self ended up choosing Continue, this pass would assume the
	# exact same "self plays Continue" input as pass 1 above and re-simulate an
	# identical result. Skip it — pass 1's opponent_action/opponent_data already
	# holds the answer, no quality lost.
	if MOD_DEEP_PASS and difficulty == 3 and target_player.opponent.combo_count <= 0 and choice.action != "Continue":
		debug_print("xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx")
		choice = get_best_move(temp_extra, target_player.opponent.id, 0.1, difficulty>=2, true, true, target_player.queued_action, target_player.queued_data)
		opponent_action = choice.action
		opponent_data = choice.data
		debug_print("Choosing " +opponent_action+" with data " + str(opponent_data))
		debug_print("++++++++++++++++++++++++++++++++++++++++++++++++++++")
		choice = get_best_move(temp_extra, id, 0.01, true, false, true, opponent_action, opponent_data)
		#target_player.queued_action = choice.action
		#target_player.queued_data = choice.data
	
	ReplayManager.resimulating = false

	queued_action = choice.action
	queued_data = choice.data

	# MODULE: MOD_MOVE_VARIETY — remember what we just played, for the penalty in
	# get_best_move. Only when there was something to choose BETWEEN: in hitstun
	# the game offers one legal button and the "decision" is forced, so recording
	# those would fill the whole memory with Continue and spend the penalty on the
	# one case where it can change nothing anyway.
	if MOD_MOVE_VARIETY and _cand_total > 1:
		_recent_moves.push_back(queued_action)
		while _recent_moves.size() > REPEAT_MEMORY:
			_recent_moves.pop_front()

	# ponytail: "opponent" key makes MultiHustle's process_opponents respect the
	# AI's closest-target pick every tick — without it, it forces the AI back onto
	# its default opponent (P1) each frame, ignoring the choice above.
	queued_extra = {"DI":di, "feint":choice.feint if target_player.feints > 0 else false, "prediction":-1, "reverse":false, "opponent":target_player.opponent.id}
	debug_print("Extra is " + str(queued_extra))

	# ponytail: MultiHustle disabled dummy auto-submit, so nothing confirms the
	# AI's turn — the human would have to cycle the UI to P2 and press Go every
	# round. Submit it ourselves so P1/P3 are the only panels a human touches.
	# Deferred to avoid re-entering the turn machinery mid player_actionable emit.
	if multihustle:
		call_deferred("_auto_submit")

	# ponytail: REMOVED `main.call_deferred("_start_ghost")` (inherited from the
	# 1v1 mod). That is MultiHustle's *visible* prediction ghost — the human's
	# preview — and kicking it here rebuilt a whole Game (instancing every
	# character again) plus a full deep copy, per AI, per turn. The logs showed
	# 10 Game instantiations for 4 decisions: a big chunk of the freeze, spent on
	# a preview of the AI's own hidden move that nobody asked for. MultiHustle
	# still refreshes it from on_action_clicked whenever a human picks a move.
	# Put this line back if the preview ever feels stale.

	if trash_talk and ((ticks_at_last_message - game.get_ticks_left() >= TICKS_BETWEEN_MESSAGES) or ticks_at_last_message == 0):
		ticks_at_last_message = game.get_ticks_left()
		var message = generate_message()
		target_player.emote(message)

	if log_decision_time:
		var total = OS.get_ticks_msec() - decision_start_ms
		var sim_ms = total - _resync_ms
		var breakdown = _prof_breakdown()
		# depth = how deep the lookahead actually got vs how deep it was allowed.
		# If actual << cap the cap is not what bounds the horizon, and raising
		# FRAMES_TO_SIMULATE is wasted motion. `cands` vs `evals` says whether the
		# latency budget is cutting the move list short.
		var depth = "-"
		if _eval_loops > 0:
			depth = str(_sim_ticks_eval / _eval_loops) + "/" + str(_eval_depth_cap)
		# REAL distance and HP, not the simulated ones. The open question the eval
		# lines cannot answer: the sim reports dmg=0 for every candidate, which
		# means either the fighters are too far apart to ever connect, or they are
		# in range and the search is missing the hit. Those two need opposite
		# fixes, and only the real numbers separate them. If dist stays high and
		# flat across turns, nobody is closing in and that is the bug to chase.
		var dist_now = -1
		var hp_line = "?"
		if is_instance_valid(target_player) and is_instance_valid(target_player.opponent):
			var sp = target_player.get_pos()
			var op = target_player.opponent.get_pos()
			dist_now = int(sqrt(pow(op.x - sp.x, 2) + pow(op.y - sp.y, 2)))
			hp_line = str(int(target_player.hp)) + "v" + str(int(target_player.opponent.hp))
		print("AI ", id, " took ", total, "ms | picked ", queued_action,
			" | cands ", _cand_total, " | evals ", _eval_count, " | depth ", depth,
			" | DIST ", dist_now, " | HP ", hp_line,
			" | resync ", _resync_ms, "ms", breakdown,
			" | sim ", sim_ms, "ms / ", _sim_ticks, " ticks")

func generate_message():
	rng.randomize()
	if generate_messages:
		var generated_line = []
		var last_word = rng.choose(starters)

		while last_word != "EOL":
			generated_line.append(last_word)
			last_word = rng.choose(successors.get(last_word))

		return (" ".join(generated_line))
	else:
		return rng.choose(lines)




# Function that evaluates a move made by character of an id.
# Returns an array of 2 values - the evaluation number and a bool of whether the move should be free cancelled.
func eval_move(action, data, extra, id, opponent_action="Continue", opponent_data=null):
	_eval_count += 1
	setup_ghost_game()
	
	var evaluee = ghost_game.get_player(id)
	# a resync can leave the ghost without a fighter (fast_copy_to skips players the
	# ghost failed to build); the derefs below would abort the whole decision
	if not is_instance_valid(evaluee) or not is_instance_valid(evaluee.opponent):
		return {"eval":-999999, "feint":false}

	var opponent = ghost_game.get_player(evaluee.opponent.id)
	if not is_instance_valid(opponent):
		return {"eval":-999999, "feint":false}

	# Setup specifics
	opponent.is_ghost = true
	opponent.queued_action = opponent_action
	opponent.queued_data = opponent_data
	
	evaluee.is_ghost = true
	evaluee.queued_action = action
	evaluee.queued_data = data
	evaluee.queued_extra = extra
	
	var opponent_start_hp = opponent.hp
	var evaluee_start_hp = evaluee.hp
	
	var evaluee_ready_tick = null
	var opponent_ready_tick = null
	
	var evaluee_is_hit = opponent.combo_count > 0
	var opponent_is_hit = evaluee.combo_count > 0
	
	var evaluee_opponent_dist_start = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	var evaluee_opponent_dist_end = 0
	
	
	if multihustle: # Makes sure that the evalation plays out as expected in MultiHustle
		evaluee.opponent = opponent
		evaluee.opponent.opponent = evaluee
		# process_opponents re-forces opponents from these indices every ghost
		# tick, so pin them too or the manual pairing above lasts one tick.
		ghost_game.current_opponent_indicies[evaluee.id] = opponent.id
		ghost_game.current_opponent_indicies[opponent.id] = evaluee.id

	# MODULE: MOD_DEPTH_SCALING. Off by default, and that default IS the fix for
	# the AI standing still.
	#
	# The lookahead has to be long enough for a move to start up, connect and
	# recover, or the sim never sees the hit land: damage reads 0, the move is
	# priced as pure downside, and "Continue" -- which commits to nothing and so
	# scores ~0 -- beats every attack in the list. That is not the AI being
	# defensive, it is the AI being blind, and it is what four fighters standing
	# in place actually was. Two separate rounds of this were logged (148 of 301
	# decisions Continue at one setting; every single decision Continue at
	# another) before the horizon was identified as the cause rather than the
	# scoring weights.
	#
	# With the module on, the tier factor (Easy 0.4 / Normal 0.6 / Hard 1.0) and
	# the 2v2 factor (0.65) MULTIPLY: Easy in 2v2 got 35 * 0.4 * 0.65 = 9 frames,
	# ~0.15s of game. The MIN floor below was added to rescue exactly that and
	# still left it at 20-22, which the logs show is short of what real moves
	# need. Depth has no headroom to give; trim elsewhere (variants, candidates,
	# the latency budget) if a decision is too slow.
	var frames_to_simulate = FRAMES_TO_SIMULATE
	if MOD_DEPTH_SCALING:
		var sim_factor = 1.0 if difficulty >= 2 else 0.6 if difficulty == 1 else 0.4
		if ghost_game.players.size() >= 4:
			sim_factor *= 0.65
		frames_to_simulate = int(max(int(FRAMES_TO_SIMULATE * sim_factor), MIN_FRAMES_TO_SIMULATE))
	_eval_depth_cap = frames_to_simulate
	_eval_loops += 1
	for current_frame in range(1, frames_to_simulate+1):
		ghost_game.simulate_one_tick()
		_sim_ticks += 1
		_sim_ticks_eval += 1
		
		if evaluee.hp <= 0 and prevent_self_destruction and evaluee_ready_tick == null:
			return {"eval":-999999, "feint":false}
		
		var evaluee_tick = current_frame + (evaluee.hitlag_ticks if not opponent_ready_tick else 0)
		if (evaluee.state_interruptable or evaluee.dummy_interruptable or evaluee.state_hit_cancellable) and evaluee_ready_tick == null:
			evaluee_ready_tick = evaluee_tick
			# ghost_p1_actionable is evaluee_actionable != null
			# Ready if true, inturrupt if false:
			# opponent.current_state().anim_length == opponent.current_state().current_tick + 1 or opponent.current_state().iasa_at == opponent.current_state().current_tick
			if (opponent.current_state().interruptible_on_opponent_turn or opponent.feinting or ghost_game.negative_on_hit(opponent)) and opponent_ready_tick == null:
				opponent_ready_tick = current_frame
				break
		
		var opponent_tick = current_frame + (opponent.hitlag_ticks if not evaluee_ready_tick else 0)
		if (opponent.state_interruptable or opponent.dummy_interruptable or opponent.state_hit_cancellable) and opponent_ready_tick == null:
			opponent_ready_tick = opponent_tick
			
			# Ready if true, inturrupt if false:
			# evaluee.current_state().anim_length == evaluee.current_state().current_tick + 1 or evaluee.current_state().iasa_at == evaluee.current_state().current_tick
			if (evaluee.current_state().interruptible_on_opponent_turn or evaluee.feinting or ghost_game.negative_on_hit(evaluee)) and evaluee_ready_tick == null:
				evaluee_ready_tick = current_frame
		
		if !evaluee_opponent_dist_end and (opponent_ready_tick != null or evaluee_ready_tick != null):
			evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
		if opponent_ready_tick != null and evaluee_ready_tick != null:
			break

	if !evaluee_opponent_dist_end:
		evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	if evaluee_ready_tick == null:
		evaluee_ready_tick = frames_to_simulate
	if opponent_ready_tick == null:
		opponent_ready_tick = frames_to_simulate
	
	var frame_advantage = opponent_ready_tick - evaluee_ready_tick
	var damage = (opponent_start_hp - opponent.hp) - (evaluee_start_hp - evaluee.hp)
	var distance_closed = evaluee_opponent_dist_start - evaluee_opponent_dist_end 
	
	
	var evaluee_state = evaluee.state_machine.get_state(action)
	var earliest_hitbox = null
	var supers = null
	var feint = false
	if evaluee_state:
		
		if target_player.feints > 0 and evaluee_state.can_feint() and frame_advantage < 0:
			feint = true
			if damage > 0:
				frame_advantage = 0
			
		
		earliest_hitbox = evaluee_state.get("earliest_hitbox")
		supers = evaluee_state.get("super_level_")
		
	if earliest_hitbox == null:
		earliest_hitbox = 0
	if supers == null:
		supers = 0
	
	#debug_print("Frame Advantage: "+str(frame_advantage) + ", Damage: " + str(damage) + ", Distance closed: "+str(distance_closed) + ", Earliest Hitbox: " +str(earliest_hitbox) + ", Distance end: " + str(evaluee_opponent_dist_end))
	
	
	var frame_advantage_modifier = FRAME_ADVANTAGE_MODIFIER
	# ponytail: below Hard, opponent_action is never a real read -- do_opp_sweep is
	# off, so the ghost opponent idles ("Continue") the entire eval and is thus
	# "ready" at tick 1 every time. Any committed move with real startup/recovery
	# then reads as a huge frame disadvantage against an opponent who did nothing
	# and paid nothing for it. Measured: Continue was the sole survivor in 33/39
	# sampled pool dumps at Medium, beating every real attack outright. Same
	# unreliable-number class as the existing distance_closed<50 case below.
	if distance_closed < 50 or opponent_action == "Continue":
		frame_advantage_modifier /= 10

	var distance_modifier = DISTANCE_MODIFIER
	if damage == 0:
		distance_modifier *= 10
	if damage < 0 or evaluee_is_hit:
		distance_modifier *= -1

	var eval = (
		# ponytail: this used the raw FRAME_ADVANTAGE_MODIFIER constant instead of
		# the damped frame_advantage_modifier computed just above -- the
		# distance_closed<50 damping was calculated and then silently discarded
		# every single time, in every build, at every difficulty. Full weight (20)
		# applied unconditionally.
		(frame_advantage * frame_advantage_modifier) +
		(damage * DAMAGE_MODIFIER) +
		(distance_closed * distance_modifier) +
		(supers * SUPER_MODIFIER)
		)
	
	var modifier = state_specific_modifiers.get(action)
	# ponytail: Boss reads bursts on their real eval instead of the blanket
	# suppression everyone else gets, so it can actually burst/punish with them
	if modifier and difficulty == 3 and action in ["Burst", "DefensiveBurst", "OffensiveBurst"]:
		modifier = null
	if modifier:
		if modifier.has("positive") and eval >= 0:
			modifier = modifier.positive
		elif modifier.has("negative") and eval < 0:
			modifier = modifier.negative
		
		if modifier.has("operation") and modifier.has("amount"):
			if modifier.operation == "*":
				eval *= modifier.amount
			elif modifier.operation == "+":
				eval += modifier.amount
			else:
				debug_print("WARNING: operator for eval modifier of " + action + "(" + modifier.operation + ") is invalid. Only '*' and '+' are supported.")
		else:
			debug_print("WARNING: state modifier " + str(modifier) + " is missing an operation or amount.")
	
	# Trying to avoid weird Whiffs where the opponent is far away
	if action == "WhiffInstantCancel" and evaluee_opponent_dist_end > 150:
		eval = -200

	# ponytail: measurement only. The frame-advantage fix changed Continue's own
	# eval from ~0 to sometimes +-hundreds, which the fix has no business doing --
	# Continue vs an idling opponent should still net ~0 frame advantage and ~0
	# damage. Dumping the raw terms (not just final eval) is the only way to tell
	# whether that's residual real-match state (mid-combo hitstun carried into the
	# ghost) or something the fix broke.
	if log_decision_time:
		print("EnemyLocalCoop: eval ", action, " fa=", frame_advantage,
			" (er=", evaluee_ready_tick, " opr=", opponent_ready_tick, ")",
			" dmg=", damage, " dist=", int(distance_closed),
			" opp_act=", opponent_action, " -> ", eval)

	return {"eval":eval, "feint":feint}
	

# Returns the frame at which you should block to parry a given move.
# ID is of the blocking player.
func get_block_data(opponent_action, opponent_data, id):
	
	setup_ghost_game()
	
	var evaluee = ghost_game.get_player(id)
	var opponent = evaluee.opponent

	opponent.is_ghost = true
	opponent.queued_action = opponent_action
	opponent.queued_data = opponent_data
	
	evaluee.queued_action = "ParryHigh"
	evaluee.queued_data = {"Block Height":{"y":0}, "Melee Parry Timing":{"count":19}}
	evaluee.queued_extra = null
	evaluee.is_ghost = true
	
	var tick = 0
	# If the move doesn't hit, only go for 20 frames then return a default of 4
	while evaluee.ghost_blocked_melee_attack == -1 and tick < 20: 
		ghost_game.simulate_one_tick()
		_sim_ticks += 1
		_sim_ticks_block += 1
		tick += 1
	
	return {"Block Height":{"y":1 if evaluee.ghost_wrong_block == "Low" else 0}, "Melee Parry Timing":{"count":evaluee.ghost_blocked_melee_attack if evaluee.ghost_blocked_melee_attack != -1 else 4}}


# Takes a potential data node as input (ActionUIData or XYPlot/Slider etc.)
# Recursively generates a dictionary of arrays of possible inputs to an ActionUIData.
func get_data_structure(control_node, fighter=null):
	# Account for unused code, halves time to process Grab
	if !control_node.visible and control_node.get_name() == "Jump" and get_children_names(control_node.get_parent()) == ["Direction", "Dash", "Jump"]:
		return {control_node.get_name():[false]}
	
	var script = control_node.get_script()
	if script != null:
		for UIElement in _checkable_menu().get_children():
			if script == UIElement.get_script():
				# If it's a custom UIElement, we do nothing. Will be fixed eventally
				match UIElement.get_name():
					"XYPlot":
						return {control_node.get_name():get_possible_xyplot_outputs(control_node)}
					"8Way":
						var possible_dirs = []
						for dir in control_node.DIRS:
							if control_node.get(dir):
								possible_dirs.append(control_node.get_value(dir))
						return {control_node.get_name():possible_dirs}
					"Slider":
						return {control_node.get_name():make_unique([{"x":control_node.min_value}, {"x":control_node.max_value}, {"x":(control_node.min_value+control_node.max_value)/2}])}
					"CountOption":
						return {control_node.get_name():{"count":make_unique([control_node.min_value, control_node.max_value, (control_node.min_value+control_node.max_value)/2])}}
					"OptionButton":
						return {control_node.get_name():get_enabled_options(control_node)}
					"CheckButton":
						return {control_node.get_name():[true, false]}

	if control_node is Container:
		activate_action_ui_data(control_node, fighter)
		var test_data = {}
		var datum = null
		for child in control_node.get_children():
			datum = get_data_structure(child, fighter)
			if datum is int:
				return null
			elif datum != null and not datum is Array:
				test_data[datum.keys()[0]] = datum.values()[0]
		
		
		if test_data.keys().size() > 1:
			return verify_data_structure(control_node, test_data)
		elif datum is Array:
			return verify_data_structure(control_node, datum)
		elif datum != null:
			return verify_data_structure(control_node, datum.values()[0] )
		else:
			return [null]

# Turns the pile of spaghetti made in the above function into an an array of data
func split_potential_data(data):
	debug_print(data)
	var result = [{}]
	
	for key in data.keys():
		var new_result = []
		var value = data[key]
		
		if value is Array:
			for item in value:
				for existing_dict in result:
					var new_dict = existing_dict.duplicate()
					new_dict[key] = item
					new_result.append(new_dict)
		elif value is Dictionary:
			var sub_permutations = split_potential_data(value)
			for sub_perm in sub_permutations:
				for existing_dict in result:
					var new_dict = existing_dict.duplicate()
					new_dict[key] = sub_perm
					new_result.append(new_dict)
		else:
			for existing_dict in result:
				existing_dict[key] = value
			new_result = result
		
		result = new_result
	
	return result
	
	
func get_enabled_options(option_button: OptionButton) -> Array:
	var enabled_options = []
	var items = option_button.get_item_count()
	for option in range(items):
		if not option_button.is_item_disabled(option):
			enabled_options.append({
				id = option, 
				name = option_button.items[option]
			})

	return enabled_options
	
# An AI generated bit to get possible XYPlot values (that I've manually fixed)
# It gets up, down, left and right if applicable, then the extremities of the limited area if it is limited
func create_output(x: float, y: float, xy_plot, panel_radius) -> Dictionary:
	return xy_plot.as_percentage_int_vec(Vector2(x, y) * panel_radius)

func get_possible_xyplot_outputs(xy_plot: XYPlot) -> Array:
	var outputs = []
	var panel_radius = xy_plot.panel_radius
	var facing = xy_plot.facing * target_player.get_facing_int()
	var limit_angle = xy_plot.limit_angle
	var limit_center = xy_plot.get_limit_center()
	var limit_range = xy_plot.get_limit_range()

	# Add (1, 0) and (-1, 0) if within allowed angle
	if not limit_angle or abs(Utils.angle_diff(0, limit_center)) <= limit_range / 2:
		outputs.append(create_output(facing, 0, xy_plot, panel_radius))
	if not limit_angle or abs(Utils.angle_diff(PI, limit_center)) <= limit_range / 2:
		outputs.append(create_output(-facing, 0, xy_plot, panel_radius))

	# Add (0, 1) and (0, -1) if within allowed angle
	if not limit_angle or abs(Utils.angle_diff(-PI/2, limit_center)) <= limit_range / 2:
		outputs.append(create_output(0, -1, xy_plot, panel_radius))
	if not limit_angle or abs(Utils.angle_diff(PI/2, limit_center)) <= limit_range / 2:
		outputs.append(create_output(0, 1, xy_plot, panel_radius))

	# If angle is limited, add extremities
	if limit_angle:
		var left_extremity = Utils.ang2vec(limit_center - limit_range / 2)
		var right_extremity = Utils.ang2vec(limit_center + limit_range / 2)
		outputs.append(create_output(left_extremity.x * facing, left_extremity.y, xy_plot, panel_radius))
		outputs.append(create_output(right_extremity.x * facing, right_extremity.y, xy_plot, panel_radius))

	return outputs

# From the actual DI code
func di_as_percentage_int_vec(vec2:Vector2):
	return {
		"x":int(round(vec2.x * 100)), 
		"y":int(round(vec2.y * 100)), 
	}

#Stole this from Reddit u/Dizzy_Caterpillar777
func make_unique(arr: Array) -> Array:
	var dict := {}
	for a in arr:
		dict[a] = 1
	return dict.keys()
	
func get_children_names(node):
	var children_names = []
	for child in node.get_children():
		children_names.append(child.get_name())
	return children_names

func get_option_data(option: String, extra: Dictionary, data_ui_scene, fighter) -> Array:
	var temp_data = [null]
	debug_print("--------------")
	debug_print("checking " + option)
	if data_ui_scene != null:
		# ponytail: cache per decision. This instanced the move's whole data-UI
		# scene, reparented parts of it onto this node (activate_action_ui_data)
		# and threw it away — once per button per get_best_move pass, i.e. the
		# same move rebuilt 2-4x every decision, each leaving a pending-free
		# Control wired to the live fighter. The answer can't change mid-decision
		# (we only simulate on ghosts), so build it once. Cleared in make_move.
		var cache_key = str(fighter.id) + "|" + option
		if option_data_cache.has(cache_key):
			return option_data_cache[cache_key]
		var possible_data = []
		if option in quick_data_lookup:
			possible_data = quick_data_lookup[option]
		else:
			var data_scene_instance = data_ui_scene.instance()
			possible_data = get_data_structure(data_scene_instance, fighter)
			# mid-frame free() of an in-tree Control is a native-crash vector
			# (viewport GUI holds raw refs); detach now, free at frame end
			if data_scene_instance.get_parent():
				data_scene_instance.get_parent().remove_child(data_scene_instance)
			data_scene_instance.queue_free()
		temp_data = split_potential_data(possible_data) if possible_data is Dictionary else possible_data
		option_data_cache[cache_key] = temp_data
		debug_print(temp_data)
	return temp_data

func setup_ghost_game():
	# ponytail: root cause of the multi-second freeze per AI decision was
	# reinstancing + restarting Game.tscn (full character reload) on every
	# single eval_move()/get_block_data() call inside the button x data-variant
	# loop. Reuse the same ghost_game instance and just resync state (cheap)
	# instead of rebuilding the whole scene (expensive) each time.
	if not (ghost_game and is_instance_valid(ghost_game)):
		var gg_scene = load("res://Game.tscn")
		ghost_game = gg_scene.instance()

		if multihustle:
			ghost_game.set_script(Global.current_game.get_script())
			ghost_game.multiHustle_CharManager = Global.current_game.multiHustle_CharManager

		ghost_game.is_ghost = true
		ghost_game.visible = false
		# ponytail: CRASH FIX — MultiHustle's _start_ghost_internal queue_frees
		# EVERY child of %GhostViewport on each visible-ghost refresh, which was
		# killing this reused sim out from under us mid-decision (native crash
		# once cloned projectiles piled up). Give the AI its own private Viewport
		# (same recipe as %GhostViewport: 2D, never rendered) that MH never touches.
		if ai_viewport == null or not is_instance_valid(ai_viewport):
			ai_viewport = Viewport.new()
			ai_viewport.size = Vector2(4, 4)
			ai_viewport.usage = Viewport.USAGE_2D
			ai_viewport.render_target_update_mode = Viewport.UPDATE_DISABLED
			add_child(ai_viewport)
		ai_viewport.add_child(ghost_game)

		ghost_game.start_game(true, main.match_data)
		ghost_game.ghost_speed = 100
		ghost_game.ghost_freeze = false

	var resync_start = OS.get_ticks_msec()
	# ponytail: coop_prof lives on the Game, but there is one controller per AI seat
	# and each of them used to RESET it at the start of its decision. With autoplay's
	# four bots they clobbered each other constantly: one read the accumulated work of
	# all four, the next read a freshly-zeroed dict. Every fighters/objs/clean number
	# printed was garbage — the same character measured `objs max 1167ms` in one run
	# and `5ms` in another, and a performance "fix" got built on that.
	# The Game's counters are now a monotonic total nobody resets; each controller
	# takes the delta across its OWN fast_copy_to call, which is exactly its own work.
	var gp = game.get("coop_prof")
	var before = gp.duplicate() if gp != null else null
	if experimental_speedup:
		game.fast_copy_to(ghost_game)
	else:
		game.copy_to(ghost_game) # Also needs to be faster
	_resync_ms += OS.get_ticks_msec() - resync_start
	if before != null:
		gp = game.coop_prof
		_prof.fighters += gp.fighters - before.fighters
		_prof.objects += gp.objects - before.objects
		_prof.cleanup += gp.cleanup - before.cleanup
	# with processing frozen nothing decrements this anymore; a stale >0
	# value must not leak from one eval into the next
	ghost_game.ghost_actionable_freeze_ticks = 0
	# ponytail: CRASH FIX 2 (take two) — MH game.gd free-runs EVERY is_ghost
	# game each _process (ghost_tick forever; ghost_finished only emits). Our
	# immortal private ghost simulated thousands of unmanaged ticks between
	# decisions until a dangling ref crashed the engine (c0000005, same offset
	# every session). Freeze it so only eval_move/get_block_data tick it via
	# direct simulate_one_tick(). MUST run after the node is READY: Godot 3
	# re-enables processing at NOTIFICATION_READY for scripts that define
	# _process/_physics_process, which silently undid a pre-add_child freeze.
	# Re-asserting here every decision is idempotent and survives that.
	ghost_game.set_process(false)
	ghost_game.set_physics_process(false)


	
func get_best_move(extra:Dictionary, id:int, leeway_percentage:float, allow_leeway:bool, limit_by_difficulty:bool, randomise_burst:bool, opponent_action="Continue", opponent_data=null) -> Dictionary:

	_pass_start_ms = OS.get_ticks_msec()
	var moves = []
	var best_score = -999999
	
	for button in _candidate_buttons(id, limit_by_difficulty):
		# MODULE: MOD_LATENCY_BUDGET — budget spent, stop looking and play the best
		# move found so far. Freezing the game for a marginally better move is a
		# worse trade than picking a good-enough one on time.
		if MOD_LATENCY_BUDGET and _out_of_time() and not moves.empty():
			break
		var evaluation = evaluate_button(button, extra, id, opponent_action, opponent_data)
		# MODULE: MOD_MOVE_VARIETY — break repeat loops.
		#
		# This search is one ply deep and has no memory, and above Easy the leeway
		# is 0.01, i.e. "always play the single best move". Those two together mean
		# a repeating position produces a repeating move, forever: the log caught
		# AirDash2 chosen three turns running with 11 legal options each time. It is
		# not a scoring bug — the score was the same because the situation was the
		# same — so no amount of retuning weights or rewriting the search fixes it.
		# Only remembering what we just did does.
		#
		# Applied to OUR pick only (`id` here is the parameter; `ai_id` is us), never
		# to the opponent-prediction pass, where repetition is a fact about them to
		# be predicted rather than a habit of ours to be broken.
		if MOD_MOVE_VARIETY and id == ai_id and not _recent_moves.empty():
			var repeats = 0
			for m in _recent_moves:
				if m == button.action_name:
					repeats += 1
			# a scratch, not a veto: a move that is still clearly the best answer
			# survives it and gets played again, which is correct when it is.
			evaluation.eval -= REPEAT_PENALTY * repeats
		# ponytail: abs() on the SCALE. `best_score` starts at -999999 and stays
		# negative whenever every option is bad, which made `best * leeway` negative
		# — so the replace test (abs >= negative) was always true and the append test
		# (abs <= negative) always false. The pool collapsed to one move and the
		# leeway had nothing to choose between, in exactly the situation it exists
		# for: picking loosely among mediocre moves.
		if best_score < evaluation.eval:
			if !allow_leeway or abs(best_score - evaluation.eval) >= abs(best_score)*leeway_percentage:
				moves = [evaluation]
			best_score = evaluation.eval
		elif allow_leeway and abs(best_score - evaluation.eval) <= abs(best_score)*leeway_percentage:
			moves.append(evaluation)

	debug_print("Options were: " + str(make_options_readable(moves)))
	# ponytail: ghost_game is kept alive for the whole match now (state is
	# resynced per eval in setup_ghost_game); freeing it here mid-frame was a
	# native-crash vector and wasted a full reinstantiation per decision.
	return _pick_move(moves, randomise_burst)

# The moves worth simulating for a player, already filtered. Shared by the
# synchronous search and the incremental engine so both consider the same set.
func _candidate_buttons(id, limit_by_difficulty):
	var action_buttons
	if multihustle:
		# ponytail: the old "P"+str(2-id%2)+"ActionButtons" name lookup only ever
		# produced "P1"/"P2", and relied on set_active_buttons() to swap whichever
		# player's button set currently held that name — a 2-player-only trick that
		# collides once a 3rd id (the AI) exists, and stale-cached the wrong node
		# after a swap. action_buttons_left/right are keyed by real player id and
		# always hold every player's own instance, swap or no swap — use those directly.
		if not action_buttons_cache.has(id) or not is_instance_valid(action_buttons_cache[id]):
			var mgr = Network.multihustle_action_button_manager
			# missing manager/buttons would soft-lock the turn — no candidates,
			# and the caller falls back to Continue
			if mgr == null or not is_instance_valid(mgr) or not mgr.action_buttons_left.has(id):
				return []
			action_buttons_cache[id] = mgr.action_buttons_left[id]
		action_buttons = action_buttons_cache[id]
	else:
		var action_buttons_name = "P"+str(id)+"ActionButtons"
		if not action_buttons_cache.has(action_buttons_name):
			action_buttons_cache[action_buttons_name] = main.find_node(action_buttons_name)
		action_buttons = action_buttons_cache[action_buttons_name]
	if not is_instance_valid(action_buttons):
		return []

	var evaluee = game.get_player(id)
	# dist only feeds the "skip type-1 moves when far away" filter below, so a pair
	# we can't measure means keep every button — dropping them all would hand the
	# turn back as a bare Continue.
	var dist = 0
	if is_instance_valid(evaluee) and is_instance_valid(evaluee.opponent):
		var opponent = game.get_player(evaluee.opponent.id)
		if is_instance_valid(opponent):
			dist = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))

	var out = []
	for button in action_buttons.buttons:
		# Check if the button is a move we're bothering to check.
		if (button.is_visible() and ((button.state == null or (button.state.type != 0 and button.state.type <= difficulty)) or !limit_by_difficulty)) and !(button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name) and !(dist > 200 and button.state and button.state.type == 1):
			out.append(button)

	# ponytail: the search prices these in order and stops on the clock, so a cut
	# always drops the SAME tail -- a fixed prefix is a bias, not a sample.
	# Measured: 11 candidates per decision on average (up to 26), 8.4 priced, 32%
	# of decisions cut. Raising the sim floor above makes each eval pricier, so
	# that share only goes up -- which is exactly when the bias starts to matter.
	# Rotating the start point walks the window across the whole list over turns.
	# No RNG on purpose: this stays replay-deterministic.
	_cand_total = out.size()   # how many moves existed, vs how many got priced
	# MODULE: MOD_CANDIDATE_ROTATION
	if MOD_CANDIDATE_ROTATION and out.size() > 1:
		var k = _cand_offset % out.size()
		if k > 0:
			out = out.slice(k, out.size() - 1) + out.slice(0, k - 1)
	if not _coop_cands_dumped:
		_coop_cands_dumped = true
		var names = []
		for b in out:
			names.append(b.action_name + ("/t" + str(b.state.type) if b.state else "/-"))
		print("EnemyLocalCoop: AI ", id, " candidates (", out.size(), " of ",
			action_buttons.buttons.size(), " buttons, dist ", int(dist), "): ",
			PoolStringArray(names).join(", "))
	return out

# Pick one of the "best" options, with the burst randomisation and the
# empty-list failsafe. Shared by both search paths.
func _pick_move(moves, randomise_burst):
	if moves.empty() or randomise_burst and moves[0].action == "Burst":
		moves.append({"action":"Continue", "eval":0, "data":null, "feint":false})
	var chosen_move = moves[target_player.randi_range(0, moves.size()-1)].duplicate() if !moves.empty() else {"action":"Continue", "eval":-999999, "data":null, "feint":false}
	debug_print("Picking " + chosen_move.action + " with eval of " + str(chosen_move.eval) + " and data " + str(chosen_move.data))
	return chosen_move

func evaluate_button(button, extra, id, opponent_action, opponent_data):
	var temp_data = get_option_data(button.action_name, extra, button.state.data_ui_scene if button.state != null else null, game.get_player(id))
	# MODULE: MOD_VARIANT_CAP. Input variants are the hidden multiplier on decision
	# time — Jump alone fans out into 8, and each one is a full ghost resync plus a
	# simulation. Cap by difficulty so the ladder trades quality for speed.
	# ponytail: floor of 2, where the old table gave Easy exactly 1 (and 2v2 halved
	# it to 1 at every tier). One variant means a move is judged on whichever input
	# happened to come first — Jump priced only as a neutral hop, Grab only as its
	# no-dash version — so directional moves read as useless and the AI stops
	# picking them. Same failure shape as the depth trim: a saving that buys speed
	# by making the AI blind to the good version of a move.
	if MOD_VARIANT_CAP:
		var max_variants = [2, 3, 5, 99][difficulty] if difficulty >= 0 and difficulty <= 3 else 3
		if game.players.size() >= 4:
			max_variants = int(max(2, max_variants / 2))
		if temp_data.size() > max_variants:
			temp_data = temp_data.slice(0, max_variants - 1)
	# below the "died in the sim" score (-999999): with the same floor, a move whose every
	# variant dies kept data = null and a state that reads data kills the process
	# (same bug fixed in EnemyAI, NO_SCORE, ESTADO_ATUAL §83)
	var best_score = -1000000000000.0
	var best_data = null
	var feint = false

	var evaluated = 0
	for example_data in temp_data:
		# always price at least one variant, then respect the budget (MOD_LATENCY_BUDGET)
		if evaluated > 0 and MOD_LATENCY_BUDGET and _out_of_time():
			break
		evaluated += 1
		if example_data is String and example_data == "Parry":
			example_data = get_block_data(opponent_action, opponent_data, id)
			if example_data["Melee Parry Timing"].count == 0:
				example_data["Melee Parry Timing"].count = 1 #Not possible to block @f0
		debug_print(example_data)
		var prediction = eval_move(button.action_name, example_data, extra, id, opponent_action, opponent_data)
		debug_print(prediction.eval)
		if prediction.eval > best_score:# If the move has the best score, we'll assume they'll pick it
			best_score = prediction.eval
			best_data = example_data
			feint = prediction.feint
	return {"action":button.action_name, "eval":best_score, "data":best_data, "feint":feint}

func activate_action_ui_data(control_node, fighter):
			
	if control_node is ActionUIData:
		control_node.fighter = fighter
		self.add_child(control_node)
		control_node.fighter_update()

func verify_data_structure(control_node, unverified_data):
	if control_node is ActionUIData:
		var default_data = control_node.get_data()
		var test_data
		if unverified_data is Array:
			test_data = unverified_data[0]
		else:
			test_data = unverified_data
		if default_data is Dictionary and test_data is Dictionary and default_data.keys() != test_data.keys():
			debug_print("Mismatch: " + str(test_data.keys()) + " vs " + str(default_data.keys()))
			return [default_data]
		if test_data is Dictionary and not default_data is Dictionary or not test_data is Dictionary and default_data is Dictionary:
			debug_print("Mismatch: " + str(test_data) + " vs " + str(default_data))
			return [default_data]
	return unverified_data
	
func make_options_readable(options):
	var output = ""
	for option in options:
		output += option.action + ", "
	return output.left(output.length() - 2)
	
