#!/bin/bash
# Fila para rodar sem ninguem: espera o lote atual ($1 = saida dele) e roda os outros em sequencia.
# Imprime o buildid do jogo antes de cada lote: o Steam pode atualizar no meio (§86).
cd "/d/dev/yomi hustle/tools/batch"
until grep -q "BATCH DONE\|exited with code" "$1"; do sleep 20; done
for q in queues/queue_levels2.json queues/queue_slot100.json; do
  sleep 60
  echo "=== $q $(date +%H:%M) $(grep -o '"buildid"[^0-9]*[0-9]*' /d/Steam/steamapps/appmanifest_2212330.acf | tr -s '\t ' ' ')"
  python run_batch.py $q --jobs 6 --procdump never
done
