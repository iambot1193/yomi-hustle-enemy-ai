"""Filtro por balde da fase 1 de get_best_move_optimized -- mirrored.

Antes desta mudanca, fase 1 avaliava TODO botao elegivel (independente de
contexto): defesa mesmo sem ameaca chegando, ataque mesmo fora de alcance.
O filtro novo classifica cada botao num balde (defender/atacar/mover) usando
dados que ja existem no motor de frame data -- nenhuma funcao nova precisa
ser inventada pra isso, so reaproveitada:

- DEFENDER (_is_defensive por nome): so entra se ja existe ameaca chegando
  (_incoming_threat, calculado UMA vez por decisao, nao por botao).
- ATACAR (tem hitbox com dano, via _state_frame_data): so entra se o alcance
  provavelmente fecha a tempo -- mesma formula que _score_by_frame_data ja
  usa (gap_at_hit = gap - closing_speed*startup; reach >= gap_at_hit).
- MOVER (o resto): nunca filtrado, sempre barato, sempre considerado.
"""


def gap_at_hit(gap, closing_speed, startup, state_advance=0.0):
    return gap - closing_speed * startup - state_advance


def bucket_and_skip(is_defensive, damage, reach, startup, gap, closing_speed, threatened, state_advance=0.0):
    """Devolve (balde, skip). skip=True significa "nem entra na fase 1"."""
    if is_defensive:
        return "defend", not threatened
    if damage > 0:
        return "attack", reach < gap_at_hit(gap, closing_speed, startup, state_advance)
    return "movement", False


def combined_threatened(reactive_threatened, predicted_damage, predicted_reach, gap):
    """threatened final usado pelo balde DEFENDER: reativo (_incoming_threat,
    ja cobre golpe/projetil ja comprometido AGORA) OU a leitura que o proprio
    motor sim ja fez do que o oponente vai fazer (opponent_action/data -- muito
    mais precisa que o chute cego de pior-caso que _incoming_threat faz sozinho
    quando nao tem essa previsao a disposicao)."""
    if reactive_threatened:
        return True
    return predicted_damage > 0 and predicted_reach >= gap


def main():
    # defensivo: sem ameaca, fora; com ameaca, dentro
    bucket, skip = bucket_and_skip(True, 0, 0, 0, 100, 0, False)
    assert bucket == "defend" and skip is True, (bucket, skip)
    bucket, skip = bucket_and_skip(True, 0, 0, 0, 100, 0, True)
    assert bucket == "defend" and skip is False, (bucket, skip)

    # ataque cujo alcance NAO fecha a tempo (parado, gap grande, hitbox curta) -> fora
    bucket, skip = bucket_and_skip(False, 20, reach=50, startup=5, gap=200, closing_speed=0, threatened=False)
    assert bucket == "attack" and skip is True, (bucket, skip)

    # mesmo ataque, mas fechando rapido o suficiente (closing_speed alto) -> dentro
    bucket, skip = bucket_and_skip(False, 20, reach=50, startup=5, gap=200, closing_speed=40, threatened=False)
    assert bucket == "attack" and skip is False, (bucket, skip)
    # gap_at_hit = 200 - 40*5 = 0, reach(50) >= 0 -> confirma a conta

    # ataque cujo alcance ja cobre o gap sem precisar fechar -> dentro
    bucket, skip = bucket_and_skip(False, 20, reach=250, startup=5, gap=200, closing_speed=0, threatened=False)
    assert bucket == "attack" and skip is False, (bucket, skip)

    # golpe com dash embutido (state_advance) mas parado (closing_speed=0):
    # sem contar o avanco do proprio estado, ficaria fora (reach 50 < gap 200);
    # contando, o avanco cobre o resto (150) e ele entra
    bucket, skip = bucket_and_skip(False, 20, reach=50, startup=5, gap=200, closing_speed=0, threatened=False, state_advance=0)
    assert bucket == "attack" and skip is True, (bucket, skip)
    bucket, skip = bucket_and_skip(False, 20, reach=50, startup=5, gap=200, closing_speed=0, threatened=False, state_advance=150)
    assert bucket == "attack" and skip is False, (bucket, skip)

    # movimento: nunca excluido, com ou sem ameaca, perto ou longe
    for threatened in (True, False):
        bucket, skip = bucket_and_skip(False, 0, 0, 0, 999, 0, threatened)
        assert bucket == "movement" and skip is False, (bucket, skip, threatened)

    # reativo ja detectou (golpe/projetil ja comprometido) -> ameaca, sem
    # depender da previsao
    assert combined_threatened(True, 0, 0, 100) is True

    # nada reativo, previsao diz que o oponente vai continuar parado/sem golpe
    assert combined_threatened(False, 0, 0, 100) is False

    # nada reativo, previsao tem golpe mas nao alcanca a tempo
    assert combined_threatened(False, 20, 50, gap=100) is False

    # o caso que faltava: oponente ainda nao comprometido com nada agora (por
    # isso reativo=False) mas a leitura do motor sim ja concluiu que a melhor
    # jogada dele e um golpe que alcanca -- e exatamente o que _incoming_threat
    # sozinho nao ve (so pega golpe ja em andamento ou scan cego limitado a
    # "oponente livre pra agir JA")
    assert combined_threatened(False, 20, 150, gap=100) is True

    print("bucket prefilter: ok")


if __name__ == "__main__":
    main()
