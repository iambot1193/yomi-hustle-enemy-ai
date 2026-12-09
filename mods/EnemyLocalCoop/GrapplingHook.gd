extends "res://characters/stickman/projectiles/grappling_hook.gd"

# Both full dumps (260721_112430, _113340) died on NIL.update_data() executing
# inside BaseObj.obj_local_pos/obj_local_center with the grappling hook as
# `self` — some caller hands NIL in (the typed `obj: BaseObj` accepts null) and
# the body's obj.update_data() is a native process kill, not a script error.
# Extending BaseObj itself to guard the funnel deadlocks the mod loader (its
# signatures name its own class_name, so taking over the path loops the load),
# so the guard lives on the one object both dumps name. Fallback {0,0} = "the
# object is where I am": homing/lock math reads that as no pull.
# is_instance_valid also swallows freed objects, which would otherwise abort
# the caller with a script error.
# Decisive probe: update_rotation runs every tick a hook is out. If this never
# prints while a hook is on screen, our extension is NOT in the hook's chain —
# which would explain why guards added here silently do nothing (the long-open
# "extensions absent on Stickman" question in ESTADO_ATUAL).
var _coop_probed = false
func update_rotation():
	if not _coop_probed:
		_coop_probed = true
		print("EnemyLocalCoop: hook extension IS live (obj '", obj_name, "')")
	.update_rotation()

func obj_local_pos(obj):
	if not is_instance_valid(obj):
		print("EnemyLocalCoop: hook obj_local_pos(", obj, ") — guarded")
		return {"x": "0", "y": "0"}
	return .obj_local_pos(obj)

func obj_local_center(obj):
	if not is_instance_valid(obj):
		print("EnemyLocalCoop: hook obj_local_center(", obj, ") — guarded")
		return {"x": "0", "y": "0"}
	return .obj_local_center(obj)
