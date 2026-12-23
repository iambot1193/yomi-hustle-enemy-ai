import sys, re, io

# So existe no Godot 4. No release do YOMI (Godot 3.5), metodo inexistente em Array, Dictionary ou String
# nao da erro: mata o processo. `last_x_states()` do vanilla cai nisso (chama Array.reverse()).
GODOT4 = re.compile(r"\.(reverse|filter|map|reduce|any|all|is_empty|pick_random|merged|get_or_add|last_x_states)\(")

problems = 0
for path in sys.argv[1:]:
    with io.open(path, encoding="utf-8") as f:
        lines = f.read().split("\n")
    depth = 0
    for i, line in enumerate(lines, 1):
        # indentation must be tabs only
        indent = re.match(r"^[ \t]*", line).group(0)
        if " " in indent:
            print(f"{path}:{i}: SPACE INDENT: {line[:70]!r}")
            problems += 1
        # strip strings and comments before counting brackets
        s = re.sub(r'"(\\.|[^"\\])*"', '""', line)
        s = re.sub(r"'(\\.|[^'\\])*'", "''", s)
        s = s.split("#")[0]
        if GODOT4.search(s):
            print(f"{path}:{i}: KILLS THE GAME, no such method in Godot 3: {line.strip()[:70]!r}")
            problems += 1
        depth += s.count("(") - s.count(")") + s.count("[") - s.count("]") + s.count("{") - s.count("}")
        if depth < 0:
            print(f"{path}:{i}: UNBALANCED (extra closer): {line[:70]!r}")
            problems += 1
            depth = 0
    if depth != 0:
        print(f"{path}: FILE ENDS WITH UNCLOSED BRACKETS (depth {depth})")
        problems += 1

    # structural: every func line at col0, and body indented
    for i, line in enumerate(lines, 1):
        if re.match(r"^func\s+\w+", line):
            if not line.rstrip().endswith(":") and "->" not in line:
                print(f"{path}:{i}: func line missing colon: {line[:70]!r}")
                problems += 1
            # next non-blank, non-comment line must be indented
            for nxt in lines[i:]:
                if nxt.strip() == "" or nxt.strip().startswith("#"):
                    continue
                if not nxt.startswith("\t"):
                    print(f"{path}:{i}: func body not indented, next: {nxt[:60]!r}")
                    problems += 1
                break
print("PROBLEMS:", problems)
sys.exit(1 if problems else 0)  # deploy.ps1 para no exit != 0
