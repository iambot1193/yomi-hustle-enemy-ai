extends Node2D

var target_player = null
var id = 0

var queued_action = null
var _menu_logged = false
var queued_data = null
var queued_extra = null

var ghost_game = null
var main = null
var ghost_viewport = null
var game = null
var action_buttons_cache = {}

# ponytail: contador de custo do resync do ghost (setup_ghost_game), zerado a
# cada make_move() e impresso junto com "decisao levou Nms" quando debug_state
# esta ligado -- unica peca de custo real que ainda nao foi medida (so lida
# por codigo) nas discussoes de otimizacao do motor sim.
var _resync_ms = 0
var _resync_calls = 0
var _audit_n = 0
var _ghost_new_ms = 0 # criar o ghost nesta decisao (0 = reaproveitou)
# §50 (so medida): marcas cumulativas por fase da decisao, {fase: [ms desde o
# inicio de make_move, simulacoes ate ali]} -- vai no evento de decisao do lote.
var _phase = {}
var _phase_t0 = 0
func _mark(name):
	_phase[name] = [OS.get_ticks_msec() - _phase_t0, _resync_calls]
	_tr("fase " + str(name))

func _tr(text):
	if game != null and game.get("ai_trace"):
		game.ai_tr("IA" + str(ai_id) + " " + text)

# ponytail (2026-07-31): frame data dos golpes do OPONENTE, montada 1x por
# decisao e lida por _best_available_punish_damage em toda avaliacao. Antes a
# varredura (moveset inteiro x _state_frame_data, que percorre os filhos de
# cada estado) rodava DENTRO do laco quente, uma vez por candidato: mediana do
# motor otimizado subiu 464ms -> 550ms enquanto a IA crua (intocada, grupo de
# controle) ficou parada em ~740ms. Invalidada em make_move(), nao por tick --
# o moveset do oponente nao muda no meio de uma decisao.
# Chaveada por id do lutador: em 2v2 o make_move pode retargetar o oponente, e
# um cache unico devolveria em silencio o moveset do alvo anterior.
var _punish_table = {}

# To check UIElements against to see if they have the same script as the 3 default ones
var checkable_menu = preload("res://EnemyAI/AICheckableUIData.tscn").instance()

var difficulty = 1
var experimental_speedup = true
var trash_talk = false
var generate_messages = false
# ponytail: ported from EnemyLocalCoop's diagnostic mode. Picks a legal move at
# random each turn, no ghost simulation at all — cheap, and the only "AI" that
# makes sense to run solo without the coop mod's MultiHustle overhead.
var random_ai = false



export  var _c_AI_variables = 0
# Frames simulated when evaluating a move
export var FRAMES_TO_SIMULATE = 35
# Teto de extensao (so eval_move_v3) quando o recovery do proprio candidato
# ainda nao terminou no teto normal -- evita truncar golpe aereo/recovery longo
export var FRAMES_TO_SIMULATE_MAX = 70
# §61 cauda de projetil (ver _eval_move_v3_body). 0 desliga.
# §68: custo de recurso -- desconta do eval o meter/burst que o golpe gasta
# (liquido: ganhar meter conta a favor), lido do fighter simulado, generico
# pra qualquer personagem. RES_COST 0 = desligado; ligado tambem tira a
# supressao fixa por nome dos bursts (state_specific_modifiers).
export var RES_COST = 0.0
export var METER_BAR_COST = 23.97   # §91 SPSA crua (era 20); por barra (MAX_SUPER_METER) gasta
export var BURST_COST = 45.86       # §91 SPSA crua (era 40); por burst cheio (MAX_BURST_METER) gasto
export var PROJ_TAIL_TICKS = 0  # §61: 40 no A/B; desligado ate decidir (Mutant/Ninja pioram)
export var PROJ_TAIL_WEIGHT = 0.5
# v5: cauda de objeto JA em campo (Stand, invocacao, pet) que o golpe mandou
# agir: comando do Stand libera o dono em poucos ticks e a sim parava antes do
# Stand bater -- PunchCommand do Diavolo nunca passava de nota 3 (§87).
# Segue enquanto algum objeto do evaluee estiver fora do estado de antes.
export var OBJ_TAIL_TICKS = 0
# v5 §87: golpe que liga um modo (Awakening do Vessel JJS, transformacao,
# instalacao) nao abre categoria de cancel -- muda o is_usable dos golpes do
# neutro. Conta golpes de dano usaveis antes x quando o evaluee fica livre, na
# mesma categoria (chao/ar); >= UNLOCK_MIN novos = bonus igual ao de setup.
# 0 = desligado. Pedido: IA ver/escolher todo o kit, generico.
export var UNLOCK_MIN = 0
# §64 bonus de armar (§60 itens 1-2): o dano de agarrao/setup mora no turno
# seguinte, fora do horizonte de 1 jogada. SETUP: maior dano entre golpes que
# NAO estavam disponiveis antes do candidato e ficam depois (sacar arma ->
# Shoot). GRAB: candidato termina com o oponente em "Grabbed" -> dano do melhor
# arremesso (_grab_damage). 0 desliga. Opcoes de lote por assento: setup_bonus, grab_hold.
export var SETUP_BONUS_WEIGHT = 0.3
export var GRAB_HOLD_WEIGHT = 0.8
# golpe de ataque/especial sem hitbox propria (dano mora no projetil, ex.
# Shoot2 do Cowboy) -- _state_frame_data le 0. Chute, igual FD_GRAB_FALLBACK_DAMAGE.
export var SETUP_PROJ_DAMAGE = 60
# States to not simulate
export var states_to_ignore = ["Taunt", "DefensiveBurst"]
# Stop eval immediately if a move causes hp to drop below 0
export var prevent_self_destruction = true
# Max time (ms) por chamada de get_best_move_v3 (make_move chama 2x
# por turno: previsao do oponente + escolha propria, cada uma com seu proprio
# teto). Subido de 400 -- log real (2026-07-23) mostrou "decisao levou" (soma
# das duas chamadas) estourando 500-700ms com o gate liberado (sec 17): mais
# candidato paga simulacao cara agora, e o moveset grande do Mutant (25+
# botoes) nao cabia em 400ms, entao fase 1/2 cortava no meio e caia no
# fallback "Continue" por TIMEOUT, nao por avaliacao real -- log mostrou 69/79
# decisoes em Continue numa partida so. 1500ms ainda e tranquilo pra 2 bots.
export var MAX_DECISION_MS = 1500
# §85: so o Boss pensa mais (v4 em espelho contra a crua: 4/20 com 1500, 10/20 com 6000).
# max_ms do lote vence.
const BOSS_DECISION_MS = 6000
# §77 relogio virtual (opt de lote "vclock", modo teste deterministico): os prazos
# da decisao contam sims + ticks de ghost em vez de ms de relogio -- mesma semente
# = mesmas decisoes, com ou sem carga na CPU. Custo medido no build 170 com o PC livre, 1 jogo:
# 8,7 ms/sim + 0,75 ms/tick (§99). O do §77 (20 + 1) cobrava 1,65x o real desde que a copia
# ficou rapida: no teste a IA pensava ~60% do que pensa no jogo de verdade. Mexeu na
# velocidade da copia ou da sim: medir de novo.
export var VCLOCK_SIM_MS = 10.0
export var VCLOCK_TICK_MS = 0.8
var _vclock = false
# §79 valor de estado aprendido (Fase 3.4 do docs/PLANO_FORCA_2026-12-05.md): no fim
# de cada sim, eval += VALUE_W * V(estado). V = saldo de HP (fracao do maximo, meu -
# dele) esperado daqui a ValueModel.K decisoes, aprendido de partidas v4 x v4 gravadas
# (tools/analysis/value_fit.py --export-gd). E o que o horizonte de 1 turno nao
# ve. 300 = V vale como dano real na escala do §79 (DEALT 4, TAKEN 2). 0 = desligado.
const VM = preload("res://EnemyAI/ValueModel.gd")
export var VALUE_W = 0.0
# Amount to multiply the super level of a move by at evaluation.
export var SUPER_MODIFIER = -0.5
# Amount to multiply the distance a move closes by at evaluation
export var DISTANCE_MODIFIER = 0.1
# Amount to multiply the damage a move does by at evaluation
export var DAMAGE_MODIFIER = 1
# Amount by which to multiply the frame advantage a move causes at evaluation
export var FRAME_ADVANTAGE_MODIFIER = 20

# ponytail: score v3 (eval_move_v3, so-do-caminho-otimizado) -- decidido em
# conversa: menos "correr pra manter score", mais dano/punish/combo, sem
# lógica por personagem. eval_move/get_best_move/evaluate_button (crua) nunca
# leem essas constantes, contrato de intocada continua valendo (ESTADO_ATUAL
# sec 14).
# Dano causado/recebido normalizado por %HP do alvo. Historico abaixo; valor atual:
# TAKEN 4.30 desde o build 131 (SPSA contra a crua, §91), ou seja ~1:1, nao mais 2:1.
# Subido de 2.0 -- 2026-07-22: Mutant insistia em se aproximar em vez de
# atacar porque o termo de frame_advantage (abaixo) dominava a soma inteira.
# Baixado de 6.0/1.0 -- 2026-07-27: 6:1 deixava a IA aceitar trocas ruins (ex:
# 5% dado por 20% tomado ainda pontuava positivo). 4:2 mantem a agressividade
# (ainda prefere atacar em troca igual) mas rejeita troca visivelmente ruim.
export var DAMAGE_WEIGHT_DEALT = 4.0
export var DAMAGE_WEIGHT_TAKEN = 4.30  # §91 SPSA crua (era 2.0)
# ponytail: FRAME_ADVANTAGE_MODIFIER (linha 51) e compartilhado com a IA crua
# e nao pode mudar aqui. frame_advantage e medido em frames (ate ~60), entao
# *20 (ou *2 fora de alcance) sozinho ja superava qualquer dano_pct*2 -- o
# candidato "fica seguro" sempre vencia o candidato "bate". Reduzido so na v3.
export var FRAME_ADVANTAGE_MODIFIER_V3 = 6  # §91 SPSA crua (era 4)
# §99: saidas de emergencia do sistema, que gastam o medidor de burst. Preso, o rival so tem elas no painel, e "Continue"
# nunca e candidato (_phase1_sweep), entao o cardapio previsto dele saia sempre com elas. De verdade ele usa Burst em 2-4% e
# WhiffInstantCancel em 13% das vezes que pode: a IA largava o combo e nao punia nem defendia golpe em andamento. Sem elas a
# lista fica vazia e a previsao cai no "Continue". Lutas pareadas contra a crua: +510 +-197 de HP por luta.
const OPP_HATCHES = ["Burst", "WhiffInstantCancel"]
# Desempate fraco pra nao ficar parado quando ninguem alcanca nada ainda
# (empate em dano). Nunca deve superar DAMAGE_WEIGHT_DEALT*100 (dano minimo
# real), senao volta a decidir contra um golpe que acerta.
export var APPROACH_NUDGE = 2.22  # §91 SPSA crua (era 3.0)
# Bonus de punish: oponente com frame_advantage acima deste limiar = ainda em
# recuperacao (proxy barato, sem classificar bloqueio/esquiva/erro).
export var PUNISH_FA_THRESHOLD = 5
# ponytail (2026-07-27, pedido do usuario): subido de 8.0 -- "aumentar o score
# de ataques que aumentam a vantagem de frame". Mexe aqui (so dispara em golpe
# que JA acertou e JA garantiu vantagem) em vez de FRAME_ADVANTAGE_MODIFIER_V3
# (linha 82) de proposito -- esse e compartilhado por TODO candidato, inclusive
# quem so fica parado com seguranca sem atacar, e subir ele foi exatamente o
# que causou a v3 evitando combate em 2026-07-22 (ver ai_score_tuning_verify_
# holistic). Chute inicial, calibrar com log de partida real antes de subir
# mais.
export var PUNISH_BONUS = 21.02  # §91 SPSA crua (era 14.0)
# Bonus de ficar perto o suficiente pra continuar comboando depois de garantir
# vantagem (mesma condicao do PUNISH_BONUS acima). Pedido do usuario: depois
# da vantagem de frame, ~60% do peso continua em dano/frame (PUNISH_BONUS) e
# ~40% em ficar perto pra combar mais -- 14 (PUNISH_BONUS) : 9 (este) da
# 60.9%/39.1%. E so um empate a favor de nao se afastar, nunca compete com um
# golpe que erraria por causa disso (eval_move_v3 ja descarta golpe fora de
# alcance antes de chegar aqui).
export var COMBO_PROXIMITY_WEIGHT = 30.41  # §91 SPSA crua (era 9.0)
# ponytail (2026-07-27): deixou de ser o teto inteiro (era "< 150px" fixo pra
# qualquer personagem) -- agora e so a FOLGA somada ao alcance real do golpe
# que acabou de conectar (`_state_frame_data(...).reach`), pra zona de "ainda
# perto o bastante pra continuar" escalar com o alcance de cada personagem em
# vez de um numero generico. Chute inicial pra folga, calibrar com log real.
export var COMBO_PROXIMITY_RANGE = 60.0
# Fracao do dano deste golpe somada quando ele continua um combo ja em
# andamento (opponent_is_hit) -- aditivo, nao multiplicado pelo tamanho do
# combo, pra nao virar exponencial.
export var COMBO_CONTINUE_WEIGHT = 0.05
# Bonus de abrir combo do zero (qualquer golpe de qualquer personagem) --
# maior que o de continuar, pra empurrar a IA a tentar iniciar mais.
export var COMBO_START_WEIGHT = 0.15
# ponytail (2026-07-27, pedido do usuario): em vez de uma chave dura "no hit N
# troca de estrategia", espelha a formula REAL de staling do jogo base
# (get_combo_stale, decompilada de characters/BaseChar.gd -- ver
# vanilla_combo_stale_and_di_scaling) pra fazer COMBO_CONTINUE_WEIGHT (acima)
# desbotar e FINISHER_WEIGHT (abaixo) crescer suave conforme o combo ja
# esfriou de verdade, sem numero magico fixo por personagem. Valores batem
# com o jogo real (MAX_STALES=15, piso 20%) -- exportados em vez de lidos
# direto do Fighter pra nao depender do tipo fixed-point (`fixed.*`) da base,
# que essa IA nao usa em nenhum outro lugar.
export var COMBO_STALE_MAX_HITS = 15.0
export var COMBO_STALE_FLOOR = 0.2
# Bonus de ir pro golpe de MAIOR dano (nao so continuar a sequencia) --
# cresce conforme o combo esfria (ver _combo_stale_multiplier). Em combo
# fresco (stale~1.0) contribui quase nada; em combo bem esfriado (stale~0.2)
# passa a valer mais que COMBO_CONTINUE_WEIGHT, empurrando a IA a "fechar"
# com o maior dano garantido em vez de espremer mais um hit fraco. Chute
# inicial, calibrar com log real.
export var FINISHER_WEIGHT = 0.3
# Empurra o Mutant a gastar juke_pips banked em vez de deixar capar sem uso
# (mecanica mais forte do personagem, ociosa no teto nao ajuda em nada).
export var JUKE_BANK_WEIGHT = 2.0  # §65: sem uso (trocado por JUKE_PIP_VALUE)
# §65: valor de 1 pip de juke vazio (some no teto de 6), descontado por direcao testada
export var JUKE_PIP_VALUE = 15.0
# §65: quantas direcoes testar por candidato (1 = so lado-pra-frente, comportamento antigo)
export var JUKE_DIRS_MAX = 12
# §65c teste de teto: 1 = sempre juka quando da (melhor direcao), -1 = nunca, 0 = normal
export var JUKE_FORCE = 0  # §66c: sem uso
# §66c leitor generico do painel extra: variantes (liga/desliga + direcao 8Way) testadas por finalista; 0 desliga
export var PANEL_VARIANTS_MAX = 6
# custo fixo por variante (desempate pro "sem extra"; recurso gasto a sim nao valora)
export var PANEL_VARIANT_COST = 3.0
# Extraido de Beast.gd real (tools/pck_extract.py + gdc_decompile.py, 2026-07-22):
# JUKE_SPEED=12, SIDE_JUKE_TICKS=4, fora de combo *0.7 (*1.4 extra se o juke
# for na direcao do oponente, que e sempre o caso aqui -- _juke_extra ja aponta
# pro oponente) = ~12*0.7*1.4*4 =~ 47px, o caso comum (fora de combo, estado
# neutro). Em combo sobe pra *1.25 (~60px); DashForward/AirDash multiplicam
# mais ainda, nao modelados aqui -- so relaxa o filtro da fase 1, quem decide
# se realmente conecta e a simulacao de verdade em _try_juke_variant.
export var JUKE_REACH_BONUS = 47
# "Continue" (esperar) simula sempre proximo de 0 dano/frame_advantage dentro
# da janela de FRAMES_TO_SIMULATE -- nao e uma opcao ruim na simulacao, so
# neutra, entao empata/vence contra ataques arriscados sempre que o ataque
# fecha negativo (risco de punish). Penalidade fixa so na v3 pra desempatar a
# favor de atacar quando os dois lados estao pertinho de 0.
# ponytail: DESLIGADO (2026-07-23) -- 5.0 nao mudou nada, 20.0 piorou (uso de
# Continue subiu 33.7%->58.2% e a partida virou derrota). Log real mostrou boa
# parte das decisoes de Continue vindo de resolucoes "1 chamada" em ~15ms --
# rapido demais pra ter avaliado o moveset inteiro via eval_move_v3, entao a
# penalidade aqui nunca competia com nada. A causa e outra (funil de
# candidatos antes do score, nao o score em si) -- ver investigacao em
# ESTADO_ATUAL.md antes de reativar este peso.
export var CONTINUE_PENALTY = 0.0
# ponytail: DESLIGADO (2026-07-23) -- 5 partidas reais com o peso ligado
# (0.7) deram so 1 vitoria/5 e Continue medio 47.7%, pior que o build anterior
# sem esse termo (25: 27.0%, 1 vitoria/1). Nao confirmou a hipotese --
# penalizar startup na abertura parece so reordenar qual ataque ruim perde,
# sem reduzir o gatilho real do fallback pra Continue. Ver ESTADO_ATUAL.md
# antes de reativar.
export var OPENER_STARTUP_RISK_WEIGHT = 0.0
# ponytail: folga extra do gate de fase 1 alem do alcance+juke (ESTADO_ATUAL
# sec 16, decisao "C"). So corta candidato de alcance fisicamente impossivel
# mesmo somando toda folga conhecida -- golpes com comportamento que o gate
# nao ve (projetil, charge, dash scriptado) passam e quem decide se conecta
# de verdade e eval_move_v3. Chute inicial, calibrar com log de partida real.
export var ATTACK_MISS_MARGIN = 150
# ponytail: oponente no ar pode mudar de velocidade por DI/drift durante o
# hitstun -- _closing_speed so le a velocidade ATUAL dele e extrapola linear
# (ver comentario da funcao), entao alcance calculado pra golpe de perseguicao
# aerea e menos confiavel que pra chao. Reduz a folga (nunca deixa negativa)
# em vez de tentar simular o drift de verdade (caro, mesmo motivo do
# ATTACK_MISS_MARGIN acima nao simular tudo). Log real (2026-07-27, build 27):
# AirDashForward 0/9 e AirGrab 0/4 em 3 partidas seguidas.
export var AIRBORNE_ATTACK_MARGIN_PENALTY = 80
# Bonus aditivo por acertar com especial -- separado do SUPER_MODIFIER (linha
# 45, compartilhado com a crua, penalidade fixa por nivel, nao mexe). Proxy
# via super_level_ (supers): nao ha enum de tipo "Special" acessivel sem
# extrair CharacterState.gd do vanilla, e supers e o dado mais barato ja lido
# aqui (linha ~1098). Mesmo padrao de COMBO_START/CONTINUE_WEIGHT: proporcional
# ao dano real do golpe, nao flat.
export var SPECIAL_HIT_BONUS_WEIGHT = 0.2
# Penalidade por acao que ja falhou 2x reais nesta partida -- whiff,
# bloqueado, desviado OU acertou e mesmo assim saiu no prejuizo (dano dado
# <= dano tomado na janela). Contador por acao em _action_fail_count, nao
# precisa ser 2x consecutivas nem repetir a mesma data. Ve o bookkeeping em
# make_move(). Ponytail: se manter esse estado se provar pesado, trocar por
# jitter aleatorio no eval (eval += rng.randf_range(-X, X)) -- mais barato,
# menos preciso, so ativar se necessario.
export var REPEAT_FAIL_PENALTY = 50.0
# ponytail (2026-08-18, pedido do usuario): variedade de movimento -- penaliza
# so por repetir a ultima escolha real, sem esperar 2 falhas confirmadas e sem
# exigir hitbox de dano (cobre movimento tambem, nao so ataque). Numeros
# reaproveitados do MOD_MOVE_VARIETY do EnemyLocalCoop (ver
# ai_repeats_move_needs_memory), ja validado la pro mesmo sintoma ("repeticao
# e estrutural -- a situacao se repete, o score se repete, sem mecanismo
# nenhum quebra o empate"). Ver bloco em eval_move_v3 e bookkeeping em
# _finish_move.
export var MOVE_VARIETY_WINDOW = 3
export var MOVE_VARIETY_PENALTY = 25.0
# Ruido pequeno no eval final (so eval_move_v3) pra IA nao repetir sempre a
# mesma escolha "matematicamente perfeita" -- torna previsivel/parry-avel.
export var EVAL_JITTER = 0.0
# Bonus para escapar (Burst/DefensiveBurst/Block/Parry/Roll/Dodge) quando o
# evaluee ja esta sendo combado (opponent.combo_count > 0) -- ver eval_move_v3.
export var ESCAPE_WEIGHT = 18.02  # §91 SPSA crua (era 15.0)
# ponytail (2026-07-31): ESCAPE_DI_TIE_EPSILON removido -- _best_escape_di
# escolhe so por distancia agora, o eval nao entra mais no desempate, entao o
# tunavel virou letra morta (e letra morta no config dump de enemyai_stats
# engana a leitura de log depois).
# Penalidade por terminar dentro do alcance do Burst do OPONENTE enquanto ele
# ainda tem bursts_available > 0 -- ver bloco em eval_move_v3. Escala parecida
# com ESCAPE_WEIGHT/PUNISH_BONUS: um desestimulo, nao grande o bastante pra
# vetar um combo realmente vantajoso sozinho. Chute inicial, calibrar com log
# real.
export var BURST_RANGE_RISK_WEIGHT = 12.48  # §91 SPSA crua (era 10.0)
# ponytail (2026-07-31, erro #1 "Swipe cego pro punish"): risco de tomar
# punish, em %HP do golpe que o oponente consegue encaixar na janela de
# desvantagem (ver _best_available_punish_damage e o bloco em eval_move_v3).
# Fica ABAIXO de DAMAGE_WEIGHT_TAKEN de proposito: aquele e dano que a
# simulacao viu acontecer, este e dano que o oponente PODE escolher aplicar --
# risco nao pode pesar igual a certeza. Referencia de escala: com 1.0, um
# punish de 100 num lutador de 1500 HP custa -6,7, contra +26,7 de acertar os
# mesmos 100 (mediana de eval escolhido ~32). Calibrar com log real.
export var PUNISH_RISK_WEIGHT = 1.0
# ponytail (2026-08-03, medido nas 4 partidas do build 40): DashForward e
# AirDashForward somaram 52 usos, 0 de dano dado e saldo -385. O PUNISH_RISK
# acima nao alcanca esse caso -- ele so cobra com frame_advantage < 0, e um
# dash termina neutro. Entao entrar no alcance do oponente sem ameaca nenhuma
# sai de graca, e o APPROACH_NUDGE ainda PAGA por isso. Mesma leitura estatica
# do punish, so que a janela e fixa: o oponente ja esta livre, nao ha
# desvantagem de frame pra medir. Peso separado do PUNISH_RISK_WEIGHT pra
# poder zerar um sem mexer no outro (o de cima ja esta medido e funcionando,
# §28.2).
export var APPROACH_RISK_WEIGHT = 1.0
# Janela em frames que o oponente tem pra escolher o punish da aproximacao.
# 8 = FD_THREAT_FRAMES, a mesma nocao de "chegando" que o motor frame-data ja
# usa. Chute inicial, calibrar com log real.
export var APPROACH_RISK_WINDOW = 8

# ponytail (2026-08-18, pedido do usuario -- 5 sinais de percepcao pedidos
# numa analise externa colada pelo usuario, conferidos um a um contra o
# vanilla decompilado antes de implementar): penalidade por recuar de graca
# (sem dano dos dois lados) pra DENTRO do proprio canto -- sem isso a IA nao
# sabia que "mais longe do oponente" pode significar "sem mais pra onde ir".
# `stage_width`/`collision_box` sao campos reais (game.gd decompilado,
# `p1.stage_width = stage_width` na inicializacao da partida). Ver eval_move_v3.
export var WALL_PIN_MARGIN = 100.0
export var WALL_PIN_RISK_WEIGHT = 1.0

# Bonus por acertar um oponente aereo que esta CAINDO na nossa direcao
# (get_vel().y>0, y cresce pra baixo -- mesma convencao do ceiling clamp em
# game.gd) -- sem isso "oponente a 200px no chao" e "oponente caindo em cima
# da cabeca a 200px" pontuavam igual, mesma distancia euclidiana. Ver eval_move_v3.
export var ANTI_AIR_BONUS_WEIGHT = 2.0

# Bonus pro candidato Grab quando o HISTORICO REAL do oponente (ultimas
# OPPONENT_TENDENCY_WINDOW acoes de verdade, rastreadas em game.gd) mostra
# taxa alta de defesa (Block/Parry/Roll/Dodge) -- agarrao vence bloqueio por
# regra do jogo. So dispara acima de TENDENCY_DEFEND_THRESHOLD pra nao
# reagir a ruido de amostra pequena no inicio da partida. Ver _phase1_sweep.
export var TENDENCY_GRAB_BONUS_WEIGHT = 8.0
export var TENDENCY_DEFEND_THRESHOLD = 0.4

# Bonus por atacar enquanto o oponente esta comprometido numa animacao que ja
# passou da janela ativa da propria hitbox (Hitbox.start_tick+active_ticks,
# campos reais do vanilla decompilado) e ainda nao esta livre pra agir --
# "errou e ta se recuperando", diferente do scan generico de _incoming_threat
# (que so cobre oponente JA livre). Ver _decision_ctx/_phase1_sweep.
export var WHIFF_PUNISH_BONUS_WEIGHT = 6.0

# Bonus pro balde "movement" quando a gente PERDE a corrida de velocidade
# (ameaca do oponente mais rapida que nosso melhor ataque disponivel) -- ver
# bloco "outsped" em _phase1_sweep. Pedido do usuario: nessa situacao
# reposicionar antes de trocar de frente ou de contar so com a defesa.
export var OUTSPED_MOVEMENT_BONUS_WEIGHT = 10.0

# ============================================================================
# v4 -- o turno resolvido como jogo SIMULTANEO
# ============================================================================
# YOMI Hustle e simultaneo: os dois escolhem sem ver o outro. A v3 (e a v1)
# tratam isso como turno alternado -- preve a melhor jogada do oponente, depois
# responde ELA. Best-response puro e exploitavel por construcao: contra qualquer
# previsao pontual existe uma jogada que ganha dela, e o ciclo pedra-papel-
# tesoura nunca estabiliza. O sintoma medido e o §29/§30 inteiro: a v3 nao perde
# por enxergar pouco (ela simula o motor exato), perde escolhendo mal ENTRE
# candidatos que ja simulou -- e todo conserto ate agora foi remendo no SORTEIO
# de leeway (Burst, Continue, force_defense, parry ocioso).
#
# A v4 troca a regra de decisao, nao a avaliacao: v3 inteira (mesmo
# eval_move_v3, mesmos baldes, mesmo force_defense/prune de parry/coinflip do
# Burst) rodada nos DOIS assentos -- decisao do usuario, 2026-08-06, depois de
# uma primeira versao com top-K proprio que cortava esses tres remendos. So a
# ULTIMA linha muda: em vez do sorteio aleatorio entre quem sobrou de tudo isso
# (`_v3_candidate_moves`), monta a matriz nossos-candidatos x cardapio-dele,
# resolve por regret matching e SORTEIA pela estrategia mista do equilibrio.
#
# Custo: a busca inteira nos dois assentos ja era paga pela v3 (ela roda a
# busca completa no assento do oponente pra prever). O extra e so as celulas
# fora da coluna 0 da matriz -- tipicamente pequena, porque `moves` ja saiu
# filtrada pelo leeway da v3 (poucos candidatos sobrevivem a fase 2 + patches).
# Regret matching por cima e aritmetica pura sobre a matriz pronta, custo
# desprezivel perto de uma unica chamada de eval_move_v3.
export var V4_REGRET_ITERS = 200
# ponytail (2026-10-30, medido pelo observador): o cardapio da v4 vinha do
# leeway RELATIVO da v3 (`abs(best - eval) <= best * leeway`). Com nota <= 0
# (42% das 318 decisoes de 2 partidas) a janela e <= 0 e so o melhor (ou
# empate exato) passa; com
# nota positiva (mediana ~45) a janela de 20% e ~9 pontos. Resultado: cardapio
# do oponente com 1 jogada em 295/318 decisoes, matriz mista rodou 2x. Agora o
# cardapio da v4 e o top-K por nota da fase 1, sem janela -- jogada dominada
# a propria matriz zera no equilibrio. Custo: ate K*(K-1) sims extras na matriz
# (6 com K=3), dentro do deadline que ja existe. v3 intocada (menu_k=0).
export var V4_MENU_K = 3
# ponytail (2026-10-30, build 46 medido): cardapio dele, o nosso e a matriz
# tinham cada um o proprio teto de MAX_DECISION_MS -- somados, mediana 833 ms e
# 111/348 decisoes acima de 1500. E o corte por prazo no meio da fase 2 deixava
# o NOSSO cardapio com 1 jogada (v4 virava pura sem querer). Agora um prazo so
# pra decisao inteira, repartido: cardapio dele ate 40%, o nosso ate 80%, matriz
# ate 100%. Teto conhecido: o fallback de reach_filtered/_best_escape_di nao
# olha prazo (ja era assim na v3).
export var V4_OPP_MENU_SHARE = 0.40  # §91 SPSA crua (era 0.4)
# §69: modelagem do oponente. 0 = equilibrio puro (padrao). >0 mistura a mista
# do equilibrio com a melhor resposta a frequencia REAL com que ele escolheu
# cada coluna do cardapio previsto (historico de game.gd). Generico: nao olha
# nome/personagem; agarrao contra quem defende demais sai disso sozinho.
export var V4_EXPLOIT = 0.0
# §70: calibracao online. A sim superestima o dano dado (real ~30-50% do
# previsto, todo personagem) e subestima o tomado (~1,3x). Com CALIB>0 cada
# acao NOSSA aprende na partida real/previsto (dado) e real-previsto (tomado),
# com prior do pool geral, e o eval usa o valor corrigido. 0 = desligado.
export var CALIB = 0.0
# §70d dano cujo 1o acerto vem DEPOIS do oponente ficar livre: na sim ele fica
# parado em Wait, no jogo real ganha turno e bloqueia/foge (82c: previsto 93.8,
# real 1.0, n=71). 1 = como antes; 0 = ignora esse dano.
export var LATE_HIT_WEIGHT = 1.0
# §71 "livre" sem defesa: o lutador fica livre na janela de cancel do proprio
# golpe, mas o estado so cancela pra ataque (sem Parry/Block/Roll/Dodge usavel).
# Cowboy/Mutant passam 85%/50% dos turnos livres assim (defesa 1-3% x 14-20%).
# Peso dos ticks restantes do estado somados ao tick livre na vantagem de frames.
export var DEF_LOCK_WEIGHT = 0.0
# §72 na sim, oponente que fica livre antes de mim ficava parado (Wait) ate meu
# golpe acabar (§70c). 1 = enfileira pra ele o golpe de maior dano que alcanca e
# sai antes de eu ficar livre (cancelavel/usavel no estado dele na sim).
export var OPP_PUNISH = 0
# §80 Fase 4 (extensao seletiva): EXT_W * saldo do turno seguinte simulado (pontos de eval,
# mesma escala do dano) somado na linha de cada candidato da v4. 0 = desligado; foi 1 do
# build 89 (SPRT espelho do §80: HP +242 +- 69 por par) ate o 130, 0.313 desde o 131 (§91).
# EXT_TICKS = teto da sim estendida (turno do candidato + uma acao a mais de cada lado).
export var REACH_PROBE = 0  # §92 sondas por golpe cortado por alcance (0 = desligado)
export var EXT_W = 0.313  # §91 SPSA crua (era 1.0)
export var EXT_TICKS = 120
# Orcamento proprio da extensao, POR CIMA do MAX_DECISION_MS: a fase 1 e a matriz ficam
# identicas as do motor sem extensao (no 88 ela pulava por prazo em ~47% das decisoes).
export var EXT_BUDGET_MS = 400
# 1 = lado preso com fuga usavel no menu "ocupado" (busy_interrupt_into: WhiffInstantCancel etc.)
# nao conta como preso: no jogo real ele foge, a sim (simulate_one_tick nao liga busy_interrupt)
# nao ve isso e dava o punish como certo.
export var EXT_ESCAPE = 0
# Golpe que cria objeto (projetil, invocacao, armadilha): o dano mora no objeto e chega
# depois da sim, entao a nota da fase 1 fica perto de 0 e ele cai no corte dos V4_MENU_K
# antes da extensao poder avalia-lo. Detectado pela propria sim (objeto do lutador que nao
# existia antes e segue vivo no fim), nada por nome. As 3 chaves: 0 = desligado.
# SPAWN_SLOT: se nenhum dos K melhores cria objeto, o melhor que cria troca com o ultimo
#   (troca, nao soma: 4 linhas nao cabem no EXT_BUDGET_MS e a extensao pularia todas).
#   So no nosso assento. Garante avaliacao, nao escolha.
# SPAWN_REPEAT_FREE: sem MOVE_VARIETY_PENALTY pra golpe que cria objeto enquanto outro
#   objeto nosso esta vivo (2a onda).
# MOVE_EVAL_V3: golpe do balde movimento sem direcao (varios projeteis) era refinado com
#   a nota da IA crua (100 de dano = 100 pontos; na v3 ~27) e misturado na matriz da v4.
export var SPAWN_SLOT = 0
# §84 dificuldade: chance (%) por decisao de jogar um golpe plausivel mas pior (metade de
# cima da fase 1, nunca o 1o). -1 = tabela por dificuldade; no lote, -1 = 0 (A/B de motor
# em Hard segue comparavel com os antigos). Easy (motor de frame data) nao passa por aqui.
export var ERR_PCT = -1
const ERR_BY_DIFFICULTY = [0, 40, 20, 0]
var _my_sweep = []
export var SPAWN_REPEAT_FREE = 0
export var MOVE_EVAL_V3 = 0
# AIM_FIRST: a fase 1 simula so a 1a variante de cada golpe; com 1, a 1a vira a que aponta
#   pro oponente (a do Jump era o pulo reto pra cima, e o golpe caia no corte sem testar as
#   outras direcoes). Golpe sem direcao nao muda. Mesmo numero de sims.
export var AIM_FIRST = 0
export var CALIB_PRIOR_DMG = 30.0   # peso do pool geral, em HP previsto
export var CALIB_PRIOR_USES = 3.0   # peso do pool geral, em usos
export var CALIB_DECAY = 0.9
export var V4_EXPLOIT_MIN_SAMPLES = 3
export var V4_MY_MENU_SHARE = 0.8

