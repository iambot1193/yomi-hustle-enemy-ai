extends Node

# Teste de rede (so modo lote, opts.net = "host" ou "join"): 2 jogos no mesmo PC pela conexao
# direta do proprio jogo (ENet), so em 127.0.0.1, sem Steam. O resto e o caminho online normal:
# registro, sorteio dos lados, escolha de personagem, jogada lacrada, revelacao. FakeHuman joga
# o lado deste PC. A cada tick grava o estado dos lutadores; net_report.py compara os 2 PCs.

const LIMIT_MS = 100000 # tempo de luta

var cfg = null
var _last_tick = -1
var _game = null
var _end_ms = -1
var _done = false

func _ready():
	cfg = Global.get_meta("ai_batch")
	var f = File.new()
	f.open(cfg.events, File.WRITE)
	f.close()
	Network.connect("game_error", self, "_on_error")
	Network.connect("player_disconnected", self, "_on_error", ["desconectou"])
	Network.connect("resim_requested", self, "_on_resim")
	_run()

func _ev(e):
	var f = File.new() # abre e fecha: o FakeHuman grava no mesmo arquivo
	if f.open(cfg.events, File.READ_WRITE) == OK:
		f.seek_end()
		f.store_line(to_json(e))
		f.close()

func _on_error(a = "", b = ""):
	_ev({"ev": "net_error", "msg": str(a) + " " + str(b)})

func _wait(what, obj, method, args = []):
	var t0 = OS.get_ticks_msec()
	yield(get_tree(), "idle_frame") # sempre devolve um yield, senao o "completed" de quem chama quebra
	while not obj.callv(method, args):
		if OS.get_ticks_msec() - t0 > 120000:
			_ev({"ev": "net_timeout", "step": what})
			get_tree().quit(5)
			yield(get_tree().create_timer(5.0), "timeout")
			return
		yield(get_tree(), "idle_frame")
	_ev({"ev": "net_step", "step": what, "ms": OS.get_ticks_msec() - t0})

func _two_players():
	return Network.players.size() == 2

func _ids():
	return Network.ids_synced

func _css_open():
	var css = _css()
	return css != null and css.is_visible_in_tree() and not css.singleplayer and not css.buttons.empty()

# o jogo libera o Go do host quando os 2 lados carregaram os personagens
func _locked():
	var go = _css().get_node("%GoButton")
	return go.visible and not go.disabled

func _css():
	return get_tree().root.get_node("Main").get_node_or_null("%CharacterSelect")

func _on_selected(player_id, character, _style = null):
	_ev({"ev": "net_pick", "side": player_id, "char": str(character.get("name")) if character else null})

func _on_locked_in(data):
	_ev({"ev": "net_match", "p1": data.selected_characters[1].name, "p2": data.selected_characters[2].name,
			"duo": data.get("duo"), "level": data.get("duo_level")})

func _menu():
	return _css().get_node("EnemyAIDuoMenu")

func _menu_ready():
	return not _menu()._mode.disabled or bool(cfg.opts.get("net_force", false))

# o host clica no botao de modo e escolhe os bots nas listas, como uma pessoa
func _set_mode():
	var m = _menu()
	if cfg.opts.has("net_duo"):
		# opts.net_modes: 1 = 2v2, 0 = 1v1, por rodada (trocar de modo na revanche)
		var want = int(cfg.opts.get("net_modes", [1, 1, 1, 1])[_round - 1]) == 1
		if m.on != want:
			m._toggle()
			m._big.pressed = bool(Global.get_meta("ai_batch").get("opts", {}).get("duo_big", false)) if Global.has_meta("ai_batch") else false
		if not want:
			return
		for i in [0, 1]:
			var list = [m._ally, m._foe][i]
			m._fill(list)
			for j in range(list.get_item_count()):
				if list.get_item_text(j) == cfg.opts.net_duo[i]:
					list.select(j)
		m._diff.select(int(cfg.opts.get("net_level", 0)))

func _has_game():
	var g = Network.game
	return is_instance_valid(g) and g.p1 != null and g.p2 != null

func _connect():
	var port = int(cfg.opts.get("net_port", 52451))
	if cfg.opts.net != "host":
		_ev({"ev": "net_open", "side": "join", "err": Network.join_game_direct("127.0.0.1", port, "PC-join")})
		return
	# igual a Network.host_game_direct (cl_port/Network.gd), mas so ouve em 127.0.0.1
	Network._reset()
	Network.player_name = "PC-host"
	Network.peer = NetworkedMultiplayerENet.new()
	Network.peer.set_bind_ip("127.0.0.1")
	_ev({"ev": "net_open", "side": "host", "err": Network.peer.create_server(port, 2)})
	get_tree().set_network_peer(Network.peer)
	Network.multiplayer_active = true
	Network.direct_connect = true
	Network.multiplayer_host = true
	Network.rpc_("register_player", [Network.player_name, Network.get_self_id(), Network._direct_mod_payload()])

