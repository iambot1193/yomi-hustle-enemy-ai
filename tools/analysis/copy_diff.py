"""Compara duas varreduras do mesmo personagem: mesma jogada na mesma posicao tem que dar o
mesmo resultado (acerto, dano, duracao, bloqueio, cancelamentos). Serve pra provar que uma
copia nova do ghost e fiel (ESTADO_ATUAL §97).

    python tools/batch/sweep.py --audit --copy full Undyne Chara        # copia do vanilla
    python tools/batch/sweep.py --audit Undyne Chara                    # copia da IA
    python tools/analysis/copy_diff.py tools/batch/out/sweep-A tools/batch/out/sweep-B

"sobra" = campo que a copia B deixou diferente do real e a A nao (so com --audit).
"""
import collections
import statistics
import sys

from kit_audit import events, per_char

FIELDS = ("hit", "dmg", "dmg_me", "hit_t", "ticks", "blk", "self", "next")


def load(d):
    """{personagem: {(golpe, posicao, mira): resultado}}, {personagem: [ms de cada sim]},
    {personagem: {campo diferente do real: vezes}}"""
    res, ms, stale = collections.defaultdict(dict), collections.defaultdict(list), collections.defaultdict(collections.Counter)
    for ch, f in per_char(d):
        prev = {}
        for e in events(f):
            if e.get("ev") == "sweep_ok" and not e.get("skip"):
                res[ch][(e["move"], e["pos"], e.get("data"))] = {k: sorted(e[k]) if k == "next" else e.get(k) for k in FIELDS}
                stale[ch].update(e.get("stale", []))
                if prev.get("ev") == "sweep":
                    ms[ch].append(e["ms"] - prev["ms"])
            prev = e
    return res, ms, stale


def diff(a, b):
    """[(chave, {campo: (a, b)})] das jogadas que existem nos dois lados e nao bateram"""
    out = []
    for k in a:
        if k in b and a[k] != b[k]:
            out.append((k, {f: (a[k][f], b[k][f]) for f in FIELDS if a[k][f] != b[k][f]}))
    return out


def main(da, db):
    (ra, ma, sa), (rb, mb, sb) = load(da), load(db)
    for ch in sorted(set(ra) & set(rb)):
        both = set(ra[ch]) & set(rb[ch])
        d = diff(ra[ch], rb[ch])
        print("%-20s jogadas %4d (so A %d, so B %d) | diferentes %d (%.1f%%) | ms/sim %.0f -> %.0f" % (
            ch, len(both), len(ra[ch]) - len(both), len(rb[ch]) - len(both), len(d), 100.0 * len(d) / max(len(both), 1),
            statistics.median(ma[ch]), statistics.median(mb[ch])))
        left = {k: n for k, n in sb[ch].items() if k not in sa[ch]}
        if left:
            print("    sobra %d campos: %s" % (len(left), ", ".join("%s %dx" % x for x in sorted(left.items(), key=lambda x: -x[1])[:8])))
        moves = collections.defaultdict(list)
        for (mv, pos, _), f in d:
            moves[mv].append((pos, f))
        for mv, l in sorted(moves.items(), key=lambda x: -len(x[1]))[:12]:
            print("    %-24s %2dx  %s %s" % (mv, len(l), l[0][0], {k: v for k, v in l[0][1].items() if k != "next"} or "next"))


if __name__ == "__main__":
    x = {f: 0 for f in FIELDS}
    assert diff({("A", "chao10", "d"): x, ("B", "chao10", "d"): x}, {("A", "chao10", "d"): dict(x, dmg=5)}) == \
        [(("A", "chao10", "d"), {"dmg": (0, 5)})]
    main(*sys.argv[1:3])
