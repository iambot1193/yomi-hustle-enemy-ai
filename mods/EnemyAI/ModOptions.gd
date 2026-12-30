extends "res://SoupModOptions/ModOptions.gd"

func _ready():
	var my_menu = generate_menu("_EnemyAIOptions", "AI Opponent Options")
	var player_dropdown = my_menu.add_dropdown_menu("target_player", "AI controls", 2)
	player_dropdown.add_item("Off")
	player_dropdown.add_item("Player 1")
	player_dropdown.add_item("Player 2")
	_add_difficulty_dropdown(my_menu, "difficulty", "Difficulty", 1)
	my_menu.add_label("lbl_diff", "Easy: no simulation. Medium and Hard: make mistakes on purpose (Medium more often). Boss: no mistakes, thinks up to ~6 s per turn.")
	my_menu.add_bool("hide_enemy_moves", "Hide enemy move list", true)
	var win = my_menu.add_dropdown_menu("duo_win", "2v2 win condition", 0)
	win.add_item("Defeat both enemies")
	win.add_item("First knockout wins")
	my_menu.add_bool("duo_friendly_fire", "2v2 friendly fire", false)
	# EM DESENVOLVIMENTO (2026-12-10): revelacao da jogada da IA. Pedido real = brilhar
	# no painel os botoes que a IA escolheu; o prototipo (aura + letreiro, game.gd
	# ai_reveal_arm) fica desligado e fora do menu ate isso ser feito.
	# my_menu.add_bool("reveal", "Revelar a jogada da IA (brilho antes do turno)", false)
	add_menu(my_menu)

# Menu so com as opcoes acima (pedido do usuario, 2026-12-09). Opcao que saiu do menu
# pode continuar salva no _EnemyAIOptions.json antigo (ex.: modo show ligado); aqui ela
# vale sempre o padrao, e chave sem valor nao quebra o get_setting do SoupModOptions.
# Lote nao le estas opcoes (usa a fila).
const _FIXED = {"experimental_speedup": true, "v4_1v1": true}

func get_setting(internal_name, setting):
	if internal_name == "_EnemyAIOptions" and not setting in ["target_player", "difficulty", "hide_enemy_moves", "duo_win", "duo_friendly_fire"]:
		return _FIXED.get(setting)
	return .get_setting(internal_name, setting)

func _add_difficulty_dropdown(my_menu, key, label, default = 0):
	var dropdown = my_menu.add_dropdown_menu(key, label, default)
	dropdown.add_item("Easy")
	dropdown.add_item("Medium")
	dropdown.add_item("Hard")
	dropdown.add_item("Boss")
	return dropdown

# O SoupModOptions conecta os sinais do menu a "_<nome-do-menu>_<evento>" neste
# no exista ou nao o metodo; sem estes stubs todo startup loga "Method not
# found" pro late_init. Mesmos stubs que o EnemyLocalCoop ja tinha.
func __EnemyAIOptions_late_init(_node):
	pass

func __EnemyAIOptions_opened(_node):
	pass

func __EnemyAIOptions_closed(_node):
	pass

export var min_value = 0
export var max_value = 100
