extends "res://game.gd"

# ponytail: deploy.ps1 acha a tag de versao com grep de texto no .gd (regex
# tipo palavra-chave + hifen, primeiro match do arquivo) -- por isso tem que
# ser um literal inline no print() la embaixo (_ready), nao so a const abaixo
# -- ja tentou usar so a const e so comentario acima e os dois quebraram o
# grep (pegou o texto errado). Atualize a string nos dois lugares junto.
const _BUILD_TAG = "213-resync"

# ponytail: estatisticas de uso de golpe por partida (autoplay). Usa os sinais
# reais que o vanilla ja dispara (on_parry/on_block/on_player_acted, conectados
# no start_game base) em vez de heuristica por diff de HP -- dado direto, sem
# adivinhar bloqueio/parry.
var _action_stats = {} # "P1"/"P2" -> {action_name -> {count,dmg_dealt,dmg_taken,hit,parried,blocked}}
var _pending_action = {1: null, 2: null}
# ponytail: contador de partida guardado no Global (autoload, sobrevive a
# scene reload), nao como var de instancia -- o rematch agora troca de Game
# node a cada partida (ver _ai_auto_rematch), entao uma var de instancia
# resetaria pra 0 sempre e o log mostraria "partida #1" pra sempre.
const _MATCH_COUNT_KEY = "enemyai_match_count"
# ponytail (2026-07-27): guarda o resultado da ULTIMA partida reportada pra
# excluir repeticoes identicas do log -- o loop de rematch fantasma (linha
# ~24) reimprime o mesmo placar dezenas de vezes sem luta real acontecer.
const _LAST_MATCH_SIG_KEY = "enemyai_last_match_sig"
# Quantas partidas do auto-rematch rodar nesta sessao antes de fechar o jogo
const _AUTO_MATCH_LIMIT = 5
# ponytail: guard contra "game_won" disparando mais de uma vez pro MESMO fim
# de partida ja reportado. enemyai_stats.jsonl real (2026-07-23) mostrou o
# mesmo hp final repetido ate 16x seguidas, cada repeticao com stats VAZIAS
# (nenhuma acao nova -- a partida ja tinha acabado). end_game() vanilla tem
# guarda contra rodar sua PROPRIA logica de novo (`if game_finished: return`),
# mas isso nao impede o SINAL de disparar de novo se algo mais reconecta ou
# se o _process continua rodando no Game apos o fim (tela de resultado) e
# chama end_game() de novo por outro caminho -- o guard aqui e local a esta
# instancia e barato, cobre qualquer fonte de disparo repetido sem precisar
# achar qual e.
var _match_over_reported = false
# Observador de partida (Observer.gd, docs/OBSERVADOR_PLANO.md). null no ghost.
var _observer = null

# Godot 3 chama _ready/_process/_physics_process de TODO nivel da heranca
# (call_multilevel): o do res://game.gd ja roda antes deste. Chamar ._ready() ou
# ._process() aqui rodava o do jogo 2x (apontado por dev de mod, 2026-12-10).
func _ready():
	print("EnemyAI: build 213-resync")
	# partida online: o mod nao mexe em nada (sem IA, sem Observer, sem log)
	if _ai_online():
		return
	if Global.has_meta("ai_batch"):
		ai_obj_reuse = Global.get_meta("ai_batch").get("opts", {}).get("obj_reuse", true)
		_fid_every = int(Global.get_meta("ai_batch").get("opts", {}).get("fid", 0))
		_fid_audit_every = int(Global.get_meta("ai_batch").get("opts", {}).get("copy_audit", 0))
		if _fid_every > 0 and Global.has_meta("ai_pre_replay"):
			Engine.iterations_per_second = 480 # prova em replay: ninguem assiste
	if not is_ghost:
		connect("game_won", self, "_ai_on_game_won")
		# modo lote: o rodador usa este evento pra saber que o boot deu certo
		if Global.has_meta("ai_batch") and Global.get_meta("ai_batch").has("events"):
			_append_jsonl(Global.get_meta("ai_batch").events, {"ev": "match_start",
				"build": _BUILD_TAG, "match_id": Global.get_meta("ai_batch").get("match_id")})
		# replay de luta que morreu no meio (run_batch): acabou a gravacao, acabou o teste
		if Global.has_meta("ai_batch") and Global.has_meta("ai_pre_replay"):
			connect("player_actionable", self, "_ai_on_game_won", [-1], CONNECT_ONESHOT)
		# antes dos AIControllers: a ordem de connect em player_actionable e a
		# ordem de chamada, e o snapshot do turno tem que sair antes da decisao.
		# Observer so grava com pasta de dev configurada (_ai_dev_dir): lote ou o
		# arquivo-flag user://enemyai_dev.flag. No PC de quem baixou o mod, nada.
		if _ai_dev_logs():
			_observer = preload("res://EnemyAI/Observer.gd").new()
			add_child(_observer)
	# Autoplay: a controller per seat, so nobody has to play. Only on the real
	# game -- AIController._ready frees itself on ghosts anyway, and ~300 ghosts
	# per session would build 600 of them.
	var _stream_visible = not is_ghost and _ai_pre_mode() == "stream"
	if _stream_visible:
		pass  # §63b: quem calcula e o processo filho; este Game fica parado ate o replay
	elif not is_ghost and Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).get("probe") == "diavolo_airgrab":
		call_deferred("_ai_probe_airgrab", Global.get_meta("ai_batch"))
	elif not is_ghost and Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).get("probe") == "sweep":
		call_deferred("_ai_sweep", Global.get_meta("ai_batch"))
	elif not is_ghost and Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).get("fake_human", 0) > 0:
		# §93: caminho contra humano no lote -- IA pelo caminho normal (sem ai_id, le o
		# assento das opcoes do mod) e FakeHuman jogando o outro assento pela interface.
		var people = _ai_human_controllers(int(Global.get_meta("ai_batch").opts.fake_human))
		for i in range(people.size()):
			var fh = preload("res://EnemyAI/FakeHuman.gd").new()
			fh.game = self
			fh.seat = people[i]
			fh.panel = i + 1 if people.size() > 1 else people[i]
			add_child(fh)
	elif not is_ghost and (Global.has_meta("ai_batch") or _ai_option("autoplay", false)):
		for pid in _ai_duo_seats():
			var c = preload("res://EnemyAI/AIController.tscn").instance()
			c.ai_id = pid
			add_child(c)
	else:
		_ai_human_controllers(2 if str(_ai_option("target_player", 2)) == "1" else 1)
	if not is_ghost:
		_ai_is_replay = Global.has_meta("ai_pre_replay")
		Global.remove_meta("ai_pre_replay")
		if _stream_visible:
			Global.frame_advance = true
			var m = find_parent("Main")
			var ps = preload("res://EnemyAI/PreStream.gd").new()
			ps.name = "EnemyAIPreStream"
			if Global.has_meta("ai_batch"):
				ps.opts = Global.get_meta("ai_batch").get("opts", {})
			m.add_child(ps)
			ps.start(m.match_data, Global.get_meta("ai_batch") if Global.has_meta("ai_batch") else null)
		elif _ai_pre_mode() == "full":
			_ai_pre_start()
		if Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).has("stream"):
			_stream_writer = preload("res://EnemyAI/StreamWriter.gd").new()
			_stream_writer.game = self
			_stream_writer.path = Global.get_meta("ai_batch").opts.stream
			add_child(_stream_writer)

# §77 semente fixa no lote (opts.seed): mesma semente = mesmos sorteios da luta.
# match_data e o mesmo Dictionary do Main -- o ghost da IA e o replay leem dele.
# Assinatura sem tipo, igual ao override que ja roda no EnemyLocalCoop.
func _ai_duo_names():
	var names = null
	if Global.has_meta("ai_batch"):
		names = Global.get_meta("ai_batch").get("opts", {}).get("duo")
	var m = find_parent("Main")
	if names == null and m != null and m.get("match_data") is Dictionary:
		names = m.match_data.get("duo")
	return names if names is Array and not names.empty() else null

# assentos ocupados: 1, 2 e os nomes nao vazios de match_data.duo (3, 4, 5...)
func _ai_duo_seats():
	var seats = [1, 2]
	var names = _ai_duo_names()
	for i in range(names.size() if names != null else 0):
		if names[i] != "":
			seats.append(i + 3)
	return seats

# Contra humano: 1 IA no 1v1 (o assento vem da opcao do mod); no 2v2, uma em cada assento livre.
func _ai_human_controllers(human):
	if is_ghost or _ai_duo_names() == null or Network.multiplayer_active:
		add_child(preload("res://EnemyAI/AIController.tscn").instance())
		return [human]
	var people = [human]
	var m = find_parent("Main")
	if m != null and m.match_data.get("duo_humans") is Array: # escolhido na tela de personagem
		people = m.match_data.duo_humans
	set("duo_human", people[0])
	for seat in _ai_duo_seats():
		if not seat in people:
			var c = preload("res://EnemyAI/AIController.tscn").instance()
			c.duo_seat = seat
			add_child(c)
	return people

func start_game(singleplayer, match_data):
	if not is_ghost and Global.has_meta("ai_batch"):
		var sd = Global.get_meta("ai_batch").get("opts", {}).get("seed")
		if sd != null:
			match_data["seed"] = int(sd)
		# opcoes da partida do menu vanilla (ex.: {"prediction_enabled": false})
		var md = Global.get_meta("ai_batch").get("opts", {}).get("match_data")
		if md is Dictionary:
			match_data.merge(md, true)
	# main.setup_game_deferred testa "is bool": false = personagem nao carregou
	return .start_game(singleplayer, match_data)

# §63 modo Full: a luta roda escondida e acelerada atras da PreOverlay; o
# replay vanilla (Game.start_playback, 120 ticks depois do end_game) e o show.
# O replay cria outro Game -- ele nao calcula nada, so re-simula os inputs.
var _ai_is_replay = false
var _pre_overlay = null
var _pre_saved = null
const _PRE_TICKS_PER_S = 1200  # ponytail: Godot 3 limita 8 passos de fisica por quadro; acima de ~150 fps nao ganha mais

var _stream_writer = null

# "" = ao vivo, "full" = calcula tudo antes (§63), "stream" = filho calcula e
# o replay comeca no meio (§63b). Lote: opts.precompute true/"stream".
func _ai_pre_mode():
	if ReplayManager.playback or ReplayManager.replaying_ingame or Global.has_meta("ai_pre_replay"):
		return ""
	if Global.has_meta("ai_batch"):
		var p = Global.get_meta("ai_batch").get("opts", {}).get("precompute", false)
		if typeof(p) == TYPE_STRING:
			return p
		return "full" if p else ""
	if not (_ai_option("autoplay", false) and _ai_option("show_mode", false) and _ai_option("show_precompute", false)):
		return ""
	return "stream" if _ai_option("show_stream", false) else "full"

func _ai_pre_start():
	_pre_saved = [Engine.iterations_per_second, OS.vsync_enabled, Engine.target_fps]
	Engine.iterations_per_second = _PRE_TICKS_PER_S
	OS.vsync_enabled = false
	Engine.target_fps = 0
	_pre_overlay = preload("res://EnemyAI/PreOverlay.gd").new()
	_pre_overlay.game = self
	var m = find_parent("Main")
	(m if m else get_tree().root).call_deferred("add_child", _pre_overlay)
	_ai_batch_ev({"ev": "pre_start"})

func _ai_pre_end():
	if _pre_saved == null:
		return
	Engine.iterations_per_second = _pre_saved[0]
	OS.vsync_enabled = _pre_saved[1]
	Engine.target_fps = _pre_saved[2]
	_pre_saved = null
	if is_instance_valid(_pre_overlay):
		_pre_overlay.queue_free()
	_pre_overlay = null
	Global.set_meta("ai_pre_replay", true)

func start_playback():
	_ai_pre_end()
	.start_playback()

func _ai_batch_ev(rec):
	if Global.has_meta("ai_batch") and Global.get_meta("ai_batch").has("events"):
		rec["ms"] = OS.get_ticks_msec() - Global.get_meta("ai_batch").get("boot_ms", 0)
		_append_jsonl(Global.get_meta("ai_batch").events, rec)

# vencedor vem do proprio end_game do jogo (compara hp; 0 = empate). Mostra a
# dificuldade/motor de cada assento -- em autoplay cada lado pode estar num
# tier diferente (secao 14).
func _ai_on_game_won(winner):
	if _ai_online():
		return
	if _stream_writer != null:
		_stream_writer.flush()
	if _ai_is_replay:
		var ps = find_parent("Main").get_node_or_null("EnemyAIPreStream") if find_parent("Main") else null
		if ps:
			ps.replay_ended()
		# §63: fim do replay -- confere com a luta calculada (determinismo).
		_ai_batch_ev({"ev": "replay_end", "t": current_tick, "winner": winner, "hp": [p1.hp, p2.hp]})
		if Global.has_meta("ai_batch") and (ps or Global.get_meta("ai_batch").get("opts", {}).has("replay")):
			var cfg = Global.get_meta("ai_batch")
			_append_jsonl(cfg.get("results", "user://batch_results.jsonl"), {"match_id": cfg.get("match_id"),
				"build": _BUILD_TAG, "p1": cfg.p1, "p2": cfg.p2, "winner": winner, "hp": {"p1": p1.hp, "p2": p2.hp},
				"tick": current_tick, "seats": {}, "match_s": (OS.get_ticks_msec() - cfg.boot_ms) / 1000.0, "total_s": OS.get_ticks_msec() / 1000.0})
		if Global.has_meta("ai_batch"):
			# o nocaute aparece no video; aos 120 ticks o vanilla recomeca o replay
			get_tree().create_timer(1.8).connect("timeout", self, "_ai_auto_quit")
		return
	if _pre_overlay != null and is_instance_valid(_pre_overlay):
		_pre_overlay.finish()
		_ai_batch_ev({"ev": "pre_done", "t": current_tick, "winner": winner, "hp": [p1.hp, p2.hp]})
	if _match_over_reported:
		return
	_match_over_reported = true
	# ponytail: placar identico ao da ultima partida reportada = nenhuma luta
	# nova aconteceu (rematch fantasma). Nao imprime "fim de partida" nem stats.
	var sig = str(winner) + "|" + str(p1.hp) + "|" + str(p2.hp)
	if Global.has_meta(_LAST_MATCH_SIG_KEY) and Global.get_meta(_LAST_MATCH_SIG_KEY) == sig:
		return
	Global.set_meta(_LAST_MATCH_SIG_KEY, sig)
	if _observer:
		_observer.end(winner)
	var seats = {}
	for c in get_children():
		if c.get("ai_id") != null and c.ai_id > 0:
			seats[c.ai_id] = str(c.difficulty) + "/" + c.engine
	print("EnemyAI: fim de partida, venceu P", winner,
		" | P1=", seats.get(1, "-"), " P2=", seats.get(2, "-"),
		" | hp ", p1.hp, " x ", p2.hp)
	_print_action_stats()
	# Modo lote (ModMain._batch_boot): grava o resultado e fecha -- uma partida
	# por processo, o rodador externo reabre o jogo pro proximo confronto.
	if Global.has_meta("ai_batch"):
		var cfg = Global.get_meta("ai_batch")
		if cfg.has("events"):
			_append_jsonl(cfg.events, {"ev": "match_end", "t": current_tick, "winner": winner})
		_append_jsonl(cfg.get("results", "user://batch_results.jsonl"), {
			"match_id": cfg.get("match_id"),
			"build": _BUILD_TAG, "p1": cfg.p1, "p2": cfg.p2, "winner": winner,
			"hp": {"p1": p1.hp, "p2": p2.hp}, "tick": current_tick,
			"seats": seats, "match_s": (OS.get_ticks_msec() - cfg.boot_ms) / 1000.0,
			"total_s": OS.get_ticks_msec() / 1000.0,
		})
		if _pre_saved == null:
			call_deferred("_ai_auto_quit")
	# ponytail: rematch/auto-quit DESATIVADOS de novo (2026-07-27) -- crash
	# reproduzido na 1a partida, motor cru (eval_move, nunca tocado), antes de
	# qualquer "fim de partida" ser impresso -- ou seja, bug pre-existente do
	# vanilla/mod, nao deste mecanismo. Decisao do usuario: proxima entrada em
	# partida volta a ser manual. `_ai_auto_rematch()`/`_ai_auto_quit()`
	# continuam no arquivo, so nao sao mais chamados.
	# if _ai_option("autoplay", false):
	# 	if n >= _AUTO_MATCH_LIMIT:
	# 		call_deferred("_ai_auto_quit")
	# 	else:
	# 		call_deferred("_ai_auto_rematch")

