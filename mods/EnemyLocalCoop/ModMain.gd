extends Node

# BISECT #1 — minimal surface.
#
# Everything below the first three is OFF. Those four extensions install fine and
# are never reached in a match (ESTADO_ATUAL §3: Stickman.gdc resolves its base by
# class_name, so the chain jumps straight to vanilla), so they add zero behaviour
# and zero information — but they DO add loaded scripts to the process. Off until
# the bisect says otherwise. Re-enable one at a time by uncommenting BOTH the
# COOP_TARGETS entry and the matching install.
#
# Pair this with ModOptions -> "IA aleatoria", which makes the AI pick moves
# without ever building a ghost game. If the crash survives that, it is not in the
# AI simulation and every conclusion in ESTADO_ATUAL §2 needs revisiting.

# The vanilla path each of our extensions takes over, in install order. Kept
# next to the install calls so the two lists can't drift apart.
const COOP_TARGETS = [
	"res://SoupModOptions/ModOptions.gd",
	"res://game.gd",
	"res://ui/CSS/CharacterSelect.gd",
#	"res://characters/BaseChar.gd",
#	"res://mechanics/Hitbox.gd",
#	"res://characters/states/ThrowState.gd",
#	"res://characters/stickman/projectiles/grappling_hook.gd",
]

func _init(modLoader = ModLoader):
	# build marker so the log always tells us which zip actually loaded
	print("EnemyLocalCoop: build simtick-autopause")
	modLoader.installScriptExtension("res://EnemyLocalCoop/ModOptions.gd")
	modLoader.installScriptExtension("res://EnemyLocalCoop/game.gd")
	modLoader.installScriptExtension("res://EnemyLocalCoop/CharacterSelect.gd")
	# --- inert, see the note at the top of this file ---
	# friendly-fire guard at the point a hit actually lands (see BaseChar.gd)
	#modLoader.installScriptExtension("res://EnemyLocalCoop/BaseChar.gd")
	# null-host repair; loads after MultiHustle's own Hitbox extension so ours
	# runs first and fixes `host` before MH dereferences it (see Hitbox.gd)
	#modLoader.installScriptExtension("res://EnemyLocalCoop/Hitbox.gd")
	# null-host guard on MultiHustle's ThrowState._release (see ThrowState.gd)
	#modLoader.installScriptExtension("res://EnemyLocalCoop/ThrowState.gd")
	# null-obj guard on the grappling hook's obj_local_* (see GrapplingHook.gd)
	#modLoader.installScriptExtension("res://EnemyLocalCoop/GrapplingHook.gd")
	_coop_audit()

# Which of the seven installs actually landed.
#
# installScriptExtension works by take_over_path: the extension is loaded, its
# `extends` resolves to whatever currently sits at the parent path, then it
# claims that path. So an installed extension shows up as the target path
# appearing MORE THAN ONCE in the chain hanging off that path. One occurrence
# means only vanilla is there and our install did not stick.
#
# Expected counts, given MultiHustle also extends game.gd and Hitbox.gd and
# Charara also extends CharacterSelect.gd (checked in their ModMains):
#   ModOptions 2, game 3, CharacterSelect 4, BaseChar 2, Hitbox 3,
#   ThrowState 3, grappling_hook 2
#
# This runs at install time on purpose. game.gd's on_object_spawned prints the
# same kind of chain for real objects at MATCH time. Agreement means the install
# is the whole story; a target that reads installed here and absent there means
# something between the two -- resource cache, .gd.remap, a scene holding an old
# reference -- is dropping the extension, which is a different bug entirely.
func _coop_audit():
	for target in COOP_TARGETS:
		var s = load(target)
		if s == null:
			print("EnemyLocalCoop: audit ", target, " -> LOAD FAILED")
			continue
		var chain = []
		var stacked = 0
		while s != null and chain.size() < 12:
			var p = s.resource_path if s.resource_path else "<inline>"
			if p == target:
				stacked += 1
			chain.append(p)
			s = s.get_base_script()
		print("EnemyLocalCoop: audit ", target,
			" stacked=", stacked,
			(" INSTALLED" if stacked > 1 else " *** MISSING ***"),
			" chain=", PoolStringArray(chain).join(" <- "))

# Teste sem ninguem no teclado (tools/batch/run_coop.py): YOMI_COOP="Ninja,Cowboy,Wizard,Robot"
# escolhe os lutadores na ordem P1..P4 e comeca a luta. Mesmo caminho do EnemyAI/ModMain.gd.
func _ready():
	var names = OS.get_environment("YOMI_COOP")
	if names != "":
		_coop_boot(names.split(","))

func _coop_boot(names):
	var main = null
	while main == null or not Global.mods_loaded:
		yield(get_tree(), "idle_frame")
		main = get_tree().root.get_node_or_null("Main")
	for _i in range(10):
		yield(get_tree(), "idle_frame")
	OS.vsync_enabled = false
	Engine.target_fps = 60
	var warn = main.find_node("ModWarningWindow", true, false)
	if warn != null:
		warn.hide()
		warn.connect("visibility_changed", warn, "hide")
	main._on_game_started(true)
	yield(get_tree(), "idle_frame")
	var css = main.get_node("%CharacterSelect")
	for n in names:
		var button = null
		for b in css.buttons:
			if is_instance_valid(b) and b.text == n:
				button = b
		if button == null:
			print("EnemyLocalCoop boot: personagem nao achado: ", n)
			get_tree().quit(2)
			return
		css.buffer_select(button)
		yield(get_tree(), "idle_frame")
	print("EnemyLocalCoop boot: ", names, " selecionados ", css.selected_characters.keys())
	css.go()
