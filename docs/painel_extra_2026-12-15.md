# Painel extra: efeito de cada opcao

Varredura de todos os golpes visiveis (chao10, ar10) com 1 opcao trocada vs padroes.

| Personagem | Opcao | Valor testado | Golpes mudados | Crash |
|---|---|---|---|---|
| Alonso | `commanding_minion` | 1 | 0 | - |
| Alonso | `minion_attack` | 1 | 0 | - |
| Alonso | `pull` | True | 0 | - |
| Chara | `Autoload` | True | 0 | - |
| Chara | `Perception` | True | 0 | - |
| Chara | `attack_1` | True | 0 | - |
| Chara | `attack_2` | True | 0 | - |
| Chara | `attack_3` | True | 0 | - |
| Chara | `clone_move` | {x:50, y:-50} | 0 | - |
| Chara | `preload` | True | 9 | - |
| Chara | `shadowdata` | {x:50, y:-50} | 0 | - |
| Chara | `song` | False | 0 | - |
| Chara | `soulload` | True | 0 | - |
| Chara | `switch` | True | 1 | - |
| Chara | `tele_data` | {x:50, y:-50} | 0 | - |
| Chara | `tele_domain` | {x:50, y:-50} | 16 | - |
| Cowboy | `detonate` | True | 1 | - |
| Cowboy | `drift` | True | 0 | - |
| Cowboy | `gun_cancel` | True | 0 | - |
| Cowboy | `hindsight` | True | 0 | - |
| Cowboy | `input_aerial` | True | 0 | - |
| Cowboy | `input_grounded` | True | 0 | - |
| Cowboy | `shift` | True | 1 | - |
| Delta | `Summon` | True | 0 | - |
| Delta | `loic_dir` | {x:50, y:-50} | 0 | - |
| Delta | `spawn` | {x:50, y:-50} | 0 | - |
| Diavolo | `ReturnKC` | True | 1 | - |
| Diavolo | `Spooky` | True | 0 | - |
| Diavolo | `desiredOffset` | {x:50, y:-50} | 1 | - |
| Diavolo | `flipKC` | True | 0 | - |
| Gyre | `Catch` | True | 2 | - |
| Gyre | `Untether` | True | 0 | - |
| Lash | `detach` | True | 0 | - |
| Lash | `pull` | True | 0 | - |
| Lash | `pulldir` | {x:50, y:-50} | 0 | - |
| Lash | `strength` | 0 | 0 | - |
| Lash | `throw` | True | 0 | - |
| Lash | `throwdir` | {x:50, y:-50} | 0 | - |
| Mutant | `back_juke` | True | 0 | - |
| Mutant | `bloom` | True | 0 | - |
| Mutant | `juke_dir` | {x:50, y:-50} | 11 | - |
| Mutant | `spike_enabled` | False | 0 | - |
| Ninja | `detach` | True | 0 | - |
| Ninja | `explode` | True | 0 | - |
| Ninja | `pull` | True | 1 | - |
| Ninja | `release` | True | 9 | - |
| Ninja | `release_dir` | {x:50, y:-50} | 0 | - |
| Robot | `armor_enabled` | True | 0 | - |
| Robot | `bounce` | {x:50, y:-50} | 0 | - |
| Robot | `drive_cancel` | True | 3 | - |
| Robot | `fly_dir` | {x:50, y:-50} | 0 | - |
| Robot | `fly_enabled` | True | 0 | - |
| Robot | `honk` | True | 0 | - |
| Robot | `nade_activated` | True | 0 | - |
| Robot | `pull_enabled` | True | 0 | - |
| The Knight | `Fire` | True | 0 | - |
| The Knight | `SwayOpp` | True | 3 | - |
| The Knight | `SwayProj` | True | 2 | - |
| The Knight | `SwaySelf` | True | 3 | - |
| Undyne | `play_music` | False | 0 | - |
| Vessel  JJS | `diverge` | True | 0 | - |
| Vessel  JJS | `feint_pressed` | True | 0 | - |
| Wizard | `detonate` | True | 0 | - |
| Wizard | `fast_fall` | True | 8 | - |
| Wizard | `hover` | True | 1 | - |
| Wizard | `lock_orb` | True | 0 | - |
| Wizard | `orb_push` | {x:50, y:-50} | 0 | - |
| Yharim | `Reduce` | True | 0 | - |