func _ai_auto_quit():
	get_tree().quit()

# ponytail: PRIMEIRA VERSAO (removida) reaproveitava este mesmo node --
# queue_free em p1/p2 + zerar target_player dos AIControllers + chamar
# start_game() de novo na mao. Log real (2026-07-23) mostrou o resultado:
# "fim de partida" repetindo com hp 1500 x 1500 (nenhuma luta aconteceu) e
# `_ready()`/"EnemyAI: build" reaparecendo 2-3x por ciclo -- sinal de que
# outra coisa tambem estava reconstruindo o Game, e as duas reconstrucoes
# brigavam (UI/ActionButtons continuavam ligados aos fighters antigos).
# Descoberto por leitura de main.gd (decompilado): existe um caminho OFICIAL
# pra isso, `Main.setup_game(singleplayer, data)` -- e o que TODA partida nova
# usa, inclusive a primeira. Ele mesmo libera o Game atual (`game.queue_free()`),
# instancia um Game.tscn novo, e religa UI/HUD/paineis de jogador
# (`ui_layer.init`, `hud_layer.init`, `PlayerInfo` de cada assento) -- nada
# disso a versao manual fazia. Reusar o caminho sancionado em vez de reinventar
# o ciclo de vida do no.
# ponytail: roster fixo do jogo base (Global.name_paths, confirmado no
# Global.gd decompilado) -- P1 sorteia entre os 5 (pode repetir Mutant, sem
# problema), P2 fica sempre Mutant (o que estava sendo testado). Muda so
# `selected_characters`; resto do match_data (stage_width, char_distance etc)
# segue igual ao ajuste original.
const _ROSTER = ["Ninja", "Cowboy", "Wizard", "Robot", "Mutant"]

func _ai_auto_rematch():
	var saved_match_data = match_data.duplicate(true)
	var was_singleplayer = singleplayer
	var m = find_parent("Main")
	if m == null or not m.has_method("setup_game"):
		return
	randomize()
	var p1_char = _ROSTER[randi() % _ROSTER.size()]
	saved_match_data.selected_characters = {
		1: {"name": p1_char},
		2: {"name": "Mutant"},
	}
	var n = Global.get_meta(_MATCH_COUNT_KEY) if Global.has_meta(_MATCH_COUNT_KEY) else 0
	Global.set_meta(_MATCH_COUNT_KEY, n + 1)
	print("EnemyAI: rematch automatico #", n + 1, " | P1=", p1_char, " P2=Mutant")
	m.setup_game(was_singleplayer, saved_match_data)

# Assentado nos sinais que o vanilla ja dispara (start_game base conecta
# action_selected/blocked_melee_attack/parried pro proprio game.gd) -- sem
# heuristica por HP, dado direto de quem defendeu o que.
func on_player_acted(action, data, extra, player):
	.on_player_acted(action, data, extra, player)
	if is_ghost or _ai_online():
		return
	if _pre_overlay != null and is_instance_valid(_pre_overlay) and action != "Continue":
		_pre_overlay.add_action(player.id, action)
	if _observer:
		_observer.on_act(action, data, extra, player)
	_settle_pending(player.id, player)
	_pending_action[player.id] = {
		"action": action,
		"opp_hp_before": player.opponent.hp,
		"self_hp_before": player.hp,
		"parried": false,
		"blocked": false,
		"parry_ok": false,
		"block_ok": false,
		"self_ready_tick": null,
		"opp_ready_tick": null,
		# ja estava sendo combado quando essa decisao foi tomada -- sem botao
		# legal alem de "Continue", nao e falha de escolha da IA.
		"mid_combo_at_decision": player.combo_count > 0,
	}
	_track_tendency(player.id, action)
	_ai_batch_keep_fight(player.id, {"action": action, "data": data, "extra": extra})

# Luta que morre no meio nao deixava nada pra repetir: o backup do vanilla sai no comeco do
# turno (sem as entradas que mataram) e os jogos do lote giram os 30 um do outro. Grava a luta
# inteira na pasta da partida a cada envio; se o processo morrer, run_batch toca ela sem IA.
var _batch_inputs = {} # assento -> [tick em que o vanilla vai gravar, entrada]

func _ai_batch_keep_fight(pid, input):
	var cfg = Global.get_meta("ai_batch") if Global.has_meta("ai_batch") else {}
	if not cfg.has("journal_dir"):
		return
	_batch_inputs[pid] = [current_tick + 1, input]
	var d = match_data.duplicate(true)
	d["frames"] = ReplayManager.frames.duplicate(true)
	for i in _batch_inputs:
		d.frames[i][_batch_inputs[i][0]] = _batch_inputs[i][1]
	d["version"] = Global.VERSION
	d["mod_data"] = {}
	var f = File.new()
	if f.open(cfg.journal_dir + "/luta.replay", File.WRITE) == OK:
		f.store_var(d, true)
		f.close()

# ponytail (2026-08-18, pedido do usuario): historico REAL das ultimas acoes
# de cada assento (P1 e P2, humano ou IA -- nao importa), pra AIController
# poder reagir a padrao de defesa em vez de so ao frame atual. Guardado aqui
# (nao no AIController) porque on_player_acted ja e o unico ponto que ve toda
# acao real dos dois lados; a IA so tem a previsao SIMULADA da propria acao do
# oponente, nunca o historico do que ele realmente fez.
const OPPONENT_TENDENCY_WINDOW = 20
var _action_history = {1: [], 2: []}

func _track_tendency(pid, action):
	var hist = _action_history[pid]
	hist.append(action)
	if hist.size() > OPPONENT_TENDENCY_WINDOW:
		hist.pop_front()

# Fracao das ultimas OPPONENT_TENDENCY_WINDOW acoes REAIS de `pid` que foram
# defensivas (mesma convencao de nome que AIController._is_defensive: Block/
# Parry/Roll/Dodge). Historico vazio (inicio de partida) devolve 0 -- sem
# amostra, sem vies.
# §69: historico cru pra v4 explorar habito real do oponente (V4_EXPLOIT)
func get_action_history(pid):
	return _action_history.get(pid, [])

func get_defend_rate(pid):
	var hist = _action_history.get(pid, [])
	if hist.empty():
		return 0.0
	var defend_count = 0
	for a in hist:
		if "Block" in a or "Parry" in a or "Roll" in a or "Dodge" in a:
			defend_count += 1
	return float(defend_count) / hist.size()

# ponytail: mesma nocao de "pronto pra agir" que o AIController usa na
# simulacao (eval_move), so que medida no jogo real em vez de simulada --
# marca o primeiro tick em que cada lado sai de hitstun/recovery depois do
# golpe escolhido, cobre fim normal E interrupcao (a acao seguinte corta o
# resto em _settle_pending de qualquer jeito).
func _is_ready(p):
	return p.state_interruptable or p.dummy_interruptable or p.state_hit_cancellable

func _process(delta):
	if is_ghost or _ai_online():
		return
	# §56: frames entre o envio e o 1o tick -- frame pesado ou jogo parado sem tickar?
	if ai_tp.sub_us != 0 and ai_tp.n == 0:
		var now_us = OS.get_ticks_usec()
		ai_tp.fr += 1
		ai_tp.fr_max_us = max(ai_tp.fr_max_us, now_us - max(ai_tp.fr_prev_us, ai_tp.sub_us))
		ai_tp.fr_prev_us = now_us
	for pid in [1, 2]:
		var pending = _pending_action.get(pid)
		if pending == null:
			continue
		var owner = p1 if pid == 1 else p2
		var opp = owner.opponent
		if pending.self_ready_tick == null and _is_ready(owner):
			pending.self_ready_tick = current_tick
		if pending.opp_ready_tick == null and _is_ready(opp):
			pending.opp_ready_tick = current_tick

# ponytail (2026-07-31): os dois sinais saem de quem DEFENDE, nao de quem
# ataca -- lido no vanilla decompilado, `block_hitbox` roda no defensor e chama
# `on_blocked_melee_attack()` em `self`; o `parried` sai do parrier. Por isso
# `parrier.opponent` grava a falha OFENSIVA (minha acao foi counterada) e
# `parrier` grava o sucesso DEFENSIVO (eu defendi).
#
# So a metade ofensiva existia, e ela e trivialmente 0 numa acao defensiva --
# parry nao pode ser bloqueado nem parriado. Ou seja "ParryHigh: parried 0,
# blocked 0" nunca foi evidencia de defesa falhando; era o campo errado. Custou
# uma conclusao errada minha e esta na origem do erro #5 do ESTADO_ATUAL (§27).
func on_parry(parrier):
	.on_parry(parrier)
	if is_ghost or _ai_online():
		return
	if _observer:
		_observer.on_parry(parrier)
	var attacker_pending = _pending_action.get(parrier.opponent.id)
	if attacker_pending != null:
		attacker_pending.parried = true
	var defender_pending = _pending_action.get(parrier.id)
	if defender_pending != null:
		defender_pending.parry_ok = true

func on_block(blocker):
	.on_block(blocker)
	if is_ghost or _ai_online():
		return
	if _observer:
		_observer.on_block(blocker)
	var attacker_pending = _pending_action.get(blocker.opponent.id)
	if attacker_pending != null:
		attacker_pending.blocked = true
	var defender_pending = _pending_action.get(blocker.id)
	if defender_pending != null:
		defender_pending.block_ok = true

# Baldes que _settle_pending inventa e que nao existem como botao no painel.
const _SYNTHETIC_STAT_KEYS = ["DesvioPorDI", "DefesaChip", "PresoEmCombo"]

func _settle_pending(pid, player):
	var pending = _pending_action.get(pid)
	if pending == null:
		return
	# ponytail: v3 = P2 (IA otimizada sob teste, ver ESTADO_ATUAL.md §19-22).
	# Uma vez que o HP dele zera, para de gravar as escolhas dele -- a
	# partida/replay continua ate o fim normal, so a coleta do lado v3 corta.
	if pid == 2 and player.hp <= 0:
		return
	var dmg_dealt = pending.opp_hp_before - player.opponent.hp
	var dmg_taken = pending.self_hp_before - player.hp
	# nunca ficou pronto (interrompido ate o fim da partida) -- usa o tick
	# atual como fechamento, mesma logica do fallback frames_to_simulate no
	# AIController.
	var self_ready = pending.self_ready_tick if pending.self_ready_tick != null else current_tick
	var opp_ready = pending.opp_ready_tick if pending.opp_ready_tick != null else current_tick
	var frame_adv = opp_ready - self_ready
	var p_name = "P" + str(pid)
	# ponytail: "Continue" que tomou dano nao e ficar parado -- e _best_escape_di
	# (AIController.gd) tentando desviar por DI dentro de um combo sem nenhum
	# botao legal (ver ESTADO_ATUAL). Separado pra nao poluir "Continue" com o
	# que na real e defesa forcada.
	#
	# ponytail (2026-08-03): bloqueio/parry bem-sucedido TAMBEM e "Continue com
	# dano" (chip) e caia no mesmo balde -- foi assim que 4 block_ok
	# apareceram DENTRO de DesvioPorDI no build 40. Ou seja o numero que o
	# ESTADO_ATUAL usa como erro #1 ("presa em combo, 51% do dano tomado") vinha
	# somado com chip de defesa que funcionou. Separado antes de tunar DI --
	# mesma licao do `parried` no §28.1: medir o campo certo primeiro.
	# Teto conhecido: uma janela que bloqueia um golpe e leva outro limpo conta
	# inteira como defesa. Aceito -- separar por hit exige rastrear dano por
	# hitbox, e o que importa aqui e nao inflar o balde de DI.
	var stat_key = pending.action
	# ponytail (2026-08-18): "PresoEmCombo" sai antes de DesvioPorDI/DefesaChip
	# -- combo_count>0 na decisao (menu sem botao legal alem de Continue) nao e
	# a IA escolhendo mal, e nao ter escolha. So conta DefesaChip se um bloqueio
	# ou parry de fato disparou (isso prova que existiu janela de acao real).
	if pending.action == "Continue" and dmg_taken > 0 and (pending.block_ok or pending.parry_ok):
		stat_key = "DefesaChip"
	elif pending.action == "Continue" and pending.get("mid_combo_at_decision"):
		stat_key = "PresoEmCombo"
	elif pending.action == "Continue" and dmg_taken > 0:
		stat_key = "DesvioPorDI"
	if not _action_stats.has(p_name):
		_action_stats[p_name] = {}
	if not _action_stats[p_name].has(stat_key):
		_action_stats[p_name][stat_key] = {"count":0, "dmg_dealt":0, "dmg_taken":0, "hit":0, "parried":0, "blocked":0, "parry_ok":0, "block_ok":0, "frame_adv":0}
	var s = _action_stats[p_name][stat_key]
	s.count += 1
	s.dmg_dealt += max(dmg_dealt, 0)
	s.dmg_taken += max(dmg_taken, 0)
	s.frame_adv += frame_adv
	if dmg_dealt > 0:
		s.hit += 1
	if pending.parried:
		s.parried += 1
	if pending.blocked:
		s.blocked += 1
	if pending.get("parry_ok"):
		s.parry_ok += 1
	if pending.get("block_ok"):
		s.block_ok += 1

# ponytail: dono unico do contador agora -- com o replay automatico
# desativado, ninguem mais incrementa _MATCH_COUNT_KEY. Le, usa, e ja deixa
# incrementado pra proxima partida (manual ou nao).
func _print_action_stats():
	_settle_pending(1, p1)
	_settle_pending(2, p2)
	var n = Global.get_meta(_MATCH_COUNT_KEY) if Global.has_meta(_MATCH_COUNT_KEY) else 0
	Global.set_meta(_MATCH_COUNT_KEY, n + 1)
	print("[MATCH_STATS] partida #", n + 1)
	# ponytail: so P2 (v3, IA sob teste) -- P1 nao interessa pro relatorio.
	print("=== P2 ===")
	var actions = _action_stats.get("P2", {})
	# lista TODAS as skills do assento (nao so as usadas) -- as nunca usadas
	# aparecem com 0x em vez de sumir na linha "ESQUECIDOS".
	#
	# ponytail (2026-08-03): _all_moves le os botoes VISIVEIS do painel, e no
	# fim da PRIMEIRA partida da sessao o painel ainda nao esta montado --
	# volta vazio e o relatorio da #1 saia com 2 linhas (build 40: 2 linhas na
	# #1 contra 34/25/32 nas #2-#4). Fallback: o que de fato foi usado. O jsonl
	# nunca foi afetado, isso e so o log legivel.
	var moves = _all_moves(2)
	if moves.empty():
		for key in actions.keys():
			if not key in _SYNTHETIC_STAT_KEYS:
				moves.append(key)
	for action in moves:
		_print_stat_line(action, actions.get(action, {}))
	# ponytail: os baldes sinteticos (ver _settle_pending) nao sao botoes reais
	# do jogo, entao nao aparecem em _all_moves -- imprime a parte, so se usados.
	for key in _SYNTHETIC_STAT_KEYS:
		if actions.has(key):
			_print_stat_line(key, actions[key])
	_append_stats_file(n + 1)

func _print_stat_line(action, s_in):
	var s = s_in if not s_in.empty() else {"count":0, "dmg_dealt":0, "dmg_taken":0, "hit":0, "parried":0, "blocked":0, "parry_ok":0, "block_ok":0, "frame_adv":0}
	var dmg_avg = (s.dmg_dealt / float(s.hit)) if s.hit > 0 else 0.0
	var fa_avg = (s.frame_adv / float(s.count)) if s.count > 0 else 0.0
	print("  ", action, " ", s.count, "x | dmg dado ", s.dmg_dealt, " (", "%.0f" % dmg_avg, " avg) | ",
		"counters tomados ", s.parried, " | defendeu ", s.parry_ok, "p/", s.block_ok, "b",
		" | dmg tomado durante ", s.dmg_taken,
		" | frame adv medio ", "%.1f" % fa_avg)

