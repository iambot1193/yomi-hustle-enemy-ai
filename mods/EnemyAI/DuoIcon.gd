extends Node2D

# Marca do time em cima da cabeca, no 2v2: seta azul (assentos impares) ou vermelha (pares).
const TEAM = {1: Color("4d8dff"), 0: Color("ff4d4d")}

var fighter = null
var seat = 1

func _ready():
	z_index = 100

func _process(_delta):
	visible = is_instance_valid(fighter) and fighter.hp > 0
	if visible:
		position = Vector2(0, 2 * (fighter.get_hurtbox_center().y - fighter.get_pos().y) - 14)

func _draw():
	draw_colored_polygon(PoolVector2Array([Vector2(-6, -5), Vector2(6, -5), Vector2(0, 4)]), Color.black)
	draw_colored_polygon(PoolVector2Array([Vector2(-4, -4), Vector2(4, -4), Vector2(0, 2)]), TEAM[seat % 2])