# ponytail (2026-07-27, pedido do usuario): lista EXPLICITA (nao reflection
# via get_property_list -- nao da pra testar isso fora do Godot rodando de
# verdade, e um filtro errado so aparece depois de deployado) dos pesos que
# valem a pena registrar por partida em enemyai_stats.jsonl (ver
# get_score_config e game.gd::_p2_score_config). Objetivo: cruzar resultado
# (HP final, %hit por acao) com o valor EXATO usado naquela partida, sem
# depender de lembrar/procurar qual build tinha qual numero. Atualizar esta
# lista ao adicionar um export var novo de tuning.
const SCORE_CONFIG_VARS = [
	"FRAME_ADVANTAGE_MODIFIER_V3", "DAMAGE_WEIGHT_DEALT", "DAMAGE_WEIGHT_TAKEN",
	"APPROACH_NUDGE", "PUNISH_FA_THRESHOLD", "PUNISH_BONUS",
	"COMBO_PROXIMITY_WEIGHT", "COMBO_PROXIMITY_RANGE",
	"COMBO_CONTINUE_WEIGHT", "COMBO_START_WEIGHT",
	"COMBO_STALE_MAX_HITS", "COMBO_STALE_FLOOR", "FINISHER_WEIGHT",
	"JUKE_BANK_WEIGHT", "JUKE_REACH_BONUS", "JUKE_PIP_VALUE", "JUKE_DIRS_MAX", "PANEL_VARIANTS_MAX", "PANEL_VARIANT_COST", "RES_COST", "METER_BAR_COST", "BURST_COST",
	"CONTINUE_PENALTY", "OPENER_STARTUP_RISK_WEIGHT", "ATTACK_MISS_MARGIN",
	"AIRBORNE_ATTACK_MARGIN_PENALTY", "SPECIAL_HIT_BONUS_WEIGHT",
	"REPEAT_FAIL_PENALTY", "TRAP_W", "MOVE_VARIETY_WINDOW", "MOVE_VARIETY_PENALTY",
	"EVAL_JITTER", "ESCAPE_WEIGHT",
	"BURST_RANGE_RISK_WEIGHT", "PUNISH_RISK_WEIGHT",
	"APPROACH_RISK_WEIGHT", "APPROACH_RISK_WINDOW",
	"V4_REGRET_ITERS",
	"WALL_PIN_MARGIN", "WALL_PIN_RISK_WEIGHT", "ANTI_AIR_BONUS_WEIGHT",
	"TENDENCY_GRAB_BONUS_WEIGHT", "TENDENCY_DEFEND_THRESHOLD",
	"WHIFF_PUNISH_BONUS_WEIGHT", "OUTSPED_MOVEMENT_BONUS_WEIGHT", "V4_MENU_K", "V4_OPP_MENU_SHARE", "V4_EXPLOIT", "V4_EXPLOIT_MIN_SAMPLES", "CALIB", "CALIB_PRIOR_DMG", "CALIB_PRIOR_USES", "CALIB_DECAY", "LATE_HIT_WEIGHT", "DEF_LOCK_WEIGHT", "OPP_PUNISH",
	"VALUE_W", "EXT_W", "EXT_TICKS", "EXT_BUDGET_MS", "EXT_ESCAPE", "SPAWN_SLOT", "REACH_PROBE", "ERR_PCT", "SPAWN_REPEAT_FREE", "MOVE_EVAL_V3", "AIM_FIRST",
]

func get_score_config():
	var cfg = {}
	for var_name in SCORE_CONFIG_VARS:
		cfg[var_name] = self.get(var_name)
	# ponytail (2026-08-06): qual MOTOR gerou a partida entra no jsonl junto com
	# os pesos. Sem isso, build com v3 e build com v4 saem com o mesmo _BUILD_TAG
	# e a leitura depois nao consegue separar -- exatamente a armadilha do §28.3
	# (confundir build com build).
	cfg["engine"] = "v4" if use_v4 else ("v3" if optimized else "v1")
	return cfg

# Rastreio da ultima decisao REAL (nao ghost) pra penalidade de repeticao --
# so usado quando optimized (v3); a crua nunca le essas vars.
var _last_real_action = null
var _last_real_opp_hp = null
var _last_real_self_hp = null
var _calib = {}        # §70 acao -> [prev_dado, real_dado, prev_tomado, real_tomado, usos] (decaidos); "*" = geral
var _last_pred = null  # §70 [n, dado, tomado] previsto pra ultima acao real
# ponytail (2026-07-31): contador POR ACAO no lugar de um streak unico. O
# streak so contava repeticao consecutiva -- golpe ruim espalhado pela
# partida (Swipe, 23 picks nunca adjacentes no log do build 34) nunca
# chegava a 2 e nunca era penalizado. Chave e o nome da acao, nao acao+data:
# variar a data era o suficiente pra escapar da penalidade antiga.
var _action_fail_count = {}
# §100: golpe nosso no neutro que custou TRAP_HP ou mais em ate 4 decisoes, guardado com o estado dos dois. Na mesma
# situacao ele perde esse HP na nota: em 199 lados de luta, repetir ali rendeu -126 por vez (36) e trocar de golpe,
# +8 (130); com o rival em outro estado, repetir rende +16. Vale o ultimo resultado, entao se desfaz sozinho.
# 0 = desliga.
export var TRAP_W = 1.0
const TRAP_HP = 50
var _traps = {}        # situacao -> HP que custou
var _open_move = null  # [situacao, hp nosso, hp dele, decisoes desde entao]
# ponytail (2026-08-18, pedido do usuario): janela curta das ultimas acoes
# REAIS (nao ghost), pra MOVE_VARIETY_PENALTY em eval_move_v3. So usado quando
# optimized -- mesma regra do resto deste bloco.
var _recent_real_actions = []

# Observador (Observer.gd): o que a IA decidiu e por que, lido no evento "act"
# do mesmo tick. _decision_info e preenchido durante a decisao (palpite do
# oponente, caminho da v4); _sim_record guarda o desfecho que eval_move_v3
# previu pra cada (jogada, palpite) -- o da jogada escolhida vai pro
# last_decision.sim, pra comparar previsto x real. So v3/v4 (v1 intocada, §27).
var last_decision = {}
var _decision_info = {}
var _sim_record = {}

# §65 alarme de recurso: chaves do extra com valor "ligado" (fora as que toda jogada manda)
func _extra_used(e):
	var out = []
	if e is Dictionary:
		for k in e:
			if not k in ["DI", "feint", "prediction", "reverse", "_pek"] and e[k] != null and e[k] != false:
				out.append(k)
	return out

func _pred_for(prefix):
	var n = 0; var d = 0; var t = 0
	for k in _sim_record:
		if k.begins_with(prefix):
			n += 1; d += _sim_record[k].dmg_dealt; t += _sim_record[k].dmg_taken
	return [n, d / max(1, n), t / max(1, n)]

# §70c previsto por golpe do oponente (media das variantes), so pro log_v4
func _cells_for(prefix):
	var acc = {}
	for k in _sim_record:
		if k.begins_with(prefix):
			var parts = k.split("|")
			var opp = parts[parts.size() - 3]
			if not acc.has(opp):
				acc[opp] = [0, 0, 0, 0]
			var r = _sim_record[k]
			acc[opp][0] += 1; acc[opp][1] += r.dmg_dealt; acc[opp][2] += r.dmg_taken
			# dano cujo 1o acerto veio depois do oponente ficar livre (na sim ele fica parado)
			if r.get("ordy") != null and r.hit > r.ordy:
				acc[opp][3] += r.dmg_dealt
	var out = {}
	for opp in acc:
		out[opp] = [acc[opp][1] / acc[opp][0], acc[opp][2] / acc[opp][0], acc[opp][3] / acc[opp][0]]
	return out

func _sim_key(seat, action, data, opp_action, opp_data, juke_dir):
	return str(seat) + "|" + str(action) + "|" + str(data) + "|" + str(opp_action) + "|" + str(opp_data) + "|" + str(juke_dir)

# Variables for /em messages
export var TICKS_BETWEEN_MESSAGES = 500
var ticks_at_last_message = 0
var starters = []
var successors = {}
var rng
var lines = []

# Modifiers for the eval of specific moves. 
# Key is the name of a state, value is a dictionary of operation and amount.
# Use either + or * operators with the given amount. 
# This modifier is the last applied thing to a move eval.
# Place the operation inside a key of "positive" or "negative" to have it only
# fire when the eval is already positive or negative.
var state_specific_modifiers = {
										"WhiffInstantCancel": {"operation": "*", "amount":0},
										"InstantCancel": {"operation": "*", "amount":0},
										"Roll": {"operation": "*", "amount":0.5},
										"Burst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										"DefensiveBurst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										"OffensiveBurst": {
											"positive":{"operation":"*", "amount":0}, 
											"negative":{"operation":"+", "amount":-999999} 
											},
										}
										
var quick_data_lookup = {
	"SuperJump":["homing"],
	"Grab":{"Dash":[true, false], "Direction":[{"x":1, "y":0}, {"x":-1, "y":0}], "Jump":[false]},
	#"DashForward":{"AutoCorrect":[true], "Distance":[{"x":0}, {"x":100}, {"x":50}]},
	"ParryHigh":["Parry"],
	"Jump":[{"x":0, "y":-100}, {"x":-87, "y":-50}, {"x":87, "y":-50}, #Largest jump in directions
		{"x":45, "y":-89}, {"x":-54, "y":-84}, #Diagonal
		{"x":0, "y":-69}, {"x":-60, "y":-35}, {"x":60, "y":-35}], #Short hops
}


var multihustle = false

# Autoplay: one controller per seat instead of one for the "AI Player" dropdown.
# game.gd stamps ai_id before add_child; 0 keeps the original single-AI behaviour.
export var ai_id = 0
var autoplay = false
var duo_seat = 0 # 2v2 contra humano: assento desta IA
var debug_state = false
# "sim" = ghost + eval_move (o motor de sempre, caro e exato). "frame" = motor
# de frame data (secao 13), gratis e aproximado -- fraco de proposito, e por
# isso o tier Easy. Definido a partir de difficulty em _ready, nao por assento:
# um duelo sim-vs-frame foi testado e o frame data nunca competiu em qualidade
# contra a busca (secao 14 do ESTADO_ATUAL) -- serve como dificuldade, nao
# como adversario equivalente.
var engine = "sim"
# §62 motor show ("dumb anime fight"): luta vistosa, nao esperta. Ver _show_move.
var show_engine = false
# EM DESENVOLVIMENTO: revelacao da jogada contra humano (game.gd ai_reveal_arm).
# Desligada e fora do menu (ModOptions.gd); so o lote liga, por assento ("reveal").
var reveal = false
var show_combo = true
var _show_rng = RandomNumberGenerator.new()
var _show_last = []
var _show_seen = {}
var _show_n = 0
# "IA simulada crua" (false, o make_move()/get_best_move() de sempre, sem
# nenhuma mudanca) contra "sim otimizada" (true): mesma simulacao, mesma
# precisao por candidato avaliado -- muda so a ORDEM de processamento
# (get_best_move_v3). Por assento, pra comparar direto no console via
# debug_state (o print de ms fica em make_move()).
var optimized = false
# v4: a v3 INTEIRA (mesma avaliacao, mesmos baldes, mesmos 3 patches de leeway)
# rodada nos dois assentos -- so a ultima linha (sorteio) vira matriz +
# estrategia mista. Liga `optimized` junto de proposito: a v4 chama
# _v3_candidate_moves por baixo, entao precisa de todo o resto da v3
# (eval_move_v3, penalidade de repeticao, gate do escape DI corrigido). So vale
# em autoplay, que e onde medimos.
var use_v4 = false


func _ready():
	
	game = get_parent()

	if game.is_ghost:
		#game.disconnect("player_actionable", self, "_start_decision_thread")
		self.queue_free()
	else:
		if main == null:
			main = find_parent("Main")
		if !multihustle and main.has_method("MultiHustle_AddData"):
			print("AI: Multihustle detected!")
			multihustle = true
			
		# Set difficulty
		var ModOptions = main.get_node("ModOptions")
		if Network.multiplayer_active:
			id = 0
			difficulty = 0
		elif ModOptions != null:
			var difficulty_int = ModOptions.get_setting("_EnemyAIOptions", "difficulty")
			# ponytail: dropped +1 to shift the whole scale down one notch —
			# each dropdown label now gets what used to be one tier below it
			# (old Easy's filters/prediction now land on Medium, etc.), and a
			# new bottom tier (0) opens up below old Easy for the "Easy" label.
			# int(): o valor salvo volta do JSON como float (2.0). `2 - id % 2` com float
			# e operador invalido -> no release vira null e o painel "PNullActionButtons"
			# nunca era achado (menu vazio, so Continue, P2 nunca travado; 2026-12-09).
			difficulty = int(difficulty_int) if difficulty_int != null and not Network.multiplayer_active else 0
			var tp_opt = ModOptions.get_setting("_EnemyAIOptions", "target_player")
			id = int(tp_opt) if tp_opt != null else 0
			if duo_seat > 0:
				id = duo_seat
				# 2v2: vale a lista da tela de personagem (game.match_data ainda e nulo aqui)
				difficulty = int(clamp(int(main.match_data.get("duo_level", difficulty)), 0, 3))
			experimental_speedup = ModOptions.get_setting("_EnemyAIOptions", "experimental_speedup")
			var rnd = ModOptions.get_setting("_EnemyAIOptions", "random_ai")
			if rnd != null:
				random_ai = rnd
			trash_talk = ModOptions.get_setting("_EnemyAIOptions", "trash_talk")
			generate_messages = ModOptions.get_setting("_EnemyAIOptions", "generate_messages")
			var dbg = ModOptions.get_setting("_EnemyAIOptions", "debug_world_state")
			if dbg != null:
				debug_state = dbg
		else:
			id = 2

		# Autoplay overrides the dropdown: this controller owns the seat game.gd
		# gave it. Online the AI is off entirely (id 0 above), so leave it alone.
		if ai_id > 0 and (not Network.multiplayer_active or Global.has_meta("ai_net_bots")):
			id = ai_id
			autoplay = true
			# Cada assento tem a propria dificuldade em autoplay -- a dropdown
			# "difficulty" de cima so vale pro modo tradicional (um humano, um
			# "AI Player"), onde so existe um assento de IA pra configurar.
			if ModOptions != null:
				var seat_difficulty = ModOptions.get_setting("_EnemyAIOptions",
					"difficulty_p1" if ai_id == 1 else "difficulty_p2")
				if seat_difficulty != null:
					difficulty = seat_difficulty
				var seat_optimized = ModOptions.get_setting("_EnemyAIOptions",
					"optimized_p1" if ai_id == 1 else "optimized_p2")
				if seat_optimized != null:
					optimized = seat_optimized
				var seat_v4 = ModOptions.get_setting("_EnemyAIOptions",
					"v4_p1" if ai_id == 1 else "v4_p2")
				if seat_v4 != null and seat_v4:
					use_v4 = true
					optimized = true
			# 2v2 online: dificuldade escolhida pelo host na tela de personagem, mesma IA do 1v1
			if Global.has_meta("ai_net_bots"):
				difficulty = int(clamp(int(game.match_data.get("duo_level", 1)), 0, 3))
				use_v4 = true
				optimized = true
			_apply_batch_seat_opts()
			# §62: modo show pelo menu do mod (o lote escolhe por assento acima)
			if not Global.has_meta("ai_batch") and not Global.has_meta("ai_net_bots"):
				var sm = ModOptions.get_setting("_EnemyAIOptions", "show_mode")
				if sm != null and sm:
					show_engine = true
		elif ModOptions != null and not Network.multiplayer_active:
			# §51 (2026-11-27, pedido do usuario: 1v1 o mais rapido possivel): o 1v1
			# contra humano rodava a IA CRUA (optimized/use_v4 so eram lidos em
			# autoplay) -- sem prazo nenhum por decisao. Agora v4 por padrao; a
			# opcao "v4_1v1" desligada volta pra crua.
			var v4_1v1 = ModOptions.get_setting("_EnemyAIOptions", "v4_1v1")
			if v4_1v1 == null or v4_1v1:
				use_v4 = true
				optimized = true
			# Crash de 2026-12-09 (3 dumps): contra humano ai_id ficava 0, e _decide le
			# game.get_player(ai_id) (log da decisao, menu, painel) -> NIL.get() mata o
			# processo no release (§2). O assento real da IA aqui e `id`.
			ai_id = id
			# duas pessoas no mesmo time: o menu P2 da tela e da 2a pessoa, e os dos bots ja nascem fora dela
			var own = duo_seat > 0 and game._duo_panel_seats(main.match_data) != [1, 2]
			if not own and (duo_seat > 2 or id > 0 and ModOptions.get_setting("_EnemyAIOptions", "hide_enemy_moves") != false):
				var hp = preload("res://EnemyAI/HidePanel.gd").new()
				hp.main = main
				hp.seat = id
				add_child(hp)
			# §93 lote com FakeHuman: forca a dificuldade (o resto do caminho segue o normal)
			if Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).has("human_difficulty"):
				difficulty = int(Global.get_meta("ai_batch").opts.human_difficulty)

		# Easy roda no motor de frame data (barato, sem ghost); Medium pra cima
		# usa a simulacao de sempre, com os knobs que ja existiam por
		# difficulty (self_leeway, frames_to_simulate, o passe extra do Hard).
		if difficulty == 3 and use_v4 and not show_engine and not _batch_seat_max_ms():
			MAX_DECISION_MS = BOSS_DECISION_MS if duo_seat == 0 else BOSS_DECISION_MS / 3 # ate 3 IAs pensam em fila
		engine = "frame" if difficulty == 0 else "sim"
		if show_engine:
			engine = "show"
			_show_rng.randomize()
			# sims do show usam o horizonte cheio (difficulty < 2 corta pra 60%)
			difficulty = max(difficulty, 2)
		var tag = engine + ("-v4" if engine == "sim" and use_v4 else "-v3" if engine == "sim" and optimized else "-crua" if engine == "sim" else "")
		print("AI ", id, ": motor ", tag, " (dificuldade ", difficulty, ", prazo ", MAX_DECISION_MS, " ms)")

		game.connect("player_actionable", self, "_start_decision_thread")
		
		if trash_talk: # Train babbler
			rng = BetterRng.new()
			
			var file = File.new()
			file.open("res://EnemyAI/messages.txt", file.READ)
			var content = file.get_as_text()
			
			lines = content.split("\n")

			for x in lines:
				var line = x.to_lower().split(" ")
				line.append("EOL")
				if len(line) >= 3:
					starters.append(line[0])

					for word_idx in range(0, len(line)-1):
						if line[word_idx] in successors:
							successors[line[word_idx]].append(line[word_idx+1])
						else:
							successors[line[word_idx]] = [line[word_idx+1]]






func _exit_tree():
	# ghost_game lives under Main (own viewport), not under this match's Game —
	# release it when the match (and this controller) ends.
	if ghost_game and is_instance_valid(ghost_game):
		ghost_game.queue_free()
		ghost_game = null
	if is_instance_valid(ghost_viewport):
		ghost_viewport.queue_free()

# §96: viewport so da IA. No GhostViewport do jogo, Main._start_ghost() libera TODO filho a cada
# turno e a cada clique do jogador: contra humano o ghost da IA era recriado (Game.tscn +
# start_game, 2 personagens) em toda decisao. O lote IA x IA nao via: desliga o painel do turno.
func _new_ghost_viewport():
	var vp = Viewport.new()
	vp.size = Vector2(640, 360)
	vp.render_target_update_mode = Viewport.UPDATE_DISABLED
	main.add_child(vp)
	return vp

func debug_print(message):
	# ponytail: era sempre no-op, mesmo com debug_state ligado -- por isso o
	# log de partida nunca teve "Options were"/"Picking", so timing e snapshot
	# de posicao. Atado ao mesmo flag que ja liga o resto do debug pra dar
	# rastro de verdade na proxima rodada.
	if debug_state:
		print(message)

		
# §51 modo lote: a fila fixa motor/dificuldade/prazo por assento sem tocar no
# _EnemyAIOptions.json do usuario. Entrada da fila: "seat1"/"seat2" =
# {"engine": "crua"|"v3"|"v4", "difficulty": 0-3, "max_ms": int}.
func _batch_opt(key):
	return Global.has_meta("ai_batch") and Global.get_meta("ai_batch").get("opts", {}).get(key, false)

func _batch_seat_opt(key):
	var s = Global.get_meta("ai_batch").get("opts", {}).get("seat" + str(ai_id))
	return s is Dictionary and s.get(key, false)

# §77 prazo da decisao: relogio de verdade, ou virtual no modo vclock. Base alta
# pra nenhum "deadline >= 0" virar "sem prazo"; contadores zeram no make_move.
func _clock_ms():
	if not _vclock:
		return OS.get_ticks_msec()
	var t = 0
	if ghost_game and is_instance_valid(ghost_game):
		var gt = ghost_game.get("ai_ghost_ticks")
		if gt != null:
			t = gt
	return 1000000 + int(_resync_calls * VCLOCK_SIM_MS + t * VCLOCK_TICK_MS)

func _batch_seat_max_ms():
	if not Global.has_meta("ai_batch"):
		return false
	var s = Global.get_meta("ai_batch").get("opts", {}).get("seat" + str(ai_id))
	return s is Dictionary and s.has("max_ms")

func _apply_batch_seat_opts():
	if not Global.has_meta("ai_batch"):
		return
	var bo = Global.get_meta("ai_batch").get("opts", {})
	_vclock = bool(bo.get("vclock", false))
	if _vclock:
		# unico RNG da decisao fora do RNG da luta (§77): semente da partida + assento
		_pv_rng.seed = hash(str(bo.get("seed", 0)) + "|" + str(ai_id))
	var s = bo.get("seat" + str(ai_id))
	if not (s is Dictionary):
		return
	if s.has("difficulty"):
		difficulty = int(s.difficulty)
	if s.has("engine"):
		show_engine = s.engine == "show"
		use_v4 = s.engine == "v4"
		optimized = s.engine == "v3" or s.engine == "v4"
	if s.has("show_combo"):
		show_combo = bool(s.show_combo)
	if s.has("show_ms"):
		SHOW_MS = int(s.show_ms)
	if s.has("max_ms"):
		MAX_DECISION_MS = int(s.max_ms)
	if s.has("proj_tail"):
		PROJ_TAIL_TICKS = int(s.proj_tail)
	if s.has("obj_tail"):
		OBJ_TAIL_TICKS = int(s.obj_tail)
	if s.has("unlock_min"):
		UNLOCK_MIN = int(s.unlock_min)
	if s.has("setup_bonus"):
		SETUP_BONUS_WEIGHT = float(s.setup_bonus)
	if s.has("grab_hold"):
		GRAB_HOLD_WEIGHT = float(s.grab_hold)
	if s.has("panel_max"):
		PANEL_VARIANTS_MAX = int(s.panel_max)
	# §65d: qualquer peso de score por assento, ex. {"w": {"DAMAGE_WEIGHT_TAKEN": 4}}
	for k in s.get("w", {}):
		if k in SCORE_CONFIG_VARS:
			set(k, int(s.w[k]) if typeof(get(k)) == TYPE_INT else float(s.w[k]))
	if s.has("juke_force"):
		JUKE_FORCE = int(s.juke_force)
	if s.has("juke_pip_value"):
		JUKE_PIP_VALUE = float(s.juke_pip_value)

func _has_live_projectile(fighter, pre):
	for o in ghost_game.objects:
		if is_instance_valid(o) and not o.disabled and not pre.has(o.obj_name) and o.has_method("get_fighter") and o.get_fighter() == fighter:
			return true
	return false

# estado de cada objeto do fighter em campo (nome -> state_name), antes da sim
func _obj_states(fighter):
	var d = {}
	for o in ghost_game.objects:
		if is_instance_valid(o) and not o.disabled and o.has_method("get_fighter") and o.get_fighter() == fighter and o.has_method("current_state") and o.current_state() != null:
			d[o.obj_name] = o.current_state().state_name
	return d

# algum objeto que ja existia saiu do estado de antes (o golpe mandou ele agir)
func _obj_acting(fighter, pre_states):
	for o in ghost_game.objects:
		if is_instance_valid(o) and not o.disabled and pre_states.has(o.obj_name) and o.has_method("get_fighter") and o.get_fighter() == fighter and o.current_state() != null and o.current_state().state_name != pre_states[o.obj_name]:
			return true
	return false

var _obj_log_n = 0
func _obj_names():
	var d = {}
	for o in ghost_game.objects:
		if is_instance_valid(o):
			d[o.obj_name] = true
	return d

var _last_human_tick = -1
func _start_decision_thread():

	# Replay/rewind reconstructs a match by re-running tick() from a recorded
	# point (vanilla game.gd process_tick: while ReplayManager.playback is true,
	# no player_actionable fires at all). The moment the reconstruction catches
	# up to the target tick, THAT SAME LINE clears ReplayManager.playback --
	# and normal live turn logic resumes on the very next tick, on the SAME
	# Game node the replay viewer is using, with our controllers still
	# attached. If a fighter is interruptable at that reconstructed instant,
	# player_actionable fires for real, and a Hard-difficulty ghost search
	# kicks off mid-replay -- the freeze this guard exists for. Checked here,
	# not at spawn time: ReplayManager.playback/resimulating/replaying_ingame
	# are the SAME globals vanilla's own emit is gated on, read synchronously
	# before the game's own post-emit reset of replaying_ingame (game.gd:1487)
	# runs, so this sees the true state of "did a replay just hand us this
	# turn" rather than a value already cleared out from under it.
	if ReplayManager.playback or ReplayManager.resimulating or ReplayManager.replaying_ingame:
		return

	# Autoplay runs one controller per seat and player_actionable is a single
	# signal on the game, so every controller wakes on every emit. Only the
	# fighter that can still act this turn decides -- without this the seat that
	# already submitted would decide again and overwrite its own submitted move.
	if autoplay and target_player and not target_player.state_interruptable:
		return
	# 2v2: o codigo do jogo reabre p1 e p2 a cada turno, mesmo ja nocauteados
	if game.duo and target_player and target_player.hp <= 0:
		return
	# Singleplayer: game.process_tick emite player_actionable uma vez pelo turno do P1 e
	# outra pelo do P2, no mesmo tick e com o mesmo estado. Contra humano a IA decidia 2x
	# (espera dobrada, log de 2026-12-09). Uma decisao por tick.
	if not autoplay and is_instance_valid(game):
		if game.current_tick == _last_human_tick:
			return
		_last_human_tick = game.current_tick

	# §56 teste "continuo": Main._on_player_actionable remonta o painel dos 2
	# lados (UILayer.activate) a cada turno -- 1 frame de ~280 ms logo depois do
	# envio. Em IA x IA ninguem usa o painel. So no lote, com opts.no_turn_ui.
	if autoplay and (_batch_opt("no_turn_ui") or (show_engine and autoplay)) and main and game.is_connected("player_actionable", main, "_on_player_actionable"):
		game.disconnect("player_actionable", main, "_on_player_actionable")

	if !target_player:
		target_player = get_parent().get_player(id)
		if target_player:
			target_player.connect("action_selected", self, "_edit_queue")
			# Undo pode devolver o mesmo tick: libera decidir de novo (ver _last_human_tick)
			for f in [target_player, target_player.opponent]:
				if is_instance_valid(f) and f.has_signal("undo"):
					f.connect("undo", self, "set", ["_last_human_tick", -1])
			print("AI: Controller ready!")
			_decide()
		else:
			print("AI: Disabled")
			get_parent().disconnect("player_actionable", self, "_start_decision_thread")
			self.queue_free()
	else:
		_decide()

func _decide():
	game.duo_think_begin(ai_id)
	_decide_inner()
	game.duo_think_end()

func _decide_inner():
	# Em autoplay o duelo de motores manda: a opcao random_ai fica salva no
	# config do usuario e um valor velho ligaria os dois lados no modo aleatorio,
	# esvaziando o experimento sem avisar.
	_apply_batch_blacklist()
	var _tf = _batch_cfg().get("opts", {}).get("trace_from")
	if _tf != null and game.current_tick >= int(_tf):
		game.ai_trace = _batch_cfg().journal_dir + "/trace.txt"
	_tr("decide t=" + str(game.current_tick))
	var decide_start_ms = OS.get_ticks_msec()
	# §60: sem o painel (no_turn_ui) ninguem chama ActionButtons.activate ->
	# update_buttons, e a visibilidade dos botoes (o menu que a IA le) ficava
	# congelada no 1o turno. So a parte que monta a visibilidade, sem o resto do painel.
	if autoplay and (_batch_opt("no_turn_ui") or (show_engine and autoplay)):
		var _ab = _buttons_for(ai_id)
		if _ab != null and _ab.fighter != null:
			_ab.update_buttons(false)
	if random_ai and not autoplay:
		_random_move()
	elif engine == "frame":
		# §95: so valia em autoplay; contra humano o Easy rodava a v4 inteira, sem nem o erro
		# proposital do Medium/Hard (ERR_BY_DIFFICULTY[0] = 0).
		_frame_data_move()
	elif engine == "show":
		_show_move()
	else:
		make_move()
	_tr("escolheu " + str(queued_action))
	# §60: menu completo do personagem uma vez por partida (mesma fonte do
	# ActionButtons.init vanilla: action_cancels + show_in_menu) pra achar golpe
	# que a IA nunca escolhe.
	if not _menu_logged and _batch_cfg() != null:
		_menu_logged = true
		var me = game.get_player(ai_id)
		var menu = {}
		for category in me.action_cancels:
			for st in me.action_cancels[category]:
				if st.show_in_menu:
					menu[st.name] = st.get("type")
		_batch_event({"ev": "menu", "seat": ai_id, "menu": menu})
		# §77: config EFETIVA do assento (o rodador confere com a pedida na fila)
		var etag = engine + ("-v4" if engine == "sim" and use_v4 else "-v3" if engine == "sim" and optimized else "-crua" if engine == "sim" else "")
		_batch_event({"ev": "cfg", "seat": ai_id, "engine": etag, "difficulty": difficulty,
			"max_ms": MAX_DECISION_MS, "vclock": _vclock, "vsim": VCLOCK_SIM_MS, "vtick": VCLOCK_TICK_MS,
			"seed": _match_seed(), "score": get_score_config()})
	# "w" = relogio no inicio da decisao: a diferenca entre dois "w" menos o "ms"
	# e o tempo que o jogo gastou fora da IA (reproducao, previa, UI) -- §49.6.
	# §60 diagnostico: botoes visiveis nesta decisao (disponivel x escolhido).
	var _avail = null
	if _batch_opt("log_avail"):
		_avail = []
		for b in _buttons_for(ai_id).buttons:
			if b.is_visible():
				_avail.append(b.action_name)
		var me2 = game.get_player(ai_id)
		_avail.append("@dist=" + str(int(me2.get_pos().x - me2.opponent.get_pos().x)))
	var _me = game.get_player(ai_id)
	_batch_event({"ev": "decision", "seat": ai_id, "t": game.current_tick,
		# sensor de loop (tools/analysis/loop_report.py): alvo, distancia, e se esta levando combo
		"foe": _me.opponent.id, "dx": _me.opponent.get_pos().x - _me.get_pos().x, "hurt": _me.opponent.combo_count > 0, "busy": _me.busy_interrupt,
		"combo": game.get_player(ai_id).combo_count, "avail": _avail,
		"action": queued_action, "ms": OS.get_ticks_msec() - decide_start_ms,
		"w": decide_start_ms, "setup": _setup_hits.duplicate(),
		# §65 Mutant: HP agora + previsao (media nos sims dessa acao) -> previsto x real
		"hp": [game.get_player(ai_id).hp, game.get_player(ai_id).opponent.hp], "juke": queued_extra.get("juke_dir") if queued_extra is Dictionary else null, "pips": game.get_player(ai_id).get("juke_pips"), "ex": _extra_used(queued_extra), "jd": _juke_diag.duplicate() if _batch_opt("log_juke") else null, "p1": _p1_diag.duplicate() if _batch_opt("log_p1") else null, "v4": {"my": _decision_info.get("my_moves"), "opp": _decision_info.get("opp_moves"), "m": _decision_info.get("matrix"), "mix": _decision_info.get("mix"), "path": _decision_info.get("v4_path"), "cell": _cells_for(str(ai_id) + "|" + str(queued_action) + "|"), "wic": _wic_diag.duplicate(), "dl": _dl_diag.duplicate(), "op": _op_diag.duplicate(), "st": game.get_player(ai_id).current_state().state_name} if _batch_opt("log_v4") else null, "pred": _pred_for(str(ai_id) + "|" + str(queued_action) + "|"),
		# teste 2 (§49.6): quanto da decisao foi copiar a partida pro ghost
		# (zerados no inicio de make_move, somados em setup_ghost_game) -- o
		# resto e simulacao dos ticks + avaliacao.
		"resync_ms": _resync_ms, "sims": _resync_calls, "gnew_ms": _ghost_new_ms,
		# §50 (so medida): cópia por parte em us (game.ai_copy_prof), ticks de
		# ghost simulados e marcas de fase [ms, sims] cumulativas.
		"copy_us": game.get("ai_copy_prof"),
		"ticks": ghost_game.get("ai_ghost_ticks") if ghost_game and is_instance_valid(ghost_game) else null,
		"phase": _phase,
		# §56: turno anterior em ms -- envio->1o tick, 1o->ultimo tick, ultimo
		# tick->esta decisao (handlers do player_actionable antes da IA), custo do envio.
		"tp": _turn_prof(decide_start_ms),
		# §77: assinatura do menu (checagem de menu congelado, §60), tempo virtual
		# gasto (vclock) e estado generico pra aprender valor (opt log_sv).
		"mh": _menu_hash(), "vms": (_clock_ms() - 1000000) if _vclock else null,
		"sv": _state_vec() if _batch_opt("log_sv") else null,
		# §79: V do estado real (value_check.py confere com o Python nas features do sv)
		"v": _value_now() if _batch_opt("log_sv") else null,
		# §80: soma da extensao por linha da v4, ou o motivo de nao ter rodado
		"ext": _decision_info.get("ext"),
		"duo": _decision_info.get("duo"),
		# golpe que entrou pela vaga reservada (SPAWN_SLOT), se houve
		"rsv": _decision_info.get("rsv"),
		# golpe que a IA teria como 1o quando errou de proposito (ERR_PCT)
		"err": _decision_info.get("err")})
	if debug_state:
		print("AI ", id, " state: ", world_state())
	if autoplay:
		# Nobody is going to press the button. on_action_submitted is exactly what
		# the UI calls, so ActionButtons' own bookkeeping runs and it forwards to
		# Fighter.on_action_selected (which is what clears state_interruptable and
		# lets the turn resolve). Deferred because we are inside game.process_tick
		# emitting player_actionable.
		# lote: opcao de assento "reveal" mostra a revelacao no autoplay (gravar video/teste)
		if Global.has_meta("ai_batch") and _batch_seat_opt("reveal") and game.has_method("ai_reveal_arm"):
			game.ai_reveal_arm(target_player, queued_action, queued_data, queued_extra)
		call_deferred("_auto_submit")
	if not autoplay and not Network.multiplayer_active and is_instance_valid(target_player) and target_player.state_interruptable:
		# Contra humano (pedido do usuario, 2026-12-09): a IA trava o proprio painel
		# sozinha; antes o humano tinha que travar o P2 e a IA so trocava a jogada.
		# UILayer.on_player_actionable espera game_paused (alguns frames) e so entao
		# chama ActionButtons.activate, que destrava o painel (active=true,
		# locked_in=false): travar antes disso era desfeito (build 101). Espera abrir.
		_submit_when_panel_open()

