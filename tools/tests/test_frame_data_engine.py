"""Motor de frame data (AIController._score_by_frame_data e vizinhas) -- espelhado.

O motor decide sem simular: le start_tick/x/width/damage/plus_frames das
hitboxes do proprio estado. Propriedades que tem que valer, senao ele nao e uma
alternativa honesta a simulacao, e o duelo (secao 13) mede ruido:

1. Um golpe que ALCANCA vence um que nao alcanca -- independente do dano do
   segundo. Sem isso vira o bug herdado do eval (secao 12.3): fora de alcance
   todo mundo empata em dano 0 e ganha quem anda mais.
2. Entre dois que alcancam, startup e risco: mesmo dano, o mais rapido vence.
3. Fora de alcance, quanto MENOS falta melhor -- a ordem tem que ser continua,
   nao um degrau, ou a IA nunca se aproxima.
4. Com ameaca chegando, o defensivo passa na frente. E o bonus tem que ser
   grande o bastante pra virar a decisao contra um golpe medio, e nao tao
   grande que a IA bloqueie contra nada.
5. Golpe marcado punivel no bloqueio (Hitbox.block_punishable) perde pontos --
   senao a IA nunca sabe que se expos.
6. Agarrao (ThrowBox, damage 0 na propria hitbox) tem que pontuar pelo dano do
   estado de followup, nao por 0 -- ou ele nunca ataca nem defende agarrao.
7. Ameaca antecipada: o oponente livre pra agir com um golpe que alcanca conta
   como ameaca ANTES de ele comecar a animacao -- e a diferenca real contra o
   motor de simulacao, que sempre le a jogada do oponente antes de responder.
8. Dado de bloqueio (_defensive_data): ParryHigh/ParryLow so tem a string
   placeholder "Parry" como variante enumeravel. Sem tratamento especial isso
   vira data=None (nenhuma variante sobra) e o bloqueio nao bloqueia nada --
   e a altura tem que casar com a ameaca (High/Low sao exclusivos).
"""

W_DAMAGE, W_PLUS, W_STARTUP, W_GAP, W_DEFEND, W_PUNISH = 1.0, 2.0, 3.0, 0.05, 60.0, 25.0
THREAT_FRAMES = 8
GRAB_FALLBACK = 40


def score(info, gap, closing=0.0, threatened=False, defensive=False, advance=0.0):
    """_score_by_frame_data, linha por linha."""
    if info["damage"] > 0:
        gap_at_hit = gap - closing * info["startup"]
        if info["reach"] >= gap_at_hit:
            s = info["damage"] * W_DAMAGE + info["plus"] * W_PLUS - info["startup"] * W_STARTUP
            if info.get("punishable"):
                s -= W_PUNISH
        else:
            s = -(gap_at_hit - info["reach"]) * W_GAP
    else:
        s = min(advance, max(gap, 0.0)) * W_GAP
    if defensive:
        s += W_DEFEND if threatened else -W_GAP
    return s


def dash_advance(dir_x, dash_speed, dash_speed_string="0"):
    """_dash_advance: a forca do Dash.gd vanilla mora no codigo, nao em force_speed."""
    by_string = float(dash_speed_string)
    return dir_x * (by_string if by_string != 0 else float(dash_speed))


def defend(threatened, confirmed, last_was_defensive):
    """_frame_data_move: ameaca so adivinhada defende uma vez, nao duas seguidas."""
    return threatened and (confirmed or not last_was_defensive)


def move(startup, reach, damage, plus=0, punishable=False, hit_height=None):
    return {"startup": startup, "reach": reach, "damage": damage, "plus": plus,
            "punishable": punishable, "hit_height": hit_height}


def grab_damage(follow_state_damages):
    """_grab_damage: melhor dano entre os followups nomeados, ou o fallback."""
    best = max(follow_state_damages) if follow_state_damages else 0
    return best if best > 0 else GRAB_FALLBACK


