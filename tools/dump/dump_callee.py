"""Extrai o NOME do metodo que estava sendo chamado no crash.

O fault e sempre em Variant::call_ptr, no caminho "metodo nao encontrado":
    Map<StringName, FuncData>::Element *E = type_funcs[type].functions.find(p_method);
    // o `if (!E) return;` do Godot 3 esta dentro de #ifdef DEBUG_ENABLED,
    // entao no build de release ele NAO existe e o codigo faz E->get() direto
    _VariantCall::FuncData &funcdata = E->get();   <-- cmp edi, [rbx+0x38], rbx=NULL

Convencao de chamada (do prologo em 0x1ba68b0):
    rcx=this(Variant)  rdx=p_method  r8=p_args  r9d=p_argcount
    movsxd rdi,r9d / mov r10,r8 / mov r8,rdx / mov r9,rcx
  => no momento do fault: R8=&StringName(metodo), R9=&Variant(base), R10=p_args
"""
import sys
from minidump.minidumpfile import MinidumpFile

VARIANT_TYPES = [
    "NIL", "BOOL", "INT", "REAL", "STRING", "VECTOR2", "RECT2", "VECTOR3",
    "TRANSFORM2D", "PLANE", "QUAT", "AABB", "BASIS", "TRANSFORM", "COLOR",
    "NODE_PATH", "_RID", "OBJECT", "DICTIONARY", "ARRAY", "POOL_BYTE_ARRAY",
    "POOL_INT_ARRAY", "POOL_REAL_ARRAY", "POOL_STRING_ARRAY",
    "POOL_VECTOR2_ARRAY", "POOL_VECTOR3_ARRAY", "POOL_COLOR_ARRAY",
]

mf = MinidumpFile.parse(sys.argv[1])
rd = mf.get_reader()


def rd_bytes(addr, size):
    try:
        return rd.read(addr, size)
    except Exception:
        return None


def rd_u64(addr):
    b = rd_bytes(addr, 8)
    return int.from_bytes(b, "little") if b else None


def rd_u32(addr):
    b = rd_bytes(addr, 4)
    return int.from_bytes(b, "little") if b else None


def godot_string(cowdata_ptr):
    """String do Godot 3 = CowData<wchar_t>*; size em [ptr-4], dados em [ptr]."""
    if not cowdata_ptr:
        return None
    n = rd_u32(cowdata_ptr - 4)
    if not n or n > 512:
        return None
    raw = rd_bytes(cowdata_ptr, n * 2)
    if not raw:
        return None
    return raw.decode("utf-16-le", "replace").rstrip("\x00")


def cstring(ptr, maxlen=128):
    if not ptr:
        return None
    b = rd_bytes(ptr, maxlen)
    if not b:
        return None
    b = b.split(b"\x00")[0]
    try:
        return b.decode("utf-8")
    except Exception:
        return None


def stringname(sn_ptr):
    """StringName = { _Data *_data }. _Data: +0x08 cname(char*), +0x10 name(String)."""
    data = rd_u64(sn_ptr)
    if not data:
        return "<_data nulo>"
    return (cstring(rd_u64(data + 0x08))
            or godot_string(rd_u64(data + 0x10))
            or "<ilegivel>")


exc = mf.exception.exception_records[0]
ctx = next(t.ContextObject for t in mf.threads.threads if t.ThreadId == exc.ThreadId)

argc = ctx.Rdi
print("metodo chamado :", stringname(ctx.R8))
print("argumentos     :", argc)

base_t = rd_u32(ctx.R9)
name = VARIANT_TYPES[base_t] if base_t is not None and base_t < len(VARIANT_TYPES) else base_t
print("tipo da base   :", name, "  <-- chamar metodo neste tipo e o que crasha")

for i in range(min(argc, 8)):
    p = rd_u64(ctx.R10 + i * 8)
    if not p:
        continue
    t = rd_u32(p)
    tn = VARIANT_TYPES[t] if t is not None and t < len(VARIANT_TYPES) else t
    extra = ""
    if tn == "STRING":
        extra = " = " + repr(godot_string(rd_u64(p + 8)))
    elif tn in ("INT", "BOOL"):
        extra = " = " + str(rd_u64(p + 8))
    print(f"  arg[{i}]      : {tn}{extra}")
