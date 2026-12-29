"""Varredura golpe por golpe: qual golpe crasha o jogo quando a IA simula ele.

    python tools/batch/sweep.py [personagem ...] [--new] [--full] [--jobs 5] [--gap 6] [--ticks 60]
        [--only GOLPE ...] [--pos chao25 ...] [--aims] [--copy auto|fast|full] [--all] [--dumps]

Exemplos:
    sweep.py --new --full                      baixou mod novo: kit inteiro de quem nunca foi varrido
    sweep.py                                   todo personagem que o jogo instalado mostra
    sweep.py Diavolo --only AirGrab            reproduz um golpe so
    sweep.py Ninja --pos anti --pos cima       so anti-aereo e pulo (grupo inteiro)
    sweep.py Diavolo --copy fast               A/B: copia de antes do build 115

Um processo por personagem (P1) contra o Ninja. O mod (game.gd _ai_sweep) grava
"sweep" antes de cada golpe; se o processo morre, o ultimo "sweep" sem
"sweep_ok" e o culpado e este script reabre o jogo no golpe seguinte.
Estados e angulos (distancia, altura, lado, parede, P2 bloqueando/atacando/caido) = tabela
_SWEEP_POS do game.gd; miras = as mesmas que a IA simula. Todo crash e repetido sozinho na
partida real: morreu la tambem = bug do personagem ("mod"); so no ghost = copia nossa ("ghost").
Saida: tools/batch/out/sweep-<data>/relatorio.json|md + linhas CRASH no console.
"""
import argparse
import copy
import glob
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_batch as rb

ANALYSIS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "analysis")
MAX_RELAUNCH = 15  # por personagem: mais que isso = algo errado no boot, nao num golpe
GAME_GD = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "EnemyAI", "game.gd")


def positions():
    """{grupo: [rotulo, ...]} lido da tabela _SWEEP_POS do mod"""
    table = re.search(r"const _SWEEP_POS = \{(.*?)\n\}", open(GAME_GD, encoding="utf-8").read(), re.S).group(1)
    return {g: [g + d.strip().lstrip("-") for d in ds.split(",")]
            for g, ds in re.findall(r'"(\w+)": \[[-\d]+, [-\d]+, \[([^\]]+)\]\]', table)}


def expand_pos(asked):
    """Grupo vira os rotulos dele (menos os de longe, >= 300 px). Rotulo errado para aqui: no
    jogo dava lista de posicoes vazia e um falso "0 crash"."""
    table, out = positions(), []
    for p in asked:
        if p in table:
            out += [x for x in table[p] if int(x[len(p):]) < 300]
        elif any(p in ls for ls in table.values()):
            out.append(p)
        else:
            sys.exit("posicao desconhecida: %s. Existem: %s" % (p, " ".join(x for ls in table.values() for x in ls)))
    # o tempo do parry e lido no grupo "defende"
    if "apara25" in out and "defende25" not in out:
        out.append("defende25")
    return out


def roster(run_dir, bl):
    """Todo personagem do jogo instalado (mod novo entra sozinho; os 5 vanilla sao o controle de
    crash): pede um que nao existe e le a lista que o mod devolve."""
    rb.run_one(run_dir, {"p1": "?", "p2": "?"}, "roster", bl)
    evs = read_events(os.path.join(run_dir, "roster", "events.jsonl"))
    return next(e["texts"] for e in evs if e.get("ev") == "char_missing")


def swept_before():
    """Personagens que ja tem varredura comum completa em out/ (relatorio antigo nao tem "base")"""
    out = set()
    for f in glob.glob(os.path.join(rb.OUT, "sweep-*", "relatorio.json")):
        out |= {r["char"] for r in rb.read_json(f, []) if r.get("ok") and r.get("base", (r.get("n") or 0) > 20)}
    return out


def read_events(path):
    if not os.path.exists(path):
        return []
    out = []
    for line in open(path, encoding="utf-8", errors="replace"):
        try:
            out.append(json.loads(line))
        except ValueError:
            pass
    return out


def culprit(evs):
    """Ultimo golpe iniciado sem fim = o que matou o processo."""
    last = next((e for e in reversed(evs) if e.get("ev") in ("sweep", "sweep_ok")), None)
    return last if last and last["ev"] == "sweep" else None