func _submit_when_panel_open():
	# Mesma espera do UILayer (game_paused em idle_frame) e +2 frames: o UILayer acorda
	# no mesmo idle_frame e ativa os paineis sem outro yield no singleplayer.
	# ponytail: teto de 5 s pra nao ficar preso; ai envia assim mesmo.
	var t0 = OS.get_ticks_msec()
	while is_instance_valid(game) and not game.game_paused and OS.get_ticks_msec() - t0 < 5000:
		yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	if is_instance_valid(target_player) and target_player.state_interruptable:
		if reveal and game.has_method("ai_reveal_arm"):
			game.ai_reveal_arm(target_player, queued_action, queued_data, queued_extra)
		_auto_submit()

func _turn_prof(decide_start_ms):
	var tp = game.get("ai_tp")
	if not (tp is Dictionary) or tp.sub_us == 0:
		return null
	return {"sub_first": (tp.first_us - tp.sub_us) / 1000.0,
		"ticks_wall": (tp.last_us - tp.first_us) / 1000.0, "n": tp.n,
		"last_decide": decide_start_ms - tp.last_us / 1000.0,
		"sub_cost": tp.sub_cost_us / 1000.0,
		"fr": tp.fr, "fr_max": tp.fr_max_us / 1000.0, "phys": tp.phys}

func _menu_hash():
	var names = []
	for b in _candidate_buttons_for(ai_id):
		names.append(b.action_name)
	return hash(PoolStringArray(names).join(","))

func _match_seed():
	if main and main.get("match_data") is Dictionary:
		return main.match_data.get("seed")
	return null

# §77 estado generico por decisao (opt de lote log_sv) pra aprender valor de estado
# (docs/PLANO_FORCA_2026-12-05.md, Fase 3). Nada por nome: so campos que todo
# lutador tem. Release build mata o processo em metodo chamado em NIL (§2):
# tudo checado. "menu" = botoes visiveis por tipo [mov, atk, spc, sup, def]; o
# painel do oponente so esta fresco nos motores v3/v4 (_refresh_buttons, §37).
func _state_vec():
	var me = game.get_player(ai_id)
	if not is_instance_valid(me) or not is_instance_valid(me.opponent):
		return null
	return {"me": _fighter_vec(me, me.opponent), "op": _fighter_vec(me.opponent, me)}

func _fighter_vec(f, other):
	var st = f.current_state()
	var pos = f.get_pos()
	var opos = other.get_pos()
	var cb = f.get("collision_box")
	var sw = f.get("stage_width")
	var n = [0, 0, 0, 0, 0]
	for b in _candidate_buttons_for(f.id):
		var t = b.state.get("type") if b.state != null and is_instance_valid(b.state) else null
		if t != null and t >= 0 and t < 5:
			n[t] += 1
	var objs = 0
	var near = -1
	for o in game.objects:
		if not is_instance_valid(o) or o.disabled or o.get("id") != f.id:
			continue
		objs += 1
		var p = o.get_pos()
		var d = int(sqrt(pow(p.x - opos.x, 2) + pow(p.y - opos.y, 2)))
		if near < 0 or d < near:
			near = d
	return {"hp": f.hp, "mhp": f.get("MAX_HEALTH"), "res": _res_level(f),
		"x": pos.x, "y": pos.y, "gr": f.is_grounded(),
		"wall": (sw - abs(pos.x) - cb.width) if (sw != null and cb != null) else null,
		"st": st.state_name if st != null else "", "stt": st.get("type") if st != null else null,
		"free": f.state_interruptable, "bi": f.get("busy_interrupt"), "hc": f.get("state_hit_cancellable"),
		"combo": f.combo_count, "feints": f.get("feints"), "menu": n, "objs": objs, "near": near}

# §79 features do ValueModel, mesma ordem e conta do EXPORT em value_fit.py
# (fighter_feats sem menu): 17 por lutador. g = jogo dono dos objetos (real ou ghost).
func _vfeat(f, other, g, x):
	var pos = f.get_pos()
	var opos = other.get_pos()
	var mhp = f.get("MAX_HEALTH")
	x.append(float(f.hp) / float(mhp if mhp else 1500))
	var res = _res_level(f)
	x.append(res[0])
	x.append(res[1])
	x.append(1.0 if f.is_grounded() else 0.0)
	var cb = f.get("collision_box")
	var sw = f.get("stage_width")
	x.append(min(float(sw - abs(pos.x) - cb.width), 400.0) if (sw != null and cb != null) else 400.0)
	x.append(1.0 if f.state_interruptable else 0.0)
	x.append(1.0 if f.get("busy_interrupt") else 0.0)
	x.append(1.0 if f.get("state_hit_cancellable") else 0.0)
	x.append(float(f.combo_count))
	var fe = f.get("feints")
	x.append(float(fe) if fe != null else 0.0)
	var objs = 0
	var near = -1
	for o in g.objects:
		if not is_instance_valid(o) or o.disabled or o.get("id") != f.id:
			continue
		objs += 1
		var p = o.get_pos()
		var d = int(sqrt(pow(p.x - opos.x, 2) + pow(p.y - opos.y, 2)))
		if near < 0 or d < near:
			near = d
	x.append(float(objs))
	x.append(1500.0 if near < 0 else min(float(near), 1500.0))
	var st = f.current_state()
	var stt = st.get("type") if st != null else null
	for k in range(5):
		x.append(1.0 if stt != null and stt == k else 0.0)

# §79 V(estado) do ponto de vista de `me`: soma das folhas das arvores (heap
# completo de profundidade 3, ver ValueModel.gd).
func _value(me, op, g):
	var x = []
	_vfeat(me, op, g, x)
	_vfeat(op, me, g, x)
	x.append(x[0] - x[17])
	x.append(abs(float(me.get_pos().x) - float(op.get_pos().x)))
	x.append(float(me.get_pos().y) - float(op.get_pos().y))
	var f = VM.FEAT
	var th = VM.THR
	var lv = VM.LEAF
	var v = float(VM.BASE)
	for t in range(lv.size() / 8):
		var i = 0
		for _d in range(3):
			i = 2 * i + (1 if x[f[t * 7 + i]] <= th[t * 7 + i] else 2)
		v += lv[t * 8 + i - 7]
	return v

func _value_now():
	var me = game.get_player(ai_id)
	if not is_instance_valid(me) or not is_instance_valid(me.opponent):
		return null
	return _value(me, me.opponent, game)

# The submit a human would do. Falls back to the fighter directly if the panel
# isn't there (MultiHustle moves them around, and ghosts have none).
func _auto_submit():
	_tr("envio")
	var sub_t0 = OS.get_ticks_usec()
	_auto_submit_inner()
	# §56: o turno so anda depois do ultimo envio; zera o contador de ticks aqui.
	game.ai_tp.sub_cost_us = OS.get_ticks_usec() - sub_t0
	game.ai_tp.sub_us = OS.get_ticks_usec()
	game.ai_tp.n = 0
	game.ai_tp.fr = 0
	game.ai_tp.fr_max_us = 0
	game.ai_tp.fr_prev_us = 0
	game.ai_tp.phys = 0

func _auto_submit_inner():
	var buttons = _action_buttons()
	if is_instance_valid(buttons) and buttons.has_method("on_action_submitted"):
		# §86: o jogo de 2026-12-08 ignora envio com o painel inativo, e com no_turn_ui/show
		# ninguem ativa o painel depois do 1o turno (a luta parava). So no nosso turno, pra
		# guarda do jogo contra envio duplo continuar valendo.
		if is_instance_valid(target_player) and target_player.state_interruptable:
			buttons.active = true
		buttons.on_action_submitted(queued_action, queued_data, queued_extra)
	elif is_instance_valid(target_player):
		target_player.on_action_selected(queued_action, queued_data, queued_extra)

func _action_buttons():
	return _buttons_for(id)

func _refresh_buttons(fighter_id):
	var ab = _buttons_for(fighter_id)
	if is_instance_valid(ab) and ab.get("fighter") != null and is_instance_valid(ab.fighter):
		ab.update_buttons(false)

# 2v2: o jogo so tem painel pro 1 e pro 2. O do 3 e do 4 nasce escondido, so pra IA ler o menu.
func _duo_panel(fighter_id):
	var ab = load("res://ui/ActionSelector/ActionButtons.tscn").instance()
	var pid = fighter_id + (10 if game.duo_panels != [1, 2] else 0) # id que nao e o de um menu da tela
	ab.name = "P" + str(pid) + "ActionButtons"
	ab.player_id = pid
	main.add_child(ab)
	ab.opposite_buttons = main.find_node("P" + str(fighter_id % 2 + 1) + "ActionButtons", true, false)
	_duo_panel_init(ab, fighter_id)
	ab.rect_position = Vector2(-5000, 0) # so a IA le este painel
	return ab

func _duo_panel_init(ab, fighter_id):
	var shown = Network.action_button_panels.get(fighter_id)
	ab.init(game, fighter_id)
	if shown != null:
		Network.action_button_panels[fighter_id] = shown

func _buttons_for(fighter_id):
	var action_buttons_name = "P"+str(fighter_id if game.duo else 2-fighter_id%2)+"ActionButtons"
	if game.duo and game.duo_panels != [1, 2]: # P1 e P2 da tela sao das pessoas: a IA le paineis proprios
		action_buttons_name = "P1" + str(fighter_id) + "ActionButtons"
	# 2026-12-09 (log do modo contra humano): o painel nao era achado (ab=False) -> menu
	# vazio, IA so dava Continue e nunca travava o P2. Null nao entra mais no cache
	# (1a busca cedo demais prendia null pra partida toda) e a busca nao exige owner.
	var ab = action_buttons_cache.get(action_buttons_name)
	if not is_instance_valid(ab):
		ab = main.find_node(action_buttons_name, true, false)
		if ab == null and game.duo:
			ab = _duo_panel(fighter_id)
		elif game.duo and ab.rect_position.x <= -5000 and ab.get("game") != game:
			_duo_panel_init(ab, fighter_id) # sobrou da luta anterior (revanche, ressincronizar), preso a ela
		if is_instance_valid(ab):
			action_buttons_cache[action_buttons_name] = ab
	return ab

# Os botoes que valem considerar. Mesmo filtro para os tres motores, e
# reaproveitado pra ler o painel do OPONENTE (motor de frame data antecipando
# a jogada dele -- ver _incoming_threat).
func _candidate_buttons():
	return _candidate_buttons_for(id)

func _candidate_buttons_for(fighter_id):
	var buttons = _buttons_for(fighter_id)
	var cands = []
	if not is_instance_valid(buttons):
		return cands
	for button in buttons.buttons:
		if button.is_visible() and !(button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name):
			cands.append(button)
	return cands

# Frame data dos golpes que MACHUCAM do fighter, uma entrada por botao. Montada
# uma vez por decisao (ver _punish_table) -- _state_frame_data percorre os
# filhos de cada estado, caro demais pra repetir por candidato avaliado.
func _punish_table_for(fighter):
	if not _punish_table.has(fighter.id):
		var table = []
		for button in _candidate_buttons_for(fighter.id):
			var info = _state_frame_data(button.state, fighter)
			# damage > 0 filtra movimento/defesa: sem hitbox que machuca,
			# _state_frame_data devolve startup 0 (fallback da linha ~653) e a
			# entrada passaria por "golpe instantaneo" em qualquer comparacao
			# de tempo feita depois.
			if info.damage > 0:
				info.button = button
				table.append(info)
		_punish_table[fighter.id] = table
	return _punish_table[fighter.id]

# Maior dano entre os golpes do fighter que alcancam `dist` E conseguem sair
# dentro de `window` frames -- usado pelo penalizador de punish (ver
# eval_move_v3).
#
# ponytail (2026-07-31): `window` existe pra matar o degrau da primeira versao.
# Ela penalizava por dano do MAIOR golpe em alcance sempre que frame_advantage
# < 0, entao -1 de desvantagem custava o mesmo que -30: um super de 250 de dano
# pesava igual num buraco de 1 frame, onde ele nao sai nunca. Com a janela, so
# entra golpe que de fato cabe na desvantagem -- desvantagem pequena filtra
# tudo e o castigo vira 0 sozinho, sem constante nova pra calibrar.
func _best_available_punish_damage(fighter, dist, window):
	var best_dmg = 0
	for info in _punish_table_for(fighter):
		if info.damage > best_dmg and info.reach >= dist and info.startup <= window:
			best_dmg = info.damage
	return best_dmg

# ============================================================================
# Motor "frame data" -- decide sem simular nada
# ============================================================================
# Le o que o jogo ja calculou e joga fora: as hitboxes do proprio estado do
# golpe (start_tick = startup, x+width = alcance, damage, plus_frames), a
# posicao/velocidade dos dois lados e dos projeteis. Custo: alguns loops sobre
# poucos nos, contra um resync de ghost por candidato no motor "sim". Como nao
# passa pelo fast_copy_to, tambem nao passa pelo caminho dos crashes (secao 2).
#
# O preco: e uma aproximacao linear. Nao sabe de cancelamento, feint, parede,
# nem de golpe que muda de trajetoria. E exatamente isso que o duelo mede.
const FD_W_DAMAGE = 1.0     # dano de um golpe que conecta
const FD_W_PLUS = 2.0       # vantagem de frame ao acertar
const FD_W_STARTUP = 3.0    # cada frame de startup e risco
const FD_W_GAP = 0.05       # aproximar quando nao alcanca
const FD_W_DEFEND = 60.0    # bonus defensivo quando tem coisa chegando
const FD_W_PUNISHABLE = 25.0 # penalidade por jogar algo que apanha se bloqueado
const FD_THREAT_FRAMES = 8  # "chegando" = acerta em ate N frames
const FD_GRAB_FALLBACK_DAMAGE = 40 # agarrao cujo followup nao resolveu por nome

func _frame_data_move():
	var me = target_player
	var opp = me.opponent
	# painel do turno atual (ver make_move): sem isto, os botoes sao os do turno anterior
	_refresh_buttons(id)
	_refresh_buttons(opp.id)
	var threat = _incoming_threat(me, opp)
	# §96: ameaca so adivinhada (oponente livre, algum botao dele alcanca) defende uma vez, nao
	# duas seguidas (queued_action ainda e a jogada anterior). Ela quase nunca some, e o Easy
	# repetia parry no vazio ate 13 turnos. Golpe ou projetil ja vindo continua defendendo sempre.
	var defend = threat.threatened and (threat.confirmed or not _is_defensive(str(queued_action)))
	var best_score = -999999.0
	var best_button = null
	for button in _candidate_buttons():
		var score = _score_by_frame_data(button, me, opp, defend)
		if score > best_score:
			best_score = score
			best_button = button
	queued_data = _pick_data(best_button, me, opp, threat) if best_button != null else null
	if best_button != null and _lacks_data(best_button, queued_data):
		best_button = null # data nulo em golpe com painel mata o processo (§83)
		queued_data = null
	queued_action = best_button.action_name if best_button != null else "Continue"
	var pos = me.get_pos()
	var opp_pos = opp.get_pos()
	var di = di_as_percentage_int_vec(Vector2(pos.x - opp_pos.x, pos.y - opp_pos.y).normalized())
	queued_extra = {"DI":di, "feint":false, "prediction":-1, "reverse":false}
	me.queued_action = queued_action
	me.queued_data = queued_data
	me.queued_extra = queued_extra
	if debug_state:
		print("AI ", id, " [frame] ", queued_action, " score=", best_score,
			" ameaca=", threat.threatened, " gap=", _gap(me, opp))

func _score_by_frame_data(button, me, opp, threatened):
	var info = _state_frame_data(button.state, me)
	var gap = _gap(me, opp)
	var score = 0.0
	if info.damage > 0:
		# o oponente nao fica parado: projeta a distancia no frame em que a
		# hitbox acorda, com a velocidade de agora. Linear -- e a unica projecao
		# que nao custa uma simulacao.
		var gap_at_hit = gap - _closing_speed(me, opp) * info.startup
		if info.reach >= gap_at_hit:
			score = info.damage * FD_W_DAMAGE + info.plus * FD_W_PLUS - info.startup * FD_W_STARTUP
			# o jogo ja marca por golpe se ele apanha quando bloqueado
			# (Hitbox.block_punishable) -- sem isso a IA nunca sabe que se expos.
			if info.punishable:
				score -= FD_W_PUNISHABLE
		else:
			# nao alcanca: vale pelo quanto ainda encurta
			score = -(gap_at_hit - info.reach) * FD_W_GAP
	else:
		# sem hitbox so vale por aproximar, e nunca mais do que a distancia que
		# existe (senao passar por cima do oponente pontua igual a chegar nele)
		score = min(_state_advance(button.state) + _dash_advance(button.state), max(gap, 0.0)) * FD_W_GAP
	if _is_defensive(button.action_name):
		# §96: sem ameaca a defesa perde o empate em 0 (o parry e o 1o botao da lista)
		score += FD_W_DEFEND if threatened else -FD_W_GAP
	return score

# §96: Dash.gd (vanilla) aplica a forca por codigo, entao _state_advance le 0 e a corrida
# empatava com tudo: o Easy ficava parado em parry fora de alcance (Ninja x Ninja: 721 seguidos).
func _dash_advance(state):
	if state == null or state.get("dash_speed") == null or state.get("dir_x") == null:
		return 0.0
	var by_string = float(state.get("dash_speed_string")) if state.get("dash_speed_string") != null else 0.0
	return float(state.dir_x) * (by_string if by_string != 0 else float(state.dash_speed))

# Startup, alcance, dano e vantagem de um golpe, lidos dos nos Hitbox do proprio
# estado -- sem executa-lo. start_tick e o frame em que a hitbox acorda; x/width
# sao relativos ao lutador (x positivo = pra frente). owner e o dono do estado
# (me ou opp) -- so importa pra resolver o followup do agarrao (_grab_damage).
func _state_frame_data(state, owner):
	var info = {"startup": 999, "reach": 0.0, "damage": 0, "plus": 0, "punishable": false, "hit_height": -1, "end_tick": 0}
	if state == null:
		return info
	for child in state.get_children():
		if not (child is Hitbox):
			continue
		var dmg = child.damage
		if child is ThrowBox:
			# ThrowBox tem damage 0 -- o dano de verdade mora no estado de
			# followup (ForwardThrow/BackThrow/AirDownThrow), que so existe
			# depois que a mao ja pegou. Resolvido por nome (_grab_damage);
			# sem isso a IA de frame data nunca via nem jogava nem defendia
			# agarrao, porque ele pontuava como puro movimento.
			dmg = _grab_damage(state, owner)
		elif dmg <= 0:
			# so o que machuca. Filtrar por damage tambem descarta as hitboxes
			# de tipo Detect sem precisar citar o enum -- referencia a
			# constante de classe global e o tipo de coisa que mata o script
			# inteiro em silencio (secao 8.4).
			continue
		var start = child.start_tick if child.start_tick > 0 else 1
		if start < info.startup:
			info.startup = start
		var reach = float(child.x + child.width)
		if reach > info.reach:
			info.reach = reach
		if dmg > info.damage:
			info.damage = dmg
			info.hit_height = child.hit_height
		if child.plus_frames > info.plus:
			info.plus = child.plus_frames
		if child.block_punishable:
			info.punishable = true
		# ponytail (2026-08-18, pedido do usuario): fim real da janela ativa da
		# hitbox (start_tick+active_ticks, campos do vanilla decompilado) --
		# maior entre as hitboxes que machucam, pra so considerar "acabou" quando
		# NENHUMA delas ainda pode conectar. Usado pra achar janela de punish
		# depois de whiff (ver _opponent_whiff_punish_window).
		var end = start + (child.active_ticks if child.active_ticks > 0 else 1)
		if end > info.end_tick:
			info.end_tick = end
	if info.startup > 900:
		info.startup = 0
	return info

# §64: golpes de dano que o lutador alcanca -> {nome: dano}. Base (after=false):
# tudo das categorias Grounded/Aerial que passa em is_usable + stance, ou seja,
# o que qualquer pulo/andada ja libera. After: so o que o estado atual cancela
# (mesma regra do ActionButtons.update_buttons). Shoot do Cowboy esta fora de
# Grounded e so sai do Brandish -> conta como novo. Fora: super e combo_only
# (efeito do dano, ja pago). Dano por estado cacheado por id+nome.
var _setup_dmg = {}
var _juke_diag = []  # §65h
var _op_diag = [0, 0]  # §72 sims, sims com punish injetado
var _dl_diag = [0, 0, 0]  # §71 sims, sims com trava, soma ticks (log_v4)
var _wic_diag = []  # §70c sims com oponente em WhiffInstantCancel (log_v4)
var _reach_probes = {}  # §92 "id|golpe" -> sondas feitas (corte de alcance)
var _reach_live = {}    # §92 "id|golpe" -> sonda acertou: nao corta mais por alcance
var _p1_diag = {}  # §67b motivo por botao na fase 1 (opt log_p1)
var _setup_hits = {}  # §64 diagnostico: candidatos com bonus nesta decisao (evento decision)
func _setup_usable(f, after = false):
	var out = {}
	if SETUP_BONUS_WEIGHT <= 0:
		return out
	var cats = ["Grounded", "Aerial"]
	if after:
		var st = f.state_machine.state
		if f.busy_interrupt:
			cats = st.busy_interrupt_into
		elif f.state_hit_cancellable:
			cats = st.hit_cancel_into
		else:
			cats = st.interrupt_into
	for c in cats:
		if not f.action_cancels.has(c):
			continue
		for cs in f.action_cancels[c]:
			var n = cs.state_name
			if out.has(n) or n in states_to_ignore:
				continue
			# base = so pertencer a Grounded/Aerial (sem is_usable): a
			# disponibilidade desses oscila por projetil no ar, combo, pulos
			# restantes -- 1a versao dava bonus em ~todo candidato (PistolWhip,
			# 3Combo...). "Armar" = abrir categoria que o neutro nao tem.
			if not after:
				out[n] = 1
				continue
			var key = str(f.id) + n
			if not _setup_dmg.has(key):
				var sl = cs.get("super_level_")
				_setup_dmg[key] = 0 if (sl != null and sl > 0) or cs.get("combo_only") else _setup_state_damage(cs, f)
			if _setup_dmg[key] > 0 and cs.is_usable() and cs.allowed_in_stance():
				out[n] = _setup_dmg[key]
	return out

# §87 golpes de dano usaveis agora na categoria do lugar (chao ou ar) -> {nome: dano}
func _usable_dmg(f):
	var out = {}
	var c = "Grounded" if f.is_grounded() else "Aerial"
	if not f.action_cancels.has(c):
		return out
	for cs in f.action_cancels[c]:
		var n = cs.state_name
		if n in states_to_ignore:
			continue
		var key = str(f.id) + n
		if not _setup_dmg.has(key):
			var sl = cs.get("super_level_")
			_setup_dmg[key] = 0 if (sl != null and sl > 0) or cs.get("combo_only") else _setup_state_damage(cs, f)
		if _setup_dmg[key] > 0 and cs.is_usable() and cs.allowed_in_stance():
			out[n] = _setup_dmg[key]
	return out

# §64: o estado cancela pra golpe de dano fora do neutro (Brandish -> Gun ->
# Shoot2)? Esse golpe vale pelo que arma, nao pela hitbox propria -- o filtro
# de alcance da fase 1 cortava o Brandish (0/453) antes de simular.
var _setup_state = {}
func _setup_state_damage(st, f):
	var d = _state_frame_data(st, f).damage
	if d <= 0 and (st.type == 1 or st.type == 2):
		d = SETUP_PROJ_DAMAGE
	return d
func _opens_setup(st, f):
	if st == null or SETUP_BONUS_WEIGHT <= 0:
		return false
	var key = str(f.id) + st.state_name
	if not _setup_state.has(key):
		var base = _setup_usable(f)
		var opens = false
		for c in st.interrupt_into:
			if f.action_cancels.has(c):
				for cs in f.action_cancels[c]:
					if not base.has(cs.state_name) and _setup_state_damage(cs, f) > 0:
						opens = true
		_setup_state[key] = opens
	return _setup_state[key]

# O dano do agarrao mora no estado de followup, nao na ThrowBox. Os nomes
# desses estados sao campos exportados do PROPRIO estado de grab (Grab.gd:
# forward_throw_state/back_throw_state/down_throw_state) -- convencao da base,
# nao da ThrowBox. get() em campo que nao existe devolve null sem erro, entao
# variantes de agarrao com outro formato (BiteGrab, CommandGrab...) so caem no
# fallback constante em vez de quebrar o script.
func _grab_damage(state, owner):
	var best = 0
	for prop in ["forward_throw_state", "back_throw_state", "down_throw_state"]:
		var state_name = state.get(prop)
		if typeof(state_name) == TYPE_STRING and state_name != "":
			var follow = owner.state_machine.get_state(state_name)
			if follow != null:
				for child in follow.get_children():
					if child is Hitbox and child.damage > best:
						best = child.damage
	return best if best > 0 else FD_GRAB_FALLBACK_DAMAGE

# Quanto o estado empurra pra frente. force_dir_x/force_speed sao strings de
# ponto fixo ("1.0", "12.5") declaradas no proprio estado -- leitura estatica.
func _state_advance(state):
	if state == null:
		return 0.0
	return float(state.force_speed) * float(state.force_dir_x) \
		+ float(state.enter_force_speed) * float(state.enter_force_dir_x)

# Distancia de borda a borda no eixo x (o que importa pro alcance da hitbox).
func _gap(a, b):
	var pa = a.get_pos()
	var pb = b.get_pos()
	return float(abs(pb.x - pa.x) - a.collision_box.width - b.collision_box.width)

# Velocidade com que a distancia esta encurtando agora (positivo = se aproximando).
func _closing_speed(me, opp):
	var pm = me.get_pos()
	var po = opp.get_pos()
	var vm = float(me.get_vel().x)
	var vo = float(opp.get_vel().x)
	var toward = 1.0 if po.x >= pm.x else -1.0
	return (vm - vo) * toward

# Fracao (0..1) que um hit nesta posicao do combo (0 = abrindo) ainda vale de
# dano/meter, espelhando get_combo_stale real do jogo base (decompilado de
# characters/BaseChar.gd, ver vanilla_combo_stale_and_di_scaling): decaimento
# QUADRATICO, piso em COMBO_STALE_FLOOR depois de COMBO_STALE_MAX_HITS.
func _combo_stale_multiplier(count):
	var ratio = (COMBO_STALE_MAX_HITS - min(count, COMBO_STALE_MAX_HITS)) / COMBO_STALE_MAX_HITS
	return (1.0 - COMBO_STALE_FLOOR) * ratio * ratio + COMBO_STALE_FLOOR

# Tem golpe ou projetil chegando nos proximos FD_THREAT_FRAMES frames?
#
# As duas primeiras checagens sao REATIVAS: hitbox ja ligada ou projetil ja no
# ar. A terceira e ANTECIPADA -- a diferenca real contra o motor de simulacao
# (secao 13, resposta do duelo): sim faz um passe de leitura e escolhe a
# resposta antes do oponente sequer estar no meio do golpe; frame data, sem
# simular, so pode ler o que o oponente TEM disponivel (mesmo painel de
# botoes que ele usaria pra agir) e assumir o pior dos que alcancam, quando ele
# estiver livre pra agir. Continua sem simular nada -- so olha os mesmos nos
# Hitbox estaticos, agora do lado do oponente. `state_hit_cancellable` entra
# no gate porque `game.gd:_is_ready` (mesma nocao de "livre pra agir" usada no
# resto da simulacao) conta as tres flags -- so olhar interruptable/dummy
# deixava passar batido um cancel-into-attack que so essa terceira libera.
#
# Nao para no primeiro match: varre as tres fontes e guarda a de MENOR
# "frames" (a ameaca mais rapida de verdade, nao a primeira na ordem dos
# botoes) -- um golpe de startup 2 that aparece depois de um de startup 6 na
# lista nao pode perder pro primeiro.
#
# Devolve {"threatened":bool, "hit_height":int, "frames":int, "button":Button
# ou null, "ambiguous_height":bool, "confirmed":bool}. A altura vai junto
# porque bloquear a altura errada nao bloqueia nada (BlockHeightSelector.gd:
# High/Low sao escolhas EXCLUSIVAS, nao "bloqueia os dois") --
# `ambiguous_height` marca quando duas ameacas empatam no mesmo "frames" com
# alturas diferentes, caso em que nenhum palpite de altura sozinho cobre as
# duas. `button` so vem preenchido quando a ameaca vencedora saiu do scan de
# candidatos (a unica fonte que representa uma jogada ainda nao comprometida,
# portanto substituivel por uma previsao melhor -- ver
# get_block_data_optimized). `confirmed` distingue golpe/projetil JA
# comprometido (true) de chute entre os botoes livres do oponente (false,
# so o scan de candidatos produz isso).
func _incoming_threat(me, opp):
	var best = {"threatened": false, "hit_height": -1, "frames": 999999, "button": null, "ambiguous_height": false, "confirmed": false}

	var opp_state = opp.current_state()
	if opp_state != null:
		var info = _state_frame_data(opp_state, opp)
		if info.damage > 0:
			var left = info.startup - opp_state.current_tick
			if left >= 0 and left <= FD_THREAT_FRAMES and info.reach >= _gap(opp, me):
				best = _merge_threat(best, left, info.hit_height, null, true)

	for o in game.objects:
		# objects guarda NIL e cascas desabilitadas -- as duas sao armadilha
		if not is_instance_valid(o) or o.disabled or o.id == me.id:
			continue
		var frames = _frames_to_reach(o, me)
		if frames >= 0 and frames <= FD_THREAT_FRAMES:
			var oinfo = _state_frame_data(o.current_state(), o)
			best = _merge_threat(best, frames, oinfo.hit_height, null, true)

	if opp.state_interruptable or opp.dummy_interruptable or opp.state_hit_cancellable:
		var gap = _gap(me, opp)
		for button in _candidate_buttons_for(opp.id):
			var info2 = _state_frame_data(button.state, opp)
			if info2.damage > 0 and info2.startup <= FD_THREAT_FRAMES and info2.reach >= gap:
				# ponytail (2026-07-31, erro #2 "ParryHigh/Burst mortos"): esta
				# e a ameaca ADIVINHADA -- oponente livre pra agir, nenhum
				# golpe/projetil comprometido ainda, so "algum botao dele
				# alcancaria". confirmed=false de proposito (ver uso em
				# get_block_data_optimized): apostar o timing exato do Parry
				# num chute entre TODOS os botoes do oponente e o motivo medido
				# de ParryHigh sair 0/9 real (eval alto, 0 parry) -- a simulacao
				# achava blefe mais rapido que a previsao de verdade e jogava o
				# parry contra um golpe que o oponente nunca deu.
				best = _merge_threat(best, info2.startup, info2.hit_height, button, false)

	return best

# So mantem a ameaca com MENOR "frames" (mais rapida = janela de bloqueio
# mais apertada, a que decide se o palpite de altura da tempo de reagir).
# Em empate exato, sinaliza ambiguous_height quando a altura difere -- sem
# simular nao ha como saber qual bloquear, so avisar que o palpite atual pode
# estar errado.
func _merge_threat(current, frames, hit_height, button, confirmed):
	if frames < current.frames:
		return {"threatened": true, "hit_height": hit_height, "frames": frames, "button": button, "ambiguous_height": false, "confirmed": confirmed}
	if frames == current.frames and current.threatened and hit_height != current.hit_height:
		current.ambiguous_height = true
	return current