# Mesmo lookup de _forgotten_moves, mas devolve TODAS as skills visiveis do
# assento (usadas ou nao), pra listagem completa do relatorio.
func _all_moves(pid):
	var main_node = find_parent("Main")
	if main_node == null:
		return []
	var ab = main_node.find_node("P" + str(pid) + "ActionButtons")
	if ab == null:
		return []
	var moves = []
	for button in ab.buttons:
		if button.is_visible():
			moves.append(button.action_name)
	return moves

# ponytail: junta os dados num arquivo unico, um objeto JSON por linha (JSONL
# -- facil de ler com Python/Excel depois, sem precisar caçar no godot.log
# nem perder dado se a sessao crashar em seguida). Vai pra _ai_dev_dir().

func _append_stats_file(match_num):
	if not _ai_dev_logs():
		return
	_append_jsonl(_ai_dev_dir() + "/enemyai_stats.jsonl", {
		"match": match_num,
		"build": _BUILD_TAG,
		"config": _p2_score_config(),
		"p2": _action_stats.get("P2", {}),
		"p2_forgotten": _forgotten_moves(2),
		"hp_final": {"p1": p1.hp, "p2": p2.hp},
	})

# §50 (so medida): tempo da copia pro ghost por parte, em us, somado por
# decisao (AIController zera em make_move e manda no evento do lote).
var ai_copy_prof = {}
var ai_ghost_ticks = 0
# §56 (so medida): relogio do turno no jogo real, em us -- envio da ultima acao,
# primeiro/ultimo tick simulado depois dele. AIController le na decisao seguinte.
var ai_tp = {"sub_us": 0, "sub_cost_us": 0, "first_us": 0, "last_us": 0, "n": 0, "fr": 0, "fr_max_us": 0, "fr_prev_us": 0, "phys": 0}
func _ai_prof(key, t0):
	ai_copy_prof[key] = ai_copy_prof.get(key, 0) + OS.get_ticks_usec() - t0

# Desliga o objeto do ghost sem liberar: tira as conexoes pro jogo (o
# on_object_spawned reconecta) e tira da arvore. tree_exited desconectado antes,
# senao _on_obj_exit_tree mexe em game.objects no meio do laco.
func _ai_detach_obj(o):
	for sig in o.get_signal_list():
		for c in o.get_signal_connection_list(sig.name):
			if c.target is Game:
				o.disconnect(sig.name, c.target, c.method)
	if o.get_parent():
		o.get_parent().remove_child(o)

# Rastro de crash (so lote, opts.trace_from = tick da partida a partir do qual
# grava): uma linha por passo, arquivo fechado a cada linha. A ultima linha do
# trace.txt e o que estava rodando quando o processo morreu. Separado do
# inflight_*.txt de proposito: aquele alimenta a lista negra do rodador.
var ai_trace = ""

func ai_tr(text):
	if ai_trace == "":
		return
	var f = File.new()
	if f.open(ai_trace, File.READ_WRITE) == OK:
		f.seek_end()
	elif f.open(ai_trace, File.WRITE) != OK:
		return
	f.store_line(text)
	f.close()

func _ai_tr_obj(o):
	if o == null:
		return "NULL"
	if not is_instance_valid(o):
		return "FREED"
	var s = str(o.get("obj_name")) + ":" + o.filename.get_file().get_basename()
	var sm = o.get("state_machine")
	var st = sm.get("state") if is_instance_valid(sm) else null
	s += ":" + (str(st.name) + "@" + str(st.get("current_tick")) if is_instance_valid(st) else "SEM_ESTADO")
	return s + (":off" if o.get("disabled") else "")

func _ai_tr_state():
	var s = _ai_tr_obj(p1) + " q=" + str(p1.get("queued_action")) + " | " + _ai_tr_obj(p2) + " q=" + str(p2.get("queued_action")) + " | objs"
	for o in objects:
		s += " " + _ai_tr_obj(o)
	s += " | nulos"
	for k in objs_map:
		if objs_map[k] == null:
			s += " " + str(k)
	return s

func _append_jsonl(path, record):
	var f = File.new()
	var err = f.open(path, File.READ_WRITE)
	if err != OK:
		err = f.open(path, File.WRITE)
		if err != OK:
			print("EnemyAI: nao consegui abrir ", path, " (erro ", err, ")")
			return
	else:
		f.seek_end()
	f.store_line(JSON.print(record))
	f.close()

# ponytail: pega os pesos de score REAIS usados nesta partida (assento P2, o
# mesmo que o resto do relatorio ja foca) -- os AIController viram filhos do
# Game em autoplay (ver _ready acima), ainda vivos aqui porque isto roda
# antes de qualquer queue_free/rematch. So funciona em autoplay; fora disso
# devolve vazio, sem erro (traditional mode nao seta ai_id).
func _p2_score_config():
	for c in get_children():
		if c.get("ai_id") != null and c.ai_id == 2 and c.has_method("get_score_config"):
			return c.get_score_config()
	return {}

# Mesmo padrao de lookup que AIController usa (main.find_node) -- lista os
# botoes visiveis do assento que nunca apareceram em _action_stats.
func _forgotten_moves(pid):
	var main_node = find_parent("Main")
	if main_node == null:
		return []
	var ab = main_node.find_node("P" + str(pid) + "ActionButtons")
	if ab == null:
		return []
	var used = _action_stats.get("P" + str(pid), {}).keys()
	var forgotten = []
	for button in ab.buttons:
		if button.is_visible() and not (button.action_name in used):
			forgotten.append(button.action_name)
	return forgotten

func _ai_online():
	# multiplayer_active tem getter que da false pra quem ASSISTE (Network.gd do jogo):
	# sem os dois de baixo a IA ligava na partida online assistida (§102)
	# ai_net_bots: host do prototipo de 2v2 online (DuoNet.gd), que pensa pelos bots
	return (Network.multiplayer_active or SteamLobby.SPECTATING or Network.relay_spectating) and not Global.has_meta("ai_net_bots")

# log de desenvolvimento (Observer, enemyai_stats): a pasta vem de fora do mod, da
# variavel YOMI_DEV_DIR (lote) ou do texto de user://enemyai_dev.flag. Sem isso, "" = nao grava.
var _ai_dev_dir_cache = null
func _ai_dev_dir():
	if _ai_dev_dir_cache == null:
		_ai_dev_dir_cache = OS.get_environment("YOMI_DEV_DIR")
		var f = File.new()
		if _ai_dev_dir_cache == "" and f.open("user://enemyai_dev.flag", File.READ) == OK:
			_ai_dev_dir_cache = f.get_as_text().strip_edges()
			f.close()
	return _ai_dev_dir_cache

func _ai_dev_logs():
	return _ai_dev_dir() != ""

func _ai_option(key, fallback):
	var m = find_parent("Main")
	if m and m.has_node("ModOptions"):
		var v = m.get_node("ModOptions").get_setting("_EnemyAIOptions", key)
		if v != null:
			return v
	return fallback
#

# Copia do jogo real pro ghost. Unico ponto: IA (AIController.setup_ghost_game)
# e o teste do AirGrab (_ai_probe_airgrab) passam por aqui.
# ponytail: personagem de mod vai pelo copy_to vanilla. fast_copy_to e parcial
# (so state atual + state_variables); mod que guarda referencia fora disso fica
# com nulo no ghost e mata o processo (dump 2026-12-10: Diavolo.OnAirGrab ->
# get_kc() nulo, kingCrimsonID so vai no Diavolo.copy_to; ESTADO §47.3).
# Custo: a 1a copia do turno e cara com mod; as outras pulam estado intocado (_ai_slim_states).
# Golpe de mod le e escreve em Global.current_game de dentro da sim. No vanilla isso e a partida
# real: cada sim do Raging Beast Throw somava 200 ticks no relogio dela (sweep, 159). Na copia e
# na sim da IA a partida e o proprio ghost. ghost_game dele fica nulo de proposito: o TimeSkip do
# Diavolo pega o ghost por la e chama simulate_one_tick() em chamada adiada, fora da nossa sim
# (antes pegava o ghost da previsao do jogador).
func ai_copy_to_ghost(ghost, fast):
	var real = Global.current_game
	Global.current_game = ghost
	var mode = _ai_copy_to_ghost(ghost, fast)
	Global.current_game = real
	return mode

func _ai_copy_to_ghost(ghost, fast):
	ghost.ghost_hidden = true # sim da IA nao aparece na tela
	ghost.ai_trace = ai_trace
	ghost.time = time
	ghost.max_char_distance = max_char_distance
	for pair in [[p1, ghost.p1], [p2, ghost.p2]]:
		_ai_reset_ghost_vars(pair[0], pair[1])
		_ai_sync_history(pair[0], pair[1])
	# 1a copia do turno: tudo. As seguintes reaproveitam os objetos em campo e, com mod, pulam
	# os estados que ninguem mexeu desde entao.
	var slim = fast and ghost.ai_full_tick == current_tick
	ghost.ai_full_tick = current_tick
	var pool = _ai_take_objects(ghost) if slim and ai_obj_reuse else {}
	if fast and not ai_has_mod_char():
		fast_copy_to(ghost, pool)
		_ai_copy_char_vars(p1, ghost.p1) # juke_startup_ticks do Mutant ficava da sim passada
		_ai_copy_char_vars(p2, ghost.p2)
		return "fast"
	var _t = OS.get_ticks_usec()
	var maps = [p1.state_machine.states_map, p2.state_machine.states_map]
	if slim:
		p1.state_machine.states_map = _ai_slim_map(p1, ghost.p1)
		p2.state_machine.states_map = _ai_slim_map(p2, ghost.p2)
	var field = objects
	if fast:
		objects = [] # o copy_to vanilla recriaria todos; quem copia e o _ai_copy_objects
	copy_to(ghost)
	p1.state_machine.states_map = maps[0]
	p2.state_machine.states_map = maps[1]
	if fast:
		objects = field
		clean_objects() # refaz o active_objects, que o copy_to esvaziou junto
		_ai_copy_objects(ghost, pool)
		ghost.show_state()
	_ai_resync_fighters(ghost)
	_ai_prof("mod_slim" if slim else "mod_full", _t)
	_t = OS.get_ticks_usec()
	# copy_to vanilla nao leva variavel propria do personagem (Alonso `dolls`):
	# no ghost reaproveitado ela ficava com bonecos de sims anteriores ja
	# liberados e Alonso.tick chamava get_pos() neles (crash, sweep #18 PinSummon)
	_ai_copy_char_vars(p1, ghost.p1)
	_ai_copy_char_vars(p2, ghost.p2)
	# build 109: setup_audio e deferred, ghost simula no mesmo frame -> sfx_player null
	_ai_ready_audio(ghost.p1)
	_ai_ready_audio(ghost.p2)
	_ai_prof("mod_vars", _t)
	return "slim" if slim else "full"

# change_state roda _enter no ghost, e _enter mexe em estado dos DOIS lutadores (gasta
# medidor, burst e movimento aereo, reset_combo, reset_momentum do oponente). O BaseObj.copy_to
# vanilla so re-sincroniza invulnerabilidade e a propria velocidade: tem que ser depois das
# duas copias. No caminho de mod faltava ate o build 140 (ghost com o super ja cobrado, §97).
# _AI_LOOSE: do BaseChar, fora de state_variables, e o jogo usa o ultimo valor. Agarrao sem posicao
# no quadro segura a vitima onde o agarrao ANTERIOR segurou: na sim, 72 px fora (Simon, fid do 150).
# Sim que acaba no tick do acerto deixava o hitlag dele pra sim seguinte (4,8 ticks parados).
# Lidas todas as 70 var do BaseChar fora de state_variables: as outras sao tela, conquista ou menu.
const _AI_LOOSE = ["throw_pos_x", "throw_pos_y", "busy_interrupt", "buffered_global_hitlag", "previous_input", "HOLD_RESTARTS"]

func _ai_resync_fighters(ghost):
	for pair in [[p1, ghost.p1], [p2, ghost.p2]]:
		_ai_sync_machine(pair[0], pair[1])
		pair[0]._copy_state_variables_to(pair[1])
		for n in _AI_LOOSE:
			var v = pair[0].get(n)
			pair[1].set(n, v.duplicate(true) if v is Array or v is Dictionary else v)
		_ai_sync_cache(pair[0], pair[1])

# get_pos/get_vel leem um cache que so o tick renova: apanhou no fim do tick, e o 1o tick do turno ainda
# le a posicao e a velocidade de antes. A simulacao tem que ler o mesmo valor velho.
func _ai_sync_cache(from, to):
	# O corpo inteiro de novo (posicao, velocidade): o _enter que a copia roda num lutador mexe no outro (ClashLoop do
	# Delta poe a posicao, StickyBombThrow zera a velocidade). Direto no corpo, porque o set_vel e do mod: o da
	# Temptress multiplica por 1,25 no dash, o do Seigen ignora.
	if is_instance_valid(from.chara) and is_instance_valid(to.chara):
		from.chara.copy_to(to.chara)
	if from.data is Dictionary:
		to.data = from.data.duplicate(true)
		to.obj_data = to.data["object_data"]
	# Largura muda em luta (Plaything da Temptress) e o copy_to do objeto nao leva; e a copia dos golpes do historico
	# reaplica no ghost a caixa de um que ja acabou (Simon levantava com a caixa de deitado).
	for box in ["hurtbox", "collision_box"]:
		from.get(box).copy_to(to.get(box))
		for v in ["pos_x", "pos_y", "facing"]: # como o ultimo tick deixou (objeto preso no teto: 51 px)
			to.get(box).set(v, from.get(box).get(v))
	# Forma nova troca os quadros (Vessel desperta, Undyne, Miko) ou o proprio no do sprite (mecha do Simon), e o
	# agarrao acha a vitima pelo quadro: 1 despertar simulado e toda sim seguinte a deixava 22 px fora.
	if is_instance_valid(from.sprite):
		to.sprite = to.get_node(from.get_path_to(from.sprite))
		for v in ["frames", "animation", "frame"]:
			to.sprite.set(v, from.sprite.get(v))

# §97: o copy_to vanilla recopia TODOS os estados do lutador (200+ em personagem de mod): 95 ms
# por simulacao, 73% do prazo da IA. Durante a copia, o mapa do lutador REAL troca os estados
# iguais aos do ghost por um que nao faz nada; o do ghost fica inteiro (_enter/_exit consultam).
# Igual = mesmo tick de inicio e de execucao: entrar no estado, no real ou na sim, muda os dois.
# Lista de cancelamento um golpe pode mudar em OUTRO (Raiment da Ascender mexe em todos, Guillotine da
# Calamity no pouso) e a IA consulta na sim: esses so entram no _ai_touched, que leva as listas; recopiar
# todos custaria a copia completa a cada Raiment simulado. Objeto de campo nao tem a lista (null).
# Devolve os mapas de verdade, pra por de volta.
class StateStub:
	func copy_to(_state):
		pass
	func copy_hurtbox_states(_state):
		pass

# Estados que o tick() do personagem escreve sem entrar neles, entao os ticks nao acusam: a
# faisca do Wizard (dash 8 vira 12, pulo 1.5x) so e desfeita quando o contador zera, e uma
# simulacao que acabava antes deixava o ghost rapido em todas as seguintes. Varridos o vanilla
# e 55 zips de mod: nenhum outro estado parado e escrito com efeito na luta.
const _AI_TOUCHED = {"DashForward": "dash_speed", "Jump": "x_modifier", "DoubleJump": "x_modifier"}
var _ai_watch = {} # cena do lutador -> {estado: variavel}: os de cima e quem tem got_hit

# Apanhar avisa TODOS os golpes (o CharState liga o sinal), e o GRAVEDIGGER do Gyre (atordoa 999, vira 25) e o
# ConjureWeapon do Wizard guardam isso parados.
func _ai_watched(f):
	if not _ai_watch.has(f.filename):
		var w = _AI_TOUCHED.duplicate()
		for n in f.state_machine.states_map:
			if f.state_machine.states_map[n].get("got_hit") != null:
				w[n] = "got_hit"
		_ai_watch[f.filename] = w
	return _ai_watch[f.filename]

var ai_full_tick = -1 # no ghost: tick do jogo real na ultima copia completa
var _ai_state_stub = StateStub.new()
var _ai_touched = {} # lutador ou objeto do ghost -> estados mexidos; o _ai_sync_machine gasta

