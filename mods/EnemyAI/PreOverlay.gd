extends CanvasLayer

# §63 modo Full: tela de carregamento por cima da luta sendo calculada.
# Some sozinha quando o PausePanel (Esc vanilla, UILayer.pause) abre e volta
# quando ele fecha -- o calculo nao para. game.gd chama add_action/finish.
var game = null
var _bar
var _list
var _title
var _pause = null
var _lines = []
var _t0 = 0

func _ready():
	layer = 100
	_t0 = OS.get_ticks_msec()
	var bg = ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.09, 1.0)
	bg.anchor_right = 1
	bg.anchor_bottom = 1
	add_child(bg)
	var box = VBoxContainer.new()
	box.anchor_left = 0.2
	box.anchor_right = 0.8
	box.anchor_top = 0.25
	box.anchor_bottom = 0.9
	box.add_constant_override("separation", 8)
	add_child(box)
	_title = Label.new()
	_title.text = "Calculando a luta..."
	box.add_child(_title)
	_bar = ProgressBar.new()
	_bar.max_value = 100
	_bar.rect_min_size = Vector2(0, 14)
	box.add_child(_bar)
	_list = Label.new()
	_list.modulate = Color(0.75, 0.8, 0.9)
	box.add_child(_list)
	var hint = Label.new()
	hint.text = "Esc: menu"
	hint.modulate = Color(0.5, 0.55, 0.6)
	box.add_child(hint)

func add_action(pid, action):
	_lines.append("P" + str(pid) + "  " + str(action))
	if _lines.size() > 8:
		_lines.pop_front()
	_list.text = PoolStringArray(_lines).join("\n")

func finish():
	_title.text = "Pronto (" + str(stepify((OS.get_ticks_msec() - _t0) / 1000.0, 0.1)) + " s)"
	_bar.value = 100

func _process(_delta):
	if _pause == null or not is_instance_valid(_pause):
		var m = get_tree().root.get_node_or_null("Main")
		_pause = m.find_node("PausePanel", true, false) if m else null
	var paused = _pause != null and _pause.visible
	for c in get_children():
		c.visible = not paused
	if game != null and is_instance_valid(game) and game.p1 != null and game.p2 != null and not game.game_finished:
		var lost = max(1.0 - float(game.p1.hp) / game.p1.MAX_HEALTH, 1.0 - float(game.p2.hp) / game.p2.MAX_HEALTH)
		_bar.value = clamp(lost * 100.0, _bar.value, 99.0)
