extends "res://game.gd"

# ponytail: deploy.ps1 acha a tag de versao com grep de texto no .gd (regex
# tipo palavra-chave + hifen, primeiro match do arquivo) -- por isso tem que
# ser um literal inline no print() la embaixo (_ready), nao so a const abaixo
# -- ja tentou usar so a const e so comentario acima e os dois quebraram o
# grep (pegou o texto errado). Atualize a string nos dois lugares junto.
const _BUILD_TAG = "114-reveal"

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

func _ready():
	print("EnemyAI: build 114-reveal")
	if Global.has_meta("ai_batch"):
		ai_obj_fast = Global.get_meta("ai_batch").get("opts", {}).get("obj_fast", false)
		ai_obj_reuse = Global.get_meta("ai_batch").get("opts", {}).get("obj_reuse", false)
	if not is_ghost:
		connect("game_won", self, "_ai_on_game_won")
		# modo lote: o rodador usa este evento pra saber que o boot deu certo
		if Global.has_meta("ai_batch") and Global.get_meta("ai_batch").has("events"):
			_append_jsonl(Global.get_meta("ai_batch").events, {"ev": "match_start",
				"build": _BUILD_TAG, "match_id": Global.get_meta("ai_batch").get("match_id")})
		# antes dos AIControllers: a ordem de connect em player_actionable e a
		# ordem de chamada, e o snapshot do turno tem que sair antes da decisao.
		_observer = preload("res://EnemyAI/Observer.gd").new()
		add_child(_observer)
	# Autoplay: a controller per seat, so nobody has to play. Only on the real
	# game -- AIController._ready frees itself on ghosts anyway, and ~300 ghosts
	# per session would build 600 of them.
	var _stream_visible = not is_ghost and _ai_pre_mode() == "stream"
	if _stream_visible:
		pass  # §63b: quem calcula e o processo filho; este Game fica parado ate o replay
	elif not is_ghost and (Global.has_meta("ai_batch") or _ai_option("autoplay", false)):
		for pid in [1, 2]:
			var c = preload("res://EnemyAI/AIController.tscn").instance()
			c.ai_id = pid
			add_child(c)
	else:
		add_child(preload("res://EnemyAI/AIController.tscn").instance())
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
	._ready()

