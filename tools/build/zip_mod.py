import os, sys, zipfile

src, dest = sys.argv[1], sys.argv[2]
root = os.path.basename(src)
with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
    for dirpath, _dirs, files in os.walk(src):
        for name in files:
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, src).replace(os.sep, "/")
            z.write(full, root + "/" + rel)