# Complemento a _incoming_threat, so pro motor sim: ele ja tem uma previsao de
# verdade do que o oponente vai fazer (opponent_action, calculada em
# make_move() por uma leitura simulada completa) -- muito melhor que o
# _incoming_threat sozinho, que so ve golpe/projetil ja comprometido AGORA ou
# um chute cego entre TODOS os botoes do oponente (e so quando ele ja esta
# livre pra agir neste exato tick). Leitura estatica, mesmo custo dos outros
# gates de balde -- sem simular nada aqui.
func _predicted_attack_threat(me, opp, opponent_action):
	var predicted_state = opp.state_machine.get_state(opponent_action)
	if predicted_state == null:
		return false
	var info = _state_frame_data(predicted_state, opp)
	return info.damage > 0 and info.reach >= _gap(me, opp)

# ponytail (2026-08-18, pedido do usuario): janela de punish depois de whiff --
# oponente comprometido numa animacao que MACHUCA, ja passou do fim real da
# janela ativa da propria hitbox (Hitbox.start_tick+active_ticks via
# _state_frame_data.end_tick, campos reais do vanilla decompilado), e AINDA
# nao esta livre pra agir. Diferente do scan de _incoming_threat (que so cobre
# oponente JA livre) -- aqui e o caso complementar, "errou e ta se
# recuperando". current_tick e o mesmo campo que _incoming_threat ja le.
func _opponent_whiff_punish_window(me, opp):
	if opp.state_interruptable or opp.dummy_interruptable or opp.state_hit_cancellable:
		return false
	var opp_state = opp.current_state()
	if opp_state == null:
		return false
	var info = _state_frame_data(opp_state, opp)
	if info.damage <= 0:
		return false
	return opp_state.current_tick > info.end_tick and me.combo_count <= 0

func _frames_to_reach(o, me):
	var po = o.get_pos()
	var pm = me.get_pos()
	var vx = float(o.get_vel().x)
	var dx = float(pm.x - po.x)
	if vx == 0 or sign(dx) != sign(vx):
		return -1    # parado ou indo embora
	return int(abs(dx) / abs(vx))

# ponytail: por nome mesmo. Os estados defensivos da base se chamam Block*,
# Parry*, Roll, Dodge em todo personagem; se um mod usar outro nome, ele so
# deixa de ganhar o bonus -- nao quebra nada.
# §72 estado pode ser escolhido agora (lista de cancel do estado atual, como o ActionButtons)
func _ghost_can_use(f, name):
	var st = f.state_machine.state
	if st == null:
		return false
	var cats = st.busy_interrupt_into if f.busy_interrupt else (st.hit_cancel_into if f.state_hit_cancellable else st.interrupt_into)
	for c in cats:
		if not f.action_cancels.has(c):
			continue
		for cs in f.action_cancels[c]:
			if cs.state_name == name:
				return cs.is_usable() and cs.allowed_in_stance()
	return false

# lado ocupado tem algo usavel no menu "ocupado" (o mesmo que o ActionButtons mostra com busy_interrupt)
func _busy_escape(f):
	var st = f.state_machine.state
	if st == null:
		return false
	for c in st.busy_interrupt_into:
		if f.action_cancels.has(c):
			for cs in f.action_cancels[c]:
				if cs.is_usable() and cs.allowed_in_stance():
					return true
	return false

# §72 melhor punish do fighter da sim: [acao, data] ou null
func _sim_punish_pick(f, real_f, dist, window):
	var best = null
	var best_dmg = 0
	for info in _punish_table_for(real_f):
		if info.damage > best_dmg and info.reach >= dist and info.startup <= window and info.get("button") != null 				and _ghost_can_use(f, info.button.action_name):
			best_dmg = info.damage
			best = info
	if best == null:
		return null
	var pick_data = _pick_variant(best.button, real_f, real_f.opponent)
	if _lacks_data(best.button, pick_data):
		return null
	return [best.button.action_name, pick_data]

# §71 ticks ate o estado atual acabar se ele nao cancela pra nenhuma defesa usavel; 0 se cancela.
func _def_lock_ticks(f):
	var st = f.state_machine.state
	if st == null or st.get("endless") or st.get("is_hurt_state"):
		return 0
	var cats = st.busy_interrupt_into if f.busy_interrupt else (st.hit_cancel_into if f.state_hit_cancellable else st.interrupt_into)
	for c in cats:
		if not f.action_cancels.has(c):
			continue
		for cs in f.action_cancels[c]:
			if _is_defensive(cs.state_name) and cs.is_usable():
				return 0
	return max(0, st.anim_length - st.current_tick)

func _is_defensive(action_name):
	return "Block" in action_name or "Parry" in action_name \
		or "Roll" in action_name or "Dodge" in action_name

# Dado da jogada escolhida. Defensivo passa primeiro pelo caso especial do
# Parry/Block (_defensive_data); tudo o resto usa o mesmo caminho de sempre.
func _pick_data(button, me, opp, threat):
	if _is_defensive(button.action_name):
		var defensive = _defensive_data(button, me, threat)
		if defensive != null:
			return defensive
	return _pick_variant(button, me, opp)

# ParryHigh/ParryLow so tem UMA variante enumeravel: a string placeholder
# "Parry" (quick_data_lookup). O motor de simulacao resolve ela chamando
# get_block_data -- que SIMULA ate 20 frames pra achar o timing exato. Sem
# simular, a melhor leitura possivel e: altura = a da ameaca que ja lemos
# (_incoming_threat), timing = o minimo que ainda bloqueia (count 1 -- nao e
# hora de parry cronometrado, e bloqueio liso). Sem isso _pick_variant descarta
# o placeholder, sobra variante nenhuma, e o botao e submetido com data NULO --
# a IA "decide" defender e na pratica nao bloqueia nada.
func _defensive_data(button, me, threat):
	var variants = get_option_data(button.action_name, {},
		button.state.data_ui_scene if button.state != null else null, me)
	var is_parry = false
	for v in variants:
		if typeof(v) == TYPE_STRING and v == "Parry":
			is_parry = true
	if not is_parry:
		return null
	var y = 1 if threat.hit_height == Hitbox.HitHeight.Low else 0
	return {"Block Height":{"y":y}, "Melee Parry Timing":{"count":1}}

# Variante de dados sem simular: a que aponta pro oponente, senao a primeira
# usavel. "Parry" e placeholder que so get_block_data resolve -- e isso simula
# (por isso o Parry passa por _defensive_data antes de chegar aqui).
func _pick_variant(button, me, opp):
	var variants = get_option_data(button.action_name, {},
		button.state.data_ui_scene if button.state != null else null, me)
	var toward = sign(opp.get_pos().x - me.get_pos().x)
	var fallback = null
	for v in variants:
		if typeof(v) == TYPE_STRING and v == "Parry":
			continue
		if fallback == null:
			fallback = v
		if typeof(v) == TYPE_DICTIONARY and v.has("x") and v.x != 0 and sign(v.x) == toward:
			return v
	return fallback

# Everything a decision is allowed to look at, in one dict: both fighters and
# every live projectile, with the game's fixed-point position/velocity ints.
# No simulation -- this reads the live game. Pass a ghost to read a hypothetical
# one (that is what next_frame_state does).
func world_state(g = null):
	if g == null:
		g = game if game != null else get_parent()
	var s = {"tick": g.current_tick, "players": {}, "objects": []}
	for pid in [1, 2]:
		var f = g.get_player(pid)
		if not is_instance_valid(f):
			continue
		var st = f.current_state()
		s.players[pid] = {
			"pos": f.get_pos(), "vel": f.get_vel(), "hp": f.hp,
			"state": st.state_name if st != null else "",
			"grounded": f.is_grounded(), "facing": f.get_facing_int(),
			"combo": f.combo_count, "can_act": f.state_interruptable,
		}
	# game.objects holds NILs and disabled husks -- both are traps (ESTADO_ATUAL 2)
	for o in g.objects:
		if not is_instance_valid(o) or o.disabled:
			continue
		var ost = o.current_state()
		s.objects.append({
			"name": o.obj_name, "owner": o.id, "pos": o.get_pos(), "vel": o.get_vel(),
			"state": ost.state_name if ost != null else "",
			"hitboxes": o.hitboxes.size(),
		})
	return s

# The same snapshot one tick ahead, with whatever both fighters have queued.
# Costs a full ghost resync (60-270ms measured) -- eval_move already pays that
# per candidate, so use this only when a decision needs the raw lookahead.
func next_frame_state():
	setup_ghost_game()
	ghost_game.simulate_one_tick()
	return world_state(ghost_game)

# Diagnostic/lightweight mode ported from EnemyLocalCoop: pick a random legal
# move and submit it, no ghost simulation (no setup_ghost_game/eval_move), so
# it's cheap enough to run solo with zero freeze between turns.
func _random_move():
	if multihustle:
		Network.multihustle_action_button_manager.set_active_buttons(id, 2-id%2==2)
	var action_buttons = _action_buttons()

	var queued_a = "Continue"
	var queued_d = null
	var cands = []
	for button in action_buttons.buttons:
		if button.is_visible() and !(button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name):
			cands.append(button)
	if not cands.empty():
		var button = cands[_ai_randi_range(0, cands.size() - 1)]
		var variants = get_option_data(button.action_name, {}, button.state.data_ui_scene if button.state != null else null, game.get_player(id))
		var usable = []
		for v in variants:
			if not (typeof(v) == TYPE_STRING and v == "Parry"):
				usable.append(v)
		if not usable.empty():
			queued_a = button.action_name
			queued_d = usable[_ai_randi_range(0, usable.size() - 1)]
	# ponytail: keep OUR copy too. _edit_queue re-applies queued_* on every
	# action_selected, so leaving them stale here fed the fighter a null action
	# the moment anything else submitted the turn -- and _auto_submit reads them.
	queued_action = queued_a
	queued_data = queued_d
	queued_extra = null
	target_player.queued_action = queued_action
	target_player.queued_data = queued_data
	target_player.queued_extra = queued_extra
	# the visible prediction ghost is a preview for a human; autoplay has none,
	# and it rebuilds a whole Game per decision
	if not autoplay:
		main.call_deferred("_start_ghost")

# §62 motor show. Sorteio ponderado nos botoes visiveis, sem simulacao:
# - peso por tipo (CharState.ActionType): Super > Special > Attack > Movement > Defense;
# - botao raro (visivel em <20% das decisoes ate agora: tiro com arma sacada,
#   arremesso depois do agarrao, super com barra) pesa x3 -- encadeia setup
#   sem saber nada do personagem;
# - repetir golpe recente pesa menos; Continue so se nao houver nada.
# RNG proprio: o da partida (fighter.randi_range) e estado da luta, e a
# reproducao (§62 modos de lancamento) precisa da luta igual sem a IA.
const SHOW_TYPE_W = {0: 1.5, 1: 3.0, 2: 4.0, 3: 6.0, 4: 0.5}
const SHOW_K = 5
const SHOW_VARIANTS = 4
const SHOW_TOP = 3
var SHOW_MS = 400  # §63b: filho do stream usa menos (opts seatN.show_ms)
const SHOW_COMBO_W = {0: 0.4, 1: 2.0, 2: 2.0, 3: 2.0, 4: 0.1}
const SHOW_COMBO_K = 8

func _show_by_eval(a, b):
	return a.eval > b.eval
func _show_move():
	var queued_a = "Continue"
	var queued_d = null
	_show_n += 1
	# §62c: eu estou combando (oponente em hitstun) -> golpe pesa mais e, se
	# algum candidato conecta, so os que conectam entram no sorteio final.
	var comboing = show_combo and game.get_player(id).combo_count > 0
	var cands = []
	var weights = []
	var total = 0.0
	for button in _action_buttons().buttons:
		if not button.is_visible() or button.action_name == "Continue":
			continue
		if button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name:
			continue
		_show_seen[button.action_name] = _show_seen.get(button.action_name, 0) + 1
		var t = button.state.get("type") if button.state != null else 0
		var w = SHOW_TYPE_W.get(t, 1.0)
		if comboing:
			w *= SHOW_COMBO_W.get(t, 1.0)
		if _show_n >= 5 and _show_seen[button.action_name] < 0.2 * _show_n:
			w *= 3.0
		if button.action_name in _show_last:
			w *= 0.3 if _show_last.back() == button.action_name else 0.6
		cands.append(button)
		weights.append(w)
		total += w
	# §62b: sorteia ate SHOW_K golpes pelo peso de show; cada um simula ate
	# SHOW_VARIANTS miras (Geyser/aereos tem varias) e fica com a melhor. No fim
	# sorteia pelo peso de show so entre os SHOW_TOP de melhor nota -- golpe
	# vistoso, mas mirado e com sentido (nao sai no vazio pra tras).
	var deadline = OS.get_ticks_msec() + SHOW_MS
	# mesma preparacao do make_move antes de simular (sem isso: crash no 1o eval)
	if ghost_viewport == null:
		ghost_viewport = _new_ghost_viewport()
	_sim_record = {}
	_decision_info = {}
	ReplayManager.resimulating = true
	var me = game.get_player(id)
	var ai_pos = me.get_pos()
	var op_pos = me.opponent.get_pos()
	var extra = {"DI": di_as_percentage_int_vec(Vector2(ai_pos.x - op_pos.x, ai_pos.y - op_pos.y).normalized()), "feint": false, "prediction": -1, "reverse": false}
	var scored = []
	while not cands.empty() and total > 0.0 and scored.size() < (SHOW_COMBO_K if comboing else SHOW_K) and (scored.empty() or OS.get_ticks_msec() < deadline):
		var r = _show_rng.randf() * total
		var i = 0
		while i < cands.size() - 1 and r > weights[i]:
			r -= weights[i]
			i += 1
		var button = cands[i]
		var w = weights[i]
		total -= w
		cands.remove(i)
		weights.remove(i)
		var variants = []
		for v in get_option_data(button.action_name, {}, button.state.data_ui_scene if button.state != null else null, me):
			if not (typeof(v) == TYPE_STRING and v == "Parry"):
				variants.append(v)
		if variants.empty():
			continue
		var picks = [0]
		if variants.size() > 1:
			for k in range(1, SHOW_VARIANTS):
				var idx = int(k * variants.size() / SHOW_VARIANTS)
				if not idx in picks and idx < variants.size():
					picks.append(idx)
		var best = null
		for idx in picks:
			if best != null and OS.get_ticks_msec() > deadline:
				break
			var res = eval_move_v3(button.action_name, variants[idx], extra, id)
			var ev = res.eval
			if best == null or ev > best.eval:
				best = {"action": button.action_name, "data": variants[idx], "eval": ev, "w": w, "hit": res.get("damage_dealt", 0) > 0}
		scored.append(best)
	if not scored.empty():
		scored.sort_custom(self, "_show_by_eval")
		if comboing:
			var hits = []
			for c in scored:
				if c.hit:
					hits.append(c)
			if not hits.empty():
				scored = hits
		var top = scored.slice(0, min(SHOW_TOP, scored.size()) - 1)
		var tw = 0.0
		for c in top:
			tw += c.w
		var r2 = _show_rng.randf() * tw
		var pick = top[0]
		for c in top:
			r2 -= c.w
			if r2 <= 0:
				pick = c
				break
		queued_a = pick.action
		queued_d = pick.data
	ReplayManager.resimulating = false
	_show_last.append(queued_a)
	if _show_last.size() > 3:
		_show_last.pop_front()
	queued_action = queued_a
	queued_data = queued_d
	queued_extra = null
	target_player.queued_action = queued_action
	target_player.queued_data = queued_data
	target_player.queued_extra = queued_extra

func _edit_queue(_action, _data, _extra):
	target_player.queued_action = queued_action
	target_player.queued_data = queued_data
	target_player.queued_extra = queued_extra

# Monta o "extra" real de um choice (o dict que get_best_move_v3
# devolve) -- usado tanto pra fechar o queued_extra de verdade da propria IA
# quanto (novo) pra reconstruir o extra do OPONENTE previsto, que ate agora
# eval_move so recebia como action/data crus, nunca sabendo se a previsao
# envolvia feint ou Juke. feints_available e de quem o choice pertence
# (target_player.feints pra si, target_player.opponent.feints pro previsto).
func _extra_from_choice(choice, di, feints_available):
	# ponytail (2026-07-27): choice.DI (quando presente, ver _best_escape_di)
	# vence o `di` generico passado de fora -- mesmo padrao do juke_dir
	# abaixo. Sem isso, um DI de fuga escolhido por simulacao de verdade era
	# calculado, comparado, e depois JOGADO FORA na hora de montar o extra
	# real que o personagem de fato executa.
	var e = {"DI":choice.get("DI", di), "feint":choice.feint if feints_available > 0 else false, "prediction":-1, "reverse":false}
	if choice.get("pe") != null:
		e.merge(choice.pe, true)
	return e

# Decicion making code. Calls ActionSelected
func make_move():
	# sempre medido agora (era so com debug_state) -- vai pro last_decision.ms
	var decision_start_ms = OS.get_ticks_msec()
	_decision_info = {}
	_sim_record = {}
	_setup_hits = {}
	_juke_diag = []
	_wic_diag = []
	_dl_diag = [0, 0, 0]
	_op_diag = [0, 0]
	_pv_cache = {}
	_p1_diag = {}
	if _batch_opt("dump_cats") and not has_meta("cats_dumped"):
		set_meta("cats_dumped", true)
		var f = game.get_player(ai_id)
		var d = {"stance": f.stance, "cur": f.state_machine.state.state_name, "cats": {}}
		for c in f.action_cancels:
			var names = []
			for cs in f.action_cancels[c]:
				names.append(cs.state_name)
			d.cats[c] = names
		d["into"] = {}
		for n in ["Wait", "Fall", "Brandish", "ParryHigh", "Roll", "Lasso", "Idle", "Landing"]:
			var st = f.state_machine.get_state(n)
			if st:
				d.into[n] = [st.interrupt_into, st.hit_cancel_into, st.get("allowed_stances"), st.get("change_stance_to"), st.type, difficulty]
		_batch_event({"ev": "cats", "seat": ai_id, "d": d})
	_resync_ms = 0
	_resync_calls = 0
	_ghost_new_ms = 0
	_phase = {}
	_phase_t0 = decision_start_ms
	if "ai_copy_prof" in game:
		game.ai_copy_prof = {}
	if ghost_game and is_instance_valid(ghost_game) and "ai_ghost_ticks" in ghost_game:
		ghost_game.ai_ghost_ticks = 0
	_punish_table = {}

	ReplayManager.resimulating = true # Not strictly necessary but stops Godot errors
	debug_print("============================================================")

	# Bookkeeping da penalidade de repeticao (so v3/optimized) -- confere
	# como a ultima decisao REAL terminou antes de sobrescrever com a decisao
	# desta rodada.
	#
	# ponytail (2026-07-31): "falhou" era so `nao causou dano` (whiff/
	# bloqueado/desviado). Golpe que ACERTA e mesmo assim custa mais do que
	# rende contava como sucesso e ZERAVA o contador -- caso medido do Swipe
	# nas 4 partidas do build 34: 10 acertos em 23 usos, +356 dado / -919
	# tomado, penalidade nunca disparou uma vez. Regra agora compara o saldo
	# real da janela (dano dado x dano tomado), entao trade ruim tambem conta
	# como falha. Whiff continua caindo aqui (dado 0 <= tomado 0).
	if CALIB > 0 and _last_real_action != null and _last_real_action != "Continue" and _last_pred != null and _last_pred[0] > 0:
		var rd = _last_real_opp_hp - target_player.opponent.hp
		var rt = _last_real_self_hp - target_player.hp
		for k in [_last_real_action, "*"]:
			var c = _calib.get(k, [0.0, 0.0, 0.0, 0.0, 0.0])
			for i in range(5):
				c[i] *= CALIB_DECAY
			c[0] += _last_pred[1]; c[1] += rd; c[2] += _last_pred[2]; c[3] += rt; c[4] += 1.0
			_calib[k] = c
	if _open_move != null:
		var cost = _open_move[1] - target_player.hp - (_open_move[2] - target_player.opponent.hp)
		_open_move[3] += 1
		if cost >= TRAP_HP or _open_move[3] >= 4:
			_traps[_open_move[0]] = cost if cost >= TRAP_HP else 0
			_open_move = null
	if optimized and _last_real_action != null:
		var last_info = _state_frame_data(target_player.state_machine.get_state(_last_real_action), target_player)
		if last_info.damage > 0:
			var dealt = _last_real_opp_hp - target_player.opponent.hp
			var taken = _last_real_self_hp - target_player.hp
			if dealt <= taken:
				_action_fail_count[_last_real_action] = _action_fail_count.get(_last_real_action, 0) + 1
			else:
				_action_fail_count[_last_real_action] = 0

	# Prepare variables for prediction setup
	if game == null:
		game = get_parent()
	if ghost_viewport == null:
		ghost_viewport = _new_ghost_viewport()

	# ponytail (2026-10-30, achado pelo observador, decisao do usuario: so v3/v4):
	# os candidatos saem de button.is_visible() do painel de cada lado, e quem
	# atualiza o painel e UILayer.on_player_actionable -- conectado DEPOIS da IA
	# (main.setup_game_deferred conecta apos o add_child do Game) e ainda espera
	# game_paused. Ou seja a IA decidia com os botoes do turno ANTERIOR dos dois
	# lados: build 47, 156/360 cardapios vazios sem testar botao nenhum, palpite
	# "Continue" em 140 decisoes, 91 delas com o oponente fazendo outra coisa.
	# update_buttons e a mesma funcao que o jogo chama ao abrir o turno (calcula
	# visibilidade do estado ATUAL do lutador); efeito colateral so de UI, e o
	# jogo repete a chamada logo depois. v1 crua fica com o painel velho (§27).
	if optimized:
		_tr("painel proprio")
		_refresh_buttons(id)
		_tr("painel do oponente")
		_refresh_buttons(target_player.opponent.id)
		_tr("painel ok")
	elif _batch_opt("crua_fresh"):
		_refresh_buttons(id)
		_refresh_buttons(target_player.opponent.id)
	
	var previous_actionbutton_ids = []
	if multihustle:
		var closest_dist = 999999
		var closest_opponent = target_player.opponent
		for player in game.players.values():
			if player != self:
				var opponent_dist = sqrt(pow(player.get_pos().x - target_player.get_pos().x, 2) + pow(player.get_pos().y - target_player.get_pos().y, 2))
				if opponent_dist < closest_dist:
					closest_opponent = player
					closest_dist = opponent_dist
		target_player.opponent = closest_opponent
		debug_print("AI of ID " + str(id) + " chooses to target player ID " + str(target_player.opponent.id))
		previous_actionbutton_ids.append(main.find_node("P"+str(2-id%2)+"ActionButtons").GetRealID())
		previous_actionbutton_ids.append(main.find_node("P"+str(2-(1+id)%2)+"ActionButtons").GetRealID())
	
	# Do DI
	var ai_pos = target_player.get_pos()
	var opponent_pos = target_player.opponent.get_pos()
	var di = di_as_percentage_int_vec(Vector2(ai_pos.x - opponent_pos.x, ai_pos.y - opponent_pos.y).normalized())
	var temp_extra = {"DI":di, "feint":false, "prediction":-1, "reverse":false}
	
	
	var choice = {"action":"Continue", "data":null}
	var opponent_action = choice.action
	var opponent_data = choice.data
	var opponent_extra = null

	# ponytail (2026-08-06): a v4 substitui TODO o bloco de decisao abaixo
	# (prever a jogada dele, depois responder ela) pela matriz simultanea. O que
	# vem antes (bookkeeping da penalidade de repeticao, DI base) e o que vem
	# depois (queued_extra, replay, log) continua identico -- v4 e regra de
	# decisao, nao motor novo.
	if use_v4:
		var v4 = _v4_decide(temp_extra, di)
		choice = v4.choice
		di = v4.di
		temp_extra = v4.extra
		target_player.queued_action = choice.action
		target_player.queued_data = choice.data
		ReplayManager.resimulating = false
		if multihustle:
			Network.multihustle_action_button_manager.set_active_buttons(previous_actionbutton_ids[0], 2-id%2==2)
			Network.multihustle_action_button_manager.set_active_buttons(previous_actionbutton_ids[1], 2-(1+id)%2==2)
		_finish_move(choice, di, decision_start_ms)
		return

	# ponytail (2026-07-27, pedido do usuario): checava o NOSSO bursts_available
	# pra decidir se vale simular a jogada real do oponente -- irrelevante pro
	# que a condicao pergunta (o oponente vai fazer algo alem de "Continue"?).
	# O campo certo e o burst DELE: mesmo no meio do nosso combo
	# (opponent.combo_count>0), se ele ainda tem burst a jogada real dele pode
	# ser Burst, e isso so aparece se a busca rodar de verdade em vez de cair
	# no "Continue" default.
	#
	# ponytail (2026-10-30, §38/§40): na v3 o palpite ganha as mesmas duas
	# correcoes da v4 -- (a) gate: preso de verdade e ELE dentro do NOSSO combo
	# sem burst (`opponent.combo_count > 0` e ele combando a gente, §27 #2); (b)
	# sem limit_by_difficulty (em Medium so passava ataque tipo 1, cortado em
	# dist > 200 -- longe o palpite era sempre Continue). Objetivo: separar o
	# efeito da matriz da v4 do efeito do palpite na serie v4 x v3 (§40, 5x1
	# confundido). v1 crua fica com o gate e o limite antigos (§27).
	var predict_opp = (target_player.opponent.bursts_available > 0 or target_player.opponent.combo_count <= 0)
	if optimized:
		predict_opp = not (target_player.combo_count > 0 and target_player.opponent.bursts_available <= 0)
	if predict_opp:
		choice = _get_best_move(temp_extra, target_player.opponent.id, 0.2, difficulty>=2, not optimized, false)
		opponent_action = choice.action
		opponent_data = choice.data
		# ponytail: so a v3 preenche feint/juke_dir em choice -- pra IA crua
		# (get_best_move) isso vira sempre {"DI":di,"feint":false,...}, igual
		# ao "Continue" default, entao a simulacao pros dois lados so muda
		# alguma coisa quando o assento e otimizado.
		opponent_extra = _extra_from_choice(choice, di, target_player.opponent.feints)
	_mark("opp")

	# ponytail (2026-07-27, pedido do usuario): DI deixa de ser sempre "pra
	# longe" em linha reta -- so quando estamos SENDO combados agora mesmo
	# (target_player.combo_count>0), testa os mesmos 3 candidatos de
	# _best_escape_di (ja existiam, so rodavam no fallback raro de "nenhum
	# candidato sobrou") contra a jogada real prevista do oponente, e usa o
	# vencedor daqui pra frente -- afeta TODOS os candidatos desta decisao
	# (bloqueio/parry/ataque de oportunidade), nao so o "Continue" do
	# fallback. Gated por combo_count pra nao pagar 3 simulacoes extras (uma
	# eval_move_v3 completa cada) em toda decisao neutra, so quando importa.
	#
	# ponytail (2026-08-03, erro #2 do §27): a condicao estava INVERTIDA.
	# `combo_count` conta o combo que o lutador esta APLICANDO -- a mesma
	# leitura que eval_move_v3 usa em `evaluee_is_hit = opponent.combo_count > 0`
	# (linha ~1212). Entao `target_player.combo_count > 0` e "eu estou combando",
	# o oposto exato de "estou apanhando". Medido no build 34: 0 de 124 decisoes
	# em estado Hurt* passaram por aqui, e 61 de 216 decisoes neutras pagaram as
	# 3 simulacoes a toa. So o assento otimizado recebe o conserto -- a v1 crua
	# e o controle de comparacao e fica com o comportamento antigo de proposito
	# (decisao do usuario, §27).
	var being_comboed = (target_player.opponent.combo_count > 0) if optimized else (target_player.combo_count > 0)
	# ponytail (2026-08-18, pedido do usuario): gate deixa de exigir combo_count>0
	# (ja apanhando) -- tambem dispara so por ESTAR no alcance de um ataque
	# previsto/comprometido do oponente (mesmo sinal que _decision_ctx usa como
	# `threatened`), independente de ja ter tomado dano ou nao. So no assento
	# otimizado, mesma regra de sempre de nao mexer no baseline da v1 (§27) --
	# paga 3 simulacoes extras a mais vezes de proposito, o pedido foi reagir
	# ANTES do hit, nao so depois.
	var in_attack_range = optimized and (_incoming_threat(target_player, target_player.opponent).threatened \
			or _predicted_attack_threat(target_player, target_player.opponent, opponent_action))
	if being_comboed or in_attack_range:
		var escape = _best_escape_di(temp_extra, id, opponent_action, opponent_data, opponent_extra)
		di = escape.DI
		temp_extra = temp_extra.duplicate()
		temp_extra.DI = di
		_decision_info.escape_di = true
	_mark("esc")

	debug_print("Choosing " +opponent_action+" with data " + str(opponent_data))
	debug_print("++++++++++++++++++++++++++++++++++++++++++++++++++++")

	# Next, pick your own move

	# ponytail: easy (tier 0, post difficulty-shift) gets a huge leeway so it
	# picks semi-randomly among mediocre moves; tune 0.5 up/down to taste
	var self_leeway = 0.5 if difficulty == 0 else 0.15 if difficulty == 1 else 0.01
	# ponytail: Boss no longer excludes type-0 moves for itself either — false
	# for every tier now, all difficulties pick from the full move list
	choice = _get_best_move(temp_extra, id, self_leeway, true, false, true, opponent_action, opponent_data, opponent_extra)
	target_player.queued_action = choice.action
	target_player.queued_data = choice.data

	if difficulty == 3 and target_player.opponent.combo_count <= 0: # Hard mode goes one step deeper
		debug_print("xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx")
		choice = _get_best_move(temp_extra, target_player.opponent.id, 0.1, difficulty>=2, not optimized, true, target_player.queued_action, target_player.queued_data)
		opponent_action = choice.action
		opponent_data = choice.data
		debug_print("Choosing " +opponent_action+" with data " + str(opponent_data))
		debug_print("++++++++++++++++++++++++++++++++++++++++++++++++++++")
		choice = _get_best_move(temp_extra, id, 0.01, true, false, true, opponent_action, opponent_data)
		#target_player.queued_action = choice.action
		#target_player.queued_data = choice.data

	ReplayManager.resimulating = false
	_decision_info.opp_pred = opponent_action
	_decision_info.opp_pred_data = opponent_data
	
	if multihustle:
		Network.multihustle_action_button_manager.set_active_buttons(previous_actionbutton_ids[0], 2-id%2==2)
		Network.multihustle_action_button_manager.set_active_buttons(previous_actionbutton_ids[1], 2-(1+id)%2==2)
	
	_finish_move(choice, di, decision_start_ms)

# ponytail (2026-08-06): o rabo do make_move (fila real, bookkeeping da
# penalidade de repeticao, ghost, log de tempo, trash talk) e igual pros tres
# motores -- extraido pra v4 nao precisar duplicar nada disso.
func _finish_move(choice, di, decision_start_ms):
	queued_action = choice.action
	queued_data = choice.data
	queued_extra = _extra_from_choice(choice, di, target_player.feints)
	debug_print("Extra is " + str(queued_extra))

	var decision_ms = OS.get_ticks_msec() - decision_start_ms
	last_decision = _decision_info
	last_decision.t = game.current_tick
	last_decision.engine = "v4" if use_v4 else "v3" if optimized else "crua"
	last_decision.action = choice.action
	last_decision.data = choice.data
	last_decision.eval = choice.get("eval")
	last_decision.di = di
	last_decision.ms = decision_ms
	last_decision.over_budget = decision_ms > MAX_DECISION_MS
	if optimized:
		var sim = _sim_record.get(_sim_key(id, choice.action, choice.data,
			_decision_info.get("opp_pred"), _decision_info.get("opp_pred_data"), str(choice.get("pe"))))
		if sim != null:
			last_decision.sim = sim

	if optimized:
		_last_real_action = queued_action
		_last_pred = _pred_for(str(target_player.id) + "|" + str(queued_action) + "|") if CALIB > 0 else null
		_last_real_opp_hp = target_player.opponent.hp
		_last_real_self_hp = target_player.hp
		if target_player.combo_count + target_player.opponent.combo_count == 0 and not queued_action in ["Continue", "Wait"] + OPP_HATCHES:
			_open_move = [_situation(queued_action), target_player.hp, target_player.opponent.hp, 0]
		_recent_real_actions.append(queued_action)
		if _recent_real_actions.size() > MOVE_VARIETY_WINDOW:
			_recent_real_actions.pop_front()



	if not autoplay:
		main.call_deferred("_start_ghost")

	if debug_state:
		var _total_ms = decision_ms
		print("AI ", id, " [", "sim-v4" if use_v4 else "sim-v3" if optimized else "sim-cru", "] decisao levou ",
			_total_ms, "ms (resync ", _resync_ms, "ms em ", _resync_calls,
			" chamadas, resto ", _total_ms - _resync_ms, "ms)")

	if trash_talk and ((ticks_at_last_message - game.get_ticks_left() >= TICKS_BETWEEN_MESSAGES) or ticks_at_last_message == 0):
		ticks_at_last_message = game.get_ticks_left()
		var message = generate_message()
		target_player.emote(message)

func _situation(action):
	var me = target_player.current_state()
	var op = target_player.opponent.current_state()
	return str(action) + "|" + (me.state_name if me != null else "") + "|" + (op.state_name if op != null else "")

func generate_message():
	rng.randomize()
	if generate_messages:
		var generated_line = []
		var last_word = rng.choose(starters)

		while last_word != "EOL":
			generated_line.append(last_word)
			last_word = rng.choose(successors.get(last_word))

		return (" ".join(generated_line))
	else:
		return rng.choose(lines)




# Function that evaluates a move made by character of an id.
# Returns an array of 2 values - the evaluation number and a bool of whether the move should be free cancelled.
# ============================================================================
# Modo lote (ESTADO_ATUAL §48): diario de crash + eventos ao vivo + lista negra
# ============================================================================
# O crash e a engine morrendo (§2) -- nada aqui consegue pega-lo. O que da pra
# fazer e deixar rastro: antes de simular pela PRIMEIRA vez um par
# (personagem, golpe) na sessao, grava o par em inflight_<assento>.txt; quando a
# simulacao termina, esvazia. Se o processo morre, o rodador externo
# (tools/batch/run_batch.py) acha o par no arquivo e manda pra lista negra.
# ponytail: so a primeira simulacao de cada par grava (2 escritas por par por
# sessao, nao por candidato). Crash num par ja provado sai como "culpado
# desconhecido" -- pra cobrir, gravar sempre (custa 2 escritas por simulacao).
var _batch = null
var _probed = {}
var _blacklist_applied = false

