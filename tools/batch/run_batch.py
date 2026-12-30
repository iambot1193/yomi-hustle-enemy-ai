"""Rodador em lote do EnemyAI (ESTADO_ATUAL §48-49).

    python tools\\batch\\run_batch.py [fila.json] [--jobs 4] [--procdump retry|always|never]

Fila: {"matches": [{"p1": "Ninja", "p2": "Cowboy"}, ...], "repeat": 1}.
Uma partida por processo (o mod fecha o jogo no fim, build 54+), --jobs delas ao
mesmo tempo. Para cada uma: abre o exe pelo procdump (dump em crash), vigia o
arquivo de eventos ao vivo, mata por travamento, e classifica ok / crash / hang /
boot_hang / timeout. Crash = processo morreu sem linha de resultado. O par
(personagem, golpe) que estava em inflight_*.txt vai pra lista negra depois de
MAX_ATTEMPTS crashes.

Saida em tools/batch/out/<run>/<match_id>/: events.jsonl, result.jsonl,
batch.json, inflight_*.txt, luta.replay (a luta ate o ultimo envio); em <run>/:
incidents.jsonl, summary.json. Crash: a luta e tocada de novo sem IA em <run>-replay/.
Dumps em crashdumps/<run>_<match_id>/. Lista negra persistente:
tools/batch/out/blacklist.json. Linhas "INCIDENT ..." e "BATCH DONE ..." no
stdout servem pro Monitor.
"""
import argparse
import ctypes
import glob
import json
import math
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor, as_completed

ROOT = r"D:\dev\yomi hustle"
STEAM_GAME = r"D:\Steam\steamapps\common\YourOnlyMoveIsHUSTLE"
GAME_DIR = os.environ.get("YOMI_GAME_DIR", STEAM_GAME)  # copia do jogo com outro build: testa sem tocar no instalado
EXE = os.path.join(GAME_DIR, "YourOnlyMoveIsHUSTLE.exe")
EXE_NAME = "YourOnlyMoveIsHUSTLE.exe"
MODDED_JSON = os.path.join(os.environ.get("APPDATA", ""), "YourOnlyMoveIsHUSTLE", "modded.json")
PROCDUMP = os.path.join(ROOT, "crashdumps", "tools", "procdump64.exe")
DUMP_DIR = os.path.join(ROOT, "crashdumps")
GDSTACK = os.path.join(ROOT, "tools", "dump", "dump_gdstack.py")
OUT = os.path.join(ROOT, "tools", "batch", "out")
BLACKLIST = os.path.join(OUT, "blacklist.json")

BOOT_TIMEOUT_S = 120    # sem match_start
IDLE_TIMEOUT_S = 180    # partida rolando sem evento novo (decisao mais lenta medida: 11 s)
MATCH_TIMEOUT_S = 3600  # 1-2 do §48 levou 1420 s sozinha; em paralelo a CPU e dividida
MAX_ATTEMPTS = 2        # tentativas por confronto; o mesmo culpado 2x vai pra lista negra
KEEP_DUMPS = 2          # mesmo numero do deploy.ps1 (~1.6 GB cada)
POLL_S = 2
LAUNCH_GAP_S = 15
# Medido em 2026-12-23 com 41 mods: pico de 1,9 GB de RAM na abertura (depois run_one devolve a sobra) e 2,6 GB reservados.
GAME_RAM_MB, GAME_COMMIT_MB = 1900, 3000
VANILLA = {"Cowboy", "Ninja", "Robot", "Wizard", "Mutant"}
# Sempre livre pro resto do PC. RAM: com 1300 e outro jogo aberto sobrou 1 GB e o lote foi morto (§98). Commit pede menos:
# acima de 90% do limite o Windows cresce o pagefile sozinho, e a conta passa a ver mais vaga.
SPARE_RAM_MB, SPARE_COMMIT_MB = 3500, 2000
PROCDUMP_POLICY = "retry"


# --- regras puras (testadas em tools/tests/test_run_batch.py) ----------------

def classify(result_found, kill_reason):
    """kill_reason: None se o processo saiu sozinho."""
    if result_found:
        return "ok"
    return kill_reason or "crash"


