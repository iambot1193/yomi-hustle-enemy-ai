extends Node

# Modo lote (docs/ESTADO_ATUAL.md §47): YOMI_BATCH aponta pra um JSON
# {"p1": "Ninja", "p2": "Cowboy", "results": "D:/.../batch_results.jsonl"}.
# Sem a variavel (jogo aberto pela Steam) nada aqui roda.
# ponytail: UMA partida por processo -- quem encadeia e o rodador externo que
# reabre o exe. Revanche dentro do mesmo processo ja deu loop fantasma (§17/§21).
const BATCH_ENV = "YOMI_BATCH"

func _init(modLoader = ModLoader):
	modLoader.installScriptExtension("res://EnemyAI/ModOptions.gd")
	modLoader.installScriptExtension("res://EnemyAI/game.gd")
	modLoader.installScriptExtension("res://EnemyAI/Duo.gd")

func _ready():
	var path = OS.get_environment(BATCH_ENV)
	# §63b processo filho do modo stream: mesmo boot do lote, cfg por argumento
	# (OS.execute nao passa variavel de ambiente).
	for a in OS.get_cmdline_args():
		if a.begins_with("--enemyai-child="):
			path = a.substr(16)
	_duo_menu()
	if path != "":
		_batch_boot(path)

func _duo_menu():
	var main = null
	while main == null or not Global.mods_loaded:
		yield(get_tree(), "idle_frame")
		main = get_tree().root.get_node_or_null("Main")
	var css = main.get_node_or_null("%CharacterSelect")
	if css == null:
		return
	var menu = preload("res://EnemyAI/DuoMenu.gd").new()
	menu.name = "EnemyAIDuoMenu"
	menu.css = css
	css.add_child(menu)

