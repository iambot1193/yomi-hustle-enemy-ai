extends Node

# Opcao "Hide enemy move list" (2026-12-29): o painel de golpes do assento da IA some da tela e
# nao aceita clique, mas continua "visivel" pro jogo -- a IA le o menu dele (button.is_visible()).
# Por quadro porque ActionButtons reescreve o proprio modulate a cada turno.

var main = null
var seat = 2
var _panel = null
var _shield = null

func _process(_delta):
	if not is_instance_valid(_panel):
		_panel = main.find_node("P" + str(seat) + "ActionButtons", true, false) if is_instance_valid(main) else null
		if not is_instance_valid(_panel):
			return
	if _panel.modulate.a > 0.0:
		_panel.modulate.a = 0.0
	if seat > 2: # 2v2: painel que so a IA le, fora da tela; escudo aqui roubaria o clique do humano
		_panel.rect_position = Vector2(-5000, 0)
		return
	if not is_instance_valid(_shield):
		_shield = Control.new()
		_shield.name = "EnemyAIShield"
		_shield.mouse_filter = Control.MOUSE_FILTER_STOP
		_panel.add_child(_shield)
		_shield.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	if _shield.get_index() != _panel.get_child_count() - 1:
		_shield.raise()

func _exit_tree():
	if is_instance_valid(_panel):
		_panel.modulate.a = 1.0
	if is_instance_valid(_shield):
		_shield.queue_free()