def incoming_threat(opp_active_move, opp_active_left, gap_active,
                     projectile_frames=None, opp_free=False,
                     opp_candidate_moves=None, gap_now=None):
    """_incoming_threat: reativo (golpe ja ligado, projetil no ar) OU
    antecipado (oponente livre e com um candidato que alcanca). Devolve
    {"threatened", "hit_height"}, nao so bool -- a altura viaja junto pro
    _defensive_data escolher o lado certo do bloqueio."""
    if opp_active_move and opp_active_move["damage"] > 0:
        if 0 <= opp_active_left <= THREAT_FRAMES and opp_active_move["reach"] >= gap_active:
            return {"threatened": True, "hit_height": opp_active_move["hit_height"]}
    if projectile_frames is not None and 0 <= projectile_frames <= THREAT_FRAMES:
        return {"threatened": True, "hit_height": HIGH}
    if opp_free and opp_candidate_moves:
        for m in opp_candidate_moves:
            if m["damage"] > 0 and m["startup"] <= THREAT_FRAMES and m["reach"] >= gap_now:
                return {"threatened": True, "hit_height": m["hit_height"]}
    return {"threatened": False, "hit_height": -1}


HIGH, MID, LOW = 0, 1, 2  # Hitbox.HitHeight


def defensive_data(has_parry_placeholder, threat_hit_height):
    """_defensive_data: so age quando o botao so oferece o placeholder "Parry"
    (ParryHigh/ParryLow); qualquer outra coisa (Roll/Dodge com dado real)
    devolve None e quem chama cai no _pick_variant normal."""
    if not has_parry_placeholder:
        return None
    y = 1 if threat_hit_height == LOW else 0
    return {"Block Height": {"y": y}, "Melee Parry Timing": {"count": 1}}


