extends "res://game.gd"

# Modo 2v2 (branch feat/2v2). Escrito a partir do game.gd do jogo, sem codigo do MultiHustle.
#
# O jogo so conhece p1 e p2. Aqui ha 4 lutadores (duo_f, assentos 1 a 4) e p1/p2 viram uma "visao":
# a dupla que o codigo do jogo enxerga naquele instante. Cada conta de dupla (colisao, golpe) roda o
# codigo original uma vez por dupla inimiga, em vez de uma copia nossa dele.
# Times por paridade: 1, 3, 5 contra 2, 4, 6. O jogo ja calcula o inimigo de um objeto como (id % 2) + 1.
# match_data.duo = nomes dos assentos 3, 4, 5...; "" = assento vazio. Assim 1x3 e ["", "B", "", "C"] (1 contra 2, 4 e 6).
# match_data.duo_humans = assentos de pessoas neste PC (sem isso, so o de quem joga).
# Sem match_data.duo toda funcao daqui so repassa: o 1v1 nao muda.
# A sim comum da IA e uma dupla 1v1 (ela e o alvo). A sim de 4 (duo_copy_four) reconfere os finalistas.

var duo = false
var duo_f = {}       # assento -> lutador
var duo_opp = {}     # assento -> assento do oponente atual
var duo_seats = null # so no ghost da IA: [assento impar, assento par] que ele representa
var _duo_busy = null
var duo_four = false # ghost da IA com os 4 lutadores
var duo_human = 1 # assento de quem joga; a previa mostra os avisos dele e do alvo dele
var _duo_new_ms = 0 # custo dos 2 lutadores a mais (evento duo_preview)
var _duo_rest = null # so na previa: dupla que p1/p2 mostram entre os ticks
var duo_names = {}
var duo_net = null # DuoNet.gd: 2v2 online
var _duo_think_combo = []
var duo_options = {} # assento -> [ocupado, pode cancelar no acerto] na abertura do turno
var duo_hud_pair = null # DuoHud: dupla que get_player(1) e (2) devolvem enquanto o HUD do jogo liga
var _duo_friendly = false # conta de golpe entre aliados em andamento
var _duo_bonus = {}       # assentos que ja ganharam o bonus de ultimo vivo
const DUO_COLORS = {1: Color("5b93ff"), 3: Color("9cc4ff"), 2: Color("ff4f4f"), 4: Color("ff9a8c"),
		5: Color("c9d8ff"), 6: Color("ffc4b8")}
var duo_panels = [1, 2] # assentos dos 2 menus de golpe da tela. Fora do padrao, a IA le paineis proprios

# assento 7 em diante (5 contra 1): repete a ultima cor do time
func duo_color(seat):
	return DUO_COLORS.get(seat, DUO_COLORS[6 - seat % 2])

func _duo_extra():
	var out = []
	for seat in duo_f:
		if seat > 2:
			out.append(seat)
	return out

func duo_side(seat):
	var out = []
	for s in duo_f:
		if s % 2 == seat % 2:
			out.append(s)
	return out

func duo_mates(seat):
	var out = duo_side(seat)
	out.erase(seat)
	return out

# Duplas [impar, par] que juntas cobrem todos: 2x2 = [1,2] [3,4]; 1x3 = [1,2] [1,4] [1,6].
func duo_cover():
	var a = duo_side(1)
	var b = duo_side(2)
	var out = []
	for i in range(int(max(a.size(), b.size()))):
		out.append([a[int(min(i, a.size() - 1))], b[int(min(i, b.size() - 1))]])
	return out

func _duo_panel_seats(md):
	if md.get("duo_net"):
		return [1, 3]
	var people = md.get("duo_humans")
	return people if people is Array and people.size() == 2 else [1, 2]

func start_game(singleplayer, match_data):
	if not is_ghost and Global.has_meta("ai_batch"):
		var extra = Global.get_meta("ai_batch").get("opts", {}).get("duo")
		if extra is Array and not extra.empty():
			match_data["duo"] = extra.duplicate()
			match_data["duo_win"] = int(Global.get_meta("ai_batch").opts.get("duo_win", 0))
			match_data["duo_ff"] = bool(Global.get_meta("ai_batch").opts.get("duo_ff", false))
	# fica no match_data: replay e online usam a regra da partida, nao a do menu de quem assiste
	if not is_ghost and match_data.has("duo") and not match_data.has("duo_win"):
		match_data["duo_win"] = int(_ai_option("duo_win", 0))
		match_data["duo_ff"] = bool(_ai_option("duo_friendly_fire", false))
	var r = .start_game(singleplayer, match_data)
	var bar = find_parent("Main")
	if not is_ghost and bar != null:
		preload("res://EnemyAI/PreviewTurn.gd").add_to(bar)
	# ghost com duo no match_data = sim de 4 da IA ou previa do jogo; o de dupla vem sem (duo_ghost_data)
	if match_data.get("duo") is Array:
		var t0 = OS.get_ticks_msec()
		_duo_start(match_data)
		_duo_new_ms = OS.get_ticks_msec() - t0
	for seat in match_data.get("duo_big", []):
		var f = duo_f.get(seat) if duo else get_player(seat) # simulacao de dupla: assentos 1 e 2
		if f != null:
			_duo_grow(f)
	return r

