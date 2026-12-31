extends Control

# 2v2: o HUD do jogo mostra 2 lutadores. As abas do canto mostram cada par (1 e 2, 3 e 4, 5 e 6).
# So existe na tela de quem clica: nao entra na partida, no replay nem na rede.

var game = null
var hud = null
var page = 0
var pages = []
var _tabs = []
var _flip_ms = 0 # lote: opts.hud_flip troca sozinho (gravacao)

func _ready():
	process_priority = 100 # depois do Game._process, que calcula o zoom so com p1 e p2
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	pages = _pairs()
	_people = game.match_data.get("duo_humans", [1]) if game.match_data is Dictionary else [1]
	var small = Theme.new()
	small.set_font("font", "TooltipLabel", hud.get_node("%P1DmgLabel").get_font("font"))
	for i in range(pages.size()): # uma aba por par, abaixo do botao de zoom do jogo (602, 9 a 631, 28)
		var tab = Button.new()
		tab.focus_mode = Control.FOCUS_NONE
		tab.flat = true
		tab.theme = small # a letra da dica do jogo e enorme
		tab.hint_tooltip = "Show %d and %d" % [game.duo_number(pages[i][0]), game.duo_number(pages[i][1])]
		tab.connect("pressed", self, "_go_page", [i])
		tab.connect("draw", self, "_draw_tab", [i])
		tab.rect_position = Vector2(604, 30 + 18 * i)
		tab.rect_size = Vector2(34, 17)
		add_child(tab)
		_tabs.append(tab)
	# online cada um abre na propria dupla: o lutador 3 precisa ver a vida dele sem clicar
	if Network.multiplayer_active and Network.player_id == 2:
		page = 1
	_wait = RichTextLabel.new()
	_wait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wait.scroll_active = false
	_wait.add_font_override("normal_font", hud.get_node("%P1DmgLabel").get_font("font"))
	_wait.rect_position = Vector2(120, 84)
	_wait.rect_size = Vector2(400, 16)
	_wait.hide()
	add_child(_wait)
	for i in range(2):
		var tag = Label.new()
		tag.add_font_override("font", hud.get_node("%P1DmgLabel").get_font("font"))
		tag.hide()
		add_child(tag)
		_bot_tags.append(tag)
		var moves = preload("res://EnemyAI/DuoMoves.gd").new()
		moves.font = tag.get_font("font")
		moves.left = i == 0
		moves.rect_position = Vector2(317 if i == 0 else 322, 274)
		moves.hide()
		add_child(moves)
		_bot_moves.append(moves)
	_lift_advantage(16)
	game.connect("game_won", self, "_team_won", [], CONNECT_DEFERRED) # depois do texto "P1 WIN" do jogo
	call_deferred("_show_pair")
	if Network.multiplayer_active:
		call_deferred("_online_start")
	elif game.duo_panels != [1, 2]:
		call_deferred("_local_start")

var _wait = null
var _wait_shown = []
var _wait_ms = 0 # desde quando falta alguem: bot rapido nao pisca o texto
var _clocks = [] # [copia, original do lado 1, original do lado 2]

func _team_won(winner):
	if not is_instance_valid(hud):
		return
	if game.duo_net != null:
		hud.get_node("HudAnimationPlayer").play("game_won")
	hud.get_node("%WinLabel").text = "DRAW" if winner == 0 else "BLUE WINS" if winner == 1 else "RED WINS"

# Os relogios do jogo sao das 2 pessoas, que aqui sao do mesmo time: um relogio so, do lado azul, da
# pessoa mostrada na pagina. O do lado vermelho sairia embaixo de um bot.
func _online_start():
	yield(get_tree(), "idle_frame")
	var m = game.find_parent("Main") if is_instance_valid(game) else null
	if m == null:
		return
	var chat = m.get_node_or_null("%ChatWindow")
	if chat != null and game.duo_net != null:
		chat.hide() # tapava o canto direito, com lutador atras; Enter ou o botao Chat abrem
	_show_panels() # os paineis do jogo nasceram ligados aos lutadores 1 e 3
	for n in ["TurnTimerLabel", "TurnTimerBar", "TurnDebtLabel"]:
		var a = m.get_node_or_null("%P1" + n)
		var b = m.get_node_or_null("%P2" + n)
		if a != null and b != null:
			var copy = a.duplicate(0)
			a.get_parent().add_child(copy)
			_clocks.append([copy, a, b])

