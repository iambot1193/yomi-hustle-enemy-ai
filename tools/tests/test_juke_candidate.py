"""Uso de Juke pela IA -- mirrored.

Juke (hoje so existe no Mutant -- juke_pips/juke_dir sao campos da subclasse
Beast.gd, Fighter/BaseChar nao tem nada disso) reposiciona o lutador durante
QUALQUER acao nao-defensiva (menos DashBackward), sem gastar turno proprio.
Isso faz um ataque que normalmente nao alcancaria passar a alcancar -- por
isso vale tentar como uma variante extra em cima do candidato que ja venceu
a fase 2, nao como um botao novo.

Custo minimo de um juke lateral e 2 pips (Beast.gd:JUKE_PIPS_PER_USE) --
gate conservador aqui, a simulacao real (eval_move) decide o resto.
"""


def can_juke(juke_pips):
    """juke_pips vem de evaluee.get("juke_pips") -- None pra quem nao tem
    Juke (todo personagem exceto Mutant), inteiro caso contrario."""
    return juke_pips is not None and juke_pips >= 2


def juke_direction(opponent_x, evaluee_x):
    return -1 if opponent_x < evaluee_x else 1


def should_try_juke(bucket, action_name, data):
    """Mesma restricao que a UI aplica (MutantExtra.gd:is_invalid_state):
    sem Juke em balde defender (Block/Parry/Roll/Dodge) nem em DashBackward.
    data precisa existir (candidato sem data nao tem o que re-simular)."""
    return bucket != "defend" and action_name != "DashBackward" and data is not None


def main():
    # sem juke_pips (maioria dos personagens) -> nunca tenta
    assert can_juke(None) is False
    # pips insuficientes pro custo minimo (lateral = 2)
    assert can_juke(0) is False
    assert can_juke(1) is False
    # pips suficientes
    assert can_juke(2) is True
    assert can_juke(6) is True

    # direcao sempre aponta pro oponente (juke lateral de aproximacao)
    assert juke_direction(opponent_x=100, evaluee_x=0) == 1
    assert juke_direction(opponent_x=0, evaluee_x=100) == -1

    # balde defender nunca tenta juke (UI nao permite Juke + Defense)
    assert should_try_juke("defend", "Block", {"x": 0}) is False
    # DashBackward e bloqueado no proprio motor (Beast.gd:process_extra)
    assert should_try_juke("attack", "DashBackward", {"x": 0}) is False
    # sem data (candidato vazio) nao ha o que re-simular
    assert should_try_juke("attack", "Swipe", None) is False
    # caso normal: ataque ou movimento, com data -> tenta
    assert should_try_juke("attack", "Swipe", {"x": 0}) is True
    assert should_try_juke("movement", "Jump", {"x": 1, "y": 0}) is True

    print("juke candidate: ok")


if __name__ == "__main__":
    main()
