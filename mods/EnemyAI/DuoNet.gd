extends Node

# 2v2 online: 2 pessoas contra 2 bots. A rede do jogo continua com 2 lados: lado 1 = lutador 1, lado 2 =
# lutador 3. So o host pensa pelos bots (2 e 4). As jogadas deles vao dentro do extra da jogada do host,
# que o jogo ja lacra (hash), entrega e grava no replay.
const SEATS = {1: 1, 2: 3}
const BOTS = [2, 4]

var game = null
var mine = 1
var _ctrl = []
var _thought = -1 # tick em que os bots pensaram
var _held = null # jogada do host travada antes de os bots acabarem

func _ready():
	mine = SEATS[Network.player_id]
	game.duo_human = mine
	Network.player_objects[2] = game.duo_f[3]
	for side in SEATS:
		game.duo_f[SEATS[side]].connect("action_selected", self, "_on_human", [SEATS[side]])
	if not Network.is_host():
		return
	Global.set_meta("ai_net_bots", get_instance_id())
	# antes de a luta refeita (replay do fim ou ressincronizar) nascer: com a marca, ela ligava a IA do 1v1
	game.connect("playback_requested", self, "_exit_tree")
	Network.connect("force_open_action_buttons", self, "_think")
	for seat in BOTS:
		var c = preload("res://EnemyAI/AIController.tscn").instance()
		c.ai_id = seat
		game.add_child(c)
		_ctrl.append(c)

func _exit_tree():
	if Global.has_meta("ai_net_bots") and Global.get_meta("ai_net_bots") == get_instance_id():
		Global.remove_meta("ai_net_bots")

# online o jogo nao emite player_actionable: a vez abre quando os 2 PCs chegam no mesmo tick
func _think():
	# o jogo abre a vez do p1 e a do p2 em quadros separados, e cada uma religa os dois: bot que
	# enviou entre as duas voltava a "escolhendo" e a luta parava
	while not (game.p1_turn and game.p2_turn) or ReplayManager.playback:
		yield(get_tree(), "physics_frame")
	if _thought == game.current_tick: # o jogo repete o aviso quando a rede demora
		return
	_thought = game.current_tick
	for c in _ctrl:
		if is_instance_valid(c):
			c._start_decision_thread()

func bots_ready():
	if not Network.is_host():
		return true
	if _thought != game.current_tick:
		return false
	for seat in BOTS:
		if game.duo_f[seat].hp > 0 and game.duo_f[seat].state_interruptable:
			return false
	return true

func waiting():
	return _held != null

func _pack():
	var out = {}
	for seat in BOTS:
		var f = game.duo_f[seat]
		if f.hp > 0:
			out[seat] = [f.queued_action, f.queued_data, f.queued_extra]
	return out

# roda dentro de on_action_selected, antes do Network.submit_action, com o MESMO dicionario extra
func _on_human(action, data, extra, seat):
	if game.duo_f[seat].hp <= 0:
		game.duo_f[seat].queued_action = null
	if not extra is Dictionary:
		return
	if seat == mine:
		if not Network.is_host() or Network.commit_sent:
			return
		if bots_ready():
			extra["duo_bots"] = _pack()
			return
		# host mais rapido que os bots: o submit_action que vem agora encontra a vez "ja enviada" e desiste;
		# _process envia assim que os bots acabarem
		_held = [action, data, extra]
		Network.commit_sent = true
		call_deferred("_unlock")
	elif not Network.is_host() and extra.get("duo_bots") is Dictionary:
		for bot in BOTS:
			var m = extra.duo_bots.get(bot)
			if m is Array and m.size() == 3 and m[0] is String and game.duo_f[bot].hp > 0:
				game.duo_f[bot].on_action_selected(m[0], m[1], m[2])

func _unlock():
	Network.commit_sent = false

# "You" do jogo vai no lutador de numero igual ao lado: pro lado 2 era o bot
func _show_you():
	for seat in game.duo_f:
		var f = game.duo_f[seat]
		if is_instance_valid(f.you_label):
			f.you_label.visible = seat == mine and f.hp > 0 and f.state_interruptable and game.p1_turn and game.p2_turn
	var gg = game.ghost_game # a previa tem o proprio "You"
	if is_instance_valid(gg) and gg.duo:
		for seat in gg.duo_f:
			gg.duo_f[seat].you_label.visible = seat == mine

func _process(_delta):
	if ReplayManager.playback or game.game_finished or not Network.multiplayer_active:
		return
	_show_you()
	if game.duo_f[mine].hp <= 0:
		var panel = Network.action_button_panels.get(Network.player_id)
		if is_instance_valid(panel):
			panel.hide()
	if Network.commit_sent or not Network.turn_synced or not game.is_waiting_on_player() or not bots_ready():
		return
	if _held != null:
		var h = _held
		_held = null
		h[2]["duo_bots"] = _pack()
		Network.submit_action(h[0], h[1], h[2])
	elif game.duo_f[mine].hp <= 0:
		# quem morreu continua sendo um lado da rede: sem a jogada dele o outro PC espera pra sempre
		Network.submit_action("Continue", null, {"duo_bots": _pack()} if Network.is_host() else {})
