extends Node

# §63b modo stream ("almost full"): um 2o processo do jogo calcula a luta
# (StreamWriter) e o jogo visivel toca o replay vanilla enquanto o arquivo
# cresce. Comeca quando a conta diz que o calculo termina antes do replay
# alcancar; se alcancar mesmo assim, segura o tick (Global.frame_advance) ate
# chegar input. Mora no Main: sobrevive a troca do Game do replay.
const PLAY_TICKS_PER_S = 50.0  # replay medido no §63: 686-1419 ticks em 14-29 s
const MARGIN = 1.6
const MIN_LOST = 0.3
const REFILL_TICKS = 90  # segurou: so solta com essa folga (1 pausa longa > varios tranquinhos)
# Filho morto/travado: tick parado esse tempo -> desiste; o replay acaba no
# ultimo tick recebido e o vanilla (game.gd:781) devolve a luta pro vivo, onde
# os AIControllers do Game do replay continuam (o resto nao e o que o filho faria).
const STALL_MS = 10000
const BOOT_MS = 45000  # 1o arquivo: inclui o boot do filho (6 jogos juntos no lote: ~10-20 s)

var md = null
var opts = {}
var pid = -1
var path = ""
var _tmp_files = []
var _overlay = null
var _playing = false
var _done = false
var _acc = 0.0
var _t0 = 0
var _samples = []
var _lost = 0.0
var _seen = {1: {}, 2: {}}
var _safe = 0
var _hold_ms = 0
var _holds = 0
var _hold_since = -1
var _reads = 0
var _fails = 0
var _last_poll_ev = 0
var _last_progress = 0
var _dead = false
var _test_killed = false

func start(match_data, batch_cfg):
	md = match_data.duplicate(true)
	_t0 = OS.get_ticks_msec()
	_last_progress = _t0
	var stamp = str(OS.get_unix_time()) + "_" + str(_t0)
	path = OS.get_user_data_dir() + "/enemyai_stream_" + stamp + ".bin"
	var md_path = OS.get_user_data_dir() + "/enemyai_md_" + stamp + ".bin"
	var f = File.new()
	f.open(md_path, File.WRITE)
	f.store_var(md)
	f.close()
	var seat = {"engine": "show", "show_ms": opts.get("child_show_ms", 100)}
	var cfg = {"p1": "", "p2": "", "match_data_path": md_path, "stream": path,
		"opts": {"seat1": seat, "seat2": seat, "no_turn_ui": true, "stream": path}}
	var base = OS.get_user_data_dir() + "/enemyai_child_" + stamp
	if batch_cfg != null and batch_cfg.has("events"):
		base = batch_cfg.events.get_base_dir() + "/child"
		cfg["events"] = base + "_events.jsonl"
	cfg["results"] = base + "_result.jsonl"
	var cfg_path = base + "_cfg.json"
	_tmp_files = [path, path + ".tmp", md_path]
	if not cfg.has("events"):
		_tmp_files += [cfg_path, cfg.results]
	f.open(cfg_path, File.WRITE)
	f.store_string(to_json(cfg))
	f.close()
	pid = OS.execute(OS.get_executable_path(), ["--no-window", "--enemyai-child=" + cfg_path], false)
	_overlay = preload("res://EnemyAI/PreOverlay.gd").new()
	add_child(_overlay)
	_ev({"ev": "stream_spawn", "pid": pid})

# Esc -> menu (Global.reload) ou fechar o jogo: mata o filho e limpa os temporarios.
func _exit_tree():
	if pid > 0 and not _done:
		OS.kill(pid)
	var d = Directory.new()
	for f in _tmp_files:
		d.remove(f)

func _read():
	var f = File.new()
	if not f.file_exists(path):
		return null
	# ponytail: le sempre (arquivo de poucos KB a cada 0.2 s); get_modified_time
	# tem resolucao de 1 s e o filho grava a cada 250 ms.
	if f.open(path, File.READ) != OK:
		return null
	var rec = f.get_var()
	f.close()
	return rec if rec is Dictionary else null

