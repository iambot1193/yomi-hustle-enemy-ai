import pefile, struct, sys
from capstone import Cs, CS_ARCH_X86, CS_MODE_64

EXE = r"D:\Steam\steamapps\common\YourOnlyMoveIsHUSTLE\YourOnlyMoveIsHUSTLE.exe"
FAULT_RVA = 0x1BA69BA

pe = pefile.PE(EXE, fast_load=True)
pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_EXCEPTION']])
data = pe.get_memory_mapped_image()

# find the RUNTIME_FUNCTION containing the fault RVA
func = None
for rf in pe.DIRECTORY_ENTRY_EXCEPTION:
    s, e = rf.struct.BeginAddress, rf.struct.EndAddress
    if s <= FAULT_RVA < e:
        func = (s, e)
        break
print("function bounds:", hex(func[0]), "-", hex(func[1]), "size", func[1]-func[0])

code = data[func[0]:func[1]]
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = False
base = pe.OPTIONAL_HEADER.ImageBase

def str_at_rva(rva, maxlen=80):
    try:
        raw = data[rva:rva+maxlen]
    except Exception:
        return None
    # try utf8/ascii
    out = []
    for b in raw:
        if b == 0:
            break
        if 32 <= b < 127:
            out.append(chr(b))
        else:
            return None
    s = ''.join(out)
    return s if len(s) >= 4 else None

def wstr_at_rva(rva, maxlen=160):
    try:
        raw = data[rva:rva+maxlen]
    except Exception:
        return None
    out = []
    for i in range(0, len(raw)-1, 2):
        lo, hi = raw[i], raw[i+1]
        if lo == 0 and hi == 0:
            break
        if hi == 0 and 32 <= lo < 127:
            out.append(chr(lo))
        else:
            return None
    s = ''.join(out)
    return s if len(s) >= 4 else None

lines = []
strings_found = []
for insn in md.disasm(code, func[0]):
    mark = " <<< FAULT" if insn.address == FAULT_RVA else ""
    txt = f"{hex(insn.address)}: {insn.mnemonic} {insn.op_str}{mark}"
    # find rip-relative refs
    if "rip +" in insn.op_str or "rip -" in insn.op_str:
        # compute target
        try:
            part = insn.op_str.split("rip")[1]
            sign = 1 if '+' in part else -1
            dispstr = part.split('+' if sign==1 else '-')[1].split(']')[0].strip()
            disp = int(dispstr, 16)
            target = insn.address + insn.size + sign*disp
            s = str_at_rva(target) or wstr_at_rva(target)
            if s:
                txt += f"    ; \"{s}\""
                strings_found.append((hex(insn.address), s))
        except Exception:
            pass
    lines.append(txt)

# print window around fault + all strings
fault_idx = next((i for i,l in enumerate(lines) if "FAULT" in l), None)
print(f"\n--- {len(lines)} instructions total, fault at index {fault_idx} ---\n")
if fault_idx is not None:
    for l in lines[max(0,fault_idx-25):fault_idx+15]:
        print(l)
print("\n--- strings referenced anywhere in function ---")
for a, s in strings_found:
    print(a, ":", s)

# also dump first 30 instructions (function prologue can hint at signature)
print("\n--- prologue ---")
for l in lines[:15]:
    print(l)