def coverage(evs, rep):
    """Soma as simulacoes por grupo de estado, as miras testadas e os ataques sem acerto."""
    for e in evs:
        if e.get("ev") != "sweep_ok":
            continue
        if e.get("pos") == "data" and "n" in e:
            rep["aims"].setdefault(e["move"], [0, set()])[0] = e["n"]
        if e.get("skip"):
            rep["skips"] += 1
            continue
        g = rep["groups"].setdefault(re.sub(r"\d+$", "", e["pos"]), [0, 0, 0])
        g[0] += 1
        g[1] += bool(e.get("hit"))
        g[2] += e.get("blk", -1) > -1  # bloqueio com dano residual conta nos dois
        rep["ok"] += 1
        for k, v in e.get("leak", {}).items():
            rep["leaks"].setdefault(k, [0, e["move"], v])[0] += 1
        rep["hits"] += bool(e.get("hit"))
        rep["tested"][e["move"]] = rep["tested"].get(e["move"], False) or bool(e.get("hit"))
        if e["move"] in rep["aims"] and not e["pos"].startswith("esq"):  # la a mira vem espelhada
            rep["aims"][e["move"]][1].add(e.get("data"))


def blame(run_dir, m, mid, c, bl):
    """Repete o crash na partida real, sem ghost: "mod" (morre la tambem), "ghost" (so na copia) ou "?"."""
    m = dict(m, sweep_real=True, sweep_only=[c["move"]], sweep_start=0)
    if c["pos"] != "data":
        m["sweep_pos"] = [c["pos"]]
    if c["v"]:
        m["sweep_var"] = [c["v"]]
    rec = rb.run_one(run_dir + "-real", m, mid, bl)  # fora do run_dir: kit_report/kit_audit leem tudo que esta la
    if rec.get("outcome") == "crash":
        return "mod"
    evs = read_events(os.path.join(run_dir + "-real", mid, "events.jsonl"))
    return "ghost" if any(e.get("ev") == "sweep_ok" and not e.get("skip") for e in evs) else "?"


def sweep_char(run_dir, char, a, bl, xkey=None):
    rep = {"char": char, "xkey": xkey, "crashes": [], "ok": 0, "hits": 0, "skips": 0, "n": None, "launches": 0, "error": None,
           "groups": {}, "tested": {}, "aims": {}, "leaks": {},
           "base": not (a.only or a.chain or a.ctx or a.unlock or a.extra or a.real) and (not a.pos or set(expand_pos(positions())) <= set(a.pos))}
    start, kit = 0, {}
    while rep["launches"] < MAX_RELAUNCH:
        rep["launches"] += 1
        mid = "%s%s-%d" % (char.replace(" ", "_"), "" if xkey is None else "__x_" + (xkey or "padrao"), rep["launches"])
        m = {"p1": char, "p2": a.opponent, "variant": "sweep", "probe": "sweep", "sweep_start": start,
             "sweep_ticks": a.ticks, "sweep_copy": a.copy, "sweep_all": a.all, "sweep_real": a.real, "no_turn_ui": True,
             "seed": 1, "procdump": a.dumps}
        if a.only:
            m["sweep_only"] = a.only
        if a.pos:
            m["sweep_pos"] = a.pos
        if a.var:
            m["sweep_var"] = a.var
        if a.aims:
            m["sweep_aims"] = True
        if a.audit:
            m["sweep_audit"] = True
        if a.chain:
            m["sweep_chain"] = a.chain[char]
            m["sweep_force"] = a.force
        if xkey is not None:
            m["sweep_xkey"] = xkey
        if a.unlock:
            m["sweep_unlock"] = a.unlock[char]
            m["sweep_only"] = sorted(a.unlock[char])
        if a.ctx:
            m["sweep_ctx"] = a.ctx.get(char, []) if isinstance(a.ctx, dict) else a.ctx
        rec = rb.run_one(run_dir, m, mid, bl)
        evs = read_events(os.path.join(run_dir, mid, "events.jsonl"))
        for e in evs:
            if e.get("ev") == "sweep_list":
                rep["n"], kit = e["n"], e.get("kit") or {}
        coverage(evs, rep)
        if rec.get("outcome") == "ok":
            break
        # jogo nem abriu (ModLoader/abertura simultanea): reabre no mesmo ponto
        if rec.get("outcome") == "boot_hang" and not any(e.get("ev") == "sweep_list" for e in evs):
            rep["boot_hangs"] = rep.get("boot_hangs", 0) + 1
            if rep["boot_hangs"] <= 2:
                print("BOOT_HANG %s: reabrindo" % char, flush=True)
                continue
        c = culprit(evs)
        if c is None:
            rep["error"] = "morreu sem golpe em andamento (%s)" % rec.get("outcome")
            break
        c = {"i": c["i"], "move": c["move"], "pos": c["pos"], "v": c.get("v"), "stack": (rec.get("gdstack") or [])[:6]}
        if not (a.real or a.chain or a.ctx):
            c["culpa"] = blame(run_dir, m, mid, c, bl)
        rep["crashes"].append(c)
        print("CRASH %s #%d %s (%s mira %s) culpa: %s" % (char, c["i"], c["move"], c["pos"], c["v"], c.get("culpa", "-")), flush=True)
        start = c["i"] + 1
    if not rep["ok"] and not rep["error"]:
        rep["error"] = "nenhuma simulacao rodou"
    rep["hit_moves"] = sorted(m for m, hit in rep.pop("tested").items() if hit)
    # ataque (dano no .tscn) que rodou e nao acertou em estado nenhum
    rep["never_hit"] = sorted(m for m, (n, d) in rep["aims"].items()
                              if d and m not in rep["hit_moves"] and (kit.get(m, {}).get("static") or {}).get("damage", 0) > 0)
    rep["aims_left"] = {m: "%d/%d" % (len(d), n) for m, (n, d) in rep.pop("aims").items() if d and len(d) < n}
    print("FIM %s%s: %s golpes, %d sims ok, %d pulados, %d golpes acertaram, %d crash(es)%s" % (
        char, "" if xkey is None else " [%s]" % (xkey or "padrao"), rep["n"], rep["ok"], rep["skips"], len(rep["hit_moves"]), len(rep["crashes"]),
        "" if not rep["error"] else " | " + rep["error"]), flush=True)
    for k, (n, move, v) in sorted(rep["leaks"].items()):
        print("VAZOU %s: simular %s mudou %s da partida real, %s (%d sims)" % (char, move, k, " > ".join(map(str, v))[:120], n), flush=True)
    return rep


