"""Fase 3.3 do docs/PLANO_FORCA_2026-12-05.md: valor de estado aprendido.
uso: python value_fit.py <out_dir> [<out_dir> ...] [--k 3] [--export-gd mods/EnemyAI/ValueModel.gd]

Cada decisao com `sv` (opt log_sv, build 86+) vira uma linha do ponto de vista de
quem decide. Dois alvos (plano 3.3):
- vitoria: quem decide venceu a partida (Texel);
- saldo: saldo de HP (meu % - dele %) daqui a k decisoes minhas menos o de agora
  (alternativa TD; se a luta acaba antes, vale o saldo final).
Dois modelos: linear e GBM (pega interacao, ex. distancia x estado).
Validacao separando por PARTIDA (GroupKFold) e deixando um personagem de fora
(o modelo vai ver mod). Controle: personagem de cada lado em one-hot; o estado so
vale o que "completo + identidade" ganha de "base + identidade".
Criterio de corte da Fase 3: o estado tem que prever melhor que a base
"so saldo de HP + tick". Se nao ganhar, parar a Fase 3.
Nao misturar lotes com partidas repetidas (A/A, smoke 2x): vaza entre os folds.
"""
import json
import os
import sys

import numpy as np
from sklearn.ensemble import GradientBoostingRegressor, HistGradientBoostingClassifier, HistGradientBoostingRegressor
from sklearn.linear_model import LogisticRegression, Ridge
from sklearn.metrics import log_loss, r2_score
from sklearn.model_selection import GroupKFold
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

FAR = 1500.0  # "near" = -1 (sem objeto) vira longe


def fighter_feats(f):
    hp = f["hp"] / float(f.get("mhp") or 1500)
    res = f.get("res") or [0, 0]
    stt = [1.0 if f.get("stt") == k else 0.0 for k in range(5)]
    menu = [float(x) for x in (f.get("menu") or [0] * 5)]
    near = f.get("near", -1)
    wall = f.get("wall")
    return [hp, float(res[0]), float(res[1]), 1.0 if f.get("gr") else 0.0,
            min(float(wall), 400.0) if wall is not None else 400.0,
            1.0 if f.get("free") else 0.0, 1.0 if f.get("bi") else 0.0, 1.0 if f.get("hc") else 0.0,
            float(f.get("combo") or 0), float(f.get("feints") or 0),
            float(f.get("objs") or 0), FAR if near is None or near < 0 else min(float(near), FAR)] + stt + menu


NAMES = ["hp", "meter", "burst", "grounded", "wall", "free", "busy_int", "hit_cancel", "combo",
         "feints", "objs", "near"] + ["stt%d" % k for k in range(5)] + ["menu_" + x for x in ("mov", "atk", "spc", "sup", "def")]
FULL_NAMES = ["me_" + n for n in NAMES] + ["op_" + n for n in NAMES] + ["hp_diff", "dist_x", "dy", "tick_k"]
# §79: o que a IA calcula no fim da sim (ghost); menu vem da UI e o tick quase nao pesa
EXPORT = [n for n in FULL_NAMES if "menu" not in n and n != "tick_k"]
MENU0 = 17  # indice do 1o "menu_*" em fighter_feats (5 colunas)
HPD = 2 * len(NAMES)  # coluna do saldo de HP na linha completa


def norm_menu(rows_x, seats, games):
    """Menu por tipo / maximo do MESMO lutador na partida (fracao do kit aberta agora).
    As contagens cruas identificam o personagem (Wizard = muito Special) e o modelo
    aprende "quem e forte" em vez de "que estado e bom". Na IA da pra fazer igual
    online (maximo visto ate agora)."""
    mx = {}
    for x, s, gid in zip(rows_x, seats, games):
        for side, off in ((s, 0), (3 - s, len(NAMES))):
            k = (gid, side)
            cur = mx.setdefault(k, [0.0] * 5)
            for j in range(5):
                cur[j] = max(cur[j], x[off + MENU0 + j])
    out = []
    for x, s, gid in zip(rows_x, seats, games):
        x = list(x)
        for side, off in ((s, 0), (3 - s, len(NAMES))):
            m = mx[(gid, side)]
            for j in range(5):
                x[off + MENU0 + j] = x[off + MENU0 + j] / m[j] if m[j] > 0 else 0.0
        out.append(x)
    return out