func _physics_process(delta):
	if _playing:
		_hold()
	if _dead:
		return
	var now = OS.get_ticks_msec()
	# teste em lote: mata o filho no meio (opts.test_kill_child_ms)
	if not _test_killed and opts.has("test_kill_child_ms") and now - _t0 > int(opts.test_kill_child_ms):
		_test_killed = true
		OS.kill(pid)
		_ev({"ev": "stream_test_kill", "safe": _safe})
	# teste em lote: sai pro menu / fecha o jogo no meio (opts.test_quit_ms, test_quit_how)
	if opts.has("test_quit_ms") and now - _t0 > int(opts.test_quit_ms):
		_ev({"ev": "stream_test_quit", "how": opts.get("test_quit_how", "menu"), "safe": _safe, "playing": _playing})
		opts.erase("test_quit_ms")
		if opts.get("test_quit_how", "menu") == "menu":
			get_tree().create_timer(15.0).connect("timeout", get_tree(), "quit")
			Global.reload()
		else:
			get_tree().quit()
		return
	var gone = now - _last_progress > 1000 and OS.has_method("is_process_running") and not OS.call("is_process_running", pid)
	if not _done and (gone or now - _last_progress > (STALL_MS if _reads > 0 else BOOT_MS)):
		_give_up()
		return
	_acc += delta
	if _acc < 0.2:
		return
	_acc = 0.0
	var rec = _read()
	if rec == null:
		_fails += 1
		return
	_reads += 1
	if rec.tick != _safe or rec.done:
		_last_progress = OS.get_ticks_msec()
	if OS.get_ticks_msec() - _last_poll_ev > 5000:
		_last_poll_ev = OS.get_ticks_msec()
		_ev({"ev": "stream_poll", "tick": rec.tick, "done": rec.done, "reads": _reads, "fails": _fails, "playing": _playing, "child_ms": rec.ms})
	_safe = rec.tick
	_done = rec.done
	if _done:
		rec.frames["finished"] = true
	ReplayManager.frames = rec.frames
	var lost = max(1.0 - float(rec.hp[0]) / rec.max[0], 1.0 - float(rec.hp[1]) / rec.max[1])
	_lost = lost
	_samples.append([OS.get_ticks_msec(), rec.tick])
	if not _playing:
		_feed_overlay(rec, lost)
		if _done or (lost >= MIN_LOST and _ahead_ok(rec.tick, lost, 0)):
			_play(rec.tick, lost)
	else:
		var g = _game()
		if g != null and not _done:
			g.max_replay_tick = max(g.get_max_replay_tick(), _safe)

# Calculo termina antes do replay (que esta em `played`) alcancar? Taxa = ultimos
# ~2 s: personagem de mod fica mais lento no fim da luta (Sans: 35 -> 6 ticks/s,
# §63c), a media longa promete demais. Vale pro inicio e pra soltar uma pausa.
func _ahead_ok(tick, lost, played):
	if _samples.size() < 3 or lost <= 0.0:
		return false
	var a = _samples[max(0, _samples.size() - 10)]
	var b = _samples.back()
	if b[0] <= a[0] or b[1] <= a[1]:
		return false
	var rate = float(b[1] - a[1]) / ((b[0] - a[0]) / 1000.0)
	# menor entre recente e media longa: recente sozinha comeca cedo demais no
	# vanilla (pico no inicio -> 7/25 pausas), longa sozinha promete demais no Sans.
	var a0 = _samples[0]
	if b[0] > a0[0] and b[1] > a0[1]:
		rate = min(rate, float(b[1] - a0[1]) / ((b[0] - a0[0]) / 1000.0))
	var total = max(tick / lost, tick + 1)
	var compute_left = (total - tick) / rate
	return compute_left * MARGIN <= (total - played) / PLAY_TICKS_PER_S

func _feed_overlay(rec, lost):
	for p in [1, 2]:
		var ticks = rec.frames[p].keys()
		ticks.sort()
		for t in ticks:
			if not _seen[p].has(t):
				_seen[p][t] = true
				var a = rec.frames[p][t].get("action", "")
				if a != "Continue":
					_overlay.add_action(p, a)
	_overlay._bar.value = clamp(lost * 100.0, 0, 99)

func _play(tick, lost):
	_playing = true
	_ev({"ev": "stream_play", "tick": tick, "lost": lost, "done": _done, "wait_ms": OS.get_ticks_msec() - _t0})
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	Global.frame_advance = false
	Global.set_meta("ai_pre_replay", true)
	var d = md.duplicate(true)
	d["replay"] = true
	ReplayManager.playback = true
	get_parent()._on_match_ready(d)

func _give_up():
	_dead = true
	OS.kill(pid)
	_ev({"ev": "stream_dead", "safe": _safe, "has_is_running": OS.has_method("is_process_running"), "playing": _playing, "reads": _reads})
	Global.frame_advance = false
	if not _playing:
		if _reads == 0:
			ReplayManager.init()
		_play(_safe, _lost)

func _game():
	var g = get_parent().get("game")
	return g if g != null and is_instance_valid(g) and g.game_started else null

# Replay alcancou o calculo: segura ate o arquivo andar.
func _hold():
	var g = _game()
	if g == null:
		return
	var starving = not _done and not _dead and (g.current_tick >= _safe - 2 or (_hold_since >= 0 and
		(g.current_tick >= _safe - REFILL_TICKS or not _ahead_ok(_safe, _lost, g.current_tick))))
	if starving and _hold_since < 0:
		_hold_since = OS.get_ticks_msec()
		_holds += 1
	elif not starving and _hold_since >= 0:
		_hold_ms += OS.get_ticks_msec() - _hold_since
		_hold_since = -1
	Global.frame_advance = starving

func replay_ended():
	Global.frame_advance = false
	var d = Directory.new()
	for f in _tmp_files:
		d.remove(f)
	_ev({"ev": "stream_end", "holds": _holds, "hold_ms": _hold_ms, "child_tick": _safe, "done": _done, "dead": _dead})

func _ev(rec):
	var g = get_parent().get("game")
	if g != null and is_instance_valid(g) and g.has_method("_ai_batch_ev"):
		g._ai_batch_ev(rec)
