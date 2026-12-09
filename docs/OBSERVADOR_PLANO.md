# Observador de partida — inventário + plano de teste

2026-10-30. Alvo: mod `EnemyAI` (build 43, v4). Fonte do inventário: `.gdc` do
`YourOnlyMoveIsHUSTLE.pck` decompilados (`tools/dump/pck_extract.py` +
`gdc_decompile.py`), não dedução.

## 0. Problema

Hoje só existem duas visões da partida:

- `enemyai_stats.jsonl` — **agregado por partida**, por golpe (count, dmg,
  hit, parried, blocked, frame_adv). Diz *quanto*, não *quando* nem *por quê*.
- `godot.log` — prints soltos da IA (`Options were:`, `decisao levou`, ...),
  ~90k linhas por sessão, misturados com o jogo fantasma, sem estado do
  oponente, rotaciona por sessão (§8 do ESTADO_ATUAL).

Falta a **linha do tempo turno a turno**: estado dos 2 lutadores no momento da
decisão → o que cada um escolheu → o que a IA achava que ia acontecer → o que
aconteceu de fato. Sem isso toda análise vira mineração de log (§22, §33).

## 1. Inventário — tudo que o jogo expõe

### 1.1. `game.gd` (res://game.gdc, 1873 linhas)

- **Estado global:** `current_tick`, `real_tick`, `game_started`, `game_finished`,
  `game_end_tick`, `p1_turn`/`p2_turn`, `player_actionable`, `super_active`,
  `super_freeze_ticks`, `hit_freeze`, `parry_freeze`, `is_ghost`, `ghost_game`,
  `is_in_replay`, `singleplayer`, `match_data`, `objects`/`active_objects`/`objs_map`,
  `stage_width` (via obj), `ceiling_height`/`has_ceiling`, `p1`, `p2`, `camera_zoom`, `priorities`.
- **Sinais:** `player_actionable`, `turn_started`, `actions_submitted`,
  `simulation_continue`, `game_won(winner)`, `game_ended`, `ghost_finished`,
  `ghost_my_turn`, `forfeit_started`, `playback_requested`, `zoom_changed`.
- **Funções-gancho:** `on_player_acted(action,data,extra,player)`, `on_parry(parrier)`,
  `on_block(blocker)`, `on_clash()`, `on_global_hitlag`, `on_object_spawned`,
  `_on_super_started`, `apply_hitboxes`, `process_tick`, `simulate_one_tick`,
  `undo`, `end_game`, `should_game_end`.
- **`hooks` (`$Hooks`, GameHooks.gdc)** — API de gancho nativa do jogo:
  `game_started`, `game_ended`, `pre_tick`/`post_tick`, `player_actionable(player)`,
  `player_acted(player,action,data,extra)`, `pre/post_apply_hitboxes`,
  `clashed`, `parried(parrier,attacker)`, `blocked(blocker,attacker)`,
  `global_hitlag`, `super_started`, `object_spawned`, `forfeit`, `undo`.

### 1.2. `BaseChar.gd` (lutador, 3002 linhas, ~230 vars)

- **Recursos:** `hp`, `MAX_HEALTH`, `trail_hp`, `super_meter`, `supers_available`,
  `burst_meter`, `bursts_available`, `air_movements_left`, `num_air_movements`,
  `air_option_bar`, `feints`, `num_feints`, `combo_supers`.
- **Combo/dano:** `combo_count` (de BaseObj), `combo_damage`, `combo_proration`,
  `combo_moves_used`, `hitstun_decay_combo_count`, `wall_slams`,
  `grounded_hits_taken`, `damage_taken_modifier`, `counterhit_this_turn`,
  `guard_broken_this_turn`.
- **Defesa:** `blocked_last_hit`, `blocked_last_turn`, `last_turn_block`,
  `blockstun_ticks`, `in_blockstring`, `parried`, `got_parried`, `got_blocked`,
  `parried_last_state`, `last_parry_tick`, `parry_combo`, `brace_enabled`,
  `braced_attack`, `has_hyper_armor`, `has_projectile_armor`.
- **DI:** `current_di`, `di_enabled`, `prorated_di`, `di_modifier`, `min/max_di_scaling`.
- **Turno/vantagem:** `state_interruptable`, `busy_interrupt`, `initiative`,
  `lowest_tick`, `minus_frames`, `turn_frames`, `was_my_turn`, `get_advantage()`,
  `is_in_hurt_state()`, `any_available_actions`.
- **Física/posição:** `get_pos()`, `last_vel`, `last_aerial_vel`, `on_the_ground`,
  `touching_wall`, `clipping_wall`, `colliding_with_opponent`, facing (`get_facing_int`).
- **Ação:** `queued_action`, `queued_data`, `queued_extra`, `last_action`,
  `last_input`, `previous_input`, `current_state()` (+ `state_machine.states_stack`),
  `feinting`, `stance`, `reverse_state`.
- **Penalidade/sadness:** `penalty`, `penalty_ticks`, `had_sadness`, `sadness_immunity_ticks`.
- **Sinais:** `action_selected`, `super_started`, `parried`, `got_parried`,
  `clashed`, `blocked_melee_attack(_at_frame)`, `predicted`, `forfeit`, `undo`.