def rows(dirs, k):
    X, y, g, ch, base, seats, td = [], [], [], [], [], [], []
    for d in dirs:
        sp = os.path.join(d, "summary.json")
        if not os.path.exists(sp):
            continue
        for r in json.load(open(sp, encoding="utf-8"))["runs"]:
            if r.get("outcome") != "ok" or not r.get("result"):
                continue
            res = r["result"]
            gid = d + "/" + r["match_id"]
            seq, mhp = {1: [], 2: []}, {}
            for l in open(os.path.join(d, r["match_id"], "events.jsonl"), encoding="utf-8"):
                try:
                    e = json.loads(l)
                except ValueError:
                    continue
                if e.get("ev") != "decision" or not e.get("sv"):
                    continue
                s = e["seat"]
                me, op = e["sv"]["me"], e["sv"]["op"]
                fm, fo = fighter_feats(me), fighter_feats(op)
                dx = abs(float(me["x"]) - float(op["x"]))
                dy = float(me["y"]) - float(op["y"])
                t = float(e["t"]) / 1000.0
                seq[s].append(len(y))
                mhp[s] = (float(me.get("mhp") or 1500), float(op.get("mhp") or 1500))
                X.append(fm + fo + [fm[0] - fo[0], dx, dy, t])
                base.append([fm[0] - fo[0], fm[0], fo[0], t])
                y.append(1 if res["winner"] == s else 0)
                g.append(gid)
                seats.append(s)
                td.append(0.0)
                ch.append((res["p%d" % s], res["p%d" % (3 - s)]))
            for s, idx in seq.items():
                if not idx:
                    continue
                end = res["hp"]["p%d" % s] / mhp[s][0] - res["hp"]["p%d" % (3 - s)] / mhp[s][1]
                for j, i in enumerate(idx):
                    later = X[idx[j + k]][HPD] if j + k < len(idx) else end
                    td[i] = later - X[i][HPD]
    return np.array(norm_menu(X, seats, g)), np.array(y), np.array(td), np.array(g), ch, np.array(base)


def identity(ch):
    """Controle (so medida, nunca exportado): personagem de cada lado em one-hot."""
    names = sorted({a for a, _ in ch} | {b for _, b in ch})
    return np.array([[1.0 if a == n else 0.0 for n in names] + [1.0 if b == n else 0.0 for n in names]
                     for a, b in ch])


def make(reg, gbm):
    if gbm:
        kw = dict(max_depth=3, learning_rate=0.05, max_iter=200, l2_regularization=1.0)
        return HistGradientBoostingRegressor(**kw) if reg else HistGradientBoostingClassifier(**kw)
    return make_pipeline(StandardScaler(), Ridge(alpha=1.0) if reg else LogisticRegression(C=1.0, max_iter=2000))


def predict(m, X, reg):
    return m.predict(X) if reg else m.predict_proba(X)[:, 1]


def score(y, p, reg):
    return r2_score(y, p) if reg else log_loss(y, p, labels=[0, 1])


def cv(X, y, g, reg, gbm, folds=5):
    p = np.zeros(len(y))
    for tr, te in GroupKFold(n_splits=min(folds, len(set(g)))).split(X, y, g):
        p[te] = predict(make(reg, gbm).fit(X[tr], y[tr]), X[te], reg)
    return p


def top_weights(X, t, reg, n=12):
    coef = make(reg, False).fit(X, t)[-1].coef_.ravel()
    return ", ".join("%s %+.3f" % kv for kv in sorted(zip(FULL_NAMES, coef), key=lambda kv: -abs(kv[1]))[:n])


