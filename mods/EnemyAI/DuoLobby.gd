extends Node

# Sala da Steam: cada PC marca em si mesmo a versao do Enemy AI que tem, e a lista de pessoas mostra quem pode jogar
# 2v2. So aviso: quem libera o 2v2 e a troca de versao na tela de personagem (DuoMenu._peer_ok).
const KEY = "enemyai_code"
var code = ""
var _marked = 0
var _next = 0

func _process(_delta):
	if OS.get_ticks_msec() < _next:
		return
	_next = OS.get_ticks_msec() + 1000
	if SteamLobby.LOBBY_ID == 0:
		_marked = 0
		return
	if _marked != SteamLobby.LOBBY_ID:
		_marked = SteamLobby.LOBBY_ID
		Steam.setLobbyMemberData(_marked, KEY, code)
	var main = get_tree().root.get_node_or_null("Main")
	var room = main.get_node_or_null("UILayer/SteamLobby") if main else null
	if room != null and room.is_visible_in_tree():
		_tag_all(room)

func _tag_all(node):
	for c in node.get_children():
		if c.get("member") != null and c.has_node("HBoxContainer/VBoxContainer"):
			show_tag(c, Steam.getLobbyMemberData(SteamLobby.LOBBY_ID, c.member.steam_id, KEY))
		else:
			_tag_all(c)

func show_tag(user, theirs):
	var tag = user.get_node_or_null("EnemyAITag")
	if tag == null:
		tag = Label.new()
		tag.name = "EnemyAITag"
		tag.mouse_filter = Control.MOUSE_FILTER_PASS
		user.add_child(tag)
	tag.text = "" if theirs == "" else "2v2" if theirs == code else "old"
	var wide = 0 if tag.text == "" else 24
	tag.rect_position = Vector2(87 - wide, 2)
	var who = user.get_node_or_null("HBoxContainer/VBoxContainer/HBoxContainer/UsernameHolder/Username")
	if who != null:
		who.margin_right = -2 - wide # nome comprido corta antes do aviso
	tag.hint_tooltip = "Has Enemy AI: can play 2v2 with you" if theirs == code else "Has another version of Enemy AI: update both to play 2v2"
	tag.add_color_override("font_color", Color("4dff6a") if theirs == code else Color("ffb84d"))