func _ai_same_ticks(a, b):
	return a.start_tick == b.start_tick and a.current_real_tick == b.current_real_tick and a.exit_tick == b.exit_tick

func _ai_slim_map(from, to):
	var sm = from.state_machine
	var there = to.state_machine.states_map
	var map = {}
	var watch = _ai_watched(from)
	_ai_touched[to] = []
	for n in sm.states_map:
		var a = sm.states_map[n]
		var b = there.get(n)
		var same = b != null and a != sm.state and b != to.state_machine.state and _ai_same_ticks(a, b) \
			and not (n in watch and a.get(watch[n]) != b.get(watch[n]))
		map[n] = _ai_state_stub if same else a
		if not same or a.get("interrupt_into") != b.get("interrupt_into"):
			_ai_touched[to].append(n)
	return map

# Campo ghost_* (do BaseChar, do Wizard, de mod) so muda no ghost e nao entra em copia nenhuma. Sem
# voltar ao do real: depois do 1o bloqueio simulado o get_block_data devolvia o timing do golpe
# ANTERIOR (§95), e depois do 1o hover simulado o Wizard flutuava em toda simulacao da luta (§97).
# O reset_ghost() do vanilla veio na atualizacao de 2026-12-20 e saiu na de 12-21 (§96).
var _ai_ghost_vars = {} # script -> nomes

func _ai_reset_ghost_vars(from, to):
	var sc = from.get_script()
	if not _ai_ghost_vars.has(sc):
		_ai_ghost_vars[sc] = []
		for p in sc.get_script_property_list():
			if p.name.begins_with("ghost_"):
				_ai_ghost_vars[sc].append(p.name)
	for n in _ai_ghost_vars[sc]:
		var v = from.get(n)
		if typeof(v) != TYPE_OBJECT: # o Goon (mod com IA propria) guarda o ghost DELE em ghost_game
			to.set(n, v)

# Depois da copia: estado atual, historico e fila do ghost iguais aos do real. O _enter que a copia roda pode
# recusar o golpe e cair em outro estado, porque ve variavel da sim passada: Seigen grimblade com
# cooldown > 0 devolve "Wait", o ghost ficava parado e a IA nao via a espada vindo (§97). Aqui o
# certo entra sem _enter, e o errado recebe de volta o que a copia escreveu nele.
# _AI_LISTS: listas de cancelamento que o golpe muda em jogo (parry e AerialMovement, tiro do Cowboy
# troca 8 categorias). O property_list nao leva lista: valia a da simulacao anterior.
const _AI_LISTS = ["interrupt_into", "interrupt_from", "interrupt_exceptions", "hit_cancel_into",
	"hit_cancel_exceptions", "busy_interrupt_into", "allowed_stances", "interrupt_frames"]

func _ai_sync_machine(from, to):
	var a = from.current_state()
	var sm = to.state_machine
	if sm.state.name != a.name:
		sm._change_state(a.name, a.copy_data(), false, false)
	# O golpe atual vai sempre de novo: o _enter que a copia roda num lutador escreve no golpe do OUTRO, ja copiado
	# (GehennaSuper do Unbridled soma 4 no hitstun do oponente: preso 4 quadros a mais em toda sim).
	a.copy_to(sm.state)
	a.copy_hurtbox_states(sm.state)
	# Estado em que o ghost entrou durante a copia, depois de o _ai_slim_map comparar: o errado acima, e o que a
	# saida do golpe simulado poe no OUTRO lutador (agarrao da Temptress solta a vitima em Fall). Vai de novo.
	var late = []
	for y in sm.states_stack:
		var x = from.state_machine.states_map[y.name]
		if not _ai_same_ticks(x, y):
			x.copy_to(y)
			x.copy_hurtbox_states(y)
			late.append(y.name)
	# O que o property_list do estado nao leva, dos estados mexidos; sem lista (copia completa,
	# objeto novo), de todos. So agora, com os objetos do ghost ja no lugar.
	for n in late + _ai_touched.get(to, from.state_machine.states_map.keys()):
		var x = from.state_machine.states_map[n]
		var y = sm.states_map.get(n)
		if y == null:
			continue
		_ai_copy_char_vars(x, y)
		y.data = x.copy_data() # o copy_state nativo passa a mesma lista: a sim escreveria na da partida real
		y.current_tick = x.current_tick # Landing le o do estado anterior
		for v in _AI_LISTS:
			var list = x.get(v)
			if list is Array:
				y.set(v, list.duplicate())
		# Caixas dos membros so andam no tick do estado, que a pausa de impacto segura: a sim
		# colidia onde a sim anterior as deixou.
		for i in range(x.limb_hurtboxes.size()):
			for v in ["pos_x", "pos_y", "facing"]:
				y.limb_hurtboxes[i].set(v, x.limb_hurtboxes[i].get(v))
	_ai_touched.erase(to)
	_ai_sync_history(from, to)
	sm.states_stack.append(sm.state)
	sm.queued_states = from.state_machine.queued_states.duplicate()
	sm.queued_data = from.state_machine.queued_data.duplicate()

# Historico de estados do ghost = o do real ate antes do estado atual (o change_state da copia
# empilha o atual). O copy_to vanilla so acrescenta, porque o ghost dele e sempre novo: no
# reaproveitado a pilha crescia 32 por copia (a copia ficava 2-3x mais lenta ate o fim da
# luta) e o _enter via como estado anterior o ultimo da simulacao passada.
func _ai_sync_history(from, to):
	var hist = from.state_machine.states_stack
	var sm = to.state_machine
	sm.states_stack.clear()
	for i in range(hist.size() - 1):
		sm.states_stack.append(sm.states_map[hist[i].name])

# Objetos em campo (projetil, stand, boneco). O vanilla cria um novo por copia, e o init() monta
# todos os estados dele: 32 ms por boneco do Alonso, 5 ms por granada do Robot. Aqui volta o da
# simulacao anterior do mesmo turno, se estiver inteiro, com o real copiado por cima.
var ai_obj_reuse = true

func _ai_take_objects(ghost):
	var pool = {}
	for x in ghost.objects.duplicate():
		if not is_instance_valid(x) or x.disabled or x.is_queued_for_deletion() or not x.has_meta("ai_nodes"):
			continue
		var whole = true
		for id in x.get_meta("ai_nodes"):
			var n = instance_from_id(id)
			if n == null or n.is_queued_for_deletion() or not n.is_inside_tree():
				whole = false
				break
		if whole:
			_ai_detach_obj(x)
			ghost.objects.erase(x)
			pool[x.obj_name] = x
	return pool

func _ai_node_ids(node, out):
	for c in node.get_children():
		out.append(c.get_instance_id())
		_ai_node_ids(c, out)
	return out

func _ai_copy_objects(ghost, pool):
	var made = []
	for o in objects:
		if not is_instance_valid(o) or o.disabled:
			continue
		if ai_trace != "":
			ai_tr("copia: objeto " + _ai_tr_obj(o))
		var full = o.state_machine.states_map
		var x = pool.get(o.obj_name)
		if x != null and x.filename == o.filename:
			pool.erase(o.obj_name)
			ai_copy_prof["n_reuse"] = ai_copy_prof.get("n_reuse", 0) + 1
			var sm = x.state_machine
			o.state_machine.states_map = _ai_slim_map(o, x)
			for hb in x.hitboxes:
				if hb.active:
					hb.deactivate()
			_ai_sync_history(o, x)
			x.creator = null # o copy_to so escreve quando acha o par
			# o change_state da copia sai do estado atual, como num objeto novo: sair do ultimo
			# da simulacao passada rodaria o _exit dele (disable_at_end desliga o objeto)
			sm.state.active = false
			sm.state = sm.states_map[o.current_state().name]
		else:
			x = load(o.filename).instance()
			x.set_meta("ai_nodes", _ai_node_ids(x, []))
		x.obj_name = o.obj_name
		x.id = o.id # on_object_spawned escolhe o dono pelo id: sem isto era o oponente, e o acerto em combo saia com dano de 1o
		# o fix_ghost_objects do main.gd faz isto no ghost do jogo. Sem isto o estado que o objeto ja
		# usou na luta nao rodava mais os _frame_N dele na simulacao (boneco do Alonso, stand, drone)
		x.is_ghost = true
		ghost.on_object_spawned(x)
		# rebatido, o objeto troca de id e o dono fica o antigo (Sooz RudeBuster, Chara Reflect)
		x.fighter_owner = ghost.get_player(o.fighter_owner.id) if o.fighter_owner else null
		o.copy_to(x)
		o.state_machine.states_map = full
		made.append([o, x])
	ai_copy_prof["n_obj"] = ai_copy_prof.get("n_obj", 0) + made.size()
	for x in pool.values():
		x.queue_free()
	if not ai_obj_reuse:
		return # controle do copy_check: objeto novo e copy_to vanilla, mais nada
	# Depois de todos existirem (variavel que aponta pra outro objeto acha o par dela no ghost):
	# o que o _enter da copia reescreveu, igual _ai_resync_fighters (com disable_at_end ele ate
	# desliga o objeto), e o que o copy_to vanilla deixa de fora.
	for pair in made:
		var o = pair[0]
		var x = pair[1]
		if typeof(o.creator) == TYPE_STRING: # rebatido, o RudeBuster guarda so o nome; o copy_to poe o no do dono antigo
			x.creator = o.creator
		var born = o.spawn_data # o copy_to poe o dado do golpe atual; a poca do Bloodhound le o do nascimento
		x.spawn_data = born.duplicate(true) if born is Array or born is Dictionary else born
		_ai_sync_machine(o, x)
		o._copy_state_variables_to(x)
		_ai_copy_char_vars(o, x)
		for i in range(o.hitboxes.size()):
			if not o.hitboxes[i].active: # o vanilla so copia as ativas
				o.hitboxes[i].copy_to(x.hitboxes[i])
		_ai_sync_cache(o, x)

# Prova final da copia (lote, opts.fid: N): a cada N turnos roda no ghost da IA as jogadas que os
# dois lados mandaram de verdade e compara, tick a tick, com o que o jogo fez depois. Evento "fid":
# d = 1o tick com vida, estado, posicao, barra, burst ou combo diferente (-1 = igual ate a jogada seguinte), sim e
# real = o que cada um tinha nele. Unica medida que pega golpe no meio, objeto em campo e mod juntos.
var _fid_every = 0
var _fid_n = 0
var _sweep_sig = {} # testador: partida real antes da copia (_ai_leak)
var _sweep_stale = {} # testador, sweep_audit: campos ja anotados
var _fid_audit_every = 0 # opts.copy_audit, em replay (com IA quem audita e o AIController)
var _fid = null
var _fid_step = null # opts.fid_audit: ghost andando junto com o jogo neste turno, auditado a cada tick

# Jogada de f neste turno: na fila (ao vivo) ou no replay, que so enfileira dentro do tick.
func _ai_fid_queue(f):
	if ReplayManager.playback:
		return ReplayManager.frames[f.id].get(current_tick + 1, {}).duplicate(true)
	return {} if f.queued_action == null else {"action": f.queued_action, "data": f.queued_data, "extra": f.queued_extra}.duplicate(true)

# Jogo -> ghost, com a jogada dos dois lados na fila. Devolve as jogadas.
func _ai_fid_load(ghost):
	ai_copy_to_ghost(ghost, true)
	var act = []
	for pair in [[p1, ghost.p1], [p2, ghost.p2]]:
		var q = _ai_fid_queue(pair[0])
		pair[1].queued_action = q.get("action")
		pair[1].queued_data = q.get("data")
		pair[1].queued_extra = q.get("extra")
		act += [q.get("action"), str(q.get("data")), pair[0].current_state().state_name]
	return act

func _ai_fid_sig(g):
	var out = []
	for f in [g.p1, g.p2]:
		var pos = f.get_pos()
		out += [f.hp, f.current_state().state_name, pos.x, pos.y, f.super_meter, f.supers_available, f.burst_meter,
			f.bursts_available, f.combo_count, f.air_movements_left, f.feints, f.penalty]
	return out

func _ai_fid_turn():
	if _fid != null:
		var rec = {"ev": "fid", "t": _fid.t, "act": _fid.act, "n": int(min(60, _fid.real.size())), "d": -1}
		for k in range(_fid.sims.size()):
			for i in range(min(rec.n, _fid.sims[k].size())):
				if rec.d < 0 and str(_fid.sims[k][i]) != str(_fid.real[i]):
					rec.d = i
					rec.copy = k
					rec.sim = _fid.sims[k][i]
					rec.real = _fid.real[i]
		_ai_batch_ev(rec)
		_fid = null
	_fid_step = null
	_fid_n += 1
	var ghost = null
	for c in get_children():
		if _ai_is_replay and ghost == null and c.has_method("setup_ghost_game") and c.ghost_viewport == null:
			c.ghost_viewport = c._new_ghost_viewport() # replay: ninguem decide, ninguem criou o ghost
			c.setup_ghost_game()
		if is_instance_valid(c.get("ghost_game")):
			ghost = c.ghost_game
	var audit = current_tick == int(Global.get_meta("ai_batch").get("opts", {}).get("fid_audit", -1))
	if ghost == null or (_fid_n % _fid_every != 0 and not audit):
		return
	ReplayManager.resimulating = true
	_fid = {"t": current_tick, "act": [], "sims": [], "real": []}
	var turn = 60 # replay: ate a proxima jogada gravada
	if _ai_is_replay:
		for f in [p1, p2]:
			for k in ReplayManager.frames[f.id]:
				if k > current_tick + 1:
					turn = int(min(turn, k - current_tick - 1))
	# replay: 2 vezes, porque a 1a copia do turno e a completa e a IA vive das seguintes
	for _r in range(2 if _ai_is_replay else 1):
		_fid.act = _ai_fid_load(ghost)
		if _r == 1 and _fid_audit_every > 0 and _fid_n % _fid_audit_every == 0: # ~1,4 s cada
			_ai_batch_ev({"ev": "copy_audit", "t": current_tick, "diff": ai_copy_audit(ghost)})
		var sim = []
		for _i in range(60 if _r == 0 else turn): # a 1a vai alem do turno: suja o ghost pra 2a
			ghost.simulate_one_tick()
			sim.append(_ai_fid_sig(ghost))
		_fid.sims.append(sim)
	if audit:
		_ai_fid_load(ghost)
		_fid_step = ghost
		_ai_batch_ev({"ev": "fid_audit", "t": current_tick, "diff": ai_copy_audit(ghost)})
	ReplayManager.resimulating = false

