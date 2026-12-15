"""Observador de partida (F0 do docs/OBSERVADOR_PLANO.md).

Estrutural no .gd (mesmo estilo dos outros test_*.py) + o leitor
tools/analysis/observe.py contra um jsonl sintetico com resposta conhecida.

O que isto trava:
- todo evento do Observer passa pelo guard `_live()` (ghost e replay
  pos-partida/undo disparam os mesmos ganchos -- loop do §23);
- `_live()` olha ReplayManager.playback, nao resimulating (a IA liga
  resimulating dentro de make_move);
- todo override no game.gd chama o pai (sem isso parry/clash/undo quebram);
- Observer nasce antes dos AIControllers (snapshot antes da decisao);
- `ready` exige not busy_interrupt (vies de vantagem de frame);
- metricas do observe.py: palpite, previsto x real, acts == frames.

Run: python tools/tests/test_observer.py
"""
import importlib.util
import json
import re
import tempfile
from pathlib import Path

ROOT = Path(r"D:\dev\yomi hustle")
MOD = ROOT / "mods" / "EnemyAI"


def body_of(src, name):
    out, inside = [], False
    for line in src.splitlines():
        if re.match(r"func %s\(" % re.escape(name), line):
            inside = True
            continue
        if inside:
            if line.startswith("func "):
                break
            out.append(line)
    assert out, "func %s not found" % name
    return "\n".join(l.split("#")[0] for l in out)


def structural():
    obs = (MOD / "Observer.gd").read_text(encoding="utf-8")
    game = (MOD / "game.gd").read_text(encoding="utf-8")
    ai = (MOD / "AIController.gd").read_text(encoding="utf-8")

    live = body_of(obs, "_live")
    assert "ReplayManager.playback" in live and "resimulating" not in live, \
        "_live deve olhar playback (nao resimulating, que a IA liga no make_move)"
    ready = body_of(obs, "_ready")
    assert "is_ghost" in ready and "ReplayManager.playback" in ready

    for fn in ("_on_turn", "on_act", "on_parry", "on_block", "on_clash", "on_undo", "on_tick", "end"):
        b = body_of(obs, fn).strip()
        assert "_live()" in b.splitlines()[0] or "_live()" in b.splitlines()[0:2][-1], \
            "%s deve comecar pelo guard _live()" % fn

    assert "not p.busy_interrupt" in body_of(obs, "_scan"), "ready sem busy_interrupt enviesa a vantagem"
    # build 52: hit_cancellable liga no impacto, turno so abre com hitlag 0
    # (build 51: atacante "pronto" 4 ticks antes do turno em 69/193 golpes)
    assert "p.state_hit_cancellable and p.hitlag_ticks <= 0" in body_of(obs, "_scan")
    # F1 (2026-10-30): o lado que age no turno do oponente so fica pronto entre
    # a abertura do turno e a selecao -- on_tick sozinho nunca via (vantagem
    # 19/199 contra a sim). E o golpe final acaba a partida dentro do tick.
    for fn in ("on_tick", "_on_turn", "end"):
        assert "_scan()" in body_of(obs, fn), "%s deve chamar _scan()" % fn
    t = body_of(obs, "_on_turn")
    assert t.index("_scan()") < t.index('"ev": "turn"'), "_scan antes do snapshot do turno"
    e = body_of(obs, "end")
    assert e.index("_scan()") < e.index('"match_end"'), "_scan antes do match_end"

    # nenhuma escrita em lutador/jogo: so leitura
    for pat in (r"\bp\.\w+\s*=[^=]", r"game\.\w+\s*=[^=]", r"player\.\w+\s*=[^=]"):
        assert not re.search(pat, "\n".join(l.split("#")[0] for l in obs.splitlines())), \
            "Observer escreve em estado do jogo: %s" % pat

    for fn, parent in (("on_parry", ".on_parry(parrier)"), ("on_block", ".on_block(blocker)"),
                       ("on_clash", ".on_clash()"), ("undo", ".undo(cut)"),
                       ("simulate_one_tick", ".simulate_one_tick()"),
                       ("on_player_acted", ".on_player_acted(action, data, extra, player)")):
        assert parent in body_of(game, fn), "%s nao chama o pai" % fn

    r = body_of(game, "_ready")
    assert r.index("Observer.gd") < r.index("AIController.tscn"), "Observer tem que nascer antes dos AIControllers"
    assert "if not is_ghost" in r.split("Observer.gd")[0]

    # observer so e chamado depois do guard de ghost em on_player_acted
    acted = body_of(game, "on_player_acted")
    assert acted.index("is_ghost") < acted.index("_observer.on_act")

    # observer.end so depois do check de assinatura (game_won repete no loop)
    won = body_of(game, "_ai_on_game_won")
    assert won.index("_LAST_MATCH_SIG_KEY) == sig") < won.index("_observer.end")

    fin = body_of(ai, "_finish_move")
    assert "last_decision.t = game.current_tick" in fin
    assert "if optimized:" in fin.split("last_decision.sim")[0], "sim previsto so em v3/v4"
    ev3 = body_of(ai, "_eval_move_v3_body")
    assert "_sim_record[" in ev3 and '"frame_advantage":frame_advantage' in ev3
    # v1 crua intocada (§27)
    assert "_sim_record" not in body_of(ai, "eval_move")


