import sys, struct
from minidump.minidumpfile import MinidumpFile

DMP = sys.argv[1]
mf = MinidumpFile.parse(DMP)
reader = mf.get_reader()

exc = mf.exception.exception_records[0]
er = exc.ExceptionRecord
code = er.ExceptionCode
code_i = getattr(code, "value", code)
print("ExceptionCode:", code, hex(code_i) if isinstance(code_i, int) else code_i)
print("ExceptionAddress:", hex(er.ExceptionAddress))
print("ThreadId:", exc.ThreadId)
print("NumberParameters:", er.NumberParameters)
print("ExceptionInformation:", [hex(x) for x in er.ExceptionInformation])
# param[0]: 0=read 1=write 8=DEP ; param[1] = faulting address
if er.NumberParameters >= 2:
    kind = {0: "READ", 1: "WRITE", 8: "EXECUTE"}.get(er.ExceptionInformation[0], er.ExceptionInformation[0])
    print(f">>> ACCESS VIOLATION {kind} at address {hex(er.ExceptionInformation[1])}")

base = None
for m in mf.modules.modules:
    if "YourOnlyMove" in m.name:
        base = m.baseaddress
        print("exe base:", hex(base), "size", hex(m.size))
print("RIP rva:", hex(er.ExceptionAddress - base) if base else "?")

ctx = None
for t in mf.threads.threads:
    if t.ThreadId == exc.ThreadId:
        ctx = t.ContextObject
        break
print("\ncontext type:", type(ctx).__name__)
if ctx is None:
    print("NO CONTEXT — dumping thread ids:", [hex(t.ThreadId) for t in mf.threads.threads])
    sys.exit(0)

names = [n for n in dir(ctx) if n[:1].isupper() and isinstance(getattr(ctx, n, None), int)]
regs = {}
for n in ["Rax","Rbx","Rcx","Rdx","Rsi","Rdi","Rbp","Rsp","R8","R9","R10","R11","R12","R13","R14","R15","Rip"]:
    v = getattr(ctx, n, None)
    if v is None:
        continue
    regs[n] = v
    tag = ""
    if base and base <= v < base + 0x5000000:
        tag = f"  exe+{v-base:#x}"
    print(f"{n} = {v:#018x}{tag}")
print("other int fields:", [n for n in names if n not in regs][:20])
