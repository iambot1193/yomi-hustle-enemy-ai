extends Node

# Observador de partida -- docs/OBSERVADOR_PLANO.md. Um jsonl por partida em
# <pasta de dev>/observer (game._ai_dev_dir), um evento por linha, pra ler turno a turno o que aconteceu (estado
# dos dois na decisao, jogada, o que a IA previa, desfecho). So LEITURA: nada
# aqui escreve em lutador/jogo -- qualquer escrita vira desync no replay.
#
# Ganchos vem do game.gd do mod (on_player_acted/on_parry/on_block/on_clash/
# undo/simulate_one_tick/_ai_on_game_won) + sinal player_actionable conectado
# aqui. Conectado ANTES dos AIControllers (game.gd._ready) pra o snapshot do
# turno sair antes da decisao mexer em queued_action.

var game = null
var path = ""
var enabled = false
var _started = false
var _buf = []
var _cost_usec = 0
var _turns = 0
var _last_turn_key = ""
var _last_clash_tick = -1
var _tl_sig = {1: [], 2: []}
var _ready_state = {1: true, 2: true}
var _acts = {1: 0, 2: 0}

func _ready():
	game = get_parent()
	# ghost (sim da IA) e o Game do replay pos-partida (main.start_playback ->
	# setup_game com playback ligado) rodam este mesmo script -- nenhum dos dois
	# e partida nova.
	if game.is_ghost or ReplayManager.playback:
		return
	enabled = true
	var out_dir = game._ai_dev_dir() + "/observer"
	Directory.new().make_dir_recursive(out_dir)
	var t = OS.get_datetime()
	path = out_dir + "/%04d-%02d-%02d_%02d-%02d-%02d.jsonl" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	game.connect("player_actionable", self, "_on_turn")

# ponytail: `playback` checado a cada evento, nao so no _ready -- undo e
# replay carregado ligam ele DEPOIS do Game nascer e re-simulam com os mesmos
# ganchos (loop do §23). `resimulating` nao serve: a IA liga ele dentro de
# make_move (AIController.gd:1145).
func _live():
	return enabled and not ReplayManager.playback and game.game_started

func _on_turn():
	if not _live():
		return
	var t0 = OS.get_ticks_usec()
	if not _started:
		_started = true
		_match_start()
	var who = []
	if game.p1_turn:
		who.append(1)
	if game.p2_turn:
		who.append(2)
	# player_actionable sai ate 2x por turno (P1 e P2 em chamadas separadas);
	# so grava de novo se mudou quem pode agir.
	# readiness tambem aqui: o lado que age no turno do oponente
	# (interruptible_on_opponent_turn) so fica state_interruptable entre a
	# abertura do turno e a selecao da jogada -- on_tick nunca ve isso.
	_scan()
	var key = str(game.current_tick) + str(who)
	if key != _last_turn_key:
		_last_turn_key = key
		_turns += 1
		_emit({"ev": "turn", "t": game.current_tick, "who": who,
			"p1": _snap(game.p1), "p2": _snap(game.p2), "objs": _objs()})
	_flush()
	_cost_usec += OS.get_ticks_usec() - t0

func _match_start():
	var seats = {}
	# target_player ainda e null aqui no 1o turno (o controller so preenche ao
	# acordar, e o Observer acorda antes) -- assento sai de `id`.
	for c in game.get_children():
		if c.has_method("_finish_move"):
			seats[str(c.id)] = {"difficulty": c.difficulty, "engine": _engine_tag(c)}
	var chars = {}
	var sel = game.match_data.get("selected_characters", {})
	for pid in [1, 2]:
		# chave int no setup normal, string em replay carregado de arquivo
		var entry = sel.get(pid, sel.get(str(pid)))
		chars[str(pid)] = entry.get("name") if entry is Dictionary else null
	_emit({"ev": "match_start", "t": game.current_tick, "build": game._BUILD_TAG,
		"chars": chars, "seats": seats, "stage_width": game.stage_width})

func _engine_tag(c):
	if c.engine == "frame":
		return "frame"
	return "v4" if c.use_v4 else "v3" if c.optimized else "crua"

func _snap(p):
	var s = p.current_state()
	var pos = p.get_pos()
	var vel = p.get_vel()
	return {
		"st": s.state_name if s else null, "sf": s.current_tick if s else null,
		"x": pos.x, "y": pos.y, "vx": vel.x, "vy": vel.y, "face": p.get_facing_int(),
		"hp": p.hp, "meter": p.super_meter, "supers": p.supers_available,
		"bursts": p.bursts_available, "air": p.air_movements_left, "feints": p.feints,
		"combo": p.combo_count, "hurt": p.is_in_hurt_state(), "ground": p.on_the_ground,
		"wall": p.touching_wall, "bstun": p.blockstun_ticks, "hitlag": p.hitlag_ticks,
		"init": p.initiative, "busy": p.busy_interrupt, "penalty": p.penalty,
	}