# "Big bots": 2x de vida e de tamanho. Desenho, corpo, golpes e agarroes dobram juntos; projetil e distancia andada nao.
func _duo_grow(f):
	f.MAX_HEALTH *= 2
	f.hp = f.MAX_HEALTH
	f.trail_hp = f.MAX_HEALTH
	f.scale = Vector2(2, 2)
	for c in f.get_children():
		if c is Control: # "Ready in 3f", "YOU": letra do tamanho normal
			c.rect_pivot_offset = Vector2(c.rect_size.x / 2, c.rect_size.y)
			c.rect_scale = Vector2(0.5, 0.5)
	for side in f.default_hurtbox:
		f.default_hurtbox[side] *= 2
	_duo_grow_boxes(f)

func _duo_grow_boxes(node):
	for c in node.get_children():
		if c is CollisionBox:
			for side in ["x", "y", "width", "height", "to_x", "to_y"]: # to_*: golpe em linha (SweptHitbox)
				if c.get(side) != null:
					c.set(side, c.get(side) * 2)
			var before = c.get("prev_state") # HurtboxState ja ligado guarda o corpo a devolver
			if before is Dictionary:
				for side in ["x", "y", "width", "height"]:
					before[side] *= 2
		_duo_grow_boxes(c)

func _duo_start(md):
	duo_f = {1: p1, 2: p2}
	# Mods leem Main.match_data.selected_characters[opponent.id]["name"] (12 dos instalados aqui):
	# sem os assentos 3 e 4 da nulo, e nulo derruba o jogo (Chara, tick 47).
	var main = find_parent("Main")
	for d in [md, main.get("match_data") if main else null]:
		if d is Dictionary and d.get("selected_characters") is Dictionary:
			for i in range(md.duo.size()):
				if md.duo[i] != "":
					d.selected_characters[i + 3] = {"name": md.duo[i]}
	for seat in range(3, md.duo.size() + 3):
		if md.duo[seat - 3] == "":
			continue
		var path = Global.character_path(md.duo[seat - 3])
		var scene = load(path) if path != "" else null
		if scene == null:
			print("EnemyAI 2v2: personagem nao carregou: ", md.duo[seat - 3])
			duo_f = {}
			return
		duo_f[seat] = scene.instance()
	for seat in _duo_extra():
		_duo_add(seat, md)
	for seat in duo_f:
		duo_f[seat].objs_map = objs_map
		duo_f[seat].stage_width = stage_width
	duo = true
	_duo_nearest()
	for seat in duo_f:
		duo_f[seat].update_facing()
		duo_f[seat].update_data()
	show_state()
	duo_panels = _duo_panel_seats(md)
	if is_ghost:
		if not duo_four:
			if duo_panels != [1, 2]: # Main poe a jogada de cada menu em get_player(1) e (2), neste mesmo quadro
				duo_hud_pair = duo_panels
				call_deferred("set", "duo_hud_pair", null)
			for seat in duo_f:
				duo_f[seat].set_color(duo_color(seat))
		return
	_duo_dress(md)
	# resimulating: partida refeita pelo botao de ressincronizar; ela continua ao vivo depois. A marca do jogo pra
	# isso (Network.undo) some se uma vez abrir no meio do caminho, entao e refeita aqui
	var again = Network.multiplayer_active and ReplayManager.resimulating
	if again:
		Network.undo = true
		Network.auto = true
	if Network.multiplayer_active and md.get("duo_net") and (not ReplayManager.playback or again):
		# Main liga os paineis e as barras logo depois, no mesmo quadro: o lado 2 da rede e o lutador 3
		duo_hud_pair = duo_panels
		call_deferred("set", "duo_hud_pair", null)
		duo_net = preload("res://EnemyAI/DuoNet.gd").new()
		duo_net.game = self
		add_child(duo_net)
	elif duo_panels != [1, 2]:
		duo_hud_pair = duo_panels
		call_deferred("set", "duo_hud_pair", null)
	print("EnemyAI 2v2: ", duo_f.size(), " lutadores")

# Cor do time, marca na cabeca e HUD.
func _duo_dress(md):
	duo_names = {1: md.selected_characters[1]["name"], 2: md.selected_characters[2]["name"]}
	for seat in _duo_extra():
		duo_names[seat] = md.duo[seat - 3]
	var opts = Global.get_meta("ai_batch").get("opts", {}) if Global.has_meta("ai_batch") else {}
	for seat in duo_f:
		duo_f[seat].set_color(duo_color(seat))
		var icon = preload("res://EnemyAI/DuoIcon.gd").new()
		icon.fighter = duo_f[seat]
		icon.seat = seat
		icon.game = self
		duo_f[seat].add_child(icon)
	var m = find_parent("Main")
	var layer = m.get_node_or_null("%HudLayer") if m else null
	if layer:
		var h = preload("res://EnemyAI/DuoHud.gd").new()
		h.game = self
		h.hud = layer
		camera_zoom = float(opts.get("zoom", camera_zoom)) # lote: no lugar da roda do mouse
		if opts.get("hud_flip"):
			h._flip_ms = OS.get_ticks_msec() + 5000
		layer.add_child(h)

# Numero mostrado na tela: o do cartao no menu. Sem isso (online, replay antigo), a ordem dos assentos.
func duo_number(seat):
	var numbers = match_data.get("duo_numbers")
	if numbers is Dictionary and numbers.has(seat):
		return numbers[seat]
	var seats = duo_f.keys()
	seats.sort()
	return seats.find(seat) + 1

