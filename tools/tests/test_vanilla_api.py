"""O EnemyAI so pode usar o que existe no jogo INSTALADO agora.

Em release, chamar metodo que nao existe (ou ler campo que sumiu) nao da erro: segue
calado, e o lote sai verde. Caso real (ESTADO §96): a atualizacao de 2026-12-20 trouxe
`Game.reset_ghost()`, o build 134 passou a depender dele, e a de 2026-12-21 tirou.

Regra: todo nome usado depois de um ponto no mod aparece em algum script vanilla, ou e
definido no proprio mod, ou esta em ALLOWED. E todo override de game.gd tem a mesma
assinatura do vanilla.
# ponytail: confere o nome, nao o tipo do dono (x.foo passa se QUALQUER script vanilla tem foo).

Run: python tools/tests/test_vanilla_api.py [pasta_com_scripts_vanilla]
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MOD = ROOT / "mods" / "EnemyAI"
PCK_EXTRACT = ROOT / "tools" / "dump" / "pck_extract.py"

# Nomes que o vanilla nao tem e o mod pode usar. Nome novo aqui so depois de conferir.
ALLOWED = {
    # API do Godot 3.5 que o vanilla nao usa em lugar nenhum
    "is_item_disabled", "rect_pivot_offset", "to_x", "to_y", "set_font", "pop", "add_text", "push_align", "push_color", "draw_string", "content_margin_left", "add_icon_override", "darkened", "content_margin_right", "GROW_DIRECTION_BOTH", "grow_vertical", "set_script", "find_parent", "iterations_per_second", "get_signal_list",
    "get_signal_connection_list", "READ_WRITE", "seek_end", "get_class", "lightened", "get_datetime",
    "render_target_update_mode", "render_loop_enabled", "is_hovered", "set_bind_ip", "set_window_title", "window_minimized", "get_item_metadata", "set_item_metadata", "UPDATE_DISABLED", "get_path_to",
    # MultiHustle, so dentro de `if multihustle`
    "multihustle_action_button_manager", "set_active_buttons", "GetRealID", "multiHustle_CharManager",
    # Diavolo, so no teste dirigido do lote (_ai_probe_airgrab / _ai_sweep)
    "get_kc", "CallCommand", "OnAirGrab",
    # chaves criadas com ponto nos dicionarios do proprio mod (_decision_info, last_decision)
    "escape_di", "over_budget", "exploit_n",
}


def code(src):
    """Sem comentario e sem string (nome dentro de texto nao e uso)."""
    src = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', src)
    return "\n".join(l.split("#")[0] for l in src.splitlines())


def signatures(src):
    """{func: (min_args, max_args)}"""
    out = {}
    for name, args in re.findall(r"^(?:static )?func (\w+)\(([^)]*)\)", code(src), re.M):
        args = [a for a in args.split(",") if a.strip()]
        out[name] = (sum("=" not in a for a in args), len(args))
    return out


def check(vanilla_dir):
    vanilla = [p.read_text(encoding="utf-8", errors="replace") for p in Path(vanilla_dir).glob("*.gd")]
    assert len(vanilla) > 300, "extracao do .pck veio curta: %d scripts" % len(vanilla)
    known = set(ALLOWED)
    for src in vanilla:
        known.update(re.findall(r"\w+", code(src)))
    mod = {p.name: p.read_text(encoding="utf-8") for p in MOD.glob("*.gd")}
    for src in mod.values():
        known.update(re.findall(r"\b(?:func|var|const|signal|enum|class)\s+(\w+)", code(src)))
        # chave de dicionario ("nome": ... / d["nome"]) lida como d.nome
        known.update(re.findall(r'"(\w+)"\s*[:\]]', src))
        # uso protegido: has_method("x") / .get("x")
        known.update(re.findall(r'(?:has_method|get|has|set|call|call_deferred)\("(\w+)"', src))
    problems = []
    for name, src in mod.items():
        for n, line in enumerate(code(src).splitlines(), 1):
            for ident in re.findall(r"\.([A-Za-z_]\w*)", line):
                if ident not in known:
                    problems.append("%s:%d usa .%s, que nao existe no jogo instalado" % (name, n, ident))
    # §99: golpes que a previsao do rival ignora pelo nome. Se o jogo renomear um, ela volta a errar calada.
    for st in re.findall(r'"(\w+)"', re.search(r"const OPP_HATCHES = \[(.+?)\]", mod["AIController.gd"]).group(1)):
        if not list(Path(vanilla_dir).glob("*states__%s.gd" % st)):
            problems.append("OPP_HATCHES cita o golpe %s, que nao existe no jogo instalado" % st)
    # _sim_turn_taken copia o que o jogo faz quando o jogador escolhe: se ele passar a desligar outra marca, a sim tambem tem que.
    char = (Path(vanilla_dir) / "characters__BaseChar.gd").read_text(encoding="utf-8", errors="replace")
    chosen = code(re.search(r"^func on_action_selected\(.*?(?=^func )", char, re.M | re.S).group(0))
    marks = set(re.findall(r"^\t(\w+) = false", chosen, re.M))
    if marks != {"state_interruptable", "state_hit_cancellable"}:
        problems.append("on_action_selected do jogo desliga %s; conferir _sim_turn_taken" % sorted(marks))
    base = signatures((Path(vanilla_dir) / "game.gd").read_text(encoding="utf-8", errors="replace"))
    for fn, sig in signatures(mod["game.gd"]).items():
        if fn in base and base[fn] != sig:
            problems.append("game.gd: %s%s nao bate com o vanilla %s" % (fn, sig, base[fn]))
    return problems


def main():
    if len(sys.argv) > 1:
        problems = check(sys.argv[1])
    else:
        with tempfile.TemporaryDirectory() as d:
            subprocess.run([sys.executable, str(PCK_EXTRACT), ".gd", d], check=True, stdout=subprocess.DEVNULL)
            problems = check(d)
    assert not problems, "\n".join(problems)
    print("test_vanilla_api: OK")


if __name__ == "__main__":
    main()