func _objs():
	var out = []
	for o in game.objects:
		if is_instance_valid(o) and not o.disabled:
			var s = o.current_state()
			var pos = o.get_pos()
			out.append({"n": o.obj_name, "owner": o.id, "st": s.state_name if s else null, "x": pos.x, "y": pos.y})
	return out

func on_act(action, data, extra, player):
	if not _live():
		return
	var t0 = OS.get_ticks_usec()
	# "Undo" nao entra em ReplayManager.frames (BaseChar.process_action) --
	# fora da contagem pra bater com frames[pid].size() no match_end.
	if action != "Undo":
		_acts[player.id] += 1
	var ev = {"ev": "act", "t": game.current_tick, "p": player.id, "a": action, "d": data, "x": extra}
	for c in game.get_children():
		if c.has_method("_finish_move") and c.get("id") == player.id:
			var dec = c.get("last_decision")
			# so a decisao DESTE turno -- humano no assento ou motor "frame"
			# (nao passa por _finish_move) deixariam uma decisao velha aqui.
			if dec != null and dec.get("t") == game.current_tick:
				ev["ai"] = dec
	_emit(ev)
	_cost_usec += OS.get_ticks_usec() - t0

func on_parry(parrier):
	if _live():
		_emit({"ev": "parry", "t": game.current_tick, "by": parrier.id})

func on_block(blocker):
	if _live():
		_emit({"ev": "block", "t": game.current_tick, "by": blocker.id})

func on_clash():
	# os dois lutadores emitem "clashed" no mesmo tick
	if _live() and game.current_tick != _last_clash_tick:
		_last_clash_tick = game.current_tick
		_emit({"ev": "clash", "t": game.current_tick})

func on_undo():
	if _live():
		_emit({"ev": "undo", "t": game.current_tick})
		_flush()

# Linha do tempo: so o que muda (hp, estado, combo) + quando cada lado volta a
# ficar pronto. `ready` exige not busy_interrupt: na abertura do turno o jogo
# forca state_interruptable no lado ainda ocupado (game.gd:1457/1474) e marca
# busy_interrupt -- sem isso o lado ocupado pareceria pronto e a vantagem de
# frame puxaria pra 0 (mesmo vies do frame_adv do enemyai_stats.jsonl).
func on_tick():
	if not _live():
		return
	var t0 = OS.get_ticks_usec()
	_scan()
	_cost_usec += OS.get_ticks_usec() - t0

func _scan():
	for p in [game.p1, game.p2]:
		var s = p.current_state()
		var sig = [p.hp, s.state_name if s else "", p.combo_count]
		if sig != _tl_sig[p.id]:
			_tl_sig[p.id] = sig
			_emit({"ev": "tl", "t": game.current_tick, "p": p.id, "hp": sig[0], "st": sig[1], "combo": sig[2]})
		# hit_cancellable liga no impacto, mas o jogo so abre o turno quando o
		# hitlag zera (BaseChar.tick) -- sem o gate o atacante parecia pronto
		# ~4 ticks cedo e a sim (que soma hitlag_ticks) parecia errar -4.
		var ready = (p.state_interruptable or p.dummy_interruptable or (p.state_hit_cancellable and p.hitlag_ticks <= 0)) and not p.busy_interrupt
		if ready and not _ready_state[p.id]:
			_emit({"ev": "ready", "t": game.current_tick, "p": p.id})
		_ready_state[p.id] = ready

func end(winner):
	if not _live():
		return
	# o golpe final acaba a partida DENTRO do tick (end_game -> game_won), antes
	# do on_tick -- sem isto a linha do tempo termina sem o ultimo hp.
	_scan()
	# ponytail: salva o .replay pela API do proprio jogo (so store_var em
	# user://replay/) -- o nome casa com o jsonl pra achar um pelo outro. No lote nao: a luta ja
	# fica em luta.replay na pasta da partida, e cada rodada enchia o menu Replays do jogo.
	var replay = "luta.replay" if Global.has_meta("ai_batch") else ReplayManager.save_replay(game.match_data, "enemyai_" + path.get_file().get_basename())
	_emit({"ev": "match_end", "t": game.current_tick, "winner": winner,
		"hp": {"1": game.p1.hp, "2": game.p2.hp},
		"acts": {"1": _acts[1], "2": _acts[2]},
		"frames": {"1": ReplayManager.frames[1].size(), "2": ReplayManager.frames[2].size()},
		"turns": _turns, "obs_cost_us": _cost_usec, "replay": replay})
	_flush()
	print("EnemyAI observer: ", path, " | ", _turns, " turnos | custo ", _cost_usec / 1000, " ms")
	enabled = false

func _emit(ev):
	_buf.append(JSON.print(ev))

# Grava por turno (append+close), nao por tick -- ~100 aberturas por partida.
func _flush():
	if _buf.empty():
		return
	var f = File.new()
	var err = f.open(path, File.READ_WRITE)
	if err != OK:
		err = f.open(path, File.WRITE)
	if err != OK:
		print("EnemyAI observer: nao consegui abrir ", path, " (erro ", err, ")")
		_buf.clear()
		return
	f.seek_end()
	for line in _buf:
		f.store_line(line)
	f.close()
	_buf.clear()
