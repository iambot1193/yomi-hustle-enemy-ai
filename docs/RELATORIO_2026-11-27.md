# Relatório — rodagem sem o usuário (2026-11-27)

Pilha aprovada antes de você sair: itens 1–6 (ESTADO_ATUAL §49.5). Não mexi em score/lógica da IA,
personagem de mod, `playerdata.json` nem nas opções do mod. Detalhes técnicos estão no §49.6–49.9.

## Resumo

| # | Teste | Resultado | Decisão aplicada |
|---|---|---|---|
| 1 | Procdump ligado × desligado | Sem procdump: **0,266 × 0,543 s/tick (−51%)** | O rodador abre a 1ª tentativa sem procdump e a 2ª (depois de crash) com: `--procdump retry`, padrão |
| 2 | Prévia ghost do vanilla desligada | Tempo fora da IA **−3%** | Hipótese derrubada; `no_preview_ghost` fica como opção, não padrão |
| 3 | 6 jogos ao mesmo tempo | ms/simulação **36,0 com 6 × 37–38 com 4**: sem perda de CPU | Passou, mas foi revertido no item 4 (memória) |
| 4 | Base vanilla, 10 confrontos (6 jogos) | **Interrompido por falta de memória: 3 de 10 terminaram** | `--jobs` padrão voltou pra **4**; não reiniciei sem você |
| 5 | Onde vai o tempo da decisão | ~33% cópia do ghost, ~67% simulação + avaliação | Só proposta (abaixo) |

Partida típica agora: **~0,25 s/tick, contra ~0,6 com procdump** no começo do dia. Ninja × Cowboy saiu de
1420 s pra 200–480 s.

## O lote de base parou no meio

O Claude Code encerrou o rodador porque o PC ficou com memória criticamente baixa. Os jogos fecharam junto.
- **Terminaram:** Ninja × Robot (Robot venceu), Cowboy × Wizard (Cowboy venceu), Cowboy × Robot (Cowboy
  venceu).
- **Cortados:** os outros 6 confrontos; 1 nem começou.

Depois disso sobraram 6,8 de 23,9 GB livres. Os maiores consumidores eram Discord, Steam, vmmem e o
navegador. 6 jogos (~455 MB cada no início, crescimento ao longo da partida não medido) mais o resto do PC
estouraram a margem. O teste de 6 jogos do item 3 tinha passado, então isso depende do que mais está
aberto.

Pra rodar a base de novo (eu não reiniciei sozinho, porque o harness pede pra não fazer isso):
```
python tools\batch\run_batch.py tools\batch\queues\queue_baseline.json
```
Agora roda com 4 jogos por padrão. Pra voltar a usar 6 com segurança, proponho que o rodador meça a RAM
de cada jogo e não abra um novo abaixo de um piso de memória livre.

## Achados que pedem sua decisão

1. ~~Bug de cópia no ghost (`has_projectile_armor`)~~ **— alarme falso (corrigido 2026-11-27 à tarde).**
   A linha errada (`= copy_from.has_hyper_armor`) é sobrescrita na linha logo abaixo por
   `copy_target.has_projectile_armor = copy_from.has_projectile_armor`. O valor final está certo; a linha
   é só redundante. Nada a decidir.
2. **`debug_world_state` ligado** no seu `_EnemyAIOptions.json`. Faz a IA imprimir várias linhas por
   candidato (log de ~1,7 MB por partida). Custo provavelmente pequeno, não medido. Opções: desligar no
   menu do mod, ou eu crio a variante `debug_off` só no modo lote e meço.

## Item 5 — onde cortar o tempo da decisão (proposta, nada aplicado)

Medido em 936 decisões (§49.7):
- mediana de **29 simulações por decisão** (p90 50, máx 94);
- cada simulação: ~13 ms de cópia do ghost + ~21 ms de ticks e avaliação;
- nas decisões mais caras, a cópia sobe pra ~40–58 ms por simulação, de 3 a 4× a mediana. O custo de
  copiar depende do estado da partida.

Candidatos lidos em `fighter_fast_copy`/`fast_copy_to` (`game.gd`), do mais promissor pro menos:

1. **Laço sobre TODOS os estados do lutador a cada cópia** (`game.gd:671`, `copy_hurtbox_states` em todo
   o `states_map`): personagem com 50–100 estados × 2 lutadores × 29 simulações por decisão.
2. **`copy_target.init()` a cada cópia** (`game.gd:592`): reinicializa o lutador inteiro mesmo com o ghost
   reaproveitado.
3. **Objetos recriados do zero a cada cópia** (`fast_copy_to`, `load(filename).instance()` + `queue_free`
   por objeto). Explicaria a cópia mais cara com projéteis/objetos em campo, e por isso o pico nas
   decisões caras.

Próximo passo sugerido (só medição, sem mudar a IA): cronometrar essas 3 partes por simulação no evento
de decisão, rodar 6 partidas e cortar só a que pesar de verdade. Qualquer corte precisa de 10–20 partidas
de validação, porque muda o que o ghost vê.

Também pra medir: quantas das 29 simulações são da **previsão do oponente** e quantas da **escolha
própria**. Se forem metade cada, reaproveitar a previsão entre turnos é outro corte possível.

## O que não deu pra concluir

- **Janela em segundo plano travando (§49.3):** com vsync desligado no modo lote, a pior decisão caiu
  de 39,7 s pra 19,6 s, mas eu não posso ver a tela. Você precisa confirmar se alguma janela ainda
  precisa de clique.
- **8+ jogos ao mesmo tempo:** não testado, porque a aprovação foi até 6.

## Como usar

```
python tools\batch\run_batch.py tools\batch\queues\queue_baseline.json
```

Agora com `--jobs 4` e procdump só na 2ª tentativa por padrão. Os resultados ficam em
`tools\batch\out\<data-hora>\summary.json`, com o campo `variants` agrupando as medidas por variante.

## Base vanilla refeita (4 jogos, `out/20261127-133122`)

10/10 ok, 0 crash, 0 travamento. Média: 0,2245 s/tick, decisão mediana 1022 ms, IA = 78% do tempo,
resync 28,5%, 34 ms/simulação. P1 venceu 6, P2 venceu 4. Cowboy × Wizard: P1 na rodada anterior, P2
agora (variação normal; 1 partida por par não basta pra placar). O mais lento foi Ninja × Mutant: 750 s,
0,357 s/tick.

## Fim do dia — onde parou

- **Ponto de parada completo:** ESTADO_ATUAL §54 (o que está instalado, o que foi feito, os abertos em
  ordem e como rodar).
- **Resultados novos (§53):**
  - prazo 500 ms reprovado (2/19 vitórias contra 1500);
  - 1000 ms sem amostra (o lote morreu por RAM);
  - custo da cópia de objeto = `init()` (75%).
- **Próximo passo:** curva 1000 x 1500 com `--jobs 3`, depois reaproveitar os objetos do ghost.