# Quem ja deu Lock In nesta vez: true = pronto, false = falta, null = nao joga agora (ou nao da pra saber).
# Online a jogada do outro so chega quando os dois travam; antes vem so o aviso (Network.turns_ready).
func duo_ready(seat):
	var f = duo_f[seat]
	if f.hp <= 0 or game_finished or ReplayManager.playback or not is_waiting_on_player():
		return null
	var done = f.queued_action != null
	if duo_net != null and seat % 2 == 1:
		done = done or Network.turns_ready.get(1 if seat == 1 else 2, false) or (seat == duo_net.mine and duo_net.waiting())
	elif duo_net != null and not Network.is_host():
		return true if Network.turns_ready.get(1, false) else null # so o PC do host sabe dos bots
	return true if done else false if f.state_interruptable else null

func _duo_add(seat, md):
	var f = duo_f[seat]
	f.connect("parried", self, "on_parry", [f])
	f.connect("clashed", self, "on_clash")
	f.connect("blocked_melee_attack", self, "on_block", [f])
	f.connect("action_selected", self, "on_player_acted", [f])
	f.connect("predicted", self, "on_prediction", [f])
	f.has_ceiling = has_ceiling
	f.ceiling_height = ceiling_height
	f.name = "P" + str(seat)
	var s = hash(md.seed + seat - 1)
	f.logic_rng = BetterRng.new()
	f.logic_rng_static = BetterRng.new()
	f.logic_rng.seed = s
	f.logic_rng_seed = s
	f.logic_rng_static.seed = s
	f.logic_rng_static_seed = s
	f.id = seat
	f.is_ghost = is_ghost
	f.set_gravity_modifier(global_gravity_modifier)
	for value in md:
		if f.get(value) != null:
			f.set(value, md[value])
	# init() e varios estados leem o oponente e as entradas do assento
	f.opponent = p2 if seat % 2 == 1 else p1
	if not ReplayManager.frames.has(seat): # replay de 2v2 ja traz as entradas
		ReplayManager.frames[seat] = {}
	if not ReplayManager.frames.emotes.has(seat):
		ReplayManager.frames.emotes[seat] = {}
	_action_history[seat] = []
	$Players.add_child(f)
	f.init()
	f._fire_init_hook()
	f.gravity_enabled = gravity_enabled
	f.connect("super_started", self, "_on_super_started", [f])
	f.connect("global_hitlag", self, "on_global_hitlag")
	connect_signals(f)
	objs_map["P" + str(seat)] = f
	f.objs_map = objs_map
	var first = duo_f[2 - seat % 2]
	var step = 60 * ((seat - 1) / 2)
	f.set_pos(first.get_pos().x + (-step if seat % 2 == 1 else step), first.get_pos().y)
	f.set_facing(1 if seat % 2 == 1 else -1)

# --- quem enfrenta quem -------------------------------------------------------

func _duo_alive(seat):
	return duo_f[seat].hp > 0

func duo_view(a, b):
	p1 = duo_f[a]
	p2 = duo_f[b]

# Durante a copia, no ghost: o _enter que ela roda mexe no .opponent (Burst zera o combo dele), e esse podia
# ser da dupla ja copiada. O oponente certo volta no _duo_apply_opp do fim.
func _duo_pair_opp():
	p1.opponent = p2
	p2.opponent = p1

# Dupla em andamento (combo, agarrao) nao troca de oponente no meio.
func _duo_locked(seat):
	var f = duo_f[seat]
	var o = duo_f[duo_opp[seat]]
	if not _duo_alive(duo_opp[seat]):
		return false
	return o.combo_count > 0 or f.combo_count > 0 or f.current_state().is_hurt_state or o.current_state().is_hurt_state or _duo_holds(seat)

# O oponente dele esta congelado (acerto ou cena que para o inimigo) e ele nao esta apanhando. No 1v1 ninguem
# escolhe nesse meio tempo; aqui trocar de alvo ou ganhar a vez pelo outro inimigo cortava a cena da Undyne
# no meio, e o tempo da luta ficava parado pra sempre.
func _duo_holds(seat):
	return _duo_alive(duo_opp[seat]) and duo_f[duo_opp[seat]].hitlag_ticks > 0 and not duo_f[seat].current_state().is_hurt_state

func _duo_nearest():
	for seat in duo_f:
		if duo_opp.has(seat) and _duo_locked(seat):
			continue
		var best = 0
		var best_d = 0
		for foe in duo_side(seat + 1):
			if not _duo_alive(foe):
				continue
			var a = duo_f[seat].get_pos()
			var b = duo_f[foe].get_pos()
			var d = Utils.int_abs(a.x - b.x) + Utils.int_abs(a.y - b.y) - _duo_target_bonus(seat, foe)
			if best == 0 or d < best_d:
				best = foe
				best_d = d
		if best > 0:
			duo_opp[seat] = best
	_duo_apply_opp()

# Alvo = distancia menos vantagens, em pixels. So le estado que o replay tambem tem no tick da jogada.
# ponytail: pesos no olho; medir se a escolha de alvo virar problema.
func _duo_target_bonus(seat, foe):
	var f = duo_f[foe]
	var bonus = 0
	var prey = duo_opp.get(foe, seat)
	if f.combo_count > 0 and prey != seat and _duo_alive(prey):
		bonus += 1000 # socorro: ele esta combando o aliado
	if f.current_state().is_hurt_state:
		bonus += 120 # indefeso: chance maior de acertar
	bonus += 100 - 100 * f.hp / f.MAX_HEALTH # perto do nocaute
	if duo_opp.get(seat) == foe:
		bonus += 30 # nao fica trocando por diferenca pequena
	return bonus