func _batch_cfg():
	if _batch == null:
		_batch = Global.get_meta("ai_batch") if Global.has_meta("ai_batch") else {}
	return _batch

func _probe_begin(seat_id, action, opponent_action):
	var cfg = _batch_cfg()
	if not cfg.has("journal_dir"):
		return ""
	var real = game.get_player(seat_id)
	if real == null:
		return ""
	var key = real.filename + "|" + str(action)
	if _probed.has(key):
		return ""
	_probed[key] = true
	_write_inflight(key + "|vs " + str(opponent_action))
	return key

func _probe_end(key):
	if key != "":
		_write_inflight("")

func _write_inflight(text):
	var f = File.new()
	if f.open(_batch.journal_dir + "/inflight_" + str(ai_id) + ".txt", File.WRITE) == OK:
		f.store_string(text)
		f.close()

func _batch_event(record):
	var cfg = _batch_cfg()
	if cfg.has("events") and game != null and game.has_method("_append_jsonl"):
		game._append_jsonl(cfg.events, record)

# Entradas "res://caminho/Personagem.tscn|Golpe", vindas do rodador via batch.json.
# ponytail: entra em states_to_ignore por NOME de golpe -- se o outro personagem
# da partida tiver golpe de mesmo nome, perde ele junto. Filtro por personagem
# exigiria mexer nos 4 laços que leem states_to_ignore.
func _apply_batch_blacklist():
	if _blacklist_applied:
		return
	_blacklist_applied = true
	# §87: golpe de desistencia (Hope "No Escape (FORFEIT)": congela o oponente,
	# fica invulneravel e zera o proprio hp no frame 170, alem do horizonte da
	# sim). A sim so ve a parte boa e a IA desistia no 1o turno. Generico: o
	# titulo do golpe declara "forfeit"/"surrender".
	for pid in [1, 2, 3, 4]:
		var f = game.get_player(pid)
		if f == null or f.get("state_machine") == null:
			continue
		for st in f.state_machine.get_children():
			var t = (str(st.get("title")) + " " + st.name).to_lower()
			if ("forfeit" in t or "surrender" in t) and not (st.name in states_to_ignore):
				states_to_ignore.append(st.name)
	for entry in _batch_cfg().get("blacklist", []):
		var parts = str(entry).split("|")
		if parts.size() < 2:
			continue
		for pid in [1, 2, 3, 4]:
			var f = game.get_player(pid)
			if f != null and f.filename == parts[0] and not (parts[1] in states_to_ignore):
				states_to_ignore.append(parts[1])
				print("EnemyAI batch: lista negra -> ", parts[1], " (", parts[0], ")")

func eval_move(action, data, extra, id, opponent_action="Continue", opponent_data=null, opponent_extra=null):
	var probe = _probe_begin(id, action, opponent_action)
	var r = _eval_move_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	_probe_end(probe)
	return r

func eval_move_v3(action, data, extra, id, opponent_action="Continue", opponent_data=null, opponent_extra=null):
	var probe = _probe_begin(id, action, opponent_action)
	var r
	if _copy_check_on() and not game.objects.empty():
		r = _copy_check(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	else:
		r = _eval_move_v3_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	_probe_end(probe)
	return r

# §52 teste de fidelidade (so modo lote, opts.copy_check): com objeto em campo, a MESMA
# simulacao roda com objeto novo (vanilla) e 2x com objeto reaproveitado (se diferir, novo
# outra vez: controle de determinismo); o evento compara as notas.
func _copy_check_on():
	return _batch_cfg() != null and _batch_cfg().get("opts", {}).get("copy_check", false)

func _copy_check(action, data, extra, id, opponent_action, opponent_data, opponent_extra):
	var reuse_was = game.ai_obj_reuse
	game.ai_obj_reuse = false
	var v1 = _eval_move_v3_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	game.ai_obj_reuse = true
	# 2x: a 1a ainda nao tem objeto da simulacao anterior pra reaproveitar
	var f0 = _eval_move_v3_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	var f = _eval_move_v3_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	game.ai_obj_reuse = false
	var v2 = v1
	if f.eval != v1.eval or f0.eval != v1.eval: # controle: a propria simulacao e deterministica?
		v2 = _eval_move_v3_body(action, data, extra, id, opponent_action, opponent_data, opponent_extra)
	game.ai_obj_reuse = reuse_was
	var objs = []
	for o in game.objects:
		if is_instance_valid(o) and not o.disabled:
			objs.append(o.filename.get_file().get_basename())
	_batch_event({"ev": "copy_check", "seat": ai_id, "t": game.current_tick, "action": action,
		"opp": opponent_action, "v1": v1.eval, "v2": v2.eval, "fast0": f0.eval, "fast": f.eval, "objs": objs})
	return f if reuse_was else v1

func _eval_move_body(action, data, extra, id, opponent_action="Continue", opponent_data=null, opponent_extra=null):
	setup_ghost_game()

	var evaluee = ghost_game.get_player(id)

	var opponent = ghost_game.get_player(evaluee.opponent.id)

	# Setup specifics
	opponent.is_ghost = true
	opponent.queued_action = opponent_action
	opponent.queued_data = opponent_data
	# ponytail: so setado quando alguem de verdade passa uma previsao (v3,
	# get_best_move_v3) -- get_best_move cru nunca passa opponent_extra,
	# entao pra ele isso e um no-op e o ghost continua igual a antes: o
	# oponente simulado sem feint/Juke, exatamente como sempre foi.
	if opponent_extra != null:
		opponent.queued_extra = opponent_extra

	evaluee.is_ghost = true
	evaluee.queued_action = action
	evaluee.queued_data = data
	evaluee.queued_extra = extra
	
	var opponent_start_hp = opponent.hp
	var evaluee_start_hp = evaluee.hp
	
	var evaluee_ready_tick = null
	var opponent_ready_tick = null
	
	var evaluee_is_hit = opponent.combo_count > 0
	var opponent_is_hit = evaluee.combo_count > 0
	
	var evaluee_opponent_dist_start = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	var evaluee_opponent_dist_end = 0
	
	
	if multihustle: # Makes sure that the evalation plays out as expected in MultiHustle
		evaluee.opponent = opponent
		evaluee.opponent.opponent = evaluee

	# ponytail: easy/normal read fewer frames ahead (shallower, weaker play);
	# hard/boss keep the full read. Tune the 0.6 factor to taste.
	var frames_to_simulate = FRAMES_TO_SIMULATE if difficulty >= 2 else int(FRAMES_TO_SIMULATE * 0.6)
	for current_frame in range(1, frames_to_simulate+1):
		ghost_game.simulate_one_tick()
		
		if evaluee.hp <= 0 and prevent_self_destruction and evaluee_ready_tick == null:
			return {"eval":-999999, "feint":false}
		
		var evaluee_tick = current_frame + (evaluee.hitlag_ticks if not opponent_ready_tick else 0)
		if (evaluee.state_interruptable or evaluee.dummy_interruptable or evaluee.state_hit_cancellable) and evaluee_ready_tick == null:
			evaluee_ready_tick = evaluee_tick
			# ghost_p1_actionable is evaluee_actionable != null
			# Ready if true, inturrupt if false:
			# opponent.current_state().anim_length == opponent.current_state().current_tick + 1 or opponent.current_state().iasa_at == opponent.current_state().current_tick
			if (opponent.current_state().interruptible_on_opponent_turn or opponent.feinting or ghost_game.negative_on_hit(opponent)) and opponent_ready_tick == null:
				opponent_ready_tick = current_frame
				break
		
		var opponent_tick = current_frame + (opponent.hitlag_ticks if not evaluee_ready_tick else 0)
		if (opponent.state_interruptable or opponent.dummy_interruptable or opponent.state_hit_cancellable) and opponent_ready_tick == null:
			opponent_ready_tick = opponent_tick
			
			# Ready if true, inturrupt if false:
			# evaluee.current_state().anim_length == evaluee.current_state().current_tick + 1 or evaluee.current_state().iasa_at == evaluee.current_state().current_tick
			if (evaluee.current_state().interruptible_on_opponent_turn or evaluee.feinting or ghost_game.negative_on_hit(evaluee)) and evaluee_ready_tick == null:
				evaluee_ready_tick = current_frame
		
		if !evaluee_opponent_dist_end and (opponent_ready_tick != null or evaluee_ready_tick != null):
			evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
		if opponent_ready_tick != null and evaluee_ready_tick != null:
			break

	if !evaluee_opponent_dist_end:
		evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	if evaluee_ready_tick == null:
		evaluee_ready_tick = frames_to_simulate
	if opponent_ready_tick == null:
		opponent_ready_tick = frames_to_simulate
	
	var frame_advantage = opponent_ready_tick - evaluee_ready_tick
	var damage = (opponent_start_hp - opponent.hp) - (evaluee_start_hp - evaluee.hp)
	var distance_closed = evaluee_opponent_dist_start - evaluee_opponent_dist_end 
	
	
	var evaluee_state = evaluee.state_machine.get_state(action)
	var earliest_hitbox = null
	var supers = null
	var feint = false
	if evaluee_state:
		
		if target_player.feints > 0 and evaluee_state.can_feint() and frame_advantage < 0:
			feint = true
			if damage > 0:
				frame_advantage = 0
			
		
		earliest_hitbox = evaluee_state.get("earliest_hitbox")
		supers = evaluee_state.get("super_level_")
		
	if earliest_hitbox == null:
		earliest_hitbox = 0
	if supers == null:
		supers = 0
	
	#debug_print("Frame Advantage: "+str(frame_advantage) + ", Damage: " + str(damage) + ", Distance closed: "+str(distance_closed) + ", Earliest Hitbox: " +str(earliest_hitbox) + ", Distance end: " + str(evaluee_opponent_dist_end))
	
	
	var frame_advantage_modifier = FRAME_ADVANTAGE_MODIFIER
	if distance_closed < 50:
		frame_advantage_modifier /= 10
	
	var distance_modifier = DISTANCE_MODIFIER
	if damage == 0:
		distance_modifier *= 10
	if damage < 0 or evaluee_is_hit:
		distance_modifier *= -1
	
	var eval = (
		(frame_advantage * FRAME_ADVANTAGE_MODIFIER) + 
		(damage * DAMAGE_MODIFIER) + 
		(distance_closed * distance_modifier) + 
		(supers * SUPER_MODIFIER)
		)
	
	var modifier = state_specific_modifiers.get(action)
	# ponytail: Boss reads bursts on their real eval instead of the blanket
	# suppression everyone else gets, so it can actually burst/punish with them
	if modifier and difficulty == 3 and action in ["Burst", "DefensiveBurst", "OffensiveBurst"]:
		modifier = null
	if modifier:
		if modifier.has("positive") and eval >= 0:
			modifier = modifier.positive
		elif modifier.has("negative") and eval < 0:
			modifier = modifier.negative
		
		if modifier.has("operation") and modifier.has("amount"):
			if modifier.operation == "*":
				eval *= modifier.amount
			elif modifier.operation == "+":
				eval += modifier.amount
			else:
				debug_print("WARNING: operator for eval modifier of " + action + "(" + modifier.operation + ") is invalid. Only '*' and '+' are supported.")
		else:
			debug_print("WARNING: state modifier " + str(modifier) + " is missing an operation or amount.")
	
	# Trying to avoid weird Whiffs where the opponent is far away
	if action == "WhiffInstantCancel" and evaluee_opponent_dist_end > 150:
		eval = -200

	return {"eval":eval, "feint":feint}


# ponytail: copia de eval_move (mesma simulacao byte a byte, ate a linha do
# frame_advantage/damage/distance_closed) so pra poder trocar so a formula de
# score sem tocar em eval_move -- evaluate_button() (crua, linha ~1524) chama
# eval_move diretamente, entao editar eval_move quebraria o contrato "crua
# intocada" (ESTADO_ATUAL sec 14). So os 4 call sites do caminho otimizado
# (get_best_move_v3 e afins) chamam esta versao.
# §68: [barras de meter, bursts] em fracao -- campos do BaseChar vanilla;
# mod que nao tiver o campo vira 0 (get() devolve null).
func _res_level(f):
	var mm = f.get("MAX_SUPER_METER")
	var bm = f.get("MAX_BURST_METER")
	var m = float(f.get("supers_available") if f.get("supers_available") != null else 0)
	if mm: m += float(f.get("super_meter") if f.get("super_meter") != null else 0) / float(mm)
	var b = float(f.get("bursts_available") if f.get("bursts_available") != null else 0)
	if bm: b += float(f.get("burst_meter") if f.get("burst_meter") != null else 0) / float(bm)
	return [m, b]

# §70: [dado, tomado] corrigidos pelo historico real da partida. Razao do dado
# e desvio do tomado por acao, puxados pro pool geral quando ha pouca amostra.
func _calib_adjust(action, dealt, taken):
	var g = _calib["*"]
	var a = _calib.get(action, [0.0, 0.0, 0.0, 0.0, 0.0])
	var gr = (g[1] + 1.0) / (g[0] + 1.0)
	var ratio = clamp((a[1] + CALIB_PRIOR_DMG * gr) / (a[0] + CALIB_PRIOR_DMG), 0.2, 1.5)
	var gb = (g[3] - g[2]) / (g[4] + 1.0)
	var bias = (a[3] - a[2] + CALIB_PRIOR_USES * gb) / (a[4] + CALIB_PRIOR_USES)
	return [dealt * lerp(1.0, ratio, CALIB), max(0.0, taken + CALIB * bias)]

# §99: a cada turno o jogo liga state_interruptable nos DOIS lutadores (Game.tick) e so on_action_selected desliga, quando cada
# um escolhe. A sim enfileira a acao direto e pulava esse passo: quem ia de "Continue" (atordoado, ou com um golpe em
# andamento) valia como livre no tick 1. Em combo isso era 95% das sims: vantagem de quadros errada, todo golpe "tardio", e a
# extensao deixava o rival atordoado atacar.
func _sim_turn_taken(a, b):
	for f in [a, b]:
		f.state_interruptable = false
		f.state_hit_cancellable = false

func _eval_move_v3_body(action, data, extra, id, opponent_action="Continue", opponent_data=null, opponent_extra=null):
	setup_ghost_game()

	var evaluee = ghost_game.get_player(id)

	var opponent = ghost_game.get_player(evaluee.opponent.id)

	# Setup specifics
	opponent.is_ghost = true
	opponent.queued_action = opponent_action
	opponent.queued_data = opponent_data
	if opponent_extra != null:
		opponent.queued_extra = opponent_extra

	evaluee.is_ghost = true
	evaluee.queued_action = action
	evaluee.queued_data = data
	evaluee.queued_extra = extra
	_sim_turn_taken(evaluee, opponent)

	var opponent_start_hp = opponent.hp
	var evaluee_start_hp = evaluee.hp
	var res_start = _res_level(evaluee) if RES_COST > 0 else null

	var evaluee_ready_tick = null
	var opponent_ready_tick = null

	var evaluee_is_hit = opponent.combo_count > 0
	var opponent_is_hit = evaluee.combo_count > 0
	# Snapshot ANTES da simulacao -- simulate_one_tick() muda opponent.combo_count
	# de verdade (incr_combo real, do jogo base), entao ler depois do loop ja
	# pegaria o valor POS-hit deste candidato, nao "quantos hits ja levou antes
	# deste".
	var opponent_combo_count_before = opponent.combo_count

	# ponytail (2026-08-18): snapshot ANTES da simulacao pelo mesmo motivo do
	# combo_count acima -- depois do loop a posicao/velocidade ja mudou. y
	# cresce pra baixo (mesma convencao do ceiling clamp em game.gd), entao
	# "oponente acima" e opponent.y menor que evaluee.y.
	var opponent_airborne_falling_toward_me = (not opponent.is_grounded()) \
			and opponent.get_vel().y > 0 and opponent.get_pos().y < evaluee.get_pos().y

	var evaluee_opponent_dist_start = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	var evaluee_opponent_dist_end = 0


	if multihustle: # Makes sure that the evalation plays out as expected in MultiHustle
		evaluee.opponent = opponent
		evaluee.opponent.opponent = evaluee

	var frames_to_simulate = FRAMES_TO_SIMULATE if difficulty >= 2 else int(FRAMES_TO_SIMULATE * 0.6)
	var _pre_objs = _obj_names()
	var _pre_states = _obj_states(evaluee) if OBJ_TAIL_TICKS > 0 else {}
	var had_obj = SPAWN_REPEAT_FREE > 0 and _has_live_projectile(evaluee, {})
	var usable_before = _setup_usable(evaluee)
	var usable_after = null  # lido no tick em que o evaluee fica livre (proxima decisao)
	var unlock_before = _usable_dmg(evaluee) if UNLOCK_MIN > 0 else null
	var unlock_ground = evaluee.is_grounded()
	var unlock_after = null
	var current_frame = 0
	var first_hit = -1  # §65h tick do 1o dano no oponente
	# ponytail: teto normal cobre a maioria dos golpes; se o proprio recovery do
	# candidato ainda nao acabou quando o teto normal estoura (evaluee_ready_tick
	# ainda null), estende ate FRAMES_TO_SIMULATE_MAX em vez de truncar --
	# truncar fazia golpe aereo/recovery longo (recovery real > frames_to_simulate)
	# parecer seguro so por a simulacao ter parado cedo demais.
	var opp_punished = false
	if OPP_PUNISH > 0:
		_op_diag[0] += 1
	var wic_trace = [] if opponent_action == "WhiffInstantCancel" and _wic_diag.size() < 6 and _batch_opt("log_v4") else null
	while current_frame < frames_to_simulate or (evaluee_ready_tick == null and current_frame < FRAMES_TO_SIMULATE_MAX):
		current_frame += 1
		ghost_game.simulate_one_tick()
		if wic_trace != null and current_frame <= 4:
			wic_trace.append([opponent.current_state().state_name, opponent.state_interruptable, evaluee.current_state().state_name, evaluee.current_state().interruptible_on_opponent_turn])

		if evaluee.hp <= 0 and prevent_self_destruction and evaluee_ready_tick == null:
			# §95: com damage_taken, senao _best_escape_di comparava com null e a 1a DI
			# que morre na sim vencia as que sobrevivem.
			return {"eval":-999999, "feint":false, "damage_taken":evaluee_start_hp - evaluee.hp}

		# ponytail: partida do ghost acabou (alguem zerou) -- para de simular.
		# Continuar roda o end_game do ghost e segue mexendo em fighters/objs_map
		# ja desmontados; a extensao ate FRAMES_TO_SIMULATE_MAX dobrava essa
		# janela. Frames depois da morte nao mudam damage/frame_advantage.
		if first_hit < 0 and opponent.hp < opponent_start_hp:
			first_hit = current_frame
		if opponent.hp <= 0 or evaluee.hp <= 0:
			break

		var evaluee_tick = current_frame + (evaluee.hitlag_ticks if not opponent_ready_tick else 0)
		if (evaluee.state_interruptable or evaluee.dummy_interruptable or evaluee.state_hit_cancellable) and evaluee_ready_tick == null:
			evaluee_ready_tick = evaluee_tick
			usable_after = _setup_usable(evaluee, true)
			if unlock_before != null and evaluee.is_grounded() == unlock_ground:
				unlock_after = _usable_dmg(evaluee)
			if (opponent.current_state().interruptible_on_opponent_turn or opponent.feinting or ghost_game.negative_on_hit(opponent)) and opponent_ready_tick == null:
				opponent_ready_tick = current_frame
				break

		var opponent_tick = current_frame + (opponent.hitlag_ticks if not evaluee_ready_tick else 0)
		if (opponent.state_interruptable or opponent.dummy_interruptable or opponent.state_hit_cancellable) and opponent_ready_tick == null:
			opponent_ready_tick = opponent_tick

			if (evaluee.current_state().interruptible_on_opponent_turn or evaluee.feinting or ghost_game.negative_on_hit(evaluee)) and evaluee_ready_tick == null:
				evaluee_ready_tick = current_frame
				usable_after = _setup_usable(evaluee, true)
				if unlock_before != null and evaluee.is_grounded() == unlock_ground:
					unlock_after = _usable_dmg(evaluee)
			elif OPP_PUNISH > 0 and evaluee_ready_tick == null and not opp_punished:
				var es = evaluee.current_state()
				var window = max(0, es.anim_length - es.current_tick) if es != null and not es.get("endless") else 0
				var dnow = abs(opponent.get_pos().x - evaluee.get_pos().x)
				var pick = _sim_punish_pick(opponent, game.get_player(opponent.id), dnow, window)
				opp_punished = true
				if pick != null:
					opponent.queued_action = pick[0]
					opponent.queued_data = pick[1]
					_op_diag[1] += 1

		if !evaluee_opponent_dist_end and (opponent_ready_tick != null or evaluee_ready_tick != null):
			evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
		if opponent_ready_tick != null and evaluee_ready_tick != null:
			break

	if !evaluee_opponent_dist_end:
		evaluee_opponent_dist_end = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	if evaluee_ready_tick == null:
		evaluee_ready_tick = current_frame
	if opponent_ready_tick == null:
		opponent_ready_tick = current_frame

	var frame_advantage = opponent_ready_tick - evaluee_ready_tick
	if DEF_LOCK_WEIGHT > 0 and evaluee.hp > 0:
		var dl = _def_lock_ticks(evaluee)
		frame_advantage -= dl * DEF_LOCK_WEIGHT
		_dl_diag[0] += 1
		if dl > 0:
			_dl_diag[1] += 1; _dl_diag[2] += dl
	var damage_dealt = opponent_start_hp - opponent.hp
	var damage_taken = evaluee_start_hp - evaluee.hp
	if wic_trace != null:
		_wic_diag.append({"me": action, "rdy": [evaluee_ready_tick, opponent_ready_tick], "d": damage_dealt, "tr": wic_trace})
	# §61: cauda de projetil -- a sim para quando os dois ficam livres, com o
	# projetil (StickyBomb, Missile, super...) ainda no ar; o dano dele nunca
	# entrava no score. Segue simulando enquanto houver projetil do evaluee
	# vivo. O oponente fica parado nessa cauda (nao desvia), entao o dano
	# dela vale PROJ_TAIL_WEIGHT.
	# ponytail: so projetil (get_fighter); setup sem objeto (sacar arma) fica de fora.
	var proj_on = PROJ_TAIL_TICKS > 0 and _has_live_projectile(evaluee, _pre_objs)
	var obj_on = not _pre_states.empty() and _obj_acting(evaluee, _pre_states)
	if (proj_on or obj_on) and opponent.hp > 0 and evaluee.hp > 0:
		var hp_o = opponent.hp
		var hp_e = evaluee.hp
		var tail = 0
		while opponent.hp > 0 and evaluee.hp > 0 and ((proj_on and tail < PROJ_TAIL_TICKS and _has_live_projectile(evaluee, _pre_objs)) or (obj_on and tail < OBJ_TAIL_TICKS and _obj_acting(evaluee, _pre_states))):
			tail += 1
			ghost_game.simulate_one_tick()
		damage_dealt += (hp_o - opponent.hp) * PROJ_TAIL_WEIGHT
		damage_taken += (hp_e - evaluee.hp) * PROJ_TAIL_WEIGHT
		if _obj_log_n < 400 and _batch_opt("log_obj") and id == ai_id:
			_obj_log_n += 1
			_batch_event({"ev": "obj_tail", "t": game.current_tick, "a": action, "pre": _pre_states, "now": _obj_states(evaluee), "tail": tail, "d": [hp_o - opponent.hp, hp_e - evaluee.hp], "rdy": [evaluee_ready_tick, opponent_ready_tick]})
	elif _obj_log_n < 400 and _batch_opt("log_obj") and id == ai_id and not _pre_states.empty():
		_obj_log_n += 1
		_batch_event({"ev": "obj_tail", "t": game.current_tick, "a": action, "pre": _pre_states, "now": _obj_states(evaluee), "tail": -1, "rdy": [evaluee_ready_tick, opponent_ready_tick]})
	var raw_dealt = damage_dealt
	var raw_taken = damage_taken
	# §99: so na NOSSA conta. No cardapio do rival nos somos um "Continue" ja livre no tick 1, e todo golpe dele viraria tardio.
	if LATE_HIT_WEIGHT != 1.0 and id == target_player.id and first_hit > opponent_ready_tick:
		damage_dealt *= LATE_HIT_WEIGHT
	if CALIB > 0 and id == target_player.id and _calib.has("*"):
		var cr = _calib_adjust(action, damage_dealt, damage_taken)
		damage_dealt = cr[0]
		damage_taken = cr[1]
	var damage = damage_dealt - damage_taken
	var distance_closed = evaluee_opponent_dist_start - evaluee_opponent_dist_end


	var ours = id == target_player.id
	var evaluee_state = evaluee.state_machine.get_state(action)
	var earliest_hitbox = null
	var supers = null
	var feint = false
	if evaluee_state:

		if (target_player if ours else target_player.opponent).feints > 0 and evaluee_state.can_feint() and frame_advantage < 0:
			feint = true
			if damage > 0:
				frame_advantage = 0


		earliest_hitbox = evaluee_state.get("earliest_hitbox")
		supers = evaluee_state.get("super_level_")

	if earliest_hitbox == null:
		earliest_hitbox = 0
	if supers == null:
		supers = 0

	# Segurança/frame-advantage: reduzido na v3 (ver FRAME_ADVANTAGE_MODIFIER_V3).
	# ponytail (2026-07-27): o corte so vale pro lado RECOMPENSA (frame_advantage
	# positivo sem fechar distancia -- andar de graca nao deve valer tanto
	# quanto vantagem ganha atacando). Antes cortava os dois lados: um golpe que
	# termina em desvantagem (frame_advantage negativo, ja bloqueado/errado)
	# tambem tinha a PENALIDADE reduzida 10x so por nao ter fechado distancia --
	# isso incluia recuar pra sair do alcance de punish (recuar tambem nao
	# "fecha" distancia). Resultado: a IA nao via motivo pra abrir espaco depois
	# de ser bloqueada, ficava perto e apanhava do punish. Log real (2026-07-27):
	# frame advantage medio de -34 a -38 em Continue nas ultimas partidas.
	var frame_advantage_modifier = FRAME_ADVANTAGE_MODIFIER_V3
	if distance_closed < 50 and frame_advantage > 0:
		frame_advantage_modifier /= 10

	# Escala normalizada por %HP -- comparavel entre personagens com HP/dano
	# nominal diferentes, sem precisar recalibrar por personagem.
	var damage_dealt_pct = (float(damage_dealt) / float(opponent.MAX_HEALTH)) * 100.0
	var damage_taken_pct = (float(damage_taken) / float(evaluee.MAX_HEALTH)) * 100.0

	var eval = (
		(frame_advantage * frame_advantage_modifier) +
		(damage_dealt_pct * DAMAGE_WEIGHT_DEALT) -
		(damage_taken_pct * DAMAGE_WEIGHT_TAKEN) +
		(supers * SUPER_MODIFIER)
		)
	if res_start != null:
		var res_end = _res_level(evaluee)
		eval -= RES_COST * ((res_start[0] - res_end[0]) * METER_BAR_COST + (res_start[1] - res_end[1]) * BURST_COST)

	if action == "Continue":
		eval -= CONTINUE_PENALTY

	# ponytail: risco de startup SO na abertura (opponent_is_hit == false --
	# ainda nao acertei nada, entao um golpe lento e um chute, nao a
	# continuacao de um combo ja garantido). Fora de combo, cada frame de
	# startup e chance do oponente reagir/parry primeiro -- o mesmo raciocinio
	# que FD_W_STARTUP ja usa pra medir ameaca do OPONENTE (linha ~427), so
	# que aqui aplicado ao proprio golpe que a v3 esta escolhendo. Zero efeito
	# durante combo -- a propria simulacao ja descarta golpe que nao conecta
	# na janela de vantagem (dano sai 0), continuar com o de maior dano que
	# ainda conecta ja e o que a simulacao naturalmente escolhe.
	if not opponent_is_hit:
		eval -= earliest_hitbox * OPENER_STARTUP_RISK_WEIGHT

	# Distância neutra: sem bônus por alcance natural do personagem. So um
	# empurrao fraco pra desempatar "andar pra frente" quando ninguem alcanca
	# nada ainda (damage==0 dos dois lados) -- nunca compete com um golpe que
	# acerta, e nao se aplica se o evaluee ja esta sendo combado (nao empurra
	# pra cima de quem esta apanhando).
	if damage == 0 and not evaluee_is_hit and distance_closed > 0:
		eval += APPROACH_NUDGE

	# ponytail (2026-08-03): contrapeso do nudge acima -- ver APPROACH_RISK_WEIGHT.
	# So dispara na aproximacao ESTERIL: a janela simulada terminou sem ninguem
	# tomar dano (dealt e taken zerados -- o -330 do DashForward chegou DEPOIS,
	# fora da janela, que e exatamente o ponto cego), com o proprio lado livre e
	# em frame neutro/positivo. Frame negativo ja e cobrado pelo bloco de
	# PUNISH_RISK_WEIGHT la embaixo; a condicao aqui exclui esse caso pra nao
	# cobrar duas vezes pelo mesmo risco.
	if (damage_dealt == 0 and damage_taken == 0 and frame_advantage >= 0
			and not evaluee_is_hit and not opponent_is_hit and distance_closed > 0):
		var approach_punish = _best_available_punish_damage(opponent, evaluee_opponent_dist_end, APPROACH_RISK_WINDOW)
		var approach_pct = (float(approach_punish) / float(evaluee.MAX_HEALTH)) * 100.0
		eval -= approach_pct * APPROACH_RISK_WEIGHT

	# ponytail (2026-08-18, pedido do usuario): recuar de graca (sem dano dos
	# dois lados) PRA DENTRO do proprio canto custa um pouco -- sem isso
	# "distance_closed negativo" (abriu distancia) parecia sempre bom, mesmo
	# quando o "mais longe" e so mais perto da parede. `stage_width`/
	# `collision_box` sao os mesmos campos que resolve_collisions usa no jogo
	# real (game.gd decompilado) pra travar o personagem na borda da arena.
	if distance_closed < 0 and damage_dealt == 0:
		var evaluee_wall_gap_end = evaluee.stage_width - abs(evaluee.get_pos().x) - evaluee.collision_box.width
		if evaluee_wall_gap_end < WALL_PIN_MARGIN:
			eval -= (1.0 - clamp(evaluee_wall_gap_end, 0.0, WALL_PIN_MARGIN) / WALL_PIN_MARGIN) * WALL_PIN_RISK_WEIGHT

	# ponytail (2026-08-18, pedido do usuario): oponente aereo caindo na nossa
	# direcao e ameaca diferente de oponente andando no chao na mesma
	# distancia euclidiana -- snapshot tirado ANTES da simulacao (topo da
	# funcao), mesma razao do combo_count_before acima.
	if damage_dealt > 0 and opponent_airborne_falling_toward_me:
		eval += damage_dealt_pct * ANTI_AIR_BONUS_WEIGHT

	# Tomando combo agora: prioriza escapar (Burst quebra o combo; Block/Parry/
	# Roll/Dodge, quando o proprio estado ainda permite escolher, evitam o
	# proximo hit) em vez de deixar o dano/frame-advantage decidirem sozinhos.
	# So conta se o candidato de fato ja aparece na lista (a simulacao ja
	# filtra o que o estado atual permite escolher).
	if evaluee_is_hit and (_is_defensive(action) or action in ["Burst", "DefensiveBurst"]):
		eval += ESCAPE_WEIGHT

	# ponytail (2026-07-27, pedido do usuario): enquanto o OPONENTE ainda tem
	# Burst disponivel, ele pode furar/reverter em cima do nosso golpe com
	# isso -- desestimula terminar dentro do alcance real do Burst dele
	# (mesma leitura de Hitbox que o resto do arquivo ja usa via
	# _state_frame_data). So um desestimulo (nao um veto): um combo grande o
	# suficiente ainda pode valer o risco de tomar o Burst. `bursts_available`
	# e `state_machine` sao os mesmos campos que make_move()/eval_move_v3 ja
	# leem do lado do evaluee, so aplicados no `opponent` aqui.
	if opponent.bursts_available > 0:
		var opponent_burst_reach = _state_frame_data(opponent.state_machine.get_state("Burst"), opponent).reach
		if evaluee_opponent_dist_end < opponent_burst_reach:
			eval -= BURST_RANGE_RISK_WEIGHT

	# ponytail (2026-07-31, erro #1 "Swipe cego pro punish", medido: Swipe net
	# -203 dano em 8 usos reais): o termo `frame_advantage * frame_advantage_
	# modifier` acima penaliza terminar punivel so por FRAME -- um punish fraco
	# (soco) e um forte (super) custavam o mesmo tanto que a janela de
	# desvantagem fosse igual. Aqui o risco escala pelo dano do maior golpe do
	# oponente que alcanca a distancia final E cabe na janela de desvantagem
	# (-frame_advantage). Leitura estatica de Hitbox, mesma do bloco do Burst
	# acima -- nao simula o punish de verdade (caro, mesmo motivo do resto do
	# arquivo nao simular tudo), so mede o tamanho dele.
	#
	# Duas correcoes da primeira versao, as duas medidas em partida real:
	# 1. Escala em %HP, nao em dano bruto. O resto desta funcao normaliza tudo
	#    por MAX_HEALTH; em bruto um punish de 100 dava -50 enquanto ACERTAR
	#    os mesmos 100 dava +26,7 -- ter medo valia o dobro de bater, e a taxa
	#    de ataque caiu de 71% pra 65% no build 38.
	# 2. Nao dispara com o oponente dentro do NOSSO combo (opponent_is_hit):
	#    em hitstun ele nao pode punir nada, e cobrar o risco ali desestimulava
	#    justamente continuar o combo, que e a maior fonte de dano da IA.
	if frame_advantage < 0 and not opponent_is_hit:
		var punish_damage = _best_available_punish_damage(opponent, evaluee_opponent_dist_end, -frame_advantage)
		var punish_pct = (float(punish_damage) / float(evaluee.MAX_HEALTH)) * 100.0
		eval -= punish_pct * PUNISH_RISK_WEIGHT

	# Punish: acertou enquanto o oponente ainda esta em recuperacao. Proxy
	# barato reaproveitando frame_advantage (ja calculado acima) em vez de
	# classificar bloqueio/esquiva/erro -- ver plano, upgrade so se precisar.
	if damage_dealt > 0 and frame_advantage > PUNISH_FA_THRESHOLD:
		eval += PUNISH_BONUS
		# ponytail (2026-07-27): "perto" nao e mais um numero fixo -- e o
		# alcance real do golpe que acabou de conectar (mesma leitura de
		# Hitbox que o resto do arquivo ja usa via _state_frame_data) mais uma
		# folga (COMBO_PROXIMITY_RANGE agora e SO a folga, nao o teto inteiro).
		# Personagem de alcance curto (soco) e personagem de alcance longo
		# (chicote/projetil) ficam com zonas de "continuar perto" diferentes,
		# em vez de um 150px generico que podia empurrar demais (perde
		# controle de espaco) ou de menos (fora do proximo golpe de verdade).
		var combo_range = _state_frame_data(evaluee_state, evaluee).reach + COMBO_PROXIMITY_RANGE
		if evaluee_opponent_dist_end < combo_range:
			eval += COMBO_PROXIMITY_WEIGHT

	# ponytail: "5% do dano do golpe anterior" (conceito discutido) nao da pra
	# ler aqui -- cada eval_move_v3 resincroniza um ghost novo por candidato,
	# sem memoria do hit real do turno passado. Aproximado com o dado que ja
	# existe: se o combo do oponente ja esta ativo (opponent_is_hit) e este
	# candidato tambem acerta, soma uma fracao do dano DESTE candidato --
	# mesmo efeito pratico (recompensa nao quebrar o combo), sem plumbing novo.
	if damage_dealt > 0 and opponent_is_hit:
		# ponytail (2026-07-27, pedido do usuario): staling real (ver
		# _combo_stale_multiplier) faz o peso de "continuar" desbotar e o de
		# "fechar com o maior dano" crescer suave conforme o combo ja levou
		# muitos hits -- sem chave dura num numero fixo de combo.
		var stale_mult = _combo_stale_multiplier(opponent_combo_count_before)
		eval += damage_dealt_pct * COMBO_CONTINUE_WEIGHT * stale_mult
		eval += damage_dealt_pct * FINISHER_WEIGHT * (1.0 - stale_mult)

	# Bonus de abrir combo: acertou um golpe que o oponente NAO estava
	# apanhando ainda (opponent_is_hit == false). Generico -- qualquer golpe
	# de qualquer personagem conta (juke do Mutant, tiro do Cowboy, spark do
	# mago, etc.), sem checar nome/personagem. So no primeiro hit; combo ja em
	# andamento usa COMBO_CONTINUE_WEIGHT acima, os dois nunca somam juntos.
	if damage_dealt > 0 and not opponent_is_hit:
		eval += damage_dealt_pct * COMBO_START_WEIGHT

	# Bonus de acertar com especial -- aditivo, nao mexe no SUPER_MODIFIER
	# (linha 45, penalidade fixa compartilhada com a crua).
	if damage_dealt > 0 and supers > 0:
		eval += damage_dealt_pct * SPECIAL_HIT_BONUS_WEIGHT

	# Penalidade de acao que ja falhou 2x reais nesta partida -- whiff,
	# bloqueado, desviado OU acertou mas saiu no prejuizo. Contador por acao,
	# nao adjacente: ve _action_fail_count e o bookkeeping em make_move().
	# Um acerto lucrativo zera o contador daquela acao, entao a penalidade se
	# desfaz sozinha quando o golpe volta a funcionar.
	# So a NOSSA jogada (§100): sem isso a prevista do rival com o mesmo nome perdia nota pela nossa repeticao, e a
	# jogada real dele ficava fora da previsao em 78% dessas vezes (48% pro mesmo golpe sem repeticao nossa).
	if ours and _action_fail_count.get(action, 0) >= 2:
		eval -= REPEAT_FAIL_PENALTY
	if ours and not _traps.empty():
		eval -= TRAP_W * _traps.get(_situation(action), 0)

	# ponytail (2026-08-18, pedido do usuario -- repetiu ataque que nao acertou
	# mesmo sem o oponente mudar de posicao, tomou o mesmo abridor de combo de
	# novo): REPEAT_FAIL_PENALTY so pune depois de 2 falhas REAIS confirmadas
	# no turno seguinte -- deixa passar 2 repeticoes de graca antes de reagir,
	# e so cobre acao com hitbox de dano (damage>0). Isso aqui e mais barato e
	# mais amplo: penaliza so por REPETIR o que ja foi a ultima escolha real,
	# antes mesmo de saber se deu certo, e vale pra qualquer acao (movimento
	# incluso -- e a mesma causa do dash grudado). Mesmo numero validado no
	# EnemyLocalCoop (MOD_MOVE_VARIETY, ver ai_repeats_move_needs_memory):
	# ultimas MOVE_VARIETY_WINDOW escolhas reais, desconta MOVE_VARIETY_PENALTY
	# por ocorrencia -- repetir 2x seguidas custa o dobro, nao so uma vez.
	var repeat_count = 0
	for a in _recent_real_actions:
		if ours and a == action:
			repeat_count += 1
	var spawned = (SPAWN_SLOT > 0 or had_obj) and evaluee.hp > 0 and opponent.hp > 0 and _has_live_projectile(evaluee, _pre_objs)
	if repeat_count > 0 and not (had_obj and spawned):
		eval -= repeat_count * MOVE_VARIETY_PENALTY

	var modifier = state_specific_modifiers.get(action)
	# ponytail: Boss reads bursts on their real eval instead of the blanket
	# suppression everyone else gets, so it can actually burst/punish with them
	if modifier and (difficulty == 3 or RES_COST > 0) and action in ["Burst", "DefensiveBurst", "OffensiveBurst"]:
		modifier = null
	if modifier:
		if modifier.has("positive") and eval >= 0:
			modifier = modifier.positive
		elif modifier.has("negative") and eval < 0:
			modifier = modifier.negative

		if modifier.has("operation") and modifier.has("amount"):
			if modifier.operation == "*":
				eval *= modifier.amount
			elif modifier.operation == "+":
				eval += modifier.amount
			else:
				debug_print("WARNING: operator for eval modifier of " + action + "(" + modifier.operation + ") is invalid. Only '*' and '+' are supported.")
		else:
			debug_print("WARNING: state modifier " + str(modifier) + " is missing an operation or amount.")

	# Trying to avoid weird Whiffs where the opponent is far away
	if action == "WhiffInstantCancel" and evaluee_opponent_dist_end > 150:
		eval = -200

	# ponytail: RNG SEEDADO do lutador (target_player.randi_range, o mesmo que o
	# resto do arquivo ja usa), NUNCA o rand_range global -- o global e
	# nao-deterministico e YOMI resimula/replay em cima de RNG deterministico;
	# desync ali vira chave NIL em objs_map, que neste build mata o processo
	# (ver _ai_fix_objs_map_nulls no game.gd). Desligado por padrao: entrou
	# como suspeito do crash de 2026-07-27, so religar com teste controlado.
	if EVAL_JITTER > 0:
		eval += (_ai_randi_range(0, 200) - 100) / 100.0 * EVAL_JITTER

	# §64 bonus de armar (ver SETUP_BONUS_WEIGHT)
	var setup_gain = 0
	var setup_name = ""
	# movimento (tipo 0) fora: dash da Mutant libera ForwardDashFollowup e o
	# bonus virou dash em excesso (A/B 74b: Mutant 1/8, -569 HP, 133 dashes).
	if SETUP_BONUS_WEIGHT > 0 and evaluee.hp > 0 and not (evaluee_state and evaluee_state.type == 0):
		var after = usable_after if usable_after != null else _setup_usable(evaluee, true)
		for n in after:
			if not usable_before.has(n) and after[n] > setup_gain:
				setup_gain = after[n]
				setup_name = n
		if unlock_after != null:
			var fresh = []
			for n in unlock_after:
				if not unlock_before.has(n):
					fresh.append(n)
			if fresh.size() >= UNLOCK_MIN:
				for n in fresh:
					if unlock_after[n] > setup_gain:
						setup_gain = unlock_after[n]
						setup_name = "unlock:" + n
	var grab_gain = 0
	if GRAB_HOLD_WEIGHT > 0 and evaluee_state and opponent.hp > 0 and opponent.current_state().state_name == "Grabbed":
		grab_gain = _grab_damage(evaluee_state, evaluee)
	eval += setup_gain * SETUP_BONUS_WEIGHT + grab_gain * GRAB_HOLD_WEIGHT
	if setup_gain > 0 or grab_gain > 0:
		_setup_hits[action] = [setup_gain, grab_gain, setup_name]

	# §79 valor do estado no fim da sim (perspectiva do evaluee)
	if VALUE_W != 0 and evaluee.hp > 0 and opponent.hp > 0:
		eval += VALUE_W * _value(evaluee, opponent, ghost_game)

	_sim_record[_sim_key(id, action, data, opponent_action, opponent_data, extra.get("_pek"))] = {
		"dmg_dealt": raw_dealt, "dmg_taken": raw_taken, "frame_adv": frame_advantage, "hit": first_hit, "ordy": opponent_ready_tick}
	return {"eval":eval, "feint":feint, "distance_closed":distance_closed, "damage_taken":damage_taken,
		"damage_dealt":damage_dealt, "frame_advantage":frame_advantage, "setup":setup_gain, "grab":grab_gain, "spawned":spawned}


# Returns the frame at which you should block to parry a given move.
# ID is of the blocking player.
func get_block_data(opponent_action, opponent_data, id, opponent_extra=null):

	setup_ghost_game()

	var evaluee = ghost_game.get_player(id)
	var opponent = evaluee.opponent

	opponent.is_ghost = true
	opponent.queued_action = opponent_action
	opponent.queued_data = opponent_data
	if opponent_extra != null:
		opponent.queued_extra = opponent_extra

	evaluee.queued_action = "ParryHigh"
	evaluee.queued_data = {"Block Height":{"y":0}, "Melee Parry Timing":{"count":19}}
	evaluee.queued_extra = null
	evaluee.is_ghost = true
	
	var tick = 0
	# If the move doesn't hit, only go for 20 frames then return a default of 4
	while evaluee.ghost_blocked_melee_attack == -1 and tick < 20: 
		ghost_game.simulate_one_tick()
		tick += 1
	
	return {"Block Height":{"y":1 if evaluee.ghost_wrong_block == "Low" else 0}, "Melee Parry Timing":{"count":evaluee.ghost_blocked_melee_attack if evaluee.ghost_blocked_melee_attack != -1 else 4}}

# ponytail: so o motor otimizado chama isso -- get_best_move (motor cru,
# baseline intocada, "IA simulada crua") continua chamando get_block_data
# puro, sem essa camada. get_block_data simula o bloqueio contra a jogada
# PREVISTA (opponent_action, calculada por make_move() antes desta chamada) --
# se a previsao erra e o oponente na verdade tem um golpe mais rapido
# disponivel AGORA (mesmo scan de _incoming_threat), a IA simula bloquear o
# golpe errado e o Parry sai com eval ruim contra golpe rapido nao-previsto.
# Aqui, se o scan reativo achar candidato mais rapido (frames < startup da
# previsao), simula contra ESSE em vez da previsao -- hedge contra previsao
# errada especificamente pro caso que importa (golpe rapido).
#
# ponytail (2026-07-31, erro #2 "ParryHigh/Burst mortos", medido: 9 ParryHigh
# reais em 4 partidas, 0 parry/0 block/0 dano nos dois lados): `reactive.button`
# SO vem preenchido pelo ramo de chute de _incoming_threat (ver docstring da
# funcao) -- ou seja, este hedge sempre substitui a previsao de verdade
# (opponent_action, leitura simulada completa de make_move()) por um botao
# ADIVINHADO entre TODOS os que o oponente livre poderia apertar. Quando o
# oponente esta parado/neutro a previsao tende a ser algo sem startup real
# (predicted_startup alto), entao o chute quase sempre "parece mais rapido" e
# vence -- e o timing exato do Parry sai calibrado pro golpe chutado, que na
# partida real quase nunca e o que o oponente realmente da. `reactive.confirmed`
# so fica true nos dois ramos que representam golpe/projetil JA comprometido
# (nunca setam `button`), entao a linha abaixo desliga este hedge ate
# _incoming_threat conseguir anexar `button` a uma ameaca confirmada de verdade.
func get_block_data_optimized(evaluee, opponent, opponent_action, opponent_data, id, opponent_extra=null):
	var reactive = _incoming_threat(evaluee, opponent)
	if reactive.threatened and reactive.button != null and reactive.confirmed:
		var predicted_state = opponent.state_machine.get_state(opponent_action)
		var predicted_startup = _state_frame_data(predicted_state, opponent).startup if predicted_state != null else 999
		if reactive.frames < predicted_startup:
			var override_variants = get_option_data(reactive.button.action_name, {},
				reactive.button.state.data_ui_scene if reactive.button.state != null else null, opponent)
			if not override_variants.empty() and not (override_variants[0] is String and override_variants[0] == "Parry"):
				opponent_action = reactive.button.action_name
				opponent_data = override_variants[0]
	return get_block_data(opponent_action, opponent_data, id, opponent_extra)


# Takes a potential data node as input (ActionUIData or XYPlot/Slider etc.)
# Recursively generates a dictionary of arrays of possible inputs to an ActionUIData.
func get_data_structure(control_node, fighter=null):
	# Account for unused code, halves time to process Grab
	if !control_node.visible and control_node.get_name() == "Jump" and get_children_names(control_node.get_parent()) == ["Direction", "Dash", "Jump"]:
		return {control_node.get_name():[false]}
	
	var script = control_node.get_script()
	if script != null:
		for UIElement in checkable_menu.get_children():
			if script == UIElement.get_script():
				# If it's a custom UIElement, we do nothing. Will be fixed eventally
				match UIElement.get_name():
					"XYPlot":
						return {control_node.get_name():get_possible_xyplot_outputs(control_node)}
					"8Way":
						var possible_dirs = []
						for dir in control_node.DIRS:
							if control_node.get(dir):
								possible_dirs.append(control_node.get_value(dir))
						return {control_node.get_name():possible_dirs}
					"Slider":
						return {control_node.get_name():make_unique([{"x":control_node.min_value}, {"x":control_node.max_value}, {"x":(control_node.min_value+control_node.max_value)/2}])}
					"CountOption":
						return {control_node.get_name():{"count":make_unique([control_node.min_value, control_node.max_value, (control_node.min_value+control_node.max_value)/2])}}
					"OptionButton":
						return {control_node.get_name():get_enabled_options(control_node)}
					"CheckButton":
						return {control_node.get_name():[true, false]}

	if control_node is Container:
		activate_action_ui_data(control_node, fighter)
		var test_data = {}
		var datum = null
		for child in control_node.get_children():
			datum = get_data_structure(child, fighter)
			if datum is int:
				return null
			elif datum != null and not datum is Array:
				test_data[datum.keys()[0]] = datum.values()[0]
		
		
		if test_data.keys().size() > 1:
			return verify_data_structure(control_node, test_data)
		elif datum is Array:
			return verify_data_structure(control_node, datum)
		elif datum != null:
			return verify_data_structure(control_node, datum.values()[0] )
		else:
			return [null]

# Turns the pile of spaghetti made in the above function into an an array of data
func split_potential_data(data):
	debug_print(data)
	var result = [{}]
	
	for key in data.keys():
		var new_result = []
		var value = data[key]
		
		if value is Array:
			for item in value:
				for existing_dict in result:
					var new_dict = existing_dict.duplicate()
					new_dict[key] = item
					new_result.append(new_dict)
		elif value is Dictionary:
			var sub_permutations = split_potential_data(value)
			for sub_perm in sub_permutations:
				for existing_dict in result:
					var new_dict = existing_dict.duplicate()
					new_dict[key] = sub_perm
					new_result.append(new_dict)
		else:
			for existing_dict in result:
				existing_dict[key] = value
			new_result = result
		
		result = new_result
	
	return result
	
	
func get_enabled_options(option_button: OptionButton) -> Array:
	var enabled_options = []
	var items = option_button.get_item_count()
	for option in range(items):
		if not option_button.is_item_disabled(option):
			enabled_options.append({
				id = option, 
				name = option_button.items[option]
			})

	return enabled_options
	
# An AI generated bit to get possible XYPlot values (that I've manually fixed)
# It gets up, down, left and right if applicable, then the extremities of the limited area if it is limited
func create_output(x: float, y: float, xy_plot, panel_radius) -> Dictionary:
	return xy_plot.as_percentage_int_vec(Vector2(x, y) * panel_radius)

func get_possible_xyplot_outputs(xy_plot: XYPlot) -> Array:
	var outputs = []
	var panel_radius = xy_plot.panel_radius
	var facing = xy_plot.facing * target_player.get_facing_int()
	var limit_angle = xy_plot.limit_angle
	var limit_center = xy_plot.get_limit_center()
	var limit_range = xy_plot.get_limit_range()

	# Add (1, 0) and (-1, 0) if within allowed angle
	if not limit_angle or abs(Utils.angle_diff(0, limit_center)) <= limit_range / 2:
		outputs.append(create_output(facing, 0, xy_plot, panel_radius))
	if not limit_angle or abs(Utils.angle_diff(PI, limit_center)) <= limit_range / 2:
		outputs.append(create_output(-facing, 0, xy_plot, panel_radius))

	# Add (0, 1) and (0, -1) if within allowed angle
	if not limit_angle or abs(Utils.angle_diff(-PI/2, limit_center)) <= limit_range / 2:
		outputs.append(create_output(0, -1, xy_plot, panel_radius))
	if not limit_angle or abs(Utils.angle_diff(PI/2, limit_center)) <= limit_range / 2:
		outputs.append(create_output(0, 1, xy_plot, panel_radius))

	# If angle is limited, add extremities
	if limit_angle:
		var left_extremity = Utils.ang2vec(limit_center - limit_range / 2)
		var right_extremity = Utils.ang2vec(limit_center + limit_range / 2)
		outputs.append(create_output(left_extremity.x * facing, left_extremity.y, xy_plot, panel_radius))
		outputs.append(create_output(right_extremity.x * facing, right_extremity.y, xy_plot, panel_radius))

	return outputs

# From the actual DI code
func di_as_percentage_int_vec(vec2:Vector2):
	return {
		"x":int(round(vec2.x * 100)), 
		"y":int(round(vec2.y * 100)), 
	}

#Stole this from Reddit u/Dizzy_Caterpillar777
func make_unique(arr: Array) -> Array:
	var dict := {}
	for a in arr:
		dict[a] = 1
	return dict.keys()
	
func get_children_names(node):
	var children_names = []
	for child in node.get_children():
		children_names.append(child.get_name())
	return children_names

func get_option_data(option: String, extra: Dictionary, data_ui_scene, fighter) -> Array:
	var temp_data = [null]
	debug_print("--------------")
	debug_print("checking " + option)
	if data_ui_scene != null:
		var possible_data = []
		if option in quick_data_lookup:
			possible_data = quick_data_lookup[option]
		else:
			var data_scene_instance = data_ui_scene.instance()
			possible_data = get_data_structure(data_scene_instance, fighter) 
			data_scene_instance.free()
		temp_data = split_potential_data(possible_data) if possible_data is Dictionary else possible_data
		# §95: quick_data_lookup ja esta no formato do painel vanilla; so painel de mod precisa
		# conferir. Passar tudo pelo formato do painel quebrou os builds 111-133: o marcador
		# "Parry" e as variantes do Grab viravam o padrao do painel (todo parry com timing 1,
		# Grab nunca com Dash), e o "homing" do SuperJump virava direcao fixa se o 1o uso
		# fosse em combo.
		var vanilla_panel = data_ui_scene.resource_path.begins_with("res://ui/") or data_ui_scene.resource_path.begins_with("res://characters/")
		if not (vanilla_panel and option in quick_data_lookup):
			temp_data = _match_data_shape(temp_data, data_ui_scene, fighter)
		debug_print(temp_data)
	return temp_data

# §87: a sim tem que mandar o MESMO formato de data que o painel real manda.
# get_data_structure desembrulha painel com 1 controle reconhecido, mas o painel
# pode ter mais filhos e get_data proprio (Delta BlasterSummon: {"Aim": {x,y}},
# a varredura dava {x,y}; DeltaBlasterSpawn le data.Aim.x -> null.x -> crash).
# Formato de referencia = get_data() do proprio painel, cacheado por cena.
# ponytail: 1 formato por cena na partida toda; painel de mod que troca de formato no meio
# (combo, chao/ar) pede cache por decisao.
var _data_shape_cache = {}
func _match_data_shape(variants, data_ui_scene, fighter):
	if not variants is Array or data_ui_scene == null:
		return variants
	var key = data_ui_scene.resource_path
	if not _data_shape_cache.has(key):
		var node = data_ui_scene.instance()
		activate_action_ui_data(node, fighter)
		_data_shape_cache[key] = node.get_data() if node.has_method("get_data") else null
		if node.get_parent():
			node.get_parent().remove_child(node)
		node.free()
	var shape = _data_shape_cache[key]
	if not shape is Dictionary or shape.empty():
		return variants
	var out = []
	for v in variants:
		# "Parry" = marcador que so o get_block_data resolve. has_all: ordem das chaves nao importa.
		if v is String and v == "Parry":
			out.append(v)
		elif v is Dictionary and v.size() == shape.size() and v.has_all(shape.keys()):
			out.append(v)
		elif shape.size() == 1 and v != null and not (v is Dictionary and v.has(shape.keys()[0])):
			out.append({shape.keys()[0]: v})
		else:
			out.append(shape.duplicate(true))
	return out

var _duo_ghosts = {}

func setup_ghost_game():
	# ponytail: root cause of the multi-second freeze per AI decision was
	# reinstancing + restarting Game.tscn (full character reload) on every
	# single eval_move()/get_block_data() call inside the button x data-variant
	# loop. Reuse the same ghost_game instance and just resync state (cheap)
	# instead of rebuilding the whole scene (expensive) each time.
	# 2v2: um ghost por dupla assento x oponente (no maximo 2 por IA). Destruir e recriar a cada
	# troca de oponente derrubava o jogo no turno da troca.
	var seats = game.duo_ghost_seats()
	if seats != null:
		ghost_game = _duo_ghosts.get(str(seats))
	if not (ghost_game and is_instance_valid(ghost_game)):
		var _new_start_ms = OS.get_ticks_msec()
		var gg_scene = load("res://Game.tscn")
		ghost_game = gg_scene.instance()

		if multihustle:
			ghost_game.set_script(Global.current_game.get_script())
			ghost_game.multiHustle_CharManager = Global.current_game.multiHustle_CharManager

		ghost_game.is_ghost = true
		ghost_game.visible = false
		ghost_viewport.add_child(ghost_game)

		ghost_game.start_game(true, game.duo_ghost_data(main.match_data))
		# §95: partida com a opcao "Prediction" desligada: o ghost herdava false e
		# Game.tick voltava na 1a linha -- nenhuma sim andava, a IA jogava cega.
		ghost_game.prediction_enabled = true
		ghost_game.ghost_speed = 100
		ghost_game.ghost_freeze = false
		# §95: so a IA tica este ghost. O vanilla chama ghost_tick sozinho a cada frame
		# (_process/_physics_process): simulava a toa entre as decisoes.
		ghost_game.set_process(false)
		ghost_game.set_physics_process(false)
		_ghost_new_ms += OS.get_ticks_msec() - _new_start_ms
		if seats != null:
			_duo_ghosts[str(seats)] = ghost_game

	# medido sempre (era so com debug_state): o evento de decisao do modo lote
	# (resync_ms/sims, §49.7) saia zerado com o debug desligado. Custo: 2 leituras
	# de relogio por simulacao.
	var _resync_start_ms = OS.get_ticks_msec()
	game.ai_copy_to_ghost(ghost_game, experimental_speedup)
	_resync_ms += OS.get_ticks_msec() - _resync_start_ms
	_resync_calls += 1
	# 3a copia da decisao: ghost sujo de uma sim, objeto ja reaproveitado. Le ~30 mil campos
	# (~0,2 s): opts.copy_audit = N audita uma decisao a cada N.
	if _resync_calls == 3 and _batch_opt("copy_audit"):
		_audit_n += 1
		if _audit_n % int(_batch_cfg()["opts"]["copy_audit"]) != 0:
			return
		_batch_event({"ev": "copy_audit", "seat": ai_id, "t": game.current_tick, "diff": game.ai_copy_audit(ghost_game)})


	
# ============================================================================
# Sim v3 -- mesma simulacao do get_best_move "cru" logo abaixo (ele
# nao mudou uma linha), so a ORDEM de processamento. Hoje cada botao
# multi-variante (Jump = 8 direcoes, Grab = varias combinacoes de
# dash/direcao) paga um eval_move (resync completo) POR VARIANTE, mesmo pros
# que claramente nao vao vencer. Fase 1 avalia cada botao com UMA variante
# representativa (1 resync por botao, nunca mais); fase 2 so varre TODAS as
# variantes (evaluate_button, sem alteracao nenhuma) dos botoes que
# sobreviveram dentro da folga da fase 1. Corta o produto botoes x variantes
# no caso comum, sem mudar a precisao de nenhum candidato que de fato chega a
# ser avaliado -- so muda QUAIS chegam.
#
# ponytail: a variante representativa da fase 1 e sempre a primeira da lista
# (com o mesmo tratamento do placeholder "Parry" que evaluate_button ja faz).
# Pra botoes com direcao isso pode nao ser a melhor variante, e um botao bom
# com a primeira variante ruim pode ficar de fora da fase 2. Se a medicao
# mostrar golpe bom sendo descartado, o proximo passo e levar as 2 melhores
# variantes pra fase 1, nao redesenhar tudo.
func _get_best_move(extra, id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action="Continue", opponent_data=null, opponent_extra=null) -> Dictionary:
	if optimized:
		return get_best_move_v3(extra, id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action, opponent_data, opponent_extra)
	return get_best_move(extra, id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action, opponent_data)

# ponytail (2026-08-06): o cabecalho da decisao (quem e quem, distancia, ameaca
# reativa/prevista, gap, velocidade de aproximacao) saiu de dentro do
# get_best_move_v3 pra ca sem mudar UMA conta -- a v4 precisa do mesmo cabecalho
# nos DOIS assentos pra montar a matriz, e duplicar essas contas seria duas
# versoes do mesmo numero pra manter em sincronia.
func _decision_ctx(seat_id, opponent_action):
	var evaluee = game.get_player(seat_id)
	var opponent = game.get_player(evaluee.opponent.id)
	# Filtro por balde -- calculado UMA vez por decisao, nao por botao.
	# threatened vem do mesmo motor de ameaca do frame data (secao "motor
	# frame data" acima) OU-ado com _predicted_attack_threat: _incoming_threat
	# sozinho so pega golpe/projetil JA comprometido (reativo) ou, no maximo,
	# um scan cego de pior-caso travado atras de "oponente livre pra agir
	# AGORA" -- ele nao sabe nada sobre o que o motor sim ja concluiu que o
	# oponente vai fazer. opponent_action/opponent_data JA sao essa previsao
	# (leitura completa feita antes, em make_move()) -- so faltava usar aqui.
	# gap/closing_speed sao as mesmas contas que _score_by_frame_data ja usa
	# pra saber se um ataque chega a tempo.
	# ponytail (2026-07-31): guardado o dict inteiro (nao so .threatened) pra
	# reaproveitar `.confirmed`/`.frames` no desempate de coinflip da fase 2 --
	# mesma leitura, sem chamar _incoming_threat de novo.
	var reactive_threat = _incoming_threat(evaluee, opponent)
	return {
		"buttons": _buttons_for(seat_id),
		"evaluee": evaluee,
		"opponent": opponent,
		"dist": sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2)),
		"reactive_threat": reactive_threat,
		"threatened": reactive_threat.threatened \
			or _predicted_attack_threat(evaluee, opponent, opponent_action),
		"gap": _gap(evaluee, opponent),
		"closing_speed": _closing_speed(evaluee, opponent),
		# ponytail (2026-08-18, pedido do usuario): sinais adicionais, calculados
		# aqui pra so pagar uma vez por decisao (mesma razao do resto do dict).
		"punish_window": _opponent_whiff_punish_window(evaluee, opponent),
		"opponent_defend_rate": game.get_defend_rate(opponent.id) if game != null and game.has_method("get_defend_rate") else 0.0,
	}

