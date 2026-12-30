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
	call_deferred("_show_pair")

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
	for i in [0, 1]:
		var name_label = hud.get_node_or_null("%P" + str(i + 1) + "Username")
		if name_label:
			name_label.text = _name(a + i)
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
	return str(seat) + " " + str(game.duo_names.get(seat, ""))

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

func _process(_delta):
	if not is_instance_valid(game):
		queue_free()
		return
	if game.game_finished:
		_button.hide()
	if _flip_ms > 0 and OS.get_ticks_msec() > _flip_ms:
		_flip_ms = OS.get_ticks_msec() + 5000
		flip()

func _tri(x, dir, color):
	_button.draw_colored_polygon(PoolVector2Array([Vector2(x, 3), Vector2(x, 13), Vector2(x + 7 * dir, 8)]), color)

func _draw_button():
	var over = _button.is_hovered()
	_button.draw_rect(Rect2(0, 0, 40, 16), Color(0, 0, 0, 0.75))
	_button.draw_rect(Rect2(0.5, 0.5, 39, 15), Color.white if over else Color("8a8fa3"), false)
	_tri(17, -1, BLUE)
	_tri(23, 1, RED)