# paineis do jogo nasceram ligados as duas pessoas; a 1a pagina mostra 1 e 2
func _local_start():
	yield(get_tree(), "idle_frame")
	if is_instance_valid(game):
		_show_panels()

func _exit_tree():
	_lift_advantage(0)
	for i in range(2):
		_show_list(i, true, "")
	if not _panels.empty():
		_dock_menus(false) # a proxima luta pode ser 1v1
	for c in _clocks:
		if is_instance_valid(c[0]):
			c[0].queue_free()
			c[1].self_modulate.a = 1
			c[2].self_modulate.a = 1
	_clocks = []

func _sync_clocks():
	for c in _clocks:
		var from = c[1 + page]
		c[1].self_modulate.a = 0 # todo quadro: a tela da luta anterior devolve a cor ao sair
		c[2].self_modulate.a = 0
		c[0].visible = from.visible
		if c[0] is Label:
			c[0].text = from.text
		else:
			c[0].value = from.value

# "frame advantage" e "block advantage" do jogo comparam os lutadores 1 e 2; aqui e voce e o seu alvo.
func _advantage():
	if not game.game_paused or not game.duo:
		return
	var m = game.find_parent("Main")
	var ui = m.get_node_or_null("%UILayer") if m else null
	var label = m.get_node_or_null("%AdvantageLabel") if m else null
	if ui == null or label == null:
		return
	var me = game.duo_human
	var foe = game.duo_opp.get(me, 2)
	var block = game.duo_f[me].last_block_advantage
	var adv = 0
	var gg = m.ghost_game
	if is_instance_valid(gg) and gg.duo:
		var y = gg.duo_f[me]
		if y.has_block_advantage:
			block = y.last_block_advantage
		if y.ghost_ready_tick != null and gg.duo_f[foe].ghost_ready_tick != null:
			adv = gg.duo_f[foe].ghost_ready_tick - y.ghost_ready_tick
	label.text = "" if adv == 0 else "frame advantage: " + ("+" if adv > 0 else "") + str(adv)
	label.set("custom_colors/font_color", Color("1d8df5") if adv > 0 else Color("ff333d"))
	var bl = ui.block_advantage_label
	bl.text = "" if block == 0 else "block advantage: " + ("+" if block > 0 else "") + str(block)
	bl.set("custom_colors/font_color", Color("94e4ff") if block > 0 else Color("ff7a81"))

func flip():
	_go_page((page + 1) % pages.size())

# Pares na ordem dos numeros (1 e 2, 3 e 4...), de qualquer time. Sobrou um: aparece ao lado do 1.
func _pairs():
	var seats = {}
	for seat in game.duo_f:
		seats[game.duo_number(seat)] = seat
	var order = seats.keys()
	order.sort()
	var out = []
	for i in range(0, order.size(), 2):
		out.append([seats[order[i]], seats[order[i + 1]]] if i + 1 < order.size() else [1, seats[order[i]]])
	return out

func _go_page(to):
	page = to
	_show_pair()
	_show_panels()

# Online o menu de golpes acompanha a vida: na pagina 3 e 4, o do lutador 3 vai pra esquerda e o do 1 pra
# direita. So troca de lugar na tela: cada painel continua com o seu lado da rede. Por quadro porque o jogo
# remonta os paineis (revanche, ressincronizar); no replay ficam no lugar, junto com as barras de super.
var _panels = []

func _dock_menus(swap):
	if _panels.empty():
		var m = game.find_parent("Main") if is_instance_valid(game) else null
		if m == null:
			return
		_panels = [m.get_node_or_null("%P1ActionButtons"), m.get_node_or_null("%P2ActionButtons")]
	if not is_instance_valid(_panels[0]) or not is_instance_valid(_panels[1]):
		return
	_dock(_panels[0], not swap)
	_dock(_panels[1], swap)

# Neste PC: so aparece o menu de golpes de quem esta no par mostrado, com o nome em cima; lugar de bot mostra
# "3 BOT ENEMY" e os golpes dele na cor do time (DuoMoves). Quem escolheu passa a vez: a tela pula pro par de quem ainda falta (e volta sozinha na vez nova).
const TAG = {1: Color("2554a8"), 0: Color("a02828")} # etiqueta com o nome do dono, em cima da lista
var _bot_tags = []
var _bot_moves = []
var _people = [1]
var _people_late = []

