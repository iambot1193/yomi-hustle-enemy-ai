"""Recover the GDScript call stack from a minidump, instead of guessing it.

Every elimination round this session cost a build and a match. The dumps have
always carried the answer: Godot keeps a GDScriptFunction* for each executing
GDScript frame, and GDScriptFunction's first member is

    StringName source;      // the script path, e.g. res://obj/BaseObj.gd

A StringName is a pointer to _Data, whose String lives at +0x10 (same layout
dump_method.py already relies on to read the called method name). So: walk the
crashing thread's stack, treat each slot as a candidate GDScriptFunction*, and
keep the ones whose first field resolves to a "res://" string. Then scan a
window past that for a second StringName that looks like a function name -- that
is `name`, the function actually running.

Output is ordered by stack offset, so the innermost frames come first.
"""
import re
import sys

from minidump.minidumpfile import MinidumpFile

DMP = sys.argv[1]
mf = MinidumpFile.parse(DMP)
reader = mf.get_reader()
# jogo travado (procdump -ma <pid>) nao tem excecao: vale a primeira thread, a principal
exc = mf.exception.exception_records[0] if mf.exception else mf.threads.threads[0]

ctx = None
for t in mf.threads.threads:
    if t.ThreadId == exc.ThreadId:
        ctx = t.ContextObject
        stack_base = t.Stack.StartOfMemoryRange + t.Stack.DataSize
RSP = ctx.Rsp

NAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]{0,63}$")


def rd(addr, n):
    try:
        return reader.read(addr, n)
    except Exception:
        return None


def qword(addr):
    b = rd(addr, 8)
    return int.from_bytes(b, "little") if b else None


def gd_string(sn_ptr):
    """StringName* -> its text, via _data+0x10 (a Godot String: len at p-4)."""
    if not sn_ptr or sn_ptr < 0x10000 or sn_ptr > 0x7FFFFFFFFFFF:
        return None
    data = qword(sn_ptr)
    if not data or data < 0x10000:
        return None
    buf = qword(data + 0x10)
    if not buf or buf < 0x10000:
        return None
    ln = rd(buf - 4, 4)
    if not ln:
        return None
    n = int.from_bytes(ln, "little")
    if not (0 < n < 512):
        return None
    # Godot's CharType is wchar_t, which is 2 bytes on Windows -- these strings
    # are UTF-16, not UTF-32, and the stored length counts the null terminator.
    raw = rd(buf, n * 2)
    if not raw:
        return None
    try:
        s = raw.decode("utf-16-le").rstrip("\x00")
    except Exception:
        return None
    return s if s and s.isprintable() else None


def function_name_near(func_ptr):
    """`name` sits past `source`; scan a window and take the first plausible one."""
    for off in range(8, 0x180, 8):
        s = gd_string(func_ptr + off)
        if s and NAME_RE.match(s):
            return s, off
    return None, None


def main():
    print("=" * 72)
    print("GDSCRIPT FRAMES ON THE CRASHING THREAD (innermost first)")
    print("=" * 72)
    seen = set()
    found = 0
    off = 0
    while RSP + off < stack_base and off < 0x20000:
        cand = qword(RSP + off)
        off += 8
        if not cand or cand < 0x10000:
            continue
        # `source` is not reliably at offset 0 -- a vtable pointer or a differing
        # member order shifts it -- so probe a small window instead of assuming.
        src = None
        base = None
        for pre in range(0, 0x48, 8):
            s = gd_string(cand + pre)
            if s and s.startswith("res://"):
                src, base = s, cand + pre
                break
        if src is None:
            continue
        fname, at = function_name_near(base)
        key = (src, fname)
        if key in seen:
            continue
        seen.add(key)
        found += 1
        print("  rsp+0x%-6x %s :: %s()" % (off - 8, src, fname or "<name not found>"))
    if not found:
        print("  (no GDScriptFunction candidates -- layout guess is wrong)")
    print("\nframes:", found)


if __name__ == "__main__":
    main()
