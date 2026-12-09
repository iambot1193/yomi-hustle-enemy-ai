"""Gera os graficos SVG do README (so stdlib). Numeros copiados de docs/ESTADO_ATUAL.md §84-§86.

uso: python tools/media/charts.py   -> docs/media/*.svg
"""
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "docs", "media")
BLUE, INK, INK2, GRID, BG = "#257de0", "#191919", "#666666", "#e5e5e5", "#ffffff"
FONT = "font-family='-apple-system,Segoe UI,Helvetica,Arial,sans-serif'"


def svg(w, h, body, title):
    return (f"<svg xmlns='http://www.w3.org/2000/svg' width='{w}' height='{h}' viewBox='0 0 {w} {h}' {FONT}>"
            f"<title>{title}</title><rect width='{w}' height='{h}' rx='8' fill='{BG}'/>{body}</svg>")


def text(x, y, s, size=13, fill=INK, anchor="start", weight="normal"):
    return f"<text x='{x}' y='{y}' font-size='{size}' fill='{fill}' text-anchor='{anchor}' font-weight='{weight}'>{s}</text>"


def bar(x, y, w, h):  # canto arredondado so na ponta do dado
    r = min(4, w / 2)
    return (f"<path d='M{x},{y} H{x + w - r} Q{x + w},{y} {x + w},{y + r} V{y + h - r} "
            f"Q{x + w},{y + h} {x + w - r},{y + h} H{x} Z' fill='{BLUE}'/>")


def ladder():
    rows = [("Medium x Easy", 17), ("Hard x Medium", 16), ("Boss x Hard", 13)]
    W, L, R, top, rh = 640, 130, 60, 70, 44
    pw = W - L - R
    sx = lambda v: L + pw * v / 100
    b = text(20, 30, "Cada nível vence o de baixo", 17, weight="600")
    b += text(20, 50, "vitórias do nível maior em 20 partidas espelhadas (IA x IA, 2026-12-08)", 12, INK2)
    for v in (0, 25, 50, 75, 100):
        b += f"<line x1='{sx(v)}' y1='{top - 6}' x2='{sx(v)}' y2='{top + rh * 3}' stroke='{GRID}'/>"
        b += text(sx(v), top + rh * 3 + 16, f"{v}%", 11, INK2, "middle")
    for i, (name, w) in enumerate(rows):
        y = top + i * rh + 8
        b += text(L - 10, y + 17, name, 13, INK, "end")
        b += bar(L, y, pw * w / 20, 24)
        b += text(sx(100 * w / 20) + 6, y + 17, f"{w}/20", 13, INK)
    x65 = sx(65)
    b += f"<line x1='{x65}' y1='{top - 10}' x2='{x65}' y2='{top + rh * 3}' stroke='{INK2}' stroke-dasharray='4 3'/>"
    b += text(x65 + 4, top - 12, "meta 65%", 11, INK2)
    return svg(W, top + rh * 3 + 30, b, "Escada de dificuldade")


def ab():
    # (rotulo, diferenca de vitorias por partida, erro padrao, n por braco) nos mesmos confrontos
    rows = [("Triagem pela mira", 0.017, 0.081, 60), ("Sem 5 penalidades", -0.006, 0.077, 80),
            ("Hard com 3 s", 0.050, 0.114, 40), ("6 golpes por decisão", -0.212, 0.108, 40)]
    W, L, R, top, rh = 640, 170, 40, 78, 40
    pw = W - L - R
    sx = lambda v: L + pw * (v + 0.5)  # eixo -50 .. +50 pontos percentuais
    b = text(20, 30, "Testes A/B contra a IA original", 17, weight="600")
    b += text(20, 50, "mudança na taxa de vitória, mesmos confrontos e sementes; barra = IC 95%", 12, INK2)
    for v in (-0.5, -0.25, 0, 0.25, 0.5):
        b += f"<line x1='{sx(v)}' y1='{top - 8}' x2='{sx(v)}' y2='{top + rh * len(rows)}' stroke='{INK2 if v == 0 else GRID}'/>"
        b += text(sx(v), top + rh * len(rows) + 16, f"{v * 100:+.0f} pp" if v else "0", 11, INK2, "middle")
    for i, (name, d, se, n) in enumerate(rows):
        y = top + i * rh + rh / 2
        lo, hi = max(-0.5, d - 1.96 * se), min(0.5, d + 1.96 * se)
        b += text(L - 12, y + 4, name, 13, INK, "end")
        b += f"<line x1='{sx(lo)}' y1='{y}' x2='{sx(hi)}' y2='{y}' stroke='{BLUE}' stroke-width='2'/>"
        b += f"<circle cx='{sx(d)}' cy='{y}' r='5' fill='{BLUE}' stroke='{BG}' stroke-width='2'/>"
        b += text(sx(hi) + 8, y + 4, f"{d * 100:+.0f} pp (n={n})", 11, INK2)
    return svg(W, top + rh * len(rows) + 30, b, "Testes A/B contra a IA original")


def timing():
    # mediana e p95 em segundos por decisao (docs/ESTADO_ATUAL.md §85/§86)
    rows = [("Nossa IA, Hard", 0.91, 2.41), ("Nossa IA, Boss", 1.4, 5.3), ("IA original", 1.37, 5.25)]
    W, L, R, top, rh = 640, 130, 60, 70, 44
    pw, mx = W - L - R, 6
    sx = lambda v: L + pw * v / mx
    b = text(20, 30, "Tempo por decisão", 17, weight="600")
    b += text(20, 50, "ponto = mediana, barra até o p95; Boss medido com 1 jogo aberto, os outros com 6 em paralelo", 12, INK2)
    for v in range(0, mx + 1):
        b += f"<line x1='{sx(v)}' y1='{top - 6}' x2='{sx(v)}' y2='{top + rh * 3}' stroke='{GRID}'/>"
        b += text(sx(v), top + rh * 3 + 16, f"{v} s", 11, INK2, "middle")
    for i, (name, med, p95) in enumerate(rows):
        y = top + i * rh + 8
        b += text(L - 10, y + 17, name, 13, INK, "end")
        b += f"<rect x='{L}' y='{y + 8}' width='{pw * p95 / mx}' height='8' rx='4' fill='{BLUE}' opacity='0.35'/>"
        b += f"<circle cx='{sx(med)}' cy='{y + 12}' r='6' fill='{BLUE}' stroke='{BG}' stroke-width='2'/>"
        b += text(sx(p95) + 6, y + 17, f"{med:.1f} / {p95:.1f} s".replace(".", ","), 12, INK2)
    return svg(W, top + rh * 3 + 30, b, "Tempo por decisão")


os.makedirs(OUT, exist_ok=True)
for name, f in (("ladder", ladder), ("ab_tests", ab), ("timing", timing)):
    open(os.path.join(OUT, name + ".svg"), "w", encoding="utf8").write(f())
    print("ok", name)