def synthetic():
    def snap(hp, st="Wait"):
        return {"st": st, "sf": 0, "x": 0, "y": 0, "vx": 0, "vy": 0, "face": 1, "hp": hp, "meter": 0,
                "supers": 0, "bursts": 1, "air": 2, "feints": 2, "combo": 0, "hurt": False, "ground": True,
                "wall": False, "bstun": 0, "hitlag": 0, "init": False, "busy": False, "penalty": 0}

    evs = [
        {"ev": "match_start", "t": 0, "build": "x", "chars": {}, "seats": {}},
        # turno 1: P1 e P2 em chamadas separadas no mesmo tick -> 1 turno so
        {"ev": "turn", "t": 10, "who": [1], "p1": snap(1000), "p2": snap(1000), "objs": []},
        {"ev": "turn", "t": 10, "who": [1, 2], "p1": snap(1000), "p2": snap(1000), "objs": []},
        {"ev": "act", "t": 10, "p": 1, "a": "Slash", "d": None, "x": None},
        {"ev": "act", "t": 10, "p": 2, "a": "Swipe", "d": None, "x": None,
         "ai": {"engine": "v4", "ms": 500, "over_budget": False, "v4_path": "mixed", "opp_pred": "Slash",
                "sim": {"dmg_dealt": 100, "dmg_taken": 0, "frame_adv": 5}}},
        {"ev": "tl", "t": 15, "p": 1, "hp": 900, "st": "HurtGrounded", "combo": 0},
        {"ev": "ready", "t": 20, "p": 2},
        {"ev": "ready", "t": 25, "p": 1},
        # turno 2: palpite errado, sim previu 0 e real foi 0
        {"ev": "turn", "t": 30, "who": [1, 2], "p1": snap(900), "p2": snap(1000), "objs": []},
        {"ev": "act", "t": 30, "p": 1, "a": "ParryHigh", "d": None, "x": None},
        {"ev": "act", "t": 30, "p": 2, "a": "Grab", "d": None, "x": None,
         "ai": {"engine": "v4", "ms": 2000, "over_budget": True, "v4_path": "pure", "opp_pred": "Slash",
                "sim": {"dmg_dealt": 150, "dmg_taken": 0, "frame_adv": 0}}},
        {"ev": "ready", "t": 40, "p": 1},
        {"ev": "ready", "t": 40, "p": 2},
        {"ev": "match_end", "t": 50, "winner": 2, "hp": {"1": 750, "2": 1000},
         "acts": {"1": 2, "2": 2}, "frames": {"1": 2, "2": 2}, "turns": 2, "obs_cost_us": 1200, "replay": "r"},
    ]
    with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False, encoding="utf-8") as f:
        f.write("\n".join(json.dumps(e) for e in evs))
        path = f.name

    spec = importlib.util.spec_from_file_location("observe", ROOT / "tools" / "analysis" / "observe.py")
    ob = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ob)
    m = ob.metrics(ob.load(path))

    assert len(m["turns"]) == 2, "turn duplicado no mesmo tick deve virar 1 turno"
    assert m["pred"] == (1, 2), m["pred"]
    s1, s2 = m["sim"]
    assert s1["dealt"] == (100, 100) and s1["taken"] == (0, 0) and s1["fa"] == (5, 5), s1
    assert s2["dealt"] == (150, 150) and s2["fa"] == (0, 0), s2  # 900 -> 750 no match_end
    e = m["engines"]["v4"]
    assert e["n"] == 2 and e["over"] == 1 and e["paths"] == {"mixed": 1, "pure": 1}
    assert m["end"]["acts"] == m["end"]["frames"]
    # vantagem cortada na janela da sim: combo longo (oponente pronto em +72)
    # vira fim da janela (21) - eu pronto (10) = +11, igual a sim calcularia
    assert ob.capped_adv(0, 10, 72, 21) == 11
    assert ob.capped_adv(0, 30, 72, 21) == 0      # eu passo da janela: ela estende ate mim
    assert ob.capped_adv(0, 10, 15, 21) == 5      # dentro da janela: valor cru
    assert ob.capped_adv(0, None, 15, 21) is None
    assert ob.matrix_kind([[10, 12], [5, 3]]) == "dominante"
    assert ob.matrix_kind([[10, 10.5], [3, 3]]) == "colunas iguais"
    assert ob.matrix_kind([[10, -5], [-5, 10]]) == "conflito"
    ob.main([path])  # imprime sem quebrar
    Path(path).unlink()


if __name__ == "__main__":
    structural()
    synthetic()
    print("test_observer: OK")