func _follow_lists():
	var late = []
	for seat in _people:
		if game.duo_ready(seat) == false:
			late.append(seat)
	if late != _people_late:
		_people_late = late
		var here = false
		for seat in late:
			here = here or seat in pages[page]
		if not late.empty() and not here:
			for i in range(pages.size()):
				if late[0] in pages[i]:
					_go_page(i)
					break
	var replay = ReplayManager.playback or ReplayManager.play_full
	for i in range(2):
		var seat = game.duo_panels[i]
		if seat in _people:
			_show_list(i, replay or seat in pages[page], "" if replay else _name(seat), seat)
	for i in range(2):
		var seat = pages[page][i]
		var tag = _bot_tags[i]
		tag.visible = not seat in _people and not replay and not game.game_finished and game.is_waiting_on_player()
		_bot_moves[i].visible = tag.visible and game.duo_f[seat].hp > 0 and game.duo_options.has(seat)
		if _bot_moves[i].visible:
			_bot_moves[i].show_moves(game.duo_f[seat], game.current_tick, game.duo_options[seat])
		if tag.visible: # aliado ou inimigo da pessoa 1, que e sempre azul
			tag.text = "%d BOT %s" % [game.duo_number(seat), "ALLY" if seat % 2 == 1 else "ENEMY"]
			_paint_tag(tag, seat)
			tag.rect_size = tag.get_combined_minimum_size()
			tag.rect_position = Vector2(317 - tag.rect_size.x if i == 0 else 322.0, 257)

# Esconde as linhas de dentro: o jogo liga e desliga o painel sozinho, e vazio ele guarda o lugar na tela.
func _show_list(i, on, title, seat = 1):
	var ab = Network.action_button_panels.get(i + 1)
	if not is_instance_valid(ab):
		return
	for n in ["%TopRow", "%BottomRow"]: # a tecla de Lock In so vale pra botao que aparece
		ab.get_node(n).visible = on
	var tag = ab.get_node("%YouLabel")
	tag.text = title if title != "" else "You"
	tag.visible = title != ""
	if title == "":
		tag.remove_stylebox_override("normal")
	else:
		_paint_tag(tag, seat)

func _paint_tag(tag, seat):
	if tag.get_stylebox("normal") is StyleBoxFlat and tag.get_stylebox("normal").bg_color == TAG[seat % 2]:
		return
	var look = StyleBoxFlat.new()
	look.bg_color = TAG[seat % 2]
	look.border_color = Color("ffe14d")
	look.set_border_width_all(1)
	look.content_margin_left = 6
	look.content_margin_right = 6
	look.content_margin_top = 1
	look.content_margin_bottom = 1
	tag.add_stylebox_override("normal", look)

# "frame advantage" e "block advantage" do jogo ficam na altura das etiquetas: sobem durante a luta em times.
func _lift_advantage(by):
	var m = game.find_parent("Main") if is_instance_valid(game) else null
	for n in ["%AdvantageLabel", "%BlockAdvantageLabel"]:
		var label = m.get_node_or_null(n) if m else null
		if label != null:
			label.margin_top = {"%AdvantageLabel": 71.0, "%BlockAdvantageLabel": 56.0}[n] - by
			label.margin_bottom = label.margin_top + 14

func _invert(box):
	var kids = box.get_children()
	for k in kids:
		box.move_child(k, 0)

# O mesmo desenho que ActionButtons._ready e init fazem pelo player_id.
func _dock(ab, left):
	var side = ab.get_parent()
	var row = side.get_parent()
	var at = 0 if left else row.get_child_count() - 1
	if side.get_index() != at:
		row.move_child(side, at)
	var top = ab.get_node("%TopRow")
	if (ab.get_node("%YouLabel").get_index() > 0) != left:
		_invert(top)
		var align = BoxContainer.ALIGN_END if left else BoxContainer.ALIGN_BEGIN
		top.alignment = align
		ab.get_node("%BottomRow").alignment = align
		ab.get_node("%TopRowDataContainer").grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
		ab.get_node("%LastMoveTexture").rect_position.x += -80 if left else 80
	var data = ab.get_node("%TopRowDataContainer")
	var di = ab.get_node("%DIContainer")
	var extra = ab.fighter_extra
	if is_instance_valid(extra) and extra.get_parent() == data and ((di.get_index() < extra.get_index()) != left):
		_invert(data)
	var cats = ab.get_node("%CategoryContainer")
	if cats.get_child_count() > 1 and (ab.get_node("%TurnButtons").get_index() > 0) != left:
		_invert(cats)
		cats.size_flags_horizontal = SIZE_SHRINK_END if left else 0
		for b in ab.buttons:
			if is_instance_valid(b) and b.get("custom_texture") and b.get("flip_icon"):
				b.get_node("%TextureRect").flip_h = not left

