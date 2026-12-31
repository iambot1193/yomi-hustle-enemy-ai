extends Control

# Botao "1v1 | 2v2" na escolha de personagem. Offline: P1 e P2 saem da grade do jogo; P3 em diante, dos cartoes
# daqui (+ poe, x tira). Cada um tem o marcador do time e Bot/Friend; go() traduz isso em assentos (Duo.gd).
# Online: as 2 pessoas saem da grade, o host escolhe os 2 bots.
# ponytail: a lista mostra os personagens ja carregados; o de mod entra depois de clicado uma vez
# na grade. Carregar daqui so se incomodar.

var css = null
var on = false
var _mode = null
var _box_on = false # listas de bots a mostra (2v2 de quem escolhe)
var _ally = null
var _foe = null

var _loading = false
var _note = null
var _diff = null
var _diff_set = false # escolhido nesta tela: ate reabrir o jogo, vale mais que o Mod Options
var _diff_label = null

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
	_mode = Button.new() # fora da tela: guarda o texto e a trava do modo
	_mode.hide()
	add_child(_mode)
	_seg = HBoxContainer.new()
	_seg.add_constant_override("separation", 0)
	for two in [false, true]:
		var b = Button.new()
		b.text = "2v2" if two else "1v1"
		b.focus_mode = Control.FOCUS_NONE
		b.rect_min_size = Vector2(36, 16)
		b.connect("pressed", self, "_pick_mode", [two])
		_seg.add_child(b)
	_diff = OptionButton.new()
	_diff.focus_mode = Control.FOCUS_NONE
	for n in LEVELS:
		_diff.add_item(n)
	_diff.connect("item_selected", self, "_on_level")
	_big = CheckBox.new()
	_big.focus_mode = Control.FOCUS_NONE
	_big.text = "Big bots"
	_big.hint_tooltip = "Every bot has 2x health and 2x size"
	_diff_label = Label.new()
	_diff_label.text = "Bot difficulty"
	_note = Label.new()
	add_child(_note)
	for i in range(MAX - 1):
		_row_build(i)
	_ally = _lists[0] # online: os 2 bots
	_foe = _lists[1]
	_add = Button.new()
	_add.text = "+"
	_add.size_flags_horizontal = 0
	_add.size_flags_vertical = 0
	_add.hint_tooltip = "Add a fighter"
	_add.connect("pressed", self, "_on_add")
	_open = Button.new()
	_open.connect("pressed", self, "_open_win")
	_done = Button.new()
	_done.text = "Done"
	_done.connect("pressed", self, "_open_win")
	for b in [_open, _done, _add]:
		b.focus_mode = Control.FOCUS_NONE
		b.rect_min_size = Vector2(16, 16)
		_skin(b, false, false)
	_diff.clip_text = true
	_diff.rect_min_size = Vector2(88, 0)
	_layout()
	_tip_build()
	for path in ["Duo.gd", "DuoNet.gd", "DuoMenu.gd", "game.gd", "AIController.gd"]:
		_code += File.new().get_md5("res://EnemyAI/" + path)
	_code = _code.md5_text()
	var lobby = preload("res://EnemyAI/DuoLobby.gd").new()
	lobby.code = _code
	add_child(lobby)
	# os mesmos sinais que a tela ja ouve, passando por aqui: 1v1 segue direto pra ela
	Network.disconnect("character_selected", css, "_on_network_character_selected")
	Network.connect("character_selected", self, "_on_net_char")
	Network.disconnect("match_locked_in", css, "_on_network_match_locked_in")
	Network.connect("match_locked_in", self, "_on_net_match")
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
	for list in _lists:
		_fill(list)
	if not _diff_set:
		_diff.select(int(clamp(int(_option("difficulty", 1)), 0, 3)))
	_refresh()

# --- janela dos times ----------------------------------------------------------
# "1v1 | Teams" e "Edit teams" ficam no topo, entre o P1 e as opcoes da luta; os cartoes, numa janela no centro.
var _open = null
var _done = null
var _big = null
var _who = null # quem e pessoa e quem e bot, por extenso
var _win = null

func _open_win():
	_win.visible = not _win.visible

func _line(into, nodes):
	var row = HBoxContainer.new()
	row.add_constant_override("separation", 3)
	into.add_child(row)
	for n in nodes:
		row.add_child(n)

func _layout():
	var panel = VBoxContainer.new()
	add_child(panel)
	panel.rect_position = Vector2(142, 0)
	for n in [_seg, _open]:
		_line(panel, [n])
	_note.rect_position = Vector2(4, 322)
	_win = _frame()
	_win.hide()
	_center(_win)
	var col = VBoxContainer.new()
	col.add_constant_override("separation", 8)
	_win.add_child(col)
	var strip = HBoxContainer.new()
	strip.add_constant_override("separation", 6)
	for n in _cards + [_add]:
		strip.add_child(n)
	col.add_child(strip)
	_who = Label.new()
	col.add_child(_who)
	_line(col, [_diff_label, _diff, _big, _done])