def watchdog(elapsed, started, idle):
    """Motivo pra matar o processo agora, ou None."""
    if elapsed > MATCH_TIMEOUT_S:
        return "timeout"
    if not started and elapsed > BOOT_TIMEOUT_S:
        return "boot_hang"
    if started and idle > IDLE_TIMEOUT_S:
        return "hang"
    return None


def record_culprit(bl, culprit):
    """Conta crash por culpado; entra na lista com MAX_ATTEMPTS. Devolve True se entrou agora."""
    if not culprit:
        return False
    counts = bl.setdefault("counts", {})
    counts[culprit] = counts.get(culprit, 0) + 1
    lst = bl.setdefault("list", [])
    if counts[culprit] >= MAX_ATTEMPTS and culprit not in lst:
        lst.append(culprit)
        return True
    return False


def median(xs):
    xs = sorted(xs)
    if not xs:
        return None
    n = len(xs)
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


def match_metrics(decision_ms, result, decision_w=None):
    """Medidas comparaveis entre partidas de tamanho diferente (§49.5): s/tick e ms por decisao.
    decision_w (build 57+): relogio no inicio de cada decisao -> outside_s = tempo entre a 1a e a
    ultima decisao que NAO foi IA pensando (reproducao, previa ghost, UI)."""
    m = {"decisions": len(decision_ms), "decision_ms_med": median(decision_ms),
         "think_s": round(sum(decision_ms) / 1000.0, 1)}
    if decision_w and len(decision_w) == len(decision_ms) and len(decision_w) > 1:
        span = (decision_w[-1] - decision_w[0]) / 1000.0
        m["outside_s"] = round(span - sum(decision_ms[:-1]) / 1000.0, 1)
    if result and result.get("tick"):
        m["s_per_tick"] = round(result["match_s"] / result["tick"], 3)
        m["think_pct"] = round(100.0 * m["think_s"] / result["match_s"])
    return m


def by_variant(runs):
    """Agrupa as partidas ok por variante: n e mediana de cada medida."""
    groups = {}
    for r in runs:
        if r["outcome"] == "ok":
            groups.setdefault(r.get("variant", "base"), []).append(r.get("metrics", {}))
    out = {}
    for v, ms in groups.items():
        out[v] = {"n": len(ms)}
        for k in ("s_per_tick", "decision_ms_med", "think_pct", "outside_s", "resync_pct", "ms_per_sim"):
            out[v][k] = median([x[k] for x in ms if x.get(k) is not None])
    return out


def want_procdump(m, attempt, policy):
    """§49.6: procdump custa ~2x por tick (A/B 0,543 x 0,266 s/tick). Politica padrao "retry":
    1a tentativa sem, a partir da 2a (que so existe depois de crash/trava) com -- o crash que se
    repete deixa dump. "always"/"never" forcam. Campo "procdump" na fila manda sobre tudo."""
    if "procdump" in m:
        return bool(m["procdump"])
    if policy == "always":
        return True
    if policy == "never":
        return False
    return attempt >= 2


# Campos da fila que sao do rodador; o resto vai pro mod em batch.json "opts".
QUEUE_KEYS = ("p1", "p2", "variant", "procdump", "pair", "holder")


# --- SPRT por pares (§77, Fase 1.2 de docs/PLANO_FORCA_2026-12-05.md) ---------
# Par = 2 partidas com o mesmo "pair" na fila: mesmo confronto e mesma semente,
# a opcao testada no assento "holder" de cada uma (lados trocados). Com o modo
# vclock a partida e reproduzivel, entao par sem efeito da 0.5 exato e o
# desnivel do confronto cancela. GSPRT com aproximacao normal, como o fishtest.

def holder_won(rec):
    w = (rec.get("result") or {}).get("winner")
    if w not in (1, 2):  # empate (KO duplo): meio ponto, como no fishtest
        return 0.5
    return 1.0 if w == rec.get("holder") else 0.0


def pair_scores(recs):
    """Media de vitorias do holder por par completo (as 2 partidas ok)."""
    by = {}
    for r in recs:
        if r.get("outcome") == "ok" and r.get("pair") is not None and r.get("holder"):
            by.setdefault(str(r["pair"]), []).append(holder_won(r))
    return [sum(v) / len(v) for _, v in sorted(by.items()) if len(v) == 2]


