extends "res://mechanics/Hitbox.gd"

# `host` is assigned by ObjectState.setup_hitboxes() from the state's own host.
# When it ends up null, every one of the ~15 methods in this class that touches
# `host` becomes a hard crash — in this Godot build a method call on null is not
# a script error, it kills the process — and MultiHustle's own Hitbox.hit
# override adds one more unguarded `host.is_in_group("Fighter")`.
#
# Vanilla game.gd calls hitbox.hit() directly in six places that never pass
# through MH_wrapped_hit, which is exactly why the guard put there never fired
# once across three sessions while the crashes kept coming.
#
# Repair rather than guard each method: a Hitbox is a child of the state that
# owns it, and that state knows the real host, so put the correct value back and
# everything downstream just works. Only if nothing can be recovered do we skip.

var _coop_warned = false

func _coop_ensure_host():
	if is_instance_valid(host):
		return true
	var node = get_parent()
	while is_instance_valid(node):
		var owner_of_state = node.get("host")
		if owner_of_state != null and is_instance_valid(owner_of_state):
			host = owner_of_state
			if not _coop_warned:
				_coop_warned = true
				print("EnemyLocalCoop: hitbox '", name, "' had a null host — recovered '",
					owner_of_state.get("obj_name"), "' from the tree (this used to crash the game)")
			return true
		node = node.get_parent()
	if not _coop_warned:
		_coop_warned = true
		print("EnemyLocalCoop: hitbox '", name, "' has a null host and none could be recovered — skipped")
	return false

func hit(obj):
	if not _coop_ensure_host():
		return
	return .hit(obj)

func activate():
	if not _coop_ensure_host():
		return
	.activate()

func tick():
	if not _coop_ensure_host():
		return
	.tick()

func is_projectile():
	if not _coop_ensure_host():
		return true      # no host to be a Fighter
	return .is_projectile()

func is_counter_hit():
	if not _coop_ensure_host():
		return false
	return .is_counter_hit()

func spawn_whiff_particle():
	if not _coop_ensure_host():
		return
	.spawn_whiff_particle()

func spawn_particle(particle, obj, dir):
	if not _coop_ensure_host():
		return
	.spawn_particle(particle, obj, dir)
