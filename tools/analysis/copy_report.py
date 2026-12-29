"""O ghost (partida escondida onde a IA simula) e igual ao jogo? Le as provas de um lote.

    python tools/analysis/copy_report.py [pasta do lote]     # sem pasta: o lote mais novo

Opcoes da fila que geram os dados (tools/README.md):
  fid: N         a cada N turnos simula as jogadas mandadas de verdade e compara com o que o jogo
                 fez, tick a tick. Prova final: aqui tem que dar 100%.
  copy_check     cada simulacao com objetos novos e com reaproveitados. Nao ve lutador vazando.
  copy_audit: N  ghost x jogo campo a campo logo depois de copiar. Diz QUAL campo vazou.
  sweep.py --audit  a mesma auditoria depois de simular cada golpe (pasta sweep-*): diz QUAL golpe suja o
                 ghost de um jeito que a copia seguinte nao limpa. So a 1a vez de cada campo.
"""
import collections
import glob
import json
import os
import re
import sys

# Diferenca conferida no codigo do jogo: nao muda golpe (cor, conquista, contador que o tick zera).
HARMLESS = {"is_ghost", "actions", "use_extra_color_1", "use_extra_color_2", "is_style_active", "ghost_was_in_air",
            "ghost_got_hit", "style_aura_melee_attack_started_tick", "queued_action", "queued_data", "touch_of_death",
            "has_block_advantage", "step_count", "any_available_actions", "_init_hook_fired",
            # o is_usable() do proprio golpe regrava antes de valer
            "RushCommand.canReturnTag", "TimeEraseSuper.super_level", "TimeEraseSuper.supers_used", "Sprint.reversible",
            # so valem com is_ghost falso (ObjectState._tick_shared)
            "frame_methods", "frame_methods_shared", "max_tick", "max_tick_shared",
            # visual, som, ou no que ninguem le (queue_change manda o estado anterior como data)
            "applied_style", "song_player -> jogo real", "trail -> jogo real", "installmusic -> jogo real",
            "label -> jogo real", "moving -> jogo real", "Flight_Connect -> jogo real", "DualLight -> jogo real", "buffered_state -> jogo real", "spawn_data -> jogo real",
            "halo -> jogo real", "textbox -> jogo real", "beam -> jogo real", "sp -> jogo real", "standsprite -> jogo real",
            # fim de luta, ninguem simula depois
            "game_over",
            # o golpe so troca por outra, nunca escreve nela
            "D_Dash.before -> mesma lista", "D_Dash.after -> mesma lista",
            # dado fixo da cena, ninguem escreve em luta
            "projtype -> mesma lista",
            "host_commands -> mesma lista", "throw_positions -> mesma lista", "souls -> mesma lista"}


def harmless(field):
    who, name = field.split(".", 1)
    if name.endswith(".data -> mesma lista"):  # de golpe parado, que ninguem escreve; o do golpe atual sai em _dado
        return True
    return name in HARMLESS or name.split(".")[-1] in HARMLESS or "_hurtbox_cache" in name or (who in ("1", "2") and re.search(r"_hb\d+\.(pos_[xy]|facing)$", name))


def report(run):
    fid, fid_bad = collections.Counter(), []
    chk, chk_bad, random_sims = collections.Counter(), collections.Counter(), 0
    audits, fields, first = 0, collections.Counter(), {}
    for path in sorted(glob.glob(os.path.join(run, "*", "events.jsonl"))):
        match = os.path.basename(os.path.dirname(path))
        chars = json.load(open(os.path.join(os.path.dirname(path), "batch.json"), encoding="utf-8"))
        pair = "%s x %s" % (chars["p1"], chars["p2"])
        before = "inicio"
        for line in open(path, encoding="utf-8", errors="replace"):
            try:
                e = json.loads(line)
            except ValueError:  # jogo morreu escrevendo
                continue
            if e.get("ev") == "fid":
                fid[pair] += 1
                if e["d"] >= 0:
                    fid_bad.append((match, pair, e))
            elif e.get("ev") == "copy_check":
                if e["v1"] != e["v2"]:  # nem a copia completa repete: golpe com sorteio
                    random_sims += 1
                    continue
                ok = max(abs(e["v1"] - e["fast"]), abs(e["v1"] - e["fast0"])) < 1e-6
                for name in set(e["objs"]) | {"TOTAL"}:
                    chk[name] += 1
                    chk_bad[name] += not ok
            elif e.get("ev") == "copy_audit" or "stale" in e:
                audits += 1
                for field, v in e.get("diff", e.get("stale")).items():
                    if not harmless(field):
                        fields[field] += 1
                        first.setdefault(field, (match, e.get("t", "depois de " + before), v))
            if e.get("ev") == "sweep_ok" and not e.get("skip"):
                before = "%s %s" % (e["move"], e["pos"])
    print(run)
    print("fid: %d turnos, %d diferentes do jogo" % (sum(fid.values()), len(fid_bad)))
    for pair, n in fid.most_common():
        print("  %-34s %5d turnos, %d diferentes" % (pair, n, sum(p == pair for _, p, _ in fid_bad)))
    for match, _, e in fid_bad[:30]:
        print("  %s t %s tick +%d/%d %s\n     sim  %s\n     real %s" % (
            match, e["t"], e["d"], e["n"], e["act"], e["sim"], e["real"]))
    print("copy_check: %d simulacoes, %d diferentes (%d com sorteio, fora da conta)" % (
        chk["TOTAL"], chk_bad["TOTAL"], random_sims))
    for name, n in chk.most_common():
        if chk_bad[name]:
            print("  %-30s %6d simulacoes, %d diferentes" % (name, n, chk_bad[name]))
    print("copy_audit: %d auditorias, %d campos diferentes" % (audits, len(fields)))
    for field, n in fields.most_common(40):
        print("  %5dx %-46s %s" % (n, field, str(first[field])[:150]))


if __name__ == "__main__":
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "batch", "out")
    sys.stdout.reconfigure(encoding="utf-8")
    report(sys.argv[1] if len(sys.argv) > 1 else max(glob.glob(os.path.join(out, "2*", "")), key=os.path.getmtime))