# Cena de abertura de mod (25 dos instalados aqui): guarda as variaveis do oponente no 1o tick, id
# junto, e devolve a cada tick. Trocar de alvo no meio gravava o lutador 1 em cima do 3 (o id 3 virava
# 1 e o replay saia errado). Quem ainda esta no estado em que a luta comecou fica com o 1o oponente.
var _duo_opening = null # assento -> [estado inicial, oponente]

func _duo_keep_opening():
	if _duo_opening == null:
		_duo_opening = {}
		for seat in duo_f:
			_duo_opening[seat] = [duo_f[seat].current_state().name, duo_opp.get(seat)]
	for seat in _duo_opening.keys():
		if duo_f[seat].current_state().name != _duo_opening[seat][0]:
			_duo_opening.erase(seat)
		elif _duo_opening[seat][1] != null:
			duo_opp[seat] = _duo_opening[seat][1]

func _duo_apply_opp():
	_duo_keep_opening()
	for seat in duo_f:
		if duo_opp.has(seat):
			duo_f[seat].opponent = duo_f[duo_opp[seat]]

# --- tick -----------------------------------------------------------------------

func tick():
	if not duo:
		return .tick()
	_duo_apply_lock()
	duo_view(1, 2)
	# replay nao passa pelo process_tick da escolha: troca o oponente no tick em que ha jogada
	if ReplayManager.playback:
		for seat in duo_f:
			if ReplayManager.frames[seat].has(current_tick + 1):
				_duo_nearest()
				break
	.tick()
	# apply_hitboxes marcou busy so pra Game.tick nao zerar combo pela dupla 1x2 (ver la)
	if _duo_busy != null:
		p1.busy_interrupt = _duo_busy[0]
		p2.busy_interrupt = _duo_busy[1]
		_duo_busy = null
	for seat in duo_f:
		var f = duo_f[seat]
		if not _duo_alive(seat):
			f.game_over = true
			f.state_interruptable = false
			var left = []
			for s in duo_side(seat):
				if _duo_alive(s):
					left.append(s)
			if left.size() == 1:
				_duo_last_stand(left[0])
			continue
		if (f.state_interruptable or f.dummy_interruptable) and not f.busy_interrupt:
			for foe in duo_f:
				if foe % 2 != seat % 2 and duo_opp[foe] == seat:
					duo_f[foe].reset_combo()

# Ultimo vivo do time: metade do maximo de super e de burst, uma vez. Vida nao muda.
func _duo_last_stand(seat):
	if _duo_bonus.has(seat) or not _duo_alive(seat):
		return
	_duo_bonus[seat] = true
	var f = duo_f[seat]
	f.gain_super_meter_raw(f.MAX_SUPER_METER * f.MAX_SUPERS / 2)
	if f.burst_enabled and f.bursts_available < f.MAX_BURSTS:
		f.burst_meter += f.MAX_BURST_METER / 2
		if f.burst_meter > f.MAX_BURST_METER:
			f.gain_burst()
	_duo_ev({"ev": "duo_bonus", "t": current_tick, "seat": seat, "supers": f.supers_available, "burst": f.burst_meter})

# Game.tick chama isto logo depois de ticar p1 e p2: a vez do 3 e do 4.
func resolve_same_x_coordinate():
	if not duo:
		return .resolve_same_x_coordinate()
	for seat in _duo_extra():
		duo_f[seat].current_tick = current_tick
		duo_f[seat].lowest_tick = -1
	var done = [1, 2]
	for pair in duo_cover():
		duo_view(pair[0], pair[1])
		var order = []
		for f in resolve_port_priority():
			if not f.id in done:
				order.append(f)
				done.append(f.id)
		for f in order:
			f.tick_before()
		for f in order:
			f.update_advantage()
		for f in order:
			f.tick()
	for pair in _duo_pairs():
		duo_view(pair[0], pair[1])
		.resolve_same_x_coordinate()
	duo_view(1, 2)

func _duo_pairs():
	var out = []
	for a in duo_side(1):
		for b in duo_side(2):
			if _duo_alive(a) and _duo_alive(b):
				out.append([a, b])
	return out

func resolve_collisions(p1, p2, step = 0):
	if not duo or step > 0:
		return .resolve_collisions(p1, p2, step)
	for pair in _duo_pairs():
		.resolve_collisions(duo_f[pair[0]], duo_f[pair[1]], 0)

func apply_hitboxes(players):
	if duo_seats != null:
		return _duo_pair_hits(players[0], players[1], players)
	if not duo:
		return .apply_hitboxes(players)
	var all = active_objects
	for pair in _duo_pairs():
		var a = duo_f[pair[0]]
		var b = duo_f[pair[1]]
		active_objects = []
		for o in all:
			if is_instance_valid(o) and o.id in pair:
				active_objects.append(o)
		a.opponent = b
		b.opponent = a
		duo_view(pair[0], pair[1])
		var shared = [_duo_share_combo(a, b), _duo_share_combo(b, a)]
		var before = [_duo_hit_sig(a), _duo_hit_sig(b)]
		_duo_pair_hits(a, b, [a, b])
		_duo_settle_combo(a, shared[0], _duo_hit_sig(b) != before[1])
		_duo_settle_combo(b, shared[1], _duo_hit_sig(a) != before[0])
		if _duo_hit_sig(a) != before[0] or _duo_hit_sig(b) != before[1]:
			duo_opp[pair[0]] = pair[1]
			duo_opp[pair[1]] = pair[0]
		for o in active_objects: # objeto criado durante o golpe
			if not o in all:
				all.append(o)
		_duo_apply_opp()
	if match_data.get("duo_ff", false):
		for a in duo_f:
			for b in duo_mates(a):
				if a < b and _duo_alive(a) and _duo_alive(b):
					_duo_friendly_hits([a, b], all)
	active_objects = all
	duo_view(1, 2)
	_duo_busy = [p1.busy_interrupt, p2.busy_interrupt]
	p1.busy_interrupt = true
	p2.busy_interrupt = true

