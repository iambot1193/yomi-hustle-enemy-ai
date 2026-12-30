"""Poe o codigo atual do EnemyAI numa COPIA do jogo, sem tocar no instalado: stage.py <pasta da copia>
Depois: YOMI_GAME_DIR=<pasta> python tools/batch/run_batch.py <fila> --concurrent"""
import glob
import os
import sys
import zipfile

from run_batch import ROOT, STEAM_GAME

dst = os.path.join(sys.argv[1], "mods", "EnemyAI.zip")
assert not os.path.abspath(dst).lower().startswith(STEAM_GAME.lower()), "essa pasta e o jogo instalado: use deploy.ps1"
new = {"EnemyAI/" + os.path.basename(f): open(f, "rb").read() for f in glob.glob(os.path.join(ROOT, "mods", "EnemyAI", "*.gd"))}
old = zipfile.ZipFile(os.path.join(STEAM_GAME, "mods", "EnemyAI.zip"))
with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as z:
    for n in old.namelist():
        if n not in new:
            z.writestr(n, old.read(n))
    for n, b in new.items():
        z.writestr(n, b)
print("OK", len(new), "scripts ->", dst)
