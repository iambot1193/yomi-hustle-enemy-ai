# tools/

Ferramentas de desenvolvimento. Nada daqui vai no zip do mod: o `deploy.ps1` empacota só `mods/EnemyAI/`.
Todo comando roda da raiz do repositório.

| Pasta | O que tem | Comando mais usado |
|---|---|---|
| `build/` | deploy do mod (gdcheck + zip + cópia pro jogo), lista de mods desligados | `powershell -File tools/build/deploy.ps1 EnemyAI` |
| `batch/` | partidas sem interface em paralelo e varredura golpe por golpe | `python tools/batch/run_batch.py tools/batch/queues/<fila>.json --jobs 6` |
| `batch/queues/` | filas de partidas (JSON) dos lotes já rodados | `python tools/batch/make_queue.py ab --seeds 10 --out tools/batch/queues/q.json` |
| `batch/logs/` | saída de texto dos lotes (local, fora do git) | |
| `batch/out/` | resultado de cada lote/varredura (local, fora do git) | |
| `analysis/` | relatórios sobre `batch/out/` e `observer/` (uso de kit, A/B, valor, tempo) | `python tools/analysis/move_usage.py tools/batch/out/<lote> md` |
| `dump/` | crash: pilha GDScript do dump, método chamado em null; ler o `.pck` do jogo | `python tools/dump/dump_gdstack.py <arquivo.dmp>` |
| `tests/` | testes Python que leem o código do mod (sem abrir o jogo) | `for t in tools/tests/test_*.py; do python $t; done` |
| `media/` | gravar partida em GIF/MP4, gráficos do README | `python tools/media/record.py <fila> saida.mp4` |

## Varredura golpe por golpe (`batch/sweep.py`)

Testa todo golpe visível de cada personagem em 8 posições (chão/ar, 10-120 px), no ghost reaproveitado igual à IA.
Crash vira `CRASH <char> #<i> <golpe> (<pos>)` e a varredura continua do golpe seguinte.

```
python tools/batch/sweep.py                       # os 18 do ROSTER, 10 jogos
python tools/batch/sweep.py Alonso --pos chao10   # um personagem, uma posição
python tools/batch/sweep.py Alonso --real         # mesma coisa na partida real, sem ghost
```

Crasha só no ghost = cópia do ghost diferente do jogo (nosso, ver `docs/ESTADO_ATUAL.md` §89.4).
Crasha também com `--real` = bug do mod do personagem (anota e tira do lote).

## Antes de publicar na Workshop

1. `python tools/tests/test_clientside.py` e a suíte toda
2. `python tools/batch/sweep.py` (0 crash)
3. um lote de partidas de IA com personagens de mod
