"""Regras do rodador em lote (tools/batch/run_batch.py): classificacao, watchdog,
lista negra. python tools/tests/test_run_batch.py"""
import json
import os
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "batch"))
import run_batch as rb

# saiu com resultado = ok, mesmo que algo tenha marcado kill
assert rb.classify(True, None) == "ok"
# saiu sozinho sem resultado = crash; matamos = o motivo
assert rb.classify(False, None) == "crash"
assert rb.classify(False, "hang") == "hang"

assert rb.watchdog(10, False, 0) is None
assert rb.watchdog(rb.BOOT_TIMEOUT_S + 1, False, 0) == "boot_hang"
assert rb.watchdog(500, True, 5) is None
assert rb.watchdog(500, True, rb.IDLE_TIMEOUT_S + 1) == "hang"
assert rb.watchdog(rb.MATCH_TIMEOUT_S + 1, True, 0) == "timeout"

# RAM: cabe mais um jogo so com folga; o que abriu ha pouco ainda nao gastou o dele
assert rb.ram_ok(1, []) and not rb.ram_ok(0.9, [])
assert not rb.ram_ok(1, [5]) and rb.ram_ok(1, [60]) and rb.ram_ok(2, [5])
assert rb.SPARE_RAM_MB >= 3000, "o usuario usa o PC durante o lote"
assert -5 < rb.free_slots() < 1000

# marca de abertura interrompida nunca fica pra tras: o jogo do usuario abriria sem mods
with tempfile.TemporaryDirectory() as d:
    rb.MODDED_JSON = os.path.join(d, "modded.json")
    for left in ('{"modsEnabled": true, "lastLaunchOk": false}', '{"modsEnabled": false, "lastLaunchOk": true}', "", None):
        if left is not None:
            with open(rb.MODDED_JSON, "w") as f:
                f.write(left)
        rb.mods_on()
        assert rb.read_json(rb.MODDED_JSON, None) == {"modsEnabled": True, "lastLaunchOk": True}, left
        os.remove(rb.MODDED_JSON)

# perfil leve: mod com virgula sobrando no _metadata (o Godot aceita) tambem e desligado; o perfil do usuario nao e tocado
with tempfile.TemporaryDirectory() as d:
    appdata, rb.GAME_DIR, rb.OUT = os.environ["APPDATA"], d + "/common/jogo", d + "/out"
    rb.MODDED_JSON = d + "/user/modded.json"
    for p in (rb.GAME_DIR, d + "/workshop/content/2212330/1", d + "/user"):
        os.makedirs(p)
    with zipfile.ZipFile(d + "/workshop/content/2212330/1/a.zip", "w") as z:
        z.writestr("A/_metadata", '{"name": "Pesado", "friendly_name": "Outro", "requires": [""],}')
    rb.light_profile()
    home = os.path.join(os.environ["APPDATA"], "YourOnlyMoveIsHUSTLE")
    assert rb.read_json(home + "/lists/mods/_current_state.ymhlist", None) == {"data": {"inactive": ["Pesado"]}}
    assert os.path.dirname(rb.MODDED_JSON) == home and os.listdir(d + "/user") == []
    os.environ["APPDATA"] = appdata

key, raw = rb.culprit_from_inflight(["", "res://ninja/Ninja.tscn|Shuriken|vs Continue\n"])
assert key == "res://ninja/Ninja.tscn|Shuriken", key
assert rb.culprit_from_inflight(["", "  "]) == (None, None)

bl = {}
assert rb.record_culprit(bl, None) is False
assert rb.record_culprit(bl, "a|b") is False      # 1o crash: so conta
assert rb.record_culprit(bl, "a|b") is True       # 2o: entra
assert rb.record_culprit(bl, "a|b") is False      # ja estava
assert bl["list"] == ["a|b"] and bl["counts"]["a|b"] == 3

assert rb.median([3, 1, 2]) == 2 and rb.median([1, 2, 3, 4]) == 2.5 and rb.median([]) is None

m = rb.match_metrics([1000, 3000], {"match_s": 100.0, "tick": 200})
assert m == {"decisions": 2, "decision_ms_med": 2000.0, "think_s": 4.0, "s_per_tick": 0.5, "think_pct": 4}, m
# sem resultado (crash): so as medidas de decisao
assert "s_per_tick" not in rb.match_metrics([500], None)