# Fase 1: uma simulacao por botao candidato, so pra saber a ORDEM de
# prioridade -- mesmo filtro do get_best_move cru, linha por linha, mais
# o balde por contexto.
# ponytail: os dois `continue` binarios que existiam aqui (defend sem
# threatened, attack fora de alcance) filtravam candidato ANTES de
# eval_move_v3 rodar -- cortava Grab/ranged que so acertam via
# comportamento que o gate nao ve (projetil, dash embutido, juke).
# Decidido em conversa (ESTADO_ATUAL sec 16): "C" -- gate liberal, deixa
# eval_move_v3 simular e descobrir se conecta de verdade. So resta um
# corte de seguranca pra alcance FISICAMENTE impossivel (ATTACK_MISS_MARGIN),
# que poupa CPU sem arriscar cortar golpe bom.
#
# ponytail (2026-08-06): saiu de dentro do get_best_move_v3 pra ca, linha por
# linha, porque a v4 roda esta MESMA fase 1 nos dois assentos pra montar o
# cardapio da matriz. Nenhuma condicao mudou -- se mudar, v3 e v4 param de ser
# comparaveis e a medicao inteira perde o sentido.
func _phase1_sweep(extra, id, ctx, limit_by_difficulty, opponent_action, opponent_data, opponent_extra, _decision_deadline_ms) -> Dictionary:
	var evaluee = ctx.evaluee
	var opponent = ctx.opponent
	var dist = ctx.dist
	var gap = ctx.gap
	var closing_speed = ctx.closing_speed
	var approx_best = -999999
	var approx = []
	# ponytail: ataques cortados so pelo filtro de alcance (fora de range
	# mesmo com toda a folga) -- guardados a parte pra servir de ultimo
	# recurso quando `threatened` e ninguem mais sobra (ver uso abaixo). Sem
	# isso, ficar fora de alcance com o oponente ameacando virava Continue de
	# graca (eval 0, nunca compete com nada) em vez de tentar QUALQUER coisa.
	var reach_filtered = []
	# ponytail (2026-08-18, pedido do usuario): menor startup entre os
	# candidatos de ataque que sobrevivem ao filtro de alcance -- usado depois
	# do loop pra saber se a gente PERDE a corrida de velocidade contra a
	# ameaca do oponente (ver bloco "outsped" abaixo).
	var min_attack_startup = 999
	for button in ctx.buttons.buttons:
		if _clock_ms() > _decision_deadline_ms:
			break
		# ponytail: "Continue" fora da concorrencia normal -- e um botao de
		# verdade com score raramente muito diferente de 0, entao empata
		# facil dentro da folga do leeway (sorteio aleatorio entre quem fica
		# perto do melhor score) e ganha o sorteio mesmo sem ser o melhor. So
		# deve ser usado quando nao ha ataque possivel nem defesa necessaria --
		# ou seja, so pelos dois fallbacks (lista vazia / ultimo recurso sob
		# ameaca), nunca no sorteio.
		if button.action_name == "Continue":
			continue
		if id != target_player.id and button.action_name in OPP_HATCHES:
			continue
		var _p1d = _batch_opt("log_p1") and button.is_visible() and id == ai_id
		var reach_probe_key = ""
		if _p1d:
			_p1_diag[button.action_name] = "corte"
		if (button.is_visible() and ((button.state == null or (button.state.type != 0 and button.state.type <= difficulty)) or !limit_by_difficulty)) and !(button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name) and !(dist > 200 and button.state and button.state.type == 1):
			var info = _state_frame_data(button.state, evaluee)
			var bucket = "movement"
			if _is_defensive(button.action_name):
				bucket = "defend"
				# ponytail: threatened nao filtra mais -- vira so um sinal que
				# eval_move_v3 ja usa a propria simulacao pra decidir se
				# defender valeu a pena (defesa sem ameaca simula como turno
				# perdido, perde pro ataque/movimento naturalmente).
			elif info.damage > 0:
				bucket = "attack"
				# ponytail: sem _state_advance(button.state) aqui, um golpe que
				# avanca sozinho (dash embutido no proprio estado, tipo Swipe/
				# AcidSlashJ) ficava excluido so por a velocidade ATUAL nao
				# estar fechando -- movimento virava a unica opcao sobrando.
				var gap_at_hit = gap - closing_speed * info.startup - _state_advance(button.state)
				# ponytail: JUKE_REACH_BONUS so relaxa o filtro (quem decide se
				# realmente conecta e a simulacao de verdade em
				# _try_juke_variant). ATTACK_MISS_MARGIN e a folga extra
				# (chute, ~100-150px) pra golpes com comportamento que o gate
				# nao enxerga (projetil que spawna, delay de charge,
				# multi-fase) -- so corta o que e alcance fisicamente
				# impossivel mesmo somando toda folga conhecida.
				var reach_with_juke = info.reach
				var effective_miss_margin = ATTACK_MISS_MARGIN
				if not opponent.is_grounded():
					effective_miss_margin = max(0, ATTACK_MISS_MARGIN - AIRBORNE_ATTACK_MARGIN_PENALTY)
				if reach_with_juke + effective_miss_margin < gap_at_hit and not _opens_setup(button.state, evaluee):
					# §92 sonda de alcance: o alcance estatico vem do .tscn, mas golpe que move a
					# hitbox por codigo (h.x = oponente - eu) ou teleporta no _enter acerta longe
					# do que o .tscn diz. Simula ate REACH_PROBE vezes por golpe; se acertar, o
					# golpe nunca mais e cortado por alcance nesta partida. Generico.
					var rk = str(id) + "|" + button.action_name
					if REACH_PROBE > 0 and _reach_live.has(rk):
						if _p1d:
							_p1_diag[button.action_name] = "alcance_livre"
					elif REACH_PROBE > 0 and _reach_probes.get(rk, 0) < REACH_PROBE:
						_reach_probes[rk] = _reach_probes.get(rk, 0) + 1
						reach_probe_key = rk
					else:
						if _p1d:
							_p1_diag[button.action_name] = "alcance"
						reach_filtered.append(button)
						continue
				if info.startup < min_attack_startup:
					min_attack_startup = info.startup
			var approx_result = _approx_eval_button(button, extra, id, opponent_action, opponent_data, opponent_extra)
			if reach_probe_key != "":
				var rk_hit = approx_result.get("damage_dealt", 0) > 0
				if rk_hit:
					_reach_live[reach_probe_key] = true
				if _p1d:
					_p1_diag[button.action_name] = "sonda_acertou" if rk_hit else "sonda_errou"
				if not rk_hit:
					reach_filtered.append(button)
					continue
			if _lacks_data(button, approx_result.get("data")):
				continue
			var e = approx_result.eval
			var a_pe = null
			# §66c: ataque que so conecta com uma opcao do painel extra (juke, voo...)
			# tinha nota baixa aqui e nunca chegava na fase 2. Rankeia pelo melhor de
			# {sem, 1 variante sorteada do painel}; a fase 2 testa ate PANEL_VARIANTS_MAX.
			if bucket == "attack" and PANEL_VARIANTS_MAX > 0 and _clock_ms() <= _decision_deadline_ms:
				var pv = _panel_variants(id, button.action_name)
				if not pv.empty():
					var pe1 = pv[_pv_rng.randi() % pv.size()]
					var jr = _approx_eval_button(button, _with_pe(extra, pe1), id, opponent_action, opponent_data, opponent_extra)
					var je = jr.eval - PANEL_VARIANT_COST
					if je > e:
						e = je
						approx_result = jr
						a_pe = pe1
			if bucket == "attack":
				# ponytail (2026-08-18, pedido do usuario): oponente comprometido
				# numa animacao que ja passou da propria janela ativa (whiff) e
				# ainda preso -- empurra pro ataque em vez de deixar a janela
				# passar em branco (eval_move_v3 nao sabe de "whiff", so simula
				# a partir de agora).
				if ctx.get("punish_window"):
					e += WHIFF_PUNISH_BONUS_WEIGHT
				# ponytail (2026-08-18, pedido do usuario): historico REAL do
				# oponente (game.gd, ultimas OPPONENT_TENDENCY_WINDOW acoes de
				# verdade) mostrando defesa demais -- agarrao vence bloqueio por
				# regra do jogo, entao puxa o Grab pra cima quando o padrao
				# aparece. So pelo nome (mesma convencao de _is_defensive).
				if "Grab" in button.action_name and ctx.get("opponent_defend_rate", 0.0) > TENDENCY_DEFEND_THRESHOLD:
					e += TENDENCY_GRAB_BONUS_WEIGHT * ctx.opponent_defend_rate
			# ponytail (2026-08-06): "data" (a variante 0 que a fase 1 de fato
			# simulou) passou a viajar junto -- a v4 monta a matriz com o par
			# (acao, data) exato desta simulacao, senao a coluna 0 nao poderia
			# ser reaproveitada. A v3 ignora a chave.
			approx.append({"button": button, "eval": e, "feint": approx_result.feint, "bucket": bucket, "data": approx_result.get("data"), "pe": a_pe, "spawned": approx_result.get("spawned", false)})
			if _p1d:
				_p1_diag[button.action_name] = [bucket, stepify(e, 0.1)]
			if e > approx_best:
				approx_best = e

	# ponytail (2026-08-18, pedido do usuario): quando o oponente ameaca com
	# MENOS frames pra acertar do que o nosso melhor ataque precisa pra
	# alcancar (perde a corrida de velocidade numa troca reta -- "menor chance
	# de acertar que a outra IA"), empurra pra reposicionar em vez de trocar de
	# frente. `ctx.reactive_threat.frames` e a mesma ameaca mais rapida que o
	# resto do arquivo ja le (_incoming_threat); so entra com ameaca real
	# (.threatened), senao dispara em neutro sem ninguem amecando nada. Defesa
	# fica de ULTIMO recurso de proposito -- ja e o que o resto do sistema faz
	# quando nada mais pontua bem (force_defense/threatened), essa mudanca so
	# reforca movimento, nao toca no balde "defend".
	var outsped = ctx.reactive_threat.threatened and ctx.reactive_threat.frames < min_attack_startup
	if outsped:
		for a in approx:
			if a.bucket == "movement":
				a.eval += OUTSPED_MOVEMENT_BONUS_WEIGHT
				if a.eval > approx_best:
					approx_best = a.eval

	# Ultimo recurso: nada no alcance mas ha risco de dano -- tenta o melhor
	# ataque fora de alcance (a favor de eventualmente conectar via
	# comportamento que o gate nao modela, tipo projetil) em vez de aceitar
	# Continue de graca (eval 0 fixo, nunca penalizado). So entra quando
	# `approx` fica vazio, entao nao compete com nenhum candidato real.
	if approx.empty() and ctx.threatened and not reach_filtered.empty():
		for button in reach_filtered:
			if _clock_ms() > _decision_deadline_ms:
				break
			var approx_result = _approx_eval_button(button, extra, id, opponent_action, opponent_data, opponent_extra)
			if _lacks_data(button, approx_result.get("data")):
				continue
			var e = approx_result.eval
			approx.append({"button": button, "eval": e, "feint": approx_result.feint, "bucket": "attack", "data": approx_result.get("data")})
			if e > approx_best:
				approx_best = e

	return {"approx": approx, "approx_best": approx_best}

