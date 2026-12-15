# Auditoria do kit por personagem

Botao testado = executou na varredura (sozinho ou de dentro de outro golpe). Pendente = botao do menu que nunca executou, com o motivo pelo grafo de cancelamento.

| Personagem | Estados | Botoes | Testados | Pendentes | Estados de ataque sem botao | Opcoes do painel | Recursos proprios |
|---|---|---|---|---|---|---|---|
| Alonso | 87 | 53 | 50 | 3 | 11 | 3 | 29 |
| Beast (Remastered) | 96 | 66 | 66 | 0 | 6 | 0 | 5 |
| Chara | 193 | 113 | 93 | 20 | 21 | 13 | 102 |
| Cowboy | 127 | 79 | 75 | 4 | 12 | 7 | 39 |
| Delta | 198 | 136 | 135 | 1 | 17 | 3 | 178 |
| Diavolo | 119 | 73 | 73 | 0 | 12 | 4 | 42 |
| DiegoAW | 112 | 68 | 67 | 1 | 13 | 0 | 30 |
| Goon | 70 | 43 | 43 | 0 | 3 | 0 | 19 |
| Guy | 101 | 61 | 59 | 2 | 16 | 0 | 3 |
| Gyre | 115 | 67 | 67 | 0 | 14 | 2 | 11 |
| Hope | 106 | 66 | 66 | 0 | 11 | 0 | 35 |
| Lash | 86 | 54 | 54 | 0 | 6 | 6 | 22 |
| Mutant | 98 | 60 | 60 | 0 | 12 | 4 | 20 |
| Ninja | 112 | 66 | 65 | 1 | 19 | 5 | 32 |
| Robot | 119 | 66 | 65 | 1 | 14 | 8 | 47 |
| The Knight | 101 | 50 | 50 | 0 | 16 | 4 | 53 |
| Unchained Drake | 77 | 49 | 49 | 0 | 3 | 0 | 13 |
| Undyne | 107 | 64 | 64 | 0 | 10 | 1 | 82 |
| Vessel  JJS | 113 | 68 | 49 | 19 | 16 | 2 | 56 |
| Wizard | 95 | 59 | 56 | 3 | 11 | 5 | 29 |
| YOMI CATCH | 59 | 1 | 0 | 1 | 15 | 0 | 67 |
| Yharim | 121 | 72 | 72 | 0 | 20 | 1 | 85 |

Total: 1434 botoes, 56 pendentes.

- nenhum estado cancela nele (so codigo/painel): 2
- postura (allowed_in_stance falso parado): 21
- recurso proprio (is_usable falso parado): 33

## Alonso

### Botoes nunca executados (3)

- **recurso proprio (is_usable falso parado) (3):** `Start` Movement; `Pull` Special <- Landing, HurtDizzy, WallSlam, [OLD]minion_joust, [OLD]minion_dp, [OLD]minion_dive, [OLD]minion_pin, Jab, clawing, crush, Skid; `Ripline` Special <- Landing, HurtDizzy, WallSlam, [OLD]minion_joust, [OLD]minion_dp, [OLD]minion_dive, [OLD]minion_pin, Jab, clawing, crush, Skid

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `commanding_minion`=0, `pull`=False, `minion_attack`=0

**Estados de ataque/especial/super sem botao (11)** (pedacos internos ou golpe que so o codigo chama): [OLD]minion_joust, [OLD]minion_dp, [OLD]minion_dive, [OLD]minion_pin, ZipStrike, ThreadGrab, ThreadThrow, Hold, AirHold, JumpGrab, AirDownThrow

**Recursos proprios (29):** `color_set`=True, `AIC`=0.721569,0,1,1, `emit_after_images`=False, `images`=3, `image_lifetime`=0.5, `image_alpha`=1, `dragging`=[], `dolls`=[3:[Node2D:26746], 4:[Node2D:26828]], `needle`=Null, `tethered`=Null, `pulling`=False, `was_pulling`=False, `no_pull`=False, `active_minion`=0, `minion_attack`=0, `pred_tethered_minion`=Null, `snap`=0, `snap_x`=0, `snap_y`=0, `lights_on`=False, `light_box`=False, `light_pos`={x1:0, y1:0}, `LightDropCD`=0, `pushblocked`=False, `pinsCD`=0, `pull_string`=obj Line2D, `tether`=obj Line2D, `light_bounds`=obj TextureRect, `light1`=obj Line2D


## Beast (Remastered)

**Estados de ataque/especial/super sem botao (6)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, Overhead, Nova Drive, Raging Beast Throw

**Recursos proprios (5):** `idleFrame`=0, `usable`=True, `time_ticks`=0, `TIMEFREEZE`=False, `tween`=Null


## Chara

### Botoes nunca executados (20)

- **postura (allowed_in_stance falso parado) (18):** `QA2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `QA3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `QA4` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `Perception2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `Perception3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `LethalityLVL1` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `LethalityLVL2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `LethalityLVL3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `GougeLVL2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `GougeLVL3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `RavenousLVL2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `RavenousLVL3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `SeverenceLVL2` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `SeverenceLVL3` Special <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `InterceptionLVL3` Super <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `GenoSlashes` Super <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `OnesSupremeShadow` Super <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `ARealAttackStart` Super <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait
- **recurso proprio (is_usable falso parado) (2):** `Invade2` Movement <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait; `AirInvade2` Movement <- Landing, HurtDizzy, WallSlam, CrossIntro2, ParryHigh, ParryLow, ParryAir, ParrySuper, ParryAfterWhiff, ParryAuto, QWait

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `tele_domain`={x:0, y:0}, `tele_data`={x:0, y:0}, `preload`=False, `soulload`=False, `switch`=False, `Perception`=False, `Autoload`=False, `shadowdata`={x:0, y:0}, `clone_move`={x:0, y:0}, `attack_1`=False, `attack_2`=False, `attack_3`=False, `song`=True

