extends Control

# Botao "Mode: 1v1 / 2v2" na escolha de personagem. Offline: P1 e P2 saem da grade do jogo; o aliado e
# o 2o inimigo, das duas listas daqui. Online: as 2 pessoas saem da grade, o host escolhe os 2 bots.
# ponytail: a lista mostra os personagens ja carregados; o de mod entra depois de clicado uma vez
# na grade. Carregar daqui so se incomodar.

var css = null
var on = false
var _mode = null
var _box = null
var _ally = null
var _foe = null

var _loading = false
var _ally_label = null
var _foe_label = null
var _note = null
var _diff = null
var _diff_set = false

# Online: os 2 PCs se apresentam pelo sync_name_color do jogo, com um lado que nao existe (101 e 102). Ele
# so guarda o valor num dicionario, existe em toda versao do jogo e passa por Steam, relay e conexao direta.
# Sem isto, amigo sem o mod (ou com outra versao dele) entraria numa luta diferente da nossa.
const HELLO = 100
const LEVELS = ["Easy", "Medium", "Hard", "Boss"]
var _code = "" # impressao digital dos scripts da luta: so joga junto quem tem o mesmo codigo
var _hello_ms = 0
var _busy = false # partida ja enviada: o modo nao muda mais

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
	_ally_label = _box.get_child(0)
	_foe = _list("2nd enemy (P4)", Color("ff4d4d"))
	_foe_label = _box.get_child(2)
	_diff = OptionButton.new()
	_diff.focus_mode = Control.FOCUS_NONE
	for n in LEVELS:
		_diff.add_item("Bots: " + n)
	_box.add_child(_diff)
	_note = Label.new()
	add_child(_note)
	for path in ["Duo.gd", "DuoNet.gd", "DuoMenu.gd", "game.gd", "AIController.gd"]:
		_code += File.new().get_md5("res://EnemyAI/" + path)
	_code = _code.md5_text()
	# os mesmos sinais que a tela ja ouve, passando por aqui: 1v1 segue direto pra ela
	Network.disconnect("character_selected", css, "_on_network_character_selected")
	Network.connect("character_selected", self, "_on_net_char")
	Network.disconnect("match_locked_in", css, "_on_network_match_locked_in")
	Network.connect("match_locked_in", self, "_on_net_match")
	_mode.rect_position = Vector2(4, 180)
	_box.rect_position = Vector2(4, 202)
	var go = css.go_button
	if go.is_connected("pressed", css, "go"):
		go.disconnect("pressed", css, "go")
		go.connect("pressed", self, "go")
	css.connect("opened", self, "_opened")
	_opened()

# o sinal sai antes de css.singleplayer mudar
func _opened():
	_busy = false
	yield(get_tree(), "idle_frame")
	for list in [_ally, _foe]:
		_fill(list)
	if not _diff_set: # so na 1a vez: a revanche mantem o que o host escolheu
		_diff_set = true
		_diff.select(int(clamp(int(_option("difficulty", 1)), 0, 3)))
	_refresh()

func _option(key, fallback):
	var main = css.find_parent("Main")
	var opts = main.get_node_or_null("ModOptions") if main else null
	var v = opts.get_setting("_EnemyAIOptions", key) if opts else null
	return fallback if v == null else v

# pid_to_username do jogo devolve os nomes trocados na conexao direta
func _person(side):
	return str(Network.players.get(Network.network_ids.get(side), "your friend"))

func _online():
	return not css.singleplayer and Network.multiplayer_active

func _peer():
	var h = Network.player_name_colors.get(HELLO + 3 - Network.player_id)
	return h if h is Dictionary and h.get("mod") == "EnemyAI" else null

func _peer_ok():
	var h = _peer()
	return h != null and h.get("code") == _code

func _hello():
	var bots = []
	for list in [_ally, _foe]:
		bots.append(list.get_item_text(list.selected) if list.selected >= 0 else "Random")
	return {"mod": "EnemyAI", "code": _code, "on": on, "bots": bots, "level": LEVELS[_diff.selected]}

