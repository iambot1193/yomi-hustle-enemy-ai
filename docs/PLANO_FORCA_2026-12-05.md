# Plano — força da IA (EnemyAI v4): erros, soluções, o que já tentamos e o que outros fizeram

2026-12-05. Pedido do usuário: "parar teste e planejar o máximo, avaliando erros, possíveis soluções e
quais soluções foram feitas para problemas semelhantes". Referências `§N` = `docs/ESTADO_ATUAL.md`.

**Andamento** (o usuário escolheu a opção A: Fase 1 + log de estado da Fase 3 no mesmo build):
- 2026-12-06, build `86-vclock-sv` (§77): **Fase 1 feita**.
  - Prazo virtual + semente fixa: lutas idênticas em 2/2 (smoke) e 10/10 (A/A pareado, roster todo).
  - SPRT por pares: aceitou H0 no A/A com 10 pares, como esperado.
  - Checagens automáticas no rodador; log `sv` gravando.
- Coleta da Fase 3.2: parada pela RAM em 114/400 (§78); restam 286.
- Fase 3.3 (§78, `tools/batch/analysis/value_fit.py`, 114 partidas):
  - alvo vitória (Texel) reprova: o ganho some com o controle de identidade do personagem;
  - alvo saldo de HP daqui a k decisões (TD) passa: R² 0,10-0,16 contra ~0,01 da base, em todo
    personagem fora do treino. Nos estados neutros o ganho é pequeno (0,03-0,06).
  - 3.4 feita (§79, build `87-value`): V (GBR, 37 features do ghost) somado ao eval com
    `VALUE_W`; V do jogo = V do Python em 724/724 decisões; com peso 0 a IA fica idêntica.
  - Fase 2 barata (decisões até divergir do A/A): `VALUE_W` 300 muda 15,5% das decisões.
  - SPRT v4+V300 × v4 em confrontos diferentes: H0 em 20 pares, mas cego. 17/20 pares ficaram
    em 0,5 porque o personagem forte ganha com ou sem V. Daqui pra frente, A/B de motor é em
    espelho (`make_queue.py ab --mirror`).
  - SPRT em espelho: V300 **piora** (0,29 por par, −258 HP por par, todos os personagens, +5 pontos
    de Continue). V aprendido é correlacional: soma de novo o que a sim já viu. Fica desligado.
    Pela ordem do plano, o próximo é a Fase 4 (ver no turno seguinte de verdade, em vez de adivinhar).
- Fase 4 (§80, build `88b-ext`): para cada candidato da matriz, repete a sim e, quando um lado
  fica livre com o outro preso, injeta o melhor golpe que alcança (punish dele ou follow-up meu).
  `EXT_W` padrão 0, com orçamento próprio de 400 ms. Com peso 1, muda 2,9% das decisões quando
  ainda pulava por prazo. SPRT em espelho (149 pares): HP +242 ± 69 por par (z 3,5), pair score
  0,555 (z 2,0). Primeiro ganho medido de motor desde a v4. Custo: +190 ms reais por decisão (mediana).
  Build 89: `EXT_W` 1 virou padrão. Peso 2 contra 1 (23 pares): inconclusivo, fica 1.
- **Próximo (§82, o usuário escolhe):** A) caçar o crash, que agora tem assinatura e 3 partidas que repetem;
  B) mais pares de peso 2 contra 1; C) extensão com combo (2 golpes por lado); D) build 89 contra a
  crua em espelho, a pergunta do item 1 do resumo abaixo. Depois, Fase 5.

---

## 0. Resumo

1. **Ninguém passou a IA crua de forma medida.** A v4 vence a v3 com folga (83%, §66b), mas **empata
   com a crua**: 10×10 no Hard (§51) e Robot crua 4/8 contra v4 (§65e). O ganho da v4 sobre a crua é
   velocidade (máx 1,8 s contra 15,9 s), não força.
2. **Com v4 dos dois lados, quem decide é o personagem.** Cowboy 24% (10/41), Mutant ~5%. **Não é "v4
   ruim de Cowboy"**: Cowboy com v4 vence a v3 4/5 (§66b), e o 5/6 da v3×v3 (§73) era sorte: com mais
   partidas deu 9/18 (§75). A v4 **aumenta o desnível** entre personagens. Isso corrige o item 1 do §74.