# Auditoria da copia (lote, opts.copy_audit): o que saiu diferente do real logo depois de
# copiar. {"1.variavel" ou "1.Estado.variavel": [real, ghost]}; vazio = copia fiel.
func ai_copy_audit(ghost):
	var out = {}
	var pairs = [[p1, ghost.p1], [p2, ghost.p2]]
	for o in objects:
		if is_instance_valid(o) and not o.disabled:
			var x = ghost.objs_map.get(o.obj_name)
			if is_instance_valid(x):
				pairs.append([o, x])
			else:
				out[o.filename.get_file() + ".falta"] = [o.obj_name, ""]
	for pair in pairs:
		var a = pair[0]
		var b = pair[1]
		var pre = str(a.id) + "." if a in [p1, p2] else "%s#%s." % [a.filename.get_file().get_basename(), a.obj_name]
		var sa = a.current_state()
		var sb = b.current_state()
		var da = a.get_data().object_data # get_pos/get_vel leem o cache do ultimo update_data
		var db = b.get_data().object_data
		var va = {"_st": [sa.state_name, sa.current_tick], "_pos": [da.position_x, da.position_y], "_vel": [da.vel_x, da.vel_y],
			"_face": a.get_facing_int(), "_ground": a.is_grounded(),
			"_hist": _ai_hist(a), "_queue": a.state_machine.queued_states}
		var vb = {"_st": [sb.state_name, sb.current_tick], "_pos": [db.position_x, db.position_y], "_vel": [db.vel_x, db.vel_y],
			"_face": b.get_facing_int(), "_ground": b.is_grounded(),
			"_hist": _ai_hist(b), "_queue": b.state_machine.queued_states}
		for n in a.state_variables:
			va[n] = a.get(n)
			vb[n] = b.get(n)
		va["_sorteio"] = [a.logic_rng.state, a.logic_rng_static.state]
		vb["_sorteio"] = [b.logic_rng.state, b.logic_rng_static.state]
		va["_dono"] = a.fighter_owner.id if a.fighter_owner else 0
		vb["_dono"] = b.fighter_owner.id if b.fighter_owner else 0
		va["_criador"] = a.creator.obj_name if typeof(a.creator) == TYPE_OBJECT and is_instance_valid(a.creator) and not a.creator.disabled else ""
		vb["_criador"] = b.creator.obj_name if typeof(b.creator) == TYPE_OBJECT and is_instance_valid(b.creator) and not b.creator.disabled else ""
		if _ai_plain(sa.data):
			va["_dado"] = sa.data
			vb["_dado"] = sb.data
		for n in _ai_script_vars(b):
			var r = b.get(n)
			if r is Node and r.is_inside_tree() and is_a_parent_of(r):
				out[pre + n + " -> jogo real"] = [str(r.name), ""]
		_ai_audit_vars(a, b, "", va, vb)
		for i in range(a.hitboxes.size()):
			va["_hb%d" % i] = [a.hitboxes[i].active, a.hitboxes[i].tick if a.hitboxes[i].active else 0, a.hitboxes[i].hit_objects]
			vb["_hb%d" % i] = [b.hitboxes[i].active, b.hitboxes[i].tick if b.hitboxes[i].active else 0, b.hitboxes[i].hit_objects]
			_ai_audit_vars(a.hitboxes[i], b.hitboxes[i], "_hb%d." % i, va, vb)
		for box in ["hurtbox", "collision_box"]:
			va["_" + box] = _ai_box(a.get(box), true)
			vb["_" + box] = _ai_box(b.get(box), true)
		va["_sprite"] = _ai_sprite_sig(a.sprite)
		vb["_sprite"] = _ai_sprite_sig(b.sprite)
		for name in a.state_machine.states_map:
			var x = a.state_machine.states_map[name]
			var y = b.state_machine.states_map.get(name)
			if y == null or x.get_script() == null:
				continue
			for i in range(x.limb_hurtboxes.size()):
				va["%s._membro%d" % [name, i]] = _ai_box(x.limb_hurtboxes[i], false)
				vb["%s._membro%d" % [name, i]] = _ai_box(y.limb_hurtboxes[i], false)
			_ai_audit_vars(x, y, str(name) + ".", va, vb)
		for k in va:
			if str(va[k]) != str(vb[k]):
				out[pre + k] = [str(va[k]), str(vb[k])]
			elif _ai_shared(va[k], vb[k]):
				out[pre + k + " -> mesma lista"] = [str(va[k]), ""]
	return out

# So vai pra comparacao por texto o que nao e igual de cara: sao ~30 mil variaveis por auditoria.
func _ai_audit_vars(a, b, pre, va, vb):
	for n in _ai_script_vars(a):
		var v = a.get(n)
		if _ai_plain(v):
			var w = b.get(n)
			if not (typeof(v) in _AI_PLAIN and typeof(v) == typeof(w) and v == w):
				va[pre + n] = v
				vb[pre + n] = w

var _ai_var_names = {} # script -> nomes: pedir a lista toda vez custa mais que comparar

func _ai_script_vars(o):
	var sc = o.get_script()
	if not _ai_var_names.has(sc):
		_ai_var_names[sc] = []
		for p in sc.get_script_property_list():
			_ai_var_names[sc].append(p.name)
	return _ai_var_names[sc]

# Lista/dicionario por referencia: a sim escreve no do jogo real. O == do Godot 3 compara
# referencia em Dictionary e conteudo em Array (por isso o append).
func _ai_shared(v, w):
	if v is Dictionary:
		return v == w
	if not v is Array:
		return false
	v.append(null)
	var same = w.size() == v.size()
	v.pop_back()
	return same

# Simular nao pode mexer na partida real: golpe de mod escreve em Global.current_game de dentro da
# sim (Raging Beast Throw soma 200 ticks no relogio). O testador le antes da copia e depois da sim.
var _sweep_props = [] # [objeto, variavel, nome no relatorio]: montar a lista custa mais que ler

func _ai_real_sig():
	if _sweep_props.empty():
		for o in [self, p1, p2]:
			for n in _ai_script_vars(o):
				if n[0] != "_" and not (o == self and n.begins_with("ai_")):
					_sweep_props.append([o, n, ("jogo." if o == self else str(o.id) + ".") + n])
	var out = {}
	for q in _sweep_props:
		var v = q[0].get(q[1])
		if _ai_plain(v):
			out[q[2]] = str(v)
	return out

func _ai_leak():
	var out = {}
	var sig = _ai_real_sig()
	for k in sig:
		if sig[k] != _sweep_sig.get(k):
			out[k] = [_sweep_sig.get(k), sig[k]]
	return out

const _AI_PLAIN = [TYPE_BOOL, TYPE_INT, TYPE_REAL, TYPE_STRING]

func _ai_plain(v):
	return typeof(v) in _AI_PLAIN or ((v is Array or v is Dictionary) and not _ai_has_object(v))

func _ai_sprite_sig(s):
	return [s.name, s.get("frames"), s.get("animation"), s.get("frame")] if is_instance_valid(s) else []

func _ai_box(b, size):
	return [b.pos_x, b.pos_y, b.facing] + ([b.x, b.y, b.width, b.height] if size else [])

# Nao chamar o last_x_states() do vanilla: ele usa Array.reverse(), que so existe no Godot 4, e no
# release metodo inexistente em tipo basico mata o processo (5 lutas de 5, build 149).
func _ai_hist(f):
	var out = []
	for st in f.state_machine.states_stack:
		out.append(st.name)
	return out

func ai_has_mod_char():
	for f in [p1, p2]:
		if is_instance_valid(f) and not f.filename.begins_with("res://characters/"):
			return true
	return false

# Teste dirigido (lote, opts.probe = "diavolo_airgrab"): Stand do Diavolo (P1)
# no AirGrab encostado no P2, copia pro ghost pelo mesmo ai_copy_to_ghost da IA
# e simula ate o agarrao conectar (Crimson AirGrab._on_hit_something ->
# Diavolo.OnAirGrab -> kc.set_pos). Sem a correcao, kc e nulo no ghost e o
# processo morre aqui. Sem AIController no jogo real: ele fica parado no turno.
func _ai_probe_airgrab(cfg):
	var res = {"match_id": cfg.get("match_id"), "build": _BUILD_TAG, "p1": cfg.p1, "p2": cfg.p2,
		"probe": "diavolo_airgrab", "winner": -1, "hp": {}, "seats": {}}
	for _i in range(600):
		if game_started and is_instance_valid(p1) and p1.initialized and p2.initialized:
			break
		yield(get_tree(), "idle_frame")
	if not p1.has_method("spawn_kc"):
		res["error"] = "P1 nao e Diavolo"
		_ai_probe_end(cfg, res)
		return
	p1.set_pos(-40, 0)
	p2.set_pos(0, 0)
	p1.spawn_kc()
	var kc = p1.get_kc()
	# Stand recem-nascido ainda sem state (init roda no tick do jogo, que esta
	# parado no turno): CallAttack -> state_machine.tick com state nulo = crash.
	if not kc.initialized:
		kc.init()
	_ai_batch_ev({"ev": "probe", "step": "kc_spawned", "init": kc.initialized})
	kc.set_pos(-14, -10)
	p1.summonCanTP = true
	p1.CallCommand("AirGrab")
	res["kc_real"] = kc.obj_name
	res["kc_state_real"] = kc.current_state().state_name
	var main_node = find_parent("Main")
	var ghost = load("res://Game.tscn").instance()
	ghost.is_ghost = true
	ghost.visible = false
	main_node.find_node("GhostViewport").add_child(ghost)
	ghost.start_game(true, main_node.match_data)
	ghost.ghost_speed = 100
	ghost.ghost_freeze = false
	# probe_old: comportamento de antes do build 115 (fast_copy_to sempre), controle do A/B
	if cfg.get("opts", {}).get("probe_old", false):
		fast_copy_to(ghost)
		res["copy"] = "fast_old"
	else:
		res["copy"] = ai_copy_to_ghost(ghost, true)
	res["kc_in_ghost"] = ghost.p1.get("kingCrimsonID") != null
	var hp0 = ghost.p2.hp
	_ai_batch_ev({"ev": "probe", "step": "sim", "copy": res.copy, "kc_in_ghost": res.kc_in_ghost})
	res["hit_tick"] = -1
	for t in range(90):
		ghost.simulate_one_tick()
		if ghost.p2.hp < hp0:
			res["hit_tick"] = t
			break
	# agarrao nao conectou pela geometria: chama o mesmo callback do acerto
	if res.hit_tick < 0:
		_ai_batch_ev({"ev": "probe", "step": "forced"})
		ghost.p1.OnAirGrab()
		res["forced"] = true
	res["p2_hp_ghost"] = [hp0, ghost.p2.hp]
	res["survived"] = true
	_ai_probe_end(cfg, res)

# Varredura golpe por golpe (lote, opts.probe = "sweep"; rodador: tools/batch/sweep.py).
# Todo botao do P1, em ordem, forcado no ghost perto do P2, pelo mesmo ai_copy_to_ghost e
# com as mesmas miras da IA. Evento "sweep" ANTES de cada etapa: se o processo morrer, o
# ultimo "sweep" sem "sweep_ok" diz golpe/posicao/mira (sweep.py reabre em i+1).
# opts:
#   sweep_start  indice inicial (retomada depois de crash)
#   sweep_ticks  ticks maximos por simulacao (padrao 60; para cedo, ver _ai_sweep_sim)
#   sweep_only   lista de golpes (reproduzir um caso so)
#   sweep_pos    lista de rotulos de posicao ("chao10", "anti25"...)
#   sweep_var    lista de miras (indice "v" do evento); vazio = ver _ai_sweep_pick
#   sweep_aims   true = todas as miras em toda posicao
#   sweep_copy   "auto" (o da IA) | "fast" (fast_copy_to sempre = antes do build 115) | "full"
#   sweep_audit  true = anota em "stale" o que ficou diferente do real depois da copia (copy_report.py)
#   sweep_all    true = testa golpe escondido no menu tambem (padrao: so o que a IA veria)
# Estados e angulos: grupo -> [y do P1, y do P2, distancias]. P1 a esquerda do P2; distancia
# negativa = do outro lado. A mira 0 (a que mais aponta pro P2) para na 1a posicao que acerta
# em cada grupo (o crash procurado e no acerto). Estado do P1 no meio de golpe: sweep_chain.
# 0 px ficou de fora: os dois no mesmo ponto exato nao acontece em partida e o
# Grab vanilla crasha em ThrowState._release (todo personagem, copia rapida e completa).
# 300 e 450 so quando pedidas em sweep_pos: golpe que acerta alem do alcance do .tscn
# (teleporte, hitbox movida por codigo) e que o corte da fase 1 descarta (reach_check.py).
const _SWEEP_POS = {
	"chao": [0, 0, [10, 25, 60, 120, 300, 450]],
	"ar": [-60, -60, [10, 25, 60, 120, 300, 450]],
	"anti": [0, -60, [25, 60]], # P2 no ar, P1 no chao
	"cima": [-60, 0, [25, 60]], # P1 no ar, P2 no chao
	"esq": [0, 0, [-25]], # P1 a direita, virado pra esquerda
	"canto": [0, 0, [25]], # P2 encostado na parede
	"defende": [0, 0, [25]], # P2 bloqueia fora do tempo
	"apara": [0, 0, [25]], # P2 apara no tempo exato (lido do "defende", como a IA le)
	"ataca": [0, 0, [25]], # P2 solta o golpe de chao mais rapido (pega o P1 no meio do golpe)
	"contra": [0, 0, [25]], # P2 solta o mais lento (o P1 acerta durante o golpe dele)
	"caido": [0, 0, [25]], # P2 derrubado (Knockdown)
}

func _ai_sweep_positions(only):
	var out = []
	for grp in _SWEEP_POS:
		var r = _SWEEP_POS[grp]
		for d in r[2]:
			var wall = stage_width if grp == "canto" else 0
			var pos = {"label": grp + str(abs(d)), "grp": grp, "x1": wall - d, "y1": r[0], "x2": wall, "y2": r[1]}
			if pos.label in only or (only.empty() and abs(d) < 300):
				out.append(pos)
	return out

# poe os dois na posicao, parados e de frente um pro outro.
# set_pos com int: float nao pega (posicao fica a da largada, -125/+125)
func _ai_sweep_place(pos):
	p1.set_pos(int(pos.x1), int(pos.y1))
	p2.set_pos(int(pos.x2), int(pos.y2))
	# menu lido no estado "Start" da largada escondia quase todo ataque de
	# personagem de mod (Alonso: 224 escondidos, 0 acertos). Em partida a IA
	# decide a partir do Wait.
	_ai_sweep_wait(p1, pos.y1 < 0)
	_ai_sweep_wait(p2, pos.y2 < 0)
	p1.update_facing()
	p2.update_facing()

# Miras desta posicao: a 1a (a que mais aponta pro oponente) e uma ainda nao testada neste
# golpe -- no fim todas passam uma vez, sem pagar miras x posicoes. Mais miras que posicoes:
# sobra (sweep.py mostra quantas; sweep_aims testa todas).
func _ai_sweep_pick(aims, seen, opts):
	var out = [0]
	if not opts.get("sweep_var", []).empty():
		out = []
		for v in opts.sweep_var:
			if int(v) < aims.size():
				out.append(int(v))
	elif opts.get("sweep_aims", false):
		out = range(aims.size())
	elif not opts.get("sweep_real", false): # partida de verdade fica suja depois do 1o golpe
		for v in range(1, aims.size()):
			if not seen.has(str(aims[v])):
				out.append(v)
				break
	return out

