"""Prova da copia do ghost nas lutas ja gravadas (tools/batch/out/*/*/luta.replay), sem IA: ~1 min por luta.

  python tools/batch/fid_replays.py [--jobs 3] [--max 20] [--char Wizard]     # --max 99: todos os pares

Uma luta por par de personagens, a de mais jogadas; primeiro as que trazem personagem ainda nao visto. Em
cada turno o ghost joga o que os dois jogaram na gravacao e tem que terminar igual ao jogo (opcao `fid`), e a copia
e conferida campo a campo (`copy_audit`; 1 turno em 10 escondeu 5 defeitos que todo turno mostrou, §98).
Divergiu: a mesma luta com "fid": 9999, "fid_audit": <tick> diz, tick a tick, o primeiro campo diferente."""
import argparse, glob, json, os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def pick(fights, top, char=None):
    """fights = [(tamanho, caminho, p1, p2)] -> a maior de cada par; personagem novo primeiro, depois tamanho."""
    best = {}
    for f in sorted(fights, reverse=True):
        if char in (None, f[2], f[3]):
            best.setdefault(tuple(sorted(f[2:4])), f)
    left, seen, out = list(best.values()), set(), []
    while left and len(out) < top:
        f = max(left, key=lambda f: (len(set(f[2:4]) - seen), f[0]))
        left.remove(f)
        seen.update(f[2:4])
        out.append(f)
    return out


def recorded():
    for p in glob.glob(os.path.join(HERE, "out", "*", "*", "luta.replay")):
        try:
            b = json.load(open(os.path.join(os.path.dirname(p), "batch.json"), encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if b["p1"] != "?" and "probe" not in b.get("opts", {}):
            yield os.path.getsize(p), p.replace("\\", "/"), b["p1"], b["p2"]


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("--jobs", type=int, default=3)
    a.add_argument("--max", type=int, default=20)
    a.add_argument("--char")
    a = a.parse_args()
    q = [{"p1": p1, "p2": p2, "variant": "fid", "replay": p, "fid": 1, "copy_audit": 1} for _s, p, p1, p2 in pick(recorded(), a.max, a.char)]
    if not q:
        sys.exit("nenhuma luta gravada: rode queues/queue_fid.json primeiro")
    path = os.path.join(tempfile.mkdtemp(), "fid.json")
    json.dump({"matches": q}, open(path, "w"))
    print(len(q), "lutas gravadas", flush=True)
    out = subprocess.run([sys.executable, "-u", os.path.join(HERE, "run_batch.py"), path, "--jobs", str(a.jobs), "--procdump", "never"],
                         stdout=subprocess.PIPE, universal_newlines=True).stdout
    print("\n".join(l for l in out.splitlines() if re.search(r"crash|hang|timeout|BATCH", l)))
    run = re.search(r"BATCH START (.+?) \d+ confrontos", out).group(1)
    subprocess.run([sys.executable, os.path.join(HERE, "..", "analysis", "copy_report.py"), run])
