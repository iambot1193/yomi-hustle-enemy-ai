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
	if Network.undo:
		Network.reset_action_inputs()
		_born = 1
		game.network_sync_tick = Network.resim_target_tick # quem avisa o tick e o _born_step
	else: # luta nova: sobra de um ressincronizar que o outro largou no meio
		for side in SEATS:
			Network.player_name_colors.erase(RESYNC + side)
			Network.player_name_colors.erase(BORN + side)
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
	if _rs == null:
		_open_panels()
	else: # a luta refeita religa ao nascer; se ela nao vier (o outro saiu bem agora), religa sozinho
		for panel in _all_panels():
			get_tree().create_timer(8.0).connect("timeout", panel, "set_process", [true])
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

# O jogo trata o lado 2 da rede como lutador 2, que aqui e um bot: o /em da pessoa saia nele e as
# conquistas dele iam pra conta dela. (is_in_replay so serve pra isso e pra vida mostrada no lobby.)
func _fix_side2():
	var em = ReplayManager.frames.emotes
	for t in em[2].keys():
		var msg = em[2][t]
		em[2].erase(t)
		var bot = game.duo_f[2]
		if is_instance_valid(bot.emote_tween):
			bot.emote_tween.kill()
		bot.set_emote_visible(0.0)
		game.duo_f[3].emote(msg)
	if Network.player_id == 2:
		game.is_in_replay = true

# Botao de ressincronizar. O jogo faz cada PC escolher sozinho o tick pra onde voltar; com atraso de rede, uma
# jogada chega no meio, cada um volta pra um tick e a luta trava. Aqui: 1) para de enviar e manda o meu tick;
# 2) com o tick do outro na mao, avisa "ok"; 3) com o "ok" do outro (nada dele mais vem no caminho), refaz a luta.
const RESYNC = 102 # mesmo canal do aperto de mao do DuoMenu, lados 103 e 104
var _rs = null

func resync(target):
	if _rs == null:
		_rs = {"at": target, "ok": false, "ms": OS.get_ticks_msec()}
		_held = null
		Network.rpc_("sync_name_color", [RESYNC + Network.player_id, {"at": target}])

# Luta refeita: a vez so abre depois que os 2 PCs dizem que a deles ja nasceu. Antes disso o aviso de tick ou a
# jogada do mais rapido chegava enquanto o outro ainda refazia, se perdia, e a luta parava.
const BORN = 104 # lados 105 e 106
var _born = 0 # 1 = refazendo, 2 = avisei, 0 = normal

func _born_step():
	if ReplayManager.resimulating or ReplayManager.playback or not (game.p1_turn and game.p2_turn):
		return
	if _born == 1:
		_born = 2
		Network.rpc_("sync_name_color", [BORN + Network.player_id, {"at": game.current_tick}])
	var key = BORN + 3 - Network.player_id
	if Network.player_name_colors.get(key) is Dictionary:
		Network.player_name_colors.erase(key)
		_born = 0
		_open_panels()
		Network.rpc_("end_turn_simulation", [game.current_tick, Network.player_id])

# Lock In dado com a luta velha esperando so termina 2 quadros depois: caia no lutador da luta nova, e ela parava ou o
# jogo fechava. Menu fechado do pedido aceito ate a vez nova abrir (activate do jogo religa tudo).
func _shut_panels():
	for i in [1, 2]:
		var panel = Network.action_button_panels.get(i)
		if is_instance_valid(panel):
			panel.active = false
			panel.locked_in = true
			panel.hide()
	for panel in _all_panels():
		panel.buffered_ui_actions = []
		panel.set_process(false)

# os 2 da tela e, no host, os escondidos que os bots usam (AIController._duo_panel)
func _all_panels():
	var out = []
	for panel in Network.action_button_panels.values() + get_tree().root.get_node("Main").get_children():
		if is_instance_valid(panel) and panel is ActionButtons and not panel in out:
			out.append(panel)
	return out

func _open_panels():
	for panel in _all_panels():
		panel.buffered_ui_actions = []
		panel.set_process(true)

func _resync_step():
	_shut_panels()
	if _rs.get("done"): # luta velha, esperando a nova nascer
		return
	# clique no menu so termina 2 quadros depois; com a luta ja refeita ele atualizava os botoes de um lutador que
	# ainda nao nasceu e o jogo fechava (ActionButtons.update_buttons). Menu fechado primeiro, luta refeita depois.
	_rs.n = _rs.get("n", 0) + 1
	if not Network.commit_sent: # tranca o envio; reveal_sent evita mandar uma revelacao vazia
		Network.commit_sent = true
		Network.reveal_sent = true
	var key = RESYNC + 3 - Network.player_id
	var peer = Network.player_name_colors.get(key)
	var late = OS.get_ticks_msec() - _rs.ms > 15000
	if peer is Dictionary and not _rs.ok:
		_rs.ok = true
		Network.rpc_("sync_name_color", [RESYNC + Network.player_id, {"at": _rs.at, "ok": true}])
	if _rs.n < 6 or not late and not (peer is Dictionary and peer.get("ok")):
		return
	var target = _rs.at
	if peer is Dictionary and peer.get("at") is int:
		target = int(min(target, peer.at))
	Network.player_name_colors.erase(key)
	_rs.done = true
	Network.reset_action_inputs()
	# continua trancado ate a luta nova nascer (_ready): jogada travada nessa fresta chegava no outro PC como
	# se fosse da luta nova, e ela parava ou caia
	Network.commit_sent = true
	Network.reveal_sent = true
	# sem isto a vez abria com o tick antigo do outro
	Network.ticks = {1: null, 2: null}
	Network.turn_synced = false
	Network.can_open_action_buttons = false
	game.duo_resync(target)

# Depois de ressincronizar, as vezes o jogo descarta o aviso de vez nova: vez aberta nos 2 PCs e o menu de um deles
# escondido, com a luta parada pra sempre. Aqui o aviso e repetido pelo caminho do proprio jogo.
var _hidden_ms = 0

func _reopen():
	var panel = Network.action_button_panels.get(Network.player_id)
	var shut = is_instance_valid(panel) and not panel.active and not panel.visible
	if not shut or Network.commit_sent or _held != null or _born > 0 or not Network.turn_synced or not Network.can_open_action_buttons \
			or game.duo_f[mine].hp <= 0 or not (game.p1_turn and game.p2_turn) or not game.is_waiting_on_player():
		_hidden_ms = OS.get_ticks_msec()
	elif OS.get_ticks_msec() - _hidden_ms > 1500:
		_hidden_ms = OS.get_ticks_msec()
		print("EnemyAI 2v2: menu escondido com a vez aberta, reabrindo (tick ", game.current_tick, ")")
		if Global.has_meta("ai_batch"):
			game._append_jsonl(Global.get_meta("ai_batch").events, {"ev": "net_reopen", "t": game.current_tick})
		var ui = get_tree().root.get_node("Main").ui_layer
		ui.actionable = false
		ui.on_player_actionable()

func _process(_delta):
	if _rs != null:
		_resync_step()
		return
	if _born > 0:
		_born_step()
	if ReplayManager.playback or game.game_finished or not Network.multiplayer_active:
		return
	_show_you()
	_fix_side2()
	if game.duo_f[mine].hp <= 0:
		var panel = Network.action_button_panels.get(Network.player_id)
		if is_instance_valid(panel):
			panel.hide()
	_reopen()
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