# Fogo amigo: golpe e projetil acertam o aliado; agarrao e choque de golpes nao (o agarrao segue o
# .opponent por varios ticks, que aqui volta pro inimigo). Cada acerto conta sozinho, sem combo.
func _duo_friendly_hits(pair, all):
	var a = duo_f[pair[0]]
	var b = duo_f[pair[1]]
	active_objects = []
	for o in all:
		if is_instance_valid(o) and o.id in pair:
			active_objects.append(o)
	a.opponent = b
	b.opponent = a
	duo_view(pair[0], pair[1])
	var hp = [a.hp, b.hp]
	var combos = [a.combo_count, b.combo_count]
	var clash = clashing_enabled
	clashing_enabled = false
	_duo_friendly = true
	_duo_pair_hits(a, b, [a, b])
	_duo_friendly = false
	clashing_enabled = clash
	if a.combo_count != combos[0]:
		a.reset_combo()
	if b.combo_count != combos[1]:
		b.reset_combo()
	if a.hp < hp[0] or b.hp < hp[1]:
		_duo_ev({"ev": "duo_ff", "t": current_tick, "pair": pair, "dmg": [hp[0] - a.hp, hp[1] - b.hp]})
	for o in active_objects:
		if not o in all:
			all.append(o)
	_duo_apply_opp()

func get_colliding_hitbox(hitboxes, hurtbox):
	if not _duo_friendly:
		return .get_colliding_hitbox(hitboxes, hurtbox)
	var out = []
	for h in hitboxes:
		if not (h is ThrowBox):
			out.append(h)
	return .get_colliding_hitbox(out, hurtbox)

# O que um acerto, bloqueio ou agarrao muda na hora. Sem numero de tick: so compara dentro da dupla.
# Combo da dupla: quem acerta uma vitima que o aliado ja esta combando continua a contagem dele, e o
# dano, o hitstun e o escalonamento inicial saem reduzidos. Devolve o que tinha antes, ou null.
const COMBO_SHARED = ["combo_count", "hitstun_decay_combo_count", "combo_proration", "combo_proration_set"]

func _duo_share_combo(x, victim):
	if not victim.current_state().is_hurt_state:
		return null
	var mate = x.id
	for s in duo_mates(x.id):
		if _duo_alive(s) and duo_opp.get(s) == victim.id and duo_f[s].combo_count > duo_f[mate].combo_count:
			mate = s
	if mate == x.id:
		return null
	var own = {}
	for k in COMBO_SHARED:
		own[k] = x.get(k)
		x.set(k, duo_f[mate].get(k))
	return own

func _duo_settle_combo(x, own, landed):
	if own == null:
		return
	if landed:
		_duo_ev({"ev": "duo_combo", "t": current_tick, "seat": x.id, "own": own.combo_count, "count": x.combo_count})
		return
	for k in own:
		x.set(k, own[k])

func _duo_hit_sig(f):
	return [f.hp, f.combo_count, f.blocked_last_hit, f.state_machine.queued_states.size(), f.current_state().name, f.hitlag_ticks]

# O codigo do jogo compara object.id com 1 e 2: a dupla usa esses ids durante a conta.
func _duo_pair_hits(a, b, players):
	var ids = []
	for o in [p1, p2] + active_objects:
		if is_instance_valid(o):
			ids.append([o, o.id])
			o.id = (1 if o.id == a.id else 2) if _duo_friendly else 2 - o.id % 2
	var real = {}
	for e in ids:
		if e[0] == a or e[0] == b:
			real[e[0].id] = e[1]
	.apply_hitboxes(players)
	var known = []
	for e in ids:
		known.append(e[0])
		if is_instance_valid(e[0]):
			e[0].id = e[1]
	# Objeto criado durante os acertos nasce com o id emprestado (spawn_object copia o do dono): a lanca do 3 ficava
	# do 1, contava pro aliado e faltava na sim do 3 (o mod da Undyne procurava por ela pra sempre).
	for o in active_objects:
		if is_instance_valid(o) and not o in known:
			o.id = real.get(o.id, o.id)

func show_state():
	.show_state()
	if duo:
		for seat in _duo_extra():
			duo_f[seat].position = duo_f[seat].get_pos_visual()
			duo_f[seat].update()

# --- turno ----------------------------------------------------------------------

func is_waiting_on_player():
	if not duo:
		return .is_waiting_on_player()
	if forfeit_player != null or not game_started:
		return false
	for seat in duo_f:
		if _duo_alive(seat) and duo_f[seat].state_interruptable:
			return true
	return false

