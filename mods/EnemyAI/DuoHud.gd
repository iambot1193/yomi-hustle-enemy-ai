extends Control

# 2v2: o HUD do jogo mostra 2 lutadores. O botao do canto troca a dupla mostrada (1 e 2 / 3 e 4).
# So existe na tela de quem clica: nao entra na partida, no replay nem na rede.
const BLUE = Color("4d8dff")
const RED = Color("ff4d4d")

var game = null
var hud = null
var page = 0
var _button = null
var _flip_ms = 0 # lote: opts.hud_flip troca sozinho (gravacao)

func _ready():
	process_priority = 100 # depois do Game._process, que calcula o zoom so com p1 e p2
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_button = Button.new()
	_button.focus_mode = Control.FOCUS_NONE
	_button.connect("pressed", self, "flip")
	_button.flat = true
	_button.connect("draw", self, "_draw_button")
	add_child(_button)
	_button.rect_position = Vector2(598, 0)
	_button.rect_size = Vector2(40, 16)
	# online cada um abre na propria dupla: o lutador 3 precisa ver a vida dele sem clicar
	if Network.multiplayer_active and Network.player_id == 2:
		page = 1
	_wait = Label.new()
	_wait.text = "Waiting for the bots..."
	_wait.align = Label.ALIGN_CENTER
	_wait.rect_position = Vector2(220, 70)
	_wait.rect_size = Vector2(200, 14)
	_wait.hide()
	add_child(_wait)
	game.connect("game_won", self, "_team_won", [], CONNECT_DEFERRED) # depois do texto "P1 WIN" do jogo
	call_deferred("_show_pair")
	if Network.multiplayer_active:
		call_deferred("_online_start")

var _wait = null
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

func _exit_tree():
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
	page = 1 - page
	_show_pair()
	_show_panels()

func _show_pair():
	if not is_instance_valid(game) or not is_instance_valid(hud):
		return
	var a = 1 + 2 * page
	game.duo_hud_pair = [a, a + 1]
	hud.init(game)
	game.duo_hud_pair = null
	# on_game_won do jogo grava vitoria/derrota da Steam pelo numero do lado: 2v2 contra bots nao conta
	if game.duo_net != null and game.is_connected("game_won", hud, "on_game_won"):
		game.disconnect("game_won", hud, "on_game_won")
	for i in [0, 1]:
		var name_label = hud.get_node_or_null("%P" + str(i + 1) + "Username")
		if name_label:
			name_label.text = _name(a + i)
			if (a + i) % 2 == 0:
				name_label.remove_color_override("font_color") # cor de nome e das pessoas, nao do bot
		var portrait = hud.get_node_or_null("%P" + str(i + 1) + "Portrait")
		if portrait and portrait.material is ShaderMaterial:
			portrait.material.set_shader_param("color", game.DUO_COLORS[a + i])
	_button.update()

# Painel proprio do personagem (balas, orbes, LOIC). Main so cria os dos assentos 1 e 2.
func _show_panels():
	var m = game.find_parent("Main")
	var ui = m.get_node_or_null("%UILayer") if m else null
	var bar = m.get_node_or_null("%BottomBar") if m else null
	if ui == null or bar == null:
		return
	for side in [1, 2]:
		var f = game.duo_f[side + 2 * page]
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
	var who = str(game.duo_names.get(seat, ""))
	var people = game.match_data.get("duo_net")
	if people is Dictionary and seat % 2 == 1:
		who = str(people.get(1 if seat == 1 else 2, who)) # online: nome da pessoa
	return str(seat) + " " + who

# "hits" e DMG somados da dupla enquanto os dois combam a mesma vitima. Roda depois do HudLayer (no
# pai) no mesmo quadro. So texto: somar no lutador daria conquista da Steam por combo de dois.
func _physics_process(_delta):
	if not is_instance_valid(game) or not is_instance_valid(hud) or not hud.visible:
		return
	for side in [1, 2]:
		var x = game.duo_f[side + 2 * page]
		var mate = game.duo_f[side + 2 * (1 - page)]
		if mate.combo_count <= 0 or game.duo_opp[mate.id] != game.duo_opp[x.id]:
			continue
		var hits = x.visible_combo_count + mate.visible_combo_count
		var tag = "%P" + str(side)
		hud.get_node(tag + "ComboCounter").set_combo(str(hits))
		hud.get_node(tag + "HitLabel").visible = hits >= 2
		hud.get_node(tag + "DmgLabel").text = str((x.combo_damage + mate.combo_damage) * 10) + " DMG"
		hud.get_node(tag + "DmgLabel").visible = true

func _process(delta):
	if not is_instance_valid(game):
		queue_free()
		return
	if game.game_finished:
		_button.hide()
	if _flip_ms > 0 and OS.get_ticks_msec() > _flip_ms:
		_flip_ms = OS.get_ticks_msec() + 5000
		flip()
	_frame_all(delta)
	_sync_clocks()
	_advantage()
	_wait.visible = game.duo_net != null and game.duo_net.waiting()

# Camera do jogo segue so p1 e p2. Aqui ela enquadra todos os vivos. So a imagem: nada disto entra na luta.
const VIEW_W = 500.0 # 640 da tela menos a margem dos dois lados
const VIEW_H = 155.0 # pes entre y 70 e 225: abaixo das barras de vida e acima dos botoes de golpe
const VIEW_Y = 32.0 # o meio dessa faixa fica 32 acima do meio da tela
var _cam = null
var _zoom = 1.0
var _bottom = null

func _frame_all(delta):
	var camera = game.camera
	if not game.game_started or not is_instance_valid(camera):
		return
	var box = null
	for all in [false, true]: # sem ninguem vivo (nocaute duplo), enquadra os 4
		for seat in game.duo_f:
			var f = game.duo_f[seat]
			if all or f.hp > 0:
				var r = Rect2(f.global_position, Vector2.ZERO)
				box = r if box == null else box.merge(r)
		if box != null:
			break
	var k = 1.0 - pow(0.72, delta * 60) # mesma suavidade do jogo (0.28 por quadro)
	var fit = max(box.size.x / VIEW_W, box.size.y / VIEW_H)
	_zoom = max(fit, lerp(_zoom, max(1.0, fit), k * 0.3)) # abre na hora, fecha devagar
	# camera_zoom = roda do mouse e efeito de mod: aproxima so ate onde nao corta ninguem (a Undyne deixa em 0.8)
	camera.zoom = Vector2.ONE * max(_zoom * game.camera_zoom, 0.0 if camera.focused_object else fit)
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

func _tri(x, dir, color):
	_button.draw_colored_polygon(PoolVector2Array([Vector2(x, 3), Vector2(x, 13), Vector2(x + 7 * dir, 8)]), color)

func _draw_button():
	var over = _button.is_hovered()
	_button.draw_rect(Rect2(0, 0, 40, 16), Color(0, 0, 0, 0.75))
	_button.draw_rect(Rect2(0.5, 0.5, 39, 15), Color.white if over else Color("8a8fa3"), false)
	_tri(17, -1, BLUE)
	_tri(23, 1, RED)