# §77 semente fixa no lote (opts.seed): mesma semente = mesmos sorteios da luta.
# match_data e o mesmo Dictionary do Main -- o ghost da IA e o replay leem dele.
# Assinatura sem tipo, igual ao override que ja roda no EnemyLocalCoop.
func start_game(singleplayer, match_data):
	if not is_ghost and Global.has_meta("ai_batch"):
		var sd = Global.get_meta("ai_batch").get("opts", {}).get("seed")
		if sd != null:
			match_data["seed"] = int(sd)
	.start_game(singleplayer, match_data)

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
	if _stream_writer != null:
		_stream_writer.flush()
	if _ai_is_replay:
		var ps = find_parent("Main").get_node_or_null("EnemyAIPreStream") if find_parent("Main") else null
		if ps:
			ps.replay_ended()
		# §63: fim do replay -- confere com a luta calculada (determinismo).
		_ai_batch_ev({"ev": "replay_end", "t": current_tick, "winner": winner, "hp": [p1.hp, p2.hp]})
		if ps and Global.has_meta("ai_batch"):
			var cfg = Global.get_meta("ai_batch")
			_append_jsonl(cfg.get("results", _BATCH_RESULTS_FILE), {"match_id": cfg.get("match_id"),
				"build": _BUILD_TAG, "p1": cfg.p1, "p2": cfg.p2, "winner": winner, "hp": {"p1": p1.hp, "p2": p2.hp},
				"tick": current_tick, "seats": {}, "match_s": (OS.get_ticks_msec() - cfg.boot_ms) / 1000.0, "total_s": OS.get_ticks_msec() / 1000.0})
		if Global.has_meta("ai_batch"):
			call_deferred("_ai_auto_quit")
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
		_append_jsonl(cfg.get("results", _BATCH_RESULTS_FILE), {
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
	if is_ghost:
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
	._process(delta)
	if is_ghost:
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
	if is_ghost:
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
	if is_ghost:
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
# nem perder dado se a sessao crashar em seguida). Caminho absoluto no
# projeto (jogo roda sem sandbox de browser, path arbitrario funciona) --
# ajuste _STATS_FILE se mover o projeto de pasta.
const _STATS_FILE = "D:/dev/yomi hustle/enemyai_stats.jsonl"

const _BATCH_RESULTS_FILE = "D:/dev/yomi hustle/batch_results.jsonl"

func _append_stats_file(match_num):
	_append_jsonl(_STATS_FILE, {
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

# §52: copia parcial de objeto pro ghost. BaseObj.copy_to vanilla copia as
# variaveis de TODOS os states do objeto (~4 ms/objeto, build 60); aqui so o
# atual e os da pilha -- o mesmo corte que fighter_fast_copy ja faz no lutador.
# Desligado fora do modo lote ate o teste de fidelidade (opts.obj_fast/copy_check).
var ai_obj_fast = false
# §58 teste 3: reaproveita a instancia do objeto que ja esta no ghost (mesmo
# obj_name + mesmo .tscn) em vez de instance() + init() novo. copy_to vanilla
# roda igual por cima (init() sai cedo com initialized=true; state_variables e
# todos os states sao copiados). So lote, opts.obj_reuse / copy_check_mode=reuse.
var ai_obj_reuse = false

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

# O que o copy_to vanilla assume vazio num objeto novo.
func _ai_reset_reused(o):
	o.state_machine.states_stack.clear()
	o.state_machine.queued_states.clear()
	o.state_machine.queued_data.clear()
	for hb in o.hitboxes:
		if hb.active:
			hb.deactivate()
	# §58b: var de script fora de state_variables (granada: ticks_left, active,
	# hitbox_out...) o copy_to nunca copia -- num objeto novo vale o inicial,
	# no reaproveitado ficava o da simulacao anterior.
	if o.disabled:
		for n in [o.get("sprite"), o.state_machine, o.get("collision_box"), o.get("hurtbox")]:
			if n != null and n.has_method("show"):
				n.show()
	var d = _ai_reuse_defaults(o.filename)
	_ai_apply_defaults(o, d.obj)
	for st in o.state_machine.get_children():
		if d.states.has(st.name):
			_ai_apply_defaults(st, d.states[st.name])

func _ai_apply_defaults(node, vals):
	for k in vals:
		var v = vals[k]
		node.set(k, v.duplicate(true) if (v is Array or v is Dictionary) else v)

var _ai_reuse_def_cache = {}
const _AI_REUSE_BASES = ["obj/BaseObj.gd", "projectile/BaseProjectile.gd", "ObjectState.gd"]
const _AI_REUSE_BASE_EXTRA = ["disabled_linger", "got_parried", "stopped"]

# Valores iniciais de uma instancia nova (fora da arvore): inicializadores +
# exports da cena. So vars declaradas abaixo de BaseObj/BaseProjectile/
# ObjectState -- as da base sao preenchidas em _ready/init, que o reaproveitado
# nao repete.
# ponytail: var de script filho preenchida no _ready dele volta pro inicial;
# nenhum projetil vanilla visto faz isso (RobotGrenade._ready = pass).
func _ai_reuse_defaults(fn):
	if not _ai_reuse_def_cache.has(fn):
		var inst = load(fn).instance()
		var d = {"obj": _ai_leaf_vars(inst), "states": {}}
		var sm = inst.get_node_or_null("StateMachine")
		if sm != null:
			for st in sm.get_children():
				d.states[st.name] = _ai_leaf_vars(st)
		inst.free()
		_ai_reuse_def_cache[fn] = d
	return _ai_reuse_def_cache[fn]

func _ai_leaf_vars(node):
	var out = {}
	var sc = node.get_script()
	var base_names = {}
	var b = sc
	while b != null:
		var hit = false
		for p in _AI_REUSE_BASES:
			if b.resource_path.ends_with(p):
				hit = true
		if hit:
			for prop in b.get_script_property_list():
				base_names[prop.name] = true
			break
		b = b.get_base_script()
	if sc == null:
		return out
	for prop in sc.get_script_property_list():
		if base_names.has(prop.name) and not prop.name in _AI_REUSE_BASE_EXTRA:
			continue
		var v = node.get(prop.name)
		# onready fica null fora da arvore -- gravar null quebrava o hitbox (crash)
		if typeof(v) == TYPE_OBJECT or typeof(v) == TYPE_NIL:
			continue
		out[prop.name] = v.duplicate(true) if (v is Array or v is Dictionary) else v
	return out
var _ai_obj_fast_ok = {}

# So objeto cujo script (e bases ate BaseObj) NAO define copy_to proprio: os que
# definem (Gun do Cowboy, CausticSpike) copiam campos extras depois do .copy_to
# e ficam no caminho vanilla. Personagem de mod idem, automaticamente.
func _ai_can_fast_copy(object):
	var key = object.filename
	if not _ai_obj_fast_ok.has(key):
		var ok = true
		var sc = object.get_script()
		# get_script_method_list inclui os herdados (build 61 marcou tudo vanilla):
		# o script define copy_to proprio se tem mais "copy_to" que a base dele.
		while sc != null and not sc.resource_path.ends_with("obj/BaseObj.gd"):
			var base = sc.get_base_script()
			if _ai_count_copy_to(sc) > (_ai_count_copy_to(base) if base != null else 0):
				ok = false
			sc = base
		if sc == null:
			ok = false
		_ai_obj_fast_ok[key] = ok
		print("EnemyAI: copia de objeto ", key, " -> ", "parcial" if ok else "vanilla")
	return _ai_obj_fast_ok[key]

func _ai_count_copy_to(sc):
	var n = 0
	for m in sc.get_script_method_list():
		if m.name == "copy_to":
			n += 1
	return n

# Espelho de BaseObj.copy_to (vanilla decompilado) menos o loop de todos os states.
func _ai_object_fast_copy(src, o):
	if not src.initialized:
		src.init()
		src._fire_init_hook()
	var current_state = src.current_state()
	o.state_machine.starting_state = current_state.name
	o.spawn_data = current_state.copy_data()
	o.set_pos(src.get_pos().x, src.get_pos().y)
	if src.creator_name and o.objs_map.has(src.creator_name):
		o.creator = o.objs_map[src.creator_name]
	var _ti = OS.get_ticks_usec()
	o.init()
	o._fire_init_hook()
	_ai_prof("o_init", _ti)
	o.update_data()
	src._copy_state_variables_to(o)
	o.change_state(current_state.state_name, current_state.data)
	var done = {}
	for st in [current_state] + src.state_machine.states_stack:
		if not done.has(st.name) and o.state_machine.states_map.has(st.name):
			done[st.name] = true
			st.copy_to(o.state_machine.states_map[st.name])
	for st in src.state_machine.states_stack:
		o.state_machine.states_stack.append(o.state_machine.states_map[st.name])
	o.current_state().current_tick = current_state.current_tick
	o.stage_width = src.stage_width
	o.chara.update_grounded()
	o.update_data()
	o.sprite.rotation = src.sprite.rotation
	o.set_facing(src.get_facing_int())
	var pos = src.get_pos()
	for i in range(src.hitboxes.size()):
		o.hitboxes[i].hit_objects = src.hitboxes[i].hit_objects.duplicate()
		if src.hitboxes[i].active:
			o.hitboxes[i].activate()
			o.hitboxes[i].tick = src.hitboxes[i].tick
			o.hitboxes[i].enabled = src.hitboxes[i].enabled
			src.hitboxes[i].copy_to(o.hitboxes[i])
			o.hitboxes[i].update_position(pos.x, pos.y)
	src.hurtbox.copy_to(o.hurtbox)
	o.projectile_invulnerable = src.projectile_invulnerable
	o.invulnerable = src.invulnerable
	o.throw_invulnerable = src.throw_invulnerable
	o.aerial_attack_immune = src.aerial_attack_immune
	o.grounded_attack_immune = src.grounded_attack_immune
	src.chara.copy_to(o.chara)
	o.set_facing(src.get_facing_int())
	var live_object_data = src.get_data().object_data
	o.set_vel(live_object_data.vel_x, live_object_data.vel_y)
	o.update_data()
	for st in src.state_machine.queued_states:
		o.state_machine.queued_states.append(st)
	for datum in src.state_machine.queued_data:
		o.state_machine.queued_data.append(datum)
	for st in o.state_machine.states_map:
		src.state_machine.states_map[st].copy_hurtbox_states(o.state_machine.states_map[st])
	o.logic_rng = BetterRng.new()
	o.logic_rng_static = BetterRng.new()
	o.logic_rng.seed = src.logic_rng_seed
	o.logic_rng_static.seed = src.logic_rng_static_seed
	o.logic_rng.state = src.logic_rng.state
	o.logic_rng_static.state = src.logic_rng_static.state
	if src.hooks:
		src.hooks.copy_to(o)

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

func _ai_option(key, fallback):
	var m = find_parent("Main")
	if m and m.has_node("ModOptions"):
		var v = m.get_node("ModOptions").get_setting("_EnemyAIOptions", key)
		if v != null:
			return v
	return fallback
#

# Code for faster deep copy 

func fast_copy_to(game:Game):
	if not game_started:
		return

	# vanilla copy_to sincroniza; sem isso o ghost reusado carregava o tick da
	# ultima simulacao (cresce sem parar entre avaliacoes).
	game.current_tick = current_tick
	game.set("ai_trace", ai_trace)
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
	if game.get("ai_char_vars"):
		_ai_copy_char_vars(p1, game.p1)
		_ai_copy_char_vars(p2, game.p2)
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
	var pool = {}
	for object in game.objects.duplicate():
		if is_instance_valid(object):
			if ai_obj_reuse and not object.is_queued_for_deletion():
				_ai_detach_obj(object)
				pool[object.obj_name] = object
				continue
			if object.get_parent():
				object.get_parent().remove_child(object)
			object.queue_free()
	ai_copy_prof["n_fx"] = ai_copy_prof.get("n_fx", 0) + game.effects.size()
	for fx in game.effects:
		if is_instance_valid(fx):
			# particula filha de objeto reaproveitado vai junto com ele
			if not pool.empty() and fx.get_parent() and pool.values().has(fx.get_parent().get_parent()):
				continue
			if fx.get_parent():
				fx.get_parent().remove_child(fx)
			fx.queue_free()
	game.objects.clear()
	game.active_objects.clear() # simulation iterates this one; _on_obj_exit_tree never cleans it
	game.effects.clear()
	game.objs_map.clear()
	game.objs_map["P1"] = game.p1
	game.objs_map["P2"] = game.p2
	_ai_prof("o_clean", _t)
	# ponytail: mirror vanilla copy_to — sync the monotonic spawn counter and
	# preserve obj_name, else on_object_spawned renumbers clones on the reused
	# ghost ("3" becomes "4") and state hitbox lookups ("3_HB_0") crash.
	game.objs_spawned_count = objs_spawned_count
	for object in objects:
		if is_instance_valid(object):
			if not object.disabled:
				var _to = OS.get_ticks_usec()
				if ai_trace != "":
					ai_tr("copia: objeto " + _ai_tr_obj(object))
				var new_obj = pool.get(object.obj_name)
				if new_obj != null and new_obj.filename == object.filename:
					pool.erase(object.obj_name)
					_ai_reset_reused(new_obj)
					ai_copy_prof["n_reuse"] = ai_copy_prof.get("n_reuse", 0) + 1
				else:
					new_obj = load(object.filename).instance()
				new_obj.obj_name = object.obj_name
				game.on_object_spawned(new_obj)
				_ai_prof("o_new", _to)
				_to = OS.get_ticks_usec()
				if ai_obj_fast and _ai_can_fast_copy(object):
					_ai_object_fast_copy(object, new_obj)
				else:
					object.copy_to(new_obj)
				_ai_prof("o_copy", _to)
				ai_copy_prof["n_obj"] = ai_copy_prof.get("n_obj", 0) + 1
			else :
				game.objs_map[str(game.objs_map.size() + 1)] = null
	for leftover in pool.values():
		leftover.queue_free()
	game.camera.limit_left = camera.limit_left
	game.camera.limit_right = camera.limit_right
	_ai_prof("objs", _t)
	_ai_prof("total", _t_all)

# ponytail: EnemyLocalCoop ja pagou por este crash (ESTADO_ATUAL sec 2/11.8/12.1)
# -- fast_copy_to acima (linha ~228, herdada do workshop tal e qual) planta um
# NIL no objs_map pra cada objeto descartado no clone. Se algum _tick andar
# esse dict sem guarda de nulo (GrapplingHook e o caso ja provado, mas
# qualquer state pode fazer o mesmo), um NIL().update_data() mata o processo
# sem erro de script (Godot 3.5.1 release, guarda de nulo so existe em
# DEBUG_ENABLED). EnemyAI nunca teve essa mitigacao -- crash de 2026-07-23
# (sem dump, mas mesma classe: morre no meio do tick, sem marcador de saida
# limpa) e o motivo de portar agora. Chokepoint unico pros 3 caminhos
# (partida real, ghost_tick, AIController chamando direto): simulate_one_tick,
# porque o ghost recebe este mesmo script via
# set_script(Global.current_game.get_script()) (AIController.gd:1442).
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
	if _ai_reveal != null and not is_ghost and not ReplayManager.playback and game_started \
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
	.simulate_one_tick()
	ai_tr("fim do tick")
	if _observer:
		_observer.on_tick()

func on_clash():
	.on_clash()
	if _observer:
		_observer.on_clash()

# marcador so -- a re-simulacao que vem depois liga ReplayManager.playback e o
# Observer ignora tudo ate ela alcancar o tick (decisao do usuario: undo so marca).
func undo(cut = true):
	if _observer:
		_observer.on_undo()
	.undo(cut)

# v5 (§87): personagem (vanilla ou de mod) que guarda estado em variavel propria
# fora de state_variables leva ela no proprio copy_to(f) -- fighter_fast_copy nao
# chama copy_to, entao no ghost ela ficava no valor inicial. Diavolo: kingCrimsonID
# null no ghost, get_kc() nulo, todo comando do Stand virava nada na sim.
# Copia as variaveis de script declaradas abaixo de BaseChar.gd, so valores
# (referencia a no apontaria pro jogo real). Lista em cache por script.
var _ai_char_var_cache = {}
var ai_char_vars = false

func _ai_char_var_names(f):
	var sc = f.get_script()
	if _ai_char_var_cache.has(sc):
		return _ai_char_var_cache[sc]
	var base = {}
	var bc = load("res://characters/BaseChar.gd")
	if bc != null:
		for p in bc.get_script_property_list():
			base[p.name] = true
	var names = []
	for p in sc.get_script_property_list():
		if not base.has(p.name) and not p.name in f.state_variables:
			names.append(p.name)
	_ai_char_var_cache[sc] = names
	return names

func _ai_copy_char_vars(src, dst):
	if not is_instance_valid(src) or not is_instance_valid(dst):
		return
	for n in _ai_char_var_names(src):
		var v = src.get(n)
		var t = typeof(v)
		if t == TYPE_OBJECT or t == TYPE_NIL and dst.get(n) is Object:
			continue
		if v is Array or v is Dictionary:
			# lista com no/objeto do jogo real (Robot chainsaw_arm_ghosts): a
			# copia apontaria o ghost pros nos reais e a sim mexeria na partida
			if _ai_has_object(v):
				continue
			dst.set(n, v.duplicate(true))
		else:
			dst.set(n, v)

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
	if is_ghost:
		_ai_ready_audio(obj)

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
	copy_target.change_state(current_state.state_name, current_state.data)

	# ponytail (2026-10-30): vanilla copia as variaveis de TODOS os states
	# (ObjectState.copy_to -> native.copy_state); o loop abaixo foi comentado e
	# o golpe em andamento voltava pro default no ghost. Observador, 10 partidas:
	# oponente ocupado no meio de golpe (PistolWhip f9, ImpaleTeleport f11...),
	# sim previa 0 de dano tomado e o real foi 33-203 (6/156 turnos, 586 hp).
	# So o state atual: barato. Todos de novo se o erro sobrar em state anterior.
	current_state.copy_to(copy_target.current_state())

	
	# I'm pretty sure this loop is never actually used, but it sure does take a while....
	
	#for state in copy_target.state_machine.states_map:
	#	copy_from.state_machine.states_map[state].copy_to(copy_target.state_machine.states_map[state]) 
	

	# ponytail: fighter_fast_copy is now called repeatedly on a reused ghost
	# fighter (not a fresh one), so these must clear before repopulating or
	# they grow unbounded every call and eventually crash the ghost sim.
	_ai_prof("f_state", _t)
	_t = OS.get_ticks_usec()
	copy_target.state_machine.states_stack.clear()
	for state in copy_from.state_machine.states_stack:
		copy_target.state_machine.states_stack.append(copy_target.state_machine.states_map[state.name])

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



	copy_target.state_machine.queued_states.clear()
	copy_target.state_machine.queued_data.clear()
	for state in copy_from.state_machine.queued_states:
		copy_target.state_machine.queued_states.append(state)
	for datum in copy_from.state_machine.queued_data:
		copy_target.state_machine.queued_data.append(datum)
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



func fast_start_game(singleplayer:bool, match_data:Dictionary):
	self.match_data = match_data
	
	if match_data.has("spectating"):
		spectating = match_data.spectating
		if is_ghost:
			spectating = false
			
	# Problem: The game is freed each time and these with it, even if they're stored in the controller
	# The time is spent in .instance()
	if Global.name_paths.has(match_data.selected_characters[1]["name"]):
		p1 = load(Global.name_paths[match_data.selected_characters[1]["name"]]).instance()
	else :
		return false
	if Global.name_paths.has(match_data.selected_characters[2]["name"]):
		p2 = load(Global.name_paths[match_data.selected_characters[2]["name"]]).instance()
	else :
		return false
	
	
	
	p1.connect("parried", self, "on_parry")
	p2.connect("parried", self, "on_parry")
	p1.connect("clashed", self, "on_clash")
	p2.connect("clashed", self, "on_clash")


	p1.connect("predicted", self, "on_prediction", [p1])
	p2.connect("predicted", self, "on_prediction", [p2])
	stage_width = Utils.int_clamp(match_data.stage_width, 100, 50000)
	if match_data.has("game_length"):
		time = match_data["game_length"]
	if match_data.has("frame_by_frame"):
		frame_by_frame = match_data.frame_by_frame
	if match_data.has("char_distance"):
		char_distance = match_data["char_distance"]
	if match_data.has("clashing_enabled"):
		clashing_enabled = match_data["clashing_enabled"]
	if match_data.has("asymmetrical_clashing"):
		asymmetrical_clashing = match_data["asymmetrical_clashing"]
	if match_data.has("global_gravity_modifier"):
		global_gravity_modifier = match_data["global_gravity_modifier"]
	if match_data.has("has_ceiling"):
		has_ceiling = match_data["has_ceiling"]
	if match_data.has("ceiling_height"):
		ceiling_height = match_data["ceiling_height"]
	if match_data.has("prediction_enabled"):
		prediction_enabled = match_data["prediction_enabled"]
	p1.has_ceiling = has_ceiling
	p2.has_ceiling = has_ceiling
	p1.ceiling_height = ceiling_height
	p2.ceiling_height = ceiling_height




	p1.name = "P1"
	p2.name = "P2"
	p1.logic_rng = BetterRng.new()
	p2.logic_rng = BetterRng.new()
	p1.logic_rng_static = BetterRng.new()
	p2.logic_rng_static = BetterRng.new()
	p1.logic_rng.seed = hash(match_data.seed)
	p1.logic_rng_seed = hash(match_data.seed)
	p2.logic_rng.seed = hash(match_data.seed + 1)
	p2.logic_rng_seed = hash(match_data.seed + 1)
	p1.logic_rng_static.seed = hash(match_data.seed)
	p1.logic_rng_static_seed = hash(match_data.seed)
	p2.logic_rng_static.seed = hash(match_data.seed + 1)
	p2.logic_rng_static_seed = hash(match_data.seed + 1)

	p2.id = 2
	p1.is_ghost = is_ghost
	p2.is_ghost = is_ghost
	p1.set_gravity_modifier(global_gravity_modifier)
	p2.set_gravity_modifier(global_gravity_modifier)
	if not is_ghost:
		Global.current_game = self
	for value in match_data:
		for player in [p1, p2]:
			if player.get(value) != null:
				player.set(value, match_data[value])

	$Players.add_child(p1)
	$Players.add_child(p2)
	p1.set_color(Color("aca2ff"))
	p2.set_color(Color("ff7a81"))
	
	# Inefficiency comes from Node2D.init()
	p1.init()
	p2.init()
	
	

	if match_data.has("selected_styles"):
		var style1 = match_data.selected_styles[1]
		var style2 = match_data.selected_styles[2]

		if is_ghost or Custom.can_use_style(1, style1):
			p1.apply_style(style1)
		

		if is_ghost or Custom.can_use_style(2, style1):
			p2.apply_style(style2)

	if match_data.has("gravity_enabled"):
		gravity_enabled = match_data.gravity_enabled
		p1.gravity_enabled = match_data.gravity_enabled
		p2.gravity_enabled = match_data.gravity_enabled
	

	
	p1.connect("undo", self, "set", ["undoing", true])
	p2.connect("undo", self, "set", ["undoing", true])
	p1.connect("super_started", self, "_on_super_started", [p1])
	p2.connect("super_started", self, "_on_super_started", [p2])
	p1.connect("global_hitlag", self, "on_global_hitlag")
	p2.connect("global_hitlag", self, "on_global_hitlag")
	connect_signals(p1)
	connect_signals(p2)
	objs_map = {
		"P1":p1, 
		"P2":p2, 
	}
	p1.objs_map = objs_map
	p2.objs_map = objs_map
	snapping_camera = true
	self.singleplayer = singleplayer
	if singleplayer:
		if match_data["p2_dummy"]:
			p2.dummy = true
		pass
	elif not is_ghost:
		Network.game = self
	if not singleplayer:
		started_multiplayer = true
		if Network.multiplayer_active:
			p1_username = Network.pid_to_username(1)
			p2_username = Network.pid_to_username(2)

			my_id = Network.player_id
	current_tick = - 1
	if not is_ghost:
		if ReplayManager.playback:
			get_max_replay_tick()
		elif not match_data.has("replay"):
			ReplayManager.init()
		else :
			get_max_replay_tick()
			if ReplayManager.frames[1].size() > 0 or ReplayManager.frames[2].size() > 0:
				ReplayManager.playback = true

	var height = 0
	if match_data.has("char_height"):
		height = - match_data.char_height

	p1.set_pos( - char_distance, height)
	p2.set_pos(char_distance, height)

	
	p1.stage_width = stage_width
	p2.stage_width = stage_width
	if stage_width >= 320:
		camera.limit_left = - stage_width - CAMERA_PADDING
		camera.limit_right = stage_width + CAMERA_PADDING
	


	p1.opponent = p2
	p2.opponent = p1
	p2.set_facing( - 1)
	p1.update_data()
	p2.update_data()
	p1_data = p1.data
	p2_data = p2.data
	apply_hitboxes([p1, p2])
	if not ReplayManager.resimulating:
		show_state()
	if ReplayManager.playback and not ReplayManager.resimulating and not is_ghost:
		yield (get_tree().create_timer(0.5 if not ReplayManager.replaying_ingame else 0.25), "timeout")
	game_started = true
	if not is_ghost:
		if SteamLobby.is_fighting():
			SteamLobby.on_match_started()

	if match_data.has("starting_meter"):
		var meter_amount = p1.fixed.round(p1.fixed.mul(str(Fighter.MAX_SUPER_METER), match_data.starting_meter))
		p1.gain_super_meter(meter_amount)
		p2.gain_super_meter(meter_amount)