def sprt_llr(scores, p0, p1, var_floor=0.01):
    n = len(scores)
    if n == 0:
        return 0.0
    mean = sum(scores) / n
    var = max(var_floor, sum((s - mean) ** 2 for s in scores) / n)
    return n * (p1 - p0) * (2 * mean - p0 - p1) / (2 * var)


def sprt_decide(scores, cfg):
    """'H1' (a opcao ganha >= p1), 'H0' (nao passa de p0) ou None (continua)."""
    if len(scores) < cfg.get("min_pairs", 10):
        return None
    a, b = cfg.get("alpha", 0.05), cfg.get("beta", 0.05)
    llr = sprt_llr(scores, cfg.get("p0", 0.5), cfg.get("p1", 0.6))
    if llr >= math.log((1 - b) / a):
        return "H1"
    if llr <= math.log(b / (1 - a)):
        return "H0"
    return None


def _engine_ok(want, tag):
    return tag in (want, "sim-" + want)


def check_events(lines, m):
    """Checagens automaticas por partida (§77): config efetiva x pedida (evento cfg),
    menu congelado (§60: poucas assinaturas mh) e fracao de decisoes no teto do
    prazo virtual. Devolve (avisos, vhit ou None)."""
    warn, cfg = [], {}
    mh, nd, vhit = {1: set(), 2: set()}, {1: 0, 2: 0}, [0, 0]
    for line in lines:
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("ev") == "cfg":
            cfg[e.get("seat")] = e
        elif e.get("ev") == "decision" and e.get("seat") in mh:
            s = e["seat"]
            nd[s] += 1
            if e.get("mh") is not None:
                mh[s].add(e["mh"])
            if e.get("vms") is not None:
                vhit[1] += 1
                if e["vms"] >= (cfg.get(s) or {}).get("max_ms", 10 ** 9):
                    vhit[0] += 1
    if m.get("duo") and 3 not in cfg:
        warn.append("2V2 NAO RODOU: sem assento 3 (build instalado nao e o da branch?)")
    for s in (1, 2):
        want, c = m.get("seat%d" % s) or {}, cfg.get(s)
        if c is None:
            warn.append("seat%d sem evento cfg" % s)
            continue
        if want.get("engine") and not _engine_ok(want["engine"], c.get("engine", "")):
            warn.append("seat%d motor %s != pedido %s" % (s, c.get("engine"), want["engine"]))
        if "difficulty" in want and want.get("engine") != "show" and c.get("difficulty") != want["difficulty"]:
            warn.append("seat%d dificuldade %s != %s" % (s, c.get("difficulty"), want["difficulty"]))
        if "max_ms" in want and c.get("max_ms") != want["max_ms"]:
            warn.append("seat%d max_ms %s != %s" % (s, c.get("max_ms"), want["max_ms"]))
        for k, v in (want.get("w") or {}).items():
            got = (c.get("score") or {}).get(k)
            if got is None or abs(float(got) - float(v)) > 1e-6:
                warn.append("seat%d peso %s=%s != %s" % (s, k, got, v))
        if bool(m.get("vclock", False)) != bool(c.get("vclock", False)):
            warn.append("seat%d vclock %s != %s" % (s, c.get("vclock"), m.get("vclock", False)))
        if m.get("seed") is not None and c.get("seed") != m["seed"]:
            warn.append("seat%d semente %s != %s" % (s, c.get("seed"), m["seed"]))
        if mh[s] and nd[s] >= 30 and len(mh[s]) <= 3:
            warn.append("seat%d menu congelado? %d assinaturas em %d decisoes" % (s, len(mh[s]), nd[s]))
    return warn, (round(vhit[0] / float(vhit[1]), 3) if vhit[1] else None)


def culprit_from_inflight(texts):
    """inflight = 'res://X.tscn|Golpe|vs Oponente'; a chave da lista negra sao os 2 primeiros campos."""
    for t in texts:
        t = t.strip()
        if t:
            parts = t.split("|")
            if len(parts) >= 2:
                return parts[0] + "|" + parts[1], t
    return None, None


# --- IO -----------------------------------------------------------------------