## Chara `preload`

- `Asunder` ar10: padrao acerta 1 dano 75 t18 / trocado acerta 1 dano 25 t18
- `Devastation` chao10: padrao acerta 1 dano 20 t18 / trocado acerta 1 dano 10 t18
- `FoundYou` ar10: padrao acerta 1 dano 135 t26 / trocado acerta 1 dano 90 t26
- `FoundYou` chao10: padrao acerta 1 dano 135 t26 / trocado acerta 1 dano 90 t26
- `Perception` ar10: padrao acerta 0 dano 0 t15 / trocado acerta 0 dano 0 t27
- `Perception` chao10: padrao acerta 0 dano 0 t15 / trocado acerta 0 dano 0 t27
- `Pursuit` chao10: padrao acerta 1 dano 15 t21 / trocado acerta 1 dano 10 t21
- `Rupture` chao10: padrao acerta 0 dano 0 t26 / trocado acerta 0 dano 0 t35
- `Slaughter` ar10: padrao acerta 1 dano 17 t14 / trocado acerta 1 dano 7 t14
- `Terminate` ar10: padrao acerta 0 dano 0 t28 / trocado acerta 0 dano 0 t42
- `Terminate` chao10: padrao acerta 0 dano 0 t28 / trocado acerta 0 dano 0 t42
- `Unhinged` chao10: padrao acerta 1 dano 21 t19 / trocado acerta 1 dano 7 t19

## Chara `switch`

- `OnesOwnShadow` ar10: padrao acerta 0 dano 0 t19 / trocado acerta 0 dano 0 t60
- `OnesOwnShadow` chao10: padrao acerta 0 dano 0 t19 / trocado acerta 0 dano 0 t60

## Chara `tele_domain`

- `Asunder` ar10: padrao acerta 1 dano 75 t18 / trocado acerta 0 dano 0 t28
- `Cleave` ar10: padrao acerta 1 dano 15 t16 / trocado acerta 0 dano 0 t15
- `Devastation` chao10: padrao acerta 1 dano 20 t18 / trocado acerta 0 dano 0 t30
- `Eviscerate` ar10: padrao acerta 1 dano 60 t20 / trocado acerta 0 dano 0 t23
- `Gash` ar10: padrao acerta 1 dano 15 t19 / trocado acerta 0 dano 0 t18
- `Huntress` chao10: padrao acerta 0 dano 0 t36 / trocado acerta 0 dano 0 t41
- `Incision` chao10: padrao acerta 1 dano 50 t17 / trocado acerta 0 dano 0 t18
- `Lacerate` chao10: padrao acerta 1 dano 65 t19 / trocado acerta 0 dano 0 t18
- `Scar` chao10: padrao acerta 1 dano 45 t17 / trocado acerta 0 dano 0 t25
- `Sever` ar10: padrao acerta 1 dano 15 t15 / trocado acerta 0 dano 0 t16
- `Slash` chao10: padrao acerta 1 dano 35 t16 / trocado acerta 0 dano 0 t18
- `Slaughter` ar10: padrao acerta 1 dano 17 t14 / trocado acerta 0 dano 0 t20
- `Slicer` chao10: padrao acerta 1 dano 20 t20 / trocado acerta 0 dano 0 t20
- `Stab` chao10: padrao acerta 1 dano 20 t14 / trocado acerta 0 dano 0 t16
- `Unhinged` chao10: padrao acerta 1 dano 21 t19 / trocado acerta 0 dano 0 t35
- `Wait` chao10: padrao acerta 0 dano 0 t10 / trocado acerta 0 dano 0 t15

## Cowboy `detonate`

