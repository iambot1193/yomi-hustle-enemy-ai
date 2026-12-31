extends Node

# §93 teste do caminho contra humano sem humano (so modo lote, opts.fake_human = assento).
# A IA fica sozinha no outro assento pelo caminho NORMAL (um AIController sem ai_id, como
# no jogo contra uma pessoa). Este no joga o assento humano pela interface: escolhe um
# botao visivel e habilitado do painel, aperta (sinal was_pressed, igual ao clique) e
# aperta Select (_on_submit_pressed, igual ao botao). Dados = padrao do painel do botao.
# Espera um tempo aleatorio antes de cada envio, pra o envio humano cair antes, durante e
# depois do pensamento da IA.

var game = null
var seat = 1
var panel = 0 # menu da tela que ele usa (0 = o do proprio assento)
var rng = RandomNumberGenerator.new()
var _wait_ms = -1
var _turns = 0
var _picked = {}

func _ready():
	rng.seed = int(Global.get_meta("ai_batch").get("opts", {}).get("seed", 1)) + 6 + seat

func _panel():
	var main = game.find_parent("Main") if game else null
	if main == null:
		return null
	return main.find_node("P" + str(panel if panel > 0 else seat) + "ActionButtons", true, false)

func _process(_delta):
	if game == null or not is_instance_valid(game) or game.game_finished:
		return
	var net = game.get("duo_net")
	var f = game.get_player(net.mine if net != null else seat)
	var ab = _panel()
	# opts.human_until: para de jogar nesse tick (testa o tempo esgotado do jogo)
	if game.current_tick >= int(Global.get_meta("ai_batch").opts.get("human_until", 1000000)):
		return
	if f == null or ab == null or not is_instance_valid(ab):
		return
	if not (f.state_interruptable and ab.active and ab.visible and not ab.locked_in and not ab.lock_in_pressed):
		_wait_ms = -1
		return
	if _wait_ms < 0:
		_wait_ms = OS.get_ticks_msec() + rng.randi_range(50, int(Global.get_meta("ai_batch").opts.get("human_ms", 2500)))
		return
	if OS.get_ticks_msec() < _wait_ms:
		return
	_wait_ms = -1
	var cands = []
	for b in ab.buttons:
		if is_instance_valid(b) and b.is_visible() and not (b.has_method("get_disabled") and b.get_disabled()):
			cands.append(b)
	if cands.empty():
		ab._on_continue_pressed()
		_log("Continue")
		return
	var b = cands[rng.randi() % cands.size()]
	b.emit_signal("was_pressed", b.action_name)
	ab._on_submit_pressed()
	_log(b.action_name)

func _log(action):
	_turns += 1
	_picked[action] = _picked.get(action, 0) + 1
	var cfg = Global.get_meta("ai_batch")
	if cfg.has("events"):
		game._append_jsonl(cfg.events, {"ev": "human", "seat": seat, "t": game.current_tick, "action": action, "n": _turns})
