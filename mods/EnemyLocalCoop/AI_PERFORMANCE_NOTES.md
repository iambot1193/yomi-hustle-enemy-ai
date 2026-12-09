# Performance da IA (AIController) — Problema e Soluções

## O Problema

A IA (P2 em 2v1, P2+P4 em 2v2) decide sua jogada simulando o futuro: para cada
botão de ação disponível, ela roda uma "partida fantasma" (`ghost_game`) alguns
frames à frente pra ver o que aconteceria. Isso é caro por dois motivos que se
multiplicam:

1. **Largura da busca** — quantas combinações são testadas por decisão:
   nº de botões × nº de variantes de dados por botão (ex: `Jump` tem 8 direções,
   `Grab` tem várias combinações) × nº de passes (previsão do oponente, escolha
   própria, e no Hard um passe extra de cada).
2. **Custo por teste** — cada uma dessas combinações chama 
   `setup_ghost_game()` → `fast_copy_to()` (`game.gd:155`), que resincroniza o
   estado inteiro do jogo fantasma a partir do jogo real: `init()`,
   `change_state()` por lutador, e reinstancia (`load(...).instance()`) todo
   objeto dinâmico vivo (projéteis, hitboxes) antes de simular.

**Analogia usada**: é como um jurado de culinária que, pra dar nota em CADA
prato, desmonta e remonta a cozinha inteira do zero antes de provar uma
garfada. Provar vários pratos (testar várias jogadas) é o trabalho certo da
IA — o problema é multiplicar isso pelo custo de remontar a cozinha a cada
garfada.

### Histórico

- **Antes desta sessão**: o custo dominante era literal reinstanciação de
  `Game.tscn` inteiro a cada avaliação (não só resync de estado) — corrigido
  anteriormente (`setup_ghost_game` reaproveita a mesma instância; ver memória
  do projeto). Decisões caíram de ~10s para um patamar aceitável.
- **Otimizações Easy/Medium já existentes**: pulo do passe de previsão do
  oponente inteiro quando não há necessidade (`AIController.gd:246`), corte de
  variantes de dados por botão (`:753`), `sim_factor` reduzindo frames
  simulados por tier (`:360`).

## Soluções Aplicadas Nesta Sessão

### 1. Corte do passe redundante do Hard (aplicado, sem custo de qualidade)
`AIController.gd:266` — o modo Hard fazia um segundo passe de previsão do
oponente assumindo a jogada que a IA de fato escolheu. Se essa jogada for
`"Continue"` (a mesma suposição já usada no primeiro passe), o segundo passe
simula **exatamente o mesmo cenário de novo**. Agora ele só roda quando
`choice.action != "Continue"` — puro desperdício eliminado, zero mudança de
comportamento.

### 2. Cronômetro de decisão (aplicado, ferramenta de diagnóstico)
`AIController.gd` — `export var log_decision_time = true` + print no fim de
`make_move()`: `AI 2 decision took Xms (difficulty Y)`. Existe pra medir antes
de decidir se vale a pena investir em otimizações mais arriscadas.

## Soluções Discutidas e Descartadas (com o porquê)

| Ideia | Por que não |
|---|---|
| **Alpha-beta pruning** (podar a árvore de busca) | Não há bound barato pra saber o eval de um ramo sem simulá-lo inteiro — a única forma de saber o resultado É simular. Não tem o que podar antes de já ter pago o custo. |
| **Modelo matemático puro** (ghost sim sem SceneTree, só física/matemática) | O combate do YOMI é 100% state-machine (frame data, hitboxes, cancels, feints definidos dentro dos estados). Um modelo "leve" teria que reimplementar o motor de luta inteiro, e qualquer divergência faz a IA prever errado — troca custo real por resultado errado. |
| **Multithreading** | Depende do item anterior (a simulação mexe na SceneTree, que não é thread-safe no Godot 3), e pior: a decisão da IA faz parte do lockstep/rollback determinístico do jogo — jogar isso numa thread arrisca não-determinismo, que em netcode lockstep = dessincronização entre jogadores. |
| **Heurísticas substituindo simulação** (regras tipo `if dist < X: score = 0.9`) | Parcialmente já existe (`AIController.gd:722` descarta moves de alcance quando a distância é grande, sem simular). Expandir mais viraria trocar acurácia por velocidade — é uma opção válida mas de qualidade, não de graça, então fica em espera. |

## Solução Parada Aguardando Medição

**Pool de objetos dinâmicos** (projéteis/hitboxes reaproveitados em vez de
`queue_free()` + `load().instance()` a cada avaliação): é a continuação
natural do fix que já funcionou (reusar a instância em vez de recriar), mas
tem uma armadilha conhecida do Godot 3 — `queue_free()` não libera o nome
imediatamente, então recriar um nó com o mesmo nome (`"3_HB_0"`) no mesmo
frame pode virar `"@3_HB_0@2"` e quebrar a busca de hitbox por chave. Isso é
só necessário implementar se a medição mostrar que lutas com muitos
projéteis ainda estão lentas.

## Próximo Passo

Rodar uma partida em Hard/Boss com personagem de projéteis, ler o número que
o cronômetro imprime no console, e decidir:

- **Rápido o suficiente** → nenhuma das opções acima precisa existir (YAGNI).
- **Ainda lento, principalmente com projéteis em tela** → pool de objetos
  dinâmicos (respeitando a armadilha de nomenclatura acima).
- **Ainda lento mesmo sem projéteis** → considerar estender o corte de
  variantes / `sim_factor` do Easy/Medium para o tier Hard também — troca
  velocidade por uma IA um pouco mais fraca nesse tier, então é decisão de
  gameplay, não só de performance.