func _ai_sweep(cfg):
	var opts = cfg.get("opts", {})
	var start = int(opts.get("sweep_start", 0))
	var ticks = int(opts.get("sweep_ticks", 60))
	var only = opts.get("sweep_only", [])
	var copy_mode = str(opts.get("sweep_copy", "auto"))
	var test_hidden = opts.get("sweep_all", false)
	var main_node = find_parent("Main")
	var ab = null
	# espera o 1o turno real: a abertura (Start/Intro) roda inteira. Alonso so
	# entra na postura "Normal" no fim do Intro; antes, todo ataque dele some do menu.
	for _i in range(1800):
		ab = main_node.find_node("P1ActionButtons", true, false)
		if game_started and is_instance_valid(p1) and p1.initialized and p2.initialized and is_instance_valid(ab) and ab.buttons.size() > 0 and is_waiting_on_player():
			break
		yield(get_tree(), "idle_frame")
	# IA so de leitura (nunca decide: sinal desligado): a lista de miras que ela simula e o
	# dado estatico que a fase 1 usa.
	var ai = preload("res://EnemyAI/AIController.tscn").instance()
	ai.ai_id = 1
	add_child(ai)
	disconnect("player_actionable", ai, "_start_decision_thread")
	ai.target_player = p1
	ai.AIM_FIRST = 1
	var moves = []
	var buttons = {}
	for b in ab.buttons:
		if not b.action_name in moves and (only.empty() or b.action_name in only):
			moves.append(b.action_name)
			buttons[b.action_name] = b
	# inventario do kit: tipo (CharState.ActionType), chao/ar (AirType), barras de
	# super, categorias de cancelamento -- o relatorio do sweep.py agrupa por isso
	var kit = {}
	for mv in moves:
		var ks = p1.state_machine.get_node_or_null(mv)
		var cats = []
		for c in p1.action_cancels:
			for x in p1.action_cancels[c]:
				if x.state_name == mv and not c in cats:
					cats.append(c)
		kit[mv] = {"type": ks.get("type") if ks else null, "air": ks.get("air_type") if ks else null,
			"super": ks.get("super_level_") if ks else null, "title": ks.get("title") if ks else null,
			"air_move": ks.get("uses_air_movement") if ks else null, "cats": cats,
			"static": ai._state_frame_data(ks, p1), "adv": ai._state_advance(ks)}
	_ai_batch_ev({"ev": "sweep_list", "n": moves.size(), "moves": moves, "copy_mode": copy_mode, "kit": kit})
	_ai_batch_ev(_ai_kit_dump(p1, ab))
	# Stand do Diavolo: comandos do Stand so existem com ele em campo
	if p1.has_method("spawn_kc") and p1.get_kc() == null:
		_ai_batch_ev({"ev": "sweep", "i": -1, "move": "spawn_kc", "pos": "setup"})
		p1.spawn_kc()
		if not p1.get_kc().initialized:
			p1.get_kc().init()
		_ai_batch_ev({"ev": "sweep_ok", "i": -1, "move": "spawn_kc", "pos": "setup", "skip": true, "hit": false})
	p1.set("summonCanTP", true)
	# o ghost da propria IA: mesma criacao (viewport, prediction, sem _process) da decisao
	ai.ghost_viewport = ai._new_ghost_viewport()
	ai.setup_ghost_game()
	var ghost = ai.ghost_game
	var extra = {"DI": {"x": 0, "y": 0}, "feint": false, "prediction": -1, "reverse": false}
	# painel extra (opts.sweep_xkey): padroes do painel do personagem + a opcao
	# xkey trocada ("" = so os padroes, base de comparacao). Ver _ai_sweep_flip.
	if opts.has("sweep_xkey") and ab.has_method("get_extra"):
		var ex = ab.get_extra()
		for k in ex:
			if not extra.has(k):
				extra[k] = ex[k]
		var xk = str(opts.sweep_xkey)
		if xk != "" and ex.has(xk):
			extra[xk] = _ai_sweep_flip(ex[xk])
		_ai_batch_ev({"ev": "sweep_xvar", "key": xk, "val": str(extra.get(xk)), "keys": ex.keys()})
	var n_hit = 0
	var positions = _ai_sweep_positions(opts.get("sweep_pos", []))
	if opts.get("sweep_chain"):
		n_hit = _ai_sweep_chain(opts.sweep_chain, start, ab, ghost, copy_mode, extra, positions, ticks, opts.get("sweep_force", false))
		moves = opts.sweep_chain
	if opts.get("sweep_ctx"):
		n_hit = _ai_sweep_ctx(opts.sweep_ctx, start, ghost, copy_mode, extra, ticks)
		moves = opts.sweep_ctx
	var foe = _ai_sweep_foe(ai)
	var menu = {} # posicao -> golpes visiveis (vale pra todo golpe: uma leitura por posicao)
	for i in range(start, moves.size() if not (opts.get("sweep_chain") or opts.get("sweep_ctx")) else 0):
		var mv = moves[i]
		var st = p1.state_machine.get_node_or_null(mv)
		var unl = opts.get("sweep_unlock", {}).get(mv)
		var grp_hit = {}
		var hidden = {}
		var seen = {} # miras ja testadas
		var guard = {} # mira -> parry no tempo certo, lido no grupo "defende"
		for pos in positions:
			_ai_sweep_place(pos)
			if unl != null:
				_ai_sweep_unlock(p1, mv, unl)
			var air = pos.y1 < 0
			if unl != null or not menu.has(pos.label):
				menu[pos.label] = _ai_sweep_shown(ab)
			if not test_hidden and not mv in menu[pos.label]:
				if not hidden.has(air):
					hidden[air] = true
					_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": mv, "pos": pos.label, "skip": true, "hidden": true, "hit": false, "why": _ai_sweep_why(p1, mv)})
				continue
			# montar o painel tambem pode matar o processo: pos "data" no culpado
			_ai_batch_ev({"ev": "sweep", "i": i, "move": mv, "pos": "data"})
			var aims = ai._variants_for(buttons[mv], {}, 1)
			var uniq = {}
			for a in aims:
				uniq[str(a)] = true
			_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": mv, "pos": "data", "skip": true, "hit": false, "n": uniq.size(), "raw": aims.size()})
			for v in _ai_sweep_pick(aims, seen, opts):
				if (v == 0 and grp_hit.has(pos.grp)) or (pos.grp == "apara" and not guard.has(v)):
					continue
				seen[str(aims[v])] = true
				# "Parry" e marcador que so o get_block_data resolve: vale o padrao do painel
				var data = aims[v]
				if data is String and data == "Parry":
					data = _ai_sweep_data(st)
				_ai_batch_ev({"ev": "sweep", "i": i, "move": mv, "pos": pos.label, "v": v})
				# sweep_real: simula na partida real (sem ghost) -- separa bug do
				# personagem (crasha nos dois) de divergencia da copia (so no ghost)
				var real = opts.get("sweep_real", false)
				var copy = "real" if real else _ai_sweep_copy(ghost, copy_mode)
				if real:
					ghost = self
				var r = {"ev": "sweep_ok", "i": i, "move": mv, "pos": pos.label, "v": v, "copy": copy, "data": str(data).left(200)}
				if opts.get("sweep_audit", false) and not real:
					r["stale"] = {} # so a 1a vez de cada campo: quem sujou foi a simulacao anterior
					var left = ai_copy_audit(ghost)
					for k in left:
						if not _sweep_stale.has(k):
							_sweep_stale[k] = true
							r.stale[k] = left[k]
				var e = ghost.p1
				# set(): campo ausente nao vira erro de script (que abortaria a varredura)
				e.set("supers_available", 9)
				e.set("super_meter", 999)
				if unl != null:
					_ai_sweep_unlock(e, mv, unl)
				var gst = e.state_machine.get_node_or_null(mv)
				if gst == null or (gst.has_method("is_usable") and not gst.is_usable()):
					r["skip"] = true
					r["hit"] = false
					_ai_batch_ev(r)
					continue
				_ai_sweep_foe_acts(ghost.p2, pos.grp, guard.get(v), foe, extra)
				_ai_sweep_sim(ghost, mv, data, extra, ticks, r)
				if pos.grp == "defende" and ghost.p2.ghost_blocked_melee_attack != -1:
					guard[v] = {"Block Height": {"y": 1 if ghost.p2.ghost_wrong_block == "Low" else 0},
						"Melee Parry Timing": {"count": int(max(1, ghost.p2.ghost_blocked_melee_attack))}}
				_ai_batch_ev(r)
				if r.hit:
					n_hit += 1
					if v == 0:
						grp_hit[pos.grp] = true
	_ai_probe_end(cfg, {"match_id": cfg.get("match_id"), "build": _BUILD_TAG, "p1": cfg.p1, "p2": cfg.p2,
		"probe": "sweep", "winner": -1, "hp": {}, "seats": {}, "n": moves.size(), "start": start, "hits": n_hit})

# Golpes de chao do P2 que alcancam 25 px (o mais rapido e o mais lento), com o dado padrao
# do painel dele.
func _ai_sweep_foe(ai):
	var none = {"name": "Continue", "data": null, "startup": 0}
	var out = {"ataca": none, "contra": none}
	for cs in p2.action_cancels.get("GroundedAttack", []):
		var info = ai._state_frame_data(cs, p2)
		if info.damage <= 0 or info.reach < 25 or cs.state_name == "Grab":
			continue
		var m = {"name": cs.state_name, "startup": info.startup}
		if out.ataca == none or m.startup < out.ataca.startup:
			out.ataca = m
		if m.startup > out.contra.startup:
			out.contra = m
	for k in out:
		out[k]["data"] = _ai_sweep_data(p2.state_machine.get_node_or_null(out[k].name), p2)
	_ai_batch_ev({"ev": "sweep_foe", "ataca": out.ataca.name, "contra": out.contra.name})
	return out

# O que o P2 faz no turno testado (parado nos grupos de posicao)
func _ai_sweep_foe_acts(o, grp, guard, foe, extra):
	o.queued_action = "Continue"
	o.queued_data = null
	match grp:
		"defende", "apara":
			o.queued_action = "ParryHigh"
			# sem tempo conhecido, o mesmo bloqueio que get_block_data da IA usa pra medir
			o.queued_data = guard if guard else {"Block Height": {"y": 0}, "Melee Parry Timing": {"count": 19}}
			o.queued_extra = null
		"ataca", "contra":
			o.queued_action = foe[grp].name
			o.queued_data = foe[grp].data
			o.queued_extra = extra
		"caido":
			o.change_state("Knockdown")

# Uma simulacao, pelo resultado em r: hit/dmg (no P2), dmg_me (no P1), blk (tick em que o P2
# bloqueou, -1 = nao), diag (posicoes de largada e estado dos dois no 2o tick).
func _ai_sweep_sim(ghost, mv, data, extra, ticks, r):
	var e = ghost.p1
	var o = ghost.p2
	e.queued_action = mv
	e.queued_data = data
	e.queued_extra = extra
	var hp0 = o.hp
	var hp_me = e.hp
	var diag = {"e0": [e.get_pos().x, e.get_pos().y], "o0": [o.get_pos().x, o.get_pos().y], "face": e.get_facing_int()}
	# para cedo: 10 ticks depois do acerto (o callback que crasha ja rodou)
	# ou quando o P1 fica livre de novo (golpe acabou sem acertar)
	var hit_t = -1
	var sim_t = 0
	# igual a IA (AIController liga isso na sim): sem ele ThrowState._release
	# chama release_sfx_player.play() com o player ainda nulo (nasce deferred)
	ReplayManager.resimulating = true
	# encadeamento: menu lido dentro do golpe (cancelavel, hit-cancel, busy)
	# menos o menu parado = o que so existe depois dele; "self" = repete
	var base = _ai_sweep_menu(e)
	var reach = {}
	for t in range(ticks):
		ghost.simulate_one_tick()
		sim_t = t + 1
		if t == 1:
			diag["st"] = e.current_state().name
			diag["ost"] = o.current_state().name
		if not e.current_state().name in ["Wait", "Fall", "Landing"] and (e.state_interruptable or e.state_hit_cancellable or e.busy_interrupt):
			for n in _ai_sweep_menu(e):
				reach[n] = true
		if hit_t < 0 and o.hp < hp0:
			hit_t = t
		if hit_t >= 0 and t - hit_t >= 10:
			break
		if hit_t < 0 and t >= 3 and (e.state_interruptable or e.dummy_interruptable):
			break
	ReplayManager.resimulating = false
	r["hit"] = o.hp < hp0
	r["dmg"] = hp0 - o.hp
	r["dmg_me"] = hp_me - e.hp
	r["blk"] = o.ghost_blocked_melee_attack
	r["ticks"] = sim_t
	r["hit_t"] = hit_t
	r["diag"] = diag
	r["next"] = _ai_sweep_new(reach, base)
	r["self"] = reach.has(mv)
	if ghost != self:
		r["leak"] = _ai_leak()

# Auditoria do kit (tools/analysis/kit_audit.py): o personagem inteiro, nao so o
# que tem botao. Todo estado da state_machine com tipo/ar/barras/menu e as
# categorias de cancelamento (de onde entra, pra onde cancela); o mapa
# action_cancels (categoria -> estados); variaveis proprias do personagem
# (recursos: municao, postura, carga...) e o painel extra (get_extra). So leitura.
func _ai_kit_dump(f, ab):
	var states = {}
	for st in f.state_machine.get_children():
		if st.get("interrupt_into") == null:
			continue
		states[st.name] = {"type": st.get("type"), "air": st.get("air_type"), "super": st.get("super_level_"),
			"title": st.get("title"), "menu": st.get("show_in_menu"), "from": st.get("interrupt_from"),
			"into": st.get("interrupt_into"), "hit_into": st.get("hit_cancel_into"),
			"busy_into": st.get("busy_interrupt_into"), "busy_type": st.get("busy_interrupt_type"),
			"usable": st.is_usable() if st.has_method("is_usable") else null,
			"stance": st.allowed_in_stance() if st.has_method("allowed_in_stance") else null,
			"script": st.get_script().resource_path if st.get_script() else ""}
	var cancels = {}
	for c in f.action_cancels:
		cancels[c] = []
		for x in f.action_cancels[c]:
			cancels[c].append(x.state_name)
	var own = {}
	var base = {}
	var bc = load("res://characters/BaseChar.gd")
	if bc != null:
		for p in bc.get_script_property_list():
			base[p.name] = true
	for p in f.get_script().get_script_property_list():
		if not base.has(p.name):
			var v = f.get(p.name)
			own[p.name] = str(v).left(60) if typeof(v) != TYPE_OBJECT else ("obj " + (v.get_class() if v else "null"))
	var buttons = []
	for b in ab.buttons:
		buttons.append(b.action_name)
	var extra = {}
	if ab.has_method("get_extra"):
		var ex = ab.get_extra()
		for k in ex:
			extra[k] = str(ex[k]).left(60)
	return {"ev": "kit_dump", "states": states, "cancels": cancels, "own_vars": own, "buttons": buttons,
		"extra": extra, "state_vars": f.state_variables if f.get("state_variables") != null else []}

# Encadeamento A > B (opts.sweep_chain = [[A, B], ...], gerado pelo
# kit_report.py --chain-out a partir do mapa "Libera"): B so existe dentro de A,
# entao a varredura comum nunca testou B. Executa A no ghost; no 1o tick em que
# B aparece no menu (_ai_sweep_menu), enfileira B como o _ext_value da IA faz.
# Para no 1o acerto de B em cada altura. Evento: move "A>B", i = indice do par.
# force: A e estado sem botao (Hold, Knockdown, ThreadThrow...) -- entra por
# change_state no ghost, sem checar menu. Crash aqui pode ser falso (estado fora
# de contexto: Hold sem ninguem agarrado).
func _ai_sweep_chain(pairs, start, ab, ghost, copy_mode, extra, positions, ticks, force = false):
	var n_hit = 0
	var menu = {}
	for i in range(start, pairs.size()):
		var a_mv = pairs[i][0]
		var b_mv = pairs[i][1]
		var label = a_mv + ">" + b_mv
		_ai_batch_ev({"ev": "sweep", "i": i, "move": label, "pos": "data"})
		var data_a = _ai_sweep_data(p1.state_machine.get_node_or_null(a_mv))
		var data_b = _ai_sweep_data(p1.state_machine.get_node_or_null(b_mv))
		_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": label, "pos": "data", "skip": true, "hit": false})
		var hit_alt = {}
		for pos in positions:
			if hit_alt.has(pos.grp) or not pos.grp in ["chao", "ar"]:
				continue
			_ai_sweep_place(pos)
			if not menu.has(pos.grp):
				menu[pos.grp] = _ai_sweep_shown(ab)
			if not force and not a_mv in menu[pos.grp]:
				_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": label, "pos": pos.label, "skip": true, "hidden": true, "hit": false})
				continue
			_ai_batch_ev({"ev": "sweep", "i": i, "move": label, "pos": pos.label})
			var copy = _ai_sweep_copy(ghost, copy_mode)
			var e = ghost.p1
			var o = ghost.p2
			e.set("supers_available", 9)
			e.set("super_meter", 999)
			if force:
				if e.state_machine.get_node_or_null(a_mv) == null:
					_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": label, "pos": pos.label, "skip": true, "hit": false})
					continue
				e.change_state(a_mv)
			else:
				e.queued_action = a_mv
				e.queued_data = data_a
				e.queued_extra = extra
			o.queued_action = "Continue"
			o.queued_data = null
			var hp0 = o.hp
			var hp_b = -1      # HP do oponente quando B entrou
			var inj_t = -1
			var st_inj = ""
			var entered = false
			var hit_t = -1
			var sim_t = 0
			ReplayManager.resimulating = true
			var trace = []
			for t in range(-1 if force else 0, ticks * 2):
				# force: t = -1 le o menu logo apos change_state, antes do 1o tick
				if t >= 0:
					ghost.simulate_one_tick()
				sim_t = t + 1
				var free = e.state_interruptable or e.state_hit_cancellable or e.busy_interrupt
				if trace.size() < 6:
					trace.append([e.current_state().name, e.state_interruptable, e.state_hit_cancellable, e.busy_interrupt, b_mv in _ai_sweep_menu(e)])
				if inj_t < 0:
					if (t >= 1 or force) and free and not e.current_state().name in ["Wait", "Fall", "Landing"] and b_mv in _ai_sweep_menu(e):
						e.queued_action = b_mv
						e.queued_data = data_b
						e.queued_extra = extra
						inj_t = t
						hp_b = o.hp
						st_inj = e.current_state().name
					elif t >= 3 and free and e.current_state().name in ["Wait", "Fall", "Landing"]:
						break  # A acabou e B nunca apareceu
					continue
				# B pode ter sub-estado com outro nome (QuickSlash > ...): saiu de A = entrou
				if not entered and (e.current_state().name == b_mv or e.current_state().name != st_inj):
					entered = true
				if entered and hit_t < 0 and o.hp < hp_b:
					hit_t = t
				if hit_t >= 0 and t - hit_t >= 10:
					break
				if t - inj_t > 3 and not entered:
					break
				if hit_t < 0 and entered and t - inj_t >= 3 and (e.state_interruptable or e.dummy_interruptable):
					break
			ReplayManager.resimulating = false
			var hit = hit_t >= 0
			_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": label, "pos": pos.label, "copy": copy, "hit": hit,
				"chain": {"freed": inj_t >= 0, "entered": entered, "dmg_a": (hp0 - hp_b) if hp_b >= 0 else hp0 - o.hp,
					"dmg_b": (hp_b - o.hp) if hp_b >= 0 else 0, "inj_t": inj_t, "trace": trace if force else null},
				"ticks": sim_t, "hit_t": hit_t, "leak": _ai_leak()})
			if hit:
				n_hit += 1
				hit_alt[pos.grp] = true
	return n_hit

