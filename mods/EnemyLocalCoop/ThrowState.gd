extends "res://characters/states/ThrowState.gd"

# The last unguarded is_in_group("Fighter") reachable with a null receiver:
# MultiHustle's ThrowState._release() does `host.is_in_group("Fighter")` with
# no validity check. On a NIL host that's the native crash (access violation
# reading 0x38 in Variant::call_ptr), not a script error. Our chain loads after
# MultiHustle's extension of this same path, so this runs before its code.
func _release():
	if not is_instance_valid(host):
		hit_opponents.clear()
		return
	._release()