- `ForesightNeutral` ar10: padrao acerta 0 dano 0 t14 / trocado acerta 1 dano 80 t20
- `ForesightNeutral` chao10: padrao acerta 0 dano 0 t14 / trocado acerta 1 dano 80 t20

## Cowboy `shift`

- `ForesightNeutral` ar10: padrao acerta 0 dano 0 t14 / trocado acerta 0 dano 0 t60
- `ForesightNeutral` chao10: padrao acerta 0 dano 0 t14 / trocado acerta 0 dano 0 t60

## Diavolo `ReturnKC`

- `TackleCommand` chao10: padrao acerta 1 dano 40 t21 / trocado acerta 1 dano 130 t21

## Diavolo `desiredOffset`

- `ChopCommand2` ar10: padrao acerta 0 dano 0 t10 / trocado acerta 1 dano 85 t20
- `ChopCommand2` chao10: padrao acerta 0 dano 0 t10 / trocado acerta 1 dano 85 t20

## Gyre `Catch`

- `Balaslice` ar10: padrao acerta 0 dano 0 t18 / trocado acerta 0 dano 0 t13
- `Balaslice` chao10: padrao acerta 0 dano 0 t18 / trocado acerta 0 dano 0 t13
- `Wheel` ar10: padrao acerta 0 dano 0 t16 / trocado acerta 0 dano 0 t13
- `Wheel` chao10: padrao acerta 1 dano 40 t22 / trocado acerta 0 dano 0 t13

## Mutant `juke_dir`

- `AcidSlashH` ar10: padrao acerta 1 dano 90 t24 / trocado acerta 0 dano 0 t26
- `AcidSlashH` chao10: padrao acerta 1 dano 90 t24 / trocado acerta 0 dano 0 t26
- `AcidSlashJ` ar10: padrao acerta 1 dano 90 t20 / trocado acerta 0 dano 0 t31
- `BiteGrab` chao10: padrao acerta 1 dano 120 t37 / trocado acerta 0 dano 0 t30
- `CausticBarrage` ar10: padrao acerta 1 dano 95 t17 / trocado acerta 0 dano 0 t18
- `CausticBarrage` chao10: padrao acerta 1 dano 65 t17 / trocado acerta 1 dano 50 t17
- `CausticBarrageAir` ar10: padrao acerta 1 dano 80 t17 / trocado acerta 1 dano 110 t19
- `CausticBarrageAir` chao10: padrao acerta 1 dano 95 t17 / trocado acerta 1 dano 125 t17
- `GasBomb` ar10: padrao acerta 0 dano 0 t18 / trocado acerta 0 dano 0 t15
- `GroundToAirSpin` chao10: padrao acerta 1 dano 38 t17 / trocado acerta 1 dano 19 t17
- `Kick` chao10: padrao acerta 1 dano 85 t20 / trocado acerta 0 dano 0 t23
- `OverheadClaw` chao10: padrao acerta 1 dano 100 t22 / trocado acerta 0 dano 0 t23
- `Rebirth` ar10: padrao acerta 1 dano 145 t22 / trocado acerta 0 dano 0 t26
- `Rebirth` chao10: padrao acerta 1 dano 145 t22 / trocado acerta 0 dano 0 t26
- `Wait` chao10: padrao acerta 0 dano 0 t10 / trocado acerta 0 dano 0 t12

## Ninja `pull`

- `StickyBomb` chao10: padrao acerta 0 dano 0 t28 / trocado acerta 0 dano 0 t30

## Ninja `release`

