"""Abre uma luta 2v2 so de IA com MultiHustle + EnemyLocalCoop, em perfil isolado, e mostra o log.

uso: python tools/batch/run_coop.py [--chars Ninja,Cowboy,Wizard,Robot] [--secs 60]

O MultiHustle 0.6.3 nao compila no jogo de dezembro/2026 (PATCH abaixo). O teste usa uma copia corrigida em mods/, sem
tocar no zip da Workshop, e instala o EnemyLocalCoop; os dois saem no fim.
"""
import argparse, os, re, shutil, subprocess, sys, time, zipfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_batch as rb

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MH = os.path.join(rb.GAME_DIR, "..", "..", "workshop", "content", "2212330", "2974289284", "MultiHustle.zip")
MH_TEST = os.path.join(rb.GAME_DIR, "mods", "MultiHustle.zip")
COOP = os.path.join(rb.GAME_DIR, "mods", "EnemyLocalCoop.zip")
# (arquivo, trecho, troca) sobre o zip da Workshop
PATCH = [
    ("MultiHustle/game.gd", 'extends "res://game.gd"\n', 'extends "res://game.gd"\nvar ghost_time = 0.0\n'),  # sumiu do jogo
]
SHOW = re.compile(r"EnemyLocalCoop|MultiHustle|SCRIPT ERROR|Parse Error|Invalid|Failed|AI \d|HP|game over", re.I)


def patched_mh(dst):
    src = MH if os.path.exists(MH) else MH + ".off"
    left = list(PATCH)
    with zipfile.ZipFile(src) as zi, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zo:
        for n in zi.namelist():
            b = zi.read(n)
            for p in [p for p in PATCH if p[0] == n]:
                t = b.decode("utf-8").replace("\r\n", "\n")
                assert t.count(p[1]) == 1, "patch nao casa: %s %r" % (n, p[1][:60])
                b = t.replace(p[1], p[2]).encode("utf-8")
                left.remove(p)
            zo.writestr(n, b)
    assert not left, left


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--chars", default="Ninja,Cowboy,Wizard,Robot")
    ap.add_argument("--secs", type=int, default=60)
    a = ap.parse_args()
    assert "HUSTLE" not in subprocess.check_output("tasklist", text=True, errors="replace"), "feche o jogo antes"
    user = os.path.join(os.environ["APPDATA"], "YourOnlyMoveIsHUSTLE")
    assert not os.path.exists(MH), "MultiHustle da Workshop ligado: renomeie para .zip.off"
    rb.light_profile()
    home = os.path.dirname(rb.MODDED_JSON)
    state = os.path.join(home, "lists", "mods", "_current_state.ymhlist")
    off = rb.read_json(state, {})["data"]["inactive"] + ["Enemy AI"]
    rb.write_json(state, {"data": {"inactive": off}})
    os.makedirs(os.path.join(home, "modoptions"), exist_ok=True)
    opt = rb.read_json(os.path.join(user, "modoptions", "_EnemyLocalCoopOptions.json"), {})
    opt.update(boss_mode=False, autoplay=True, random_ai=False)
    rb.write_json(os.path.join(home, "modoptions", "_EnemyLocalCoopOptions.json"), opt)
    had_coop = os.path.exists(COOP)
    assert not os.path.exists(MH_TEST), MH_TEST + " ja existe"
    proc = None
    try:
        patched_mh(MH_TEST)
        if had_coop:
            shutil.copy2(COOP, COOP + ".bak")
        subprocess.check_call([sys.executable, os.path.join(ROOT, "tools", "build", "zip_mod.py"),
                               os.path.join(ROOT, "mods", "EnemyLocalCoop"), COOP])
        rb.mods_on()
        proc = subprocess.Popen([rb.EXE], cwd=rb.GAME_DIR, env=dict(os.environ, YOMI_COOP=a.chars),
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        t0 = time.time()
        while proc.poll() is None and time.time() - t0 < a.secs:
            if time.time() - t0 < 25:
                rb.mods_on()
            time.sleep(1)
        print("saiu sozinho, codigo %s" % proc.returncode if proc.poll() is not None else "vivo no fim", "%.0f s" % (time.time() - t0))
    finally:
        if proc and proc.poll() is None:
            rb.kill_tree(proc.pid)
            proc.wait(timeout=60)
        time.sleep(2)  # o Windows solta o zip um pouco depois do fim do processo
        if os.path.exists(MH_TEST):
            os.remove(MH_TEST)
        if had_coop:
            os.replace(COOP + ".bak", COOP)
        elif os.path.exists(COOP):
            os.remove(COOP)
    log = os.path.join(home, "logs", "godot.log")
    print("log:", log)
    seen = {}
    for line in open(log, encoding="utf-8", errors="replace"):
        if SHOW.search(line):
            seen[line.strip()[:200]] = seen.get(line.strip()[:200], 0) + 1
    for l, n in list(seen.items())[:60]:
        print(n, l)


if __name__ == "__main__":
    main()