# Mesmo caminho do humano, sem clicar: botao Singleplayer
# (Main._on_game_started), um botao por assento (CharacterSelect.buffer_select)
# e GO (CharacterSelect.go -> match_ready -> Main._on_match_ready).
# Tudo lido do main.gd/CharacterSelect.gd decompilados.
func _batch_boot(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		print("EnemyAI batch: nao abriu ", path)
		return
	var cfg = parse_json(f.get_as_text())
	f.close()
	if typeof(cfg) != TYPE_DICTIONARY or not cfg.has("p1") or not cfg.has("p2"):
		print("EnemyAI batch: json invalido em ", path)
		return
	var main = null
	while main == null or not Global.mods_loaded:
		yield(get_tree(), "idle_frame")
		main = get_tree().root.get_node_or_null("Main")
	# Main._ready ainda termina o laco de "carregando personagens" depois de
	# mods_loaded virar true -- folga de alguns frames antes de mexer na UI.
	for _i in range(10):
		yield(get_tree(), "idle_frame")
	# Hipotese do §49.3: janela coberta + vsync bloqueia a troca de quadro e o
	# laco para. Desliga so neste processo -- sem Global.set_vsync, que gravaria
	# no playerdata.json e mudaria o jogo normal tambem. Teto de fps mantem a GPU
	# baixa sem o vsync.
	OS.vsync_enabled = false
	Engine.target_fps = 60
	# opts.fast = pular animacao: relogio solto e tela sem desenhar (a luta anda igual, por tick).
	# ponytail: o teto vira a CPU; com 4 jogos juntos usa 4 nucleos inteiros.
	if cfg.get("opts", {}).get("fast"):
		Engine.iterations_per_second = 1200
		Engine.target_fps = 0
		VisualServer.render_loop_enabled = false
		OS.set_window_title("EnemyAI: teste automatico (tela desligada, nao travou)")
		OS.window_minimized = true
	# Aviso vanilla de assinatura do Workshop (ui/ModWarningWindow) cobre a luta
	# e ninguem clica no lote: fica escondido so neste processo.
	var warn = main.find_node("ModWarningWindow", true, false)
	if warn != null:
		warn.hide()
		warn.connect("visibility_changed", warn, "hide")
	cfg["boot_ms"] = OS.get_ticks_msec()
	Global.set_meta("ai_batch", cfg)
	if cfg.get("opts", {}).has("net"): # 2 jogos no mesmo PC, partida online de verdade
		get_tree().root.add_child(load("res://EnemyAI/NetTest.gd").new())
		return
	main._on_game_started(true)
	yield(get_tree(), "idle_frame")
	var css = main.get_node("%CharacterSelect")
	if cfg.has("match_data_path"):
		_child_boot(main, css, cfg)
		return
	# opts.replay = caminho de um .replay: so toca a luta gravada, sem IA, e fecha no fim
	# (video: tools/media/record.py). O meta e o do modo Full (§63): Game de replay.
	if cfg.get("opts", {}).has("replay"):
		# opts.follow: a IA assume no ultimo turno gravado (revive a luta de um crash de simulacao, com trace_from)
		if not cfg.opts.get("follow"):
			Global.set_meta("ai_pre_replay", true)
		css.hide() # senao a escolha de personagem cobre a luta
		main.ui_layer.emit_signal("loaded_replay", ReplayManager.load_replay(cfg.opts.replay)) # como a lista de replays
		return
	for char_name in [cfg.p1, cfg.p2]:
		var button = null
		# §58 teste 6: botao de personagem de mod nasce depois (CharacterSelect.
		# _process -> call_deferred("createButtons")); espera ate ~5 s.
		for _w in range(300):
			for b in css.buttons:
				if is_instance_valid(b) and (b.text == char_name or css.getCharName(b.name) == char_name):
					button = b
			if button != null:
				break
			yield(get_tree(), "idle_frame")
		if button == null:
			var names = []
			for b in css.buttons:
				names.append(b.text)
			print("EnemyAI batch: personagem nao achado: ", char_name, " | disponiveis: ", names)
			# o rodador descarta o stdout; a lista vai pro events pra achar o nome certo
			if cfg.has("events"):
				var ef = File.new()
				if ef.open(cfg.events, File.WRITE) == OK:
					ef.store_line(to_json({"ev": "char_missing", "want": char_name, "texts": names,
						"names": _button_names(css)}))
					ef.close()
			get_tree().quit(2)
			return
		# §58 teste 6: personagem de mod passa pelo mesmo carregador do clique
		# (CharacterSelect._on_button_pressed -> start_char_load, versao do jogo de
		# 2026-12-08); ele mesmo chama buffer_select quando carrega sem arquivo faltando.
		if css.isCustomChar(button.name):
			print("EnemyAI batch: carregando personagem de mod ", char_name)
			css.start_char_load(css.name_to_index[button.name], false, button)
			while not css.loads_settled():
				yield(get_tree(), "idle_frame")
			if not Global.name_paths.has(button.name):
				print("EnemyAI batch: personagem de mod falhou: ", char_name, " ", css.errorMessage.get(button.name, ""))
				get_tree().quit(3)
				return
		else:
			css.buffer_select(button)
	# Variante "sem previa" (§49.6): a cada turno Main._on_player_actionable chama
	# start_ghost(), que com o botao Ghost ligado instancia um Game.tscn inteiro
	# (start_game + copy_to) so pra prévia visual -- a IA usa o ghost proprio.
	# Desligar o botao e estado de UI desta sessao, nao vai pro playerdata.json.
	var opts = cfg.get("opts", {})
	if opts.get("no_preview_ghost", false):
		var ghost_button = main.get_node_or_null("%GhostButton")
		if ghost_button != null:
			ghost_button.pressed = false
	print("EnemyAI batch: iniciando ", cfg.p1, " x ", cfg.p2, " variante ", cfg.get("variant", "base"), " opts ", opts)
	# opts.duo_menu: 2v2 ligado pelo botao do menu, com o menu parado na tela por N ms (gravacao)
	var menu = css.get_node_or_null("EnemyAIDuoMenu")
	if menu and cfg.get("opts", {}).has("duo_menu"):
		menu._toggle()
		var want = cfg.opts.get("duo_pick", []) # escolhe na lista, como o jogador
		for i in range(want.size()):
			if want[i] == "None":
				menu._on_remove(i + 1)
				continue
			if not menu._used[i + 1]:
				menu._on_add()
			var list = menu._lists[i]
			menu._fill(list)
			for j in range(list.get_item_count()):
				if list.get_item_text(j) == want[i]:
					list.select(j)
		yield(get_tree().create_timer(cfg.opts.duo_menu / 1000.0), "timeout")
		menu._win.show()
		var friend = -1
		for t in cfg.opts.get("duo_teams", []): # [linha, vermelho?, pessoa?]
			menu._red[int(t[0])] = t[1]
			if t[2]:
				friend = int(t[0])
		menu._refresh()
		if friend >= 0: # clique de verdade no botao, como a pessoa
			yield(get_tree().create_timer(0.5), "timeout")
			var b = menu._rows[friend][2]
			for down in [true, false]:
				var ev = InputEventMouseButton.new()
				ev.button_index = BUTTON_LEFT
				ev.pressed = down
				ev.position = b.get_global_rect().get_center() * OS.window_size / menu.get_viewport_rect().size
				ev.global_position = ev.position
				Input.parse_input_event(ev)
				yield(get_tree().create_timer(0.1), "timeout")
			print("EnemyAI lote: clique em P", friend + 2, " -> ", b.text)
		if cfg.opts.has("duo_level"):
			menu._diff.select(int(cfg.opts.duo_level))
		menu._big.pressed = bool(cfg.opts.get("duo_big", false))
		if cfg.opts.has("duo_tip"): # aperta OK, com "Don't show again" marcado (true) ou nao, e espera de novo
			var col = menu._tip.get_child(0)
			col.get_child(1).pressed = cfg.opts.duo_tip
			yield(get_tree().create_timer(3.0), "timeout")
			col.get_child(2).emit_signal("pressed")
		yield(get_tree().create_timer(cfg.opts.duo_menu / 1000.0), "timeout")
		menu.go()
		return
	if menu and opts.get("duo") is Array:
		yield(menu.load_chars(opts.duo), "completed")
	css.go()

# §63b: o jogo visivel ja montou o match_data (mesma semente/palco); o filho so
# carrega os personagens de mod do jeito do vanilla (main._load_replay_chars_and_wait)
# e entra direto em _on_match_ready -- a luta calculada e a do replay sao a mesma.
func _child_boot(main, css, cfg):
	var f = File.new()
	if f.open(cfg.match_data_path, File.READ) != OK:
		print("EnemyAI filho: sem match_data ", cfg.match_data_path)
		get_tree().quit(4)
		return
	var md = f.get_var()
	f.close()
	for pid in [1, 2]:
		var char_name = md.selected_characters[pid]["name"]
		if not css.isCustomChar(char_name):
			continue
		var idx = css.name_to_index.get(char_name)
		if idx == null:
			idx = css.name_to_index.get(css.retro_charName(char_name))
		if idx != null:
			css.start_char_load(idx, false)
			while not css.loads_settled():
				yield(get_tree(), "idle_frame")
		yield(get_tree(), "idle_frame")
	print("EnemyAI filho: calculando ", md.selected_characters[1].name, " x ", md.selected_characters[2].name)
	main._on_match_ready(md)

func _button_names(css):
	var out = []
	for b in css.buttons:
		if is_instance_valid(b):
			out.append(b.name)
	return out