- `DiveKick2` chao10: padrao acerta 1 dano 76 t22 / trocado acerta 0 dano 0 t23
- `DropKick` chao10: padrao acerta 1 dano 115 t21 / trocado acerta 0 dano 0 t23
- `GroundedSweep` chao10: padrao acerta 1 dano 120 t17 / trocado acerta 0 dano 0 t22
- `JumpKick` ar10: padrao acerta 1 dano 100 t21 / trocado acerta 0 dano 0 t29
- `JumpKick` chao10: padrao acerta 1 dano 100 t21 / trocado acerta 0 dano 0 t26
- `NunChukLight` chao10: padrao acerta 1 dano 80 t17 / trocado acerta 0 dano 0 t19
- `SlideKick` chao10: padrao acerta 1 dano 70 t17 / trocado acerta 0 dano 0 t17
- `StickyBomb` ar10: padrao acerta 0 dano 0 t40 / trocado acerta 0 dano 0 t41
- `StickyBomb` chao10: padrao acerta 0 dano 0 t28 / trocado acerta 0 dano 0 t29
- `Stomp` chao10: padrao acerta 1 dano 100 t22 / trocado acerta 0 dano 0 t23
- `UppercutAir` ar10: padrao acerta 1 dano 150 t16 / trocado acerta 0 dano 0 t42

## Robot `drive_cancel`

- `EyeBeam` chao10: padrao acerta 0 dano 0 t19 / trocado acerta 0 dano 0 t20
- `Lariat` chao10: padrao acerta 1 dano 60 t17 / trocado acerta 1 dano 30 t17
- `Propel` chao10: padrao acerta 0 dano 0 t13 / trocado acerta 0 dano 0 t14

## The Knight `SwayOpp`

- `Earth Strike` ar10: padrao acerta 1 dano 135 t28 / trocado acerta 0 dano 0 t35
- `Earth Strike` chao10: padrao acerta 1 dano 135 t26 / trocado acerta 1 dano 20 t29
- `Golden Stars` chao10: padrao acerta 1 dano 54 t20 / trocado acerta 0 dano 0 t34
- `Split Storm` ar10: padrao acerta 1 dano 190 t27 / trocado acerta 0 dano 0 t25
- `Split Storm` chao10: padrao acerta 1 dano 190 t27 / trocado acerta 1 dano 50 t27

## The Knight `SwayProj`

- `Golden Stars` chao10: padrao acerta 1 dano 54 t20 / trocado acerta 1 dano 68 t20
- `Lone Star` chao10: padrao acerta 1 dano 20 t22 / trocado acerta 1 dano 38 t22

## The Knight `SwaySelf`

- `Cataclysm` ar10: padrao acerta 1 dano 84 t23 / trocado acerta 1 dano 60 t25
- `Cataclysm` chao10: padrao acerta 1 dano 84 t23 / trocado acerta 1 dano 60 t24
- `Earth Strike` ar10: padrao acerta 1 dano 135 t28 / trocado acerta 1 dano 20 t34
- `Earth Strike` chao10: padrao acerta 1 dano 135 t26 / trocado acerta 1 dano 20 t29
- `Split Storm` ar10: padrao acerta 1 dano 190 t27 / trocado acerta 1 dano 95 t31
- `Split Storm` chao10: padrao acerta 1 dano 190 t27 / trocado acerta 0 dano 0 t25

## Wizard `fast_fall`

- `AirKick` ar10: padrao acerta 1 dano 95 t22 / trocado acerta 0 dano 0 t10
- `Combust` ar10: padrao acerta 1 dano 100 t19 / trocado acerta 0 dano 0 t23
- `ConfusingTouch` ar10: padrao acerta 1 dano 20 t13 / trocado acerta 0 dano 0 t24
- `ConjureWeapon` ar10: padrao acerta 1 dano 120 t21 / trocado acerta 1 dano 120 t22
- `Fall` ar10: padrao acerta 0 dano 0 t11 / trocado acerta 0 dano 0 t10
- `IceSpikeAir` ar10: padrao acerta 1 dano 90 t15 / trocado acerta 0 dano 0 t10
- `Liftoff` ar10: padrao acerta 1 dano 85 t18 / trocado acerta 0 dano 0 t13
- `MagicMissile` ar10: padrao acerta 1 dano 90 t19 / trocado acerta 1 dano 90 t22

## Wizard `hover`

- `AirKick` ar10: padrao acerta 1 dano 95 t22 / trocado acerta 1 dano 95 t18