func _run():
	yield(get_tree(), "idle_frame")
	if cfg.opts.net != "host":
		yield(get_tree().create_timer(12.0), "timeout") # o host sobe antes
	_connect()
	var host = cfg.opts.net == "host"
	yield(_wait("2 jogadores", self, "_two_players"), "completed")
	if host:
		yield(get_tree().create_timer(1.0), "timeout")
		Network.assign_players()
	yield(_wait("lados", self, "_ids"), "completed")
	_ev({"ev": "net_side", "player_id": Network.player_id})
	if host:
		Network.begin_game()
	yield(_play(), "completed")

# escolha de personagem ate a luta; a revanche passa por aqui de novo
func _play():
	var host = cfg.opts.net == "host"
	yield(_wait("tela de personagem", self, "_css_open"), "completed")
	yield(get_tree().create_timer(2.0 if host else float(cfg.opts.get("net_pick_s", 2.0))), "timeout")
	var css = _css()
	if not Network.is_connected("character_selected", self, "_on_selected"):
		Network.connect("character_selected", self, "_on_selected")
		Network.connect("match_locked_in", self, "_on_locked_in")
	if not cfg.opts.has("net_duo"):
		yield(get_tree().create_timer(2.0), "timeout")
	elif cfg.opts.has("net_friend"): # amigo sem o mod ("none") ou com outra versao: tem que cair em 1v1
		if not host and cfg.opts.net_friend == "none":
			pass # calado desde o comeco, em _physics_process
		elif not host:
			_menu()._code = "outra"
		yield(get_tree().create_timer(6.0), "timeout")
		_ev({"ev": "net_text", "blocked": _menu()._mode.disabled, "ok": _menu()._peer_ok()})
	elif host:
		yield(_wait("amigo com o mod", self, "_menu_ready"), "completed")
		_set_mode()
		yield(get_tree().create_timer(1.0), "timeout")
	_ev({"ev": "net_menu", "mode": _menu()._mode.text, "note": _menu()._note.text})
	var want = cfg.p1 if Network.player_id == 1 else cfg.p2
	for b in css.buttons:
		if is_instance_valid(b) and (b.text == want or css.getCharName(b.name) == want):
			css.buffer_select(b)
			break
	if host:
		yield(_wait("personagens travados", self, "_locked"), "completed")
		yield(get_tree().create_timer(1.0), "timeout")
		css.get_node("%GoButton").emit_signal("pressed")
	yield(_wait("luta", self, "_has_game"), "completed")
	_game = Network.game
	_end_ms = OS.get_ticks_msec() + int(cfg.opts.get("net_limit_ms", LIMIT_MS))
	_done = false
	_acted = false
	if is_instance_valid(_human):
		_human.queue_free()
	var fh = load("res://EnemyAI/FakeHuman.gd").new()
	fh.game = _game
	fh.seat = Network.player_id
	add_child(fh)
	_human = fh

var _human = null
var _acted = false
var _round = 1

func _ui():
	return get_tree().root.get_node("Main").ui_layer

# opts.net_act = {who, at, do}: o que uma pessoa faria no meio da luta, pelos mesmos botoes
func _act():
	var a = cfg.opts.get("net_act")
	if _acted or a == null or a.who != cfg.opts.net or _last_tick < int(a.at) or not Network.turn_synced:
		return
	_acted = int(a.get("n", 1)) <= 1
	if not _acted: # repete 40 ticks depois
		a.n = int(a.n) - 1
		a.at = _last_tick + a.get("gap", 40)
	_ev({"ev": "net_act", "do": a["do"], "t": _last_tick})
	match a["do"]:
		"forfeit":
			_ui()._on_forfeit_button_pressed()
		"resync":
			_ui()._on_SoftlockResetButton_pressed()
		"quit":
			_ui()._on_quit_button_pressed()
		"emote":
			Network.rpc_("player_emote", [Network.player_id, "/em oi"])
			yield(get_tree().create_timer(1.0), "timeout")
			_ev({"ev": "net_text", "emotes": ReplayManager.frames.emotes, "sem_conquista": _game.is_in_replay})
		"kill":
			OS.kill(OS.get_process_id())