3. **Achado de hoje** (`tools/batch/analysis/delayed_value.py`, 1320 partidas v4×v4 já gravadas, sem
   rodar nada): Cowboy e Ninja ganham o mesmo saldo de HP no turno da escolha (+6,7 e +6,6). Nos 3 turnos
   seguintes, porém, o Ninja ganha 4,1 por turno e o Cowboy 2,5. Mutant e Diavolo **perdem** ~5 por turno.
   O que separa personagem forte de fraco acontece **depois do turno que a simulação enxerga**.
4. **Erro de método nosso:** quase todo A/B teve 16-48 partidas. A diferença de HP final varia muito de
   uma partida pra outra (desvio padrão de 798), e com isso 16 partidas só enxergam efeito acima de ~25
   pontos de vitória. Logo, "neutro" até aqui quer dizer "não é um efeito enorme", e **não** "não tem
   efeito".
5. **Duas frentes:**
   - **(a) medir certo:** partida reproduzível, teste sequencial com parada automática e banco de
     posições;
   - **(b) avaliação que enxergue além do turno:** valor de estado aprendido dos logs, como o Texel do
     xadrez. O plano B é a extensão seletiva da simulação (o equivalente da busca de quiescência).

---

## 1. Fatos medidos que sustentam o plano

| Fato | Número | Onde |
|---|---|---|
| v4 × v3, roster, lados trocados | v4 83% [68-98], HP +617 (24 partidas) | §66b |
| v4 × crua, Hard | 10 × 10 (20 partidas) | §51 |
| Escada de dificuldade | só existe Easy→Medium; Medium/Hard/Boss empatam, até com 2,5-4 s de prazo | §58.3, §59, §62 |
| Prazo 1000 × 1500 ms | 1000 perde 15/40; 500 perde 2/19 | §53, §55 |
| Cowboy por motor (mesmo motor nos 2 lados) | crua 3/6, v3 9/18, v4 10/41 | §73, §75 |
| Previsão da sim | superestima dano dado ~2×; ~35% do dano previsto é fantasma | §65, §70c |
| Oponente fora do cardápio previsto | 34% das decisões | §70c, §70e |
| Variação entre partidas | DP do HP final 798; mesma config e mesmo confronto: 0/39 pares com o mesmo vencedor | hoje, §64b |
| Vazão | v4×v4 mediana 230 s por partida, ~60 partidas/h com 4 jobs | hoje |
| Dados gravados | 1638 partidas com resultado, 1320 v4×v4, evento `decision` com hp/ação/pred | hoje |

**Valor atrasado por personagem** (saldo = meu HP − HP dele; "imediato" = do momento da escolha até a
minha próxima decisão; "depois" = média por turno nos 3 turnos seguintes; só decisões fora `Continue`):

| Personagem | decisões | imediato | depois (por turno) | queda |
|---|---|---|---|---|
| Wizard | 10133 | +12,7 | +9,5 | 0,75× |
| Robot | 12383 | +9,7 | +5,9 | 0,61× |
| Ninja | 18480 | +6,6 | +4,1 | 0,62× |
| Cowboy | 13395 | +6,7 | +2,5 | **0,37×** |
| Mutant | 26657 | +0,1 | **−4,9** | — |
| Diavolo (mod) | 1500 | +0,5 | **−4,7** | — |
| Sans (mod) | 5408 | +2,5 | +2,3 | 0,93× |

**Ressalvas:**
- É observacional. Cada golpe é escolhido numa situação diferente: o Burst, por exemplo, sai quando
  já se está apanhando.
- Por golpe, o número mistura efeito do golpe com efeito da situação. Por personagem, o agregado é mais
  confiável.
- A ordem do "depois" bate com a força medida (Wizard/Robot/Ninja fortes; Cowboy, Mutant e Diavolo
  fracos). Esse é o melhor indício até agora de que o gargalo é o **horizonte da avaliação**, e não a
  busca.

Exemplos por golpe, com o viés acima:
- **Cowboy:**
  - `GunThrow` (n=399): previsto +27, imediato −2,5, depois +37,8 no total. Paga depois.
  - `ImpaleTeleport` (n=302): previsto +162, imediato +113, depois −22,8. Ganha agora e deixa o Cowboy
    em posição ruim.