def main():
    jab = move(startup=4, reach=90, damage=20)
    heavy = move(startup=12, reach=70, damage=60)
    gap = 80.0

    # 1. o jab alcanca (90 >= 80), o heavy nao (70 < 80): o jab vence mesmo
    #    valendo um terco do dano
    assert score(jab, gap) > score(heavy, gap), (score(jab, gap), score(heavy, gap))
    assert score(heavy, gap) < 0, "fora de alcance tem que ser penalidade, nao premio"

    # 2. mesmo dano e alcance, startup decide
    fast, slow = move(4, 90, 30), move(10, 90, 30)
    assert score(fast, gap) > score(slow, gap)
    assert score(fast, gap) - score(slow, gap) == (10 - 4) * W_STARTUP

    # 3. fora de alcance a ordem e continua: faltar 10 pontua melhor que faltar 50
    perto, longe = move(6, 70, 40), move(6, 30, 40)
    assert score(perto, gap) > score(longe, gap)

    # e a aproximacao do oponente conta: se ele vem a 5/frame, em 6 frames de
    # startup o gap de 80 vira 50 e o golpe de alcance 70 passa a conectar
    assert score(perto, gap, closing=5.0) > 0, "closing speed tem que fechar a conta"

    # 4. ameaca: o bloqueio (sem hitbox, avanco 0) vira a melhor escolha contra
    #    um golpe medio que conecta...
    block = move(0, 0, 0)
    assert score(block, gap, threatened=True, defensive=True) > score(jab, gap)
    # ...e sem ameaca ele volta pro fim da fila
    assert score(block, gap) < score(jab, gap)

    # 5. sem hitbox pontua por avanco, limitado pelo gap: passar por cima do
    #    oponente nao pode valer mais do que chegar nele
    dash_curto, dash_longo = 40.0, 500.0
    assert score(block, gap, advance=dash_curto) < score(block, gap, advance=dash_longo)
    assert score(block, gap, advance=dash_longo) == gap * W_GAP
    # e ficar parado nao pontua
    assert score(block, gap, advance=0.0) == 0.0

    # 6. golpe punivel no bloqueio perde pontos, mas sem virar a decisao sozinho
    #    contra um golpe claramente melhor (a penalidade e um desempate, nao veto)
    risky = move(startup=4, reach=90, damage=20, punishable=True)
    assert score(risky, gap) == score(jab, gap) - W_PUNISH
    safe_weak, risky_strong = move(4, 90, 15), move(4, 90, 50, punishable=True)
    assert score(risky_strong, gap) > score(safe_weak, gap), "dano grande ainda vence apesar da penalidade"

    # 7. longe e sem ameaca, correr ganha do parry (§96: a corrida valia 0, empatava com o
    #    parry, e o parry e o 1o botao da lista: Ninja x Ninja ficou 721 turnos em parry)
    longe_gap = 286.0
    corre = score(block, longe_gap, advance=dash_advance(1, 11))
    assert corre > score(block, longe_gap) > score(block, longe_gap, defensive=True)
    assert score(block, longe_gap, advance=dash_advance(-1, 11)) < 0, "correr pra tras nao aproxima"
    assert dash_advance(1, 100, "12.5") == 12.5, "dash_speed_string vence quando nao e 0"
    # ameaca adivinhada nao segura a IA em parry pra sempre; a confirmada segura
    assert defend(True, False, False) and not defend(True, False, True) and defend(True, True, True)

    print("score: ok")

    # --- agarrao ---
    # o followup real (ForwardThrow etc.) tem prioridade sobre o fallback
    assert grab_damage([50, 30]) == 50
    # nenhum followup resolvido (BiteGrab/CommandGrab sem os campos nomeados) ->
    # fallback, nao zero -- e o bug que motivou o conserto
    assert grab_damage([]) == GRAB_FALLBACK
    assert grab_damage([0, 0]) == GRAB_FALLBACK

    print("grab damage: ok")

    # --- ameaca antecipada ---
    low_jab = move(4, 90, 20, hit_height=LOW)
    # golpe do oponente ja ativo, dentro da janela e no alcance -> reativo pega,
    # e a altura viaja junto (pro bloqueio saber que lado escolher)
    t = incoming_threat(low_jab, opp_active_left=3, gap_active=80)
    assert t["threatened"] is True and t["hit_height"] == LOW
    # ativo mas startup ja passou da janela -> nao conta
    assert incoming_threat(move(4, 90, 20), opp_active_left=20, gap_active=80)["threatened"] is False
    # projetil chegando dentro da janela
    assert incoming_threat(None, None, None, projectile_frames=5)["threatened"] is True
    assert incoming_threat(None, None, None, projectile_frames=99)["threatened"] is False

    # o caso novo: oponente PARADO (current_state sem hitbox), mas livre pra
    # agir e com um jab no alcance no proprio painel -- e o gap que fazia o
    # motor de frame data nunca defender numa decisao simultanea (secao 13)
    assert incoming_threat(None, None, None, opp_free=True,
        opp_candidate_moves=[jab], gap_now=80.0)["threatened"] is True
    # o mesmo jab no painel, mas o oponente NAO esta livre pra agir (preso em
    # hitstun/recovery) -- nao e ameaca real, so uma opcao que ele nao pode usar
    assert incoming_threat(None, None, None, opp_free=False,
        opp_candidate_moves=[jab], gap_now=80.0)["threatened"] is False
    # livre pra agir mas nada no painel alcanca
    assert incoming_threat(None, None, None, opp_free=True,
        opp_candidate_moves=[heavy], gap_now=80.0)["threatened"] is False

    print("incoming threat: ok")

    # --- dado de bloqueio ---
    # Roll/Dodge (sem o placeholder "Parry") nao mexe -- quem chama usa o
    # _pick_variant normal
    assert defensive_data(has_parry_placeholder=False, threat_hit_height=LOW) is None
    # ParryHigh/ParryLow: sem isso a unica variante enumeravel e a string
    # "Parry", que _pick_variant descarta -- data vira None e o bloqueio nao
    # bloqueia nada. Agora sai um dado real, e do lado certo.
    d_low = defensive_data(has_parry_placeholder=True, threat_hit_height=LOW)
    assert d_low == {"Block Height": {"y": 1}, "Melee Parry Timing": {"count": 1}}
    d_high = defensive_data(has_parry_placeholder=True, threat_hit_height=HIGH)
    assert d_high["Block Height"]["y"] == 0
    # sem ameaca lida (hit_height -1) o padrao e alto -- mesmo fallback que
    # get_block_data usa no motor de simulacao
    d_default = defensive_data(has_parry_placeholder=True, threat_hit_height=-1)
    assert d_default["Block Height"]["y"] == 0

    print("defensive data: ok")


def source_matches():
    """O espelho acima tem que continuar igual ao .gd."""
    from pathlib import Path
    ai = (Path(__file__).resolve().parents[2] / "mods/EnemyAI/AIController.gd").read_text(encoding="utf-8")
    assert "score += FD_W_DEFEND if threatened else -FD_W_GAP" in ai
    assert "_state_advance(button.state) + _dash_advance(button.state)" in ai
    assert "threat.threatened and (threat.confirmed or not _is_defensive(str(queued_action)))" in ai


if __name__ == "__main__":
    source_matches()
    main()