func _process(_delta):
	if not css.is_visible_in_tree() or not _online():
		return
	if OS.get_ticks_msec() > _hello_ms:
		_hello_ms = OS.get_ticks_msec() + 700
		Network.rpc_("sync_name_color", [HELLO + Network.player_id, _hello()])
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
		if n in Global.characters_cache and (not _online() or css.net_isCharacterAvailable(n)):
			names.append(n)
	for b in css.buttons: # personagem de mod so entra em name_paths depois de carregado
		if is_instance_valid(b) and css.isCustomChar(b.name) and not b.name in names \
				and (not _online() or css.net_isCharacterAvailable(b.name)):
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
	_mode.disabled = false
	_diff.visible = false
	_box.visible = on
	_mode.text = "Mode: 2v2" if on else "Mode: 1v1"
	_ally_label.text = "Ally (P3)"
	_ally_label.modulate = Color("4d8dff")
	_foe_label.text = "2nd enemy (P4)"
	_note.text = "You + 1 ally vs 2 enemies.\nBots play the other seats." if on else ""
	if _online():
		_refresh_online()
	_note.rect_position = Vector2(4, _box.rect_position.y + (_box.get_combined_minimum_size().y + 4 if _box.visible else 0))

func _refresh_online():
	var red = Color("ff4d4d")
	_ally_label.text = "Enemy bot (P2)"
	_ally_label.modulate = red
	_foe_label.text = "Enemy bot (P4)"
	_diff.visible = true
	if not Network.is_host():
		var h = _peer()
		_mode.disabled = true
		_box.visible = false
		_mode.text = "Mode: 1v1"
		_note.text = "Your opponent picks the mode."
		if h != null and not _peer_ok():
			_note.text = "2v2 co-op off: you and your friend have\ndifferent versions of Enemy AI."
		elif h != null and h.get("on"):
			_mode.text = "Mode: 2v2"
			_note.text = "You + " + _person(3 - Network.player_id) + " vs 2 bots\n" + str(h.bots[0]) + " + " + str(h.bots[1]) + " (" + str(h.level) + ")"
		return
	var ok = _peer_ok()
	var fixed = _busy or css.selected_characters.get(Network.player_id) != null
	_mode.disabled = fixed or not ok
	for list in [_ally, _foe, _diff]:
		list.disabled = fixed
	_box.visible = on and ok
	if not ok:
		_mode.text = "Mode: 1v1"
		_note.text = "2v2 co-op: your friend needs the\nsame version of Enemy AI."
	elif on:
		_note.text = "You + " + _person(3 - Network.player_id) + " vs 2 bots." + ("" if fixed else "\nSet this up before picking\nyour character.")
	else:
		_note.text = "" if fixed else "Click for 2v2 co-op vs bots."

func _on_net_char(player_id, character, style = null):
	if not on or not Network.is_host() or not _online() or not _peer_ok() or character == null \
			or css.selected_characters.get(3 - player_id) == null:
		css._on_network_character_selected(player_id, character, style)
		return
	css.selected_characters[player_id] = character
	css.selected_styles[player_id] = style
	_busy = true
	var names = []
	for list in [_ally, _foe]:
		names.append(list.get_item_metadata(list.selected) if list.selected >= 0 else "")
	yield(load_chars(names), "completed")
	if not _online() or not css.visible:
		return # o amigo saiu enquanto carregava
	var data = css.get_match_data()
	# lado 2 da rede = lutador 3 (aliado): o escolhido por ele vai pro assento 3, e o 1o bot pro 2
	data["duo"] = [data.selected_characters[2].name, _pick(_foe)]
	data["selected_characters"] = {1: data.selected_characters[1], 2: {"name": _pick(_ally)}}
	data["selected_styles"] = {1: data.selected_styles[1], 2: null}
	data["duo_net"] = {1: _person(1), 2: _person(2)}
	data["duo_level"] = _diff.selected
	# regras do host: cada PC lendo as proprias opcoes daria duas lutas diferentes
	data["duo_win"] = int(_option("duo_win", 0))
	data["duo_ff"] = bool(_option("duo_friendly_fire", false))
	Network.rpc_("send_match_data", data)

func _on_net_match(data):
	if data.get("duo") is Array:
		var names = data.duo.duplicate()
		for side in [1, 2]:
			names.append(data.selected_characters[side].name)
		yield(load_chars(names), "completed")
		if not _online() or not css.visible:
			return
	css._on_network_match_locked_in(data)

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
		if k in Global.characters_cache and not css.isCustomChar(k):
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