- **Ninja:** `HitGrab` (n=166): previsto +81, imediato −1,8, depois +52. O dano chega no turno seguinte.
- **Mutant:** `BiteGrab` −88 depois, `Burst` −70 depois.

---

## 2. Erros e problemas abertos (lista consolidada)

### A. Força / decisão
| # | Problema | Evidência | Status |
|---|---|---|---|
| A1 | Platô: nenhum motor passa a crua; mais prazo/dificuldade não vira força | §51, §58-§59 | aberto (alvo do plano) |
| A2 | v4 aumenta o desnível entre personagens (Cowboy 24%, Mutant ~5% em v4×v4) | §70d, §73, §75 | aberto |
| A3 | Horizonte de 1 turno: setup, follow-up de agarrão, projétil, super, stance não entram na nota | §60, §64, hoje | aberto; remendos neutros (A/B pequeno) |
| A4 | Avaliação = soma de ~25 termos com peso escolhido à mão, cada um testado sozinho e com n pequeno; não existe "valor do estado" (posição, canto, barra, projétil no ar) | `_eval_move_v3_body` | aberto |
| A5 | Equilíbrio conservador (minimax com célula ruidosa) favorece jogada segura sem progresso | §66 | ajuda no geral (83% × v3); pesa no personagem frágil |
| A6 | Cardápio previsto cobre 67% do golpe real do oponente | §70e | pouco a ganhar em v4×v4 |
| A7 | Cowboy e Mutant quase não defendem (1-3%): decidem no meio dos próprios golpes | §71 | estrutural, não é bug |
| A8 | Agarrão comum quase nunca (9/1607) | §64 | aberto (alcance/risco) |
| A9 | Nos mods: super, invocação e setup quase sem uso | §67 | mesmo problema do A3 |

### B. Simulação (fidelidade)
| # | Problema | Evidência | Status |
|---|---|---|---|
| B1 | Dano fantasma: o oponente fica parado em `Wait` depois que fica livre | §70c | opções prontas e desligadas (corrigir não mudou a força) |
| B2 | Ghost não determinístico em 0,14% das sims (Lasso 17%) | §58.2 | aberto; **atrapalha a Fase 1** |
| B3 | Reaproveitar objeto do ghost é fiel só em 99,79% | §58.4, §59 | desligado |
| B4 | Custo por sim: 11 ms no vanilla, 35 ms com personagem de mod | §59 | limita qualquer busca maior |

### C. Estabilidade
| # | Problema | Evidência | Status |
|---|---|---|---|
| C1 | Crash esporádico, ~1,5% das partidas | §74, §82 | o rodador refaz; 6 dos 28 com log têm a mesma assinatura (`WhiffInstantCancel`, depois morre com o assento 2 pensando) e há 3 partidas que repetem |
| C2 | Lote morto por falta de RAM com 6+ jobs | §49.9, §53, §67d | usar 4 jobs |
| C3 | Goon crasha antes do início (mod de terceiro) | §63c | fora de escopo |

### D. Método (erros nossos)
| # | Erro | Exemplo | Correção |
|---|---|---|---|
| D1 | A/B sem poder estatístico (n=16: ±24 pontos) | quase todo §61-§72 | Fase 1 |
| D2 | Conclusão com n minúsculo, depois revertida | §73 5/6 → §75 9/18; §64 Mutant → §64b; §65e → §66b | regra: nada abaixo de ~50 pares |
| D3 | Bug de instrumentação invalidou lotes inteiros | Brandish na lista negra desde o build 69 (§64); menu congelado (§60); `parried` medido no lado errado (§28) | checagens automáticas (Fase 1.3) |
| D4 | Decisão por prazo de relógio deixa a partida irreproduzível: não dá pra parear A × B | 0/39 pares iguais (§64b) | modo determinístico (Fase 1.1) |
| D5 | Confundir o motor próprio com o do oponente | v4×v4 contra v3×v3 (§73, §75) | comparar contra base fixa ou com motores cruzados |

### E. Fora do foco agora
- Modo show: `Continue` forçado em 38% das decisões; personagem lento (Sans) pausa no stream.
  O usuário disse que a IA do show vai ser substituída (§63).

---

## 3. O que já tentamos, por tipo de problema