# Alguem ficou livre: todos os vivos escolhem, como no jogo com 2. p1 e p2 seguem pelo codigo do jogo.
func process_tick():
	if duo and super_freeze_ticks <= 0 and not ReplayManager.playback and is_waiting_on_player() and not p1_turn and not p2_turn:
		_duo_nearest()
		_duo_lock_turn()
		for seat in duo_f: # antes de alguem escolher: Lock In apaga estas marcas (lista de golpes do bot, DuoMoves)
			var f = duo_f[seat]
			var busy = not f.state_interruptable and not (f.current_state().interruptible_on_opponent_turn or f.feinting or negative_on_hit(f))
			duo_options[seat] = [busy, f.state_hit_cancellable]
		var free = p1.state_interruptable or p2.state_interruptable
		for seat in (_duo_extra() if free else [1] + _duo_extra()):
			var f = duo_f[seat]
			if not _duo_alive(seat):
				continue
			f.busy_interrupt = not f.state_interruptable and not (f.current_state().interruptible_on_opponent_turn or f.feinting or negative_on_hit(f))
			if not f.busy_interrupt:
				f.current_state().on_interrupt()
			f.state_interruptable = true
		if not free and not _duo_alive(1):
			p1.state_interruptable = true # so pra abrir o turno no codigo do jogo; tick() desfaz
	return .process_tick()

# No 1v1 um lutador ocupado so escolhe quando o oponente esta livre. Aqui a vez do ALIADO tambem abre
# a escolha, e o ocupado cancelava uma cena que congela o oponente: a transformacao da Undyne ficava
# pela metade, com o tempo e o inimigo parados pra sempre. Sem inimigo dele livre, so Continue.
# ponytail: vale pra quem esta no menu "ocupado"; interruptible_on_opponent_turn e feint seguem como estavam.
var _duo_no_turn = []

func _duo_lock_turn():
	_duo_no_turn = []
	for seat in duo_f:
		var by_foe = duo_f[seat].state_interruptable
		for foe in duo_f:
			if foe % 2 != seat % 2 and _duo_alive(foe) and duo_f[foe].state_interruptable \
					and (duo_opp[seat] == foe or (duo_opp[foe] == seat and not _duo_holds(seat))):
				by_foe = true
		if not by_foe:
			_duo_no_turn.append(seat)

# No comeco do tick: a IA ainda reescreve queued_action depois do envio (_edit_queue).
func _duo_apply_lock():
	for seat in _duo_no_turn:
		var f = duo_f[seat]
		if f.busy_interrupt and f.queued_action != null and not f.queued_action in ["Continue", "Forfeit", "Undo"]:
			_duo_ev({"ev": "duo_lock", "t": current_tick, "seat": seat, "action": f.queued_action})
			f.queued_action = "Continue"
			f.queued_data = null
			_ai_batch_keep_fight(seat, {"action": "Continue", "data": null, "extra": f.queued_extra})
	_duo_no_turn = []

func get_player(id):
	if duo_hud_pair != null and (id == 1 or id == 2):
		return duo_f[duo_hud_pair[id - 1]]
	if duo:
		return duo_f.get(id)
	if duo_seats != null and id != null:
		return p1 if int(id) % 2 == 1 else p2
	return .get_player(id)

# --- fim ------------------------------------------------------------------------

# O jogo desiste por lado da rede e ja marcou Forfeit no lutador de mesmo numero: o lado 2 e o lutador 3.
func forfeit(id):
	if duo_net != null and id == 2 and not forfeit:
		duo_f[2].queued_action = null
		duo_f[3].on_action_selected("Forfeit", null, null)
		id = 3
	.forfeit(id)

# Ressincronizar volta ao ultimo tick que os lados 1 e 2 tem gravado; bot nocauteado parou de gravar antes.
func undo(cut = true):
	if is_instance_valid(duo_net) and not cut and not game_finished:
		var target = -1
		for seat in duo_f:
			var ticks = ReplayManager.frames[seat].keys()
			if _duo_alive(seat) and not ticks.empty():
				var last = ticks.max()
				target = last if target < 0 else int(min(target, last))
		duo_net.resync(target)
		return
	.undo(cut)

# os 2 PCs combinaram o tick (DuoNet.resync); jogada gravada depois dele nao vale mais
func duo_resync(target):
	for seat in duo_f:
		for t in ReplayManager.frames[seat].keys():
			if t > target:
				ReplayManager.frames[seat].erase(t)
	Network.resim_target_tick = target
	.undo(false)

# assento com mais vida (ou menos) do time
func _duo_best(side, least = false):
	var best = 0
	for s in duo_side(side):
		if best == 0 or (duo_f[s].hp < duo_f[best].hp if least else duo_f[s].hp > duo_f[best].hp):
			best = s
	return best

func _duo_side_hp(side):
	var sum = 0
	for s in duo_side(side):
		sum += Utils.int_max(duo_f[s].hp, 0)
	return sum

# Regra "First knockout wins" (match_data.duo_win = 1); 0 = derrotar o time todo.
func _duo_first_ko():
	return int(match_data.get("duo_win", 0)) == 1

func _duo_any_dead():
	for seat in duo_f:
		if not _duo_alive(seat):
			return true
	return false

func should_game_end():
	if not duo:
		return .should_game_end()
	if _duo_first_ko() and _duo_any_dead():
		return true
	return current_tick > time or _duo_side_hp(1) <= 0 or _duo_side_hp(2) <= 0

