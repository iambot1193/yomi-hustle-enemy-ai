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
EXE_BASE = None
for m in mf.modules.modules:
    if "YourOnlyMove" in m.name:
        EXE_BASE = m.baseaddress
        EXE_SIZE = m.size

def rd(addr, n):
    try:
        return reader.read(addr, n)
    except Exception:
        return None

def q(addr):
    b = rd(addr, 8)
    return struct.unpack("<Q", b)[0] if b else None

def u32(addr):
    b = rd(addr, 4)
    return struct.unpack("<I", b)[0] if b else None

def cstr(addr, maxlen=200):
    b = rd(addr, maxlen)
    if not b:
        return None
    s = b.split(b"\x00")[0]
    if len(s) < 2:
        return None
    try:
        t = s.decode("utf-8")
    except Exception:
        return None
    return t if all(31 < ord(c) < 127 for c in t) else None

def godot_string(ptr_holder):
    """ptr_holder = address of the String object (which holds one pointer)."""
    p = q(ptr_holder)
    if not p:
        return None
    size = u32(p - 4)
    if not size or size > 500:
        return None
    for width, enc in ((2, "utf-16-le"), (4, "utf-32-le")):
        b = rd(p, (size) * width)
        if not b:
            continue
        try:
            s = b.decode(enc).rstrip("\x00")
        except Exception:
            continue
        if s and all(ord(c) < 0x3000 for c in s):
            return s
    return None

print("=" * 70)
print("WHAT METHOD WAS BEING CALLED")
print("=" * 70)
r8 = ctx.R8
print("R8 (&p_method) =", hex(r8))
sn_data = q(r8)
print("StringName::_data =", hex(sn_data) if sn_data else None)
if sn_data:
    for off in (0x00, 0x08, 0x10, 0x18, 0x20, 0x28):
        val = q(sn_data + off)
        if not val:
            continue
        c = cstr(val)
        s = godot_string(sn_data + off)
        if c:
            print(f"  _data+{off:#04x} -> cname: {c!r}")
        if s:
            print(f"  _data+{off:#04x} -> String: {s!r}")

print()
print("=" * 70)
print("ARGUMENTS (rdi = argcount)")
print("=" * 70)
print("argcount =", ctx.Rdi)
# find p_args: was r10 = 3rd arg originally; r9/r10 shuffled. probe several
for name in ("R9", "R10", "R11", "R15", "Rdx"):
    v = getattr(ctx, name)
    p0 = q(v)
    if not p0:
        continue
    t = u32(p0)
    if t is not None and t <= 27:
        print(f"  {name} -> args[0]={hex(p0)} Variant.type={t}")

print()
print("=" * 70)
print("STACK: strings & script paths (who called it)")
print("=" * 70)
rsp = ctx.Rsp
seen = set()
hits = []
for i in range(0, 0x8000, 8):
    v = q(rsp + i)
    if not v or v in seen:
        continue
    seen.add(v)
    # direct c-string
    c = cstr(v)
    if c and ("res://" in c or c.endswith(".gd") or "::" in c):
        hits.append((i, "cstr", c))
        continue
    # godot String held at that address
    s = godot_string(rsp + i)
    if s and ("res://" in s or ".gd" in s or s.isidentifier()):
        hits.append((i, "String", s))
for off, kind, s in hits[:60]:
    print(f"  rsp+{off:#06x} [{kind}] {s!r}")

print()
print("=" * 70)
print("STACK: return addresses into exe")
print("=" * 70)
n = 0
for i in range(0, 0x3000, 8):
    v = q(rsp + i)
    if v and EXE_BASE <= v < EXE_BASE + EXE_SIZE:
        print(f"  rsp+{i:#06x}: exe+{v - EXE_BASE:#x}")
        n += 1
        if n > 30:
            break