| Problema | Tentativas | Resultado | Lição |
|---|---|---|---|
| Escolha cíclica e explorável (1 ply) | v4 = matriz K×K + regret matching (§32), top-K (§35), prazo único (§36) | **funcionou**: v4 vence a v3 83% | mudar o *paradigma* deu ganho; mudar peso, não |
| Previsão do oponente errada | painel velho (§37), gate invertido e `limit_by_difficulty` (§38) | palpite 30% → 66% | bug de leitura vale mais que heurística |
| Horizonte: setup/projétil | `SETUP_BONUS` estático (§64, n=159: 47% [39-55]); `PROJ_TAIL` sem reação do oponente (§61, §67e: 48% n=25) | neutros | estimar o "depois" sem simular a continuação nem a reação do oponente não muda a força |
| Custo/recurso | `RES_COST` (§68) | pior (19%) | a IA já gasta pouco |
| Bursts suprimidos por nome | `RES_COST 0.01` (§68b) | neutro | a nota real do OffensiveBurst já é baixa |
| Exploração do oponente | `V4_EXPLOIT 0.5` (§69, n=16) | neutro (sem poder) | revisitar só com teste de poder |
| Fidelidade da sim | `CALIB`, `LATE_HIT_WEIGHT`, `DEF_LOCK_WEIGHT`, `OPP_PUNISH`, combinado n=48 (§70-§72) | neutros | mexem em 4-6% das sims; a distribuição de golpes não muda além do ruído |
| Mutant fraca | juke (§65), peso de cautela (§65d, pior), motor crua só pra ela (§65f, **proibido**: IA genérica) | nada | o problema não é kit específico; é avaliação/horizonte (hoje) |
| Mais força com mais tempo | Hard/Boss, prazo 2,5-4 s (§58-§59) | plano | a mesma avaliação com mais sims escolhe a mesma coisa |
| Velocidade | cópia parcial (§52, fiel e inútil), reaproveitar objeto (§58.4, −46% cópia, 99,79% fiel), `no_turn_ui` (§56) | parcial | a velocidade só vira força se houver o que fazer com ela |

**Padrão:** o único ganho grande (v4 × v3) veio de mudar **como** a decisão é tomada. Toda mudança de
peso ou de precisão saiu neutra, e com n pequeno. Ou a avaliação de 1 turno é o teto, ou os testes não
enxergam efeitos médios. O plano ataca as duas coisas.

---

## 4. O que outros fizeram em problemas parecidos

| Nosso problema | Quem/o quê | Como resolveram | Serve aqui? |
|---|---|---|---|
| Busca em jogo de luta com simulador | FightingICE: MCTS (série "Thunder") e RHEA com modelo do oponente (ERHEA_PI venceu em 2020) | Rollout no simulador da plataforma, com milhares de sims por decisão | **Não direto**: nossa sim custa 11-37 ms por turno (dezenas por decisão). Já descartado no §32.1 |
| MCTS falha por limite de tempo | Tese da JAIST (FightingICE) | Aprendizado por reforço prevê os golpes promissores e corta a busca | **Parcial**: mesma ideia do valor aprendido da Fase 3 (aprender offline, decidir rápido) |
| Oponente imprevisível | Kim & Kim 2017 (FightingICE): tabela de ações do oponente | Frequência do oponente por situação alimenta a busca, em vez de supor oponente aleatório | **Parcial**: o `V4_EXPLOIT` usava frequência global; por situação é a Fase 5. Rende mais contra humano |
| Jogo simultâneo | Bošanský, Lisý et al. (AIJ 2016); double-oracle com indução reversa (IJCAI 2013) | Cada estágio vira jogo matricial, resolvido e passado pro estágio anterior; double oracle acrescenta só as respostas que importam | **Sim, já é a v4** (1 estágio). O double oracle é a forma certa de crescer o cardápio sem K×K cheio |
| Ação com duração + jogo simultâneo + pouco tempo | Churchill & Buro, Portfolio Greedy Search (StarCraft, 40 ms) | Busca sobre um portfólio de "scripts" (sequências), avaliados por playout, em vez de ações primitivas | **Sim, na Fase 4**: candidato = golpe + continuação, avaliado por sim |
| Horizonte curto esconde ameaça ou ganho | Xadrez: busca de quiescência e extensões seletivas (efeito horizonte, Berliner 1973) | Só onde a posição não está "quieta" (captura, xeque), simula além da profundidade | **Sim, Fase 4**: estender só quando há projétil vivo, setup aberto ou agarrão |
| Pesos de avaliação escolhidos à mão | Xadrez: Texel tuning (regressão logística de nota × resultado da partida, em posições de partidas gravadas) | Ajusta todos os pesos juntos, offline, com milhões de posições | **Sim, Fase 3**: temos 1320 partidas; falta gravar o estado |
| Avaliação que aprende | TD-Gammon, damas de Samuel (TD-learning) | Valor do estado aprendido do próprio jogo | **Sim, Fase 3.6** (re-treinar com as partidas da v4+V) |
| Ajuste por partidas ruidosas | Stockfish: SPSA, 30-100 mil partidas rápidas por sessão | Gradiente estimado por pares de partidas com pesos perturbados | **Não** pros ~25 pesos (temos ~60 partidas/h). Talvez pra 2-3 pesos, com modo determinístico |
| Medir mudança pequena de força | Stockfish/fishtest: SPRT, pares de partidas com a mesma abertura (pentanomial) | Teste sequencial que para sozinho quando decide; o par reduz a variância da abertura | **Sim, Fase 1**: par = mesmo confronto e mesma semente, lados trocados |
| IA forte de luta 1v1 | NCSOFT, Blade & Soul (deep RL, 62% contra profissionais) | Self-play com currículo e estilos por reward shaping | **Não**: milhões de partidas e infraestrutura de rede |
| IA de YOMI existente | "AI Opponent / Goon" (Workshop) | Sorteia entre os golpes que passam no critério e tenta contrariar a jogada prevista | nada além do que já temos |
| Show (fora do foco) | Ito et al. 2017 (FightingICE) | MCTS que gera lutas seguindo uma curva de HP pensada pro espectador | ideia pra quando a IA do show for refeita |