def read_json(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


def append_jsonl(path, rec):
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")


def result_for(results_path, match_id):
    try:
        with open(results_path, encoding="utf-8") as f:
            for line in f:
                rec = json.loads(line)
                if rec.get("match_id") == match_id:
                    return rec
    except (OSError, ValueError):
        pass
    return None


def tail(path, n):
    try:
        with open(path, encoding="utf-8") as f:
            return [l.rstrip() for l in f.readlines()[-n:]]
    except OSError:
        return []


def game_running():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq " + EXE_NAME, "/NH"],
                         capture_output=True, text=True).stdout
    return EXE_NAME.lower() in out.lower()


def kill_tree(pid):
    # /T derruba o procdump E o jogo que ele abriu (filho dele) -- so desta partida
    subprocess.run(["taskkill", "/F", "/T", "/PID", str(pid)], capture_output=True)


def all_dumps():
    return glob.glob(os.path.join(DUMP_DIR, "**", "*.dmp"), recursive=True)


def prune_dumps():
    old = sorted(all_dumps(), key=os.path.getmtime, reverse=True)[KEEP_DUMPS:]
    for d in old:
        try:
            os.remove(d)
        except OSError:
            pass


def gdstack(dmp):
    try:
        r = subprocess.run([sys.executable, GDSTACK, dmp], capture_output=True,
                           text=True, timeout=300)
        return (r.stdout + r.stderr).strip().splitlines()[:20]
    except (subprocess.TimeoutExpired, OSError) as e:
        return ["gdstack falhou: " + str(e)]


# --- paralelo -----------------------------------------------------------------
# Estado compartilhado entre as partidas.
_bl_lock = threading.Lock()     # blacklist.json + incidents.jsonl
_dump_lock = threading.Lock()   # gdstack + poda: a poda de uma partida nao apaga o dump que outra le
_print_lock = threading.Lock()
_launch_lock = threading.Lock()
_launches = [0.0]


def say(*a):
    with _print_lock:
        print(*a, flush=True)


def free_slots():
    """Quantos jogos ainda cabem, pelo que aperta primeiro: RAM ou commit."""
    s = (ctypes.c_ulonglong * 8)(64)  # MEMORYSTATUSEX: tamanho, RAM total e livre, commit total e livre...
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(s))
    return min(((s[2] >> 20) - SPARE_RAM_MB) / GAME_RAM_MB, ((s[4] >> 20) - SPARE_COMMIT_MB) / GAME_COMMIT_MB)


def ram_ok(slots, ages):
    """Cabe mais um jogo? ages = segundos desde cada abertura; a RAM do que abriu ha pouco
    ainda nao aparece na conta, entao ele ocupa uma vaga."""
    return slots - sum(1 for t in ages if t < 25) >= 1


def mods_on():
    """Portao de crash do ModLoader (jogo de 2026-12-08): abertura que nao termina o boot deixa lastLaunchOk false,
    e a proxima abre SEM mods e grava modsEnabled false: lote inteiro em boot_hang (§87) e, pior, o usuario sem mods.
    O jogo le o arquivo no 1o segundo e grava false logo depois: chamado tambem durante o boot, matar o lote nao
    deixa a marca pra tras (§98)."""
    ok = {"modsEnabled": True, "lastLaunchOk": True}
    if read_json(MODDED_JSON, None) != ok:
        try:
            write_json(MODDED_JSON, ok)
        except OSError:
            pass  # o jogo esta gravando agora: a proxima volta do run_one conserta


def light_profile():
    """Fila so com personagem do jogo: perfil (%APPDATA%) proprio do lote, com todo mod da Workshop desligado (um deles troca
    o Wizard e pesa 1,1 GB por jogo). O perfil do usuario (modded.json, logs, replays) nem e tocado."""
    global MODDED_JSON, GAME_RAM_MB, GAME_COMMIT_MB
    off = []
    for p in glob.glob(os.path.join(STEAM_GAME, "..", "..", "workshop", "content", "2212330", "*", "*.zip")):
        with zipfile.ZipFile(p) as z:
            for n in z.namelist():
                if n.endswith("_metadata"):  # regex: o JSON do Godot aceita virgula sobrando, o do Python nao
                    off += re.findall(r'"name"\s*:\s*"([^"]*)"', z.read(n).decode("utf-8", "replace"))
    user = os.path.dirname(MODDED_JSON)
    home = os.path.join(OUT, "perfil", "YourOnlyMoveIsHUSTLE")
    os.makedirs(os.path.join(home, "lists", "mods"), exist_ok=True)
    for n in ("playerdata.json", "render_compat.cfg"):  # opcoes do jogo, e o teste de video ja feito
        if os.path.exists(os.path.join(user, n)):
            shutil.copy(os.path.join(user, n), home)
    write_json(os.path.join(home, "lists", "mods", "_current_state.ymhlist"), {"data": {"inactive": off}})
    os.environ["APPDATA"] = os.path.dirname(home)
    MODDED_JSON = os.path.join(home, "modded.json")
    GAME_RAM_MB, GAME_COMMIT_MB = 700, 1500  # medido: pico de 605 e 1342


