"""Derefs de `host` sem guarda de nulo, por funcao. uso: python hostderefs.py <Hitbox.gd extraido (pck_extract.py)>"""
import re, io, sys

PATH = sys.argv[1]
lines = io.open(PATH, encoding="utf-8").read().split("\n")

def enclosing(idx):
    for j in range(idx, -1, -1):
        m = re.match(r"^func\s+(\w+\s*\([^)]*\))", lines[j])
        if m:
            return j + 1, m.group(1)
    return None, "<top level>"

funcs = {}
for i, l in enumerate(lines):
    # any dereference of `host` that isn't already null-checked on the same line
    if re.search(r"\bhost\.", l):
        guarded = bool(re.search(r"if\s+host\b|host\s+and\b|is_instance_valid\(host\)", l))
        ln, fn = enclosing(i)
        funcs.setdefault(fn, {"line": ln, "derefs": 0, "guarded": 0})
        funcs[fn]["derefs"] += 1
        if guarded:
            funcs[fn]["guarded"] += 1

print(f"{'func':<45} {'defined':>8} {'host derefs':>12} {'guarded':>8}")
print("-" * 78)
for fn, d in sorted(funcs.items(), key=lambda kv: kv[1]["line"]):
    print(f"{fn:<45} {d['line']:>8} {d['derefs']:>12} {d['guarded']:>8}")