---

## 5. Hipóteses

- **H1 (principal): o teto é a avaliação de 1 turno.** A sim enxerga até os dois ficarem livres. O que
  separa os personagens (setup, projétil, canto, punição atrasada) acontece depois. Indícios:
  - tabela de valor atrasado da §1;
  - a escada é plana mesmo com mais prazo;
  - corrigir a fidelidade da sim (que só mexe no turno visível) não muda nada.
- **H2: parte do "neutro" é falso negativo.** Efeitos de 5-15 pontos ficaram invisíveis (D1). Não muda
  a H1, mas muda o que pode ser descartado: `SETUP_BONUS` (n=159) é o único descarte com poder razoável.
- **H3: o equilíbrio conservador (A5) amplia o desnível.** Jogada segura e imediata é mais natural pra
  Robot e Wizard (projétil, armadura). Pros personagens de pressão sobra menos. Se a H1 for corrigida, a
  H3 tende a encolher sozinha, porque o "seguro sem progresso" passa a valer menos.
- **H4 (alternativa a descartar): o desnível é do próprio jogo.** Com a crua dos dois lados, o Cowboy
  fez 3/6 (pouco dado). Só vale testar se a Fase 3 falhar.

---

## 6. Plano em fases

### Fase 0 — registro (feito hoje)
- §75 e §76 no ESTADO; memória `sim_accuracy_not_strength_lever` atualizada (a pista do Cowboy foi
  resolvida); `analysis/char_engine_compare.py` e `analysis/delayed_value.py`.

### Fase 1 — medir certo (fundação; sem ela nenhuma alavanca é julgável)
1. **Modo de teste determinístico.**
   - Opção de lote `sim_budget`: N simulações por decisão em vez de prazo em ms.
   - `seed` fixo por partida na fila.
   - Prova: rodar a mesma fila 2× e conferir o mesmo tick e o mesmo HP final em ≥95% das partidas. O
     vazamento do Lasso (B2) pode quebrar algumas; medir antes de consertar.
2. **Rodador com SPRT por pares.**
   - Par = mesmo confronto, mesma semente, lados trocados.
   - Métrica principal: vitória. Secundária: diferença de HP.
   - Para sozinho quando aceita "sem efeito" ou "+10 pontos". Isso casa com a preferência de parar
     cedo.
