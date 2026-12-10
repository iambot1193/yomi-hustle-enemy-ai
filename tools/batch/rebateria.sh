cd "D:/dev/yomi hustle/tools/batch"
python run_batch.py queues/queue_rebateria.json --jobs 6 > logs/rebateria.log 2>&1
W=/d/Steam/steamapps/workshop/content/2212330/2985195104
mv $W/DiavoloChar.zip.off $W/DiavoloChar.zip
timeout 1700 python run_batch.py queues/queue_modchar.json --jobs 4 > logs/rebateria_mod.log 2>&1
mv $W/DiavoloChar.zip $W/DiavoloChar.zip.off
ls $W | grep zip
tail -3 logs/rebateria.log logs/rebateria_mod.log
