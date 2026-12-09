extends Node

# §63b processo filho: grava os inputs da luta que esta sendo calculada num
# arquivo que o jogo visivel le enquanto toca o replay. `tick` = ate onde o
# replay pode andar sem input faltando (o fighter grava frames[id][current_tick]
# no proprio tick, BaseChar.tick).
var game = null
var path = ""
var _last_tick = -999
var _last_ms = 0
var fails = 0

func _ready():
	Engine.iterations_per_second = 1200
	OS.vsync_enabled = false
	Engine.target_fps = 0

func _physics_process(_delta):
	if game == null or not is_instance_valid(game) or not game.game_started:
		return
	if game.current_tick - _last_tick >= 20 or OS.get_ticks_msec() - _last_ms > 250:
		flush()

func flush():
	_last_tick = game.current_tick
	_last_ms = OS.get_ticks_msec()
	var rec = {"frames": ReplayManager.frames, "tick": game.current_tick - 1,
		"hp": [game.p1.hp, game.p2.hp], "max": [game.p1.MAX_HEALTH, game.p2.MAX_HEALTH],
		"done": game.game_finished, "wfails": fails, "ms": OS.get_ticks_msec()}
	var f = File.new()
	if f.open(path + ".tmp", File.WRITE) != OK:
		return
	f.store_var(rec)
	f.close()
	var d = Directory.new()
	d.remove(path)
	if d.rename(path + ".tmp", path) != OK:
		fails += 1