3. **Checagens automáticas** no início e no fim do lote:
   - lista negra impressa;
   - nº de menus distintos por partida (teria pego o §60);
   - opções efetivas por assento;
   - uso de golpes de controle (teria pego o Brandish do §64).
4. **Tabela de poder no ESTADO.**

   | efeito | partidas |
   |---|---|
   | 20 pontos de vitória | ~47 |
   | 15 pontos | ~85 |
   | 10 pontos | ~194 |
   | 300 HP | ~55 |
   | 200 HP | ~125 |
   | 100 HP | ~500 |

- **Validação:** v4 × v3 tem que dar "efeito" rápido (~20-30 pares).
- **Custo:** 1 sessão de código + 1-2 h de lote.

### Fase 2 — banco de posições e "quantas decisões mudam" (offline, barato)
1. Gravar o replay (`match_data` + frames) no lote. O caminho já existe: o modo Full e o stream (§63)
   reusam o playback vanilla.
2. **Modo posição:** carregar o replay e cortar o playback no tick T (`max_replay_tick`, mesmo mecanismo
   do `_give_up` do §63d, que já devolve a luta ao vivo pras IAs). No tick T, rodar a decisão do motor A
   e a do B no mesmo estado e gravar as duas escolhas.
3. **Métrica:** % de decisões que mudam, e em que tipo de estado. Mudança que mexe em <3% das decisões
   não merece lote de partidas (é a lição do §72b, agora medida direto).
4. **Opcional, oráculo:** nas posições em que A e B discordam, uma busca de 2 turnos sem prazo diz qual
   era melhor. Mede qualidade de decisão sem o ruído da partida inteira. Ressalva: o oráculo usa a
   mesma avaliação; serve pra mudança de horizonte, não pra mudança de peso.

- **Custo:** 1 sessão; ~1 h de CPU por comparação (1000-2000 posições).

### Fase 3 — valor de estado aprendido (alavanca principal)
1. **Log de estado genérico** (`sv`) por decisão, dos 2 lutadores, nada por nome:
   - HP% e barra de super;
   - bursts;
   - x/y, distância e distância da parede;
   - no ar ou não;
   - tipo do estado (ataque/movimento/defesa/hurt);
   - ticks até ficar livre;
   - `combo_count`;
   - projéteis vivos por dono e a distância deles;
   - nº de golpes de ataque usáveis e categorias abertas (o `_setup_usable` já calcula: "arma sacada"
     aparece como "mais golpes usáveis").
2. **Coletar ~400 partidas** v4×v4, roster vanilla mais 2-3 mods. Leva ~7 h com 4 jobs (dá pra rodar de
   noite) e serve também de linha de base.
3. **Ajuste offline** (sklearn já instalado):
   - V(s) = P(vitória | s) por regressão logística (Texel);
   - alternativa TD: o saldo de HP daqui a k decisões;
   - validação separando por partida, e por personagem fora do treino (*leave-one-character-out*,
     porque mod é personagem desconhecido).
   - **Critério de corte:** V tem que prever o resultado melhor que "saldo de HP + tick" sozinho
     (log-loss/AUC no conjunto de teste). Se não ganhar, **parar aqui**; o custo perdido é só o log.
4. **Integrar:**
   - `eval += VALUE_W × (V(s_fim_da_sim) − V(s_agora))`;
   - os pesos vêm de um `.json` lido pela IA;
   - `VALUE_W` padrão 0.
5. **Testar:** primeiro a Fase 2 (quantas decisões mudam). Depois SPRT de v4+V contra a v4 e de v4+V
   contra a crua; a meta real é passar a crua.
6. **Opcional:** re-treinar com partidas da v4+V (estilo TD-Gammon), 2-3 ciclos.

**Riscos:**
- V aprende o viés da própria v4. Mitigação: incluir partidas da crua no treino.
- As features podem não pegar o essencial. É o critério de corte do passo 3 que decide.
- Overfitting aos 5 vanilla. Mitigação: o *leave-one-character-out* e mods no conjunto.

### Fase 4 — extensão seletiva (plano B ou complemento)
- Só pros 2-3 melhores candidatos cujo fim de sim não é "quieto": projétil meu vivo, categoria nova
  aberta, oponente em hitstun ou agarrado, ou eu preso com punição possível.
- Nesses, simula mais 1 turno: a minha melhor continuação (fase 1 curta) contra a resposta mais
  provável dele.