# Contexto de batalha (opts.sweep_ctx = [B, ...]): golpe que so existe numa
# situacao, lida do interrupt_from de B. "BusyHurt" = apanhando (P2 ataca de
# perto, Burst); "WhiffCancel" = depois de errar (P1 ataca de longe,
# WhiffInstantCancel). Tenta cada ataque de chao da categoria ate B aparecer
# no menu (_ai_sweep_menu) e injeta. Evento: move "ctx>B", "via" = ataque usado.
func _ai_sweep_ctx(moves, start, ghost, copy_mode, extra, ticks):
	var n_hit = 0
	for i in range(start, moves.size()):
		var b_mv = moves[i]
		var bst = p1.state_machine.get_node_or_null(b_mv)
		var frm = bst.get("interrupt_from") if bst else []
		var hurt = "BusyHurt" in frm
		var label = ("hurt>" if hurt else "whiff>") + b_mv
		var who = p2 if hurt else p1
		var vias = who.action_cancels.get("GroundedAttack", []) if who.action_cancels.has("GroundedAttack") else []
		var data_b = _ai_sweep_data(bst)
		var res = {"entered": false, "via": "", "tries": 0}
		var hp_b = -1
		var hit = false
		_ai_batch_ev({"ev": "sweep", "i": i, "move": label, "pos": "chao"})
		for cs in vias:
			var via = cs.state_name
			if res.tries >= 6 or res.entered or via in ["Grab", b_mv]:
				continue
			res.tries += 1
			p1.set_pos(-15 if hurt else -250, 0)
			p2.set_pos(0, 0)
			_ai_sweep_wait(p1)
			_ai_sweep_wait(p2)
			_ai_sweep_copy(ghost, copy_mode)
			var e = ghost.p1
			var o = ghost.p2
			e.set("bursts_available", 9)
			e.set("burst_meter", 9999)
			# Brace (CounterAttack*) e regra da partida, desligada por padrao
			e.set("brace_enabled", true)
			var atk = o if hurt else e
			atk.queued_action = via
			atk.queued_data = null
			atk.queued_extra = extra
			var idle = e if hurt else o
			idle.queued_action = "Continue"
			idle.queued_data = null
			var inj_t = -1
			ReplayManager.resimulating = true
			for t in range(ticks * 2):
				ghost.simulate_one_tick()
				# vez do P2 com o P1 no meio do golpe: o _process vanilla (game.gd
				# "elif p2.state_interruptable and !p2_turn") liga busy_interrupt --
				# simulate_one_tick nao. Sem isso o menu "ocupado" (BusyNormal >
				# WhiffInstantCancel) nunca aparece na sim.
				if inj_t < 0 and o.state_interruptable and not e.state_interruptable:
					e.busy_interrupt = not (e.current_state().get("interruptible_on_opponent_turn") or e.feinting)
					e.state_interruptable = true
				var free = e.state_interruptable or e.state_hit_cancellable or e.busy_interrupt
				if inj_t < 0:
					if free and b_mv in _ai_sweep_menu(e):
						e.queued_action = b_mv
						e.queued_data = data_b
						e.queued_extra = extra
						inj_t = t
						hp_b = o.hp
					elif t >= 3 and free and e.current_state().name in ["Wait", "Fall", "Landing"]:
						break
					continue
				if t > inj_t + 1 and not res.entered:
					res.entered = e.current_state().name != "Wait"
					res.via = via
					res.st = e.current_state().name
				if o.hp < hp_b:
					hit = true
				if t - inj_t > 30:
					break
			ReplayManager.resimulating = false
		_ai_batch_ev({"ev": "sweep_ok", "i": i, "move": label, "pos": "chao", "hit": hit,
			"chain": {"freed": hp_b >= 0, "entered": res.entered, "via": res.via, "tries": res.tries, "st": res.get("st", "")}})
		if hit:
			n_hit += 1
	return n_hit

# Menu que o jogador veria agora, sem UI: mesmo filtro do ActionButtons.update_buttons
# vanilla (sem turbo/finta/forcar ar-chao). Serve pro ghost, que nao tem painel.
func _ai_sweep_menu(f):
	var st = f.state_machine.state
	var into = st.busy_interrupt_into if f.busy_interrupt else (st.hit_cancel_into if f.state_hit_cancellable else st.interrupt_into)
	var out = []
	for c in into:
		if not f.action_cancels.has(c):
			continue
		for cs in f.action_cancels[c]:
			var n = cs.state_name
			if n in out or not cs.is_usable_with_grounded_check(false, false) or not cs.allowed_in_stance():
				continue
			if n == st.state_name:
				if f.state_hit_cancellable and not st.self_hit_cancellable:
					continue
				if not f.state_hit_cancellable and not st.self_interruptable:
					continue
			if f.state_hit_cancellable and n in st.hit_cancel_exceptions:
				continue
			if f.state_interruptable and n in st.interrupt_exceptions:
				continue
			var exc = false
			if f.state_hit_cancellable:
				for x in st.hit_cancel_exceptions:
					if x in cs.interrupt_from:
						exc = true
			if f.state_interruptable:
				for x in st.interrupt_exceptions:
					if x in cs.interrupt_from:
						exc = true
			if not exc:
				out.append(n)
	return out

func _ai_sweep_new(reach, base):
	var out = []
	for n in reach:
		if not n in base and n != "Continue":
			out.append(n)
	return out

# parado: Wait no chao, Fall no ar. Sem update_grounded o is_grounded fica o da
# largada (chao) depois do set_pos, e todo golpe AirType.Aerial some do menu
# (ate o build 120 as posicoes "ar" testavam o menu de chao).
# Barra cheia e movimento aereo cheio no lutador REAL: o filtro do menu le dele
# (sem isso todo super ficava escondido por supers_available < super_level_).
func _ai_sweep_wait(f, air = false):
	f.set("supers_available", 9)
	f.set("super_meter", 999)
	if f.get("air_movements_left") != null:
		f.set("air_movements_left", 9)
	f.chara.update_grounded()
	f.update_data()
	var want = "Fall" if air else "Wait"
	if f.state_machine.get_node_or_null(want) == null:
		want = "Wait"
	if f.current_state().name != want and f.state_machine.get_node_or_null(want) != null:
		f.change_state(want)

# Recurso/postura (opts.sweep_unlock = {golpe: {var: valor ou ["min"|"max", n]}}, de
# tools/analysis/unlock_map.py lendo o is_usable): poe no lutador o que libera o
# golpe. So muda var bool/int/float do mesmo tipo (boulder_projectile e objeto:
# por true ali crasharia). Postura: stance = 1a de allowed_stances. So teste.
func _ai_sweep_unlock(f, mv, unl):
	for k in unl:
		var cur = f.get(k)
		var v = unl[k]
		if typeof(v) == TYPE_ARRAY: # ["min" | "max", n ou nome de outra var]: so mexe no que nao cumpre
			var lim = f.get(v[1]) if typeof(v[1]) == TYPE_STRING else v[1]
			if not typeof(cur) in [TYPE_INT, TYPE_REAL] or not typeof(lim) in [TYPE_INT, TYPE_REAL]:
				continue
			v = max(cur, lim) if v[0] == "min" else min(cur, lim)
		if typeof(cur) == TYPE_BOOL and typeof(v) == TYPE_BOOL:
			f.set(k, v)
		elif typeof(cur) in [TYPE_INT, TYPE_REAL] and typeof(v) in [TYPE_INT, TYPE_REAL]:
			f.set(k, int(v) if typeof(cur) == TYPE_INT else float(v))
	var st = f.state_machine.get_node_or_null(mv)
	if st and st.has_method("allowed_in_stance") and not st.allowed_in_stance() and st.allowed_stances.size() > 0:
		f.set("stance", st.allowed_stances[0])

# valor trocado de uma opcao do painel: bool inverte, numero 0 <-> 1, direcao
# {x, y} (ou Null) vira diagonal frente-cima. ponytail: um valor por opcao, nao varre a faixa.
func _ai_sweep_flip(v):
	match typeof(v):
		TYPE_BOOL:
			return not v
		TYPE_INT, TYPE_REAL:
			return 1 if v == 0 else 0
		TYPE_VECTOR2:
			return Vector2(50, -50)
	return {"x": 50, "y": -50}

func _ai_sweep_copy(ghost, mode):
	_sweep_sig = _ai_real_sig()
	if mode == "fast":
		fast_copy_to(ghost)
		return "fast_forced"
	return ai_copy_to_ghost(ghost, mode != "full")

# mesmo filtro da IA (_candidate_buttons_for): botao visivel depois de atualizar o
# menu pra posicao atual. Esconde arremesso fora de agarrao, golpe de ar no chao...
# mesmo caminho do ActionButtons.update_buttons vanilla, devolvido como texto
func _ai_sweep_why(f, mv):
	var st = f.state_machine.state
	var into = st.busy_interrupt_into if f.busy_interrupt else (st.hit_cancel_into if f.state_hit_cancellable else st.interrupt_into)
	var cs = f.state_machine.get_node_or_null(mv)
	var cats = []
	for c in f.action_cancels:
		for x in f.action_cancels[c]:
			if x.state_name == mv:
				cats.append(c)
	return {"st": st.state_name, "busy": f.busy_interrupt, "into": into, "cats": cats,
		"from": cs.get("interrupt_from") if cs else null,
		"usable": cs.is_usable_with_grounded_check(false, false) if cs and cs.has_method("is_usable_with_grounded_check") else null,
		"stance": cs.allowed_in_stance() if cs and cs.has_method("allowed_in_stance") else null,
		"ground": f.is_grounded()}

func _ai_sweep_shown(ab):
	if ab.get("fighter") != null and is_instance_valid(ab.fighter):
		ab.update_buttons(false)
	var out = []
	for b in ab.buttons:
		if b.is_visible():
			out.append(b.action_name)
	return out

# data padrao do painel do golpe, montado como a IA monta
# (AIController.activate_action_ui_data: fighter + na arvore + fighter_update).
# Painel solto, sem fighter, deu data nula (Roll do Ninja: RollStartup._frame_2
# le a direcao -> crash) e crash no proprio get_data (StickyBomb).
func _ai_sweep_data(st, f = null):
	if st == null or st.get("data_ui_scene") == null:
		return null
	var node = st.data_ui_scene.instance()
	if node is ActionUIData:
		node.fighter = f if f != null else p1
		add_child(node)
		node.fighter_update()
	var d = node.get_data() if node.has_method("get_data") else null
	if node.get_parent():
		node.get_parent().remove_child(node)
	node.queue_free()
	return d

func _ai_probe_end(cfg, res):
	print("EnemyAI probe: ", JSON.print(res))
	_append_jsonl(cfg.get("results", "user://batch_results.jsonl"), res)
	get_tree().quit()

# Code for faster deep copy

func fast_copy_to(game:Game, pool = {}):
	if not game_started:
		return

	# vanilla copy_to sincroniza; sem isso o ghost reusado carregava o tick da
	# ultima simulacao (cresce sem parar entre avaliacoes).
	game.current_tick = current_tick
	ai_tr("copia: lutadores")
	var _t_all = OS.get_ticks_usec()
	var _t = _t_all

	p1.chara.copy_to(game.p1.chara)
	p2.chara.copy_to(game.p2.chara)
	game.p1.update_data()
	game.p2.update_data()
	_ai_prof("chara", _t)

	#p1.copy_to(game.p1)
	#p2.copy_to(game.p2)
	
	_t = OS.get_ticks_usec()
	fighter_fast_copy(p1, game.p1)
	fighter_fast_copy(p2, game.p2)
	_ai_ready_audio(game.p1)
	_ai_ready_audio(game.p2)
	_ai_prof("fighters", _t)
	_t = OS.get_ticks_usec()
	

	game.p1.hp = p1.hp
	game.p2.hp = p2.hp
	ai_tr("copia: limpeza")
	clean_objects()

	# ponytail: ghost game is reused between evals now. remove_child + queue_free
	# (not free): immediate free() hard-crashes the engine (refs still held this
	# frame), but a queued-free zombie left in the tree keeps its name and forces
	# Godot to auto-rename the next eval's clone ("3" -> "@3@73588"), breaking
	# the key-based hitbox lookups ("3_HB_0") and crashing. Detach now, free at
	# frame end.
	for object in game.objects.duplicate():
		if is_instance_valid(object):
			if object.get_parent():
				object.get_parent().remove_child(object)
			object.queue_free()
	for fx in game.effects:
		# particula de objeto reaproveitado (fora da arvore, com pai) vai junto com ele
		if is_instance_valid(fx) and (fx.is_inside_tree() or not fx.get_parent()):
			if fx.get_parent():
				fx.get_parent().remove_child(fx)
			fx.queue_free()
	game.objects.clear()
	game.active_objects.clear() # simulation iterates this one; _on_obj_exit_tree never cleans it
	game.effects.clear()
	game.objs_map.clear()
	game.objs_map["P1"] = game.p1
	game.objs_map["P2"] = game.p2
	# ponytail: mirror vanilla copy_to — sync the monotonic spawn counter and
	# preserve obj_name, else on_object_spawned renumbers clones on the reused
	# ghost ("3" becomes "4") and state hitbox lookups ("3_HB_0") crash.
	game.objs_spawned_count = objs_spawned_count
	_ai_copy_objects(game, pool)
	_ai_resync_fighters(game)
	game.camera.limit_left = camera.limit_left
	game.camera.limit_right = camera.limit_right
	_ai_prof("objs", _t)
	_ai_prof("total", _t_all)

# EM DESENVOLVIMENTO (desligado, ver ModOptions.gd). Revelacao da jogada da IA. A IA arma
# com ai_reveal_arm ao travar o painel; quando os 2 lados ja escolheram
# (vanilla is_waiting_on_player() == false) o turno segura REVEAL_MS com o
# personagem da IA brilhando na cor do tipo de golpe e um letreiro com tudo o
# que ela escolheu. Segura so o process_tick (laco principal): is_waiting_on_player
# continua honesto pros outros chamadores (Network, simulate_until_ready).
const REVEAL_MS = 800
const REVEAL_COLORS = [Color(0.3, 1.0, 0.45), Color(1.0, 0.25, 0.2), Color(1.0, 0.5, 0.1),
	Color(1.0, 0.85, 0.1), Color(0.3, 0.6, 1.0), Color(0.7, 0.7, 0.7)]
const REVEAL_TYPES = ["MOVIMENTO", "ATAQUE", "ESPECIAL", "SUPER", "DEFESA", ""]
var _ai_reveal = null
var _ai_reveal_until = 0
var _ai_reveal_ui = null

func ai_reveal_arm(fighter, action, data, extra):
	if is_ghost or not is_instance_valid(fighter):
		return
	_ai_reveal = {"f": fighter, "action": str(action), "data": data, "extra": extra}
	_ai_reveal_until = 0

func process_tick():
	if _ai_reveal != null and not is_ghost and not _ai_online() and not ReplayManager.playback and game_started \
			and super_freeze_ticks <= 0 and not .is_waiting_on_player():
		if _ai_reveal_until == 0:
			_ai_reveal_until = OS.get_ticks_msec() + REVEAL_MS
			_ai_reveal_show()
		if OS.get_ticks_msec() < _ai_reveal_until:
			_ai_reveal_pulse()
			game_paused = true
			camera.tick()
			return
		_ai_reveal_hide()
	.process_tick()

