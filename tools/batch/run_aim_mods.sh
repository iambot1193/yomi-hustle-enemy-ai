#!/bin/bash
# Liga Beast e Yharim so durante o lote; Diavolo/Sans/Undyne/Chara ja estavam ligados (2026-12-08).
W="/d/Steam/steamapps/workshop/content/2212330"
B="$W/3457775486/_NewOldBeast.zip"; Y="$W/3417828396/Yharim(21126v1.4.0).zip"
restore(){ [ -f "$B" ] && mv -n "$B" "$B.off"; [ -f "$Y" ] && mv -n "$Y" "$Y.off"; ls "$W/3457775486" "$W/3417828396"; }
until grep -q "BATCH DONE\|exited with code" "$1"; do sleep 10; done
sleep 8
cd "/d/dev/yomi hustle" && powershell -NoProfile -File tools/build/deploy.ps1 EnemyAI 2>&1 | tail -n 3
trap restore EXIT
mv -n "$B.off" "$B"; mv -n "$Y.off" "$Y"
cd tools/batch && python run_batch.py queues/queue_aim_mods.json --jobs 4 --procdump never