def write_md(path, reps, a):
    lines = ["# Varredura golpe por golpe", "",
             "copia `%s`, ticks %d, %s" % (a.copy, a.ticks, "todos os golpes" if a.all else "so golpe visivel no menu"), "",
             "| personagem | golpes | sims | acertaram | crashes | erro |", "|---|---|---|---|---|---|"]
    for r in reps:
        lines.append("| %s | %s | %d | %d | %d | %s |" % (r["char"], r["n"], r["ok"], len(r["hit_moves"]), len(r["crashes"]), r["error"] or ""))
    lines += ["", "## Crashes", "", "Culpa `ghost` = so na copia (nosso); `mod` = na partida real tambem (do personagem).", ""]
    for r in reps:
        for c in r["crashes"]:
            lines.append("- **%s** #%d `%s` (%s) culpa **%s**%s" % (r["char"], c["i"], c["move"], c["pos"], c.get("culpa", "?"),
                         "" if not c.get("stack") else ": " + " / ".join(x.strip() for x in c["stack"][:3])))
            lines.append("  `sweep.py \"%s\" --only %s --pos %s%s --real`" % (
                r["char"], c["move"], c["pos"], "" if c.get("v") is None else " --var %d" % c["v"]))
    total = {}
    for r in reps:
        for g, v in r["groups"].items():
            total[g] = [x + y for x, y in zip(total.get(g, [0, 0, 0]), v)]
    lines += ["", "## Estados", "", "| grupo | sims | acertos | bloqueados |", "|---|---|---|---|"]
    lines += ["| %s | %d | %d | %d |" % (g, *v) for g, v in total.items()]
    lines += ["", "## Ataques que nao acertaram em estado nenhum", ""]
    lines += ["- **%s**: %s" % (r["char"], ", ".join(r["never_hit"])) for r in reps if r["never_hit"]]
    lines += ["", "## Miras que sobraram (testadas/total; `--aims` testa todas)", ""]
    lines += ["- **%s**: %s" % (r["char"], ", ".join("%s %s" % x for x in sorted(r["aims_left"].items()))) for r in reps if r["aims_left"]]
    open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")


def run_all(run_dir, chars, a, bl):
    os.makedirs(run_dir, exist_ok=True)
    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        if a.extra:
            jobs = [(c, k) for c in chars for k in [""] + a.extra.get(c, [])]
            reps = list(ex.map(lambda j: sweep_char(run_dir, j[0], a, bl, j[1]), jobs))
        else:
            reps = list(ex.map(lambda c: sweep_char(run_dir, c, a, bl), chars))
    rb.write_json(os.path.join(run_dir, "relatorio.json"), reps)
    write_md(os.path.join(run_dir, "relatorio.md"), reps, a)
    print("RELATORIO", os.path.join(run_dir, "relatorio.json"), flush=True)


