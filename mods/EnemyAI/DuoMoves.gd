extends Control

# Golpes que um bot pode usar agora, so pra ver: tudo na cor do time e sem clique, pra nao confundir com a lista de
# quem joga (icones coloridos, letras brancas). A regra de quais aparecem e a de ActionButtons.update_buttons.
const ORDER = ["Movement", "Attack", "Special", "Super", "Defense"]
const TINT = {1: Color("5b94ff"), 0: Color("ff5050")}
const STEP = 17
const ROOM = 312.0

var font = null
var left = true # painel da esquerda: categorias do centro pra fora, como no jogo
var _groups = {}
var _key = ""

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE
	var shader = Shader.new()
	shader.code = "shader_type canvas_item; uniform vec4 tint : hint_color; void fragment() { vec4 c = COLOR * texture(TEXTURE, UV); COLOR = vec4(tint.rgb * max(c.r, max(c.g, c.b)), c.a * tint.a); }"
	material = ShaderMaterial.new()
	material.shader = shader

func show_moves(f, tick, options):
	var key = "%d %d %s" % [f.id, tick, f.current_state().name]
	if key == _key:
		return
	_key = key
	material.set_shader_param("tint", TINT[f.id % 2])
	_groups = {}
	for state in _moves(f, options[0], options[1]):
		var category = state.get_ui_category()
		if not _groups.has(category):
			_groups[category] = []
		_groups[category].append(state)
	update()

func _moves(f, busy, hit):
	var now = f.current_state()
	var into = []
	if busy:
		into = now.busy_interrupt_into
	elif hit:
		into = now.hit_cancel_into
	else:
		into = now.interrupt_into
	var out = []
	for category in into:
		for state in f.action_cancels.get(category, []):
			if state in out or not state.show_in_menu:
				continue
			if not state.is_usable_with_grounded_check(false, false) or not state.allowed_in_stance():
				continue
			if state.state_name == now.state_name and not f.turbo_mode and not (now.self_hit_cancellable if hit else now.self_interruptable):
				continue
			var barred = now.hit_cancel_exceptions if hit else now.interrupt_exceptions
			var no = state.state_name in barred
			for c in barred:
				no = no or c in state.interrupt_from
			if not no:
				out.append(state)
	return out

func _draw():
	var names = []
	for n in ORDER + _groups.keys(): # categoria propria de mod vai pro fim
		if _groups.has(n) and not n in names:
			names.append(n)
	var wide = []
	var total = 0
	for n in names:
		var columns = int(max(3, ceil(_groups[n].size() / 3.0))) # ate 3 linhas, como na lista do jogo
		wide.append(columns)
		total += columns * STEP + 4
	var fit = min(1.0, ROOM / max(total, 1)) # kit grande de mod encolhe pra caber
	draw_set_transform(Vector2.ZERO, 0, Vector2(fit, fit))
	var x = 0
	for i in range(names.size()):
		var width = wide[i] * STEP + 4
		var from = -x - width if left else x
		draw_string(font, Vector2(from + floor((width - font.get_string_size(names[i]).x) / 2), 10), names[i])
		var at = 0
		for state in _groups[names[i]]:
			var spot = Rect2(from + 2 + (at % wide[i]) * STEP, 15 + (at / wide[i]) * STEP, 16, 16)
			if state.button_texture != null:
				if not left and state.flip_icon:
					spot.size.x = -16
				draw_texture_rect(state.button_texture, spot, false)
			else:
				draw_string(font, spot.position + Vector2(2, 11), str(state.name).left(2))
			at += 1
		x += width
