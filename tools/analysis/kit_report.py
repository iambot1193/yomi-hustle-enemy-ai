"""Kit de cada personagem: todo golpe/ferramenta, agrupado por tipo, com o resultado
da varredura (sweep.py) e, se passar partidas, o uso real pela IA (move_usage.py).

    python tools/analysis/kit_report.py <sweep_dir> [partidas_dir ...] [-o saida.md]

Varredura por golpe (melhor resultado no chao e no ar):
  acerta     tirou HP do oponente parado
  roda       executou sem acertar (movimento, defesa, setup, projetil lento...)
  escondido  o menu nunca mostrou nessa altura (continuacao, postura, recurso)
  crash      o processo morreu nesse golpe
IA = status do move_usage (usado/visto/perde/cego/cortado/nunca_visivel); "-" sem partida.
"""
import argparse
import glob
import json
import os
from collections import defaultdict

TYPES = ["Movement", "Attack", "Special", "Super", "Defense", "Hurt"]
AIR = ["chao", "ar", "ambos"]
RANK = {"crash": 4, "acerta": 3, "roda": 2, "escondido": 1}


def events(path):
    for line in open(path, encoding="utf-8", errors="replace"):
        try:
            yield json.loads(line)
        except ValueError:
            pass


def sweep_chars(sweep_dir):
    """{char: {"kit": {move: info}, "res": {move: {"chao": r, "ar": r}}}}"""
    out = defaultdict(lambda: {"kit": {}, "order": [], "res": defaultdict(dict), "next": defaultdict(set)})
    for f in sorted(glob.glob(os.path.join(sweep_dir, "*", "events.jsonl"))):
        ch = None
        started = {}
        for e in events(f):
            if e.get("ev") == "sweep_list":
                ch = os.path.basename(os.path.dirname(f)).rsplit("-", 1)[0].replace("_", " ")
                c = out[ch]
                c["kit"].update(e.get("kit") or {})
                for m in e["moves"]:
                    if m not in c["order"]:
                        c["order"].append(m)
            pos = e.get("pos", "")
            if ch is None or not (pos.startswith("chao") or pos.startswith("ar")):
                continue
            alt = "chao" if pos.startswith("chao") else "ar"
            key = (e["move"], pos)
            if e["ev"] == "sweep":
                started[key] = True
                continue
            started.pop(key, None)
            # encadeamento (build 122+): golpes que so aparecem dentro deste; "self" = repete
            out[ch]["next"][e["move"]].update(e.get("next") or [])
            if e.get("self"):
                out[ch]["next"][e["move"]].add(e["move"])
            r = "escondido" if e.get("hidden") or e.get("skip") else ("acerta" if e.get("hit") else "roda")
            res = out[ch]["res"][e["move"]]
            if RANK[r] > RANK.get(res.get(alt), 0):
                res[alt] = r
        for (mv, pos) in started:  # iniciado sem fim = crash
            out[ch]["res"][mv]["chao" if pos.startswith("chao") else "ar"] = "crash"
    return out


def usage(dirs):
    """{char: {move: status}} pela mesma regra do move_usage.py"""
    b = defaultdict(lambda: defaultdict(lambda: {"vis": 0, "sim": 0, "max": None, "min": None, "pick": 0}))
    for out in dirs:
        for d in glob.glob(os.path.join(out, "*", "")):
            rp, ep = os.path.join(d, "result.jsonl"), os.path.join(d, "events.jsonl")
            if not (os.path.exists(rp) and os.path.exists(ep)) or not open(rp).read().strip():
                continue
            res = [json.loads(l) for l in open(rp) if l.strip()][-1]
            name = {1: res["p1"], 2: res["p2"]}
            for e in events(ep):
                if e.get("ev") != "decision":
                    continue
                c = b[name[e["seat"]]]
                c[e["action"]]["pick"] += 1
                for k, v in (e.get("p1") or {}).items():
                    x = c[k]
                    x["vis"] += 1
                    if isinstance(v, list):
                        x["sim"] += 1
                        x["max"] = v[1] if x["max"] is None else max(x["max"], v[1])
                        x["min"] = v[1] if x["min"] is None else min(x["min"], v[1])

    def status(x):
        if x["pick"]:
            return "usado"
        if x["sim"] and x["max"] is not None and x["max"] > 5:
            return "visto"
        if x["sim"] >= 3:
            return "perde" if x["min"] < 0 else "cego"
        return "cortado" if x["vis"] else "nunca_visivel"

    return {ch: {m: status(x) for m, x in mv.items()} for ch, mv in b.items()}


