"""Simulacao pros 2 lados: o oponente fantasma agora tambem recebe "extra"
(feint/juke_dir), nao so action/data -- mirrored.

Antes, eval_move so setava opponent.queued_action/queued_data; o oponente
simulado nunca feintava nem jukeava, mesmo quando a propria previsao da IA
(_get_best_move chamado pro id do oponente) ja tinha concluido que a melhor
jogada dele envolvia isso. Duas pecas:

1. _extra_from_choice: reconstroi o extra de um "choice" (dict que
   get_best_move_optimized devolve) -- usado tanto pro proprio queued_extra
   final quanto pro extra do oponente previsto.
2. O opponent_extra so e setado no ghost quando None e passado explicitamente
   (None = "nao mexe", igual sempre foi) -- e o que garante que a IA crua
   (get_best_move/evaluate_button, que nunca passam esse argumento) continua
   byte a byte identica.
"""


def extra_from_choice(choice, di, feints_available):
    e = {"DI": di, "feint": choice.get("feint", False) if feints_available > 0 else False,
         "prediction": -1, "reverse": False}
    juke_dir = choice.get("juke_dir")
    if juke_dir is not None:
        e["juke_dir"] = juke_dir
    return e


def resolve_opponent_queued_extra(current_ghost_extra, opponent_extra):
    """Mirrors: if opponent_extra != null: opponent.queued_extra = opponent_extra
    -- senao o campo no ghost fica exatamente como estava (nao mexe)."""
    return opponent_extra if opponent_extra is not None else current_ghost_extra


def main():
    # sem feints disponiveis -> feint sempre False, mesmo se o choice pediu
    e = extra_from_choice({"feint": True, "action": "Swipe"}, di={"x": 0, "y": 0}, feints_available=0)
    assert e["feint"] is False

    # com feints disponiveis -> respeita o choice
    e = extra_from_choice({"feint": True, "action": "Swipe"}, di={"x": 0, "y": 0}, feints_available=1)
    assert e["feint"] is True

    # choice sem juke_dir -> chave nem aparece no extra final
    e = extra_from_choice({"feint": False, "action": "Idle"}, di={"x": 0, "y": 0}, feints_available=1)
    assert "juke_dir" not in e

    # choice com juke_dir -> propaga
    e = extra_from_choice({"feint": False, "action": "Swipe", "juke_dir": {"x": 1, "y": 0}},
                           di={"x": 0, "y": 0}, feints_available=1)
    assert e["juke_dir"] == {"x": 1, "y": 0}

    # seguranca pro baseline cru: quem nunca passa opponent_extra (None) nao
    # muda nada do que ja estava no ghost
    stale_from_last_resync = {"DI": {"x": 1, "y": 0}, "feint": True}
    assert resolve_opponent_queued_extra(stale_from_last_resync, None) is stale_from_last_resync

    # v2 passando uma previsao real -> substitui
    predicted = {"DI": {"x": 0, "y": 0}, "feint": False, "juke_dir": {"x": -1, "y": 0}}
    assert resolve_opponent_queued_extra(stale_from_last_resync, predicted) is predicted

    print("two-sided extra: ok")


if __name__ == "__main__":
    main()
