# Enemy AI: oponente de IA para Your Only Move Is HUSTLE

> **Fork do [General AI - ALL CHARACTERS OPPONENT](https://steamcommunity.com/sharedfiles/filedetails/?id=3577160476), de AxNoodle.** A ideia e a base são dele: carregamento pelo ModLoader, partida fantasma para simular e a avaliação de golpes original, que continua dentro deste mod. Começou como um estudo de como a IA dele funciona, porque no meu PC as decisões travavam o jogo por vários segundos. Ver [Créditos](#créditos) e [o que mudou](#o-que-mudou-em-relação-ao-original).
>
> *English: fork of AxNoodle's General AI. The base (ModLoader setup, ghost-match simulation, original move scoring) is theirs. This fork focuses on a per-decision time limit, a payoff-matrix engine, escape DI and modded character support. Against the original engine in mirror matches, the engine behind Medium, Hard and Boss wins 72% of 123 matches in this repository (build 182, no deliberate mistakes); the Workshop version (1.2.2, build 213) includes those fixes. Since 1.2.0 it also has a 2v2 mode, offline and online.*

Mod para o jogo de luta por turnos simultâneos [Your Only Move Is HUSTLE](https://store.steampowered.com/app/2212330/) (Godot 3.5). Uma IA controla um dos lados contra você e funciona com qualquer personagem, inclusive os de mod: ela lê os botões de golpe do próprio jogo e não tem nada escrito por personagem.

*English summary: a Godot 3.5 / GDScript mod that adds a simulation-based AI opponent to a simultaneous-turn fighting game. Each turn it simulates candidate moves for both players in a "ghost" copy of the match, builds a payoff matrix and plays the mixed-strategy equilibrium (regret matching) under a per-decision time budget. Includes a headless batch runner with deterministic seeds, mirrored pairs and SPRT for A/B testing engine changes, plus crash-dump tooling that recovers the GDScript call stack from Windows minidumps.*

![Round final: a IA no Boss (P1) contra a IA no Hard (P2)](docs/media/final_round.gif)

*Últimos 12 s de uma partida IA x IA: Cowboy no Boss (P1) vence Cowboy no Hard (P2) com 794 de HP sobrando. O tempo em que a IA pensa foi cortado.*

**[Baixar na Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3853844733)** · [Ver o vídeo completo no navegador](https://iambot1193.github.io/yomi-hustle-enemy-ai/): quatro partidas, inclusive dois personagens de mod.

| Cena | Resultado |
|---|---|
| Boss x Hard, Cowboy espelho | Boss vence, 794 HP |
| Hard x Medium, Ninja espelho | Hard vence, 681 HP |
| Diavolo (mod) x Cowboy, Hard x Hard | Cowboy vence, 562 HP |
| Undyne (mod) x Wizard, Hard x Hard | Wizard vence, 1146 HP |

## Como funciona

![Como a IA escolhe o golpe: 9 passos, da leitura do menu ao painel travado](docs/media/decision.svg)

A cada turno a IA:

1. **Simula cada golpe disponível** numa cópia "fantasma" da partida (fase 1, uma variante por botão) e corta para os 3 melhores.
2. **Refina** esses 3 com todas as variantes (direção, alvo, opções do painel) e faz o mesmo para o oponente (fase 2).
3. **Monta a matriz de resultados** (nossos 3 × os 3 dele), resolve o equilíbrio por *regret matching* e sorteia pela estratégia mista. Prever um golpe só e responder a ele deixava a IA fácil de explorar.
4. **Estende** a melhor linha de quem fica livre enquanto o outro está preso em animação (extensão seletiva).
5. **Lembra durante a luta:** golpe que custou caro perde nota quando a mesma situação (os dois lutadores no mesmo estado) se repete.

Tudo dentro de um prazo por decisão: 1,5 s em Easy, Medium e Hard, e até 6 s no Boss.

**Dificuldade:**

- **Easy:** não simula, decide pelos dados de frame dos golpes.
- **Medium e Hard:** a IA inteira, mas escolhem de propósito um golpe pior (31% e 15% das decisões, medido).
- **Boss:** não erra de propósito e tem mais tempo para pensar.

## Números (medidos em lote, jogo atualizado em 2026-12-08)

![Escada de dificuldade](docs/media/ladder.svg)

![Testes A/B contra a IA original](docs/media/ab_tests.svg)

O único teste com efeito claro piorou a IA: analisar 6 golpes por decisão em vez de 3 não cabe no prazo de 1,5 s. Os outros ficaram dentro do ruído, por isso nenhum virou padrão.

![Tempo por decisão](docs/media/timing.svg)

| Medida | Resultado |
|---|---|
| Partidas IA x IA sem crash | 534 seguidas, mais 8 com personagens de mod |
| Medium vence Easy | 17/20 |
| Hard vence Medium | 16/20 |
| Boss vence Hard | 13/20 |
| Tempo por decisão no Hard (mediana / p95) | 0,9 s / 2,4 s |
| Motor do Hard (sem o erro de propósito) contra a IA original, em espelho | 72% de vitórias (123 partidas, build 182); a versão antiga 1.1.0 ficava em ~40% (140 partidas) |

A IA original não tem prazo: passa de 3 s em ~20% das decisões e chega a 13 s.

## Personagens de mod (2026-12-09/10)

A meta é a IA enxergar e escolher o kit inteiro de qualquer personagem, sem nada escrito por personagem. Com 20 personagens de mod ligados, o relatório por golpe (`tools/analysis/move_usage.py`) separa cada botão em usado, visto (simulado, perdeu para outro), cego (simulado sem efeito visível), cortado e nunca disponível. Lista completa: [docs/golpes_mods_novos_2026-12-09.md](docs/golpes_mods_novos_2026-12-09.md).

Quase tudo o que aparecia como "cego" era a simulação diferente do jogo real, não falta de inteligência:

| Problema | Exemplo | Correção (genérica) |
|---|---|---|
| A cópia não levava variáveis próprias do personagem | Diavolo: o Stand não recebia os comandos na simulação | copia toda variável declarada abaixo de `BaseChar.gd` |
| Objeto já em campo agindo depois que o dono fica livre | Stand termina o soco depois do fim da simulação | continua a simulação enquanto ele age (`obj_tail`) |
| Golpe que liga um modo e destrava outros | Vessel JJS: `Awakening` libera o kit do Sukuna | bônus quando 3+ golpes de dano passam a ficar disponíveis (`unlock_min`); kit usado 25 → 45 de 68 |
| Som do golpe só é criado no frame seguinte | Calamity crashava ao simular `DashForward` | prepara o áudio da cópia na hora |
| Formato do `data` diferente do painel real | Delta lia `data.Aim.x` e recebia `{x, y}` | acerta cada variante pelo `get_data()` do próprio painel |

Mais duas correções valem sempre: golpe de desistência nunca é escolhido (a Hope desistia no 1º turno com "No Escape (FORFEIT)", que zera a própria vida depois do fim da simulação), e listas com nós do jogo real não entram na cópia.

As correções de variáveis próprias, som, `data` e desistência valem sempre. `obj_tail` e `unlock_min` ficaram **desligadas**: em 55 pares espelhados contra a v4, copiar as variáveis + `obj_tail` empatou (pair score 0,518 ± 0,037) e `unlock_min` perdeu (~0,45). Crash dentro do código do próprio mod (Simon, Alonso x Alonso, `WitchHunt` da Temptress) fica fora do escopo.

**Uso do kit na versão publicada** (17 personagens de mod, 2 partidas cada; [relatório golpe a golpe](docs/golpes_kit_publicado_2026-12-10.md)):

| Personagem | Golpes no menu | Usados | Nunca disponíveis |
|---|---|---|---|
| Gyre | 67 | 50 (74%) | 8 |
| Unchained Drake | 49 | 35 (71%) | 10 |
| Goon | 43 | 30 (69%) | 9 |
| Lash | 54 | 36 (66%) | 9 |
| Beast | 66 | 43 (65%) | 10 |
| Undyne / Guy / The Knight | 64 / 61 / 50 | 62% | 7-12 |
| DiegoAW | 68 | 42 (61%) | 11 |
| Hope | 66 | 39 (59%) | 12 |
| Alonso | 53 | 31 (58%) | 9 |
| Yharim | 72 | 41 (56%) | 14 |
| Vessel JJS | 68 | 32 (47%) | 24 |
| Diavolo | 73 | 31 (42%) | 12 |
| Chara | 113 | 46 (40%) | 42 |
| Delta | 136 | 52 (38%) | 55 |

O resto do menu a IA simulou e preferiu outro golpe. Golpes "cegos" (simulados sem efeito nenhum) sobram só dois, InstantCancel e OffensiveBurst, ambos situacionais. Os "nunca disponíveis" são quase todos kit de transformação (Delta, Chara, Vessel): o jogo só libera depois que o personagem entra no modo, e a IA não planeja a transformação com antecedência. É o principal limite conhecido.

## Estrutura

```
mods/EnemyAI/          o mod (GDScript)
  AIController.gd      motor de decisão: simulação, fases 1 e 2, matriz, extensão, dificuldade
  game.gd              extensão do game.gd do jogo: cria a IA, cópia rápida da partida para a simulação
  Duo.gd               2v2: a luta com 3 a 6 lutadores (extensão do game.gd)
  DuoMenu.gd           2v2: botão Teams, cartões BOT / PLAYER, times, Big bots, conferência de versão online
  DuoHud.gd            2v2: barras de vida, abas por par, placas dos bots
  DuoMoves.gd          2v2: lista (só leitura) dos golpes que um bot pode usar
  DuoNet.gd            2v2 online: o host pensa pelos bots, e o resync
  DuoLobby.gd          marca "2v2" / "old" ao lado do nome na sala da Steam
  PreviewTurn.gd       opção "one turn": a prévia para na próxima escolha
  NetTest.gd           partida online automática (só nos testes)
  ModMain.gd           registro do mod e partida automática para os testes em lote
  ModOptions.gd        menu: quem a IA controla e a dificuldade
  Observer.gd          registro por turno (só nos testes em lote)
mods/EnemyLocalCoop/   variante antiga 2v1 / 2v2 (parada, precisava do mod MultiHustle)
tools/                ferramentas de desenvolvimento, fora do mod publicado (mapa em tools/README.md)
  build/               deploy.ps1 (confere a sintaxe, tira o BOM e empacota o zip do mod)
  batch/               testes em lote sem interface: run_batch.py, sweep.py (golpe por golpe), queues/
  analysis/            relatórios em cima dos resultados dos lotes e do observador
  dump/                leitura de dump do Windows e do .pck do jogo: pilha GDScript, script vanilla
  tests/               testes Python da lógica
  media/               record.py (grava partida ou replay em GIF/MP4) e charts.py (gráficos e diagrama SVG)
docs/index.html        página que toca o vídeo (GitHub Pages)
docs/ESTADO_ATUAL.md   diário técnico completo (em português, §105 é o mais recente)
```

## Modo 2v2

Desde a 1.2.0, dentro do próprio mod e sem o MultiHustle. Ainda em teste.

- **Offline:** botão **Teams** no topo da tela de personagem. Até 6 lutadores, times azul e vermelho em qualquer divisão (2x2, 1x3, 1x5, 3x3), cada um BOT ou PLAYER. Um amigo pode jogar no mesmo PC, como aliado ou rival. **Big bots** dá 2x de vida e de tamanho aos bots.
- **Online:** duas pessoas contra dois bots. Só o host calcula os bots. Liga apenas se os dois tiverem a mesma versão do mod; senão, a partida é um 1v1 normal.
- **O 2v2 online não é client-side:** ele muda a luta nos dois PCs. O mod segue marcado como client-side por causa do 1v1, em que a IA e as mudanças na luta ficam desligadas online, para quem joga e para quem assiste.

**Limites conhecidos:** testado online só com dois jogos no mesmo PC, não pela Steam com duas contas. Quem assistir a um 2v2 sem o mod provavelmente vê uma luta errada (não testado).

`mods/EnemyLocalCoop` é a tentativa antiga, em cima do MultiHustle; está parada.

## Testes em lote

> **English:** full guide to every tool (parallel batch runner, move-by-move crash sweep, crash dump readers, tests) in [`tools/README.md`](tools/README.md).

`tools/batch/run_batch.py fila.json --jobs 6` abre o jogo várias vezes em paralelo e faz cada cópia jogar uma partida sozinha, sem interface de turno. Em cada partida:

- **Relógio virtual e semente fixa:** a mesma fila dá o mesmo resultado.
- **Pares espelhados:** o mesmo confronto roda duas vezes, com a mudança testada em cada lado, para o desequilíbrio entre personagens não contaminar o resultado.
- **SPRT:** o lote para sozinho quando a diferença já está decidida.

Para gravar: `python tools/media/record.py tools/batch/queues/queue_video1_boss.json saida.mp4 --tail 12 --caption "texto"` roda a fila, copia a janela do jogo com `PrintWindow` (funciona com ela coberta) e, quando a partida acaba, salva os últimos segundos sem os quadros parados. MP4 usa o ffmpeg do pacote `imageio-ffmpeg`.

Toda partida em lote grava também o replay dela (`luta.replay`, na pasta da partida). `tools/analysis/show_rank.py <pasta>` ordena as partidas pela mais bonita de assistir, e `python tools/media/record.py luta.replay saida.mp4 --live --fps 30 --tail 90` grava o replay escolhido em velocidade real.

Mod de personagem recém-baixado: `python tools/batch/sweep.py --new --full` testa o kit inteiro dele, cada golpe em onze situações (longe, no ar, na parede, contra defesa, contra ataque...), e diz se um crash é do mod ou nosso.

Prova da cópia fantasma: `python tools/batch/fid_replays.py --jobs 3` toca lutas já gravadas, sem IA, e em cada turno faz as mesmas jogadas na cópia e compara com o que aconteceu de verdade (vida, posição, golpe, combo, barra). Última rodada (build 170, 34 personagens, 1.786 turnos contando luta ao vivo): 1 diferente, o salto no tempo do Diavolo, que o mod roda fora da simulação.

Os relatórios ficam em `tools/analysis/`. Uma lição medida aqui: braços de 20 partidas deram ganhos falsos duas vezes, por isso as comparações usam 40 ou mais por braço.

## Lições de depuração

- **Godot 3.5 em release:** chamar método em `null` não gera erro de script, mata o processo. `tools/dump/dump_gdstack.py` recupera a pilha GDScript de um dump completo do Windows e achou crashes que o log não mostrava (o log se perde quando o jogo fecha de repente).
- **Opções salvas em JSON voltam como float.** `2 - id % 2` com `2.0` é operador inválido. No release o resultado vira `null` sem aviso, e a IA não achava o próprio painel. Os testes em lote nunca pegaram isso porque usam inteiros: lote verde não prova o modo contra humano. Pelo mesmo motivo o Easy contra humano rodava a IA completa até o build 133.

- **Toda diferença entre a cópia fantasma e o jogo real cega a IA.** Variável que só o `copy_to` do personagem copia, nó criado com `call_deferred`, `data` com formato diferente do painel: cada um apareceu como golpe que "nunca dá dano" ou como crash só na simulação. **Quarenta e um casos já consertados** (Stand do Diavolo, som criado com atraso, formato do `data` do Delta, bonecos velhos do Alonso, super cobrado duas vezes, Wizard que flutuava em toda simulação depois da primeira...), listados em `docs/ESTADO_ATUAL.md` §89.4, §97.6 e §98. O ghost é reaproveitado entre simulações para não travar o jogo, então tudo que o `copy_to` não leva fica velho nele. E o contrário também: golpe de mod escreve em `Global.current_game`, que é a partida real mesmo dentro da simulação (um golpe do Beast somava 3,3 s ao relógio cada vez que a IA pensava nele).
- **O jogo desliga os mods sozinho depois de uma abertura interrompida** (`modded.json`: `lastLaunchOk`, depois `modsEnabled: false`). Matar um lote no meio fazia todo lote seguinte travar sem mods; o rodador agora regrava o arquivo antes e durante cada abertura, para uma parada no meio também não deixar o jogo do dono do PC sem mods.

- **Godot 3 já chama `_ready`, `_process` e `_physics_process` do script base.** Chamar `._ready()` numa extensão roda o do jogo duas vezes. A versão 1.1.0 fazia isso, gravava log numa pasta de desenvolvimento (`D:/dev/...`) e mexia na partida online. Corrigido na 1.1.1, publicada em 2026-12-29 (apontado por um dev de mod), com `tools/tests/test_clientside.py` para não voltar. A 1.1.2 desligou a IA também para quem assiste online e tirou os caminhos fixos do código.
- **Lote verde sem provocar o defeito não prova nada.** A primeira correção do resync do 2v2 passou 48 ressincronizações e o jogo ainda fechava. O defeito só foi entendido com o dump e com um teste que pede resync quase a cada turno; a correção final passou 180.
- **Teste automático também erra.** A varredura golpe por golpe (`tools/batch/sweep.py`) deu crash falso até passar posição como inteiro, montar o painel do golpe como a IA monta e testar só golpe visível no menu. Um personagem vanilla na lista serve de controle: se ele crasha, o problema é o teste.

## Instalar

**Pela Steam Workshop:** assine o [Enemy AI](https://steamcommunity.com/sharedfiles/filedetails/?id=3853844733) (o Mod Options já vem no jogo desde a versão 1.11.0), abra Mod Options > AI Opponent Options, escolha o lado da IA e a dificuldade, e jogue em Singleplayer. Para enviar uma versão nova: `tools/build/deploy.ps1 EnemyAI`, copie o zip para `%APPDATA%/YourOnlyMoveIsHUSTLE/modupload/` (junto do `preview.png` e do `workshop_data.json`) e use o enviador de mods do próprio jogo.

**Pelo código:**

1. Use o jogo na versão 1.11.0 ou mais nova (o menu Mod Options já vem nele).
2. Rode `tools/build/deploy.ps1 EnemyAI`, ou zipe a pasta `mods/EnemyAI` (a pasta, não o conteúdo) e copie para `<pasta do jogo>/mods/`.
3. No jogo, abra Mod Options > AI Opponent Options, escolha o lado da IA e a dificuldade, e jogue em Singleplayer.

## Em desenvolvimento

- **2v2:** ensaio pela Steam com duas contas, incluindo o resync. Ideias para depois: reviver o aliado e 2 contra 1 Boss.
- **Brilho da jogada da IA:** fazer brilhar, no painel, os botões que a IA escolheu, antes da animação do turno. Há um protótipo no código (`game.gd`, `ai_reveal_arm`: aura colorida no personagem + letreiro com golpe, mira e DI), desligado e fora do menu.

## Créditos

Este mod é um fork do [General AI - ALL CHARACTERS OPPONENT](https://steamcommunity.com/sharedfiles/filedetails/?id=3577160476), de **AxNoodle**. Vêm do mod original: a extensão de scripts pelo ModLoader, a partida fantasma para simular, a leitura do painel de cada golpe, a cópia rápida da partida e a avaliação original de golpes (a "IA crua"). Essa avaliação continua no código, sem alterações, e é a referência dos testes. Medido sobre o código atual, ~95% das linhas do `AIController.gd` original e ~98% do `game.gd` original seguem presentes.

A primeira versão foi publicada sem pedir permissão ao AxNoodle, e o crédito ficava no fim da página. Isso foi corrigido. Se o autor quiser alguma mudança ou a retirada do fork, é só avisar.

### O que mudou em relação ao original

| | Original (AxNoodle 1.1.1) | Este fork |
|---|---|---|
| Tamanho | ~1.260 linhas | ~7.000 linhas |
| Partida fantasma | recriada do zero (`Game.tscn`, personagens inclusos) a cada golpe testado: a causa dos travamentos | criada uma vez e só ressincronizada a cada golpe |
| Tempo por decisão | sem limite: acima de 3 s em ~20% das decisões, até 13 s | prazo de 1,5 s (Boss até ~6 s); Hard: mediana 0,9 s |
| Decisão | prevê 1 resposta do oponente e responde a ela (Hard: mais uma rodada) | matriz 3×3 de golpes nossos × respostas dele, estratégia mista (*regret matching*) + extensão seletiva |
| DI | sempre na direção contrária ao oponente | simula 3 direções e escolhe a que leva menos dano |
| Personagens de mod | lê o painel, mas a simulação podia divergir do jogo real | correções de divergência da partida fantasma (builds 108-113) |
| Dificuldade | filtra quais tipos de golpe cada nível pode usar | Easy sem simulação; Medium/Hard erram de propósito (31% / 15%); Boss sem erros |
| Força | — | vence 72% de 123 partidas espelhadas contra a IA original (build 182, sem o erro de propósito; por personagem, de 36% com o Ninja a 95% com o Mutant). A versão antiga 1.1.0 vencia ~40%. A Workshop está na 1.1.1 (build 190) |

**Código gerado com IA:** a maior parte do código deste projeto foi escrita com a ajuda de um assistente de programação de IA (Claude) e verificada em centenas de partidas automáticas. A página da Steam Workshop traz o mesmo aviso e a etiqueta "Contains AI Code".