def launch_gate():
    # ponytail: aberturas espacadas por LAUNCH_GAP_S fixo -- N jogos subindo no mesmo
    # segundo disputam disco no boot e rotacionam o godot.log juntos. Medir se vale menos.
    with _launch_lock:
        wait = _launches[-1] + LAUNCH_GAP_S - time.time()
        if wait > 0:
            time.sleep(wait)
        i = 0
        while not ram_ok(free_slots(), [time.time() - t for t in _launches]):  # espera o quanto for: nunca abre sem folga
            if i % 200 == 0:
                say("RAM: cabem %.1f jogos, esperando liberar" % free_slots())
            i += 1
            time.sleep(3)
        _launches.append(time.time())
        mods_on()


def run_one(run_dir, m, match_id, bl, attempt=1):
    # uma pasta por partida: eventos, diario, resultado, config e dump nao se cruzam
    d = os.path.join(run_dir, match_id)
    os.makedirs(d)
    dump_dir = os.path.join(DUMP_DIR, os.path.basename(run_dir) + "_" + match_id)
    os.makedirs(dump_dir)
    events = os.path.join(d, "events.jsonl")
    results = os.path.join(d, "result.jsonl")
    cfg_path = os.path.join(d, "batch.json")
    with _bl_lock:
        blist = list(bl.get("list", []))
    write_json(cfg_path, {
        "p1": m["p1"], "p2": m["p2"], "match_id": match_id,
        "results": results.replace("\\", "/"), "events": events.replace("\\", "/"),
        "journal_dir": d.replace("\\", "/"), "blacklist": blist,
        "variant": m.get("variant", "base"),
        "opts": {k: v for k, v in m.items() if k not in QUEUE_KEYS},
    })
    # _NO_DEBUG_HEAP: sem isto o jogo aberto pelo procdump usa o heap de depuracao e fica varias vezes mais lento
    env = dict(os.environ, _NO_DEBUG_HEAP="1", YOMI_BATCH=cfg_path, YOMI_DEV_DIR=os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/"))
    use_pd = want_procdump(m, attempt, PROCDUMP_POLICY)
    if use_pd and os.path.exists(PROCDUMP):
        cmd = [PROCDUMP, "-accepteula", "-ma", "-e", "-x", dump_dir, EXE]
    else:
        cmd = [EXE]
    launch_gate()
    proc = subprocess.Popen(cmd, cwd=GAME_DIR, env=env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    t0 = time.time()
    kill_reason = None
    low = False
    # procdump -x espera o jogo terminar, entao poll() do procdump = vida do jogo
    while proc.poll() is None:
        elapsed = time.time() - t0
        started = os.path.exists(events)
        if not started:
            mods_on()
        elif not low:  # quem usa o PC vem antes; so agora porque o jogo sobe a propria prioridade ao abrir
            low = True
            h = ctypes.c_void_p(int(proc._handle))
            ctypes.windll.kernel32.SetPriorityClass(h, subprocess.BELOW_NORMAL_PRIORITY_CLASS)
            # devolve a RAM que so a abertura usou: a luta roda igual com 0,1 a 0,4 GB
            ctypes.windll.kernel32.SetProcessWorkingSetSize(h, ctypes.c_size_t(-1), ctypes.c_size_t(-1))
        idle = time.time() - os.path.getmtime(events) if started else 0
        # com procdump o jogo abre ~2x mais devagar
        kill_reason = watchdog(elapsed if started or not use_pd else elapsed / 2, started, idle)
        if kill_reason:
            kill_tree(proc.pid)
            proc.wait(timeout=60)
            break
        time.sleep(POLL_S)
    res = result_for(results, match_id)
    outcome = classify(res is not None, kill_reason)
    decision_ms, decision_w, resync = [], [], [0, 0]
    ev_lines = tail(events, 100000)
    for line in ev_lines:
        if '"decision"' in line:
            try:
                e = json.loads(line)
                decision_ms.append(e["ms"])
                if "w" in e:
                    decision_w.append(e["w"])
                resync[0] += e.get("resync_ms", 0)
                resync[1] += e.get("sims", 0)
            except (ValueError, KeyError):
                pass
    rec = {"match_id": match_id, "p1": m["p1"], "p2": m["p2"], "outcome": outcome,
           "variant": m.get("variant", "base"), "pair": m.get("pair"), "holder": m.get("holder"),
           "procdump": use_pd,
           # separa crash (0xc0000005) de jogo encerrado por fora (0x1); com procdump o codigo e o dele
           "exit": hex(proc.returncode & 0xFFFFFFFF),
           "wall_s": round(time.time() - t0, 1), "result": res,
           "metrics": match_metrics(decision_ms, res, decision_w)}
    if outcome == "ok":
        rec["checks"], rec["metrics"]["vhit"] = check_events(ev_lines, m)
        for w in rec["checks"]:
            say("CHECK", match_id, m["p1"], "x", m["p2"], w)
    if resync[1]:
        # teste 2: fracao da IA que e copia do ghost, e custo medio de cada simulacao
        rec["metrics"]["resync_pct"] = round(100.0 * resync[0] / max(sum(decision_ms), 1))
        rec["metrics"]["ms_per_sim"] = round(sum(decision_ms) / float(resync[1]), 1)
    if outcome != "ok" and m["p1"] != "?":  # "?" = sweep.py perguntando a lista de personagens
        texts = [open(f, encoding="utf-8").read() for f in glob.glob(os.path.join(d, "inflight_*.txt"))]
        culprit, raw = culprit_from_inflight(texts)
        new = sorted(glob.glob(os.path.join(dump_dir, "*.dmp")), key=os.path.getmtime)
        with _dump_lock:
            stack = gdstack(new[-1]) if new else []
        rec.update({"culprit": culprit, "inflight": raw, "dump": new[-1] if new else None,
                    "gdstack": stack, "last_events": tail(events, 10)})
        luta = os.path.join(d, "luta.replay")
        if outcome == "crash" and "replay" not in m and os.path.exists(luta):
            # toca a mesma luta sem IA, com dump: morreu de novo = defeito do personagem ("mod");
            # chegou ao fim = morreu numa simulacao, da IA ou da previa do jogo ("sim")
            again = run_one(run_dir + "-replay", {"p1": m["p1"], "p2": m["p2"], "variant": "replay",
                            "replay": luta.replace("\\", "/"), "procdump": True}, match_id, bl)
            rec["culpa"] = {"crash": "mod", "ok": "sim"}.get(again["outcome"], "?")
            rec["gdstack"] = again.get("gdstack") or stack
        with _bl_lock:
            rec["blacklisted_now"] = record_culprit(bl, culprit)
            write_json(BLACKLIST, bl)
            append_jsonl(os.path.join(run_dir, "incidents.jsonl"), rec)
        say("INCIDENT", match_id, m["p1"], "x", m["p2"], outcome, rec["exit"], "culpado:", culprit, "culpa:", rec.get("culpa"),
            "| lista negra" if rec["blacklisted_now"] else "")
    with _dump_lock:
        prune_dumps()
    if not os.listdir(dump_dir):
        os.rmdir(dump_dir)
    return rec


def run_matchup(run_dir, m, n, bl):
    recs = []
    for attempt in range(1, MAX_ATTEMPTS + 1):
        rec = run_one(run_dir, m, "%d-%d" % (n, attempt), bl, attempt)
        recs.append(rec)
        say(rec["match_id"], rec["variant"], m["p1"], "x", m["p2"], rec["outcome"], rec["wall_s"], "s",
            "| s/tick", rec["metrics"].get("s_per_tick"), "ms/decisao", rec["metrics"].get("decision_ms_med"))
        if rec["outcome"] == "ok":
            break
    return recs


def main():
    global PROCDUMP_POLICY
    ap = argparse.ArgumentParser()
    ap.add_argument("queue", nargs="?", default=os.path.join(ROOT, "tools", "batch", "queues", "queue.json"))
    ap.add_argument("--jobs", type=int, default=4, help="partidas ao mesmo tempo (6 sem perda de CPU, mas o lote de 6 morreu por falta de RAM, §49.9)")
    ap.add_argument("--procdump", choices=["retry", "always", "never"], default="retry",
                    help="retry = so na 2a tentativa (padrao, §49.6)")
    ap.add_argument("--concurrent", action="store_true",
                    help="permite rodar com outro lote aberto (cada partida ja e isolada por PID e pasta)")
    args = ap.parse_args()
    PROCDUMP_POLICY = args.procdump
    queue = read_json(args.queue, None)
    if not queue or not queue.get("matches"):
        sys.exit("fila vazia ou invalida")
    if game_running() and not args.concurrent:
        sys.exit("jogo ja aberto -- feche antes de rodar o lote")
    run_dir = os.path.join(OUT, time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(run_dir)
    bl = read_json(BLACKLIST, {"counts": {}, "list": []})
    work = [m for _ in range(queue.get("repeat", 1)) for m in queue["matches"]]
    say("BATCH START", run_dir, len(work), "confrontos,", args.jobs, "em paralelo, procdump", PROCDUMP_POLICY)
    if {m[p] for m in work for p in ("p1", "p2")} <= VANILLA:
        light_profile()
        say("PERFIL leve: mods da Workshop desligados")
    # §77: lista negra = golpe que nunca e simulado. Ja escondeu o Brandish por
    # semanas (§64) -- sempre impressa e gravada no resumo.
    say("BLACKLIST", json.dumps(bl.get("list", [])),
        "<- ATENCAO: golpes fora da simulacao" if bl.get("list") else "")
    sprt_cfg = queue.get("sprt")
    stop = threading.Event()
    sum_lock = threading.Lock()
    summary, state = [], {"sprt": None}

    def job(nm):
        if stop.is_set():
            return []
        return run_matchup(run_dir, nm[1], nm[0], bl)

    def write_summary():
        # a cada partida: lote interrompido tambem deixa resumo
        counts = {}
        for r in summary:
            counts[r["outcome"]] = counts.get(r["outcome"], 0) + 1
        out = {"jobs": args.jobs, "procdump": PROCDUMP_POLICY, "counts": counts,
               "variants": by_variant(summary), "blacklist": bl.get("list", []),
               "sprt_cfg": sprt_cfg, "sprt": state["sprt"], "runs": summary}
        if sprt_cfg:
            sc = pair_scores(summary)
            out["pairs"] = {"n": len(sc), "mean": round(sum(sc) / len(sc), 3) if sc else None,
                            "llr": round(sprt_llr(sc, sprt_cfg.get("p0", 0.5), sprt_cfg.get("p1", 0.6)), 3)}
        write_json(os.path.join(run_dir, "summary.json"), out)
        return out

    with ThreadPoolExecutor(max_workers=args.jobs) as ex:
        for f in as_completed([ex.submit(job, nm) for nm in enumerate(work, 1)]):
            with sum_lock:
                summary.extend(f.result())
                if sprt_cfg and state["sprt"] is None:
                    state["sprt"] = sprt_decide(pair_scores(summary), sprt_cfg)
                    if state["sprt"]:
                        stop.set()
                        say("SPRT", state["sprt"], "-- parando de abrir partidas novas")
                out = write_summary()
    for v, s in sorted(out["variants"].items()):
        say("VARIANT", v, json.dumps(s))
    if sprt_cfg:
        say("PAIRS", json.dumps(out.get("pairs")), "SPRT", state["sprt"])
    sys.path.insert(0, os.path.join(ROOT, "tools", "analysis"))
    import loop_report
    loops = loop_report.report(run_dir)
    for r in loops:
        if r["kind"] == "SUSPEITO":
            say("LOOP luta", r["match"], "assento", r["seat"], "ticks", r["ticks"], "%dx" % r["n"], " > ".join(r["cycle"]), "alvo", r["foe"], "distancia", r["dx"])
    say("BATCH DONE", run_dir, json.dumps(out["counts"]))


if __name__ == "__main__":
    main()