# ponytail (2026-08-06): corpo INTEIRO de get_best_move_v3 ate o sorteio final,
# extraido sem mudar UMA linha -- so pra ser chamavel duas vezes (nosso assento
# e o do oponente) devolvendo a lista de candidatos sem colapsar. get_best_move_v3
# vira um wrapper fino (sorteio aleatorio, igual sempre foi); _v4_decide usa a
# MESMA lista pra montar a matriz. Pedido explicito do usuario: v4 e a v3
# inteira (baldes + force_defense + prune de parry ocioso + coinflip do Burst),
# so a ULTIMA escolha muda.
func _v3_candidate_moves(extra:Dictionary, id:int, leeway_percentage:float, allow_leeway:bool, limit_by_difficulty:bool, randomise_burst:bool, opponent_action="Continue", opponent_data=null, opponent_extra=null, menu_k:int=0, deadline_ms:int=-1) -> Array:
	if multihustle:
		Network.multihustle_action_button_manager.set_active_buttons(id, 2-id%2==2)

	var ctx = _decision_ctx(id, opponent_action)
	var evaluee = ctx.evaluee
	var opponent = ctx.opponent
	var reactive_threat = ctx.reactive_threat
	var threatened = ctx.threatened

	# ponytail: orcamento de tempo do turno inteiro (fase 1 + fase 2). So 2
	# bots rodam hoje (singleplayer), entao 400ms por decisao e confortavel --
	# ver ESTADO_ATUAL sec 16/discussao sobre score continuo. Checado nos dois
	# loops abaixo, nunca corta no meio de um botao ja iniciado.
	var _decision_deadline_ms = _clock_ms() + MAX_DECISION_MS
	# v4 passa o prazo da decisao inteira (ver V4_OPP_MENU_SHARE)
	if deadline_ms >= 0:
		_decision_deadline_ms = deadline_ms

	var sweep = _phase1_sweep(extra, id, ctx, limit_by_difficulty, opponent_action, opponent_data, opponent_extra, _decision_deadline_ms)
	var approx = sweep.approx
	var approx_best = sweep.approx_best

	# Fase 2: so quem sobrou dentro da folga da fase 1 paga a varredura cheia.
	# Ataque/defesa reaproveitam o eval da fase 1 pra variante 0 (cache, zero
	# risco); movimento poda pra ~3 direcoes representativas em vez de todas.
	var moves = []
	var best_score = -999999
	# v4 (menu_k > 0): os K melhores da fase 1 vao pra fase 2, sem janela de
	# leeway, e saem os K melhores da fase 2 -- ver V4_MENU_K.
	if menu_k > 0:
		approx = approx.duplicate()
		approx.sort_custom(self, "_by_eval_desc")
		if id == target_player.id:
			_my_sweep = approx
		if approx.size() > menu_k:
			var rest = approx.slice(menu_k, approx.size() - 1)
			approx = approx.slice(0, menu_k - 1)
			if SPAWN_SLOT > 0 and id == target_player.id and menu_k > 1:
				_reserve_spawn_slot(approx, rest)
	for a in approx:
		if _clock_ms() > _decision_deadline_ms:
			# v4: sem tempo pra refinar, entra com a nota da fase 1 (variante 0
			# ja simulada) -- cardapio cortado no meio virava 1 jogada e a v4
			# jogava pura sem querer.
			if menu_k > 0:
				moves.append({"action": a.button.action_name, "eval": a.eval, "data": a.data, "feint": a.feint, "pe": a.get("pe")})
				continue
			break
		if menu_k > 0:
			pass
		elif allow_leeway:
			if abs(approx_best - a.eval) > approx_best * leeway_percentage:
				continue
		elif a.eval < approx_best:
			continue
		var evaluation
		if a.bucket == "movement":
			evaluation = _evaluate_movement_button(a.button, extra, id, opponent_action, opponent_data, opponent_extra, a, _decision_deadline_ms)
		else:
			# §65b: nota da fase 1 veio COM juke -> fase 2 simula com o mesmo juke (o cache
			# reaproveita a.eval como variante 0; sem isso a nota de juke ia pra jogada sem juke)
			var ex2 = _with_pe(extra, a.get("pe"))
			evaluation = _evaluate_button_cached(a.button, ex2, id, opponent_action, opponent_data, a.eval, a.feint, opponent_extra, _decision_deadline_ms)
			if a.get("pe") != null and evaluation.data != null:
				evaluation.pe = a.pe
		# Restrito a "attack": juke e reposicionamento de graca em cima de um
		# golpe, nao um jeito de andar de graca -- com "movement" no filtro, a
		# IA jukeava pra so se aproximar (2026-07-22, reportado em partida real:
		# "usa juke pra se aproximar em vez de atacar"), sem nenhum dano no fim.
		if a.bucket == "attack" and evaluation.data != null and _clock_ms() <= _decision_deadline_ms:
			var juke_evaluation = _try_panel_variants(a.button.action_name, evaluation, extra, id, opponent_action, opponent_data, opponent_extra, _decision_deadline_ms)
			if juke_evaluation != null:
				evaluation = juke_evaluation
		if menu_k > 0:
			moves.append(evaluation)
			continue
		if best_score < evaluation.eval:
			if !allow_leeway or abs(best_score - evaluation.eval) >= best_score*leeway_percentage:
				moves = [evaluation]
			best_score = evaluation.eval
		elif allow_leeway and abs(best_score - evaluation.eval) <= best_score*leeway_percentage:
			moves.append(evaluation)

	if menu_k > 0:
		moves.sort_custom(self, "_by_eval_desc")
	debug_print("Options were: " + str(make_options_readable(moves)))

	# ponytail (2026-07-31, pedido do usuario -- log real mostrou 5/5 Burst
	# perdendo o coinflip pra Continue e 2 empates de leeway perdendo ParryHigh
	# pra ataque, sempre por sorteio, nunca por nota): quando o oponente tem
	# ameaca CONFIRMADA (golpe/projetil ja comprometido, nao o chute de botao
	# livre -- `reactive.confirmed`, ver _incoming_threat), tira do sorteio
	# qualquer candidato empatado que nao vence a corrida contra ela. So mexe
	# quando ha de fato mais de um candidato (moves.size()>1 -- tie de leeway
	# de verdade); sem tie nao ha coinflip pra corrigir.
	var force_defense = reactive_threat.confirmed and reactive_threat.threatened
	if force_defense and moves.size() > 1:
		var evaluee_buttons_by_name = {}
		for btn in _candidate_buttons_for(id):
			evaluee_buttons_by_name[btn.action_name] = btn
		var safe_moves = []
		for m in moves:
			if _is_defensive(m.action) or m.action in ["Burst", "DefensiveBurst"]:
				safe_moves.append(m)
			else:
				# ponytail (2026-07-31): exigir damage > 0 aqui NAO e detalhe.
				# _state_frame_data devolve startup 0 (nao 999) quando o estado
				# nao tem hitbox que machuca -- fallback da linha ~653 --, entao
				# a primeira versao deste filtro lia todo movimento como
				# "startup 0, ganha a corrida de qualquer ameaca" e deixava
				# passar exatamente o caso que motivou o fix: no log do build 38
				# `['ParryHigh','DoubleJump'] => DoubleJump` sobreviveu 2x.
				# Movimento nao troca golpe com ameaca comprometida, entao sai
				# do sorteio junto com o resto que perde a corrida.
				var cand_btn = evaluee_buttons_by_name.get(m.action)
				if cand_btn != null:
					var cand_info = _state_frame_data(cand_btn.state, evaluee)
					if cand_info.damage > 0 and cand_info.startup < reactive_threat.frames:
						safe_moves.append(m)
		if not safe_moves.empty():
			moves = safe_moves

	# ponytail (2026-08-03, medido no build 40): ParryHigh 15 usos, 10 deles com
	# ZERO dano tomado na janela -- parry contra nada. Nao e defesa falhando
	# (§29.1), e turno gasto. Espelho exato do filtro acima: sem ameaca NENHUMA
	# (`threatened` ja e reativa OU jogada prevista do oponente, ver o topo da
	# funcao), candidato puramente defensivo sai do SORTEIO. Tres limites de
	# proposito: so mexe em empate de leeway (moves.size()>1 -- se defender for o
	# melhor por NOTA continua ganhando sozinho), nunca esvazia a lista, e nao
	# roda enquanto estamos sendo combados (ali defender e escapar, e o
	# ESCAPE_WEIGHT existe justamente pra isso). Burst nao e "defensivo" por
	# nome, entao segue no sorteio.
	if not force_defense and moves.size() > 1 and not threatened and opponent.combo_count <= 0:
		var active_moves = []
		for m in moves:
			if not _is_defensive(m.action):
				active_moves.append(m)
		if not active_moves.empty():
			moves = active_moves

	# ponytail: moves vazio aqui = preso em combo sem NENHUM candidato real
	# (nem ataque, nem Block/Parry/Roll/Dodge/Burst -- esses ja perderam pra
	# tudo o mais ou nem apareceram como legais neste estado). Antes disso
	# virava "Continue" de graca com o DI fixo calculado uma vez em make_move()
	# (sempre "pra longe" da posicao atual, nunca testado contra o que
	# realmente acontece). _best_escape_di testa candidatos de DI de verdade
	# pela mesma simulacao que todo o resto do arquivo confia.
	if moves.empty():
		moves.append(_best_escape_di(extra, id, opponent_action, opponent_data, opponent_extra))
	elif randomise_burst and moves[0].action == "Burst" and not force_defense:
		# ponytail: o coinflip Burst/Continue so faz sentido sem ameaca
		# confirmada mais rapida -- com ela, "Continue" e apanhar de graca
		# sabendo que dava pra Burst. force_defense ja garante que Burst
		# (defensivo) sobreviveria ao filtro acima mesmo se tivesse mais
		# candidato; aqui so evita ACRESCENTAR o Continue quando moves == [Burst].
		moves.append({"action":"Continue", "eval":0, "data":null, "feint":false})
	return moves

# Ver SPAWN_SLOT. `top` e `rest` ja ordenados por nota, melhor primeiro.
func _reserve_spawn_slot(top, rest):
	for a in top:
		if a.get("spawned"):
			return
	for a in rest:
		if a.get("spawned") and a.eval > -999999:
			_decision_info.rsv = a.button.action_name
			top[top.size() - 1] = a
			return

func get_best_move_v3(extra:Dictionary, id:int, leeway_percentage:float, allow_leeway:bool, limit_by_difficulty:bool, randomise_burst:bool, opponent_action="Continue", opponent_data=null, opponent_extra=null) -> Dictionary:
	var moves = _v3_candidate_moves(extra, id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action, opponent_data, opponent_extra)
	var chosen_move = moves[_ai_randi_range(0, moves.size()-1)].duplicate() if !moves.empty() else {"action":"Continue", "eval":-999999, "data":null, "feint":false}
	debug_print("Picking " + chosen_move.action + " with eval of " + str(chosen_move.eval) + " and data " + str(chosen_move.data))
	return chosen_move

# Sem nenhum candidato real (preso em combo, nada de Block/Parry/Roll/Dodge/
# Burst disponivel): tenta 3 DI de fuga pela mesma simulacao de ghost que o
# resto do arquivo ja usa (eval_move_v3, "Continue" com DI variando) em vez de
# aceitar o DI fixo de make_move() sem testar.
#
# ponytail (2026-08-18, decisao do usuario): criterio e SO damage_taken (do
# proprio eval_move_v3, exposto no dict de retorno) -- vence quem toma menos
# dano na janela simulada, sem preferencia de direcao. Empate exato de dano
# desempata por distancia (distance_closed mais negativo = termina mais
# longe). O eval saiu da escolha por completo; ele pesa dano tomado, vantagem
# de frame e mais uma duzia de coisas que nao interessam quando o objetivo
# declarado e escapar.
#
# ponytail (2026-08-18, REVERTIDO): teve uma versao no meio do dia que dava
# preferencia a lateral/vertical sobre "away" (so corria reto com margem de
# dano real) -- pedido do usuario, testado em partida real, piorou muito.
# Revertido pro damage_taken puro. NAO reintroduzir a preferencia de direcao
# sem pedido explicito.
func _best_escape_di(extra, id, opponent_action, opponent_data, opponent_extra):
	var evaluee = game.get_player(id)
	var opponent = game.get_player(evaluee.opponent.id)
	var away = Vector2(evaluee.get_pos().x - opponent.get_pos().x, evaluee.get_pos().y - opponent.get_pos().y)
	if away.length() == 0:
		away = Vector2(1, 0)
	# 3 candidatos: pra longe (posicao atual), so componente horizontal, so
	# componente vertical (sinal do vertical vem da posicao real, nunca
	# invertido/chutado -- se nao ha componente num eixo, cai de volta no
	# vetor cheio em vez de inventar direcao).
	var candidates_vec = [
		away.normalized(),
		Vector2(away.x, 0).normalized() if away.x != 0 else away.normalized(),
		Vector2(0, away.y).normalized() if away.y != 0 else away.normalized(),
	]
	var best = null
	for vec in candidates_vec:
		var candidate_extra = extra.duplicate()
		candidate_extra.DI = di_as_percentage_int_vec(vec)
		var result = eval_move_v3("Continue", null, candidate_extra, id, opponent_action, opponent_data, opponent_extra)
		result["action"] = "Continue"
		result["data"] = null
		# ponytail (2026-07-27): faltava guardar QUAL DI venceu -- o resultado
		# so tinha eval/distance_closed, entao o vencedor sempre executava com
		# o DI generico de make_move() (mesma classe de bug do Juke, secao
		# 14.4: placar certo, execucao real sem o dado que decidiu o placar).
		result["DI"] = candidate_extra.DI
		if best == null or result.damage_taken < best.damage_taken \
				or (result.damage_taken == best.damage_taken and result.get("distance_closed", 0) < best.get("distance_closed", 0)):
			best = result
	return best

# ============================================================================
# v4: a decisao do turno como jogo de matriz
# ============================================================================
# Pedido explicito do usuario: v4 e a v3 INTEIRA -- todo balde, force_defense,
# prune de parry ocioso, coinflip do Burst -- e a matriz entra SO na ultima
# linha, no lugar do sorteio aleatorio entre os candidatos que sobreviveram a
# tudo isso (`moves`, devolvida por _v3_candidate_moves).
#
# Fluxo de uma decisao (_v4_decide):
#   1. cardapio DELE  -- _v3_candidate_moves inteiro no assento do oponente, com
#                        os MESMOS argumentos que make_move ja usa hoje pra
#                        prever a jogada dele (leeway 0.2). A lista sobrevive
#                        em vez de colapsar num pick aleatorio.
#   2. DI de fuga     -- identico ao build 42, contra moves[0] do cardapio dele
#   3. cardapio NOSSO -- _v3_candidate_moves inteiro no nosso assento, com os
#                        MESMOS argumentos que make_move ja usa hoje pra
#                        escolher nossa jogada, opponent_action/data = moves[0]
#                        do passo 1. Isso faz moves[0] virar a COLUNA 0 da
#                        matriz de graca (mesma simulacao, mesmo resultado).
#   4. matriz         -- so as celulas fora da coluna 0 pagam simulacao extra
#   5. equilibrio     -- regret matching, sorteio pela estrategia mista
#
# Cada linha/coluna da matriz JA e um candidato totalmente refinado pela v3
# (fase 2, juke incluso) -- ao contrario da v3, que descarta as alternativas
# empatadas depois de sortear uma, a v4 usa a MISTA entre elas. O coinflip
# Burst/Continue e o proprio exemplo disso: em vez de 50/50 fixo, vira peso de
# equilibrio -- pode sair perto de 50/50 ou nao, dependendo da matriz.
func _v4_menu(extra, seat_id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action, opponent_data, opponent_extra, deadline_ms) -> Array:
	if not is_instance_valid(_buttons_for(seat_id)):
		return []
	return _v3_candidate_moves(extra, seat_id, leeway_percentage, allow_leeway, limit_by_difficulty, randomise_burst, opponent_action, opponent_data, opponent_extra, V4_MENU_K, deadline_ms)

func _by_eval_desc(a, b):
	return a.eval > b.eval

# M[i][j] = quanto vale, PRA NOS, jogar nosso candidato i (my_moves) quando ele
# joga o candidato j (opp_moves). Mesma eval_move_v3 da v3 -- a v4 nao mexe em
# avaliacao, e os dois lados ja trazem `data` totalmente refinado pela fase 2.
func _v4_payoff_matrix(my_moves, opp_moves, extra, seat_id, di, deadline_ms):
	var m = []
	for i in range(my_moves.size()):
		var row = []
		for j in range(opp_moves.size()):
			# Coluna 0 = moves[0] do cardapio dele, exatamente o que foi usado
			# pra computar my_moves inteiro (passo 3 acima). Simulacao
			# deterministica, mesma chamada, mesmo resultado -- reaproveitar em
			# vez de repetir e o mesmo truque do _evaluate_button_cached.
			if j == 0:
				row.append(my_moves[i].eval)
				continue
			# Estouro de orcamento: em vez de deixar a matriz pela metade (o que
			# distorce o equilibrio, porque celula faltando vira celula zerada),
			# repete o valor conhecido da coluna 0. Uma linha constante nao
			# inventa vantagem pra ninguem -- o equilibrio degrada pro que a
			# coluna 0 ja dizia, que e exatamente a decisao da v3.
			if _clock_ms() > deadline_ms:
				row.append(my_moves[i].eval)
				continue
			var opp = opp_moves[j]
			var opp_extra = _extra_from_choice(opp, di, target_player.opponent.feints)
			# §65b: candidato com juke simula com o mesmo juke nas outras colunas
			var my_ex = extra
			if my_moves[i].get("pe") != null:
				my_ex = _with_pe(extra, my_moves[i].pe)
			var r = eval_move_v3(my_moves[i].action, my_moves[i].data, my_ex, seat_id,
				opp.action, opp.data, opp_extra)
			row.append(r.eval)
		m.append(row)
	return m

# §80 Fase 4: EXT_W * (turno seguinte simulado) somado na linha inteira de cada candidato
# nosso, medido contra a jogada mais provavel dele (coluna 0). Todas as linhas ou nenhuma:
# linha sem extensao ficaria com 0 e o equilibrio penderia so por isso.
# 2v2: a matriz so conhece a IA e o alvo. Cada finalista roda mais uma vez com os 4 lutadores, e a
# diferenca de dano entre as duas sims (golpe do outro inimigo em mim, acerto meu nos dois, fogo
# amigo) entra na linha inteira dele.
# ponytail: quem esta livre pra agir e nao e eu nem o alvo fica parado na sim (a jogada dele deste
# turno ninguem sabe). Prever os dois custa 3 varreduras a mais por decisao.
export var DUO_W = 1.0
const DUO_COST_MS = 80
var _duo_four_ghost = null

func _duo_four_setup():
	if not is_instance_valid(_duo_four_ghost):
		var g = load("res://Game.tscn").instance()
		g.is_ghost = true
		g.duo_four = true
		g.visible = false
		ghost_viewport.add_child(g)
		g.start_game(true, main.match_data)
		g.prediction_enabled = true
		g.ghost_speed = 100
		g.ghost_freeze = false
		g.set_process(false)
		g.set_physics_process(false)
		_duo_four_ghost = g
	game.duo_copy_four(_duo_four_ghost, experimental_speedup)
	return _duo_four_ghost

# [dano dado aos inimigos, dano levado por mim, dano no aliado]
func _duo_four_sim(mv, my_ex, id, top, opp_extra):
	var g = _duo_four_setup()
	if not g.duo:
		return null
	for s in g.duo_f:
		g.duo_f[s].is_ghost = true
		g.duo_f[s].queued_action = null
	var me = g.duo_f[id]
	var op = me.opponent
	op.queued_action = top.action
	op.queued_data = top.data
	if opp_extra != null:
		op.queued_extra = opp_extra
	me.queued_action = mv.action
	me.queued_data = mv.data
	me.queued_extra = my_ex
	_sim_turn_taken(me, op)
	var mates = g.duo_mates(id)
	var foes = g.duo_side(op.id)
	var hp = [me.hp, _duo_hp(g, foes), _duo_hp(g, mates)]
	var me_free = false
	var op_free = false
	for t in range(FRAMES_TO_SIMULATE * 2):
		g.simulate_one_tick()
		me_free = me_free or me.state_interruptable or me.dummy_interruptable or me.state_hit_cancellable
		op_free = op_free or op.state_interruptable or op.dummy_interruptable or op.state_hit_cancellable
		if me.hp <= 0 or (t >= FRAMES_TO_SIMULATE - 1 and me_free) or (me_free and op_free):
			break
	return [hp[1] - _duo_hp(g, foes), hp[0] - me.hp, hp[2] - _duo_hp(g, mates)]

func _duo_hp(g, seats):
	var sum = 0
	for s in seats:
		sum += g.duo_f[s].hp
	return sum

func _duo_adjust(matrix, my_moves, top, opponent_extra, extra, id):
	if DUO_W <= 0 or not game.duo_others_alive(id):
		return
	var t0 = OS.get_ticks_msec()
	var end = _clock_ms() + EXT_BUDGET_MS
	var add = []
	for mv in my_moves:
		var my_ex = extra if mv.get("pe") == null else _with_pe(extra, mv.pe)
		var rec = _sim_record.get(_sim_key(id, mv.action, mv.data, top.action, top.data, my_ex.get("_pek")))
		if rec == null or _clock_ms() + DUO_COST_MS > end:
			_decision_info.duo = "sem base" if rec == null else "prazo"
			return # meia conta favoreceria quem ficou sem ela
		var r = _duo_four_sim(mv, my_ex, id, top, opponent_extra)
		if r == null:
			return
		add.append(DUO_W * (DAMAGE_WEIGHT_DEALT * (r[0] - rec.dmg_dealt) \
			- DAMAGE_WEIGHT_TAKEN * (r[1] - rec.dmg_taken) - DAMAGE_WEIGHT_TAKEN * r[2] * int(game.duo_friendly_fire())))
	for i in range(matrix.size()):
		for j in range(matrix[i].size()):
			matrix[i][j] += add[i]
	_decision_info.duo = {"add": add, "ms": OS.get_ticks_msec() - t0}

const EXT_COST_MS = 90  # custo de uma sim estendida (~97 ticks), pro prazo; §99, era 120 no 88
func _v4_extend(matrix, my_moves, top, opponent_extra, extra, id, deadline_ms):
	if _clock_ms() + my_moves.size() * EXT_COST_MS > deadline_ms:
		_decision_info.ext = "prazo"
		return
	var add = []
	for mv in my_moves:
		var my_ex = extra if mv.get("pe") == null else _with_pe(extra, mv.pe)
		var rec = _sim_record.get(_sim_key(id, mv.action, mv.data, top.action, top.data, my_ex.get("_pek")))
		if rec == null:
			_decision_info.ext = "sem base"
			return
		add.append(EXT_W * _ext_value(mv.action, mv.data, my_ex, id, top.action, top.data, opponent_extra,
			rec.dmg_dealt, rec.dmg_taken))
	for i in range(matrix.size()):
		for j in range(matrix[i].size()):
			matrix[i][j] += add[i]
	_decision_info.ext = add

# §80 Fase 4 (extensao seletiva, docs/PLANO_FORCA_2026-12-05.md). Repete a sim do candidato
# contra a jogada mais provavel dele e simula o turno seguinte: quando um lado fica livre com
# o outro ainda preso, enfileira pro livre o melhor golpe que alcanca e sai antes do preso
# soltar (_sim_punish_pick, a escolha do OPP_PUNISH, agora dos dois lados: punish dele ou
# continuacao minha). Uma acao a mais por lado; o vanilla consome a fila no tick seguinte e
# zera (BaseChar.tick_before), entao nada se repete. Para com os dois livres sem nada pendente
# e sem projetil vivo, ou em EXT_TICKS. Devolve em pontos de eval o saldo de dano que esse
# turno a mais soma em cima da sim normal (base_dealt/base_taken = dano cru dela).
func _ext_value(action, data, extra, id, opp_action, opp_data, opp_extra, base_dealt, base_taken):
	setup_ghost_game()
	var me = ghost_game.get_player(id)
	var op = ghost_game.get_player(me.opponent.id)
	op.is_ghost = true
	op.queued_action = opp_action
	op.queued_data = opp_data
	if opp_extra != null:
		op.queued_extra = opp_extra
	me.is_ghost = true
	me.queued_action = action
	me.queued_data = data
	me.queued_extra = extra
	if multihustle:
		me.opponent = op
		op.opponent = me
	_sim_turn_taken(me, op)
	var hp_me = me.hp
	var hp_op = op.hp
	var f = [me, op]
	var real = [game.get_player(me.id), game.get_player(op.id)]
	# 0 = no turno do candidato; 1 = golpe enfileirado; 2 = golpe em andamento; 3 = terminou
	var step = [0, 0]
	var inj_t = [0, 0]
	var t = 0
	while t < EXT_TICKS:
		t += 1
		ghost_game.simulate_one_tick()
		if me.hp <= 0 or op.hp <= 0:
			break
		for k in range(2):
			var a = f[k]
			var free = a.state_interruptable or a.dummy_interruptable or a.state_hit_cancellable
			if step[k] == 0 and free:
				step[k] = 3
				var b = f[1 - k]
				var bs = b.current_state()
				var b_free = b.state_interruptable or b.dummy_interruptable or b.state_hit_cancellable
				var b_stuck = bs != null and not b_free and not bs.interruptible_on_opponent_turn and not b.feinting and not ghost_game.negative_on_hit(b) \
					and not (EXT_ESCAPE and _busy_escape(b))
				if b_stuck:
					var window = 0 if bs.get("endless") else max(0, bs.anim_length - bs.current_tick)
					if bs.get("is_hurt_state") and bs.get("hitstun") != null:
						window = max(0, bs.hitstun - bs.current_tick)  # §99: atordoado solta pelo hitstun, nao pelo fim da animacao
					var pick = _sim_punish_pick(a, real[k], abs(b.get_pos().x - a.get_pos().x), window)
					if pick != null:
						a.queued_action = pick[0]
						a.queued_data = pick[1]
						step[k] = 1
						inj_t[k] = t
			elif step[k] == 1:
				if not free:
					step[k] = 2
				elif t - inj_t[k] > 2:
					step[k] = 3  # golpe nao entrou
			elif step[k] == 2 and free:
				step[k] = 3
		if step[0] == 3 and step[1] == 3 and not _has_live_projectile(me, {}) and not _has_live_projectile(op, {}):
			break
	var dealt = hp_op - op.hp
	var taken = hp_me - me.hp
	return (float(dealt - base_dealt) / float(op.MAX_HEALTH) * 100.0 * DAMAGE_WEIGHT_DEALT
		- float(taken - base_taken) / float(me.MAX_HEALTH) * 100.0 * DAMAGE_WEIGHT_TAKEN)

# Estrategia do jogador a partir do arrependimento acumulado: parte positiva
# normalizada, uniforme enquanto ninguem se arrependeu de nada (inicio).
#
# ponytail (2026-08-06, achado pelo teste numerico): o corte tem que ser um
# EPSILON, nao `> 0`. Numa matriz de candidatos empatados, o arrependimento
# verdadeiro e zero, mas a soma em ponto flutuante deixa residuo de ~1e-14 --
# e `> 0` normalizava esse residuo numa mistura torta cheia de conviccao, ou
# seja a escolha passava a ser decidida por ruido de arredondamento. Com o
# epsilon, empate volta a ser empate (uniforme). A matriz e centrada em
# _v4_solve_mixed antes de chegar aqui, entao 1e-9 fica muito abaixo de
# qualquer diferenca real de eval e muito acima do residuo.
const V4_REGRET_EPS = 1e-9
# perder a vida inteira vale ~ -100 * DAMAGE_WEIGHT_TAKEN (-430); morrer tem que ser pior que isso
const V4_LETHAL = -1000.0

func _v4_strategy(regret):
	var total = 0.0
	for r in regret:
		if r > V4_REGRET_EPS:
			total += r
	var s = []
	for r in regret:
		if total > V4_REGRET_EPS:
			s.append((r if r > V4_REGRET_EPS else 0.0) / total)
		else:
			s.append(1.0 / regret.size())
	return s