def gd_predict(c, x):
    """V como a IA calcula (ValueModel.gd): BASE + folha de cada arvore em heap."""
    v, f, th, lv = c["BASE"], c["FEAT"], c["THR"], c["LEAF"]
    for t in range(len(lv) // 8):
        i = 0
        for _ in range(3):
            i = 2 * i + (1 if x[f[t * 7 + i]] <= th[t * 7 + i] else 2)
        v += lv[t * 8 + i - 7]
    return v


def load_gd(path):
    """Le as const de uma linha do ValueModel.gd (valores em JSON)."""
    c = {}
    for line in open(path, encoding="utf-8"):
        if line.startswith("const "):
            name, val = line[6:].split(" = ", 1)
            c[name] = json.loads(val)
    return c


def export_gd(path, X, td, k, n_games):
    """§79: GBR do alvo saldo nas features EXPORT -> GDScript. Arvore vira heap completo
    de profundidade 3 (folha precoce = sempre esquerda, valor copiado pra baixo)."""
    Xe = X[:, [FULL_NAMES.index(n) for n in EXPORT]]
    m = GradientBoostingRegressor(n_estimators=200, max_depth=3, learning_rate=0.05, min_samples_leaf=20).fit(Xe, td)
    def num(v):  # decimal fixo: sem expoente (GDScript e JSON leem igual)
        s = ("%.15f" % v).rstrip("0").rstrip(".")
        return "0" if s in ("", "-0") else s
    feat, thr, leaf = [], [], []
    for est in m.estimators_[:, 0]:
        t = est.tree_
        f, th, lv = [0] * 7, [1e9] * 7, [0.0] * 8

        def walk(node, h):
            if h >= 7:
                lv[h - 7] = float(t.value[node][0][0]) * m.learning_rate
            elif t.children_left[node] != -1:
                f[h], th[h] = int(t.feature[node]), float(t.threshold[node])
                walk(t.children_left[node], 2 * h + 1)
                walk(t.children_right[node], 2 * h + 2)
            else:
                walk(node, 2 * h + 1)
                walk(node, 2 * h + 2)
        walk(0, 0)
        feat += f
        thr += th
        leaf += lv
    c = {"BASE": float(num(float(m.init_.constant_[0][0]))), "FEAT": feat,
         "THR": [float(num(v)) for v in thr], "LEAF": [float(num(v)) for v in leaf]}
    diff = np.abs(m.predict(Xe) - np.array([gd_predict(c, x) for x in Xe]))
    print("export: %d arvores, R2 treino %.3f, |heap - sklearn| max %.2e (>1e-6 em %d linhas)" % (
        len(leaf) // 8, r2_score(td, m.predict(Xe)), diff.max(), int((diff > 1e-6).sum())))
    lines = ["# Gerado por tools/batch/analysis/value_fit.py --export-gd (ESTADO §79). Nao editar a mao.",
             "# V(s) = saldo de HP (meu - dele, fracao do HP maximo) esperado daqui a K decisoes minhas.",
             "# GBR em heap: no i vai pra 2i+1 se x[FEAT] <= THR, senao 2i+2; folhas 7..14 -> LEAF.",
             "# Treino: %d decisoes de %d partidas v4 x v4 vanilla." % (len(td), n_games),
             "extends Reference",
             "const K = %d" % k,
             "const NAMES = %s" % json.dumps(EXPORT),
             "const BASE = %s" % num(c["BASE"]),
             "const FEAT = %s" % json.dumps(feat),
             "const THR = [%s]" % ", ".join(num(v) for v in thr),
             "const LEAF = [%s]" % ", ".join(num(v) for v in leaf)]
    with open(path, "w", encoding="utf-8", newline="\n") as fo:
        fo.write("\n".join(lines) + "\n")
    back = load_gd(path)
    assert back["FEAT"] == feat and len(back["THR"]) == len(thr) and back["BASE"] == c["BASE"]
    print("pesos ->", path)


def main():
    argv = sys.argv[1:]
    opt = lambda name, dflt: argv[argv.index(name) + 1] if name in argv else dflt
    k, export = int(opt("--k", 3)), opt("--export-gd", None)
    dirs = [a for i, a in enumerate(argv) if not a.startswith("--") and (i == 0 or not argv[i - 1].startswith("--"))]
    X, y, td, g, ch, base = rows(dirs, k)
    print("decisoes %d, partidas %d, vitoria de quem decide %.3f" % (len(y), len(set(g)), y.mean()))
    if len(set(g)) < 5:
        sys.exit("poucas partidas pra validar")
    idn = identity(ch)
    sets = [("base (saldo HP + tick)", base), ("so identidade", idn), ("base + identidade", np.hstack([base, idn])),
            ("completo", X), ("completo + identidade", np.hstack([X, idn]))]
    for tname, t, reg in (("vitoria, log-loss (menor melhor)", y, False),
                          ("saldo daqui a %d decisoes, R2 (maior melhor)" % k, td, True)):
        print("alvo %s; validacao por partida:   linear      GBM" % tname)
        for name, F in sets:
            print("  %-28s %9.4f %9.4f" % (name, score(t, cv(F, t, g, reg, False), reg),
                                           score(t, cv(F, t, g, reg, True), reg)))
        print("  personagem fora do treino (sem identidade), base -> completo:   linear | GBM")
        for c in sorted({a for a, _ in ch} | {b for _, b in ch}):
            te = np.array([a == c or b == c for a, b in ch])
            if te.sum() < 50 or (~te).sum() < 50 or (not reg and len(set(t[te])) < 2):
                continue
            out = []
            for gb in (False, True):
                sb = score(t[te], predict(make(reg, gb).fit(base[~te], t[~te]), base[te], reg), reg)
                sf = score(t[te], predict(make(reg, gb).fit(X[~te], t[~te]), X[te], reg), reg)
                out.append("%.4f -> %.4f" % (sb, sf))
            print("    %-8s n %6d   %s | %s" % (c, te.sum(), out[0], out[1]))
        print("  maiores pesos lineares (padronizados):", top_weights(X, t, reg))
    if export:
        export_gd(export, X, td, k, len(set(g)))

if __name__ == "__main__":
    main()
