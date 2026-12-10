"""§87: uso de cada botao do menu por personagem, a partir do log_p1 (fase 1).
uso: python move_usage.py <out_dir> [saida.md]

Status por botao (somando as partidas do personagem):
  usado          escolhido ao menos 1 vez
  visto          simulado com nota > 5 alguma vez, nunca escolhido (perdeu pros outros)
  perde          simulado >= 3 vezes, nota nunca > 5 e ja deu negativa: a sim ve o golpe e ve que perde a troca
  cego           simulado >= 3 vezes, nota sempre entre 0 e 5: a sim nao ve efeito nenhum
  cortado        apareceu no menu do turno mas o filtro (alcance/dificuldade) sempre cortou
  nunca_visivel  esta no menu do personagem, nunca ficou disponivel num turno de decisao
"""
import glob, json, os, sys
from collections import defaultdict

out = sys.argv[1]
chars = defaultdict(lambda: {"menu": {}, "b": defaultdict(lambda: {"vis": 0, "sim": 0, "max": None, "min": None, "cut": 0, "pick": 0}),
                             "dec": 0, "games": 0, "wins": 0})
for d in sorted(glob.glob(os.path.join(out, "*", ""))):
    rp = os.path.join(d, "result.jsonl")
    if not os.path.exists(rp) or not open(rp).read().strip():
        continue
    res = [json.loads(l) for l in open(rp) if l.strip()][-1]
    name = {1: res["p1"], 2: res["p2"]}
    for s in (1, 2):
        chars[name[s]]["games"] += 1
        chars[name[s]]["wins"] += res.get("winner") == s
    for l in open(os.path.join(d, "events.jsonl")):
        e = json.loads(l)
        if e.get("ev") == "menu":
            chars[name[e["seat"]]]["menu"].update(e["menu"])
        if e.get("ev") != "decision":
            continue
        c = chars[name[e["seat"]]]
        c["dec"] += 1
        c["b"][e["action"]]["pick"] += 1
        for k, v in (e.get("p1") or {}).items():
            b = c["b"][k]
            b["vis"] += 1
            if isinstance(v, list):
                b["sim"] += 1
                b["max"] = v[1] if b["max"] is None else max(b["max"], v[1])
                b["min"] = v[1] if b["min"] is None else min(b["min"], v[1])
            else:
                b["cut"] += 1


def status(b):
    if b["pick"]:
        return "usado"
    if b["sim"] and b["max"] is not None and b["max"] > 5:
        return "visto"
    if b["sim"] >= 3:
        return "perde" if b["min"] < 0 else "cego"
    if b["vis"]:
        return "cortado"
    return "nunca_visivel"


lines = []
for ch, c in sorted(chars.items()):
    names = list(c["menu"]) + [k for k in c["b"] if k not in c["menu"] and k != "Continue"]
    st = defaultdict(list)
    for k in names:
        st[status(c["b"][k])].append(k)
    print("%-18s %d partidas, %d vitorias, %d decisoes | menu %d: usado %d, visto %d, perde %d, cego %d, cortado %d, nunca_visivel %d"
          % (ch, c["games"], c["wins"], c["dec"], len(names), len(st["usado"]), len(st["visto"]), len(st["perde"]), len(st["cego"]),
             len(st["cortado"]), len(st["nunca_visivel"])))
    for s in ("cego", "nunca_visivel"):
        if st[s]:
            print("    %s: %s" % (s, ", ".join(st[s])))
    lines.append("## %s\n\n%d partidas, %d vitórias, %d decisões. Menu: %d botões.\n" % (ch, c["games"], c["wins"], c["dec"], len(names)))
    lines.append("| Botão | Status | Escolhido | Disponível | Simulado | Nota máx. |\n|---|---|---|---|---|---|")
    for k in sorted(names, key=lambda k: (-c["b"][k]["pick"], -c["b"][k]["sim"], k)):
        b = c["b"][k]
        lines.append("| %s | %s | %d | %d | %d | %s |" % (k, status(b), b["pick"], b["vis"], b["sim"],
                                                         "" if b["max"] is None else round(b["max"], 1)))
    lines.append("")
if len(sys.argv) > 2:
    open(sys.argv[2], "w", encoding="utf8").write("\n".join(lines))
