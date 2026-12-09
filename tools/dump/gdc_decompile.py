"""Godot 3.x .gdc -> readable source (token stream reconstruction).

E assim que se le o codigo do YOMI: o .pck so tem bytecode. Fluxo:

    python tools\\pck_extract.py .gdc <pasta>       # extrai os .gdc do jogo
    python tools\\gdc_decompile.py <pasta>\\game.gdc > game.gd

Sai codigo com espacos entre os tokens (nao recompila), mas nomes de funcoes,
campos e strings sao os de verdade -- e a unica fonte confiavel pra saber o que
a base oferece (get_pos, get_vel, on_action_selected, objects, current_tick...).
"""
import struct, sys
def decode_variant(b, p):
    t = struct.unpack_from("<I", b, p)[0]; p += 4
    flags = t >> 16
    t &= 0xffff
    if t == 0:   # NIL
        return None, p
    if t == 1:   # BOOL
        v = struct.unpack_from("<I", b, p)[0]; return bool(v), p + 4
    if t == 2:   # INT
        if flags & 1:
            v = struct.unpack_from("<q", b, p)[0]; return v, p + 8
        v = struct.unpack_from("<i", b, p)[0]; return v, p + 4
    if t == 3:   # REAL
        if flags & 1:
            v = struct.unpack_from("<d", b, p)[0]; return v, p + 8
        v = struct.unpack_from("<f", b, p)[0]; return v, p + 4
    if t == 4:   # STRING
        ln = struct.unpack_from("<I", b, p)[0]; p += 4
        s = b[p:p+ln].decode("utf-8", "replace")
        p += ln + ((4 - ln % 4) % 4)
        return s, p
    if t in (5, 6):  # VECTOR2 / RECT2
        n = 2 if t == 5 else 4
        v = struct.unpack_from("<%df" % n, b, p); return tuple(v), p + 4*n
    if t == 7:   # VECTOR3
        return struct.unpack_from("<3f", b, p), p + 12
    if t == 14:  # COLOR
        return struct.unpack_from("<4f", b, p), p + 16
    if t == 18:  # DICTIONARY
        n = struct.unpack_from("<I", b, p)[0] & 0x7fffffff; p += 4
        d = {}
        for _ in range(n):
            k, p = decode_variant(b, p)
            v, p = decode_variant(b, p)
            d[str(k)] = v
        return d, p
    if t == 19:  # ARRAY
        n = struct.unpack_from("<I", b, p)[0] & 0x7fffffff; p += 4
        a = []
        for _ in range(n):
            v, p = decode_variant(b, p)
            a.append(v)
        return a, p
    raise ValueError("unhandled variant type %d at %d" % (t, p))


TOKENS = """EMPTY IDENTIFIER CONSTANT SELF BUILT_IN_TYPE BUILT_IN_FUNC
in == != < <= > >= and or not + - * / % << >> = += -= *= /= %= <<= >>= &= |= ^=
& | ^ ~
if elif else for while break continue pass return match
func class class_name extends is onready tool static export setget const var as void
enum preload assert yield signal breakpoint remote sync master slave puppet
remotesync mastersync puppetsync
[ ] { } ( ) , ; . ? : $ ->
NEWLINE PI TAU _ INF NAN ERROR EOF CURSOR""".split()

BUILT_IN_TYPES = ["null","bool","int","float","String","Vector2","Rect2","Vector3",
    "Transform2D","Plane","Quat","AABB","Basis","Transform","Color","NodePath","RID",
    "Object","Dictionary","Array","PoolByteArray","PoolIntArray","PoolRealArray",
    "PoolStringArray","PoolVector2Array","PoolVector3Array","PoolColorArray"]

def load(path):
    b = open(path, "rb").read()
    assert b[:4] == b"GDSC"
    ver, id_count, const_count, line_count, tok_count = struct.unpack_from("<5I", b, 4)
    p = 24
    idents = []
    for _ in range(id_count):
        ln = struct.unpack_from("<I", b, p)[0]; p += 4
        idents.append(bytes(x ^ 0xb6 for x in b[p:p+ln]).rstrip(b"\0").decode("utf-8", "replace"))
        p += ln
    consts = []
    for _ in range(const_count):
        v, p = decode_variant(b, p)
        consts.append(v)
    p += line_count * 8  # (token index, line) pairs
    toks = []
    for _ in range(tok_count):
        if b[p] & 0x80:
            toks.append(struct.unpack_from("<I", b, p)[0] & ~0x80); p += 4
        else:
            toks.append(b[p]); p += 1
    return idents, consts, toks

def fmt_const(c):
    if isinstance(c, str):
        return '"%s"' % c
    return str(c)

def dec(path):
    idents, consts, toks = load(path)
    out = []
    line = []
    indent = 0
    for t in toks:
        kind = t & 0xff
        arg = t >> 8
        name = TOKENS[kind] if kind < len(TOKENS) else "?%d" % kind
        if name == "NEWLINE":
            out.append("\t" * indent + " ".join(line))
            line = []
            indent = arg  # the newline token carries the NEXT line's indent
        elif name == "IDENTIFIER":
            line.append(idents[arg])
        elif name == "CONSTANT":
            line.append(fmt_const(consts[arg]))
        elif name == "BUILT_IN_TYPE":
            line.append(BUILT_IN_TYPES[arg] if arg < len(BUILT_IN_TYPES) else "type%d" % arg)
        elif name == "BUILT_IN_FUNC":
            line.append("builtin%d" % arg)
        elif name == "SELF":
            line.append("self")
        elif name == "EOF":
            break
        else:
            line.append(name)
    if line:
        out.append(" ".join(line))
    return "\n".join(out)

if __name__ == "__main__":
    print(dec(sys.argv[1]))
