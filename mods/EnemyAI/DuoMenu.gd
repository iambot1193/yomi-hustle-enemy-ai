extends Control

# Botao "Mode: 1v1 / 2v2" na escolha de personagem, so no Singleplayer. P1 e P2 saem da grade do
# jogo; o aliado e o 2o inimigo, das duas listas daqui.
# ponytail: a lista mostra os personagens ja carregados; o de mod entra depois de clicado uma vez
# na grade. Carregar daqui so se incomodar.

var css = null
var on = false
var _mode = null
var _box = null
var _ally = null
var _foe = null

var _loading = false

# Global.reload recria o Main e poe a mesma tela de personagem nele: liga de novo.
func _enter_tree():
	call_deferred("_hook_replay")

func _hook_replay():
	var main = css.find_parent("Main") if is_inside_tree() else null
	if main != null and main.ui_layer != null and main.ui_layer.is_connected("loaded_replay", main, "_on_loaded_replay"):
		main.ui_layer.disconnect("loaded_replay", main, "_on_loaded_replay")
		main.ui_layer.connect("loaded_replay", self, "_on_loaded_replay", [main])

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_mode = Button.new()
	_mode.focus_mode = Control.FOCUS_NONE
	_mode.connect("pressed", self, "_toggle")
	add_child(_mode)
	_box = VBoxContainer.new()
	add_child(_box)
	_ally = _list("Ally (P3)", Color("4d8dff"))
	_foe = _list("2nd enemy (P4)", Color("ff4d4d"))
	var note = Label.new()
	note.text = "You + 1 ally vs 2 enemies.\nBots play the other seats.\nOffline only for now."
	_box.add_child(note)
	_mode.rect_position = Vector2(4, 180)
	_box.rect_position = Vector2(4, 202)
	var go = css.go_button
	if go.is_connected("pressed", css, "go"):
		go.disconnect("pressed", css, "go")
		go.connect("pressed", self, "go")
	css.connect("opened", self, "_refresh")
	_refresh()

func _list(title, color):
	var label = Label.new()
	label.text = title
	label.modulate = color
	_box.add_child(label)
	var list = OptionButton.new()
	list.focus_mode = Control.FOCUS_NONE
	list.connect("pressed", self, "_fill", [list])
	_box.add_child(list)
	return list

func _fill(list):
	var was = list.get_item_metadata(list.selected) if list.selected >= 0 else ""
	list.clear()
	list.add_item("Random")
	list.set_item_metadata(0, "")
	list.select(0)
	var names = []
	for n in Global.name_paths:
		if n in Global.characters_cache:
			names.append(n)
	for b in css.buttons: # personagem de mod so entra em name_paths depois de carregado
		if is_instance_valid(b) and css.isCustomChar(b.name) and not b.name in names:
			names.append(b.name)
	for n in names:
		list.add_item(css.getCharName(n))
		list.set_item_metadata(list.get_item_count() - 1, n)
		if n == was:
			list.select(list.get_item_count() - 1)

func _toggle():
	on = not on
	_refresh()

func _refresh():
	visible = css.singleplayer
	_mode.text = "Mode: 2v2" if on else "Mode: 1v1"
	_box.visible = on
	for list in [_ally, _foe]:
		if list.get_item_count() == 0:
			_fill(list)

# O jogo so carrega personagem de mod no clique, e so dos lados 1 e 2.
func load_chars(names):
	yield(get_tree(), "idle_frame")
	for n in names:
		if n == "" or Global.character_path(n) != "":
			continue
		var idx = css.char_index_for(n)
		for k in css.name_to_index: # nome curto (lote): "Undyne" em vez do nome interno
			if idx == null and css.getCharName(k) == n:
				idx = css.name_to_index[k]
		if idx == null:
			continue
		css.start_char_load(idx, false)
		while not css.loads_settled():
			yield(get_tree(), "idle_frame")
		yield(get_tree(), "idle_frame")

# O jogo so carrega os personagens 1 e 2 do replay: com o 3 ou o 4 de mod a luta abria como 1v1.
func _on_loaded_replay(data, main):
	if data.get("duo") is Array:
		yield(load_chars(data.duo), "completed")
		for n in data.duo:
			if Global.character_path(n) == "":
				print("EnemyAI 2v2: replay precisa do mod de ", n) # igual ao jogo com os lados 1 e 2: nao abre
				return
	main._on_loaded_replay(data)

func _pick(list):
	var n = list.get_item_metadata(list.selected) if list.selected >= 0 else ""
	if n != "" and Global.character_path(n) != "":
		return n
	var all = []
	for k in Global.name_paths:
		if k in Global.characters_cache:
			all.append(k)
	return all[randi() % all.size()]

# Igual ao CharacterSelect.go do jogo, com os dois nomes a mais no match_data (replay e revanche
# leem dali).
func go():
	if not on or not css.singleplayer or Network.multiplayer_active:
		css.go()
		return
	if _loading:
		return
	_loading = true
	var names = []
	for list in [_ally, _foe]:
		names.append(list.get_item_metadata(list.selected) if list.selected >= 0 else "")
	yield(load_chars(names), "completed")
	_loading = false
	if not css.visible:
		return # saiu do menu enquanto carregava
	var data = css.get_match_data()
	data["duo"] = [_pick(_ally), _pick(_foe)]
	css.emit_signal("match_ready", data)
	css.hide()