runs = [
    {"outcome": "ok", "variant": "base", "metrics": {"s_per_tick": 0.6, "decision_ms_med": 1500}},
    {"outcome": "ok", "variant": "base", "metrics": {"s_per_tick": 0.4, "decision_ms_med": 1300}},
    {"outcome": "crash", "variant": "base", "metrics": {"s_per_tick": 9.9}},   # fora da media
    {"outcome": "ok", "variant": "sem_procdump", "metrics": {"s_per_tick": 0.2}},
]
v = rb.by_variant(runs)
assert v["base"]["n"] == 2 and v["base"]["s_per_tick"] == 0.5 and v["base"]["decision_ms_med"] == 1400, v
assert v["sem_procdump"] == {"n": 1, "s_per_tick": 0.2, "decision_ms_med": None, "think_pct": None,
                             "outside_s": None, "resync_pct": None, "ms_per_sim": None}, v

# decisoes comecam em 0, 3000 e 7000 ms e duram 1000 cada: das 7 s entre a 1a e a ultima,
# 2 s foram IA (as duas primeiras) e 5 s foram fora dela
m = rb.match_metrics([1000, 1000, 1000], None, [0, 3000, 7000])
assert m["outside_s"] == 5.0, m

w = rb.want_procdump
assert w({}, 1, "retry") is False and w({}, 2, "retry") is True     # so depois de crash
assert w({}, 1, "always") is True and w({}, 2, "never") is False
assert w({"procdump": True}, 1, "never") is True                     # a fila manda
assert w({"procdump": False}, 2, "always") is False

# §77 pares: so par completo (2 ok) conta; placar = media de vitorias do holder
recs = [
    {"outcome": "ok", "pair": 1, "holder": 1, "result": {"winner": 1}},
    {"outcome": "ok", "pair": 1, "holder": 2, "result": {"winner": 1}},   # mesmo vencedor: 0.5
    {"outcome": "ok", "pair": 2, "holder": 1, "result": {"winner": 1}},
    {"outcome": "ok", "pair": 2, "holder": 2, "result": {"winner": 2}},   # holder venceu as 2: 1.0
    {"outcome": "crash", "pair": 3, "holder": 1, "result": None},
    {"outcome": "ok", "pair": 3, "holder": 2, "result": {"winner": 2}},   # par incompleto
    {"outcome": "ok", "result": {"winner": 1}},                           # sem par (coleta)
]
assert rb.pair_scores(recs) == [0.5, 1.0], rb.pair_scores(recs)
assert rb.holder_won({"holder": 1, "result": {"winner": 0}}) == 0.5   # KO duplo = meio ponto
cfg = {"p0": 0.5, "p1": 0.6, "min_pairs": 10}
assert rb.sprt_decide([1.0] * 9, cfg) is None              # antes do minimo nunca decide
assert rb.sprt_decide([1.0] * 10, cfg) == "H1"             # holder sempre ganha
assert rb.sprt_decide([0.5] * 10, cfg) == "H0"             # A/A reproduzivel: tudo 0.5
assert rb.sprt_decide([0.5, 1.0, 0.0, 0.5] * 3, cfg) is None   # media 0.5 com ruido: ainda nao
assert rb.sprt_llr([], 0.5, 0.6) == 0.0

# §77 checagens: config efetiva x pedida, menu congelado, teto do prazo virtual
import json as _j
m = {"seat1": {"engine": "v4", "difficulty": 2, "w": {"X": 2}}, "seat2": {"engine": "v4"},
     "vclock": True, "seed": 7}
ev = [_j.dumps({"ev": "cfg", "seat": 1, "engine": "sim-v4", "difficulty": 2, "max_ms": 1500,
                "vclock": True, "seed": 7, "score": {"X": 2.0}}),
      _j.dumps({"ev": "cfg", "seat": 2, "engine": "sim-v3", "difficulty": 2, "max_ms": 1500,
                "vclock": False, "seed": 7, "score": {}})]
ev += [_j.dumps({"ev": "decision", "seat": 1, "mh": i % 20, "vms": 1600 if i < 10 else 500}) for i in range(40)]
ev += [_j.dumps({"ev": "decision", "seat": 2, "mh": 5}) for _ in range(40)]
warn, vhit = rb.check_events(ev, m)
assert not any(x.startswith("seat1") for x in warn), warn
assert "seat2 motor sim-v3 != pedido v4" in warn and "seat2 vclock False != True" in warn, warn
assert any("seat2 menu congelado" in x for x in warn), warn
assert vhit == 0.25, vhit                      # 10 de 40 decisoes com vms no teto (so o assento 1 tem vms)
warn, _ = rb.check_events([], {"seat1": {}, "seat2": {}})
assert warn == ["seat1 sem evento cfg", "seat2 sem evento cfg"], warn

print("ok")