def render(sw, use):
    L = ["# Kit por personagem", "",
         "Varredura: melhor resultado no chao / no ar. IA: uso em partida (`-` = sem partida desse personagem).", ""]
    L += ["| Personagem | Golpes | Mov | Ataque | Especial | Super | Defesa | Acerta | So roda | Escondido | Crash | IA nao usa |",
          "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    body = []
    for ch in sorted(sw):
        c = sw[ch]
        u = use.get(ch, {})
        cnt = defaultdict(int)
        for m in c["order"]:
            t = c["kit"].get(m, {}).get("type")
            cnt[TYPES[t] if isinstance(t, int) and t < len(TYPES) else "?"] += 1
        best = {m: max(c["res"][m].values(), key=lambda r: RANK[r]) if c["res"][m] else "escondido" for m in c["order"]}
        # menu parado (chao ou ar) nao conta como liberado: golpe aereo que pousa
        # "liberava" o menu de chao inteiro. Fica o que so existe depois + repeticao.
        for m in c["order"]:
            c["next"][m] = {n for n in c["next"][m] if n == m or best.get(n, "escondido") == "escondido"}
        n = lambda r: sum(1 for m in c["order"] if best[m] == r)
        unused = [m for m in c["order"] if u and u.get(m, "nunca_visivel") != "usado"
                  and c["kit"].get(m, {}).get("type") != 5]
        L.append("| %s | %d | %d | %d | %d | %d | %d | %d | %d | %d | %d | %s |" % (
            ch, len(c["order"]), cnt["Movement"], cnt["Attack"], cnt["Special"], cnt["Super"], cnt["Defense"],
            n("acerta"), n("roda"), n("escondido"), n("crash"), len(unused) if u else "-"))
        body += ["", "## %s" % ch, ""]
        for t in TYPES:
            ms = [m for m in c["order"] if c["kit"].get(m, {}).get("type") == TYPES.index(t)]
            if not ms:
                continue
            body += ["### %s (%d)" % (t, len(ms)), "",
                     "| Golpe | Nome no menu | Chao/ar | Barras | Varredura chao | Varredura ar | IA | Libera |",
                     "|---|---|---|---|---|---|---|---|"]
            for m in ms:
                k = c["kit"][m]
                a = k.get("air")
                nx = sorted(c["next"][m])
                body.append("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
                    m, k.get("title") or "", AIR[a] if isinstance(a, int) and a < 3 else "?", k.get("super") or "",
                    c["res"][m].get("chao", "-"), c["res"][m].get("ar", "-"), u.get(m, "nunca_visivel") if u else "-",
                    ", ".join(("**%s** (repete)" % n) if n == m else n for n in nx)))
            body.append("")
        # escondido que nenhum golpe libera = depende de outra coisa (postura, recurso, ser atingido)
        freed = set().union(*c["next"].values()) if c["next"] else set()
        orphan = [m for m in c["order"] if best[m] == "escondido" and m not in freed]
        body += ["**Escondido e nenhum golpe libera (%d):** %s" % (len(orphan), ", ".join(orphan) or "nenhum"), ""]
        if u:
            body += ["**IA nunca escolheu (%d):** %s" % (len(unused), ", ".join(unused) or "nenhum"), ""]
    return "\n".join(L + body) + "\n"


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("sweep_dir")
    ap.add_argument("matches", nargs="*")
    ap.add_argument("-o", default=None)
    ap.add_argument("--chain-out", default=None,
                    help="grava {personagem: [[A, B]]}: B escondido que A libera (entrada do sweep.py --chain)")
    a = ap.parse_args()
    sw = sweep_chars(a.sweep_dir)
    md = render(sw, usage(a.matches))  # render tambem limpa o "next" (tira menu parado)
    if a.chain_out:
        pairs = {}
        for ch, c in sw.items():
            hidden = {m for m in c["order"] if not any(r != "escondido" for r in c["res"][m].values())}
            p = [[A, B] for A in c["order"] for B in sorted(c["next"][A]) if B != A and B in hidden]
            if p:
                pairs[ch] = p
        json.dump(pairs, open(a.chain_out, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
        print("pares", sum(map(len, pairs.values())), "em", len(pairs), "personagens,",
              len({(ch, B) for ch, p in pairs.items() for _, B in p}), "golpes novos")
    out = a.o or os.path.join(a.sweep_dir, "kit.md")
    open(out, "w", encoding="utf-8").write(md)
    print(out)