# --- times (so offline) -------------------------------------------------------
# Linha 0 = P2, linha 1 = P3... Para mais lutadores basta subir MAX: a luta aceita qualquer numero.
const MAX = 6 # com voce
const TEAM = [Color("4d8dff"), Color("ff4d4d")]
var _red = []
var _used = [] # cartao em jogo
var _friend = -1 # linha da 2a pessoa. So uma: a tela do jogo tem 2 menus de golpe
var _rows = [] # [cabecalho, marcador do time, botao Bot/Friend, botao x]
var _cards = []
var _lists = [] # personagem do P3 em diante
var _add = null

func _row_build(i):
	var card = VBoxContainer.new()
	card.add_constant_override("separation", 2)
	var box = HBoxContainer.new()
	box.add_constant_override("separation", 2)
	var tag = Label.new()
	tag.text = "P" + str(i + 2)
	box.add_child(tag)
	var made = [box]
	for method in ["_on_team", "_on_kind", "_on_remove"]:
		var b = Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.rect_min_size = Vector2({"_on_team": 32, "_on_kind": 48}.get(method, 14), 14)
		b.connect("pressed", self, method, [i])
		box.add_child(b)
		made.append(b)
	made[1].hint_tooltip = "Team: click to switch. You are BLUE."
	made[2].hint_tooltip = "Click to switch: BOT (the AI plays) or PLAYER (a person on this PC)"
	made[3].hint_tooltip = "Remove this fighter"
	made[3].text = "x"
	made[3].visible = i > 0 # o P2 sai da grade do jogo: sempre existe
	_skin(made[3], false, false)
	card.add_child(box)
	if i > 0:
		var title = Label.new() # so online, no lugar do cabecalho
		title.text = "Enemy bot (P%d)" % (2 * i)
		title.modulate = TEAM[1]
		card.add_child(title)
		made.append(title)
		var list = _list()
		list.clip_text = true
		list.rect_min_size = Vector2(88, 0)
		card.add_child(list)
		_lists.append(list)
	else:
		var hint = Label.new()
		hint.text = "from the grid"
		card.add_child(hint)
	_rows.append(made)
	_cards.append(card)
	_red.append(i % 2 == 0)
	_used.append(i < 3)

func _on_add():
	var i = _used.find(false)
	if i >= 0:
		_used[i] = true
	_refresh()

func _on_remove(i):
	_used[i] = false
	_refresh()

func _on_team(i):
	_red[i] = not _red[i]
	_refresh()

func _on_kind(i):
	_friend = -1 if _friend == i else i
	_refresh()

# linhas de um time, a pessoa primeiro: ela fica com o assento 2 (rival) ou 3 (aliada), os que tem menu na tela
func _team_rows(red):
	var out = []
	for i in range(_used.size()):
		if _red[i] == red and _used[i]:
			if i == _friend:
				out.push_front(i)
			else:
				out.append(i)
	return out

func _on_level(_i):
	_diff_set = true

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
	return {"mod": "EnemyAI", "code": _code, "on": on, "bots": bots, "level": LEVELS[_diff.selected] + (", big" if _big.pressed else "")}

func _process(_delta):
	if not css.is_visible_in_tree() or not _online():
		return
	var mute = Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).get("no_hello") # lote: faz de conta que este PC nao tem o mod
	if OS.get_ticks_msec() > _hello_ms and not mute:
		_hello_ms = OS.get_ticks_msec() + 700
		Network.rpc_("sync_name_color", [HELLO + Network.player_id, _hello()])
	_refresh()

func _list():
	var list = OptionButton.new()
	list.focus_mode = Control.FOCUS_NONE
	list.connect("pressed", self, "_fill", [list])
	list.connect("item_selected", self, "_on_level_of")
	return list

const YELLOW = Color("ffe14d")
var _seg = null

func _on_level_of(_i):
	_refresh()

func _pick_mode(two):
	if on != two:
		_toggle()
		_win.visible = _box_on and not _mode.disabled

func _frame():
	var look = StyleBoxFlat.new()
	look.bg_color = Color.black
	look.border_color = YELLOW
	look.set_border_width_all(1)
	look.content_margin_left = 10
	look.content_margin_right = 10
	look.content_margin_top = 8
	look.content_margin_bottom = 8
	var box = PanelContainer.new()
	box.add_stylebox_override("panel", look)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	return box

