import sys, struct
from minidump.minidumpfile import MinidumpFile

DMP = sys.argv[1]
mf = MinidumpFile.parse(DMP)
reader = mf.get_reader()
exc = mf.exception.exception_records[0]
ctx = None
for t in mf.threads.threads:
    if t.ThreadId == exc.ThreadId:
        ctx = t.ContextObject

def rd(a, n):
    try:
        return reader.read(a, n)
    except Exception:
        return None

def q(a):
    b = rd(a, 8)
    return struct.unpack("<Q", b)[0] if b else None

def cname(p):
    """StringName::_Data at p -> its cname char* at p+8."""
    if not p or p < 0x10000:
        return None
    s = q(p + 8)
    if not s or s < 0x10000:
        return None
    b = rd(s, 64)
    if not b:
        return None
    raw = b.split(b"\x00")[0]
    if not (2 <= len(raw) <= 48):
        return None
    try:
        t = raw.decode("ascii")
    except Exception:
        return None
    if all(c.isalnum() or c == "_" for c in t):
        return t
    return None

# Identifiers we care about: the GDScript functions in the suspected paths.
SUSPECTS = {
    # BaseChar sites that resolve a host by name
    "emit_hit_by_signal", "increment_opponent_combo", "launched_by",
    "can_counter_hitbox", "block_hitbox", "_is_self_hit", "apply_hitlag",
    "hit_by", "counter_hitbox",
    # Hitbox methods that dereference `host` directly
    "hit", "activate", "is_counter_hit", "spawn_particle", "spawn_whiff_particle",
    "update_position", "to_data", "deactivate", "is_projectile",
    # our own guards — if these appear, the extension IS live
    "_coop_patch_host", "_coop_is_friendly_fire", "_coop_unpatch_host",
    # dispatchers
    "MH_wrapped_hit", "apply_hitboxes", "apply_hitboxes_internal",
    "apply_hitboxes_objects", "simulate_one_tick", "tick", "_release",
}

rsp = ctx.Rsp
found = {}
order = []
for i in range(0, 0x20000, 8):
    v = q(rsp + i)
    if not v or v < 0x10000:
        continue
    # v as StringName::_Data
    n = cname(v)
    if n:
        if n not in found:
            found[n] = i
            order.append((i, n, "direct"))
        continue
    # v as an object: scan its head for StringName._Data pointers
    for off in range(0, 0x100, 8):
        n2 = cname(q(v + off) or 0)
        if n2 and n2 not in found:
            found[n2] = i
            order.append((i, n2, "obj+%#x" % off))

print("=" * 70)
print("IDENTIFIERS ON THE CRASHING STACK (nearest frame first)")
print("=" * 70)
hits = [(o, n, k) for (o, n, k) in order if n in SUSPECTS]
for off, n, kind in sorted(hits):
    print(f"  rsp+{off:#07x}  {n}   [{kind}]")
if not hits:
    print("  (none of the suspect names found)")

print()
print("first 60 identifiers of any kind, by stack proximity:")
for off, n, kind in sorted(order)[:60]:
    print(f"  rsp+{off:#07x}  {n}")
