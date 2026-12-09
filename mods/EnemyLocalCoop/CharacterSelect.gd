extends "res://ui/CSS/CharacterSelect.gd"

# ponytail: cap local co-op at 4 players. MultiHustle's singleplayer char-select
# bumps current_player_real on every pick with no ceiling, but the team logic
# ([1,3] vs [2,4]) only handles 4. current_player_real == N while player N is
# picking, so once it passes 4 the next pick would create a 5th — ignore it.
# We stack on top of MultiHustle's own extension of this same base script (our
# mod priority -9990 loads after MultiHustle -9999), so `.` calls its version.
const COOP_MAX_PLAYERS = 4

func _coop_max_players():
	var m = find_parent("Main")
	if m and m.has_node("ModOptions"):
		var v = m.get_node("ModOptions").get_setting("_EnemyLocalCoopOptions", "boss_mode")
		if v != null and not v:
			return COOP_MAX_PLAYERS
	return 3 # 2v1 mode (default): P1+P3 vs P2, no P4

# ponytail: MultiHustle sets current_player_real only at node creation and
# increments it per pick; its init() no-ops for singleplayer, so the counter
# never resets. The char-select node persists across matches — so on returning
# to the menu it stays stuck past the cap and our guard below then blocks EVERY
# pick (frozen selection). init() is MH's per-session entry point, so reset the
# counter here so re-entry always starts clean at P1.
func init(singleplayer = true):
	.init(singleplayer)
	if singleplayer:
		current_player_real = current_player
		viewing_character = 1

func _on_button_pressed(button):
	if singleplayer and current_player_real > _coop_max_players():
		return
	._on_button_pressed(button)

func buffer_select(button):
	if singleplayer and current_player_real > _coop_max_players():
		return
	.buffer_select(button)

# Vanilla bug we inherit by extending this script: CharacterSelect.tscn wires
# visibility_changed to this method, but no script in the chain defines it, so
# every menu entry logs "Method not found". Dead connection; give it a landing.
func _on_CharacterSelect_visibility_changed():
	pass