func _center(box):
	add_child(box)
	box.set_anchors_and_margins_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH

# Letra sempre branca: a fonte do jogo tem contorno preto e some em fundo claro.
func _skin(b, lit, dim, fill = Color("a87400")):
	var look = StyleBoxFlat.new()
	look.bg_color = fill if lit else Color("1c1c1c")
	look.border_color = YELLOW
	if dim:
		look.bg_color = look.bg_color.darkened(0.5)
		look.border_color = YELLOW.darkened(0.5)
	look.set_border_width_all(1)
	look.content_margin_left = 6
	look.content_margin_right = 6
	for s in ["normal", "hover", "pressed", "disabled"]:
		b.add_stylebox_override(s, look)
	for c in ["font_color", "font_color_hover", "font_color_pressed", "font_color_disabled"]:
		b.add_color_override(c, Color.white)

func _paint():
	var two = _mode.text == "Mode: 2v2"
	_seg.get_child(1).text = "2v2" if _online() else "Teams"
	for i in range(2):
		_skin(_seg.get_child(i), (i == 1) == two, _mode.disabled)
		_seg.get_child(i).disabled = _mode.disabled
	_open.text = "Edit teams"
	_open.visible = two
	_open.disabled = _mode.disabled
	_skin(_open, two, _mode.disabled)
	if _mode.disabled or not two:
		_win.hide()
	var net = _online()
	_add.visible = not net and false in _used
	var bots = []
	for i in range(_used.size()):
		if _used[i] and i != _friend:
			bots.append("P%d" % (i + 2))
	_who.visible = not net
	_who.text = "Players: P1 (you)" + ("" if _friend < 0 else " and P%d" % (_friend + 2)) + ".  Bots: " + (PoolStringArray(bots).join(", ") if bots else "none") + "."
	_who.add_color_override("font_color", Color("7dff95") if _friend >= 0 else Color.white)
	for i in range(_rows.size()):
		var row = _rows[i]
		_cards[i].visible = i in [1, 2] if net else _used[i] # online: so os 2 bots do host
		row[0].visible = not net
		row[1].text = "RED" if _red[i] else "BLUE"
		_skin(row[1], true, false, Color("a02828") if _red[i] else Color("2554a8"))
		row[2].text = "PLAYER" if _friend == i else "BOT"
		_skin(row[2], _friend == i, false, Color("1f7a34"))
		if i > 0:
			row[4].visible = net
			for c in ["font_color", "font_color_hover", "font_color_pressed", "font_color_disabled"]:
				_lists[i - 1].add_color_override(c, TEAM[int(net or _red[i])])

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
	_box_on = on
	_mode.text = "Mode: 2v2" if on else "Mode: 1v1"
	_note.text = _teams_text() if on else ""
	if _online():
		_refresh_online()
	else:
		for list in _lists + [_diff, _big]: # a partida online deixa travadas
			list.disabled = false
	if not _used[max(_friend, 0)]:
		_friend = -1
	var look = [_mode.text, _mode.disabled, _box_on, _online(), _red, _friend, _used]
	if str(look) != _painted: # online isto roda todo quadro
		_painted = str(look)
		_paint()
	_tip.visible = _mode.text == "Mode: 2v2" and not _tip_seen # host, convidado e offline

var _painted = ""

func _teams_text():
	var red = _team_rows(true).size()
	if red == 0:
		return "Put at least one fighter on RED."
	var text = str(1 + _team_rows(false).size()) + " vs " + str(red) + ". "
	return text + ("You are P1, on BLUE." if _friend < 0 else "Players: P1 and P%d." % (_friend + 2))

# Aviso de tela cheia: 4 lutadores e a previa de cada um. Os nomes sao os das opcoes do jogo, na barra de baixo
# da luta. OK fecha ate reabrir o jogo; com "Don't show again" marcado, grava o arquivo. Nao trava a tela: online o relogio corre.
const TIP_FILE = "user://enemyai_2v2_tip_off"
const TIP = "2v2 can look crowded.\n\nTo see the fight better, open \"Predictions\"\nin the bar at the bottom and set:\n\none turn: ON\nafterimages: OFF"
var _tip = null
var _tip_seen = false

func _tip_build():
	_tip_seen = File.new().file_exists(TIP_FILE)
	_tip = _frame()
	var col = VBoxContainer.new()
	_tip.add_child(col)
	var text = Label.new()
	text.text = TIP
	text.align = Label.ALIGN_CENTER
	col.add_child(text)
	col.add_constant_override("separation", 10)
	var never = CheckBox.new()
	never.text = "Don't show again"
	never.focus_mode = Control.FOCUS_NONE
	never.add_icon_override("unchecked", _check_icon(false))
	never.add_icon_override("checked", _check_icon(true))
	never.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(never)
	var ok = Button.new()
	ok.text = "OK"
	ok.focus_mode = Control.FOCUS_NONE
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.rect_min_size = Vector2(60, 16)
	_skin(ok, true, false)
	ok.connect("pressed", self, "_tip_close", [never])
	col.add_child(ok)
	_center(_tip)