- Custo: +6-12 sims (~150-400 ms). Cabe no prazo se a fase 1 cortar cedo os candidatos ruins.
- Diferença pro que já falhou: `PROJ_TAIL` e `SETUP_BONUS` estimavam o depois sem simular a continuação
  e sem a reação do oponente.
- Teste: Fase 2 primeiro, depois SPRT.

### Fase 5 — opcional
- Modelo do oponente por situação (faixa de distância × tipo de estado, estilo FightingICE).
- Re-testar `V4_EXPLOIT` com poder certo.
- Rende mais no 1v1 contra humano do que em v4×v4.

---

## 7. Descartado, com motivo
- **MCTS/RHEA:** precisam de milhares de sims; a nossa custa 11-37 ms (§32.1). Só volta se a sim ficar
  10-100× mais rápida, o que não dá de forma genérica com mods.
- **Deep RL / self-play** (Blade & Soul): milhões de partidas; temos ~60/h.
- **SPSA nos ~25 pesos:** o Stockfish usa 30-100 mil partidas por sessão. O Texel (Fase 3) faz o mesmo
  papel offline.
- **Mais prazo/dificuldade** (§59), **mais fidelidade da sim** (memória, §74) e **IA ou peso por
  personagem** (regra do usuário).

## 8. Armadilhas (do nosso histórico)
- Bug de instrumentação que invalida o lote inteiro (§28, §60, §64). Coberto pela Fase 1.3.
- Concluir com n pequeno (D2). Mínimo de ~50 pares, ou SPRT.
- Motor próprio × motor do oponente (D5). Comparar contra base fixa.
- RAM: 4 jobs; o Claude Code mata lote com pouca memória (§67d).
- Crash ~1,5% (o rodador refaz). Ghost 0,14% não determinístico (pode quebrar o A/A da Fase 1).
- Personagem de mod é ~3× mais lento por sim (§59). Editar `.gd` exige rodar o deploy.

## 9. Ordem sugerida
1. Fase 1 (1 sessão + 1-2 h de lote).
2. Fase 3.1-3.3, com a coleta rodando de noite (~7 h).
3. Decisão pelo critério de corte da Fase 3.3.
4. Fase 2 + Fase 3.4-3.5.
5. Fase 4, se a Fase 3 não bastar.

---

## Fontes
- FightingICE / ERHEA com modelo do oponente — https://arxiv.org/abs/2003.13949
- Tabela de ações do oponente pra MCTS (FightingICE) — https://cilab.gist.ac.kr/hp/wp-content/uploads/publications/international_conference/2017/opponent_modeling_based_on_action_table_for_mcts-based_fighting_game_ai.pdf
- MCTS + RL por limite de tempo (JAIST) — https://dspace.jaist.ac.jp/dspace/bitstream/10119/13735/4/abstract.pdf
- MCTS pra espectador (Ito et al.) — https://www.ice.ci.ritsumei.ac.jp/~ruck/PAP/gameon17-ito.pdf
- Jogos simultâneos (Bošanský, Lisý et al.) — https://cris.maastrichtuniversity.nl/en/publications/algorithms-for-computing-strategies-in-two-player-simultaneous-mo
- Double oracle + indução reversa (IJCAI 2013) — https://www.ijcai.org/Proceedings/13/Papers/018.pdf
- Portfolio Greedy Search (Churchill & Buro) — https://www.cs.mun.ca/~dchurchill/publications/pdf/combat13.pdf
- Texel tuning — https://www.chessprogramming.org/Texel%27s_Tuning_Method
- SPSA no Stockfish — https://chessprogramming.org/Stockfish%27s_Tuning_Method , https://github.com/zamar/spsa
- Fishtest (SPRT, pentanomial) — https://official-stockfish.github.io/docs/fishtest-wiki/Fishtest-Mathematics.html
- Guia de SPRT — https://dannyhammer.github.io/engine-testing-guide/sprt.html
- Efeito horizonte / quiescência — https://en.wikipedia.org/wiki/Horizon_effect , https://en.wikipedia.org/wiki/Quiescence_search
- Blade & Soul (deep RL) — https://arxiv.org/abs/1904.03821
- AI Opponent / Goon (Workshop) — https://steamcommunity.com/sharedfiles/filedetails/changelog/3293858890
