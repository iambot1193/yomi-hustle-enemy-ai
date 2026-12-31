extends CheckButton

# "one turn" (nome curto: a barra do jogo ja ocupa a tela toda), ao lado das opcoes de previa do jogo: a previa para na proxima escolha em vez de seguir pelos
# 90 quadros fixos (Duo.gd, ghost_tick). So a imagem de quem liga; a luta nao muda.
const FILE = "user://enemyai_next_turn"
const META = "enemyai_next_turn"

static func add_to(main):
	var near = main.get_node_or_null("%FreezeOnMyTurn")
	if near == null or near.get_parent().has_node("EnemyAINextTurn"):
		return
	var b = load("res://EnemyAI/PreviewTurn.gd").new()
	b.name = "EnemyAINextTurn"
	b.main = main
	b.near = near
	near.get_parent().add_child_below_node(near, b)

var main = null
var near = null

func _ready():
	text = "one turn"
	focus_mode = Control.FOCUS_NONE
	hint_tooltip = "The preview stops when someone can pick a move again"
	connect("toggled", self, "_on_toggled")
	set_pressed_no_signal(File.new().file_exists(FILE))
	Global.set_meta(META, pressed)
	if Global.has_meta("ai_batch"): # lote: opts.next_turn
		set_pressed_no_signal(bool(Global.get_meta("ai_batch").get("opts", {}).get("next_turn", pressed)))
		Global.set_meta(META, pressed)
		if Global.get_meta("ai_batch").get("opts", {}).get("open_pred"): # foto da barra
			yield(get_tree().create_timer(4.0), "timeout")
			main.get_node("%BottomPredictionsButton").emit_signal("pressed")

func _process(_delta):
	visible = is_instance_valid(near) and near.visible and not plain_online(main.match_data)

# 1v1 online: o mod nao mexe em nada
static func plain_online(data):
	return (Network.multiplayer_active or SteamLobby.SPECTATING or Network.relay_spectating) and not (data is Dictionary and data.has("duo_net"))

func _on_toggled(on):
	Global.set_meta(META, on)
	if on:
		var f = File.new()
		if f.open(FILE, File.WRITE) == OK:
			f.close()
	else:
		Directory.new().remove(FILE)
	if is_instance_valid(main):
		main.start_ghost()
