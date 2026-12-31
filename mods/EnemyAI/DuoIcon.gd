extends Node2D

# Marca do time em cima da cabeca, no 2v2: seta azul (assentos impares) ou vermelha (pares), com o
# numero do lutador (o mesmo do nome la em cima). Em cima dela, na hora
# de escolher: visto verde = ja deu Lock In; tres pontos = falta.
const TEAM = {1: Color("4d8dff"), 0: Color("ff4d4d")}

var fighter = null
var seat = 1
var game = null
var _ready_now = null

func _ready():
	z_index = 100

func _process(_delta):
	visible = is_instance_valid(fighter) and fighter.hp > 0
	if visible:
		var now = game.duo_ready(seat)
		if now != _ready_now:
			_ready_now = now
			update()
		var big = fighter.scale.y # "Big bots": a marca nao cresce junto
		scale = game.camera.zoom / big # mesmo tamanho na tela em qualquer zoom: o numero continua legivel
		position = Vector2(0, 2 * (fighter.get_hurtbox_center().y - fighter.get_pos().y) - 14 - 3 * game.camera.zoom.y) / big

func _draw():
	draw_colored_polygon(PoolVector2Array([Vector2(-9, -12), Vector2(9, -12), Vector2(0, 3)]), Color.black)
	draw_colored_polygon(PoolVector2Array([Vector2(-8, -11), Vector2(8, -11), Vector2(0, 2)]), TEAM[seat % 2])
	var font = fighter.you_label.get_font("font")
	var number = str(game.duo_number(seat))
	draw_string(font, Vector2(-floor(font.get_string_size(number).x / 2), -3), number)
	draw_set_transform(Vector2(0, -6), 0, Vector2.ONE)
	if _ready_now == true:
		var check = PoolVector2Array([Vector2(-5, -13), Vector2(-1, -9), Vector2(6, -17)])
		draw_polyline(check, Color.black, 5)
		draw_polyline(check, Color("4dff6a"), 2)
	elif _ready_now == false:
		for x in [-6, 0, 6]:
			draw_rect(Rect2(x - 2, -13, 4, 4), Color.black)
			draw_rect(Rect2(x - 1, -12, 2, 2), Color.white)