### 1.3. `ObjectState.gd` (estado/golpe atual)

`state_name`, `current_tick` (frame dentro do estado), `anim_length`,
`iasa`/`interruptible_on_opponent_turn`, `has_hitboxes`, `earliest_hitbox`,
`hitbox_start_frames`, `is_grab`, `is_guard_break`, `was_blocked`,
`number_of_hits_blocked`, `get_active_hitboxes()`, `get_active_hurtboxes()`,
`has_active_or_upcoming_hitbox()`.

### 1.4. `Hitbox.gd`

`damage`, `damage_in_combo`, `chip_damage_modifier`, `hitstun_ticks`,
`hitlag_ticks`, `knockback`, `dir_x/dir_y`, `start_tick`, `active_ticks`,
`guard_break`, `parriable`, `block_punishable`, `hits_vs_*`, `knockdown`,
`hard_knockdown`, `wall_slam`, `can_counter_hit`, `is_counter_hit()`, `get_real_hitstun()`.

### 1.5. `BaseObj.gd` (projéteis e afins)

`obj_name`, `id`, `creator`/`fighter_owner`, `combo_count`, `hitlag_ticks`,
`disabled`, `invulnerable`, `projectile_invulnerable`, `throw_invulnerable`,
`state_variables`, `hitboxes`. Sinais `got_hit`, `got_hit_by_fighter`,
`got_hit_by_projectile`, `object_spawned`.

### 1.6. `ReplayManager.gd`

`frames[1|2][tick] = {action,data,extra}` — **todas as jogadas da partida por
tick**. `save_replay(...)`, `load_replay`, `undo`. Arquivos `.replay` em
`%APPDATA%\YourOnlyMoveIsHUSTLE\replay\` (último: 22/jul — desligado desde §21).

### 1.7. Nosso mod (já existe)

- `AIController.gd`: candidatos e notas por motor (v1 crua, v3 `eval_move_v3`,
  v4 `_v4_decide` + matriz mista), palpite da jogada do oponente, `decisao levou` ms.
- `game.gd`: `[MATCH_STATS]`, `enemyai_stats.jsonl`, rematch automático.

## 2. Filtro — o que serve pra analisar partida

Critério: ajuda a responder *"por que a IA fez X aqui e deu certo/errado?"*.
Cortado: cor/estilo/aura, partículas, som, câmera, Steam/rede, UI, editor.

| Grupo | Campos | Responde |
|---|---|---|
| **Contexto do turno** | tick, quem está acionável, `get_advantage()`, `lowest_tick`, `minus_frames`, `busy_interrupt`, distância x/y entre os dois, `touching_wall` | situação em que a decisão foi tomada |
| **Estado de cada lutador** | `state_name` + frame no estado, `on_the_ground`, pos, vel, facing, `is_in_hurt_state`, `combo_count`, `blockstun_ticks`, `initiative`, `feinting` | o que cada um estava fazendo |
| **Recursos** | hp, super_meter/supers, bursts, air_movements_left, feints, `penalty` | o que cada um podia gastar |
| **Ação escolhida** | action, data (DI, direção, alvo), extra, de quem | o que foi feito (`player_acted`) |
| **Cabeça da IA** | motor (v1/v3/v4), palpite do oponente, matriz v4 (pura/mista + probabilidades), ms, se estourou `MAX_DECISION_MS` | por que escolheu |
| **Desfecho do turno** | Δhp dos dois, hits (hitbox: dano, counter_hit, knockdown), parry/block/clash, quem ficou acionável primeiro (frame advantage real), combo iniciado/encerrado | o que realmente aconteceu |
| **Projéteis** | obj_name, dono, pos, ativo | zonagem (Mutant/Wizard) |
| **Replay** | `.replay` salvo por partida | eu aponto "turno 37, tick 412", você assiste exatamente ele |

**Métricas novas que isso destrava** (hoje impossíveis):
1. Acerto do palpite: palpite da IA vs `player_acted` real do oponente.
2. Acerto da simulação: Δhp/vantagem previstos vs medidos no turno.
3. Erros por situação: ex. "em `Hurt*` com combo_count>0 escolheu X" (§27 #2),
   "fuga por DI que não foge" (§27 #1), sem garimpar log.

## 3. Desenho mínimo (revisado após validação — ver §6)

- **1 arquivo novo**: `mods/EnemyAI/Observer.gd` (Node filho do `game`, só leitura).
- **Guard em todo evento**: `game.is_ghost or ReplayManager.playback`. Se
  `playback` já estiver ligado quando o Observer nasce, não abre arquivo.
  (`resimulating` NÃO serve: a IA liga ele dentro do `make_move`, `AIController.gd:1145`.)
- **Saída**: `D:/dev/yomi hustle/observer/<data>_<n>.jsonl`, append+close por turno.
- **Eventos**:
  - `match_start` — personagens, motor de cada lado, build, opções.
  - `turn` — aberto no sinal `player_actionable` (sem argumento, dispara até 2x
    por turno): dedup por `current_tick`; quem age = `p1_turn`/`p2_turn`.
    Observer conecta ANTES dos AIControllers → snapshot sai antes da decisão.
  - `act` — via `on_player_acted` (só jogo real) + `last_decision` da IA.
  - `tl` (linha do tempo) — no `simulate_one_tick` (já sobrescrito, `game.gd:500`),
    grava só quando `hp`, `state_name` ou `combo_count` de algum lado muda.
    Substitui os eventos hit/super/spawn e o `turn_end` manual.
  - `parry` / `block` / `clash` — ganchos do game; clash deduplicado por tick.
    `on_block` só vê bloqueio melee não-perfeito → bloqueio de projétil sai pela `tl`.
  - `undo` — marcador (override de `undo()`).
  - `match_end` — + custo do próprio observador (`OS.get_ticks_usec` somado).
- **Frame advantage real**: medido no `simulate_one_tick` exigindo
  `not busy_interrupt` (o `_process` atual lê `state_interruptable` forçado pelo
  jogo na abertura do turno e puxa tudo pra 0 — contamina também o `frame_adv`
  do `enemyai_stats.jsonl`). Mesma definição do `eval_move_v3` (`AIController.gd:1612`).
- **Cabeça da IA**: `last_decision` montado em `_finish_move` (`AIController.gd:1309`,
  comum aos 3 motores): motor, jogada, DI, palpite do oponente, ms, estourou?;
  na v4 também `opp_moves` + `probs`.
- **Previsto vs real (métrica 2)**: `eval_move_v3` passa a devolver também
  `damage_dealt` e `frame_advantage` (hoje locais, `AIController.gd:1612-1615`).
- **Replay**: `ReplayManager.save_replay` dentro de `_ai_on_game_won`, depois do
  check de assinatura (`game.gd:64-67`) — `game_won` repete no loop do §23.
  Seguro: só `store_var` em `user://replay/`.