func end_game():
	if not duo or game_finished:
		return .end_game()
	var left = []
	for seat in duo_f:
		left.append(duo_f[seat].hp)
	print("EnemyAI 2v2 fim: tick ", current_tick, " hp ", left)
	_ai_batch_ev({"ev": "duo_end", "t": current_tick, "hp": left, "seats": duo_f.keys()})
	# Game.end_game da a vitoria a quem tem mais vida entre p1 e p2. No primeiro nocaute quem
	# representa o time e o nocauteado (dois no mesmo tick = empate).
	if _duo_first_ko() and _duo_any_dead():
		duo_view(_duo_best(1, true), _duo_best(2, true))
	else:
		duo_view(_duo_best(1), _duo_best(2))
	for seat in duo_f:
		duo_f[seat].game_over = true
	# fora do primeiro nocaute vale a soma da vida do time: decide a luta que acaba por tempo
	var hp = [p1.hp, p2.hp]
	var shown = [p1, p2]
	if not (_duo_first_ko() and _duo_any_dead()):
		# times de tamanho diferente: vale a media, senao 1x3 por tempo seria sempre do time de 3
		var sums = [_duo_side_hp(1) * duo_side(2).size(), _duo_side_hp(2) * duo_side(1).size()]
		p1.hp = sums[0]
		p2.hp = sums[1]
	.end_game()
	shown[0].hp = hp[0]
	shown[1].hp = hp[1]
	duo_view(1, 2)

# --- IA: cada decisao e uma dupla 1v1 (o assento e o oponente dele) --------------

func duo_pair_of(seat):
	return [seat, duo_opp[seat]] if seat % 2 == 1 else [duo_opp[seat], seat]

# Chamado em volta da decisao do assento: a IA le p1/p2 e .opponent como numa luta de 2.
func duo_think_begin(seat):
	if duo:
		var pair = duo_pair_of(seat)
		duo_view(pair[0], pair[1])
		p1.opponent = p2
		p2.opponent = p1
		_duo_think_combo = [[p1, _duo_share_combo(p1, p2)], [p2, _duo_share_combo(p2, p1)]]

func duo_think_end():
	if duo:
		for e in _duo_think_combo:
			_duo_settle_combo(e[0], e[1], false)
		_duo_think_combo = []
		duo_view(1, 2)
		_duo_apply_opp()

func duo_ghost_data(md):
	if not duo:
		return md
	var d = md.duplicate(true)
	d.erase("duo")
	var big = []
	for side in [1, 2]:
		if (p1 if side == 1 else p2).id in md.get("duo_big", []):
			big.append(side)
	d["duo_big"] = big
	for side in [1, 2]:
		var f = p1 if side == 1 else p2
		if f.id > 2:
			d.selected_characters[side] = {"name": md.duo[f.id - 3]}
			if d.has("selected_styles"):
				d.selected_styles[side] = null
	return d

func _duo_ev(rec):
	if not is_ghost:
		_ai_batch_ev(rec)

# Copia a luta inteira pro ghost de 4: a copia de 2 roda uma vez por dupla (1x2 e 3x4) so com os
# lutadores, e os objetos entram no fim, quando os 4 donos ja existem la.
func duo_copy_four(ghost, fast):
	var view = [p1, p2]
	var opp = [p1.opponent, p2.opponent]
	var all = objects
	objects = []
	for pair in duo_cover():
		duo_view(pair[0], pair[1])
		ghost.duo_view(pair[0], pair[1])
		ghost._duo_pair_opp()
		ghost.ai_full_tick = -1 # a copia parcial do mesmo tick vale so pra outra dupla
		var real = Global.current_game
		Global.current_game = ghost
		._ai_copy_to_ghost(ghost, fast)
		Global.current_game = real
	objects = all
	clean_objects()
	duo_view(1, 2)
	ghost.duo_view(1, 2)
	for seat in duo_f:
		ghost.objs_map["P" + str(seat)] = ghost.duo_f[seat]
	ghost.objs_spawned_count = objs_spawned_count
	var real = Global.current_game
	Global.current_game = ghost
	_ai_copy_objects(ghost, {})
	Global.current_game = real
	ghost.duo_opp = duo_opp.duplicate()
	ghost._duo_opening = _duo_opening.duplicate()
	ghost._duo_bonus = _duo_bonus.duplicate()
	ghost._duo_busy = null
	ghost._duo_apply_opp()
	p1 = view[0]
	p2 = view[1]
	p1.opponent = opp[0]
	p2.opponent = opp[1]

func duo_friendly_fire():
	return bool(match_data.get("duo_ff", false))

# Ha alguem alem de mim e do meu alvo pra sim de 4 enxergar?
func duo_others_alive(seat):
	if not duo:
		return false
	for s in duo_f:
		if s != seat and s != duo_opp[seat] and _duo_alive(s):
			return true
	return false

func duo_ghost_seats():
	return [p1.id, p2.id] if duo else null

# Toda copia pra uma luta de 2 (sim da IA e a previa fantasma do jogo, que chama copy_to direto) so
# recebe os objetos da dupla: o de um terceiro procura o dono (creator: gancho do Ninja, bomba do
# Wizard), que nao existe la, e metodo em nulo mata o processo.
func _duo_only_pair_objects():
	var all = objects
	objects = []
	for o in all:
		if is_instance_valid(o) and (o.id == p1.id or o.id == p2.id):
			objects.append(o)
	return all

func copy_to(game):
	# duo_four: a IA ja copia uma dupla por vez (duo_copy_four). Com mod ela passa por aqui, e a copia da
	# previa trocava a dupla do ghost no meio: o lutador 3 era escrito no corpo do 1 e o jogo caia.
	if not duo or game.duo_four:
		return .copy_to(game)
	if game.duo:
		return _duo_copy_preview(game)
	var all = _duo_only_pair_objects()
	.copy_to(game)
	objects = all
	clean_objects() # refaz active_objects com todos