def run_full(run_dir, chars, a, bl):
    """Camadas do kit (ESTADO §90), cada uma so com o que as anteriores deixaram pendente:
    golpe sozinho, cadeia A>B, estado forcado, contexto de batalha, recurso/postura liberados."""
    done = [run_dir]  # pastas ja varridas

    def tool(name, *args):
        subprocess.run([sys.executable, os.path.join(ANALYSIS, name)] + list(args), check=True)

    def layer(name, path, **opts):
        todo = {c: v for c, v in rb.read_json(path, {}).items() if v}
        if todo:
            b = copy.copy(a)
            b.pos = []
            vars(b).update({k: (todo if v is None else v) for k, v in opts.items()})
            run_all(run_dir + "-" + name, sorted(todo), b, bl)
            done.append(run_dir + "-" + name)

    run_all(run_dir, chars, a, bl)
    j = {n: os.path.join(run_dir, n + ".json") for n in ("chain", "from", "ctx", "unlock")}
    tool("kit_report.py", run_dir, "--chain-out", j["chain"])
    layer("cadeia", j["chain"], chain=None)
    tool("kit_audit.py", run_dir, *done, "--from-out", j["from"], "--ctx-out", j["ctx"])
    layer("forcado", j["from"], chain=None, force=True)
    layer("contexto", j["ctx"], ctx=None)
    tool("unlock_map.py", run_dir, *done, "-o", j["unlock"])
    layer("recurso", j["unlock"], unlock=None)
    tool("kit_audit.py", run_dir, *done, "-o", os.path.join(run_dir, "auditoria.md"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("chars", nargs="*")
    ap.add_argument("--new", action="store_true", help="so personagem que nunca foi varrido (mod recem-baixado)")
    ap.add_argument("--full", action="store_true", help="as 5 camadas do kit em sequencia + auditoria.md")
    ap.add_argument("--jobs", type=int, default=5)
    ap.add_argument("--gap", type=float, default=6.0, help="segundos entre aberturas (run_batch usa 15)")
    ap.add_argument("--ticks", type=int, default=60)
    ap.add_argument("--only", action="append", default=[], help="so este golpe (repete)")
    ap.add_argument("--pos", action="append", default=[], help="so esta posicao (chao25, ar300...) ou grupo (anti, canto...); repete")
    ap.add_argument("--var", action="append", type=int, default=[], help="so esta mira (indice v do evento); repete")
    ap.add_argument("--audit", action="store_true", help="confere campo a campo cada copia do ghost (le com analysis/copy_report.py)")
    ap.add_argument("--aims", action="store_true", help="todas as miras em toda posicao (lento)")
    ap.add_argument("--copy", default="auto", choices=["auto", "fast", "full"])
    ap.add_argument("--all", action="store_true", help="testa golpe escondido no menu tambem")
    ap.add_argument("--opponent", default="Ninja")
    ap.add_argument("--real", action="store_true", help="simula na partida real, sem ghost (1 golpe/posicao)")
    ap.add_argument("--dumps", action="store_true", help="procdump em todo crash (lento: ~1,5 GB cada)")
    ap.add_argument("--chain", default=None,
                    help="JSON {personagem: [[A, B], ...]} (kit_report.py --chain-out): testa B de dentro de A")
    ap.add_argument("--ctx", action="append", default=[],
                    help="golpe de contexto (Burst apanhando, WhiffInstantCancel depois de errar); repete, ou JSON {personagem: [B]} (kit_audit --ctx-out)")
    ap.add_argument("--unlock", default=None,
                    help="JSON {personagem: {golpe: {var: valor}}} (unlock_map.py): so esses golpes, recurso/postura liberados")
    ap.add_argument("--extra", default=None,
                    help="JSON {personagem: [opcao do painel]}: 1 processo por opcao trocada + 1 com os padroes")
    ap.add_argument("--force", action="store_true",
                    help="com --chain: A entra por change_state (estado sem botao: Hold, Knockdown...)")
    a = ap.parse_args()
    a.pos = expand_pos(a.pos)
    rb.LAUNCH_GAP_S = a.gap
    rb.BOOT_TIMEOUT_S = 240  # 10 jogos abrindo juntos passam de 120 s
    if len(a.ctx) == 1 and a.ctx[0].endswith(".json"):
        a.ctx = json.load(open(a.ctx[0], encoding="utf-8"))
        a.chars = a.chars or sorted(a.ctx)
    if a.unlock:
        a.unlock = json.load(open(a.unlock, encoding="utf-8"))
        a.chars = a.chars or sorted(a.unlock)
    if a.chain:
        a.chain = json.load(open(a.chain, encoding="utf-8"))
        a.chars = a.chars or sorted(a.chain)
    if a.extra:
        a.extra = json.load(open(a.extra, encoding="utf-8"))
        a.chars = a.chars or sorted(a.extra)
    run_dir = os.path.join(rb.OUT, "sweep-" + time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(run_dir)
    bl = rb.read_json(rb.BLACKLIST, {"list": []})
    chars = a.chars or roster(run_dir, bl)
    if a.new:
        old = swept_before()
        chars = [c for c in chars if c not in old]
    print("PERSONAGENS", len(chars), ", ".join(chars), flush=True)
    (run_full if a.full else run_all)(run_dir, chars, a, bl)


if __name__ == "__main__":
    main()
