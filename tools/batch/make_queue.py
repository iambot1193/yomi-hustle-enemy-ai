"""Gera fila do modo teste reproduzivel (§77, docs/PLANO_FORCA_2026-12-05.md Fase 1).

  python tools/batch/make_queue.py collect --seeds 16 --out tools/batch/queues/queue_collect.json
  python tools/batch/make_queue.py ab --opt "{\"w\": {\"PROJ_TAIL_TICKS\": 40}}" --seeds 30 --out q.json
  python tools/batch/make_queue.py ab --seeds 10 --out q.json      (sem --opt = A/A)
  python tools/batch/make_queue.py ab --mirror --opt ... --out q.json   (so A x A: mais sensivel)

collect: todo confronto ordenado (com espelho) x semente, v4 nos 2 assentos, log de estado.
ab: cada par de personagens x semente vira 2 partidas com o MESMO p1/p2 e semente; a
opcao vai pro assento 1 numa e pro 2 na outra ("holder"). Fila ab leva "sprt".
Todas: vclock (prazo virtual), semente fixa, no_turn_ui.
"""
import argparse
import itertools
import json

VANILLA = ["Cowboy", "Ninja", "Robot", "Wizard", "Mutant"]


def seat(engine, difficulty, extra=None):
    s = {"engine": engine, "difficulty": difficulty}
    s.update(extra or {})
    return s


def collect(chars, seeds, engine, difficulty, base_seed):
    out = []
    for k in range(seeds):
        for a, b in itertools.product(chars, chars):
            out.append({"p1": a, "p2": b, "variant": "collect", "seat1": seat(engine, difficulty),
                        "seat2": seat(engine, difficulty), "seed": base_seed + k})
    return out


def ab(chars, seeds, engine, difficulty, opt, base_seed, mirror=False):
    out = []
    for k in range(seeds):
        # espelho (§79): sem a opcao cada partida e 50/50; confronto desigual da 0.5 no par
        # com ou sem a opcao e esconde efeito moderado
        for a, b in ([(c, c) for c in chars] if mirror else itertools.combinations(chars, 2)):
            sd = base_seed + k
            for h in (1, 2):
                s1 = seat(engine, difficulty, opt if h == 1 else None)
                s2 = seat(engine, difficulty, opt if h == 2 else None)
                out.append({"p1": a, "p2": b, "variant": "holder_p%d" % h, "seat1": s1, "seat2": s2,
                            "seed": sd, "pair": "%s-%s-%d" % (a, b, sd), "holder": h})
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["collect", "ab"])
    ap.add_argument("--chars", default=",".join(VANILLA))
    ap.add_argument("--seeds", type=int, default=10)
    ap.add_argument("--base-seed", type=int, default=1000)
    ap.add_argument("--engine", default="v4")
    ap.add_argument("--difficulty", type=int, default=2)
    ap.add_argument("--opt", default="{}", help="opcoes de assento do holder, JSON")
    ap.add_argument("--p1", type=float, default=0.6, help="SPRT: H1 = holder vence >= p1")
    ap.add_argument("--mirror", action="store_true", help="ab so com espelhos (A x A)")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    chars = [c.strip() for c in a.chars.split(",") if c.strip()]
    if a.mode == "collect":
        matches = collect(chars, a.seeds, a.engine, a.difficulty, a.base_seed)
        q = {"matches": matches}
    else:
        matches = ab(chars, a.seeds, a.engine, a.difficulty, json.loads(a.opt), a.base_seed, a.mirror)
        q = {"matches": matches, "sprt": {"p0": 0.5, "p1": a.p1, "alpha": 0.05, "beta": 0.05, "min_pairs": 10}}
    for m in matches:
        m.update({"vclock": True, "log_sv": True, "no_turn_ui": True})
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump(q, f, indent=1)
    print(a.mode, len(matches), "partidas ->", a.out)


if __name__ == "__main__":
    main()