func _show_pair():
	if not is_instance_valid(game) or not is_instance_valid(hud):
		return
	var pair = pages[page]
	game.duo_hud_pair = pair
	hud.init(game)
	game.duo_hud_pair = null
	# on_game_won do jogo grava vitoria/derrota da Steam pelo numero do lado: 2v2 contra bots nao conta
	if game.duo_net != null and game.is_connected("game_won", hud, "on_game_won"):
		game.disconnect("game_won", hud, "on_game_won")
	for i in [0, 1]:
		var name_label = hud.get_node_or_null("%P" + str(i + 1) + "Username")
		if name_label:
			name_label.text = _name(pair[i])
			if pair[i] % 2 == 0:
				name_label.remove_color_override("font_color") # cor de nome e das pessoas, nao do bot
		var portrait = hud.get_node_or_null("%P" + str(i + 1) + "Portrait")
		if portrait and portrait.material is ShaderMaterial:
			portrait.material.set_shader_param("color", game.duo_color(pair[i]))
	for tab in _tabs:
		tab.update()

# Painel proprio do personagem (balas, orbes, LOIC). Main so cria os dos assentos 1 e 2.
func _show_panels():
	var m = game.find_parent("Main")
	var ui = m.get_node_or_null("%UILayer") if m else null
	var bar = m.get_node_or_null("%BottomBar") if m else null
	if ui == null or bar == null:
		return
	for side in [1, 2]:
		var f = game.duo_f[pages[page][side - 1]]
		var key = "p" + str(side) + "_info_scene"
		var old = ui.get(key)
		if f.player_info_scene == null or not is_instance_valid(old) or old.get_parent() == null:
			continue
		var fresh = f.player_info_scene.instance()
		# os paineis decidem o lado da tela pelo id, em set_fighter ou no _ready
		var seat = f.id
		f.id = side
		fresh.set_fighter(f)
		old.get_parent().add_child(fresh)
		f.id = seat
		ui.set(key, fresh)
		old.get_parent().remove_child(old)
		old.queue_free()
	bar.refresh_layout()

func _name(seat):
	var who = str(game.duo_names.get(seat, "")).split("__")[-1] # mod: "F-<hash>__Nome"
	var people = game.match_data.get("duo_net")
	if people is Dictionary and seat % 2 == 1:
		who = str(people.get(1 if seat == 1 else 2, who)) # online: nome da pessoa
	return str(game.duo_number(seat)) + " " + who

# "hits" e DMG somados da dupla enquanto os dois combam a mesma vitima. Roda depois do HudLayer (no
# pai) no mesmo quadro. So texto: somar no lutador daria conquista da Steam por combo de dois.
func _physics_process(_delta):
	if not is_instance_valid(game) or not is_instance_valid(hud) or not hud.visible:
		return
	for side in [1, 2]:
		var x = game.duo_f[pages[page][side - 1]]
		var hits = x.visible_combo_count
		var dmg = x.combo_damage
		var shared = false
		for s in game.duo_mates(x.id):
			var mate = game.duo_f[s]
			if mate.combo_count > 0 and game.duo_opp[s] == game.duo_opp[x.id]:
				shared = true
				hits += mate.visible_combo_count
				dmg += mate.combo_damage
		if not shared:
			continue
		var tag = "%P" + str(side)
		hud.get_node(tag + "ComboCounter").set_combo(str(hits))
		hud.get_node(tag + "HitLabel").visible = hits >= 2
		hud.get_node(tag + "DmgLabel").text = str(dmg * 10) + " DMG"
		hud.get_node(tag + "DmgLabel").visible = true

