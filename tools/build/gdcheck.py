import sys, re, io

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