# Regret matching em self-play sobre a matriz pronta. Soma zero: o payoff dele e
# -M. A media das estrategias converge pro equilibrio de Nash do jogo de matriz
# (Hart & Mas-Colell) -- nao a ultima iteracao, dai o acumulador `sum_row`.
#
# Invariante util aqui: somar uma constante a matriz INTEIRA nao muda o
# equilibrio -- o resultado depende so das diferencas entre candidatos, nao da
# escala absoluta do eval, que nao tem significado proprio. Por COLUNA nao e
# invariante, e nao deve ser: se uma opcao dele piora de forma uniforme, ele
# para de joga-la, e a nossa resposta a ela deixa de valer a pena.
func _v4_solve_mixed(m):
	var n = m.size()
	if n == 0:
		return []
	if n == 1:
		return [1.0]
	var k = m[0].size()

	# Centra a matriz na propria media antes de resolver. Somar constante a
	# matriz inteira nao muda equilibrio nenhum na teoria, mas muda no ponto
	# flutuante: o eval_move_v3 sai em escala arbitraria (centenas), e a soma
	# ponderada de numeros grandes que deveriam se cancelar deixa residuo. Com a
	# matriz centrada, o que sobra e a DIFERENCA entre candidatos -- que e a
	# unica coisa que o equilibrio de fato usa.
	# §95: piso V4_LETHAL antes de centrar. Uma celula de -999999 (morri na sim, Burst
	# vetado) dava arrependimento ~1e6 na 1a iteracao e as 200 seguintes nao separavam
	# mais as outras linhas: linha de +267 empatava com linha de 0.
	var mean = 0.0
	for i in range(n):
		for j in range(k):
			mean += max(m[i][j], V4_LETHAL)
	mean /= float(n * k)
	var mc = []
	for i in range(n):
		var row = []
		for j in range(k):
			row.append(max(m[i][j], V4_LETHAL) - mean)
		mc.append(row)
	m = mc

	var regret_row = []
	var sum_row = []
	for i in range(n):
		regret_row.append(0.0)
		sum_row.append(0.0)
	var regret_col = []
	for j in range(k):
		regret_col.append(0.0)

	for _t in range(V4_REGRET_ITERS):
		var p = _v4_strategy(regret_row)
		var q = _v4_strategy(regret_col)
		for i in range(n):
			sum_row[i] += p[i]
		var u_row = []
		var ev_row = 0.0
		for i in range(n):
			var u = 0.0
			for j in range(k):
				u += m[i][j] * q[j]
			u_row.append(u)
			ev_row += p[i] * u
		for i in range(n):
			regret_row[i] += u_row[i] - ev_row
		var ev_col = 0.0
		var u_col = []
		for j in range(k):
			var u = 0.0
			for i in range(n):
				u += -m[i][j] * p[i]
			u_col.append(u)
			ev_col += q[j] * u
		for j in range(k):
			regret_col[j] += u_col[j] - ev_col

	var total = 0.0
	for s in sum_row:
		total += s
	var probs = []
	for s in sum_row:
		probs.append(s / total if total > 0 else 1.0 / n)
	return probs

# Sorteio pela mista, com o RNG DETERMINISTICO do jogo (target_player.randi_range,
# o mesmo que a v3 usa no sorteio de leeway) -- sortear com randf() quebraria
# replay e dessincronizaria o ghost.
# §69: (1-a)*equilibrio + a*melhor resposta a frequencia real das colunas.
# Sem amostra suficiente (inicio de partida, cardapio que ele nunca usou) fica
# o equilibrio puro.
func _v4_exploit(probs, matrix, opp_moves, opp_id):
	if game == null or not game.has_method("get_action_history"):
		return probs
	var hist = game.get_action_history(opp_id)
	var k = opp_moves.size()
	var cnt = []
	var matched = 0
	for j in range(k):
		var c = hist.count(opp_moves[j].action)
		cnt.append(c)
		matched += c
	_decision_info.exploit_n = matched
	if matched < V4_EXPLOIT_MIN_SAMPLES:
		return probs
	var best = 0
	var best_u = -INF
	for i in range(matrix.size()):
		var u = 0.0
		for j in range(k):
			u += matrix[i][j] * (cnt[j] + 0.5) / (matched + 0.5 * k)
		if u > best_u:
			best_u = u
			best = i
	var out = []
	for i in range(probs.size()):
		out.append((1.0 - V4_EXPLOIT) * probs[i] + (V4_EXPLOIT if i == best else 0.0))
	return out

func _v4_sample(probs):
	if probs.empty():
		return 0
	var roll = _ai_randi_range(0, 9999) / 10000.0
	var acc = 0.0
	for i in range(probs.size()):
		acc += probs[i]
		if roll < acc:
			return i
	return probs.size() - 1

# Mesmo sorteio do lutador (deterministico), num gerador da IA que comeca igual ao dele. Sortear no do
# lutador mudava a luta ao vivo: o replay nao pensa, nao sorteia, e saia diferente (Undyne/Chara, 30/12).
var _draw_rng = null
var _draw_owner = null

func _ai_randi_range(a, b):
	var f = target_player
	var live = f.logic_rng
	if _draw_owner != f:
		_draw_owner = f
		_draw_rng = BetterRng.new()
		_draw_rng.seed = live.seed
		_draw_rng.state = live.state
	f.logic_rng = _draw_rng
	var r = f.randi_range(a, b)
	f.logic_rng = live
	return r

# Ver ERR_PCT. null = sem erro nesta decisao. Com chance 0 nao consome o RNG da luta.
func _pick_mistake():
	var pct = ERR_PCT
	if pct < 0:
		pct = 0 if Global.has_meta("ai_batch") else ERR_BY_DIFFICULTY[int(clamp(difficulty, 0, 3))]
	if pct <= 0 or _ai_randi_range(0, 99) >= pct:
		return null
	var pool = []
	for a in _my_sweep:
		if a.eval > -999999:
			pool.append(a)
	if pool.size() < 2:
		return null
	var pick = pool[_ai_randi_range(1, int(max(1, pool.size() / 2)))]
	return {"action": pick.button.action_name, "eval": pick.eval, "data": pick.data, "feint": pick.feint, "pe": pick.get("pe")}

# Decisao completa da v4. Devolve o choice no MESMO formato que
# get_best_move_v3 (action/data/feint/[juke_dir]/[DI]), mais o DI e o extra
# possivelmente alterados pelo escape DI -- make_move continua igual dali pra
# frente. Espelha make_move linha por linha (mesma condicao pra prever o
# oponente, mesmo gate de escape DI, mesmos argumentos de leeway/difficulty
# pros dois _v3_candidate_moves) -- a UNICA diferenca de comportamento contra
# a v3 e a ultima escolha: matriz + equilibrio no lugar do sorteio aleatorio.
func _v4_decide(extra, di):
	var start_ms = _clock_ms()
	var deadline_ms = start_ms + MAX_DECISION_MS
	var opp_id = target_player.opponent.id

	# 1. cardapio dele -- mesma condicao e mesma leeway (0.2) que make_move usa
	#    hoje pra prever a jogada dele, MAS com allow_leeway sempre ligado.
	#
	# ponytail (2026-08-06, achado pela ausencia total de "[v4] mista" no log):
	# make_move usa `difficulty>=2` pro allow_leeway dessa mesma chamada -- faz
	# sentido pra v3, onde essa lista sempre colapsa num sorteio de UMA escolha
	# mesmo (allow_leeway ali so decide a variedade do palpite unico). Copiado
	# aqui, era fatal: com allow_leeway=false (todo difficulty<2, inclusive o
	# Medium usado no teste), _v3_candidate_moves NUNCA deixa empate sobreviver
	# -- `moves` sempre sai com 1 elemento. opp_moves.size()==1 ficava sempre
	# verdadeiro, o atalho "nada pra misturar" disparava 327 de 327 vezes, e a
	# matriz nunca rodou uma decisao sequer. O cardapio do oponente PRECISA ser
	# plural pra ter conflito pra resolver -- isso nao pode depender de
	# dificuldade.
	#
	# ponytail (2026-10-30, build 48 medido pelo observador): dois furos aqui,
	# herdados do make_move. (a) gate invertido -- `opponent.combo_count > 0` e
	# ele COMBANDO a gente (mesma leitura do §27 #2), e o cardapio dele era
	# pulado justo nessa hora (follow-ups 3ComboDown/HAirSlash previstos como
	# Continue). Preso de verdade = ELE dentro do NOSSO combo sem burst. (b)
	# limit_by_difficulty=true modelava o oponente so com golpes tipo 1 em
	# Medium, e o tipo 1 e cortado em dist > 200: longe, 52/52 cardapios saiam
	# [Continue]; perto, Dash/Fall/Burst/TechRoll nunca entravam. Cardapio dele
	# e o que ELE pode fazer, nao o nosso nivel de dificuldade -- sem limite.
	# make_move (v1/v3) continua com os dois furos (escopo: so v4).
	var opp_moves = [{"action":"Continue", "data":null, "feint":false, "eval":0.0}]
	var opp_stuck = target_player.combo_count > 0 and target_player.opponent.bursts_available <= 0
	_decision_info.opp_stuck = opp_stuck
	if not opp_stuck:
		var m = _v4_menu(extra, opp_id, 0.2, true, false, false, "Continue", null, null,
			start_ms + int(MAX_DECISION_MS * V4_OPP_MENU_SHARE))
		if not m.empty():
			opp_moves = m

	# 2. DI de fuga -- mesma regra da v3 (gate corrigido no build 42), testado
	#    contra moves[0] do cardapio dele.
	var top = opp_moves[0]
	var opponent_extra = _extra_from_choice(top, di, target_player.opponent.feints)
	_decision_info.opp_pred = top.action
	_decision_info.opp_pred_data = top.data
	_decision_info.opp_moves = []
	for m in opp_moves:
		_decision_info.opp_moves.append(m.action)
	_mark("opp")
	if target_player.opponent.combo_count > 0:
		var escape = _best_escape_di(extra, id, top.action, top.data, opponent_extra)
		if escape != null and escape.has("DI"):
			di = escape.DI
			extra = extra.duplicate()
			extra.DI = di
			opponent_extra = _extra_from_choice(top, di, target_player.opponent.feints)
			_decision_info.escape_di = true
	_mark("esc")

	# 3. nosso cardapio contra moves[0] -- isto TAMBEM e a coluna 0 da matriz
	#    (mesma simulacao, mesmo resultado). Mesmos argumentos que make_move usa
	#    hoje pra escolher nossa jogada.
	var self_leeway = 0.5 if difficulty == 0 else 0.15 if difficulty == 1 else 0.01
	var my_moves = _v4_menu(extra, id, self_leeway, true, false, true, top.action, top.data, opponent_extra,
		start_ms + int(MAX_DECISION_MS * V4_MY_MENU_SHARE))
	_mark("me")
	if my_moves.empty():
		# Mesmo fallback da v3: sem candidato real, o que resta e escolher o DI
		# de fuga em vez de aceitar "Continue" com o DI generico sem testar.
		# ponytail: _best_escape_di pode devolver null se nem candidato de DI
		# sobrar, e no build de release do YOMI chamar metodo em NIL mata o
		# processo na hora (ESTADO_ATUAL §2) -- entao aqui a rede vem antes.
		var escape_choice = _best_escape_di(extra, id, top.action, top.data, opponent_extra)
		if escape_choice == null:
			escape_choice = {"action": "Continue", "data": null, "feint": false}
		_decision_info.v4_path = "escape"
		return {"choice": escape_choice, "di": di, "extra": extra}

	var slip = _pick_mistake()
	if slip != null:
		_decision_info.v4_path = "erro"
		_decision_info.err = my_moves[0].action
		return {"choice": slip, "di": di, "extra": extra}

	if my_moves.size() == 1 or opp_moves.size() == 1:
		# Nada pra misturar dos dois lados -- resultado identico ao argmax que a
		# v3 daria (com ou sem tie, um so candidato ganha sozinho). Poupa a
		# matriz e o solver por inteiro quando nao ha conflito nenhum pra
		# resolver.
		_decision_info.v4_path = "pure"
		var best = 0
		if (EXT_W > 0 or game.duo) and my_moves.size() > 1:
			var col = []
			for mv in my_moves:
				col.append([mv.eval])
			if EXT_W > 0:
				_v4_extend(col, my_moves, top, opponent_extra, extra, id, deadline_ms + EXT_BUDGET_MS)
			_duo_adjust(col, my_moves, top, opponent_extra, extra, id)
			for i in range(col.size()):
				if col[i][0] > col[best][0]:
					best = i
		return {"choice": my_moves[best], "di": di, "extra": extra}

	# 4-5. matriz e equilibrio
	var matrix = _v4_payoff_matrix(my_moves, opp_moves, extra, id, di, deadline_ms)
	if EXT_W > 0:
		_v4_extend(matrix, my_moves, top, opponent_extra, extra, id, deadline_ms + EXT_BUDGET_MS)
	_duo_adjust(matrix, my_moves, top, opponent_extra, extra, id)
	var probs = _v4_solve_mixed(matrix)
	if V4_EXPLOIT > 0:
		probs = _v4_exploit(probs, matrix, opp_moves, opp_id)
	var chosen = my_moves[_v4_sample(probs)]
	_decision_info.v4_path = "mixed"
	# matriz pro observador: M[i][j] = nossa nota com nossa jogada i contra a
	# dele j (linhas = my_moves, colunas = opp_moves). Arredondada -- so pra
	# leitura, a decisao ja foi tomada acima.
	_decision_info.my_moves = []
	for mv in my_moves:
		_decision_info.my_moves.append(mv.action)
	_decision_info.matrix = []
	for row in matrix:
		var r = []
		for v in row:
			r.append(stepify(v, 0.1))
		_decision_info.matrix.append(r)
	# lista, nao dict: a mesma acao pode vir 2x com data diferente
	_decision_info.mix = []
	for i in range(my_moves.size()):
		_decision_info.mix.append([my_moves[i].action, probs[i]])

	if debug_state:
		var readable = []
		for i in range(my_moves.size()):
			readable.append(str(my_moves[i].action) + " " + ("%.2f" % probs[i]))
		var opp_readable = []
		for m in opp_moves:
			opp_readable.append(m.action)
		print("AI ", id, " [v4] mista: ", readable, " contra ", opp_readable)

	debug_print("Picking " + str(chosen.action) + " with eval of " + str(chosen.eval) + " and data " + str(chosen.data))
	return {"choice": chosen, "di": di, "extra": extra}

# Fase 1 de get_best_move_v3: UMA simulacao por botao (a primeira
# variante, ou get_block_data pro placeholder "Parry" -- mesmo tratamento que
# evaluate_button ja da nela), em vez de todas.
# Piso da escolha de variante. Tem que ser MENOR que a nota de "morri na sim"
# (-999999): com o piso igual a ela, botao em que toda variante morre nunca guardava
# `data`, saia como (golpe, null) e ia assim pra matriz ou pro jogo. Golpe que usa
# data chama metodo em NIL e mata o processo (Summon._frame_4: data.duplicate();
# Geyser._frame_7). Era o crash das 3 partidas de queue_crash3 (rastro, 2026-12-08).
const NO_SCORE = -1000000000000.0

# Golpe que tem painel de dados nao pode rodar com data nulo.
func _lacks_data(button, data):
	return data == null and button.state != null and button.state.data_ui_scene != null

# Variantes do golpe, com a que mais aponta pro oponente na frente (AIM_FIRST). A fase 1 e o
# _evaluate_button_cached tem que usar a MESMA ordem: o cache reaproveita a variante 0.
func _variants_for(button, extra, id):
	var fighter = game.get_player(id)
	var temp_data = get_option_data(button.action_name, extra,
		button.state.data_ui_scene if button.state != null else null, fighter)
	if AIM_FIRST <= 0 or temp_data.size() < 2:
		return temp_data
	var from = fighter.get_pos()
	var to = game.get_player(fighter.opponent.id).get_pos()
	var aim = Vector2(float(to.x) - float(from.x), float(to.y) - float(from.y)).normalized()
	var best_i = 0
	var best_dot = -2.0
	for i in range(temp_data.size()):
		var dir = _extract_dir_vec(temp_data[i])
		if dir == null:
			continue
		var dot = Vector2(float(dir.x), float(dir.y)).normalized().dot(aim)
		if dot > best_dot + 0.001:
			best_dot = dot
			best_i = i
	if best_i == 0:
		return temp_data
	var ordered = temp_data.duplicate()
	ordered.remove(best_i)
	ordered.push_front(temp_data[best_i])
	return ordered

func _approx_eval_button(button, extra, id, opponent_action, opponent_data, opponent_extra=null):
	var temp_data = _variants_for(button, extra, id)
	if temp_data.empty():
		return {"eval":-999999, "feint":false, "data":null}
	var example_data = temp_data[0]
	if example_data is String and example_data == "Parry":
		example_data = get_block_data_optimized(game.get_player(id), game.get_player(id).opponent, opponent_action, opponent_data, id, opponent_extra)
		if example_data["Melee Parry Timing"].count == 0:
			example_data["Melee Parry Timing"].count = 1
	var result = eval_move_v3(button.action_name, example_data, extra, id, opponent_action, opponent_data, opponent_extra)
	# ponytail (2026-08-06): devolve tambem QUAL data foi simulada. A v3 le so
	# .eval/.feint e nao muda de comportamento; a v4 precisa do par exato pra
	# reaproveitar esta simulacao como coluna 0 da matriz.
	result["data"] = example_data
	return result

# ============================================================================
# Fase 2 do balde MOVIMENTO: poda de variante (Jump = 8 direcoes vira ~3)
# ============================================================================
# Cada variante direcional tem uma sub-chave {"x":-1|0|1,"y":-1|0|1}
# (ui/8Way/8Way.gd:get_vec_int -- a mesma forma em qualquer botao com controle
# 8Way). Em vez de simular as 8, simula so os 3 candidatos com significado:
# aproximar (fecha mais o gap), distanciar (abre mais) e neutro (sem
# componente horizontal, tipo pulo reto -- nao e nem aproximar nem
# distanciar). Se o botao nao tiver essa forma (defensivo por seguranca, nao
# deveria acontecer pra um botao classificado MOVIMENTO), cai pro
# evaluate_button() cru -- nunca fica pior que o comportamento de hoje.
#
# ponytail: a ideia de um 4o representante "distanciar-pra-setup" (mirar no
# alcance do melhor ataque da fase 1) ficou de fora -- exigiria saber quanto
# cada direcao desloca por tick, e isso e um numero que so da pra medir
# jogando, nao pra inventar. Adicionar quando houver essa medicao.
func _extract_dir_vec(data):
	if typeof(data) != TYPE_DICTIONARY:
		return null
	if data.has("x") and data.has("y"):
		return data
	for value in data.values():
		if typeof(value) == TYPE_DICTIONARY and value.has("x") and value.has("y"):
			return value
	return null

func _evaluate_movement_button(button, extra, id, opponent_action, opponent_data, opponent_extra=null, phase1=null, deadline_ms=-1):
	var temp_data = get_option_data(button.action_name, extra,
		button.state.data_ui_scene if button.state != null else null, game.get_player(id))
	if temp_data.empty():
		return {"action":button.action_name, "eval":-999999, "data":null, "feint":false}

	var evaluee = game.get_player(id)
	var opponent = game.get_player(evaluee.opponent.id)
	var toward = -1 if opponent.get_pos().x < evaluee.get_pos().x else 1

	var approach_i = -1
	var retreat_i = -1
	var neutral_i = -1
	var best_approach = -999
	var best_retreat = -999
	for i in range(temp_data.size()):
		var dir = _extract_dir_vec(temp_data[i])
		if dir == null:
			continue
		var toward_amount = dir.x * toward
		if toward_amount > best_approach:
			best_approach = toward_amount
			approach_i = i
		if -toward_amount > best_retreat:
			best_retreat = -toward_amount
			retreat_i = i
		if dir.x == 0 and dir.y != 0 and neutral_i == -1:
			neutral_i = i

	var candidates = {}
	for i in [approach_i, retreat_i, neutral_i]:
		if i != -1:
			candidates[i] = true
	if candidates.empty():
		# nao identificamos direcao nenhuma -- volta pro comportamento cru,
		# sem perder nenhuma variante
		if MOVE_EVAL_V3 > 0 and phase1 != null:
			return _evaluate_button_cached(button, extra, id, opponent_action, opponent_data, phase1.eval, phase1.feint, opponent_extra, deadline_ms)
		return evaluate_button(button, extra, id, opponent_action, opponent_data)

	var best_score = NO_SCORE
	var best_data = null
	var feint = false
	for i in candidates.keys():
		var example_data = temp_data[i]
		var prediction = eval_move_v3(button.action_name, example_data, extra, id, opponent_action, opponent_data, opponent_extra)
		if prediction.eval > best_score:
			best_score = prediction.eval
			best_data = example_data
			feint = prediction.feint
	return {"action":button.action_name, "eval":best_score, "data":best_data, "feint":feint}

# ============================================================================
# Juke: reposiciona durante QUALQUER acao nao-defensiva (menos DashBackward),
# de graca (nao gasta turno proprio) -- e como isso um ataque que normalmente
# nao alcancaria passa a alcancar. So existe em quem tem juke_pips (hoje so
# Mutant -- Beast.gd; Fighter/BaseChar nao tem esse campo, dai o .get() em vez
# de acesso direto, mesmo idioma ja usado em outros lugares pra propriedade
# que pode nao existir, ex. state.get("disable_aerial_movement")).
# ============================================================================
# Custo minimo de um juke lateral e 2 pips (Beast.gd:JUKE_PIPS_PER_USE) --
# gate conservador aqui; a simulacao real (eval_move, roda o Mutant/Beast.gd
# de verdade dentro do ghost) decide o resto, inclusive se compensa gastar.
# §66c leitor GENERICO do painel extra (pedido do usuario: nada por personagem).
# O painel vanilla do personagem (ActionButtons.fighter_extra, vanilla ou mod)
# ja sabe as regras: update_selected_move(golpe) desabilita/esconde o que nao
# vale pra aquele golpe, get_extra() traduz botoes em dict. Aqui so apertamos:
# cada botao liga/desliga visivel e habilitado sozinho, cada direcao de cada
# 8Way (set_dir/get_buttons) sozinha e junto de cada liga/desliga. Variante =
# chaves do get_extra() que mudaram. Cache por decisao (id|golpe).
# ponytail: so BaseButton toggle + 8Way; XYPlot (analogico) fica de fora --
# adicionar quando o alarme (extra_report) mostrar chave de XYPlot sem uso.
var _pv_cache = {}
var _pv_rng = RandomNumberGenerator.new()

func _with_pe(extra, pe):
	if pe == null:
		return extra
	var e = extra.duplicate()
	e.merge(pe, true)
	e["_pek"] = str(pe)
	return e

func _pv_collect(node, toggles, ways):
	for c in node.get_children():
		if c.has_method("get_buttons") and c.has_method("_on_button_pressed_no_signal"):
			ways.append(c)
		elif c is BaseButton:
			if c.toggle_mode:
				toggles.append(c)
		else:
			_pv_collect(c, toggles, ways)

# 8Way sem sinal: set_dir emite "pressed" -> ActionButtons.extra_updated ->
# current_button.state com current_button nulo = crash no release (§2).
func _pv_set_dir(w, bname):
	var cur = w.get("pressed_button")
	if cur != null:
		cur.set_pressed_no_signal(false)
	if bname == null:
		w.set("pressed_button", null)
		return
	for b in w.get_buttons():
		if b.name == bname:
			b.set_pressed_no_signal(true)
			w._on_button_pressed_no_signal(b)
			return

# Trava: variante com null ou tipo diferente do padrao do painel derrubou o jogo
# (78: FixedMath.vec_mul com Nil / "invalid digit" no Robot). So passa valor do
# mesmo tipo do que o painel ja manda sem nada apertado.
func _pv_same_shape(a, b):
	if b == null:
		return false
	if a == null:
		return typeof(b) == TYPE_BOOL or _pv_numeric(b)
	if typeof(a) != typeof(b):
		return false
	if b is Dictionary:
		for k in b:
			if not a.has(k) or not _pv_same_shape(a[k], b[k]):
				return false
	return true

func _pv_numeric(v):
	if v is Dictionary:
		if v.empty():
			return false
		for k in v:
			if not _pv_numeric(v[k]):
				return false
		return true
	return typeof(v) in [TYPE_INT, TYPE_REAL] or (typeof(v) == TYPE_STRING and v.is_valid_float())

func _pv_shown(n, stop):
	while n != null and n != stop:
		if n is CanvasItem and not n.visible:
			return false
		n = n.get_parent()
	return true

func _panel_variants(fid, action_name):
	var key = str(fid) + "|" + str(action_name)
	if _pv_cache.has(key):
		return _pv_cache[key]
	var out = []
	_pv_cache[key] = out
	if PANEL_VARIANTS_MAX <= 0:
		return out
	var ab = _buttons_for(fid)
	var panel = ab.get("fighter_extra") if ab != null and is_instance_valid(ab) else null
	var f = game.get_player(fid)
	if panel == null or not is_instance_valid(panel) or f == null:
		return out
	var st = f.state_machine.states_map.get(action_name) if f.state_machine.states_map.has(action_name) else null
	# get_extra le is_visible_in_tree: com o painel escondido (no_turn_ui, turno do
	# outro) tudo sairia null. Mostra a cadeia so durante a leitura (mesmo frame).
	var hidden = []
	var n = panel
	while n != null and n is CanvasItem:
		if not n.visible:
			hidden.append(n)
			n.visible = true
		n = n.get_parent()
	var prev_move = panel.get("selected_move")
	panel.update_selected_move(st)
	var toggles = []
	var ways = []
	_pv_collect(panel, toggles, ways)
	var tog = []
	for t in toggles:
		if not t.disabled and _pv_shown(t, panel):
			tog.append(t)
	var dirs = []
	for w in ways:
		if _pv_shown(w, panel):
			for b in w.get_buttons():
				if not b.disabled:
					dirs.append([w, b.name])
	var old_t = []
	for t in toggles:
		old_t.append(t.pressed)
	var old_w = []
	for w in ways:
		old_w.append(w.get("pressed_button").name if w.get("pressed_button") != null else null)
	var base = panel.get_extra()
	var ops = []
	for t in tog:
		ops.append([t, null])
	for d in dirs:
		ops.append([null, d])
		for t in tog:
			ops.append([t, d])
	var seen = {}
	for op in ops:
		if op[0] != null:
			op[0].set_pressed_no_signal(not op[0].pressed)
		if op[1] != null:
			_pv_set_dir(op[1][0], op[1][1])
		var ex = panel.get_extra()
		for i in range(toggles.size()):
			toggles[i].set_pressed_no_signal(old_t[i])
		for i in range(ways.size()):
			_pv_set_dir(ways[i], old_w[i])
		var diff = {}
		var ok = true
		for k in ex:
			if not base.has(k) or str(base[k]) != str(ex[k]):
				diff[k] = ex[k]
				ok = ok and _pv_same_shape(base.get(k), ex[k])
		if ok and not diff.empty() and not seen.has(str(diff)):
			seen[str(diff)] = true
			out.append(diff)
	panel.update_selected_move(prev_move)
	for h in hidden:
		h.visible = false
	# sorteio da ordem: com prazo curto, cada decisao testa um pedaco diferente
	for i in range(out.size() - 1, 0, -1):
		var j = _pv_rng.randi() % (i + 1)
		var tmp = out[i]; out[i] = out[j]; out[j] = tmp
	return out

# Re-simula o MESMO data vencedor da fase 2 com cada variante do painel (ate
# PANEL_VARIANTS_MAX); devolve a melhor se melhorar (null senao).
func _try_panel_variants(action_name, evaluation, extra, id, opponent_action, opponent_data, opponent_extra=null, _decision_deadline_ms=0):
	var best = null
	var best_eval = evaluation.eval
	var pv = _panel_variants(id, action_name)
	for k in range(min(pv.size(), PANEL_VARIANTS_MAX)):
		if _decision_deadline_ms > 0 and _clock_ms() > _decision_deadline_ms:
			break
		var prediction = eval_move_v3(action_name, evaluation.data, _with_pe(extra, pv[k]), id, opponent_action, opponent_data, opponent_extra)
		var e = prediction.eval - PANEL_VARIANT_COST
		if e > best_eval:
			best_eval = e
			best = {"action":action_name, "eval":e, "data":evaluation.data, "feint":prediction.feint, "pe":pv[k]}
	return best

# ============================================================================
# Fase 2 dos baldes ATACAR/DEFENDER: reaproveita o eval da fase 1
# ============================================================================
# evaluate_button() testaria a variante 0 de novo do zero; a fase 1
# (_approx_eval_button) ja simulou exatamente essa variante com o mesmo
# estado/acao/dado/opponent_action/opponent_data -- resultado deterministico,
# entao reaproveitar em vez de resimular nao muda NENHUM resultado, so poupa
# uma chamada. Excecao: se a variante 0 for o placeholder "Parry", o dado real
# so existe depois de get_block_data (que depende do opponent_action da
# fase 2, jah igual ao da fase 1 aqui -- mas por clareza deixamos esse caso
# cair no caminho normal, sem cache).
func _evaluate_button_cached(button, extra, id, opponent_action, opponent_data, phase1_eval, phase1_feint, opponent_extra=null, deadline_ms=-1):
	var temp_data = _variants_for(button, extra, id)
	var best_score = NO_SCORE
	var best_data = null
	var feint = false
	var can_reuse_first = not temp_data.empty() and not (temp_data[0] is String and temp_data[0] == "Parry")

	for i in range(temp_data.size()):
		# §51: prazo checado tambem entre variantes -- antes so entre botoes, e um
		# botao com muitas variantes (QuickSlashAir, Geyser) passava ~1 s do teto
		# (build 59b: v4 max 2,2 s). Fica com a melhor ja testada (>= 1 sempre).
		if i > 0 and deadline_ms >= 0 and best_data != null and _clock_ms() > deadline_ms:
			break
		var example_data = temp_data[i]
		var prediction
		if i == 0 and can_reuse_first:
			prediction = {"eval":phase1_eval, "feint":phase1_feint}
		else:
			if example_data is String and example_data == "Parry":
				example_data = get_block_data_optimized(game.get_player(id), game.get_player(id).opponent, opponent_action, opponent_data, id, opponent_extra)
				if example_data["Melee Parry Timing"].count == 0:
					example_data["Melee Parry Timing"].count = 1
			prediction = eval_move_v3(button.action_name, example_data, extra, id, opponent_action, opponent_data, opponent_extra)
		if prediction.eval > best_score:
			best_score = prediction.eval
			best_data = example_data
			feint = prediction.feint
	return {"action":button.action_name, "eval":best_score, "data":best_data, "feint":feint}

# IA simulada crua -- baseline, intocada. Toda comparacao de qualidade/tempo
# contra get_best_move_v3 parte desta funcao exatamente como estava.
func get_best_move(extra:Dictionary, id:int, leeway_percentage:float, allow_leeway:bool, limit_by_difficulty:bool, randomise_burst:bool, opponent_action="Continue", opponent_data=null) -> Dictionary:

	var moves = []
	var best_score = -999999

	if multihustle:
		Network.multihustle_action_button_manager.set_active_buttons(id, 2-id%2==2)
	var action_buttons = _buttons_for(id)  # mesma busca com cache (null nao entra)
	
	var evaluee = game.get_player(id)
	var opponent = game.get_player(evaluee.opponent.id) 
	
	var dist = sqrt(pow(opponent.get_pos().x - evaluee.get_pos().x, 2) + pow(opponent.get_pos().y - evaluee.get_pos().y, 2))
	
	for button in action_buttons.buttons:
		# Check if the button is a move we're bothering to check.
		if (button.is_visible() and ((button.state == null or (button.state.type != 0 and button.state.type <= difficulty)) or !limit_by_difficulty)) and !(button.action_name in states_to_ignore or "StrikeAPose" in button.action_name or "StrikeA_Pose" in button.action_name) and !(dist > 200 and button.state and button.state.type == 1):

			var evaluation = evaluate_button(button, extra, id, opponent_action, opponent_data)
			if best_score < evaluation.eval:
				if !allow_leeway or abs(best_score - evaluation.eval) >= best_score*leeway_percentage:
					moves = [evaluation]
				best_score = evaluation.eval
				
			elif allow_leeway and abs(best_score - evaluation.eval) <= best_score*leeway_percentage:
				moves.append(evaluation)

	# Choose a move that's one of the "best" options to pick
	debug_print("Options were: " + str(make_options_readable(moves)))
	
	# Burst randomisation and failsafe if no moves are returned
	if moves.empty() or randomise_burst and moves[0].action == "Burst": 
		moves.append({"action":"Continue", "eval":0, "data":null, "feint":false})
	
	var chosen_move = moves[_ai_randi_range(0, moves.size()-1)].duplicate() if !moves.empty() else {"action":"Continue", "eval":-999999, "data":null, "feint":false}
	debug_print("Picking " + chosen_move.action + " with eval of " + str(chosen_move.eval) + " and data " + str(chosen_move.data))
	debug_print("Assuming opponent chooses " + opponent_action + " with data " + str(opponent_data))
	# ponytail: ghost_game is kept alive for the whole match now (state is
	# resynced per eval in setup_ghost_game); freeing it here mid-frame was a
	# native-crash vector and wasted a full reinstantiation per decision.
	return chosen_move

func evaluate_button(button, extra, id, opponent_action, opponent_data):
	var temp_data = get_option_data(button.action_name, extra, button.state.data_ui_scene if button.state != null else null, game.get_player(id))
	var best_score = NO_SCORE
	var best_data = null
	var feint = false
	
	for example_data in temp_data:
		if example_data is String and example_data == "Parry":
			example_data = get_block_data(opponent_action, opponent_data, id)
			if example_data["Melee Parry Timing"].count == 0:
				example_data["Melee Parry Timing"].count = 1 #Not possible to block @f0
		debug_print(example_data)
		var prediction = eval_move(button.action_name, example_data, extra, id, opponent_action, opponent_data)
		debug_print(prediction.eval)
		if prediction.eval > best_score:# If the move has the best score, we'll assume they'll pick it
			best_score = prediction.eval
			best_data = example_data
			feint = prediction.feint
	return {"action":button.action_name, "eval":best_score, "data":best_data, "feint":feint}

func activate_action_ui_data(control_node, fighter):
			
	if control_node is ActionUIData:
		control_node.fighter = fighter
		self.add_child(control_node)
		control_node.fighter_update()

func verify_data_structure(control_node, unverified_data):
	if control_node is ActionUIData:
		var default_data = control_node.get_data()
		var test_data
		if unverified_data is Array:
			test_data = unverified_data[0]
		else:
			test_data = unverified_data
		if default_data is Dictionary and test_data is Dictionary and not (default_data.size() == test_data.size() and default_data.has_all(test_data.keys())):
			debug_print("Mismatch: " + str(test_data.keys()) + " vs " + str(default_data.keys()))
			return [default_data]
		if test_data is Dictionary and not default_data is Dictionary or not test_data is Dictionary and default_data is Dictionary:
			debug_print("Mismatch: " + str(test_data) + " vs " + str(default_data))
			return [default_data]
	return unverified_data
	
func make_options_readable(options):
	var output = ""
	for option in options:
		output += option.action + ", "
	return output.left(output.length() - 2)
	