func _process(delta):
	if not is_instance_valid(game):
		queue_free()
		return
	if game.game_finished:
		for tab in _tabs:
			tab.hide()
	if _flip_ms > 0 and OS.get_ticks_msec() > _flip_ms:
		_flip_ms = OS.get_ticks_msec() + 5000
		flip()
	_frame_all(delta)
	_sync_clocks()
	_advantage()
	if game.duo_net == null:
		_follow_lists()
	else:
		for i in range(2):
			var seat = game.duo_panels[i]
			_show_list(i, true, "" if ReplayManager.playback else _name(seat) + (" (You)" if seat == game.duo_net.mine else ""), seat)
	if game.duo_panels != [1, 2]: # o menu da pessoa 3 vai pra esquerda quando a vida dela esta la
		_dock_menus(pages[page][0] == game.duo_panels[1] and not (ReplayManager.playback or ReplayManager.play_full))
	if game.duo_net == null and not ReplayManager.playback: # pessoa nocauteada nao escolhe mais
		for i in range(2):
			var panel = Network.action_button_panels.get(i + 1)
			if game.duo_f[game.duo_panels[i]].hp <= 0 and is_instance_valid(panel) and panel.visible:
				panel.hide()
	var late = []
	for seat in game.duo_f:
		if game.duo_ready(seat) == false:
			late.append(seat)
	var alone = game.duo_net == null and game.match_data.get("duo_humans", [1]).size() == 1 and late == [1] and 1 in pages[page]
	if late.empty() or alone:
		_wait_ms = OS.get_ticks_msec()
	_wait.visible = OS.get_ticks_msec() > _wait_ms + 300 # sozinho contra bots: quem falta e sempre voce
	if _wait.visible and late != _wait_shown:
		_wait_shown = late
		_wait.clear()
		_wait.push_align(RichTextLabel.ALIGN_CENTER)
		_wait.add_text("Waiting: ")
		for seat in late: # cada nome na cor do time; add_text: nome de pessoa nao vira codigo de cor
			_wait.push_color(Color("6fa3ff") if seat % 2 == 1 else Color("ff6b6b"))
			_wait.add_text(_name(seat))
			_wait.pop()
			if seat != late[-1]:
				_wait.add_text(", ")

# Camera do jogo segue so p1 e p2. Aqui ela segue o meio dos vivos. O zoom e so do jogador (roda do mouse, botao de
# zoom do jogo): nada de abrir ou fechar sozinho. So a imagem: nada disto entra na luta.
const VIEW_Y = 32.0 # o chao fica acima dos botoes de golpe
var _cam = null
var _bottom = null

func _frame_all(delta):
	var camera = game.camera
	if not game.game_started or not is_instance_valid(camera):
		return
	var box = null
	for all in [false, true]: # sem ninguem vivo (nocaute duplo), enquadra todos
		for seat in game.duo_f:
			var f = game.duo_f[seat]
			if all or f.hp > 0:
				var r = Rect2(f.global_position, Vector2.ZERO)
				box = r if box == null else box.merge(r)
		if box != null:
			break
	var k = 1.0 - pow(0.72, delta * 60) # mesma suavidade do jogo (0.28 por quadro)
	camera.zoom = Vector2.ONE * game.camera_zoom
	# o limite de baixo do jogo e fixo: com zoom aberto ele descia o chao pra tras dos botoes
	if _bottom == null:
		_bottom = camera.limit_bottom
	camera.limit_bottom = int(_bottom * max(1.0, camera.zoom.y))
	# parado, o jogador arrasta a camera; rendicao e foco de golpe seguem com o jogo
	if not game.snapping_camera or game.forfeit_player or camera.focused_object:
		_cam = null
	else:
		_cam = lerp(camera.global_position if _cam == null else _cam, box.position + box.size / 2 + Vector2(0, VIEW_Y * camera.zoom.y), k)
		camera.global_position = _cam
	if is_instance_valid(game.ghost_game):
		game.ghost_game.camera.zoom = camera.zoom
		game.ghost_game.camera.limit_bottom = camera.limit_bottom
		game.ghost_game.camera.global_position = camera.global_position

# Aba: os 2 numeros do par, nas cores dos times (iguais aos da seta na cabeca). A do par mostrado fica acesa.
func _draw_tab(i):
	var tab = _tabs[i]
	var lit = i == page
	var font = hud.get_node("%P1DmgLabel").get_font("font")
	for k in range(2):
		var fill = TAG[int(pages[i][k]) % 2]
		tab.draw_rect(Rect2(17 * k, 0, 17, 17), fill if lit else fill.darkened(0.6))
		var number = str(game.duo_number(pages[i][k]))
		var at = Vector2(17 * k + 9 - floor(font.get_string_size(number).x / 2), 12)
		tab.draw_string(font, at, number, Color.white if lit or tab.is_hovered() else Color("9a9a9a"))
	tab.draw_rect(Rect2(0.5, 0.5, 33, 16), Color("ffe14d") if lit else Color.white if tab.is_hovered() else Color("5a5f70"), false)