**Estados de ataque/especial/super sem botao (21)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, Wound, GreetingsWhiff, AsunderLVL1, AsunderLVL2, Severence2, FoundYouAir, ShadowActivate, Pierce2, InterceptionStart, JumpGrab, QuickSaveS, DiaklesisStart, Annihilator, FracturedTimeline, ScrambleSomeEggman, errrmmmmmm, Reset, Record, LV20

**Recursos proprios (102):** `charname`=Chara, `portrait`=obj TextureRect, `idle_anim`=0, `perfect_dodge_timer`=0, `emi_tick`=120, `critical`=False, `MAX_SAD_CHECK`=100, `MAX_DISTANCE_SAD`=300, `last_saved_distance`=250, `num`=0, `can_cashout`=False, `Interception`=0, `MAX_LEVEL`=19, `current_level`=10, `current_exp`=0, `MAX_EXP`=100, `exp_multiplier`=1, `options_applied`=True, `using_token`=False, `FightThing`=False, `frames`=120, `last_pos_visual`=(-125, 0), `color2`=222126, `color1`=ff0000, `crossintro`=True, `keywords`=padraopadraopadraopadraopadraopadraopadraopadraopadraopadrao, `imitator`=Null, `my_id`=[76561198334182599], `SaveStar`=Null, `OppStar`=Null, `SoulStar`=Null, `SwitchClone`=Null, `save_move`=False, `preload_move`=False, `use_move1`=False, `use_move2`=False, `use_move3`=False, `mercied`=False, `do_move`=False, `saved_data`=Null, `saved_move`=Null, `stored_move`={}, `preload_requested`=True, `storing`=False, `tele_data_cached`=False, `tele_data`=Null, `skipframes`=False, `loading`=Null, `loaded_this_frame`=False, `switching`=Null, `Orb`=[], `OrbData`=Null, `scrambling`=False, `charge`=0, `change`=False, `QSPoint`=Null, `count`=0, `knife`=Null, `spear`=Null, `KOD`=Null, `itemtimer`=0, `heal`=False, `buffatk`=False, `buffdef`=False, `buffspd`=False, `usedHeal`=False, `usedAtk`=False, `usedDef`=False, `usedSpd`=False, `FM`=False, `FT`=False, `teleport`=False, `tele_domain_data`=Null, `dead`=False, `revive`=False, `tween`=Null, `killtime`=False, `genotime`=False, `smack`=Null, `opp_HP`=1500, `sundered`=False, `save`=Null, `vv`={aerial_attack_immune:False, air_friction:0.2, air_movements, `shadowwoman`=False, `perception`=False, `crit_mult`=1, `autoport`=False, `autoloading`=False, `AutoSaves`=[], `clone_move`=Null, `Emoting`=False, `EmoteTimer`=0, `cool`=False, `coolpeople`={8BitClouds:[76561198275646281], A Bit of Pix:[7656119843843, `funlist`=[Royalty, Delta, Illuko, Adans, Lopunny, Lunatic, MrRed, Tor, `StateInturruptable`=[Wait, Engage, Intimidate, Pounce, Fall, Jump], `song_toggled`=False, `song_enabled`=False, `song_player`=obj AudioStreamPlayer2D, `selected_song`=0, `song_volume`=0, `songs`={ANTASMA BATTLE:[AudioStreamOGGVorbis:24405], BUTCHER VANITY


## Cowboy

### Botoes nunca executados (4)

- **recurso proprio (is_usable falso parado) (2):** `LightningSliceCancel` Special <- LightningSlice, LightningSliceNeutral; `PistolWhipGroundCombo` Attack <- QuickerDraw, Guntrick, Brandish
- **postura (allowed_in_stance falso parado) (1):** `ForesightTeleportFromStance` Movement <- Landing, HurtDizzy, WallSlam, AirDash2Back, SuperDash, AirDash1kBack, HSlash, Dash, AirDash2, Dash1k, AirDash1k
- **nenhum estado cancela nele (so codigo/painel) (1):** `Holster` Special

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `gun_cancel`=False, `detonate`=False, `shift`=False, `drift`=False, `hindsight`=False, `input_aerial`=False, `input_grounded`=False

**Estados de ataque/especial/super sem botao (12)** (pedacos internos ou golpe que so o codigo chama): LassoHold, LassoHit, HSlash, HSlashUp, Impale, ForesightExplosion, QuickerDraw, Shoot, ShootDodge, Hold, AirHold, JumpGrab

**Recursos proprios (39):** `epic_horse_moment`=obj StreamTexture, `shooting_arm`=obj AnimatedSprite, `bullets_left`=6, `cut_projectile`=Null, `lasso_projectile`=Null, `after_image_object`=Null, `used_aerial_h_slash`=False, `used_aerial_l_slice`=False, `lightning_slice_ground_bounced`=False, `has_gun`=True, `gun_projectile`=Null, `consecutive_shots`=1, `shot_dir_x`=100, `shot_dir_y`=0, `lightning_slice_x`=0, `lightning_slice_y`=0, `up_swipe_momentum`=True, `buffer_bullet_cancelling`=False, `bullet_cancelling`=False, `stance_teleport_x`=0, `detonating`=False, `shifting`=False, `temporal_round`=Null, `active_time_bullets`=0, `drift_effect`=False, `fatal_cut_move_dir_x`=0, `fatal_cut_move_dir_y`=0, `fatal_cut_start_pos_x`=0, `fatal_cut_start_pos_y`=0, `drift_jump_timer`=0, `shifted_this_frame`=False, `shifted_last_frame`=False, `stance_teleport_y`=0, `ticks_until_time_shift`=0, `lasso_parried`=False, `default_max_air_speed`=9, `milk_toggled`=False, `milk_toggle_tick`=0, `shifted_this_turn`=False


## Delta

### Botoes nunca executados (1)

- **postura (allowed_in_stance falso parado) (1):** `BlastStomp2` Attack <- Landing, HurtDizzy, WallSlam, PunchIntro, Fuckyouimcooler, CrossIntro2, ParryAuto, ParrySuper, ParryHigh, ParryAfterWhiff, Roll

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `loic_dir`={x:0, y:0}, `spawn`={x:0, y:0}, `Summon`=False

**Estados de ataque/especial/super sem botao (17)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, Grab, AirGrab, JumpGrab, GutPunch3, BravePalmU2, BravePalmD2, Clash Win 2, Clash Win 3, ChildD, ChildD2, BlastOverhead2, Overhead3, BlastSnatch2, SwipeAirDOWN, AMOUTH

**Recursos proprios (178):** `dont_you_dare`=True, `childproj`=Null, `debug`=Null, `idle_anim`=0, `Fists`=True, `color1`=1,0.533333,0.211765,1, `Shaders`=obj Shader, `portrait`=obj TextureRect, `Cool`=True, `trigambit`=False, `Soul`=, `furyID`=True, `emyID`=True, `TriID`=True, `tween`=Null, `vfx`=True, `kill`=False, `faker`=False, `lame`=False, `Cool_People`={Cool:{9 + 9 = 12:[76561198041817535], A Bit of Pix:[7656119, `AFTERIMAGE`=obj PackedScene, `tempTexture`=Null, `carryoverColor`=Null, `alreadyConnected`=True, `color2`=1,0.992157,0.639216,1, `after`=Null, `FREEZE`=Null, `gradientvalue`=False, `gradienttimer`=2, `Install`=False, `crossintro`=True, `anticross`=True, `charname`=Delta, `bwa`=-125, `arm`=False, `BG`=0, `GravInstall`=0.45, `FallSpeedInstall`=6.7, `dbzclash`=False, `charging`=False, `hyperdeath`=False, `inter`=False, `walk`=1, `player_info`=obj Control, `nuhuh`=False, `option`=False, `Cross`=False, `timer`=0, `child`=True, `juke_dir_x`=0, `juke_dir_y`=0, `juke_direction`=0, `juke_ticks`=0, `Summon_Buffer`=False, `Summon`=False, `spawn_di`=(0, 0), `Conditions`=False, `Woag`=False, `Test`=False, `Kill`=False, `main`=obj Node, `uil`=obj CanvasLayer, `hul`=obj CanvasLayer, `options_applied`=True, `bar`=False, `kinda_fake`=False, `true_gambit`=False, `space`=False, `alt_soul`=False, `using_intro_two`=True, `alt_summon`=False, `Struck`=False, `prime`=False, `plane`=False, `default_parry`=obj PackedScene, `custom_parry`=obj PackedScene, `cooler_parry`=obj PackedScene, `MParry`=obj PackedScene, `current`=0, `AM`=False, `jab`=0, `DColor`=0.67451,0.635294,1,1, `DExtra1`=1,1,1,1, `DExtra2`=1,1,1,1, `DOutline`=0,0,0,1, `OColor`=1,0.478431,0.505882,1, `OExtra1`=1,1,1,1, `OExtra2`=1,1,1,1, `OOutline`=0,0,0,1, `Pants`=0.2,0.254902,0.298039,1, `p_burst_over`=obj StreamTexture, `p_burst_progress`=obj StreamTexture, `p_mini_super_over`=obj StreamTexture, `p_mini_super_progress`=obj StreamTexture, `p_replay_super_over`=obj StreamTexture, `p_replay_super_progress`=obj StreamTexture, `palternate_textureTrail`=obj StreamTexture, `palternate_textureProg`=obj StreamTexture, `palternate_textureArm`=obj StreamTexture, `palternate_textureProjArm`=obj StreamTexture, `palternate_textureNot`=obj StreamTexture, `palternate_textureUnder`=obj StreamTexture, `alternate_textureTrail`=obj StreamTexture, `alternate_textureProg`=obj StreamTexture, `alternate_textureArm`=obj StreamTexture, `alternate_textureProjArm`=obj StreamTexture, `alternate_textureNot`=obj StreamTexture, `alternate_textureUnder`=obj StreamTexture, `ded`=obj StreamTexture, `d_burst_over`=obj StreamTexture, `d_burst_progress`=obj StreamTexture, `d_mini_super_over`=obj StreamTexture, `d_mini_super_progress`=obj StreamTexture, `d_replay_super_over`=obj StreamTexture, `d_replay_super_progress`=obj StreamTexture, `ml`=obj Label, `Brave`=True, `Pat`=False, `Int`=False, `Kind`=False, `Pers`=False, `Just`=False, `Det`=False, `Hate`=False, `Fear`=False, `choosensong`=0, `installmusic`=obj AudioStreamPlayer2D, `installing`=False, `INSTALL`=0, `musicplaying`=False, `user`=obj Label, `user2`=obj Label, `ow`=False, `bone`=False, `side`=False, `count`=0, `airs`=False, `air`=0, `flame`=False, `boneout`=0, `boneou`=0, `boneo`=0, `gay`=False, `installgay`=False, `souling`=False, `coming_out`=False, `clashed`=False, `clash_invuln_ticks`=-240, `CAN_DELTA_CLASH`=False, `DELTA_CLASH_ELIGIBLE`=False, `OPP_DELTA_CLASH_ELIGIBLE`=False, `CAN_CLASH`=False, `DELTA_CLASH_CHECK`=True, `CLASH_POWER`=0, `CLASH_PTS`=0, `CAN_SUPER_CLASH`=False, `CLASH_ELIGIBLE`=False, `OPP_CLASH_ELIGIBLE`=False, `CAN_REDS_CLASH`=False, `CLASH_CHECK`=True, `yes`=1, `Strikes`=0, `Strikes_Checked`=False, `woagtimer`=0, `BACKUP`=Null, `maxxed`=Null, `full`=Null, `checked`=False, `button_dictionary`={}, `modified_icons`={}, `Magic`=20, `volume`=0, `volcheck`=True, `vtimer`=120, `change`=False, `skipped`=False, `sway_move`=[BlastSway, BlastSway2, BlastSwayAir, BlastSwayAir2], `NEWSTYLE`={aura_settings:Null, character_color:0,0,0,1, extra_color_1:


## Diavolo

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `desiredOffset`={x:0, y:0}, `flipKC`=False, `ReturnKC`=False, `Spooky`=False

**Estados de ataque/especial/super sem botao (12)** (pedacos internos ou golpe que so o codigo chama): Burst, DefensiveBurst, OffensiveBurst, Hold, AirHold, KCPunch, CounterExecute, CounterExecute2, KCAirGrab2, KCAirGrab3, KCLand, JumpGrab

**Recursos proprios (42):** `composite_interface`=obj Reference, `kingCrimsonID`=Null, `desiredStandOffset`={x:0, y:0}, `framesToSkip`=0, `erasedFramesLeft`=0, `invulnFramesLeft`=0, `epitaphFramesLeft`=0, `timeEraseEnded`=True, `memorizedDirection`={}, `opponentIsDummy`=False, `summonCanTP`=True, `randList`=[], `KCUIFlip`=False, `KCReturn`=False, `TimeEraseSlowdownCounter`=0, `postGrabVisuals`=Null, `idleFrame`=1, `menacingTick`=0, `thumTick`=0, `applyPostTimeEraseLag`=False, `lastDodgePose`=0, `storedExtraColor1`=Null, `storedExtraColor2`=Null, `RestoreComboStateDue`=False, `pumpkin`=0, `temporal_modifiers`={timeerase:{incorporeal:True}, timeskip:{incorporeal:True, s, `incorporeal`=False, `is_multihustle`=False, `fakeHitbox`={hitbox:{air_ground_bounce:False, counter_hit:False, di_modi, `wasHurtLastTurn`=False, `alreadyConnected`=True, `afterimageCounter`=0, `repeatBarSpawnAsEndOfRoundFinisher`=False, `storedStyle`={aura_settings:Null, character_color:Null, extra_color_1:Nul, `time_skip`=-1, `initialComboStats`={brace_effect_applied_yet:False, braced_attack:False, combo_, `KCCanMove`=False, `ignoreEndFFX`=False, `activeSkipEffect`=obj Node2D, `tempTexture`=Null, `carryoverColor`=0.67451,0.635294,1,1, `particleNodesStowed`=[ParticleEffect:[Node2D:29729], @ParticleEffect@2333:[Node2D


## DiegoAW

### Botoes nunca executados (1)

- **recurso proprio (is_usable falso parado) (1):** `MR_DOWN` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll

**Estados de ataque/especial/super sem botao (13)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, Grab, AirGrab, JumpGrab, AirThrow, AirThrowBackwards, AirThrowLAND, AirThrowLAND_Backwards, Slam, UpSuperHIT, DiveLanding, PanicTS

**Recursos proprios (30):** `standsprite`=obj AnimatedSprite, `walk`=1, `charname`=DiegoAW, `TSEndVoice`=False, `stand`=False, `standscene`=Null, `gascanout`=False, `opp_doused`=False, `dousedtimer`=180, `WiresOut`=0, `SummonOut`=False, `HorizWire`=False, `timestop`=False, `time_ticks`=0, `drain`=False, `UpperSuperHit`=False, `DiveKickCooldown`=140, `UppercutCooldown`=145, `SkewerCooldown`=150, `FirstBloodCooldown`=145, `TeleportCooldown`=140, `IWILLWinCooldown`=170, `KnifeBunchCooldown`=150, `SummonCooldown`=145, `SlamCooldown`=145, `GasCanCooldown`=155, `MorningRaceCooldown`=145, `UpperSummonCooldown`=145, `PokeCooldown`=145, `color2`=1,1,1,1


## Goon

**Estados de ataque/especial/super sem botao (3)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab

**Recursos proprios (19):** `ghost_game`=Null, `main`=obj Node, `ghost_viewport`=Null, `game`=Null, `checkable_menu`=obj HBoxContainer, `difficulty`=1, `hurtno`=1, `stackriken_out`=Null, `_c_AI_variables`=0, `FRAMES_TO_SIMULATE`=35, `states_to_ignore`=[Taunt, DefensiveBurst], `prevent_self_destruction`=True, `SUPER_MODIFIER`=-0.5, `DISTANCE_MODIFIER`=0.1, `DAMAGE_MODIFIER`=1, `FRAME_ADVANTAGE_MODIFIER`=20, `state_specific_modifiers`={Burst:{negative:{amount:-999999, operation:+}, positive:{am, `charname`=Goon, `multihustle`=False


## Guy

### Botoes nunca executados (2)

- **recurso proprio (is_usable falso parado) (1):** `STOMPSlam` Special <- STOMPLeap
- **nenhum estado cancela nele (so codigo/painel) (1):** `HardCounterHit` Super

**Estados de ataque/especial/super sem botao (16)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, AirGrab, JumpGrab, RockStomp, BlitzHit, FLOORDRAG, ChuckDownHit, DRAGEND, STOMPLeap, CrushedHit, CrushedSlam, CounterGrab, CounterGo, FullBodyFall, FullBodyLanding

**Recursos proprios (3):** `has_rock`=False, `last_body_fall_speed`=0, `just_flashstepped`=False


## Gyre

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `Catch`=False, `Untether`=False

**Estados de ataque/especial/super sem botao (14)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, Grab, AirGrab, JumpGrab, GRAVEDIGGER2, Violent CrashFol, Violent CrashFolALT, Wheel Slide, Overheat3Debug, CovetUn, Reclaim, Reclaimgrab, Reclaimgrab2

**Recursos proprios (11):** `Untetherbutton`=False, `Catchbutton`=False, `wheel`=True, `wheelcharges`=0, `wheelreel`=False, `canplay_voiceline`=True, `Chaleurlabel`=obj Label, `Paladin`=Null, `tween`=Null, `intensity`=0, `customzoom`=0


## Hope

**Estados de ataque/especial/super sem botao (11)** (pedacos internos ou golpe que so o codigo chama): Burst, DefensiveBurst, OffensiveBurst, Hold, AirHold, JumpGrab, Blast Volley 2, Angry Kame D, Angry Kame Finisher, Thats Enough, Times Up

**Recursos proprios (35):** `KiControl`=False, `KiControlHit`=False, `storm`=False, `StruckTime`=0, `CurrentFacing`=Null, `Kame`=, `KameBlock`=False, `DBIntro`=True, `DBTech`=True, `WalkFrame`=0, `time_ticks`=0, `TIMEFREEZE`=False, `proj_time_ticks`=0, `ProjectileColor`=Null, `myMaterial`=obj ShaderMaterial, `trail`=obj Line2D, `world_points`=[], `show_trail`=False, `UseExtra1`=False, `UseExtra2`=False, `current_burst`=0, `disable_voice`=False, `disable_projectile_color`=False, `disable_storm`=False, `skip_intro`=False, `win`=Null, `win_random`=[Thats Enough, Times Up], `portrait`=obj TextureRect, `lightning`=obj PackedScene, `flash`=obj PackedScene, `tween`=Null, `color1`=1,1,1,1, `color2`=1,1,1,1, `color3`=0.67451,0.635294,1,1, `body_color`=0.67451,0.635294,1,1


## Lash

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `pull`=False, `detach`=False, `strength`=10, `throw`=False, `throwdir`={x:0, y:-100}, `pulldir`={x:0, y:0}

**Estados de ataque/especial/super sem botao (6)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, GroundSlamCustom, X_DeathSlam, X_GroundSlam

**Recursos proprios (22):** `grappling_hook_projectile`=Null, `slam`=False, `slamming`=False, `pulling`=False, `pullingup`=False, `pullingforward`=False, `throwingrock`=False, `rockdir`=Null, `used_grappling_hook`=False, `current_momentum`=0, `unstoppable`=False, `unstop_frames`=20, `deathslampull`=False, `deathslamframes`=10, `dsxdiff`=Null, `dsydiff`=Null, `urn_object`=Null, `rock_object`=Null, `grenade_object`=Null, `pullforce`=0, `pulldir`=Null, `portrait`=obj TextureRect


## Mutant

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `spike_enabled`=True, `bloom`=False, `juke_dir`=Null, `back_juke`=False

**Estados de ataque/especial/super sem botao (12)** (pedacos internos ou golpe que so o codigo chama): SwipeUp, AcidSlashJUp, GroundSpike, ProjectileGrabJump, WallTrickFollowup, WallTrickFollowup2, WallTrickFollowup3, ForwardDashBackFollowup, Hold, AirHold, JumpGrab, AirDownThrow

**Recursos proprios (20):** `twist_attack_sprite`=obj AnimatedSprite, `rebirth_particle_effect`=obj Node2D, `install_ticks`=0, `shockwave_projectile`=Null, `spike_projectile`=Null, `bc_charge`=False, `juke_startup_ticks`=0, `juke_pips`=2, `juke_dir_x`=0, `juke_dir_y`=0, `juke_ticks`=0, `air_vaults`=0, `up_juke_ticks`=0, `juked_this_turn`=False, `started_up_juke_from_ground`=False, `can_air_dash`=False, `thorn_set`=[], `gas_bomb_projectile`=Null, `poison_projectile`=Null, `bloomed_last_turn`=False


## Ninja

### Botoes nunca executados (1)

- **postura (allowed_in_stance falso parado) (1):** `WhipWaveParriable` Special <- WhipWave

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `explode`=False, `pull`=False, `detach`=False, `release`=False, `release_dir`={x:4, y:0}

**Estados de ataque/especial/super sem botao (19)** (pedacos internos ou golpe que so o codigo chama): QuickSlashNeutral, QuickSlashAirNeutral, UppercutLanding, NunChukLightHigh, NunChukHeavyQS, NunChukSpinQS, StickyBombThrow, AirUpwardPunchQS, GroundedPunchQS, GroundedSweepQS, IzunaDrop, AirAttackQS, ReleaseMomentum, SlideKickOld, SlideKick2, HitGrab2, Hold, AirHold, JumpGrab

**Recursos proprios (32):** `can_summon_kunai`=True, `can_summon_kick`=True, `bomb_thrown`=False, `bomb_projectile`=Null, `momentum_stores`=0, `stored_momentum_x`=0, `stored_momentum_y`=0, `sticky_bombs_left`=3, `quick_slash_start_pos_x`=0, `quick_slash_start_pos_y`=0, `quick_slash_move_dir_x`=0, `quick_slash_move_dir_y`=0, `grappling_hook_projectile`=Null, `pulling`=False, `used_grappling_hook`=False, `whip_beam_charged`=False, `substituted_objects`={}, `skull_shaker_bleed_ticks`=0, `stored_speed_1`=11, `stored_speed_2`=11, `stored_speed_3`=11, `released_this_turn`=False, `will_release_momentum`=False, `will_store_momentum`=False, `boosted_during_combo`=False, `current_momentum`=0, `boost_frames_left`=0, `stackriken_out`=False, `can_divekick_hop`=True, `detach_delay`=0, `cancel_opponent_hitstun_pending`=False, `cancel_opponent_hitstun_countdown`=-1


## Robot

### Botoes nunca executados (1)

- **recurso proprio (is_usable falso parado) (1):** `DisableLoic` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ChargedStep, ParrySuper, ParryHigh, ParryAfterWhiff, Roll

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `fly_dir`=Null, `fly_enabled`=False, `armor_enabled`=False, `nade_activated`=False, `pull_enabled`=False, `drive_cancel`=False, `bounce`={x:0, y:0}, `honk`=False

**Estados de ataque/especial/super sem botao (14)** (pedacos internos ou golpe que so o codigo chama): DisembowelGrab, CornerCarryGrab, CornerCarryGrabAir, Flamethrower2, Galvanize, EarthquakeThrow, DriveCancel, FastDriveCancel, UnDriveCancel, OverflowGrabOld, Hold, AirHold, JumpGrab, AirDownThrow

**Recursos proprios (47):** `loic_draining`=False, `armor_pips`=1, `landed_move`=False, `flying_dir`=Null, `fly_ticks_left`=0, `fly_fx_started`=False, `kill_process_super_level`=0, `start_fly`=False, `can_ground_pound`=False, `can_gain_ground_pound`=True, `buffer_reset_ground_pound`=True, `orbital_strike_out`=False, `orbital_strike_projectile`=Null, `can_loic`=False, `loic_meter`=505, `got_hit`=False, `armor_active`=False, `buffer_armor`=False, `can_unlock_gratuitous`=True, `can_flamethrower`=True, `magnet_ticks_left`=0, `nade_explosion_in_combo`=False, `hit_with_loic`=False, `grenade_object`=Null, `flame_touching_opponent`=Null, `magnet_installed`=False, `honking`=False, `honking_cooldown`=0, `armor_startup_ticks`=0, `step_count`=0, `used_earthquake_grab`=False, `started_magnet_in_initiative`=False, `force_fly`=False, `magnetize_opponent`=False, `magnetize_opponent_blocked`=False, `magnetize_bomb_strength`=0, `loic_dir`=0, `drive_cancel`=False, `buffer_drive_cancel`=False, `super_armor_installed`=False, `propel_friction_ticks`=0, `HONK_COOLDOWN`=30, `chainsaw_arm`=obj AnimatedSprite, `drive_jump_sprite`=obj AnimatedSprite, `magnet_polygon`=obj Polygon2D, `magnet_polygon2`=obj Polygon2D, `chainsaw_arm_ghosts`=[]


## The Knight

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `SwaySelf`=False, `SwayProj`=False, `SwayOpp`=False, `Fire`=False

**Estados de ataque/especial/super sem botao (16)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, ForwardThrow, BackThrow, AirForwardThrow, AirBackThrow, AirDownThrow, Crescent Slash2, StrikeLand, EXECUTE2, EXECUTEFollowup, FlyingGrab, FlyingGrabbed, FlyingEnd, FlyingEndEarly

**Recursos proprios (53):** `FOUNTAIN_SCENE`=obj PackedScene, `fountainprojectile`=Null, `maxfountain`=120, `currentfountain`=0, `fountainready`=False, `chargingfountain`=False, `opponentdebuff`=False, `fountainbuff`=False, `controlledfountain`=False, `controlledopponent`=False, `fountainx`=0, `crescooldownmax`=45, `crescentcooldown`=45, `countingcrestimer`=False, `SOMANYCHECKS`=True, `currentlyhasknives`=False, `heldknives`=0, `knifetimer`=60, `setknifetimer`=60, `countingknifetimer`=False, `amp`=3, `freq`=0.005, `imagetick`=3, `countimagetick`=3, `floating`=True, `shadowslicedecay`=0, `fireavailable`=False, `RoarStartParticle`=obj Node2D, `StarParticle`=obj Node2D, `TrailParticle`=obj Node2D, `Laugh1`=obj Node2D, `Laugh2`=obj Node2D, `swoon`=obj Node2D, `main`=obj Node, `uil`=obj CanvasLayer, `gui`=obj Control, `hul`=obj CanvasLayer, `AFTERIMAGE`=obj PackedScene, `tempTexture`=obj AtlasTexture, `carryoverColor`=#ffffff, `carryoverShader`=True, `carryoverMaterial`=obj ShaderMaterial, `alreadyConnected`=True, `updown`=0, `swayself`=False, `swayproj`=False, `swayopp`=False, `fire`=False, `color1`=1,0,0,1, `outcolor`=1,1,1,1, `access`=[dubchae, ], `skin`=0, `skin_enabled`=True


## Unchained Drake

**Estados de ataque/especial/super sem botao (3)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab

**Recursos proprios (13):** `charname`=Sooz, `caffeine`=False, `Thecreator`=[AxolotlInABucket], `Theplayer`=[Playersansnom], `Thecaptain`=[Dremillion], `button_dictionary`={}, `modified_icons`={}, `rudebuster_active`=, `scythe_refs`=[], `access`=[AxolotlInABucket, ], `skin`=0, `skin_enabled`=True, `crossintro`=True


## Undyne

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `play_music`=True

**Estados de ataque/especial/super sem botao (10)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, EpicEntranceLanding, EpicEntrance2, SpearStabUpwards, SpearStabUpwardsT, SpearLungeFront, SpearStabFrontT, SpearLungeUpwards

**Recursos proprios (82):** `truehero_anim`=0, `delayforspears`=0, `homing`=False, `critbar`=obj TextureProgress, `texture_rect`=obj TextureRect, `char_name`=Undyne, `charname`=Undyne, `def`=20, `atk`=50, `TrueKnight`=False, `TrueHero1`=False, `Undying`=False, `idle_anim`=120, `dash_anim`=0, `dishonor`=False, `Spears`=[], `Yellow_spears`=[], `how_many_spears`=0, `FirstYellow`=0, `FirstBlue`=0, `point`=obj Node2D, `revive`=True, `reviving`=False, `revives`=1, `ANIM`=False, `trueherostance1`=0, `trueherostance2`=0, `truehero`=False, `trueknight`=False, `timer`=80, `MAX_VALUE`=Null, `trueherosprites`=obj SpriteFrames, `normalsprites`=obj SpriteFrames, `spriteframe`=Null, `maxspears`=5, `maxyellow`=1, `dmgtimer`=0, `lowhp_mul`=1, `highhp_mul`=1, `intense`=30, `battletruehero`=obj AudioStreamPlayer2D, `determination`=0, `maxdetermination`=1000, `each_1_tick`=1, `lose_hp`=1, `once2`=1, `once3`=1, `once4`=3, `music`=False, `musicplaying`=False, `Permadmgreduction`=False, `_revive`=False, `dmg_dealt_mul`=0, `determination_spent`=0, `DamageThreshold`=100, `StoreTick`=0, `StateName`=Null, `OverRide`=False, `Green_attack`=False, `fish_stacks`=0, `Dialogue`=obj GDScript, `flashsnd`=res://Undyne/characters/SFX/mus_sfx_eyeflash.wav, `line`=0, `damage_taken_modififer`=1, `dmgtakenint`=0, `damage_taken`=0, `_20_ticks`=0, `deter_ticks`=0, `intdmgtaken`=1, `thtimes`=3, `ogdmg`=230, `oghp`=1, `KnightSpears`=False, `delay`=15, `zerostuff`=0, `used`=0, `crit_frame`=49, `green_counter`=0, `each_5_ticks`=0, `delay_counter`=15, `spearcounter`=0, `tween`=Null


## Vessel  JJS

### Botoes nunca executados (19)

- **recurso proprio (is_usable falso parado) (19):** `Taunt2` Defense <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Cleave` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Slash` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `XSlash` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `HiSlash` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `LoSlash` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `AirSlice` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `AirKicks` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Hammer` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Chase2` Attack <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `SkySlicer` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Dismantle` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `DismantleAir2` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `DismantleAir` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `CleaveRush` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Open` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Chant` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `Domain` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `WCS` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, ShieldHigh, ParrySuper, ParryHigh, ParryAfterWhiff, Roll

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `feint_pressed`=False, `diverge`=False

**Estados de ataque/especial/super sem botao (16)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, ForwardThrow, BackThrow, AirForwardThrow, AirBackThrow, AirDownThrow, CursedStrikes2, CrushingBlowAirVariant, CrushingBlowAir2, CrushingBlowHit, CrushingBlowLand, BackFlash, BackFlash2, CleaveHit

**Recursos proprios (56):** `charname`=Vessel, `Default`=True, `ML`=False, `keywords`=, `shenanigans`=True, `Emoting`=True, `EmoteTimer`=64, `cutintimer`=0, `cutin`=False, `after_image_object`=obj PackedScene, `_c_Yuji_stuff`=0, `feint_threshold`=100, `Rbar`=100, `awakened`=False, `spiraldragging`=False, `chants`=0, `WCS`=False, `weave`=0, `bfcount`=0, `open_projectile`=Null, `divergence`=False, `diverged`=False, `options_applied`=True, `ex_afterimage`=False, `dummy_acc`=False, `talking`=True, `prev_frame_data`={animation:[Start, Start, Start], extra_frame:[False, False,, `prev_frame_data2`={animation:[Start, Start, Start, Start, Start], extra_frame:, `prev_frame_data3`={animation:[Start, Start, Start, Start, Start, Start, Start], `prev_frame_data4`={animation:[Start, Start, Start, Start, Start, Start, Start,, `prev_frame_data5`={animation:[Start, Start, Start, Start, Start, Start, Start,, `current_after_image`=Null, `current_after_image2`=Null, `current_after_image3`=Null, `current_after_image4`=Null, `current_after_image5`=Null, `triggered_feint`=False, `is_feinting`=False, `is_feinting_buffer`=False, `used_weave`=False, `cutin_handler`=obj PackedScene, `cutin_card`=obj PackedScene, `domained`=False, `Domain`=Null, `in_domain`=False, `playing_song`=False, `playing_emote`=False, `song`=obj AudioStreamPlayer, `song2`=obj AudioStreamPlayer, `indicator`=obj Node2D, `awakenFx`=obj CPUParticles2D, `chant1`=obj Node2D, `chant2`=obj Node2D, `chant3`=obj Node2D, `color1`=0.878431,0,0,1, `color2`=0.184314,0.796078,0.913725,1


## Wizard

### Botoes nunca executados (3)

- **recurso proprio (is_usable falso parado) (3):** `Launch` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, LockOrb, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `SuperLaunch` Super <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, LockOrb, ParrySuper, ParryHigh, ParryAfterWhiff, Roll; `LiftoffSpark` Special <- Landing, HurtDizzy, WallSlam, ParryAuto, ParryLow, ParryAir, LockOrb, ParrySuper, ParryHigh, ParryAfterWhiff, Roll

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `hover`=False, `fast_fall`=False, `detonate`=False, `orb_push`={x:0, y:0}, `lock_orb`=False

**Estados de ataque/especial/super sem botao (11)** (pedacos internos ou golpe que so o codigo chama): LockOrb, UnlockOrb, OrbPush, Sandstorm, ZephyrThrow, OrbTeleportCombo, DrawMoisture, ConfusingTouch2, Hold, AirHold, JumpGrab

**Recursos proprios (29):** `hover_left`=912, `hover_drain_amount`=25, `fast_fall_drain_amount`=20, `hover_gain_amount`=12, `hover_gain_amount_depleted`=4, `hover_gain_amount_air`=-1, `hovering`=False, `ghost_started_hovering`=False, `fast_falling`=False, `fast_fall_landing`=False, `gusts_in_combo`=0, `tether_ticks`=0, `geyser_charge`=0, `_tether_line`=Null, `orb_projectile`=Null, `orb_duration`=0, `orb_accumulator`=0, `can_flame_wave`=True, `can_vile_clutch`=True, `current_orb_push`=Null, `detonating_bombs`=False, `boulder_projectile`=Null, `flame_wave_cooldown`=0, `spark_bombs`=[], `nearby_spark_bombs`=[], `default_dash_speed`=8, `spark_speed_frames`=0, `liftoff_sprite`=obj AnimatedSprite, `spark_speed_particle`=obj Node2D


## YOMI CATCH

### Botoes nunca executados (1)

- **recurso proprio (is_usable falso parado) (1):** `DEBUG` Attack <- Landing, HurtDizzy, WallSlam, ParrySuper, ParryHigh, ParryAfterWhiff, ParryAuto

**Estados de ataque/especial/super sem botao (15)** (pedacos internos ou golpe que so o codigo chama): Burst, DefensiveBurst, OffensiveBurst, InstantCancel, WhiffInstantCancel, Hold, AirHold, Grab, AirGrab, JumpGrab, ForwardThrow, BackThrow, AirForwardThrow, AirBackThrow, AirDownThrow

**Recursos proprios (67):** `text_timer`=0, `debug`=False, `score`=0, `cycles_completed`=0, `greenorb_hit`=0, `purpleorb_hit`=0, `cloudorb_hit`=0, `spikeorb_hit`=0, `armoredorb_hit`=0, `goldenorb_hit`=0, `score_drone_hit`=0, `fullclear`=False, `strikes`=0, `laststand`=False, `laststand_notif`=False, `proj`=Null, `proj_width_range`=-1, `proj_width_start`=-1, `proj_width_end`=1, `proj_height_range`=-4, `proj_height_start`=-4, `proj_height_end`=-4, `proj_rof`=30, `proj_rof_tolerance`=4, `proj_rof_cycle`=0, `proj_hit_rof`=0, `proj_hit_variety`=0, `proj1_hit`=0, `proj1a_hit`=0, `proj1b_hit`=0, `proj2_hit`=0, `proj3_hit`=0, `proj4_hit`=0, `drone_hit`=0, `proj_hit`=0, `general_dice`=0, `blue_dice`=0, `gen_dice_hit`=0, `blue_dice_hit`=0, `proj1a_chance`=10, `proj1b_chance`=0, `proj2_chance`=0, `proj3_chance`=0, `proj4_chance`=0, `drone_chance`=0, `goldenorb_threshhold`=10000, `start`=True, `clearall`=False, `freeze`=False, `proj1`=obj PackedScene, `proj1a`=obj PackedScene, `proj1b`=obj PackedScene, `proj2`=obj PackedScene, `proj3`=obj PackedScene, `proj4`=obj PackedScene, `drone`=obj PackedScene, `combo_window`=0, `current_move`=Null, `previous_move`=Null, `combo`=1, `multiplier`=1, `current_hits`=0, `previous_hits`=Null, `actual_combo`=0, `combo_visualizer`=Null, `combo2_visualizer`=Null, `displayed`=False


## Yharim

**Opcoes do painel extra (fora DI/reverso/finta/predicao):** `Reduce`=False

**Estados de ataque/especial/super sem botao (20)** (pedacos internos ou golpe que so o codigo chama): Hold, AirHold, JumpGrab, YGutPunch, YKick, YPunch, YDshPnch, YAurKick, YAurPunch, YGutAurPunch, YLowSlsh, YAuricPiston, YAuricGrabYes, YAirGrabYes, YRollFollow, YAirFallLanding, YPokeFollow, YPalmUp, YImpaleYes, YImpaleYesUp

**Recursos proprios (85):** `charname`=Yharim, `charge`=1, `charged_this_turn`=False, `Overcharge`=False, `CT`=300, `OCT`=False, `over`=0, `install`=False, `timer`=False, `time`=40, `tween`=Null, `sweet`=False, `lorde`=False, `neu`=True, `SKIN`=False, `shoot`=0, `limit`=False, `GSP`=False, `snap`=0, `switch`=False, `reducebutton`=False, `LORDE`=False, `Crystal`=False, `win`=False, `options_applied`=True, `AchSkin`=Null, `AchFail`=False, `touhou`=False, `AltMusic`=Null, `color2`=1,1,1,1, `musicplaying`=False, `knee`=0, `Oppre`=120, `OppTF`=False, `nill`=False, `beam`=obj Node2D, `BSTART`=obj PackedScene, `BEAM`=obj PackedScene, `BEND`=obj PackedScene, `BEAMl`=obj PackedScene, `BENDl`=obj PackedScene, `BSTARTsk`=obj PackedScene, `BEAMsk`=obj PackedScene, `BENDsk`=obj PackedScene, `BSTARTa`=obj PackedScene, `BEAMa`=obj PackedScene, `BENDa`=obj PackedScene, `INTROLIGHTING`=obj PackedScene, `INTRO1`=obj PackedScene, `INTRO2`=obj PackedScene, `INTROMirror1`=obj PackedScene, `INTROMirror2`=obj PackedScene, `INTROGod1`=obj PackedScene, `INTROGod2`=obj PackedScene, `INTROSyrim1`=obj PackedScene, `INTROSyrim2`=obj PackedScene, `INTRORobot1`=obj PackedScene, `INTRORobot2`=obj PackedScene, `INTROHAG1`=obj PackedScene, `INTROHAG2`=obj PackedScene, `INTRONif1`=obj PackedScene, `INTRONif2`=obj PackedScene, `INTROILLUKO`=obj PackedScene, `INTROMutant1`=obj PackedScene, `INTROMutant2`=obj PackedScene, `INTROMiko1`=obj PackedScene, `INTROMiko2`=obj PackedScene, `INTROWizard1`=obj PackedScene, `INTROWizard2`=obj PackedScene, `INTROColos1`=obj PackedScene, `INTROColos2`=obj PackedScene, `INTROExe1`=obj PackedScene, `INTROExe2`=obj PackedScene, `INTROTerr1`=obj PackedScene, `default_parry`=obj PackedScene, `custom_parry`=obj PackedScene, `INSTALLBG`=obj PackedScene, `INSTALLBGSPECIAL`=obj PackedScene, `INSTALLBGACH`=obj PackedScene, `INSTALLBGACHSTART`=obj PackedScene, `INSTALLBGLORDE`=obj PackedScene, `lordeskin`=obj Node2D, `red`=obj Node2D, `sp`=obj Node2D, `ACH`=obj Node2D