# o outro lado aceita o pedido de ressincronizar, como no botao da tela do jogo
func _on_resim():
	_ev({"ev": "net_resync_ok", "t": _last_tick})
	yield(get_tree().create_timer(0.5), "timeout")
	Network.answer_resim_request(true)

func _rematch_open():
	return _ui().get_node("%RematchButton").is_visible_in_tree()

func _rematch():
	yield(_wait("botao de revanche", self, "_rematch_open"), "completed")
	yield(get_tree().create_timer(1.0), "timeout")
	_ui()._on_rematch_button_pressed()
	_round += 1
	_last_tick = -1
	yield(_play(), "completed")

# luta parada ha 8 s: anota o que cada lado espera
var _stuck = [-2, 0]
func _watch_stuck():
	if not is_instance_valid(_game) or _game.get("duo_f") == null or _game.game_finished:
		return
	if _stuck[0] != _game.current_tick:
		_stuck = [_game.current_tick, OS.get_ticks_msec() + 8000]
	elif OS.get_ticks_msec() > _stuck[1]:
		_stuck[1] = OS.get_ticks_msec() + 20000
		var f = {}
		for s in _game.duo_f:
			var x = _game.duo_f[s]
			f[s] = [x.hp, x.state_interruptable, x.queued_action, x.busy_interrupt]
		var ab = []
		for i in [1, 2]:
			var p = Network.action_button_panels.get(i)
			ab.append([p.active, p.visible, p.locked_in, p.lock_in_pressed] if is_instance_valid(p) else null)
		var net = _game.duo_net
		_ev({"ev": "net_stuck", "t": _game.current_tick, "f": f, "turn": [_game.p1_turn, _game.p2_turn, _game.is_waiting_on_player()], "ab": ab,
				"ticks": Network.ticks, "sync": [Network.turn_synced, Network.can_open_action_buttons], "ready": Network.turns_ready,
				"commit": [Network.commit_sent, Network.reveal_sent], "hash": [Network.commit_hashes[1] != "", Network.commit_hashes[2] != ""],
				"rm": [ReplayManager.playback, ReplayManager.resimulating], "net": [net._born, net._held != null, net._rs, net._thought, net.bots_ready()] if is_instance_valid(net) else null})

func _physics_process(_delta):
	_watch_stuck()
	if cfg.opts.get("net_click"): # alguem mexendo no menu sem parar: pega clique pendente na hora do resync
		var panel = Network.action_button_panels.get(Network.player_id)
		if is_instance_valid(panel) and panel.is_visible_in_tree():
			panel.send_ui_action("Continue") # sem o golpe: aqui ninguem apertou botao, iria sem direcao
	if cfg.opts.get("net_friend") == "none" and cfg.opts.net == "join":
		var m = _css().get_node_or_null("EnemyAIDuoMenu") if _css() else null
		if m:
			m._hello_ms = 1000000000
	if _end_ms < 0 or _done:
		return
	if not is_instance_valid(_game):
		_game = Network.game if is_instance_valid(Network.game) else null # ressincronizar refaz a luta
		if _game == null:
			_finish("luta sumiu")
			return
		_ev({"ev": "net_newgame", "t": _game.current_tick})
		_human.game = _game
	if ReplayManager.playback:
		return
	_act()
	var t = _game.current_tick
	if t != _last_tick:
		_last_tick = t
		var s = []
		for id in ([1, 2, 3, 4] if _game.duo else [1, 2]):
			var f = _game.get_player(id)
			var pos = f.get_pos()
			s.append([f.hp, pos.x, pos.y, f.current_state().name, f.combo_count])
		_ev({"ev": "net_state", "t": t, "s": s, "r": _round})
	if _game.game_finished:
		_finish("fim")
	elif OS.get_ticks_msec() > _end_ms:
		_finish("tempo")

func _finish(why):
	_done = true
	_ev({"ev": "net_end", "why": why, "t": _last_tick})
	yield(get_tree().create_timer(4.0), "timeout") # o outro lado termina antes da queda
	_ev({"ev": "net_text", "win": _css().find_parent("Main").get_node("%WinLabel").text})
	if why == "fim" and _round < int(cfg.opts.get("net_rounds", 1)):
		_rematch()
		return
	var f = File.new()
	if f.open(cfg.results, File.WRITE) == OK:
		f.store_line(to_json({"match_id": cfg.match_id, "ticks": _last_tick, "winner": 0, "p1": cfg.p1, "p2": cfg.p2}))
		f.close()
	get_tree().quit(0)
