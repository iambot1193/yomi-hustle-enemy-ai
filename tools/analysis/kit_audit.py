"""Auditoria do kit: o que de cada personagem ainda nao foi testado, e por que.

    python tools/analysis/kit_audit.py <dump_dir> <sweep_dir> [chain_dir ...] [-o saida.md] [--from-out pares.json]

dump_dir  = sweep.py --only __none__ (evento kit_dump do build 124+)
sweep_dir = varredura comum (golpe sozinho, chao e ar)
chain_dir = sweep.py --chain (golpe B de dentro de A)

Grafo estatico: B pode sair do estado S se alguma categoria em
S.interrupt_into / hit_cancel_into / busy_interrupt_into contem B em action_cancels.
Isso acha origem que o mapa dinamico (menu lido dentro do golpe na sim) nao pega:
sub-estado sem botao, estado de apanhar, agarrao que conectou.
"""
import argparse
import glob
import json
import os
from collections import defaultdict

TYPES = ["Movement", "Attack", "Special", "Super", "Defense", "Hurt"]
STD_EXTRA = {"DI", "reverse", "feint", "prediction"}
HURT_WORDS = ("Hurt", "Grabbed", "Knockdown", "WallSlam", "Dizzy", "Stun", "Launched")


def events(path):
    for line in open(path, encoding="utf-8", errors="replace"):
        try:
            yield json.loads(line)
        except ValueError:
            pass


def char_of(f):
    """Nome exato do personagem de um events.jsonl (a pasta troca espaco por _: Seigen_UNLSH)"""
    return json.load(open(os.path.join(os.path.dirname(f), "batch.json"), encoding="utf-8"))["p1"]


def per_char(d):
    for f in sorted(glob.glob(os.path.join(d, "*", "events.jsonl"))):
        yield char_of(f), f


def load_dumps(d):
    out = {}
    for ch, f in per_char(d):
        for e in events(f):
            if e.get("ev") == "kit_dump":
                out[ch] = e
    return out


def load_tested(d, chain=False):
    """{char: {move: "acerta"|"roda"}} (so o que executou)"""
    out = defaultdict(dict)
    if not d:
        return out
    for ch, f in per_char(d):
        for e in events(f):
            if e.get("ev") != "sweep_ok" or e.get("skip") or e.get("pos") in ("data", "setup"):
                continue
            mv = e["move"]
            if chain and ">" in mv:  # sem ">" = varredura comum (--unlock)
                if not e.get("chain", {}).get("entered"):
                    continue
                mv = mv.split(">")[1]
            r = "acerta" if e.get("hit") else "roda"
            if out[ch].get(mv) != "acerta":
                out[ch][mv] = r
    return out


def load_unusable(d):
    """{char: {move}}: is_usable falso parado com barra cheia (why.usable da varredura comum)"""
    out = defaultdict(set)
    for ch, f in per_char(d):
        for e in events(f):
            if e.get("ev") == "sweep_ok" and e.get("hidden") and e.get("why", {}).get("usable") is False:
                out[ch].add(e["move"])
    return out


def is_hurt(name, st):
    return st.get("type") == 5 or any(w in name for w in HURT_WORDS)


def sources(dump, b):
    cats = {c for c, l in dump["cancels"].items() if b in l}
    src = []
    for s, st in dump["states"].items():
        into = set(st.get("into") or []) | set(st.get("hit_into") or []) | set(st.get("busy_into") or [])
        if into & cats:
            src.append(s)
    return src


def audit(dump, tested, chained, unusable=()):
    st, btn = dump["states"], dump["buttons"]
    rows = []
    for b in btn:
        if b == "Continue":
            continue
        if b in tested:
            continue
        if b in chained:
            continue
        info = st.get(b, {})
        src = [s for s in sources(dump, b) if s != b]
        idle = {"Wait", "Fall", "Landing", "Start"}
        hurt = [s for s in src if is_hurt(s, st[s])]
        sub = [s for s in src if s not in btn and s not in hurt and s not in idle]
        moves = [s for s in src if s in btn and s not in hurt and s not in idle]
        if info.get("stance") is not False and (b in unusable or (info.get("usable") is False and (info.get("super") or 0) == 0)):
            why = "recurso proprio (is_usable falso parado)"
        elif info.get("stance") is False:
            why = "postura (allowed_in_stance falso parado)"
        elif not src:
            why = "nenhum estado cancela nele (so codigo/painel)"
        elif hurt and not moves and not sub:
            why = "so apanhando/caido/agarrado"
        elif sub and not moves:
            why = "so de sub-estado sem botao"
        elif moves:
            why = "de golpe com botao, mas a sim nao chegou la"
        else:
            why = "so parado (filtro do menu)"
        rows.append((b, TYPES[info["type"]] if isinstance(info.get("type"), int) and info["type"] < 6 else "?", why,
                     hurt[:3], sub[:4], moves[:4]))
    hidden_atk = [s for s, i in st.items() if s not in btn and i.get("type") in (1, 2, 3)]
    return rows, hidden_atk