func _ai_copy_to_ghost(ghost, fast):
	if not duo:
		return ._ai_copy_to_ghost(ghost, fast)
	_duo_mark_ghost(ghost)
	var all = _duo_only_pair_objects()
	var r = ._ai_copy_to_ghost(ghost, fast)
	objects = all
	clean_objects()
	_duo_mark_ghost(ghost) # a copia limpa os nomes que nao sao P1 e P2
	return r

# Previa do jogo com os 4: a copia do jogo roda uma vez por dupla, e os objetos entram no fim.
func _duo_copy_preview(ghost):
	var t0 = OS.get_ticks_msec()
	var view = [p1, p2]
	var all = objects
	objects = []
	for pair in duo_cover():
		duo_view(pair[0], pair[1])
		ghost.duo_view(pair[0], pair[1])
		ghost._duo_pair_opp()
		.copy_to(ghost)
		_ai_resync_fighters(ghost) # a copia do jogo reentra no estado e desloca quem apanha no ar
	objects = all
	clean_objects()
	duo_view(1, 2)
	ghost.duo_view(1, 2)
	for seat in duo_f:
		ghost.objs_map["P" + str(seat)] = ghost.duo_f[seat]
	_ai_copy_objects(ghost, {})
	# Bot pensando: a luta real esta com o combo do aliado emprestado (duo_think_begin). Aqui vale o proprio.
	for e in _duo_think_combo:
		if e[1] != null:
			for k in e[1]:
				ghost.duo_f[e[0].id].set(k, e[1][k])
	for seat in duo_f: # o golpe que o bot ja escolheu neste turno nao aparece
		if not seat in duo_panels:
			ghost.duo_f[seat].queued_action = null
	ghost.duo_opp = duo_opp.duplicate()
	ghost._duo_opening = _duo_opening.duplicate()
	ghost._duo_bonus = _duo_bonus.duplicate()
	ghost._duo_apply_opp()
	p1 = view[0]
	p2 = view[1]
	ghost._duo_rest = duo_pair_of(duo_human)
	ghost.show_state()
	ghost.duo_view(ghost._duo_rest[0], ghost._duo_rest[1])
	if Global.has_meta("ai_batch"):
		var copy_ms = OS.get_ticks_msec() - t0
		var bad = []
		var own = {} # enquanto um bot pensa, .opponent e combo_count do real sao temporarios
		for e in _duo_think_combo:
			if e[1] != null:
				own[e[0].id] = e[1].combo_count
		for seat in duo_f:
			var a = duo_f[seat]
			var b = ghost.duo_f[seat]
			var foe = duo_opp.get(seat, a.opponent.id)
			var combo = own.get(seat, a.combo_count)
			if a.hp != b.hp or str(a.get_pos()) != str(b.get_pos()) or a.current_state().name != b.current_state().name \
					or foe != b.opponent.id or combo != b.combo_count:
				bad.append([seat, a.current_state().name, b.current_state().name, str(a.get_pos()), str(b.get_pos()),
						[a.hp, foe, combo], [b.hp, b.opponent.id, b.combo_count]])
		_ai_batch_ev({"ev": "duo_preview", "t": current_tick, "bad": bad, "new_ms": ghost._duo_new_ms, "copy_ms": copy_ms, "objs": [active_objects.size(), ghost.objects.size()]})

# Previa "one turn" (PreviewTurn.gd): anda ate alguem que estava ocupado poder escolher de novo, que e quando
# a luta real abre a proxima vez; segura a pose um instante e recomeca.
const TURN_HOLD_MS = 1200
var _turn_busy = {}
var _turn_end_ms = 0

func ghost_tick():
	if not Global.has_meta("enemyai_next_turn") or not Global.get_meta("enemyai_next_turn") or preload("res://EnemyAI/PreviewTurn.gd").plain_online(match_data):
		return .ghost_tick()
	if _turn_end_ms > 0:
		if OS.get_ticks_msec() > _turn_end_ms + TURN_HOLD_MS:
			_turn_end_ms = OS.get_ticks_msec()
			emit_signal("ghost_finished")
		return
	.ghost_tick()
	for f in (duo_f.values() if duo else [p1, p2]):
		if f.hp <= 0:
			continue
		if not f.state_interruptable:
			_turn_busy[f.id] = true
		elif _turn_busy.has(f.id):
			_turn_end_ms = OS.get_ticks_msec()
	if _turn_end_ms > 0:
		_ai_batch_ev({"ev": "preview_turn", "t": current_tick, "ticks": ghost_simulated_ticks})

func simulate_one_tick():
	.simulate_one_tick()
	if _duo_rest != null:
		duo_view(_duo_rest[0], _duo_rest[1])

# fast_copy_to refaz objs_map so com P1 e P2 e em seguida cria os objetos: sem o "P3" nessa hora, a
# bomba do assento 3 nasce com creator nulo (crash do Boss, 2026-12-29).
func _ai_copy_objects(ghost, pool):
	if duo:
		_duo_mark_ghost(ghost)
	return ._ai_copy_objects(ghost, pool)

# Mesmos nomes e ids do real: hit_objects, objs_map e Hitbox.host guardam o nome ("P3").
func _duo_mark_ghost(ghost):
	if ghost.duo:
		return # ghost de 4: ids e nomes ja sao os reais
	ghost.duo_seats = [p1.id, p2.id]
	for e in [[ghost.p1, p1], [ghost.p2, p2]]:
		e[0].id = e[1].id
		e[0].obj_name = e[1].obj_name
		ghost.objs_map[e[1].obj_name] = e[0]
