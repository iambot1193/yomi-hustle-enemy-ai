# Notas de guias da comunidade de modding (Discord YOMI), filtradas para a IA

2026-12-18. Fonte: guias colados pelo usuario. So entra o que muda algo para o EnemyAI (ver a IA,
simular certo, nao crashar). Tecnica de criar personagem/asset que nao toca a IA ficou de fora.

## Afeta a IA (acao)

| Padrao dos mods | Efeito na IA | Estado |
|---|---|---|
| Hitbox reposicionada por codigo (`h.x = oponente.x - eu.x` em `_frame_N`/`_tick`), teleporte no `_enter` (Chara Severence) | Alcance estatico do `.tscn` mente; pre-filtro da fase 1 corta o golpe por "alcance" (Severence cortado 76/101) | `REACH_PROBE` (build 132, §92): 0 acertos em 273 sondas com mods (§97), desligado |
| "Hit grab": Hitbox comum com `followup_state` (nao ThrowBox), ou `grounded/aerial_hit_state = "Grabbed"` | `_state_frame_data` so soma o dano do followup para ThrowBox (`_grab_damage`); 37 hitboxes assim nos mods instalados (Diavolo AirGrab, Yharim YAuricGrab/YAirGrab/YImpaleTry, Chara Severence/Greetings, Beast, Knight EXECUTE) ficam com dano estatico baixo | aberto: somar dano do `followup_state` de qualquer Hitbox; precisa A/B |
| Agarrao de 2 turnos (Robot AirGrab, Ruffian Handshake): o agarrado fica em `Grabbed` sem `combo_count` | Checagem de "estou em combo" que so olha `combo_count`/`CharacterHurtState` nao ve o agarrao em andamento (guia "Combo check": incluir `current_state().name == "Grabbed"`) | conferir onde a IA usa `combo_count` para decidir |
| Mira preditiva de projetil: tempo = distancia / velocidade do projetil; alvo = centro do hurtbox (`obj_local_center`) + vel do oponente * tempo / 2 | Pode gerar 1 variante de mira candidata (lead) em vez de varrer direcoes | ideia; so se o uso de mira (§62 AIM) mostrar erro |

## Afeta a simulacao (ghost) e crashes de mod

- Mods que guardam referencia a objeto (agarrao por projetil, summons) precisam de `copy_to` remapeando
  pelo `objs_map`/`obj_name` (`o.grabbedThing = o.GetObjOfID(grabbedThingID)`). Sem isso o ghost aponta
  para o objeto do jogo real: divergencia ou NIL. Confere com [ghost divergence] e §87.
- Drag scripts e "instant startup" com float em vez de `fixed` = erro de previsao (o proprio autor avisa).
  Divergencia do ghost nesses golpes e do mod, nao nossa.
- Summons que copiam estados sob demanda (`duplicate` no `change_state`, `queue_free` do anterior): o
  ghost copia um objeto com conjunto de estados diferente do real. Mesmo tipo de divergencia.
- Clash/QTE (Conqueror Haki) e trava por Steam ID (`apply_skin`, nome no singleplayer): golpe/mecanica
  que depende disso fica fora do alcance da IA; nao tratar.

## Fatos do motor confirmados pelos guias (uteis ao ler codigo)
- `host.obj_local_center(obj)` = vetor do centro do hurtbox do alvo relativo ao host.
- Hitbox x/y sao relativos ao dono (por isso o `oponente - eu`).
- `ThrowState` com `release`/`release_frame`; hitbox tipo "Throw hit" acerta o agarrado.
- `feinting` desligado afeta tambem o estado `Grabbed`.
- `get_active_hitboxes()`, `hitbox.overlaps(hurtbox)`, `state_machine.get_state(nome)`, `queue_state`.