def render(dumps, tested, chained, unusable={}):
    L = ["# Auditoria do kit por personagem", "",
         "Botao testado = executou na varredura (sozinho ou de dentro de outro golpe). "
         "Pendente = botao do menu que nunca executou, com o motivo pelo grafo de cancelamento.", "",
         "| Personagem | Estados | Botoes | Testados | Pendentes | Estados de ataque sem botao | Opcoes do painel | Recursos proprios |",
         "|---|---|---|---|---|---|---|---|"]
    body = []
    tot = defaultdict(int)
    for ch in sorted(dumps):
        d = dumps[ch]
        t, c = tested.get(ch, {}), chained.get(ch, {})
        rows, hidden_atk = audit(d, t, c, unusable.get(ch, ()))
        extra = [k for k in d["extra"] if k not in STD_EXTRA]
        own = list(d["own_vars"])
        nb = len([b for b in d["buttons"] if b != "Continue"])
        L.append("| %s | %d | %d | %d | %d | %d | %d | %d |" % (
            ch, len(d["states"]), nb, nb - len(rows), len(rows), len(hidden_atk), len(extra), len(own)))
        tot["botoes"] += nb
        tot["pendentes"] += len(rows)
        body += ["", "## %s" % ch, ""]
        if rows:
            why = defaultdict(list)
            for r in rows:
                why[r[2]].append(r)
            body += ["### Botoes nunca executados (%d)" % len(rows), ""]
            for w, rs in sorted(why.items(), key=lambda x: -len(x[1])):
                tot["motivo: " + w] += len(rs)
                body.append("- **%s (%d):** " % (w, len(rs)) + "; ".join(
                    "`%s` %s%s" % (r[0], r[1], (" <- " + ", ".join(r[3] + r[4] + r[5])) if (r[3] or r[4] or r[5]) else "")
                    for r in rs))
            body.append("")
        if extra:
            body += ["**Opcoes do painel extra (fora DI/reverso/finta/predicao):** " +
                     ", ".join("`%s`=%s" % (k, d["extra"][k]) for k in extra), ""]
        if hidden_atk:
            body += ["**Estados de ataque/especial/super sem botao (%d)** (pedacos internos ou golpe que so o codigo chama): %s" % (
                len(hidden_atk), ", ".join(hidden_atk)), ""]
        if own:
            body += ["**Recursos proprios (%d):** " % len(own) + ", ".join("`%s`=%s" % (k, d["own_vars"][k]) for k in own), ""]
    L += ["", "Total: %d botoes, %d pendentes." % (tot["botoes"], tot["pendentes"]), ""]
    L += ["- %s: %d" % (k[8:], v) for k, v in sorted(tot.items()) if k.startswith("motivo: ")]
    return "\n".join(L + body) + "\n"


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("dump_dir")
    ap.add_argument("sweep_dir")
    ap.add_argument("chain_dir", nargs="*", help="--chain e --chain --force (varios)")
    ap.add_argument("-o", default=None)
    ap.add_argument("--from-out", default=None,
                    help="grava {personagem: [[S, B]]} p/ sweep.py --chain X --force (B pendente, S = origem do grafo)")
    ap.add_argument("--ctx-out", default=None,
                    help="grava {personagem: [B]} p/ sweep.py --ctx X.json (B pendente que sai de apanhar ou de golpe errado)")
    a = ap.parse_args()
    dumps, tested, chained = load_dumps(a.dump_dir), load_tested(a.sweep_dir), defaultdict(dict)
    for cd in a.chain_dir:
        for ch, mv in load_tested(cd, chain=True).items():
            chained[ch].update(mv)
    if a.from_out:
        pairs = {}
        for ch, d in dumps.items():
            rows, _ = audit(d, tested.get(ch, {}), chained.get(ch, {}))
            # ponytail: 2 origens por golpe; postura/recurso ficam de fora (estado forcado nao liga postura)
            pl = [[s, r[0]] for r in rows if r[3] or r[4] or r[5]
                  if not r[2].startswith(("recurso", "postura")) for s in (r[3] + r[4] + r[5])[:2]]
            if pl:
                pairs[ch] = pl
        json.dump(pairs, open(a.from_out, "w", encoding="utf-8"), indent=1)
        print(a.from_out, sum(len(v) for v in pairs.values()), "pares")
    if a.ctx_out:
        ctx = {}
        for ch, d in dumps.items():
            rows, _ = audit(d, tested.get(ch, {}), chained.get(ch, {}))
            bs = [r[0] for r in rows if {"BusyHurt", "BusyNormal", "WhiffCancel"} & set(d["states"].get(r[0], {}).get("from") or [])]
            if bs:
                ctx[ch] = bs
        json.dump(ctx, open(a.ctx_out, "w", encoding="utf-8"), indent=1)
        print(a.ctx_out, sum(len(v) for v in ctx.values()), "golpes")
    md = render(dumps, tested, chained, load_unusable(a.sweep_dir))
    out = a.o or os.path.join(a.dump_dir, "auditoria.md")
    open(out, "w", encoding="utf-8").write(md)
    print(out)
