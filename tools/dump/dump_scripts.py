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

def u32(a):
    b = rd(a, 4)
    return struct.unpack("<I", b)[0] if b else None

def gstring_from_buf(p):
    """p = pointer to the character buffer of a Godot String (size at p-4)."""
    if not p or p < 0x10000:
        return None
    size = u32(p - 4)
    if not size or size > 300:
        return None
    b = rd(p, size * 2)
    if not b:
        return None
    try:
        s = b.decode("utf-16-le").rstrip("\x00")
    except Exception:
        return None
    if s and all(0x20 <= ord(c) < 0x7f for c in s):
        return s
    return None

INTEREST = ("res://", ".gd", ".tscn")
hits = {}

def note(where, s):
    if any(k in s for k in INTEREST) and s not in hits:
        hits[s] = where

rsp = ctx.Rsp
print("scanning stack for script paths (this reads a lot of memory)...")
for i in range(0, 0x20000, 8):
    v = q(rsp + i)
    if not v or v < 0x10000:
        continue
    # v is the char buffer itself
    s = gstring_from_buf(v)
    if s:
        note(f"rsp+{i:#x} buf", s)
        continue
    # v points to a String object (which holds the buffer pointer)
    s = gstring_from_buf(q(v) or 0)
    if s:
        note(f"rsp+{i:#x} String*", s)
        continue
    # v points to an object; scan its first 0x120 bytes for String members
    for off in range(0, 0x120, 8):
        s = gstring_from_buf(q(v + off) or 0)
        if s:
            note(f"rsp+{i:#x} obj+{off:#x}", s)

print("\n" + "=" * 70)
print("SCRIPT PATHS / RESOURCES IN FLIGHT ON THE CRASHING THREAD")
print("=" * 70)
for s, where in sorted(hits.items(), key=lambda kv: kv[1]):
    print(f"  [{where}]  {s}")
if not hits:
    print("  (none found)")
