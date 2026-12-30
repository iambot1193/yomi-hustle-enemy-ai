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
		if OS.get_ticks_msec() - t0 > 60000:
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
	yield(_wait("tela de personagem", self, "_css_open"), "completed")
	yield(get_tree().create_timer(2.0), "timeout")
	var css = _css()
	var want = cfg.p1 if Network.player_id == 1 else cfg.p2
	for b in css.buttons:
		if is_instance_valid(b) and (b.text == want or css.getCharName(b.name) == want):
			css.buffer_select(b)
			break
	if host:
		yield(_wait("personagens travados", self, "_locked"), "completed")
		yield(get_tree().create_timer(1.0), "timeout")
		css.net_startMatch()
	yield(_wait("luta", self, "_has_game"), "completed")
	_game = Network.game
	_end_ms = OS.get_ticks_msec() + LIMIT_MS
	var fh = load("res://EnemyAI/FakeHuman.gd").new()
	fh.game = _game
	fh.seat = Network.player_id
	add_child(fh)

func _physics_process(_delta):
	if _end_ms < 0 or _done:
		return
	if not is_instance_valid(_game):
		_finish("luta sumiu")
		return
	var t = _game.current_tick
	if t != _last_tick:
		_last_tick = t
		var s = []
		for id in [1, 2]:
			var f = _game.get_player(id)
			var pos = f.get_pos()
			s.append([f.hp, pos.x, pos.y, f.current_state().name, f.combo_count])
		_ev({"ev": "net_state", "t": t, "s": s})
	if _game.game_finished:
		_finish("fim")
	elif OS.get_ticks_msec() > _end_ms:
		_finish("tempo")

func _finish(why):
	_done = true
	_ev({"ev": "net_end", "why": why, "t": _last_tick})
	yield(get_tree().create_timer(4.0), "timeout") # o outro lado termina antes da queda
	var f = File.new()
	if f.open(cfg.results, File.WRITE) == OK:
		f.store_line(to_json({"match_id": cfg.match_id, "ticks": _last_tick, "winner": 0, "p1": cfg.p1, "p2": cfg.p2}))
		f.close()
	get_tree().quit(0)
