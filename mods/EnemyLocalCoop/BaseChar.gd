extends "res://characters/BaseChar.gd"

# Friendly-fire guard at the LAST funnel.
#
# The guards in game.gd sit on the hit DISPATCH paths (MH_wrapped_hit,
# apply_hitboxes_internal, consume_throw_by) and each one only covers the path it
# names — which is how P1 was still landing hits on P3. Throws are applied by the
# state machine rather than by hitbox resolution, and custom characters can apply
# damage their own way, so guarding dispatchers is an endless game of whack-a-mole.
#
# hit_by() is where a hit actually lands on a fighter: melee, projectile, throw
# and custom-character damage all end here, whatever route they took. HitboxData
# carries the attacker's player index (HitboxData.gd:90, `id = state.host.id`),
# so the check needs nothing but the hitbox and self.
#
# This script is installed for EVERY match, including plain 1v1 ones, so it stays
# inert unless a coop match published its team map — and even a stale map is
# harmless, since ids 1 and 3 never coexist outside coop.

var _coop_ff_seen = {}
var _coop_patch_seen = {}

# ============================================================================
# Crash guard: a hitbox whose host name no longer resolves
# ============================================================================
# A Hitbox's DATA stores its host as a NAME, and BaseChar resolves it with a
# completely unguarded `var host = objs_map[hitbox.host]` in six places, each
# followed immediately by `host.is_in_group("Fighter")`. When the name is not in
# the map the lookup yields null, and a method call on null is a hard crash in
# this Godot build — not a script error. Four separate crash dumps, all of them
# this exact call.
#
# Two attempts at keeping objs_map complete (never clearing it, re-registering
# disabled objects, restoring names vanilla erases) did NOT stop it, so stop
# chasing the data and make the dereference itself impossible to fault: if the
# name does not resolve, drop a stand-in in the map for the duration of the call
# and take it out afterwards. The base functions then run normally.
#
# The stand-in is the attacking fighter (fighters are always in the map, keyed
# "P<id>", and HitboxData carries the attacker id). That makes the base treat
# the hit as melee rather than as a projectile, which very slightly misprices
# combo scaling — in a case that until now killed the process.
func _coop_patch_host(hitbox):
	if hitbox == null:
		return null
	var hname = hitbox.get("host")
	if not (hname is String):
		return null
	# a FREED object under the key is fine: Godot 3.5 tracks deleted objects and
	# turns that into a script error. Only missing/null is fatal.
	if objs_map.has(hname) and objs_map[hname] != null:
		return null
	var stand_in = self
	var attacker_id = hitbox.get("id")
	if attacker_id != null:
		var key = "P" + str(attacker_id)
		if objs_map.has(key) and is_instance_valid(objs_map[key]):
			stand_in = objs_map[key]
	objs_map[hname] = stand_in
	if not _coop_patch_seen.has(hname):
		_coop_patch_seen[hname] = true
		print("EnemyLocalCoop: hitbox host '", hname, "' not in objs_map — patched for this hit (this used to crash the game)")
	return hname

func _coop_unpatch_host(key):
	if key != null:
		objs_map.erase(key)

func emit_hit_by_signal(hitbox):
	var k = _coop_patch_host(hitbox)
	.emit_hit_by_signal(hitbox)
	_coop_unpatch_host(k)

func increment_opponent_combo(hitbox):
	var k = _coop_patch_host(hitbox)
	.increment_opponent_combo(hitbox)
	_coop_unpatch_host(k)

func launched_by(hitbox):
	var k = _coop_patch_host(hitbox)
	.launched_by(hitbox)
	_coop_unpatch_host(k)

func can_counter_hitbox(hitbox):
	var k = _coop_patch_host(hitbox)
	var result = .can_counter_hitbox(hitbox)
	_coop_unpatch_host(k)
	return result

func block_hitbox(hitbox, force_parry = false, force_block = false, ignore_guard_break = false, autoblock_armor = false):
	var k = _coop_patch_host(hitbox)
	var result = .block_hitbox(hitbox, force_parry, force_block, ignore_guard_break, autoblock_armor)
	_coop_unpatch_host(k)
	return result

func _is_self_hit(hitbox) -> bool:
	var k = _coop_patch_host(hitbox)
	var result = ._is_self_hit(hitbox)
	_coop_unpatch_host(k)
	return result

func hit_by(hitbox, force_hit = false):
	if _coop_is_friendly_fire(hitbox):
		return
	# patch at the outermost entry point too, so anything hit_by calls into —
	# including helpers and custom-character code we never overrode — sees a
	# resolvable host name
	var k = _coop_patch_host(hitbox)
	.hit_by(hitbox, force_hit)
	_coop_unpatch_host(k)

func _coop_is_friendly_fire(hitbox):
	if hitbox == null or not Global.has_meta("coop_teams"):
		return false
	var teams = Global.get_meta("coop_teams")
	var attacker = hitbox.get("id")
	if attacker == null or attacker == id:
		return false
	if not teams.has(attacker) or not teams.has(id):
		return false
	if teams[attacker] != teams[id]:
		return false
	# once per hitbox name ("<obj>_HB_<i>"), so the log names the path that got
	# through without flooding it
	var key = str(hitbox.get("name"))
	if not _coop_ff_seen.has(key):
		_coop_ff_seen[key] = true
		print("EnemyLocalCoop: blocked friendly fire P", attacker, " -> P", id, " via '", key, "'")
	return true
