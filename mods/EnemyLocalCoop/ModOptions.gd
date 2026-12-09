extends "res://SoupModOptions/ModOptions.gd"

func _ready():
	var my_menu = generate_menu("_EnemyLocalCoopOptions", "Enemy Local Coop Options")
	my_menu.add_label("lbl1", "2 humans (P1 + P3) vs AI.")
	my_menu.add_bool("boss_mode", "2v1 Mode (single AI)", true)
	my_menu.add_label("lbl2", "On: 2v1 (P1+P3 vs P2). Off: 2v2 (P1+P3 vs P2+P4). Add players in the lobby to match.")

	var dropdown = my_menu.add_dropdown_menu("difficulty", "Difficulty")
	dropdown.add_item("Easy")
	dropdown.add_item("Medium")
	dropdown.add_item("Hard")
	dropdown.add_item("Boss")
	my_menu.add_label("lbl3", "Harder = the AI thinks longer but considers more. Applies to every AI player.")

	# Diagnostico do crash (ESTADO_ATUAL §2): com isso ligado a IA nao constroi
	# ghost game nenhum -- escolhe um golpe legal ao acaso e submete. Se o crash
	# sobreviver a isso, ele nao esta na simulacao da IA.
	my_menu.add_bool("random_ai", "IA aleatoria (diagnostico, sem simulacao)", true)

	my_menu.add_bool("autoplay", "Autoplay (AI controls all players)", true)
	my_menu.add_label("lbl4", "Bots take every seat and play the match themselves. Teams stay [P1+P3] vs [P2+P4].")

	add_menu(my_menu)

# SoupModOptions auto-connects each menu's signals to "_<menu-name>_<event>" on
# this node (ModOptions.gd:36-38) whether or not the mod defines them; without
# these stubs every startup logs "Method not found" for late_init (and opening
# the menu would log the same for opened/closed).
func __EnemyLocalCoopOptions_late_init(_node):
	pass

func __EnemyLocalCoopOptions_opened(_node):
	pass

func __EnemyLocalCoopOptions_closed(_node):
	pass
