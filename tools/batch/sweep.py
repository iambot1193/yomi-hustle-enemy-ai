"""Varredura golpe por golpe: qual golpe crasha o jogo quando a IA simula ele.

    python tools/batch/sweep.py [personagem ...] [--jobs 10] [--gap 3] [--ticks 60]
        [--only GOLPE ...] [--pos chao0 ...] [--copy auto|fast|full] [--all] [--dumps]

Exemplos:
    sweep.py                                   todos os personagens do ROSTER
    sweep.py Diavolo --only AirGrab            reproduz um golpe so
    sweep.py Diavolo --copy fast               A/B: copia de antes do build 115

Um processo por personagem (P1) contra o Ninja. O mod (game.gd _ai_sweep) grava
"sweep" antes de cada golpe; se o processo morre, o ultimo "sweep" sem
"sweep_ok" e o culpado e este script reabre o jogo no golpe seguinte.
Saida: tools/batch/out/sweep-<data>/relatorio.json + linhas CRASH no console.
"""
import argparse
import json
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_batch as rb

# personagens de mod (o crash procurado) + Ninja como controle vanilla; os outros
# vanilla (Cowboy, Wizard, Robot, Mutant) a IA ja simula o tempo todo sem crash
ROSTER = ['Ninja', 'Alonso', 'Beast (Remastered)', 'Chara', 'Delta', 'Diavolo', 'DiegoAW', 'Goon', 'Guy',
          'Gyre', 'Hope', 'Lash', 'The Knight', 'Unchained Drake', 'Undyne', 'Vessel  JJS', 'YOMI CATCH', 'Yharim']
MAX_RELAUNCH = 15  # por personagem: mais que isso = algo errado no boot, nao num golpe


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
    done = {(e["i"], e["pos"]) for e in evs if e.get("ev") == "sweep_ok"}
    started = [e for e in evs if e.get("ev") == "sweep"]
    for e in reversed(started):
        if (e["i"], e["pos"]) not in done:
            return e
    return None


def sweep_char(run_dir, char, a, bl):
    rep = {"char": char, "crashes": [], "ok": 0, "hits": 0, "skips": 0, "hit_moves": [], "n": None, "launches": 0, "error": None}
    start = 0
    while rep["launches"] < MAX_RELAUNCH:
        rep["launches"] += 1
        mid = "%s-%d" % (char.replace(" ", "_"), rep["launches"])
        m = {"p1": char, "p2": a.opponent, "variant": "sweep", "probe": "sweep", "sweep_start": start,
             "sweep_ticks": a.ticks, "sweep_copy": a.copy, "sweep_all": a.all, "sweep_real": a.real, "no_turn_ui": True,
             "procdump": "always" if a.dumps else "never"}
        if a.only:
            m["sweep_only"] = a.only
        if a.pos:
            m["sweep_pos"] = a.pos
        rec = rb.run_one(run_dir, m, mid, bl)
        evs = read_events(os.path.join(run_dir, mid, "events.jsonl"))
        for e in evs:
            if e.get("ev") == "sweep_list":
                rep["n"] = e["n"]
            if e.get("ev") == "sweep_ok":
                if e.get("skip"):
                    rep["skips"] += 1
                    continue
                rep["ok"] += 1
                if e.get("hit"):
                    rep["hits"] += 1
                    rep["hit_moves"].append(e["move"])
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
        rep["crashes"].append({"i": c["i"], "move": c["move"], "pos": c["pos"],
                               "stack": (rec.get("gdstack") or [])[:6]})
        print("CRASH %s #%d %s (%s)" % (char, c["i"], c["move"], c["pos"]), flush=True)
        start = c["i"] + 1
    print("FIM %s: %s golpes, %d sims ok, %d pulados, %d golpes acertaram, %d crash(es)%s" % (
        char, rep["n"], rep["ok"], rep["skips"], rep["hits"], len(rep["crashes"]),
        "" if not rep["error"] else " | " + rep["error"]), flush=True)
    return rep


def write_md(path, reps, a):
    lines = ["# Varredura golpe por golpe", "",
             "copia `%s`, ticks %d, %s" % (a.copy, a.ticks, "todos os golpes" if a.all else "so golpe visivel no menu"), "",
             "| personagem | golpes | sims | acertaram | crashes | erro |", "|---|---|---|---|---|---|"]
    for r in reps:
        lines.append("| %s | %s | %d | %d | %d | %s |" % (r["char"], r["n"], r["ok"], r["hits"], len(r["crashes"]), r["error"] or ""))
    lines += ["", "## Crashes", ""]
    for r in reps:
        for c in r["crashes"]:
            lines.append("- **%s** #%d `%s` (%s)%s" % (r["char"], c["i"], c["move"], c["pos"],
                         "" if not c.get("stack") else ": " + " / ".join(x.strip() for x in c["stack"][:3])))
    open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("chars", nargs="*")
    ap.add_argument("--jobs", type=int, default=10)
    ap.add_argument("--gap", type=float, default=6.0, help="segundos entre aberturas (run_batch usa 15)")
    ap.add_argument("--ticks", type=int, default=60)
    ap.add_argument("--only", action="append", default=[], help="so este golpe (repete)")
    ap.add_argument("--pos", action="append", default=[], help="so esta posicao: chao0 chao25 chao60 chao120 ar0...")
    ap.add_argument("--copy", default="auto", choices=["auto", "fast", "full"])
    ap.add_argument("--all", action="store_true", help="testa golpe escondido no menu tambem")
    ap.add_argument("--opponent", default="Ninja")
    ap.add_argument("--real", action="store_true", help="simula na partida real, sem ghost (1 golpe/posicao)")
    ap.add_argument("--dumps", action="store_true", help="procdump em todo crash (lento: ~1,5 GB cada)")
    a = ap.parse_args()
    rb.LAUNCH_GAP_S = a.gap
    rb.BOOT_TIMEOUT_S = 240  # 10 jogos abrindo juntos passam de 120 s
    chars = a.chars or ROSTER
    run_dir = os.path.join(rb.OUT, "sweep-" + time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(run_dir)
    bl = rb.read_json(rb.BLACKLIST, {"list": []})
    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        reps = list(ex.map(lambda c: sweep_char(run_dir, c, a, bl), chars))
    rb.write_json(os.path.join(run_dir, "relatorio.json"), reps)
    write_md(os.path.join(run_dir, "relatorio.md"), reps, a)
    print("RELATORIO", os.path.join(run_dir, "relatorio.json"))


if __name__ == "__main__":
    main()