# a caixa do jogo, vazia, e quase preta e sumia no fundo
func _check_icon(full):
	var img = Image.new()
	img.create(11, 11, false, Image.FORMAT_RGBA8)
	img.fill(YELLOW)
	img.fill_rect(Rect2(1, 1, 9, 9), Color.black)
	if full:
		img.fill_rect(Rect2(3, 3, 5, 5), YELLOW)
	var tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	return tex

func _tip_close(never):
	_tip_seen = true
	_tip.hide()
	if never.pressed:
		var f = File.new()
		if f.open(TIP_FILE, File.WRITE) == OK:
			f.close()

func _refresh_online():
	if not Network.is_host():
		var h = _peer()
		_mode.disabled = true
		_box_on = false
		_mode.text = "Mode: 1v1"
		_note.text = "Your opponent picks the mode."
		if h != null and not _peer_ok():
			_note.text = "2v2 is off: you two have different Enemy AI versions."
		elif h != null and h.get("on"):
			_mode.text = "Mode: 2v2"
			_note.text = "You + " + _person(3 - Network.player_id) + " vs " + str(h.bots[0]) + " + " + str(h.bots[1]) + " (" + str(h.level) + ")"
		return
	var ok = _peer_ok()
	var fixed = _busy or css.selected_characters.get(Network.player_id) != null
	_mode.disabled = fixed or not ok
	for list in [_ally, _foe, _diff, _big]:
		list.disabled = fixed
	_box_on = on and ok
	if not ok:
		_mode.text = "Mode: 1v1"
		_note.text = "2v2 is off: your opponent doesn't have the Enemy AI mod." if _peer() == null else "2v2 is off: you two have different Enemy AI versions."
	elif on:
		_note.text = "You + " + _person(3 - Network.player_id) + " vs 2 bots." + ("" if fixed else " Set the bots before your character.")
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
	data["duo_big"] = [2, 4] if _big.pressed else []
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
			if n != "" and Global.character_path(n) == "":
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
	if _loading or _team_rows(true).empty(): # sem inimigo: o aviso ja esta na tela
		return
	_loading = true
	var names = []
	for i in range(_lists.size()):
		if _used[i + 1] and _lists[i].selected >= 0:
			names.append(_lists[i].get_item_metadata(_lists[i].selected))
	yield(load_chars(names), "completed")
	_loading = false
	if not css.visible:
		return # saiu do menu enquanto carregava
	var data = css.get_match_data()
	_seat_teams(data)
	data["duo_level"] = _diff.selected
	css.emit_signal("match_ready", data)
	css.hide()

# Linhas do menu -> assentos: azuis 1 (voce), 3, 5...; vermelhos 2, 4, 6... A grade do jogo escolheu P1 e P2, mas o
# P2 pode ter ido pro time azul: ai o assento 2 e do primeiro vermelho.
func _seat_teams(data):
	var chars = [data.selected_characters[2]["name"]]
	for list in _lists:
		chars.append(_pick(list))
	var p2_style = data.selected_styles.get(2) if data.get("selected_styles") is Dictionary else null
	var red = _team_rows(true)
	var blue = _team_rows(false)
	var duo = []
	for i in range(max(red.size() - 1, blue.size())):
		duo.append(chars[blue[i]] if i < blue.size() else "")
		duo.append(chars[red[i + 1]] if i + 1 < red.size() else "")
	data["duo"] = duo if not duo.empty() else [""] # 1 contra 1
	var numbers = {1: 1} # assento -> numero do cartao: o P2 no azul senta no 3, mas na luta continua sendo o 2
	for i in range(blue.size()):
		numbers[3 + 2 * i] = blue[i] + 2
	for i in range(red.size()):
		numbers[2 + 2 * i] = red[i] + 2
	data["duo_numbers"] = numbers
	data["selected_characters"] = {1: data.selected_characters[1], 2: {"name": chars[red[0]]}}
	if data.get("selected_styles") is Dictionary:
		data["selected_styles"] = {1: data.selected_styles.get(1), 2: p2_style if red[0] == 0 else null}
	data["duo_humans"] = [1] if _friend < 0 else [1, 2 if _red[_friend] else 3]
	data["duo_big"] = []
	if _big.pressed:
		for seat in numbers:
			if not seat in data["duo_humans"]:
				data["duo_big"].append(seat)