func _ai_reveal_hide():
	if is_instance_valid(_ai_reveal_ui):
		_ai_reveal_ui.queue_free()
	_ai_reveal_ui = null
	if _ai_reveal != null and is_instance_valid(_ai_reveal.get("aura")):
		_ai_reveal.aura.queue_free()
	_ai_reveal = null
	_ai_reveal_until = 0

func _ai_reveal_type(f, action):
	var st = f.state_machine.states_map.get(action) if f.get("state_machine") != null else null
	var t = int(st.get("type")) if st != null and st.get("type") != null else 5
	var title = str(st.get("title")) if st != null and st.get("title") else action
	return [clamp(t, 0, 5), title]

func _ai_reveal_pulse():
	if not is_instance_valid(_ai_reveal.f):
		return
	var k = 0.5 + 0.5 * sin(OS.get_ticks_msec() / 70.0)
	var aura = _ai_reveal.get("aura")
	if is_instance_valid(aura):
		aura.scale = Vector2.ONE * (1.0 + 0.3 * k)
		aura.color.a = 0.2 + 0.25 * k

func _ai_reveal_show():
	var f = _ai_reveal.f
	if not is_instance_valid(f):
		return
	var tt = _ai_reveal_type(f, _ai_reveal.action)
	_ai_reveal.type = tt[0]
	var c = REVEAL_COLORS[tt[0]]
	var parts = [str(tt[1]).to_upper()]
	var d = _ai_reveal_data_text(_ai_reveal.data)
	if d != "":
		parts.append(d)
	var e = _ai_reveal.extra if _ai_reveal.extra is Dictionary else {}
	if e.get("DI") is Dictionary and (e.DI.get("x", 0) != 0 or e.DI.get("y", 0) != 0):
		parts.append("DI " + _ai_arrow(e.DI.x, e.DI.y))
	if e.get("feint"):
		parts.append("FINTA")
	if e.get("reverse"):
		parts.append("REVERSO")
	# aura atras do personagem (tingir com modulate escondia ele dentro do disco)
	var aura = Polygon2D.new()
	var pts = PoolVector2Array()
	for i in 24:
		var a = i * TAU / 24.0
		pts.append(Vector2(cos(a) * 30, sin(a) * 34))
	aura.polygon = pts
	aura.color = Color(c.r, c.g, c.b, 0.4)
	aura.position = Vector2(0, -18)
	aura.show_behind_parent = true
	f.add_child(aura)
	f.move_child(aura, 0)  # 1o filho = desenhado antes do sprite (atras dele)
	_ai_reveal.aura = aura
	var layer = CanvasLayer.new()
	layer.layer = 90
	var lbl = Label.new()
	lbl.text = "IA  " + REVEAL_TYPES[tt[0]] + "\n" + PoolStringArray(parts).join("   ")
	lbl.align = Label.ALIGN_CENTER
	lbl.add_color_override("font_color", c.lightened(0.3))
	lbl.add_color_override("font_color_shadow", Color(0, 0, 0, 0.9))
	lbl.add_constant_override("shadow_offset_x", 2)
	lbl.add_constant_override("shadow_offset_y", 2)
	lbl.rect_scale = Vector2(2, 2)
	var vp = get_viewport().get_visible_rect().size if get_viewport() else Vector2(640, 360)
	lbl.rect_size = Vector2(vp.x / 2, 40)
	lbl.rect_position = Vector2(0, vp.y * 0.16)
	layer.add_child(lbl)
	add_child(layer)
	_ai_reveal_ui = layer

func _ai_arrow(x, y):
	x = float(x)
	y = float(y)
	if abs(x) < 0.01 and abs(y) < 0.01:
		return "o"
	# ASCII: a fonte pixel do jogo pode nao ter as setas unicode
	var arrows = [">", "v>", "v", "<v", "<", "<^", "^", "^>"]
	var i = int(round(atan2(y, x) / (PI / 4.0))) % 8
	return arrows[(i + 8) % 8]

func _ai_reveal_data_text(data):
	if data is Dictionary:
		if data.has("x") and data.has("y"):
			return _ai_arrow(data.x, data.y)
		var out = []
		for k in data:
			var t = _ai_reveal_data_text(data[k])
			if t != "":
				out.append(t)
		return PoolStringArray(out).join(" ")
	if data is bool:
		return ""
	if data is int or data is float:
		return str(data)
	if data is String and data != "":
		return data
	return ""

# Godot 3 chama _physics_process em cada nivel da heranca (call_multilevel):
# o vanilla ja roda sozinho, chamar ._physics_process aqui tickaria 2x.
func _physics_process(_delta):
	if not is_ghost and ai_tp.sub_us != 0 and ai_tp.n == 0:
		ai_tp.phys += 1

func simulate_one_tick():
	if _ai_online():
		.simulate_one_tick()
		return
	if is_ghost:
		ai_ghost_ticks += 1
	else:
		var now_us = OS.get_ticks_usec()
		if ai_tp.n == 0:
			ai_tp.first_us = now_us
		ai_tp.last_us = now_us
		ai_tp.n += 1
	if ai_trace != "":
		ai_tr(("ghost " if is_ghost else "REAL ") + str(current_tick) + " " + _ai_tr_state())
	_ai_fix_objs_map_nulls()
	if _fid_every > 0 and not is_ghost and not (_ai_fid_queue(p1).empty() and _ai_fid_queue(p2).empty()):
		_ai_fid_turn()
	if ghost_hidden:
		var real = Global.current_game
		Global.current_game = self # ver ai_copy_to_ghost
		.simulate_one_tick()
		Global.current_game = real
	else:
		.simulate_one_tick()
	if _fid_step != null:
		ReplayManager.resimulating = true
		_fid_step.simulate_one_tick()
		ReplayManager.resimulating = false
		_ai_batch_ev({"ev": "fid_audit", "t": current_tick, "diff": ai_copy_audit(_fid_step)})
	if _fid != null:
		_fid.real.append(_ai_fid_sig(self))
	ai_tr("fim do tick")
	if _observer:
		_observer.on_tick()

func on_clash():
	.on_clash()
	if _observer and not _ai_online():
		_observer.on_clash()

# marcador so -- a re-simulacao que vem depois liga ReplayManager.playback e o
# Observer ignora tudo ate ela alcancar o tick (decisao do usuario: undo so marca).
func undo(cut = true):
	if _observer and not _ai_online():
		_observer.on_undo()
	.undo(cut)

# v5 (§87): personagem (vanilla ou de mod) que guarda estado em variavel propria
# fora de state_variables leva ela no proprio copy_to(f) -- fighter_fast_copy nao
# chama copy_to, entao no ghost ela ficava no valor inicial. Diavolo: kingCrimsonID
# null no ghost, get_kc() nulo, todo comando do Stand virava nada na sim.
# Copia as variaveis de script declaradas abaixo de BaseChar.gd, so valores
# (referencia a no apontaria pro jogo real). Em objeto a base e BaseObj.gd: o anjo do Archangel
# e o canhao do Delta tem `hp` proprio, nome que o BaseChar tambem usa (§97). Em estado, e a
# classe de estado: variavel que nasce nula fica fora do property_list e o copy_to nao leva
# (WallSlam.dir, gravada no quadro 0: com a da sim passada a vitima ia pra parede oposta).
# Lista em cache por cena (a mesma .gd serve a cenas com extra_state_variables diferentes, 10
# casos em mods); estado nao tem cena, vai por script.
var _ai_char_var_cache = {}

func _ai_char_var_names(f):
	var st = f is ObjectState
	var key = f.get_script() if st else f.filename
	if _ai_char_var_cache.has(key):
		return _ai_char_var_cache[key]
	var path = "res://characters/BaseChar.gd" if f is Fighter else "res://obj/BaseObj.gd"
	if st:
		path = "res://characters/states/CharState.gd" if f is CharacterState else "res://ObjectState.gd"
	var base = {}
	for p in load(path).get_script_property_list():
		# export = parametro do personagem que o copy_to vanilla nao leva e mod muda no meio da luta
		# (damage_taken_modifier do Seigen, num_feints do Delta): sem copiar, valia o da sim passada
		if not (p.usage & PROPERTY_USAGE_EDITOR or p.name in ["sadness_enabled", "extremely_turbo_mode", "MAX_HEALTH", "queued_state"]):
			base[p.name] = true
	var done = f.property_list if st else f.state_variables # o que a copia normal ja leva
	var names = []
	for p in f.get_script().get_script_property_list():
		if not base.has(p.name) and not p.name in done:
			names.append(p.name)
	_ai_char_var_cache[key] = names
	return names

func _ai_copy_char_vars(src, dst):
	if not is_instance_valid(src) or not is_instance_valid(dst):
		return
	for n in _ai_char_var_names(src):
		var v = src.get(n)
		var t = typeof(v)
		var cur = dst.get(n)
		if t == TYPE_OBJECT or (t == TYPE_NIL and typeof(cur) == TYPE_OBJECT):
			# objeto do jogo (tem obj_name): aponta pro equivalente do ghost. Sem
			# equivalente, o ghost nao pode ficar com o objeto da sim anterior: a
			# copia ja liberou ele. No proprio do personagem (sem obj_name) fica.
			var m = _ai_ghost_obj(v, dst) if t == TYPE_OBJECT else null
			if m != null:
				dst.set(n, m)
			elif typeof(cur) == TYPE_OBJECT and (not is_instance_valid(cur) or cur.get("obj_name") != null):
				dst.set(n, null)
			continue
		if v is Array and _ai_has_object(v):
			# lista de objetos do jogo (Alonso dolls): troca cada um pelo do ghost,
			# o que nao existe la fica de fora. Lista com no que nao e objeto do
			# jogo (Robot chainsaw_arm_ghosts) fica como esta no ghost.
			var out = []
			var ok = true
			for x in v:
				if typeof(x) == TYPE_OBJECT:
					if not is_instance_valid(x) or x.get("obj_name") == null:
						ok = false
						break
					var m = _ai_ghost_obj(x, dst)
					if m != null:
						out.append(m)
				elif x is Array or x is Dictionary:
					ok = false
					break
				else:
					out.append(x)
			if ok:
				dst.set(n, out)
			continue
		if v is Array or v is Dictionary:
			if _ai_has_object(v):
				continue
			dst.set(n, v.duplicate(true))
		else:
			dst.set(n, v)

func _ai_ghost_obj(o, dst):
	var who = dst.host if dst is ObjectState else dst
	if not is_instance_valid(o) or o.get("obj_name") == null or who.get("objs_map") == null:
		return null
	var m = who.objs_map.get(o.obj_name)
	return m if is_instance_valid(m) else null

func _ai_has_object(c) -> bool:
	for x in (c.values() if c is Dictionary else c):
		if typeof(x) == TYPE_OBJECT or ((x is Array or x is Dictionary) and _ai_has_object(x)):
			return true
	return false

# §87: ObjectState.init cria sfx_player/enter_sfx_player com call_deferred
# ("setup_audio"); o ghost nasce e simula no mesmo frame, entao eles ainda sao
# null. Vanilla confere (if sfx_player); mod que chama sfx_player.play() direto
# (CalamityMod DashForward._enter) mata o processo. Prepara o audio na hora.
func _ai_ready_audio(o):
	if not is_instance_valid(o):
		return
	var sm = o.get("state_machine")
	if sm == null:
		return
	for st in sm.states_map.values():
		if is_instance_valid(st) and st.has_method("setup_audio") and ((st.get("sfx") != null and st.get("sfx_player") == null) or (st.get("enter_sfx") != null and st.get("enter_sfx_player") == null)):
			st.setup_audio()

func on_object_spawned(obj: BaseObj):
	.on_object_spawned(obj)
	if is_ghost and not _ai_online():
		_ai_ready_audio(obj)

# NIL no objs_map + _tick que anda o dict sem guarda de nulo (GrapplingHook) =
# NIL.update_data(), que mata o processo sem erro de script no release (Godot 3.5;
# ESTADO_ATUAL sec 2/11.8/12.1). Quem plantava era o fast_copy_to do Workshop, ate o
# build 133 (§95); isto fica pra mod que grave nulo. Chamado no simulate_one_tick, por
# onde passam a partida real, o ghost_tick e o AIController.
func _ai_fix_objs_map_nulls():
	var stand_in = null
	for key in objs_map.keys():
		if objs_map[key] == null:
			if stand_in == null:
				stand_in = _ai_any_fighter()
			if stand_in != null:
				objs_map[key] = stand_in

# So 2 assentos aqui (sem `players` dict do MultiHustle) -- qualquer fighter
# vivo serve de stand-in, o mesmo raciocinio do _coop_any_ghost_fighter:
# reparar um hit dentro de uma simulacao descartavel e barato, um NIL mata o
# jogo.
func _ai_any_fighter():
	if is_instance_valid(p1):
		return p1
	if is_instance_valid(p2):
		return p2
	return null
	


# Deep copy one fighter's values into a target Fighter object.
func fighter_fast_copy(copy_from:Fighter, copy_target:Fighter):
	
	# BASE OBJECT COPY, WITH CHANGES
	var _t = OS.get_ticks_usec()
	if not copy_from.initialized:
		copy_from.init()
	var current_state = copy_from.current_state()

	copy_target.state_machine.starting_state = current_state.name
	copy_target.spawn_data = current_state.copy_data()
	copy_target.set_pos(copy_from.get_pos().x, copy_from.get_pos().y)
	if copy_from.creator_name and copy_target.objs_map.has(copy_from.creator_name):
		copy_target.creator = copy_target.objs_map[copy_from.creator_name]
	_ai_prof("f_pre", _t)
	_t = OS.get_ticks_usec()
	copy_target.init()
	_ai_prof("init", _t)
	_t = OS.get_ticks_usec()
	copy_target.update_data()
	for variable in copy_from.state_variables:
		var v = copy_from.get(variable)
		if v is Array or v is Dictionary:
			copy_target.set(variable, v.duplicate(true))
		else :
			copy_target.set(variable, copy_from.get(variable))
	

	#Initial here takes 0.001s
	_ai_prof("f_vars", _t)
	_t = OS.get_ticks_usec()
	copy_target.change_state(current_state.state_name, current_state.copy_data())

	# ponytail (2026-10-30): vanilla copia as variaveis de TODOS os states
	# (ObjectState.copy_to -> native.copy_state); o loop abaixo foi comentado e
	# o golpe em andamento voltava pro default no ghost. Observador, 10 partidas:
	# oponente ocupado no meio de golpe (PistolWhip f9, ImpaleTeleport f11...),
	# sim previa 0 de dano tomado e o real foi 33-203 (6/156 turnos, 586 hp).
	# §97: sobrou: variavel de state ja saido (parried_last, fallback_state...) ficava da sim
	# anterior e _previous_state() le isso. Vai todo state que nao bate: entrar, andar e sair
	# mudam um dos 3 ticks. Quem e escrito parado esta em _AI_TOUCHED.
	var map = _ai_slim_map(copy_from, copy_target)
	for n in map:
		map[n].copy_to(copy_target.state_machine.states_map[n])

	_ai_prof("f_state", _t)
	_t = OS.get_ticks_usec()
	copy_target.current_state().current_tick = current_state.current_tick

	


	copy_target.stage_width = copy_from.stage_width





	copy_target.chara.update_grounded()


	copy_target.update_data()
	copy_target.sprite.rotation = copy_from.sprite.rotation
	copy_target.set_facing(copy_from.get_facing_int())
	var pos = copy_from.get_pos()
	for i in range(copy_from.hitboxes.size()):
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
	_ai_prof("f_hitbox", _t)
	_t = OS.get_ticks_usec()

	copy_from.chara.copy_to(copy_target.chara)
	copy_target.set_facing(copy_from.get_facing_int())



	_ai_prof("f_chara", _t)

	_t = OS.get_ticks_usec()
	for state in copy_target.state_machine.states_map:
		copy_from.state_machine.states_map[state].copy_hurtbox_states(copy_target.state_machine.states_map[state])
	_ai_prof("hurtbox_loop", _t)
	_t = OS.get_ticks_usec()
		


	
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
	_ai_prof("f_tail", _t)