- **Leitor**: `tools/analysis/observe.py <arquivo>` — linha do tempo turno a turno + métricas.

Cortado: top-N candidatos (até pedirem), campos de Hitbox (não dá pra saber
qual acertou), eventos spawn/super separados, HTML/screenshot.

## 4. Plano de teste (revisado)

🎮 = precisa você rodar partida.

### F0 — estrutural, offline
`tools/tests/test_observer.py`:
- Observer instanciado no `game.gd`; todo handler começa com o guard `is_ghost or ReplayManager.playback`.
- Overrides chamam o pai (`.on_parry(parrier)` etc.).
- Dedup de `player_actionable` por tick presente.
- `observe.py` contra jsonl sintético: métricas com valores conhecidos.
- `gdcheck.py` 0 problemas; deploy ok.

### F1 — fumaça 🎮 (1 partida)
- Arquivo com `match_start` … `match_end`, um só (replay pós-partida não gerou 2º arquivo nem eventos duplicados após `match_end`).
- **Nº de `act` de cada lado == `ReplayManager.frames[pid].size()`** (impresso no `match_end`). Exato.
- `godot.log` sem `SCRIPT ERROR` novo, sem crash.
- `.replay` salvo, 1 por partida.

### F2 — consistência (offline)
- Todo `act` dentro de um `turn`; turnos não duplicados por tick.
- hp final na `tl` == `hp_final` do `enemyai_stats.jsonl`.
- Contagem de ações e dano total do P2 batem com o stats (só esses dois — o stats mede outra janela).

### F3 — custo 🎮
- Custo do observador no `match_end` < 1 ms por turno (média).
- jsonl < 2 MB por partida.

### F4 — verdade visual 🎮
- 3 turnos escolhidos (hit, parry, decisão estranha) conferidos por você no `.replay`. 3/3.

### F5 — uso real 🎮
- Sessão do §33.5 (v4 + fix `allow_leeway`) com observador. Responder só por ele:
  a matriz mista roda? quanto o palpite acerta? onde está o `DesvioPorDI`?

## 5. Riscos

- Replay pós-partida e undo re-simulam num Game NÃO fantasma → guard com `ReplayManager.playback` (§3).
- Ordem de conexão do sinal define se snapshot sai antes da decisão.
- `got_hit` sem argumento e múltiplo por hit — não usar; `tl` cobre.
- BOM/tabs: deploy trata. Caminho fixo igual ao `_STATS_FILE`.

## 6. Validação (agente isolado, 2026-10-30)

Bloqueadores achados e já incorporados acima: guard só por `is_ghost` não
bastava (replay pós-partida, `game.gd:1584`), `player_actionable` é sinal e
dispara 2x, frame advantage enviesado pelo `_process`, F2 original era
tautológica, F3 por mediana de decisão era ruído, "decisao levou" só sai com
`debug_world_state`. Afirmações principais conferidas no código.

**Decisões do usuário (2026-10-30):**
- Undo: só marcador, sem cortar turnos desfeitos.
- Métrica 2 (previsto vs real): só v3/v4; v1 intocada (baseline, §27).
- Top-N candidatos: não por ora.
- Replay: o mod salva (`save_replay` em `_ai_on_game_won`), não depende de `enable_replay_backups`.
