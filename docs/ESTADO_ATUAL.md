# Estado atual — mod EnemyLocalCoop (YOMI Hustle)

Atualizado em 2026-12-24. **Retomar pelo §100, "Ponto de parada"** (build `190-final`: a jogada prevista do rival deixou de perder nota pela NOSSA repeticao, e golpe punido na mesma situacao nao se repete). Antes: §99 (build `182-final`: rival atordoado valia como livre na simulacao e a IA jogava contra uma fuga que nao vinha; consertados os dois, a v4 passou a vencer o motor original). Antes: §98 (build `170-atual`: copia do ghost provada em replay, sem IA, e mais 17 defeitos genericos consertados; um deles fazia o raciocinio da IA mexer na partida de verdade). Antes: §97 (testador de ataques refeito, 14 mods novos, build `152-copia`: copia do ghost ~3x mais rapida com personagem de mod, 12 defeitos de ghost reaproveitado), §96 (avaliacao geral, build `136-easy`: a atualizacao do jogo de 12-21 tinha quebrado o parry de novo; Easy ficava parado em parry), §95 (auditoria geral, build `134-audit`; a 1.1.0 publicada tem os bugs dele), §94 (builds 130-133), §88 (`EnemyAI` 1.1.0 publicado na Steam Workshop, item 3853844733). Visão geral pública: `README.md` na raiz.
Build do `EnemyLocalCoop`: **`simtick-autopause`** (registrado em 2026-08-03, não reconferido depois).

> **Seções 14 e 24-27 são de um mod diferente** — `EnemyAI` vanilla (autoplay do
> §13). O §14 é do build `12-sim-optimized`: otimização do motor "sim" (fase 1/2,
> Juke, simulação pros 2 lados). Os §24-27 são a linha 34 → 35 → 36. Não confundir
> com o resto deste documento, que é `EnemyLocalCoop`.
> **Erros abertos do `EnemyAI`:** §82 e a seção 2 de `docs/PLANO_FORCA_2026-12-05.md`. O §27 é a lista antiga (linha 34-36).

> ⚠️ **O MultiHustle está DESLIGADO neste momento** — `workshop\content\2212330\2974289284\MultiHustle.zip`
> foi renomeado para `MultiHustle.zip.off` (§12.5). Com ele desligado o `EnemyLocalCoop`
> **não compila e fica inerte**. Para voltar ao normal: renomear de volta.

> **As seções 1-10 abaixo descrevem o build `groundfire-53` e a caçada ao crash.**
> Continuam válidas para o crash (seção 2) e para as armadilhas de ambiente
> (seção 8). A parte de IA foi reescrita — ver a **seção 11**, que é a mais nova
> e contradiz alguns pontos das seções 6 e 10.

O log do jogo sempre imprime `EnemyLocalCoop: build <nome>` no carregamento — confira
essa linha antes de qualquer análise, para ter certeza de qual zip o jogo carregou.
**Cuidado com qual arquivo de log você lê** — ver seção 8, é armadilha real.

---

## 1. O que este mod é

2 humanos (P1 e P3) contra IA (P2, e P4 no modo 2v2), rodando em cima do MultiHustle.
Fonte: `D:\dev\yomi hustle\mods\EnemyLocalCoop\`
Deploy: `tools\deploy.ps1` (valida sintaxe, remove BOM, zipa para a pasta de mods).

| Arquivo | Papel | Alcançado em partida? |
|---|---|---|
| `ModMain.gd` | registra extensões, imprime marcador de build, **auditoria de instalação** | sim |
| `game.gd` | times, HUD, buff do boss, varreduras de reparo, `fast_copy_to` (resync do ghost) | **sim** |
| `AIController.gd` | cérebro da IA + motor de decisão incremental | sim (arquivo nosso, não é extensão) |
| `CharacterSelect.gd`, `ModOptions.gd` | UI e opções | sim |
| `BaseChar.gd` | guard de fogo amigo em `hit_by` | **NÃO** — ver seção 3 |
| `Hitbox.gd` | reparo de `host` nulo | **NÃO** — ver seção 3 |
| `ThrowState.gd`, `GrapplingHook.gd` | guards de nulo | **NÃO** — ver seção 3 |

---

## 2. O CRASH — localizado com precisão, causa raiz ainda aberta

### 2.1. Assinatura (seis dumps completos)

```
EXCEPTION_ACCESS_VIOLATION, READ no endereço 0x38
método chamado: update_data, 0 argumentos
Variant receptor: type 0 = NIL
```

Ou seja **`null.update_data()`**. Neste build de release do Godot 3.5.1 isso **não** vira
erro de script: a checagem de nulo está dentro de `#ifdef DEBUG_ENABLED`, que não é
compilado, então a engine lê através de uma vtable nula e mata o processo.

> **Fato do Godot 3.5 que inverte a intuição:** objeto **liberado** é seguro (a engine
> rastreia deletados e devolve erro educado). Só **NIL** é fatal. Portanto:
> nunca apagar entrada de mapa, nunca inserir null — chave obsoleta é preço barato.

> **Segundo fato, aprendido tarde:** só **chamada de método** em NIL mata. Leitura ou
> escrita de propriedade em NIL gera erro de script e **aborta a função** graciosamente.
> Isso muda a análise de "primeiro toque" para "primeira chamada de método".

**Atenção:** a assinatura anterior documentada aqui era `is_in_group` com 1 argumento.
Aquela era **outro crash**, já resolvido. Não confunda os dois ao ler dumps antigos.

### 2.2. Onde é — pilha GDScript recuperada do dump (build 53, 17:05:42)

Isto **não é dedução**, é a pilha real, extraída com `tools\dump_gdstack.py`:

```
BaseObj.obj_local_center()        <- falha aqui, em obj.update_data() (BaseObj.gd:490)
GrapplingHookDefault._tick()      <- o chamador
ObjectState._tick_shared()
StateMachine.tick()
BaseObj.state_tick()
...
game.gd::simulate_one_tick()
AIController.eval_move() -> evaluate_button() -> _decision_step()
```

A cadeia é internamente coerente (`_tick_shared` chama o `_tick` do estado, `StateMachine.tick`
chama `_tick_shared`, `state_tick` chama a máquina), então não é resíduo de pilha.

**O gancho do Stickman é o culpado, confirmado.** Ele havia sido descartado por engano no
build 38 — ver seção 7.

### 2.3. Por que os dois `obj_local_*` são especiais

Varredura de todos os `update_data()` do jogo (`scratchpad\find_update_data.py`): são os
**únicos dois** cujo receptor é um **parâmetro**, isto é, os únicos onde o nulo vem de
quem chama, não de quem executa.

```gdscript
func obj_local_pos(obj: BaseObj):      # BaseObj.gd:477
    update_data()                      # :478  self, ok
    var pos = get_pos()
    obj.update_data()                  # :480  <- mata

func obj_local_center(obj: BaseObj):   # BaseObj.gd:487
    update_data()                      # :488
    var pos = get_hurtbox_center()
    obj.update_data()                  # :490  <- mata
```

Confirmação independente: as strings `'object_data'` e `'state_data'` aparecem no frame do
dump — são exatamente as chaves que `update_data()` escreve (BaseObj.gd:464 e 466), deixadas
ali pelo `self.update_data()` duas linhas acima.

### 2.4. O mistério que resta

O chamador **tem** a guarda, e ela está correta:

```gdscript
29: for obj_name in host.objs_map:
30:     var obj = host.objs_map[obj_name]
31:     if obj != null:                                   # <- guarda real
32:         if not obj.disabled and obj != host and obj != host.creator:
35:             if obj is BaseProjectile and not obj.hookable:
36:                 continue
37:             var obj_pos = host.obj_local_center(obj)  # <- NIL chega aqui
```

Verificado nos **tokens crus** do `.gdc`: linha 31 é `if ID[26]=obj != CONST=null`, e a
linha 37 está dentro do bloco (mesma indentação da 35). Nada reatribui `obj` entre elas.

Saídas já testadas e eliminadas:
- **valor NIL no mapa** — a guarda o pula (provado por teste), e o build 51 mediu **zero** NILs
- **objeto liberado** — abortaria a função na linha 32 com erro de script, não crash

Ainda não sei como o NIL atravessa.

### 2.5. Hipóteses derrubadas, cada uma com evidência

| Hipótese | Build | Como caiu |
|---|---|---|
| `host` nulo em states | 34, 40, 43, 46, 47 | varredura em lutadores, objetos, clones e spawns; **zero prints** em partida inteira |
| `host.opponent` nulo | 41, 42, 48 | varredura em dois pontos por tick (`process_opponents` + `ghost_tick`); **zero** |
| `creator` nulo | 49, 52 | varredura no resync **e** por tick (objeto nascido na simulação); **zero** |
| NIL no `objs_map` do ghost | 51 | teste derrubou o mecanismo **antes do deploy**; medição depois: zero NILs |
| `GroundFire._tick` | 53 | guarda escrita uma linha depois do uso (bug vanilla real), mas **não disparou** |
| `Wizard.tick:351` | — | guardado na linha 342; eu tinha lembrado errado |
| `Gun.shoot` | — | linha 27 chama `fighter.get_hurtbox_center()` **antes**; o dump nomearia essa |
| `game.update_data()` (p1/p2) | — | MultiHustle sobrescreve com laço sobre `players` e nunca chama o pai |

**A lista de 16 candidatos (sem guarda E primeiro toque) está esgotada.**

### 2.6. Mitigação disponível, não aplicada

O crash só ocorre dentro da simulação da IA, e `AIController.gd` é **arquivo nosso** — o
único ponto desta caçada com acesso de escrita ao caminho que dispara. Tirar `GrapplingHook`
da lista de candidatos da IA do Stickman elimina o crash pelo caminho que os dumps mostram,
ao custo de a IA nunca usar o gancho.

É **mitigação, não conserto**. Decisão do usuário, ainda pendente.

---

## 3. Descoberta estrutural: metade das nossas extensões nunca roda

A auditoria de instalação (build 45, `ModMain._coop_audit`, permanente) mostra que os **sete**
`installScriptExtension` pegam, com as contagens esperadas:

```
audit res://characters/BaseChar.gd  stacked=2  INSTALLED
audit res://mechanics/Hitbox.gd     stacked=3  INSTALLED   (vanilla + MultiHustle + nosso)
```

Mas em partida a cadeia real do lutador é:

```
Stickman.gd <- BaseChar.gd <- BaseObj.gd     <- pula direto para o VANILLA
```

O `BaseChar.gd` dessa cadeia tem `BaseObj.gd` como base, logo é o vanilla (o nosso teria o
vanilla como base). Causa: `Stickman.gdc` declara `extends Fighter`, **por `class_name`**.
O `take_over_path` do ModLoader afeta quem faz `load()` do caminho; **não** afeta a resolução
de base de um script já compilado no `.pck`, que chega na cópia pristina.
Confirmação lateral: `ObjectState.gd` aparece **duas vezes** na cadeia do `ThrowState`
sem que nenhum mod o estenda — o mesmo script carregado por duas rotas.

**Consequência prática:** `BaseChar.gd`, `Hitbox.gd`, `ThrowState.gd` e `GrapplingHook.gd`
são código correto, no caminho certo, por onde **nada passa**. O guard de fogo amigo e o
reparo de host nunca executaram uma linha em partida.

**Isso invalida retroativamente os builds 33, 36 e 37 como testes** — tratei "botei o guard,
o crash continuou" como refutação, quando o guard não rodava.

**Só `game.gd` e os arquivos de UI são superfície confiável.** Todo conserto novo tem que
caber ali.

### Classes que NÃO podem ser estendidas neste setup

| Classe | O que acontece | Build |
|---|---|---|
| `BaseObj` | trava o carregamento na inicialização, sem erro no log | 35 |
| `ObjectState` | mata a simulação-fantasma (`evals 0`, todos param) | 43 |

---

## 4. Consertos confirmados nesta sessão

**Freeze-frames de parry (bug de gameplay real, valia para toda partida MultiHustle).**
O MH reconecta o sinal `parried` sem o argumento que o vanilla passa, então
`on_parry(parrier)` nunca rodava. Corrigido sobrescrevendo `start_game` para religar com
o bind. Teste: `tools\test_start_game_parry_rebind.py`.

**Crash `is_connected` — era nosso.** O laço do rebind acima usava `players.values()` sem
`is_instance_valid`, e `setup_ghost_game()` chama `start_game` para **cada ghost**, então
rodava em toda decisão de IA. O dump nomeou `is_connected` com **3 argumentos**, e só existia
um lugar no mod com essa assinatura. Depois disso as partidas passaram de ~21 para 48–60
decisões antes de morrer do outro crash.

**Mais três derefs da mesma classe**, achados varrendo o arquivo: `players.values()[0]` na
sonda de extensão, `players[index]` no lado real do `fast_copy_to` (o ghost era checado, o
real não) e `players[index].opponent` na fiação de oponentes.

**Erros de log eliminados:** `late_init: Method not found` (stubs no `ModOptions.gd`) e
`_on_CharacterSelect_visibility_changed: Method not found` (no-op no `CharacterSelect.gd`).

---

## 5. Fogo amigo (P1 acertando P3) — código correto, mas INERTE

O funil certo é `BaseChar.hit_by()` — onde o dano chega no lutador, venha de golpe, projétil,
agarrão ou personagem custom. Times publicados via
`Global.set_meta("coop_teams", {1:0, 3:0, 2:1, 4:1})`.

Foi confirmado em jogo no build 17 (`blocked friendly fire P4 -> P2 via '1_HB_0'`, 6×).
**Mas a auditoria do build 45 mostra que a extensão `BaseChar.gd` não é alcançada** (seção 3).
Se o fogo amigo voltar a acontecer, é por isso — e o conserto terá que migrar para `game.gd`.

---

## 6. Performance — parcialmente resolvido

Cada jogada candidata custa **um resync completo do ghost** mais a simulação. O resync
**não é divisível** — truques de busca não resolvem, porque o custo fixo é pago por candidato.

Feito: motor incremental (a IA avalia ~1 candidato por frame enquanto o humano escolhe);
remoção do `_start_ghost` (reconstruía um `Game` inteiro por IA por turno); passada de leitura
do oponente só em Hard/Boss.

Medição no log: `resync 104ms [fighters 102 objs 1 clean 1]`.
**Alvo de otimização confirmado por medição: a clonagem de objetos**, não a cópia de lutadores
(em partidas com muitos projéteis chegou a 320ms vs 104ms). Ideia: pool de clones por nome.

Ruído conhecido do jogo base, **não é sintoma nosso**: spam de
`Timer was not added to the SceneTree` (já custou tempo perseguindo).

---

## 7. Ferramental (em `tools\` e no scratchpad)

### Análise de dump (`pip install minidump capstone pefile`)

| Script | O que responde |
|---|---|
| `dump_exception.py <dmp>` | tipo da exceção, endereço, registradores |
| `dump_method.py <dmp>` | **qual método** e em que tipo de Variant |
| `dump_gdstack.py <dmp>` | **a pilha GDScript real** — script + função por frame |
| `dump_scripts.py <dmp>` | scripts `res://` na pilha (menor offset = mais interno) |
| `disasm_crash_offset.py` | desassembla a função do crash (achou `Variant::call_ptr`) |
| `gdcheck.py` | sintaxe GDScript — o deploy roda sozinho |

`dump_gdstack.py` é o mais importante e o mais novo. Funciona porque o primeiro campo de
`GDScriptFunction` é `StringName source` (o caminho do script); varre a pilha procurando
ponteiros cujo primeiro campo resolve para `res://...`, e depois procura o `name` numa janela
adiante. **Detalhe crítico:** as strings do Godot no Windows são **UTF-16** (`wchar_t` de 2
bytes), com o tamanho em `ptr-4` incluindo o terminador. Decodificar como UTF-32 devolve nada.

### Leitura do jogo base (scratchpad)

`pck_extract.py`, `gdc_dump.py` (decompilador de `.gdc`), `find_update_data.py`,
`find_obj_local.py`.

**Duas correções que mudaram conclusões:**
1. A tabela de tokens do `gdc_dump.py` estava errada — todo operador saía trocado
   (`=` como `>>=`, `and` como `<=`, `==` como `and`). Eu estava lendo guardas de nulo
   ao contrário, **nos dois sentidos**. Corrigida contra a ordem do `gdscript_tokenizer.h`.
2. O `find_update_data.py` checava "receptor tocado antes?" incluindo a **linha da
   assinatura** da função, o que descartava todo `func f(obj): ... obj.update_data()`.
   Isso escondeu `obj_local_pos` e `obj_local_center` — o site real do crash — por horas.

### Testes (`tools\test_*.py`, 9 no total, todos passando)

Sem framework, só `assert` e `main()`. Rodar: `for t in test_*.py; do python $t; done`.

`test_start_game_parry_rebind` · `test_state_host_sweep` · `test_process_opponents` ·
`test_ghost_objs_map_nulls` · `test_ghost_opponent` · `test_players_null_guard` ·
`test_leeway` · `test_rotation` · `test_eval_frame_advantage`

O `test_ghost_objs_map_nulls` **derrubou uma hipótese minha antes do deploy** — é o motivo
de eles existirem. Cada teste documenta no docstring qual dump ou qual observação o motivou.

### Captura de dump — o que funciona

```powershell
# 1. matar tudo e ESPERAR (handles presos causam travamento na inicialização)
Get-Process procdump64,YourOnlyMoveIsHUSTLE -EA SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 8
# 2. armar ANTES de abrir o jogo
procdump64.exe -accepteula -ma -e -w YourOnlyMoveIsHUSTLE.exe "D:\dev\yomi hustle\crashdumps"
# 3. só então lançar
```

Anexar por PID a um processo **já rodando** funcionou às vezes e travou o jogo na
inicialização outras. Armar com `-w` antes de lançar é o caminho confiável.
Códigos: exit 1 = dump capturado; exit 0 + "Dump count not reached" = saída limpa.
Dumps caem em `crashdumps\` (~1,6 GB cada; apagar depois de analisados).

---

## 8. Armadilhas do ambiente (todas custaram tempo real)

**1. Rotação de log do Godot.** O `godot.log` é um stub com buffer; o conteúdo da sessão
corrente só fica legível **depois que o processo morre**. O arquivo `godot_<timestamp>.log`
é o da sessão **anterior**, renomeado no startup da nova — o timestamp é a hora da
**rotação**, não do início. Li o arquivo errado três vezes e conclui "o jogo travou na
inicialização" quando estava rodando normalmente.
**Fonte confiável de qual build está no ar: o zip implantado**, não o log.

**2. `ps -p` não vê processos Windows.** O monitor usava isso e deu `PROCESS_DIED` falso.
Usar `tasklist -FI "PID eq <pid>" -NH`.

**3. `Compress-Archive` grava separador `\` nos nomes das entradas** e o mod loader não acha
os arquivos. O `deploy.ps1` agora empacota com `zipfile` do Python e arcname com `/`.

**4. Anotação de tipo com `class_name` impede o script de compilar, em silêncio.**

```gdscript
func get_colliding_hitbox(hitboxes, hurtbox) -> Hitbox:   # <- matou o mod inteiro
```

Sem compilar não há base script; sem base script a extensão não instala. O `ModMain` ainda
imprime o marcador, então **parece tudo normal com o mod inerte**. Nenhuma anotação de tipo
sobrevive nesse arquivo. Sobrou um `is ObjectState` em `get_colliding_hitbox` — mesma classe
de risco, compila hoje; primeiro suspeito se aparecer `Missing dependencies`.

**5. `Missing dependencies` no log = extensão não instalada.** Sintoma mais barato de
monitorar. (Nesta sessão: zero ocorrências, o que ajudou a provar que o problema da seção 3
é de *resolução de herança*, não de instalação.)

---

## 9. Método — o que funciona e o que não funciona

**Não funciona:** correlacionar sintomas no log e consertar o suspeito mais provável.
Nesta sessão foram **oito hipóteses derrubadas** por esse caminho, cada uma custando um build
e uma partida.

**Funciona:** capturar o dump e extrair fatos duros. Os **dois únicos achados sólidos do dia**
(o `is_connected` e a pilha do gancho) vieram de dump, não de leitura de código.

> **Em crash nativo, capturar e ler o dump é o PRIMEIRO passo, não o último.**

**Corolários, todos pagos caro:**

- Quando um guard **não dispara**, isso é evidência forte de que o problema não está ali —
  usar para **eliminar** hipóteses, não para adicionar mais guards. Mas só vale se o guard
  realmente executa: confira na auditoria da seção 3 antes de concluir.
- Antes de confiar num instrumento, verifique se ele consegue produzir a **resposta oposta**.
  A antiga sonda `extensions live?` só sabia imprimir `false`, e seis builds foram planejados
  em cima dela.
- Escreva o teste **antes** do deploy. O `test_ghost_objs_map_nulls` matou uma hipótese que
  eu já estava implantando.
- Quando os dados vêm de fontes que não controlamos (MultiHustle + vanilla + personagens
  custom), **reparar o deref é determinístico**; consertar as fontes é bater-toupeira.
- Revisar conclusões antigas quando a base delas cai. Descartei o gancho no build 38 por ter
  provado que a *extensão* dele não instalava; o build 45 explicou o porquê e eu não voltei
  para revisar — o gancho era o culpado desde o começo.

---

## 10. Próximos passos

1. **Decisão pendente:** aplicar a mitigação da seção 2.6 (tirar `GrapplingHook` dos
   candidatos da IA) ou continuar caçando como o NIL nasce.
2. Se continuar: instrumentar do lado do `game.gd` o conteúdo de `objs_map` no tick em que o
   gancho está ativo — é a única variável de entrada do laço que crasha.
3. Migrar o guard de fogo amigo do `BaseChar.gd` (inerte) para `game.gd`.
4. Apagar `EnemyLocalCoop\GrapplingHook.gd`, `Hitbox.gd`, `ThrowState.gd` e `BaseChar.gd`
   ou documentá-los como inertes — hoje eles dão falsa sensação de cobertura.
5. Otimização: pool de clones de objeto no `fast_copy_to` (seção 6).

---

## 11. Reescrita da IA — sessão de 2026-07-21 noite / 07-22 madrugada

Tudo aqui foi **medido em log**, não deduzido. Cada afirmação diz de onde veio.

### 11.1. O que estava errado, em ordem de descoberta

**a) "Defesa infinita" — a IA jogava `Continue` todo turno.**
O motor incremental dividia a decisão em *estágios*; só o ÚLTIMO escolhe o
golpe próprio, e no Hard/Boss o estágio 0 é uma leitura do oponente. O relógio
de 3000ms sempre estourava dentro do estágio 0, então o `_finish_decision` caía
no `"Continue"` provisório. Prova: toda decisão saía `picked Continue | cands 9
| evals 6`, e **zero** linhas `pool (best` no log inteiro (esse print só existe
no fim de um estágio → nenhum estágio jamais terminou).

**b) Horizonte curto demais — a IA estava cega, não defensiva.**
Os fatores de profundidade multiplicavam: Easy em 2v2 lia `35 * 0.4 * 0.65 = 9`
frames. Mesmo com o piso, Hard/2v2 ficava em 22 — e o log mostra `er` (tick em
que a IA se recupera) grudado nesse teto em quase todo ataque, contra um
oponente ocioso pronto no tick 10. Isso fabrica `frame_advantage = -12` fixo,
todo ataque pontua negativo, e `Continue` (que não compromete nada, ~0) ganha.
Aconteceu **duas vezes** com números diferentes antes de a causa ser
identificada como horizonte e não como peso de score.

**c) Repetição de golpe.** A busca é 1 ply, sem memória, e acima de Easy a
folga é 0.01 (= "sempre o melhor"). Situação repetida → golpe repetido, pra
sempre: `AirDash2(11) AirDash2(11) AirDash2(11)`. **Não é bug de score** — o
score repetiu porque a situação repetiu. Reescrever a busca reproduz isso no
primeiro dia; só memória resolve.

**d) O lag tinha um multiplicador escondido.** `MAX_DECISION_MS = 220` era
orçamento **por passe**, e cada bot gastava o seu no mesmo frame. Boss = 4
passes × 4 bots = 16 × 220ms ≈ **3,5s de congelamento por turno**.

### 11.2. O que foi feito

| Mudança | Efeito medido |
|---|---|
| **Motor assíncrono DELETADO** (250 linhas) | 3000ms → 43-500ms por decisão |
| `MOD_DEPTH_SCALING` = **off** | profundidade 22 → 29-35 de 35; golpes variados |
| `MOD_MOVE_VARIETY` = **on** | acabou com `AirDash2 ×3`; peguei ele rebaixando um `Continue` que liderava |
| Piso do cap de variantes 1 → 2 | golpe deixa de ser julgado por um input arbitrário |
| Orçamento dividido pelo nº de bots | ~3,5s → ~800ms de congelamento por turno |
| `MOD_DEEP_PASS` = **off** | corta 2 dos 4 passes do Boss |

O motor assíncrono existia para evitar freeze, e nunca foi necessário: medido
`evals 8 | resync 58ms | ticks 176` ≈ 150ms de trabalho real esticados em
3069ms de relógio. Síncrono é mais simples **e** ~20x mais rápido no relógio.

### 11.3. Estrutura: módulos

`AIController.gd` abre com um bloco de `export var MOD_*`, cada um lido em
**um único ponto** do arquivo. Com todos off = a IA original do workshop.
Para bisectar, desligue de baixo para cima; a IA continua jogando enquanto isso.

`MOD_PREDICT_OPPONENT` · `MOD_DEEP_PASS` · `MOD_DEPTH_SCALING` ·
`MOD_VARIANT_CAP` · `MOD_CANDIDATE_ROTATION` · `MOD_LATENCY_BUDGET` ·
`MOD_MOVE_VARIETY`

### 11.4. NÃO volte para o `groundfire-53`

Testado em 2026-07-22 e medido: **`evals 0` nas 20 decisões**, 4800-5700ms cada,
`picked Continue` sempre. Ele não é "a IA que lutava bem" — ele não avalia nada.
Sofre de (a) e (d) desta seção somados. Backup em `_backup/groundfire-53/`
apenas como referência histórica.

### 11.5. Coisas provadas que parecem bug e NÃO são

**`cands 1` / sequências de `Continue`.** Provado cruzando com o estado real do
lutador (`[DRAWDBG] ... cur=<estado>`):

```
picked BackSlash | cands 28  →  cur=BackSlash  →  Continue(1) ×5  →  picked Dash | cands 21
```

O golpe escolhido leva vários turnos executando, e nesses turnos o jogo oferece
só `Continue`. Idem `cur=HurtGrounded` e `cur=BackThrow`. **Sempre confira o
campo `cands` antes de chamar repetição de bug.** Na última sessão medida: 39
`Continue` forçados (`cands=1`), 16 com só 2 opções, e apenas **5 de 120** com
menu real — ou seja, a IA quase nunca escolhe ficar parada.

### 11.6. Aberto — a IA 4 fica isolada

Diagnóstico de distância (`DIST`/`HP` no log de decisão, build
`modular-3-distdiag`):

```
AI4 Continue        cands=2  DIST=770  HP=1500v1389
AI4 ParrySuper      cands=14 DIST=606  HP=1500v1390   <- parry no vazio
AI4 ParryHigh       cands=14 DIST=392  HP=1500v1390
```

AI 1/2/3 brigam normal (DIST 72-200, HP caindo 1500→1320). A AI 4 nasce a 770
(spawn P4 = +2d, mais longe dos alvos P1/P3), o HP dela nunca muda, e ela dá
parry no vazio enquanto se arrasta (~40 de aproximação por turno). A longa
distância tudo pontua `dmg=0` e a escolha vira arbitrária entre defesas
empatadas em ~0. **Este é o boneco "parado sem atacar".**

### 11.7. Próximo alvo de performance, já medido

Perfil do resync na sessão modular: **objetos 2122ms (53%)** vs lutadores
1836ms (46%). Com projéteis em campo chega a `resync 242ms [fighters 23 objs
217]`. A correção é o **pool de clones por nome** no `fast_copy_to` — trabalho
de verdade, não ajuste de constante. Confirma a seção 6.

### 11.8. CRASH — o conserto do gancho estava no lugar errado

Dump `260721_231915`, pilha GDScript real via `tools\dump_gdstack.py`:

```
BaseObj.obj_local_center()        <- NIL.update_data() mata aqui
GrapplingHookDefault._tick()
ObjectState._tick_shared()  →  StateMachine.tick()  →  BaseObj.tick()
grappling_hook.gd::tick()
MultiHustle/game.gd::tick()
game.gd::simulate_one_tick()      <- ATENÇÃO
AIController.eval_move() → evaluate_button() → get_best_move() → make_move()
```

Assinatura idêntica às anteriores (`ACCESS_VIOLATION` lendo `0x38`,
`update_data`, 0 args, base NIL).

**O achado:** esse caminho passa por `simulate_one_tick()` chamado DIRETO pelo
`eval_move` — **não** pelo `ghost_tick()`. Os builds bisect-3/4 puseram o
`_coop_fix_objs_map_nulls()` dentro do `ghost_tick()`, que esse caminho nunca
toca. Por isso o crash sobreviveu ao "conserto". O reparo tem que ficar no
caminho do `simulate_one_tick`. **Ainda não aplicado.**

### 11.9. Armadilha nova (me custou credibilidade, não só tempo)


Além da rotação de log da seção 8: **um dump existir não prova que a sessão do
usuário crashou.** Analisei um dump das 23:19:15 e reportei como se fosse da
partida dele; era de uma sessão que EU tinha aberto e que morreu 30s depois. A
sessão dele saiu limpa. **Confira o timestamp do dump contra o do log da sessão
em questão antes de atribuir.** Sinal barato: saída limpa do Godot imprime
`DynamicFont` / `ObjectDB instances leaked` / `Resources still in use` /
`MemoryPool allocs`; um crash nativo mata o processo e **nada disso aparece**.

---

## 12. Sessão de 2026-07-22 (madrugada/manhã)

Builds desta sessão: `simtick-objsmap` → **`simtick-autopause`**.

### 12.1. O crash: o reparo mudou de lugar (e o resultado foi silêncio)

Dump `260722_023018`, sessão do usuário (log 02:30:16 **sem** marcadores de saída
limpa = crash real, checagem do §11.9). Assinatura idêntica às sete anteriores:
`ACCESS_VIOLATION` lendo `0x38`, `update_data`, 0 args, receptor NIL, pilha
`BaseObj.obj_local_center ← GrapplingHookDefault._tick ← ... ← simulate_one_tick
← AIController.eval_move`. Última linha do log: `AI 4 picked GrapplingHook`.

**O que estava errado no conserto:** o `_coop_fix_objs_map_nulls()` estava
instalado **por chamador** (`ghost_tick`, `_process`), e cada dump novo nomeava um
chamador onde ele não estava. O de 02:30 vem do `ghost_game.simulate_one_tick()`
chamado DIRETO pelo `AIController` (linhas 718 e 874), que não passa por nenhum
dos dois.

**Feito:** override de `simulate_one_tick()` no `EnemyLocalCoop/game.gd` — o
gargalo pelo qual os três caminhos passam. O ghost recebe nosso script via
`set_script(Global.current_game.get_script())` (AIController.gd:1072), então vale
lá também. A varredura do `_process` foi **removida** (redundante e era scan de
dict por frame). O gate do gancho virou `_coop_fix_objs_map_nulls_if_hook()`.
Teste: `tools\test_simtick_sweep.py` — fixa a **posição** da chamada, que é o que
quebra toda vez, não o que ela faz.

**Resultado medido: o print one-shot do reparo NUNCA apareceu**, com gancho em
campo (AI 3 e AI 4 escolheram `GrapplingHook` na partida). Isso é dado, não
ausência de dado: reforça o §2.4 de que **o NIL não vem do `objs_map`**. O crash
também não reproduziu — a sessão foi encerrada por `taskkill`, não por crash.

### 12.2. Bug NOVO achado e consertado: loop de revanche do autoplay

Sintoma relatado: "a IA travou dando dash / se defendendo infinitamente". O log
diz outra coisa:

```
linha 874: AI 4 took 306ms | picked StickyBomb | cands 17 | depth 35/35
linha 908: unlocked achievement: ACH_CHESS      <- a partida ACABOU
linha 909..1716: banner de start_game × 13, ZERO decisões
```

Treze `start_game` seguidos sem uma única decisão. A única coisa no mod que aperta
botão em intervalo é `_coop_auto_continue` (0,2s), e na tela de resultado o
`ContinueAll()` é **revanche** — o mod reiniciava a partida mais rápido do que um
bot faz um turno (~250ms + construção do ghost). Na tela: bonecos parados na pose
em que nasceram.

**Conserto:** `_coop_auto_continue` pausa quando qualquer lutador está com `hp <= 0`,
e loga uma vez. Solta sozinho quando o HP volta na revanche (senão o próximo
autoplay trava esperando espaço). Teste: `tools\test_auto_continue_pause.py`.

**Comparação que provou não ser regressão:** a sessão das 02:30 (antes da mudança)
tem **1** banner de start e 20 decisões — ela crashou antes de a partida terminar,
por isso o loop nunca apareceu.

### 12.3. O bug do score: medido, e ele é HERDADO

Constantes: `DISTANCE_MODIFIER 0.1`, `DAMAGE_MODIFIER 1`, `FRAME_ADVANTAGE_MODIFIER 20`.
Duas linhas reais do log:

```
eval StickyBomb    fa=0 (er=26 opr=26) dmg=0  dist=164 -> 164     (errou tudo, só andou)
eval GrapplingHook fa=6 (er=14 opr=20) dmg=60 dist=13  ->  73.3   (acertou 60 de dano)
```

Causa: `if damage == 0: distance_modifier *= 10` (0.1 → 1). Fora do alcance
**todo** candidato tem `dmg=0`, então o ranking vira "quem anda mais" → dash →
continua fora de alcance → dash. É um ponto fixo.

**Essa linha está no mod original do workshop:** `EnemyAI/AIController.gd:442-443`,
e também no `groundfire-53`. Não foi a reescrita, não foi nenhum build nosso —
veio na base e nunca foi tocada. **Não trate como regressão.**

Por que no mod 1v1 original não aparecia: em duelo o oponente fica a 72-200 de
distância, quase todo candidato produz `dmg != 0` e o amplificador quase nunca
dispara. Nosso log de 2v2: `DIST 250, 375, 416, 452, 508, 678`.

**A trava anti-repetição está ligada e é ruído.** `REPEAT_PENALTY = 25`, com o
comentário "evals rodam de -30 a +30". Os evals medidos vão de -227 a +341.
Descontar 25 de um dash de 164 não muda o vencedor.

**A busca vê 2 de 17.** `evals 2 | cands 17` em quase toda decisão: o orçamento é
`MAX_DECISION_MS 400 / 4 bots = 100ms` por passe e o resync sozinho custa 60-270ms
— o primeiro candidato já estoura o orçamento. Confirma o §11.7 (pool de clones).

**Os 4 bots escolhem o mesmo golpe** (`Wait ×4`, `DashForward ×4`, `Fireball ×4`):
`_cand_offset` nasce 0 em todo controlador, então os quatro pontuam a mesma janela
na mesma ordem.

Plano de conserto (não aplicado) em `~\.claude\plans\mutable-wondering-shannon.md`:
teto no termo de aproximação, penalidade relativa/escalante, leeway maior no empate.

### 12.4. Correção do registro: quem planta o NIL

O §2 e o `test_ghost_objs_map_nulls.py` atribuem ao `copy_to` do MultiHustle a
linha que insere NIL. Ela existe **também no mod de IA**, herdada do workshop:

```gdscript
game.objs_map[str(game.objs_map.size() + 1)] = null    # EnemyAI/game.gd:70
```

Ou seja: qualquer versão nossa que copie o `fast_copy_to` do 1v1 leva o
plantio de NIL junto.

### 12.5. Experimento: desligar o MultiHustle

MultiHustle é **assinatura do Workshop**
(`D:\Steam\steamapps\workshop\content\2212330\2974289284\MultiHustle.zip`), não um
zip na pasta de mods. Desligado renomeando para `MultiHustle.zip.off`.

Resultado, lido na carga em 25 segundos:

```
Missing dependencies  ×2
audit res://SoupModOptions/ModOptions.gd  stacked=2  INSTALLED
audit res://game.gd                       stacked=1  *** MISSING ***
audit res://ui/CSS/CharacterSelect.gd     stacked=1  *** MISSING ***
```

**Sem MultiHustle o `EnemyLocalCoop/game.gd` não compila** — ele é construído em
cima de `players`, `current_opponent_indicies` e `multiHustle_CharManager`, que são
do MH (vanilla usa `p1`/`p2`; o mod 1v1 não menciona `players` uma única vez). O
mod fica no ar e **inerte**, com o marcador de build imprimindo normalmente
(armadilha §8.4).

**Consequência para o plano "só autoplay com nossa IA":** não é portar 1275 linhas
de `players` para `p1`/`p2`. A versão vanilla já existe — `yomi enemy\EnemyAI\game.gd`,
389 linhas, com `fast_copy_to` e `fighter_fast_copy` funcionando sem MH. O caminho é
partir dela e acrescentar só o autoplay (um `AIController` para P1 e outro para P2 +
o `ContinueAll` com a pausa do §12.2), levando o `AIController.gd` nosso inteiro
(ele detecta `multihustle = false` sozinho). Ficariam de fora: HUD, times, buff do
boss, `CharacterSelect`, 2v1/2v2 e as varreduras que só existem por causa de 3-4
jogadores. ~450 linhas contra ~2600. **Decidido, não implementado.**

### 12.6. Ferramentas novas

| Arquivo | O que fixa |
|---|---|
| `tools\test_simtick_sweep.py` | a varredura tem que estar em `simulate_one_tick`, não nos chamadores |
| `tools\test_auto_continue_pause.py` | autoplay para de apertar ContinueAll com alguém em 0 hp, e solta na revanche |

Plano de melhoria do ferramental de dump (`dump_report.py` num comando só,
`arm_and_launch.ps1`, testar `-mp` no lugar de `-ma`) está no arquivo de plano
citado no §12.3. **Não implementado.**

---

## 13. Autoplay no EnemyAI (vanilla, sem MultiHustle)

O plano do §12.5 saiu do papel na parte barata: **autoplay nos dois lados** no
mod vanilla `yomi enemy\EnemyAI` (build `6-autoplay`), que compila sem o
MultiHustle. Não foi portado nada do coop — HUD, times, buff de boss e 2v1/2v2
continuam de fora.

**Como o turno resolve (lido do código do jogo, não deduzido):**

- `game.process_tick` só emite `player_actionable` **se `singleplayer or
  spectating`** (game.gd:1462/1479). Fora de singleplayer o mod inteiro fica
  mudo — o autoplay só funciona no modo solo.
- `is_waiting_on_player()` é `p1.state_interruptable or p2.state_interruptable`
  (game.gd:1311). O jogo só tica quando **os dois** submeteram.
- Quem limpa esse flag é `Fighter.on_action_selected` (BaseChar.gd:2940), e o
  painel chega lá sozinho: `ActionButtons.on_action_submitted` → sinal
  `action_selected` → `fighter.on_action_selected` (ActionButtons.gd:264).
  Por isso o `_auto_submit` chama `on_action_submitted` (o mesmo caminho do
  humano) e só cai no fighter direto se o painel não existir.
- Um `player_actionable` é um sinal do **jogo**, não do lutador: com um
  controlador por assento, os dois acordam no mesmo emit. O portão é
  `target_player.state_interruptable` — sem ele o assento que já submeteu
  decidia de novo e sobrescrevia o próprio golpe. Teste:
  `tools\test_autoplay_turn.py`.

**Sem revanche automática.** O `ContinueAll` do coop (§12.2) não foi portado:
foi ele que criou o loop de 13 `start_game` sem decisão. Fim de partida espera
clique humano.

**Estado do jogo para a IA:** `AIController.world_state()` devolve num dict
`tick`, os dois lutadores (`pos`, `vel`, `hp`, `state`, `grounded`, `facing`,
`combo`, `can_act`) e cada projétil vivo (`name`, `owner` = id do dono, `pos`,
`vel`, `state`, nº de hitboxes) — leitura direta, sem simulação. `pos`/`vel` são
os inteiros de ponto fixo do jogo (`BaseObj.get_pos/get_vel`). O "próximo frame"
é `next_frame_state()`: resync do ghost + `simulate_one_tick()` (custa um resync
inteiro, 60-270ms). Toggle `debug_world_state` no menu imprime o dict por
decisão. **Nada disso alimenta o eval ainda** — projétil hoje entra na nota só
indiretamente, como dano nos 35 frames simulados.

### 13.1. Como ler o código do jogo (era o que faltava)

O `.pck` só tem bytecode, e até aqui todo detalhe da base era deduzido de mod
alheio. Agora dá pra ler:

```
python tools\pck_extract.py .gdc <pasta>        # extrai os .gdc do jogo
python tools\gdc_decompile.py <pasta>\game.gdc  # bytecode -> código legível
```

Sai com espaços entre os tokens (não recompila), mas nomes de função, campos e
strings são os reais. `game.gd`, `main.gd`, `characters/BaseChar.gd` (a classe
`Fighter`), `obj/BaseObj.gd` e `ui/ActionSelector/ActionButtons.gd` são os que
respondem quase tudo.

| Arquivo | O que fixa |
|---|---|
| `tools\test_autoplay_turn.py` | os dois assentos submetem uma vez por turno, e quem já submeteu não decide de novo |

---

## 14. Sessão de 2026-07-22 (tarde) — otimização do motor "sim" no `EnemyAI` vanilla

**Mod diferente do resto deste documento**: tudo aqui é
`yomi enemy\EnemyAI\AIController.gd` (o vanilla autoplay do §13), não o
`EnemyLocalCoop`. Build no ar: `12-sim-optimized`. Plano de trabalho
completo (com o histórico passo a passo da conversa) em
`~\.claude\plans\quais-as-formas-de-composed-whistle.md`.

**Contrato mantido a sessão inteira**: `get_best_move()` (linha ~1461) e
`evaluate_button()` (linha ~1509) são a IA crua, baseline — **intocadas**,
byte a byte. Toda mudança nova vive em `get_best_move_optimized()` e em
funções novas, verificado por grep de chamador depois de cada edição. Setup
de teste: `_EnemyAIOptions.json` com `optimized_p1:false` (P1 = crua),
`optimized_p2:true` (P2 = v2), Medium, `debug_world_state:true`.

### 14.1. Redução de custo — medido em partida real

Filtro por balde na fase 1 (defender só com ameaça, atacar só se o alcance
fecha a tempo, mover nunca filtrado) + poda de variantes de movimento
(Jump de 8 direções vira ~3: aproximar/distanciar/neutro, via
`_extract_dir_vec` lendo a forma `{"x","y"}` que `ui/8Way/8Way.gd` sempre
produz) + cache fase1→fase2 (variante 0 é determinística, reaproveitar
custa zero risco).

**Resultado, 278 decisões reais**: sim-otimizada mediana 307ms/21 chamadas
vs sim-cru 840ms/53 chamadas (**-63% tempo, -60% chamadas**). Resync do
ghost (`setup_ghost_game`, instrumentado com `_resync_ms`/`_resync_calls`)
é ~22-24% do tempo nos dois motores — confirma que cortar chamadas ataca
resync e resto do custo junto.

### 14.2. Bug achado e corrigido: gate de ataque cego a golpe com dash embutido

O usuário notou a v2 favorecendo movimento demais. Causa: o gate de ataque
(`gap_at_hit = gap - closing_speed*startup`) só via a velocidade ATUAL do
lutador — não contava o avanço que o próprio estado do golpe já embute
(`Swipe`/`AcidSlashJ` e afins, dash durante o soco). Diferente do motor de
frame data (onde isso é só penalidade de score), o filtro por balde EXCLUI
de vez — o buraco pesa mais aqui. Corrigido somando `_state_advance(state)`
(já existia, mesmo propósito na pontuação de movimento) ao cálculo.

**Achado incompleto, descoberto depois**: `_state_advance` só lê 4 campos
EXPORTADOS genéricos (`force_speed`/`force_dir_x`/`enter_force_speed`/
`enter_force_dir_x`, `ObjectState.gd:48-56`). Conferido contra o próprio
`AcidSlashJ` (decompilado): o avanço dele é feito por **script**,
`_frame_9(): host.apply_force_relative(...)`, nunca toca esses 4 campos.
`_state_advance(AcidSlashJ)` = 0 — **o fix não cobre o exemplo que o
motivou**. Golpes com movimento "coreografado por frame" em vez de
declarado continuam podendo ser excluídos errado do balde ataque. Sem fix
barato (a única leitura correta é simular alguns frames, o que anula o
motivo do gate ser barato). **Hipótese forte, não confirmada** para nenhuma
partida específica ainda — ver §14.6.

### 14.3. Bug achado e corrigido: balde defender ignorava a própria previsão da IA

`threatened` vinha só de `_incoming_threat()`: reativo (golpe/projétil já
comprometido) ou um scan cego de pior-caso travado atrás de "oponente livre
pra agir JÁ" — nunca usava `opponent_action`/`opponent_data`, a previsão de
verdade que `make_move()` já calcula via leitura simulada completa antes de
chamar isto. Corrigido com `_predicted_attack_threat()`: resolve
`opponent_action` pro estado real via `state_machine.get_state()`
(confirmado seguro — devolve null pra nome desconhecido, sem erro,
decompilando `StateMachine.gd:243`) e lê `_state_frame_data` nele.
`threatened = _incoming_threat(...) OR _predicted_attack_threat(...)`.

### 14.4. Juke (Mutant): detectar e usar `juke_pips` — só na v2

Mecanismo lido de `characters/mutant/Beast.gd` (decompilado): `juke_pips`/
`juke_dir` só existem no Mutant (`Fighter`/`BaseChar.gd` base não tem).
`process_extra()` lê `extra.get("juke_dir")` (mesma forma `{"x","y"}` de
sempre) e aplica como burst de `move_directly()` por 3-6 ticks, por cima da
ação escolhida — não é teleporte, é deslocamento de graça, por isso estica
alcance de ataque. Custo: lateral = 2 pips, neutro = 1, back-juke +1. Único
bloqueio duro no motor é `queued_action == "DashBackward"`.

Implementado: `_juke_extra()` (gate por `evaluee.get("juke_pips") >= 2`,
`.get()` porque a maioria dos personagens nem tem o campo) e
`_try_juke_variant()` (re-simula o candidato vencedor da fase 2 com
`juke_dir` apontando pro oponente, só troca se melhorar). Chamado uma vez
por candidato sobrevivente, não por variante.

**Bug achado e corrigido antes de testar**: o candidato vencedor com Juke
tinha o placar certo, mas `queued_extra` final (`make_move()`) era
remontado do zero, sem `juke_dir` — o personagem executaria a versão SEM
Juke de verdade mesmo quando a pontuação escolheu a COM Juke. Corrigido
propagando o campo pelo dict de avaliação até `make_move()`.

**Escopo desta v1**: só balde ataque e movimento, direção sempre lateral
pro oponente. Fora: Juke defensivo (fugir — mecanicamente possível,
`is_invalid_state` da UI só bloqueia golpes tipo Defense, não Juke em si),
custo exato por variante (usamos o mínimo conservador de 2), e o gate de
fase 1 do balde ataque não conta o alcance extra que o Juke daria (mesma
classe do §14.2).

### 14.5. Simulação pros 2 lados: o oponente fantasma também ganha `extra`

Achado discutindo o cálculo de score: `eval_move()` sempre setou
`opponent.queued_action`/`queued_data` mas NUNCA `opponent.queued_extra`
(linha ~800). A previsão do oponente podia concluir "vai feintar" ou "vai
juke" e isso nunca chegava no ghost — o oponente simulado sempre lutava
"reto". Pré-existente (o buraco do feint já existia antes de qualquer
mudança desta sessão), só ficou visível ao propagar `juke_dir`.

Corrigido só no caminho v2: `opponent_extra` (default `null`) threading por
toda a cadeia (`eval_move`, `get_block_data`, `_approx_eval_button`,
`_evaluate_movement_button`, `_evaluate_button_cached`, `_try_juke_variant`,
`get_best_move_optimized`, `_get_best_move`) — só setado no ghost quando
não-null, então `get_best_move`/`evaluate_button` (que nunca passam esse
argumento) continuam byte a byte. Nova função `_extra_from_choice(choice,
di, feints_available)` reconstrói o extra real a partir do dict que
`get_best_move_optimized` devolve — reaproveitada tanto pro `queued_extra`
final da própria IA quanto pro `opponent_extra` da previsão.

Fora do escopo: a rodada dupla do Hard/Boss (`make_move` ~750-756) continua
sem essa previsão — mesmo escopo que o resto do Hard mode já tinha
(seção "Escopo desta rodada" do plano).

### 14.6. Teste real: P1 crua venceu P2 v2 numa partida Mutant vs Mutant

Log ao vivo, personagens confirmados pelos nomes de estado (`AcidSlashJ`,
`Swipe`, `CausticBarrage`, `Rebirth` = Mutant, dos dois lados). Resultado:
`venceu P1, hp 10 x 0` — a crua (que nunca tenta Juke, por desenho) bateu a
v2 (que tem Juke + todos os cortes de custo acima).

**Não deu pra confirmar a causa**: `debug_print()` (as linhas "Options
were"/"Picking X com eval Y") era **no-op sempre**, mesmo com
`debug_state` ligado — `# print(message)` comentado, só `pass`. Por isso o
log só tem timing e snapshot de posição/estado por decisão, nunca o
raciocínio por candidato. **Corrigido**: `if debug_state: print(message)`.
Aviso pro próximo teste: isso aumenta MUITO o log do lado que roda
`get_best_move` cru (`evaluate_button` chama debug_print 2x por variante
por candidato); o lado otimizado só imprime 1x por decisão. Prefira
partida curta, e o timing (`decisao levou`) fica menos confiável nesse
modo (print custa tempo real).

**Armadilha nova, mesma classe do §8.1**: mods não recarregam sozinhos. O
processo que gerou esse log foi lançado às 14:50, antes do deploy que
religou o `debug_print` — então mesmo essa partida (que já tem todo o
resto: balde, poda, cache, Juke, extra pros 2 lados) não tem o rastro novo.
**Confirme reinício do jogo depois de deploy, não só o build marker**
(que não muda por deploy nesta sessão — `12-sim-optimized` o tempo todo).

**Hipótese líder pra próxima rodada**: o buraco do §14.2
(`_state_advance` cego a avanço por script) explicaria diretamente P2
descartando golpes bons — `AcidSlashJ` está confirmado como um dos golpes
realmente usados nessa partida. Ainda não confirmado por dado de decisão.

### 14.7. Bug antigo, ainda aberto, não relacionado a esta otimização

Loop de reinício pós-partida com hp vencedor absurdo, reproduzido de novo
nesta sessão (`hp 818 x 0`, 46 repetições; também visto como `hp 683 x 0`
numa sessão anterior) — precedido de `ERROR: Timer was not added to the
SceneTree`, seguido de cascata de erro de saída suja (`ObjectDB instances
leaked`, `Resources still in use`, `Parameter "p_child" is null`). Raiz
não investigada — fora do escopo do trabalho de otimização. Note que o
`_coop_auto_continue`/pausa do §12.2 é do `EnemyLocalCoop`; o `EnemyAI`
vanilla não tem esse mecanismo (§13: "sem revanche automática, fim de
partida espera clique humano") — este loop aqui é outro bug, específico do
autoplay vanilla, não o mesmo já resolvido no coop.

### 14.8. Próximos passos

1. Reiniciar o jogo (pendente do usuário) pra pegar o `debug_print` ligado.
2. Rodar partida curta Mutant vs Mutant, ler "Options were" nos momentos de
   gap-close arriscado pra confirmar ou descartar a hipótese do §14.2/14.6.
3. Se confirmado: decidir se vale medir avanço por simulação (caro, mais
   correto) ou aceitar o limite do gate estático pra golpes scriptados.
4. Investigar o loop de reinício do §14.7 (bug separado, ainda sem dono).
5. Considerar Juke defensivo (fugir) e o gate de fase 1 contando alcance
   extra do Juke — ambos deferidos no §14.4.

---

## 15. Reforma de score — sessão de 2026-07-22 (noite)

Discutido em conversa, sem confirmação por log ainda. Objetivo: menos "correr
pra manter score" (o bug do §12.3, `distance_modifier *= 10` quando
`dmg == 0`, confirmado neste arquivo, linhas ~941-943 antes da mudança), mais
"luta bonita e agressiva", sem lógica por personagem.

**Implementado:** `eval_move_v2()` (nova função, `AIController.gd:988`),
cópia de `eval_move()` (linha 829, intocada) até o cálculo de
`frame_advantage`/`damage`/`distance_closed` — só a fórmula final de score
muda. Só os 4 call sites do caminho otimizado (`_approx_eval_button`,
`_evaluate_movement_button`, `_try_juke_variant`, `_evaluate_button_cached`)
chamam a nova versão; `evaluate_button()` (crua, linha ~1715) continua
chamando `eval_move` original — contrato "crua intocada byte a byte" do §14
preservado.

Mudanças na fórmula:
- Dano normalizado por `%HP` (`opponent.MAX_HEALTH`/`evaluee.MAX_HEALTH`), não
  dano cru — deixa a escala comparável entre personagens. Proporção 2:1
  causar/levar dano (`DAMAGE_WEIGHT_DEALT`/`DAMAGE_WEIGHT_TAKEN`).
- Distância vira neutra — removido o bônus por alcance/o bug do `*10`.
  Substituído por `APPROACH_NUDGE`, um empurrão fraco fixo que só desempata
  candidatos empatados em dano (nunca compete com um golpe que acerta) e não
  se aplica se o evaluee já está sendo combado.
- Bônus de punish (`PUNISH_BONUS`/`PUNISH_FA_THRESHOLD`): reaproveita
  `frame_advantage` (já calculado, proxy de "oponente em recuperação") em vez
  de classificar bloqueio/esquiva/erro — dado dedicado pra isso não existe no
  arquivo hoje (confirmado por exploração; viveria em `Fighter.gd`/`Hitbox.gd`,
  fora de escopo). Upgrade só se o proxy se mostrar grosseiro em teste.
- Bônus de combo (`COMBO_CONTINUE_WEIGHT = 0.05`): **desvio do que foi
  discutido** — a ideia original era "+5% do dano do golpe anterior", mas
  `eval_move_v2` resincroniza um ghost novo por candidato e não tem memória
  do hit real do turno passado. Aproximado com `opponent_is_hit` (combo já
  ativo) + dano deste mesmo candidato, mesmo efeito prático (recompensa não
  quebrar combo) sem plumbing novo.
- Segurança/`frame_advantage_modifier` (throttle se `distance_closed < 50`):
  mantido como estava, sem mudança.

**Não implementado, valores são chute inicial:** todas as constantes novas
(`APPROACH_NUDGE=3.0`, `PUNISH_FA_THRESHOLD=5`, `PUNISH_BONUS=8.0`,
`DAMAGE_WEIGHT_DEALT=2.0`, `DAMAGE_WEIGHT_TAKEN=1.0`,
`COMBO_CONTINUE_WEIGHT=0.05`) precisam de calibragem em partida real — só
foram escolhidas pra manter a proporção certa entre si (nudge/punish/combo
sempre pequenos frente a `%HP*2`), não medidas.

**Fora de escopo desta sessão** (decidido em conversa, ver plano
`~\.claude\plans\veja-o-estado-atual-iterative-fern.md`): vantagem de HP
(lutar vs. defender) descartada a favor do punish; `_state_advance` cego a
golpe scriptado (§14.2) não mexido; Juke completo e o experimento "cru vs
cru-melhorado" adiados; previsão do oponente no Hard/Boss mantida ausente de
propósito.

**Deploy:** `tools\deploy.ps1 EnemyAI`, build `12-sim-optimized`,
`gdcheck.py` 0 problemas. **Pendente:** jogar partida real e confirmar que
nenhum candidato escolhe "andar" quando um golpe já causaria dano, e que o
`debug_print` (religado no §14.6, precisa reiniciar o jogo) mostra o
raciocínio por candidato pra calibrar as constantes acima.

## 16. Diagnóstico do filtro fase-1 — sessão de 2026-07-23 (modo discussão, sem código ainda)

Usuário assistiu 2 partidas reais (P2 = IA nova/otimizada, P1 = crua,
confirmado em `_EnemyAIOptions.json`: `optimized_p1: false, optimized_p2:
true`). Sintomas relatados: IA nova perde grab, faz movimentos longos
defendendo mal, toma muitos parry.

**Causa raiz identificada por mineração de log** (`godot.log`, 379 blocos de
decisão parseados por script Python ad-hoc, 190 v2 / 189 crua, blocos
distinguidos pela ausência da linha "Assuming opponent chooses..." que só a
`get_best_move()` crua imprime): **não é a fórmula de score do §15** — é o
gate binário de `get_best_move_optimized()` (`AIController.gd` ~1479-1582),
que hoje corta candidatos com `continue` ANTES de `eval_move_v2` rodar:

- Balde `"attack"`: `if reach_with_juke < gap_at_hit: continue` — usa
  `_state_frame_data(state, owner)` (linha ~460), que só lê `Hitbox` filhos
  diretos do state do golpe. É cego a dano/alcance real de objeto spawnado
  (projétil). Grab entrou na avaliação em só 40% dos casos (76/190); um
  conjunto amplo de golpes ranged/gadget (Grenade, Missile, Chainsaw,
  Flamethrower, StickyBomb, LOIC, GrapplingHook, CommandGrab, etc.) **nunca**
  entrou (0/190 v2, vs. 25-50% na crua no mesmo confronto).
- Balde `"defend"`: gate binário em `threatened` (bool). `ParryHigh`,
  `ParrySuper`, `Roll` só entraram em 15-20% dos casos v2 vs. 80-85% na crua
  — explica "toma muito parry".
- Com attack/defend/ranged cortados na maior parte do tempo, `"movement"`
  (nunca filtrado) domina por eliminação — explica "movimentos longos".

**Precedente já existente no arquivo:** `_grab_damage()` (linha ~498) já
resolve o dano real do grab via nome de state de followup
(`ForwardThrow`/`BackThrow`/`AirDownThrow`) porque `ThrowBox.damage` é 0 —
citado como padrão frágil (lista por personagem) a NÃO repetir pra alcance.

**Desenho proposto (discutido, não implementado):** trocar os `continue`
binários por score contínuo de eficiência, reaproveitando valores já
calculados (`info.startup`, `info.plus`, `info.damage`) mais um termo novo
`hit_chance`:
- `attack` (melee): `folga = reach_with_juke - gap_at_hit`; `hit_chance =
  clamp(0.5 + folga / BUFFER, 0, 1)` em vez de corte duro.
- Balde novo `"ranged"`: detecção heurística (ex.: `info.reach` baixo com
  `info.damage > 0`, sem lista de nomes por personagem), `hit_chance` via
  constante chutada (`RANGED_BASE_CHANCE`, ex. 0.8) em vez da fórmula de
  melee — marcar `# ponytail:` (mesmo padrão do §15) pois não há dado barato
  de alcance/velocidade real de projétil.
- `defend`: `threatened` vira peso multiplicador, não mais gate.
- Consequência esperada (sem mecanismo extra): quando `hit_chance` de um
  ataque é baixo, seu score cai e `movement`/`defend` (que competem no mesmo
  `approx_best`/leeway, linhas ~1543-1556) ganham por comparação — não
  precisa de "modo defesa" separado.

**Pendente:** usuário ainda não deu sinal de "implementar". Próximo passo se
confirmado: escrever o score contínuo nos 3 baldes em
`get_best_move_optimized()`, manter `get_best_move()`/`evaluate_button()`
intocadas (contrato §14), marcar constantes novas `# ponytail:`, deploy +
`gdcheck.py`, validar em partida real com `debug_print` ligado.

## 17. Gate liberado + replay automático + stats — sessão de 2026-07-23

Usuário deu sinal ("C" — gate liberal, `eval_move_v2` filtra de verdade) e
pediu replay infinito com log de uso de golpe. Implementado, build
`13-continuous-gate-replay`, `gdcheck.py` 0 problemas, deploy ok. **Não
testado em partida real ainda.**

**Gate de fase-1 (`AIController.gd`, `get_best_move_optimized`):**
- Balde `defend`: removido o `if not threatened: continue` — não filtra mais,
  vira só um sinal (comentário no código); `eval_move_v2` decide se a defesa
  valeu a pena pela própria simulação.
- Balde `attack`: `if reach_with_juke < gap_at_hit: continue` virou
  `if reach_with_juke + ATTACK_MISS_MARGIN < gap_at_hit: continue` — nova
  constante `ATTACK_MISS_MARGIN = 150` (chute, calibrar com log), só corta
  alcance fisicamente impossível mesmo somando toda folga conhecida. Golpe
  com projétil/charge/dash scriptado (§16) agora entra na avaliação real.
- Novo orçamento `MAX_DECISION_MS = 400` (export var), checado nos dois loops
  (fase 1 e fase 2) via `OS.get_ticks_msec()` contra um deadline calculado no
  início da função — 2 bots rodando hoje (singleplayer), folga confortável.
  `get_best_move()`/`evaluate_button()` (crua) não tocados, contrato §14
  preservado.

**Replay automático infinito (`EnemyAI/game.gd`):**
- `_ai_on_game_won` agora chama `_ai_auto_rematch()` via `call_deferred`,
  só quando `autoplay` está ligado (humano jogando singleplayer não sofre
  reset forçado).
- `_ai_auto_rematch()`: zera `target_player` de cada `AIController` filho
  (senão fica preso a uma referência do fighter antigo liberado —
  `_start_decision_thread` só re-adquire quando o campo está null,
  `AIController.gd:324`), `queue_free()` em `p1`/`p2` (não `free()` direto —
  mesma lição do §7 sobre free síncrono), espera um `yield(get_tree(),
  "idle_frame")` pra garantir que os nomes "P1"/"P2" ficam livres antes de
  `start_game()` recriar os fighters, e chama `start_game(singleplayer,
  match_data)` de novo com os MESMOS personagens (match_data é guardado pelo
  próprio `start_game` em `self.match_data`, lido de volta aqui).
- **Risco não testado:** este caminho (reusar o mesmo `Game` node em vez de
  recarregar a cena) não tem precedente no arquivo — todo o histórico de
  crash (§2, §8) veio de bugs de ciclo de vida de nó parecidos com este.
  Primeira partida real precisa confirmar que não trava/crasha na transição.

**Logging de estatísticas (`EnemyAI/game.gd`):**
Diferente do design discutido em conversa (heurística por diff de HP), a
implementação usa os sinais que o `start_game` **base** já conecta
(`on_player_acted`, `on_parry`, `on_block` — vistos no `game.gd` vanilla
decompilado nesta sessão) — dado direto de quem parried/blocked, sem
adivinhar. `on_player_acted` fecha a ação pendente do jogador (dano
causado/tomado = diff de HP entre o início desta ação e da próxima do mesmo
jogador) e abre uma nova pendência; `on_parry`/`on_block` marcam a pendência
do ATACANTE (`parrier.opponent`/`blocker.opponent`) como parried/blocked.
Todos os três overrides chamam a versão base primeiro (`.on_player_acted(...)`
etc) — comportamento vanilla (hooks.*) preservado.

`_print_action_stats()` roda no fim de cada partida: por jogador, lista cada
ação usada (contagem, %hit, dano médio, dano tomado, notas parried/blocked) e
uma lista de "ESQUECIDOS" (`_forgotten_moves`, mesmo padrão de lookup do
`AIController` via `main.find_node("P"+id+"ActionButtons")`) — botões visíveis
que nunca apareceram nas stats da partida.

**Ferramenta de leitura do jogo base usada de novo:** `pck_extract.py` +
`gdc_decompile.py` em `res://game.gd`, `res://main.gdc` e `res://ui/UILayer.gdc`
pra confirmar que `on_player_acted`/`on_block`/`on_parry` existem no vanilla e
que `RematchButton`/`ContinueAll` (do coop) é caminho de rede, não aplicável
aqui — por isso o restart manual via `start_game` direto, não simulação de
clique de UI. Arquivos extraídos foram apagados do scratchpad depois de lidos.

**Próximos passos:**
1. Jogar partida real com autoplay ligado, confirmar que o rematch não trava
   nem crasha (risco do item acima).
2. Ler `[MATCH_STATS]` no log — confirmar se `ATTACK_MISS_MARGIN=150` já
   desbloqueia grab/ranged o suficiente, ou se precisa calibrar.
3. Se o gate liberado deixar `MAX_DECISION_MS` estourar toda hora (log vai
   mostrar via decisões cortadas no meio), subir o valor ou revisar o corte.

## 18. Crash em partida real + mitigação portada — sessão de 2026-07-23

Usuário rodou o build 13 e crashou **no meio da partida** (P2 em 77 HP, tick
1007, não no fim). Log lido em
`C:\Users\Pichau\AppData\Roaming\YourOnlyMoveIsHUSTLE\logs\godot.log` (achado
via busca — não é o `[unnamed project]` do `app_userdata`, é uma pasta própria
`YourOnlyMoveIsHUSTLE\logs\`). **Sem dump** (procdump não estava armado).

**Descartado de saída:** `_ai_on_game_won`/`MATCH_STATS`/rematch **nunca
apareceram no log** — o replay automático do §17 não chegou a rodar nem uma
vez, então não é a causa. A última decisão da IA (`AI 2 escolheu Continue`)
imprimiu normalmente; o crash veio DEPOIS, na simulação do tick seguinte —
mesma assinatura de sempre (processo morre sem nenhum marcador de saída
limpa, `DynamicFont`/`ObjectDB leaked`/etc ausentes, checagem do §11.9).

**Causa provável identificada por leitura de código, não por dump** (então
não confirmada 100%, mas o mecanismo é idêntico ao já provado em
`EnemyLocalCoop`): `EnemyAI/game.gd::fast_copy_to` (linha ~228) tem a MESMA
linha que o `EnemyLocalCoop` tinha —
`game.objs_map[str(game.objs_map.size() + 1)] = null` — herdada do workshop
tal e qual (já registrado no §12.4, mas nunca migrado pra cá). Essa linha
planta NIL no `objs_map` pra cada objeto descartado no clone; qualquer
`_tick` que ande esse dict sem guarda de nulo (`GrapplingHook` é o caso já
provado no coop, mas não o único possível) mata o processo com
`NIL.update_data()` — Godot 3.5.1 release não compila a guarda de nulo
(`#ifdef DEBUG_ENABLED`). **O `EnemyAI` nunca recebeu a mitigação que o
`EnemyLocalCoop` já tem desde o §12.1** — essa foi a lacuna.

**Conserto portado** (não é o mesmo bug resolvido de novo, é a MESMA
mitigação faltando num mod irmão): override de `simulate_one_tick()` em
`EnemyAI/game.gd`, chokepoint único que cobre partida real + ghost (o ghost
recebe este script via `set_script(Global.current_game.get_script())`,
`AIController.gd:1442` — confirmado no arquivo, mesmo padrão do coop). Repara
qualquer `objs_map[key] == null` com um fighter vivo (`_ai_any_fighter()`,
versão de 2 assentos do `_coop_any_ghost_fighter`, sem `players` dict porque
`EnemyAI` não tem MultiHustle). **Sem o gate por `GrapplingHook` que o coop
usa** (`_coop_fix_objs_map_nulls_if_hook`) — decisão deliberada: sem dump
apontando pra um state específico aqui, gatear por nome teria a mesma chance
de nunca disparar que já custou tempo real no coop (§11.8, "o conserto ficava
no lugar errado"). Custo do scan incondicional aceito: `objs_map` é pequeno
(P1/P2 + poucos objetos) e roda só por tick simulado, não por frame real —
diferente do caso do coop que gateava por rodar em `_process` (todo frame).

Deploy `14-objsmap-nil-guard`, `gdcheck.py` 0 problemas.

**Confirmado por leitura direta do `.gdc` decompilado**: `simulate_one_tick()`
no vanilla não recebe argumentos — override bate a assinatura exata.

**Pendente:** sem dump, esta é uma correção por inferência, não prova.
Próximo passo se o crash **persistir**: armar `procdump64.exe -accepteula -ma
-e -w` ANTES de abrir o jogo (§7) e capturar a pilha real — só assim dá pra
confirmar se é este NIL ou outra causa. Se o crash **sumir**, ainda não é
prova definitiva (pode ter sido só sorte/timing), mas é o dado que temos.

## 19. Sessão real com o build 15 — replay funcionou, dado sobre a v3

Log lido (`godot.log`, sessão `09:40:10`–`09:50`): **3 partidas reais
completas** (`partida #1/#2/#3`), HP final diferente em cada uma (nada do
loop "1500x1500" do build 13/14) — o conserto do §18 (`Main.setup_game()` em
vez de reaproveitar o node) funcionou. Sessão terminou por **fechamento
normal** (marcadores de saída limpa presentes — `DynamicFont`, `ObjectDB
leaked`, `Resources still in use`, checagem do §11.9), não por crash. O
crash de meio-de-luta relatado antes não reapareceu nesta sessão, mas 3
partidas não é dado suficiente pra descartar — segue sem confirmação por
dump.

**Dado real sobre a v3 (score contínuo + gate liberado desta sessão, §16/17):**
P2 (IA otimizada, Mutant) perdeu as 3 partidas de goleada contra P1 (IA crua).
`Continue` dominou 76-99 das ~100 decisões por partida. `Grab` e quase todo o
moveset de médio/longo alcance do Mutant (`CausticBarrage`, `JukeCharge`,
`Rebirth`, `GasBomb`, `AcidSlashH`, `Swipe`, `SwipeDown`, `Sweep`, `Kick`,
`Shockwave`, `BiteGrab`) ficaram na lista ESQUECIDOS **nas 3 partidas,
idênticos**. Conclusão: o gate liberado (§17) não foi suficiente sozinho —
o candidato até passa a ser avaliado, mas `eval_move_v2` pontua tão mal que
nunca vence `Continue` no leeway. Aponta pra pontuação (ou pro buraco do
§14.2, avanço scriptado invisível pro `_state_advance`) como o gargalo real,
não o gate. **Não investigado ainda — próximo passo se retomado.**

## 20. Replay: personagem aleatório vs Mutant fixo — sessão de 2026-07-23

Pedido do usuário: trocar o rematch pra sortear P1 entre todo o roster e
manter P2 sempre Mutant (era o que já estava sendo testado no §19). Build
`16-rematch-random-vs-mutant`.

Implementado em `_ai_auto_rematch()`: `_ROSTER` const com as 5 chaves reais
de `Global.name_paths` (confirmado no `Global.gd` decompilado — `Ninja`,
`Cowboy`, `Wizard`, `Robot`, `Mutant`; só essas 5, sem DLC no roster base).
`match_data.duplicate(true)` (evita mutar o dict que o match anterior ainda
podia estar usando) com `selected_characters` sobrescrito —
`{1: {"name": sorteado}, 2: {"name": "Mutant"}}` — resto do `match_data`
(stage_width, char_distance etc) intocado. `randomize()` chamado antes do
sorteio (RNG global do motor, não precisa de instância própria pra isto).
Print novo mostra o sorteio: `EnemyAI: rematch automatico #N | P1=<char>
P2=Mutant`.

Deploy `gdcheck.py` 0 problemas. **Não testado em partida real ainda** —
próximo passo é rodar e conferir se P1 varia entre os 5 personagens ao longo
de várias partidas (dado esperado: distribuição ~uniforme em amostra grande).

## 21. Crash de novo (build 16) + replay desativado — sessão de 2026-07-23

Terceira ocorrência do mesmo crash (log da sessão `09:57:24`): morre no meio
da luta (P2 com 117 HP, tick 739), **sem nenhuma `fim de partida` no log** —
confirma de novo que não é o replay (nem chegou a rodar) e que o guard de
NIL do §18 não resolveu. Ainda sem dump.

**Decisão do usuário:** desativar o replay automático (vai reiniciar partida
na mão) e, em vez de caçar o crash agora, focar em ter um jeito confiável de
**juntar os dados de uso de golpe pra analisar com calma** depois.

**Feito:**
- `_ai_on_game_won` não chama mais `_ai_auto_rematch()` (comentado, função
  fica no arquivo caso precise reativar).
- `_print_action_stats()` virou dono único do contador de partida
  (`Global.set_meta`) — antes o incremento vivia em `_ai_auto_rematch`, que
  não roda mais.
- Novo `_append_stats_file()`: cada partida grava uma linha JSON em
  `D:\dev\yomi hustle\enemyai_stats.jsonl` (`File.READ_WRITE` + `seek_end`,
  cria o arquivo se não existir) — sobrevive a reinício manual e a crash
  seguinte, junta dado de partidas separadas sem precisar caçar no
  `godot.log` (que roda por sessão inteira do processo, não por partida).
  Campos: uso por golpe (`count/dmg_dealt/dmg_taken/hit/parried/blocked`)
  por assento, golpes esquecidos, HP final.
- `tools\analyze_enemyai_stats.py`: lê o `.jsonl`, agrega todas as partidas
  (ou só as últimas N via `--last`), imprime uso consolidado por golpe e
  quantas partidas cada golpe ficou esquecido (`--demo` roda um
  autoteste com dado fake, `assert`-based).

Deploy `17-replay-off-stats-file`, `gdcheck.py` 0 problemas.

**Pendente:** jogar partidas manuais, deixar `enemyai_stats.jsonl` acumular,
rodar `python tools\analyze_enemyai_stats.py` quando tiver volume suficiente
pra reabrir a investigação do §19 (por que a v3 nunca usa Grab/ranged) com
dado agregado em vez de sessão única. O crash em si continua sem causa
confirmada — só dá pra avançar com dump real.

## 22. Causa achada pro "v3 quase não jogou" — orçamento de tempo estourando

Usuário perguntou o que mudou pra deixar a v3 tão ruim (`enemyai_stats.jsonl`
match #1: P2/Mutant usou `Continue` 69 de ~79 decisões, tomou 1310 de dano,
perdeu 1500 x 0). Batido contra o log real: `"AI 2 ... decisao levou"` (soma
das 2 chamadas por turno de `make_move` — previsão do oponente + escolha
própria, cada uma com seu teto próprio) aparece repetidamente em **500-700ms**,
**acima** do `MAX_DECISION_MS=400` que eu tinha acabado de introduzir no §17.

**Causa:** duas mudanças da mesma sessão se somaram. O gate liberado (§17)
faz muito mais candidato pagar a simulação cara (`_approx_eval_button`, um
resync de ghost cada — vi decisões com 30-34 chamadas de resync, >200ms só
nisso); o Mutant tem mais de 25 botões de golpe. Com esse volume, fase 1
e/ou fase 2 estouravam os 400ms no meio da varredura e devolviam `moves`
vazio → fallback `"Continue"` **por timeout, não por avaliação real**.
Bate exatamente com os 69/79 do dado real.

**Conserto:** `MAX_DECISION_MS` 400 → **1500** (`AIController.gd`), pedido
explícito do usuário depois de confirmar o diagnóstico. Ainda tranquilo pra
2 bots singleplayer (decisões reais vistas na faixa de 500-700ms por chamada,
1500 dá folga de sobra mesmo pro pior caso do Mutant). Deploy
`18-decision-budget-1500ms`, `gdcheck.py` 0 problemas.

**Pendente:** jogar de novo e conferir no `enemyai_stats.jsonl`/`analyze_enemyai_stats.py`
se `Continue` cai de proporção pro Mutant. Se ainda estourar (pouco provável
com essa folga), o próximo corte seria reintroduzir um filtro barato só pro
balde `defend` sem ameaça (não precisa de simulação pra saber que quase
sempre é ruim) em vez de subir o orçamento ainda mais.

## 23. Bug achado no próprio logging: `_ai_on_game_won` disparando repetido

Usuário pediu o relatório consolidado das partidas. `enemyai_stats.jsonl`
tinha 27 linhas, mas deduplicando por conteúdo de `p1`/`p2` (script Python
ad-hoc, não salvo) só **5 eram partidas distintas** — as outras 22 eram
repetições **idênticas** com stats **vazias** (`Continue` e todo o resto
zerados, HP igual à partida anterior). Conferido linha a linha
(`match 1..16` todos com `hp 814x0`, só o `match 1` tinha ações reais; `2..16`
vinham com `p1:{}, p2:{}`).

**Causa:** `_ai_on_game_won` (conectado ao sinal `game_won`) disparava de novo
pra uma partida que já tinha terminado — provavelmente o `Game` node continua
vivo na tela de resultado e algo (ainda não identificado exatamente qual
caminho) aciona o sinal outra vez sem nenhuma ação nova ter acontecido.
`end_game()` vanilla já tem `if game_finished: return` pra não rodar sua
própria lógica de novo, mas isso não impede o SINAL de disparar mais de uma
vez se a fonte do disparo repetido está em outro lugar.

**Conserto:** guard local `_match_over_reported` em `EnemyAI/game.gd` —
`_ai_on_game_won` retorna imediatamente se já rodou uma vez pra esta
instância de `Game`. Barato, cobre qualquer fonte do disparo repetido sem
precisar achar qual é. Deploy `19-dedup-match-report`, `gdcheck.py` 0
problemas.

**Ferramenta:** `tools\analyze_enemyai_stats.py` ganhou `--file <path>` (pra
apontar pra um arquivo deduplicado ou de teste). Dedup em si não foi
incorporado ao script (feito ad-hoc pra este diagnóstico) — considerar
adicionar se o bug acima não cobrir 100% dos casos futuros.

**Relatório real (5 partidas distintas, antes do guard):** P1 (roster
aleatório) venceu nas 3 primeiras (1500x0, 814x0, e mais uma), P2 (Mutant)
venceu as 2 últimas (726 e 149 de HP restante). `Continue` ainda domina pro
P2 (163 de ~290 ações somadas, mas isso é ANTES do fix do §22 — essas 5
partidas rodaram com `MAX_DECISION_MS` ainda em 400 ou pouco depois de subir
pra 1500, não dá pra separar por falta de tag de build no arquivo). Grab
nunca apareceu nas ações de P2 em nenhuma das 5; apareceu em 2 de 5 para P1.
`CausticBarrageAir`/`CausticBarrage` (Mutant) tiveram bom % de acerto
(76-83%) quando de fato tentados — sinal de que o problema é frequência de
tentativa, não qualidade de execução.

**Pendente:** o arquivo `enemyai_stats.jsonl` mistura partidas de builds
diferentes (16, 17, 18) sem nenhuma tag — considerar adicionar um campo
`"build"` ao registro se for continuar acumulando dado por muitas sessões.
Por ora, o usuário deve limpar/arquivar o `.jsonl` atual e recomeçar a
coleta agora que o guard do §23 evita as duplicatas.

**Campo `"build"` adicionado** ao registro do `.jsonl` (`_BUILD_TAG` const)
logo depois — evita misturar dado de sessões futuras sem saber de qual
versão veio. **Armadilha nova, mesma classe do §8.4** (anotação de tipo que
quebra compilação em silêncio): `deploy.ps1` acha a tag de build fazendo
`grep` de TEXTO no `.gd` (regex tipo palavra-chave+hífen, primeiro match do
arquivo) — trocar o `print()` pra usar a const em vez do literal quebrou o
parser (`"OK: build --"`), e um comentário explicando o problema, escrito
ACIMA do `print()` real, também quebrou (`"OK: build fazendo"`, o grep pegou
o comentário). Conserto: o `print()` mantém o literal inline (obrigatório,
convenção do projeto), a const só alimenta o campo do `.jsonl`, e nenhum
comentário acima do `print()` pode conter a palavra seguida de espaço+hífen/
palavra. Já documentado dentro do arquivo pra não repetir.

## 24. Leitura do build 34 + achado sobre a v2 (SideKick) + 2 consertos no logging — sessão de 2026-07-27

Build em campo: `34-log-score-config` (`EnemyAI/game.gd`). Não sei o que mudou
entre o §23 (build 19) e este — pulo de builds fora desta conversa, não
documentado aqui. Sessão analisada: `godot.log` das 17:04:44–17:27:21
(`C:\Users\Pichau\AppData\Roaming\YourOnlyMoveIsHUSTLE\logs\`, mesmo local do §18).
Saída limpa (marcadores do §11.9 presentes), sem crash.

### 24.1. Duas partidas reais, mais o loop-fantasma do §23 batendo de novo

`partida #1`: venceu P2 (v2/sim-otimizada), hp 0 x 101. `partida #2`: mesma
assinatura do §23 — stats zeradas, placar identico a #1 copiado (`hp 0 x 101`),
nenhuma ação nova. `partida #3`: venceu P1 (v1/sim-crua), hp 635 x 0 — P2
zerada. Depois da #3: **34 repetições idênticas seguidas** (`partida #4`..`#37`,
todas `hp 635 x 0`, stats zeradas) até o usuário fechar o jogo manualmente.

O guard `_match_over_reported` do §23 é por INSTÂNCIA de `Game` — não cobre
uma instância NOVA repetindo o resultado da instância anterior (que é
exatamente esse caso, já que o replay automático está desligado desde o §21;
a causa de qual mecanismo ainda dispara "fim de partida" sem luta nova não foi
investigada nesta sessão). **Pedido explícito do usuário: sempre excluir esse
tipo de repetição da análise e do próprio log daqui pra frente** — ver
memória `log_analysis_ignore_restart_loop`.

### 24.2. Achado sobre a v2: buraco específico contra `SideKick`, mais um buraco genérico de combo

Metodologia: sequências consecutivas de `Options were: ` (vazio) +
`Picking Continue` da v2 no log = presa em combo sem nenhum botão legal (cai
no fallback `_best_escape_di`, `AIController.gd:1908`). **Achado central: na
partida #1, três vezes SEPARADAS o P1 jogou `SideKick` (eval 50.11) e a v2
caiu exatamente no mesmo buraco — travada 7-9 decisões, eval batendo em
`-189.067` idêntico nas três ocorrências** (linhas 23404, 30165, 36583 do
log). Não é falta de sorte: é um golpe específico sem resposta, repetível.
A pior sequência isolada da partida #1 (linhas 2939-6024, 9 decisões, eval
até -190) não teve gatilho único identificável nas 25 linhas anteriores.

Na partida #3 (a derrota, hp 635x0), P1 era outro personagem (golpes
`TomeSlap`/`ConjureWeapon` = Wizard) e os piores travamentos vieram de golpes
DIFERENTES cada vez (`TomeSlap` eval -79, `Kick` eval -111, `ConjureWeapon`
eval -88.7) — não um buraco específico, e sim padrão genérico de não escapar
de combo depois de praticamente qualquer coisa que o Wizard comprometa.
Consistente com a v2 ter sido zerada nessa partida.

**Contagem agregada de `Continue` da v2:** 104 no total (70 na #1, 34 na #3).
Verificado direto no código (`AIController.gd:1797`) que `Continue` **já está
excluído** do sorteio-por-leeway — é o mesmo fix que a memória
`continue_overuse_root_cause` registrava como o único que funcionou (build 27).
Refeita a contagem correta (a primeira tentativa nesta sessão tinha um bug de
correlação — variável de "último pick" só era atualizada em linhas
`Picking Continue`, então herdava valor de decisão anterior quando a v2
escolhia outra coisa; corrigido atualizando em toda linha `Picking `): dos 104
`Continue`, **101 vieram do fallback de menu vazio** (`_best_escape_di`) e
**3 do sorteio proposital 50/50 com `Burst`** (`AIController.gd:1894`,
deliberado). **Zero casos reais de "tinha ataque bom e escolheu não fazer
nada"** — a v2 não tem esse bug específico neste build; o problema é ENTRAR
demais em estado sem botão nenhum, não a decisão dentro dele.

`_best_escape_di` teve um bug de propagação corrigido no MESMO dia (comentário
`ponytail (2026-07-27)` já presente no arquivo antes desta sessão começar): a
função calculava qual DI de fuga era melhor mas não guardava o DI vencedor no
resultado, então a execução real sempre usava o DI genérico de `make_move()`
— mesma classe de bug do Juke (§14.4). Já corrigido, não mexido nesta sessão.

### 24.3. Dois consertos no logging (`EnemyAI/game.gd`), a pedido do usuário

**1. Excluir partidas idênticas do log.** `_ai_on_game_won` agora guarda a
assinatura (`vencedor|hp_p1|hp_p2`) da última partida REPORTADA em
`Global.meta` (`_LAST_MATCH_SIG_KEY`, mesmo padrão do `_MATCH_COUNT_KEY`) e
retorna sem imprimir nada (nem "fim de partida", nem `[MATCH_STATS]`) se a
partida atual bater com essa assinatura. Ataca o sintoma do §24.1 na raiz do
log, não só na leitura — mas não é o mesmo guard do §23 (`_match_over_reported`
continua por instância; este é entre instâncias).

**2. `Continue` que tomou dano vira `DesvioPorDI`.** Em `_settle_pending`, se
a ação foi `Continue` E `dmg_taken > 0` na janela, o registro vai pra uma
categoria separada `DesvioPorDI` em vez de somar em `Continue` — reflete o
achado do §24.2 (a maior parte do `Continue` é `_best_escape_di` de verdade,
não ficar parado de graça). `_print_action_stats` ganhou um helper
`_print_stat_line` (reuso entre o loop de `_all_moves` e o print manual de
`DesvioPorDI`, que não é botão real do jogo e por isso não aparece sozinha).

Deploy `tools\deploy.ps1 EnemyAI`, `gdcheck.py` 0 problemas. **`_BUILD_TAG`
NÃO foi incrementado** (ainda `"34-log-score-config"`) — os dois consertos
acima já estão no zip implantado mas o marcador de build não reflete isso.
Cuidado ao ler o próximo log: o texto "34-log-score-config" não prova mais
que o `[MATCH_STATS]` ainda mistura `Continue` genérico com desvio por DI.

**Pendente:** nenhuma partida rodou ainda com esses 2 consertos ativos — os
números exatos de `DesvioPorDI` (quantos dos 104 `Continue` acima seriam
reclassificados) não foram medidos, só estimados pelas sequências de decisão.
Próximo passo natural: jogar uma partida e ler o `[MATCH_STATS]` novo, e/ou
investigar por que a v2 não bloqueia/anda-atrás de `SideKick` especificamente
(§24.2) via `_predicted_attack_threat` (§14.3).

---

## 25. Leitura das 4 partidas do build 34 + conserto dos 2 furos do REPEAT_FAIL_PENALTY — sessão de 2026-07-31

Build novo em campo: **`35-repeat-fail-real-cost`** (`EnemyAI/game.gd:8`).
Log lido: `godot.log` de 2026-07-28 15:00 (`%APPDATA%\YourOnlyMoveIsHUSTLE\logs\`),
4 partidas reais, P1 = `sim-crua` (v1) vs P2 = `sim-otimizada` (v2), sem crash.
Os 2 consertos de logging do §24.3 estavam ativos — `DesvioPorDI` finalmente medido.

### 25.1. Resultado e onde o dano da v2 vai parar

v2 ganhou só a #1 (hp 0 x 849), perdeu #2 (506 x 0), #3 (535 x 0), #4 (827 x 0),
piorando. Agregado das 4 (só P2, formato novo do `[MATCH_STATS]` só loga o P2):
337 ações, 63 hits (19%), 4132 dado x 5085 tomado.

- **`DesvioPorDI`: 2750 de 5085 = 54% de todo o dano tomado**, em 38 janelas.
  Escala por partida: 293 → 582 → 914 → 961. Combo máximo do P1 sobe 2→3→4→5.
  Responde a pendência do §24: a estimativa estava certa, o custo é esse.
- **`Swipe` é o pior botão**: 23 usos, +356 dado / **-919 tomado**, 10 hits,
  3 parried, 2 blocked. Concentrado nas derrotas #2 (-495) e #3 (-327).
- Seleção invertida vs payoff: `AirGrab` 11 usos saldo +684, `Grab`+`BiteGrab`+
  `AcidSlashJ` 7 usos +705 — juntos usados menos que o `Swipe` sozinho.
- `ParryHigh` 6 usos, 0 parry, 84 tomados.

> **Correção (mesma sessão, 2026-07-31):** a primeira leitura afirmou aqui que
> "nenhum `counters tomados` > 0 no log inteiro, o stat está zerado ou não é
> alimentado". **Errado.** O stat funciona — o `enemyai_stats.jsonl` da partida
> #2 registra `Swipe parried 3`, `AirSwipe parried 3`. O que falha é só o
> relatório de TEXTO, e por outro motivo — ver §26.2.

**Falso alarme, não perseguir:** `Options were: ` vazio em 122/340 decisões da v2
e **0/340** da v1. Não é bug — a v2 filtra `Continue` da lista de propósito
(`AIController.gd:1848`), a v1 não filtra. Menu vazio na v2 = hitstun, nada mais.
E o `menu: Swipe` sozinho em 21 dos 23 picks é o conjunto de EMPATE depois do
filtro de leeway, não o conjunto de candidatos — a concorrência já aconteceu.

### 25.2. Tempo de decisão, v1 x v2

Mediana 765 ms (v1) x 464 ms (v2); média 808 x 527; p90 1438 x 1079; max 4702 x
2245; sim calls/decisão 48 x 23; resync ~25% x ~21% do total; total pensando
274,6 s x 179,2 s.

**A mediana bruta engana**: decisão em hitstun custa ~66 ms nos dois, e a v2 teve
muito mais hitstun (124 x 73 decisões), o que puxa a mediana dela pra baixo de
graça. Só fora de hitstun: **871 ms (v1) x 614 ms (v2) = 1,42x**, não 1,65x.
`MAX_DECISION_MS = 1500` (`AIController.gd:55`) só existe no caminho otimizado;
a v2 estoura em 13/340 (4%) — busca truncada. A v1 não tem teto e passa de
1500 ms em 25/340 (7%), pico de 4,7 s.

### 25.3. Os 2 furos do `REPEAT_FAIL_PENALTY` — consertados

A penalidade existia (`REPEAT_FAIL_PENALTY = 50`) e **nunca disparou uma vez pro
Swipe nas 4 partidas**. Dois furos independentes:

1. **Exigia repetição adjacente.** Condição era `_repeat_fail_streak >= 2` **e**
   `action == _last_real_action` **e** `data == _last_real_data`. Os 23 picks de
   Swipe nunca foram em decisões vizinhas (linhas 7135, 8393, 16532, …), então o
   streak nunca chegava a 2. Variar a `data` também escapava sozinho.
2. **"Falhou" era só "não causou dano"** (`if last_info.damage > 0 and
   opponent.hp >= _last_real_opp_hp`). O Swipe **acertou 10 das 23 vezes**, e cada
   acerto ZERAVA o contador — enquanto tomava counter. Golpe que conecta e mesmo
   assim perde a troca contava como sucesso.

Consertos (`EnemyAI/AIController.gd`):

- `_repeat_fail_streak` (int único) virou `_action_fail_count` (dicionário por
  nome de ação). Não precisa mais ser consecutivo nem repetir a `data`.
- "Falha" agora é saldo da janela: `dealt <= taken`, com `dealt` medido contra
  `_last_real_opp_hp` e `taken` contra `_last_real_self_hp` (var nova). Whiff
  continua caindo aqui (0 <= 0). Acerto lucrativo zera o contador daquela ação,
  então a penalidade se desfaz sozinha quando o golpe volta a funcionar.
- Guard `last_info.damage > 0` mantido: só estado que ataca conta. Sem ele,
  `Continue`/movimento acumularia falha pra sempre.
- `_last_real_data` ficou morto (só escrito) e foi removido.
- Limiar de 2 e o valor 50 **não mudaram** — o conserto é de gatilho, não de peso.
- A v1 não é afetada: o bookkeeping segue dentro de `if optimized`, então
  `_action_fail_count` fica vazio pra ela e `.get(action, 0)` devolve 0.

Teste novo: `tools/tests/test_repeat_fail_penalty.py` (espelho em Python puro dos dois
lados da lógica, no mesmo estilo de `test_move_variety.py`), cobrindo os 2 furos
com os números medidos do Swipe. `gdcheck.py` 0 problemas, `deploy.ps1 EnemyAI` ok.

**Pendente:** nenhuma partida rodou ainda com o build 35. O efeito esperado é o
Swipe cair ~50 de eval depois de 2 trocas ruins (score dele no log fica entre 40
e 50, então vira negativo e outro golpe assume). **O que isso NÃO conserta:** o
erro #1 (`DesvioPorDI`, 54% do dano), e a causa de o eval não enxergar o punish —
o Swipe é escolhido com o P1 em `Getup`/`Landing`/`ParryHigh`/`Step` a gap 23-24,
estados que terminam com o P1 agindo. Consertar de verdade = avaliar contra a
melhor resposta do oponente, e isso custa tempo que a v2 já não tem (§25.2).

---

## 26. DI de fuga da v2 passa a escolher só por distância — 2026-07-31

Build: **`36-escape-di-max-distance`**. Decisão do usuário, explícita: a v2, ao
tomar combo, joga o mais longe possível do inimigo — e **mantendo as 3
simulações** (opção medida, não geométrica).

`_best_escape_di` (`EnemyAI/AIController.gd`) continua simulando os 3 candidatos
de DI (vetor away cheio, só horizontal, só vertical) via `eval_move_v2`, mas o
critério agora é um só:

```gdscript
if best == null or result.get("distance_closed", 0) < best.get("distance_closed", 0):
    best = result
```

`distance_closed = dist_inicial - dist_final` (`AIController.gd:1183/1352`), então
**mais negativo = terminou mais longe** — o vencedor é o MÍNIMO. O `eval` saiu
da escolha inteira (pesa dano tomado, frame advantage e mais uma dúzia de coisas
irrelevantes quando o objetivo declarado é só sair de perto).
`ESCAPE_DI_TIE_EPSILON` virou letra morta e foi removido (declaração + entrada em
`SCORE_CONFIG_VARS`, pra não poluir o `config` de `enemyai_stats.jsonl`).

**Por que medido e não geométrico:** "reto pra longe da posição atual" é só o
candidato 1. DI curva a trajetória do knockback, não anda — qual dos 3 realmente
afasta mais, só a simulação diz. **Custo aceito: ~50 ms por decisão de hitstun**
(3 `eval_move_v2`). Base: log de 2026-07-28, hitstun da v2 = 67 ms de mediana com
3 sim calls (~22 ms/simulação); v1, que não chama a função, 66 ms com 1-2 calls.
Registrado na memória `escape_di_distance_only_cost` — não "otimizar" removendo
as simulações sem perguntar.

Teste: `tools/tests/test_escape_di_distance.py` (fixa o SINAL, que é a armadilha —
inverter o `<` produz IA que DI de volta pra dentro do combo). `gdcheck.py` 0
problemas, `deploy.ps1 EnemyAI` ok.

### 26.1. Como a IA CRUA lida com DI — e o gate invertido que ficou aberto

Levantado nesta sessão, **não consertado por decisão do usuário** ("não vamos
melhorar a crua"):

- A crua usa um vetor único, `AIController.gd:984`, `normalize(minha_pos -
  pos_do_oponente)`, calculado uma vez por decisão e **nunca testado por
  simulação**. Vai pro `temp_extra` de todos os candidatos e pro `queued_extra`
  final (na crua o `choice` nunca traz chave `DI`, então cai sempre no default).
  Mesmo vetor duplicado na linha 559, no motor `frame`.
- O ramo `moves.empty()` da crua (`get_best_move`) só faz `append` de um
  `Continue` com `data: null` — sem DI, sem teste. Ela não tem o fallback que
  leva a v2 ao `_best_escape_di`.
- **O override em `make_move` está com o gate invertido** (`AIController.gd:1019`,
  código compartilhado pelos dois motores): `if target_player.combo_count > 0`.
  Mas `combo_count` é o combo que você **aplica**, não o que toma — semântica do
  próprio arquivo, linhas 1130-1131 (`evaluee_is_hit = opponent.combo_count > 0`).
  Então liga quando a IA está combando e desliga quando apanha, o oposto do que o
  comentário logo acima declara. Confirmado no log das 4 partidas: decisões em
  `Hurt*` com `combo_count > 0` = **0 de 124** (v2) e **1 de 73** (v1).
- Consequência: a v2 só chega no `_best_escape_di` pela porta do menu vazio
  (hitstun) dentro de `get_best_move_optimized` — que é justamente a que importa,
  então a mudança do §26 entrega o comportamento pedido. Mas o gate da 1019
  continua errado, e é o que impediria a crua de ver DI testado.

### 26.2. Bug de relatório achado em 2026-07-31: `_all_moves` lido tarde demais

Sintoma: no `godot.log` das 4 partidas, o bloco `=== P2 ===` da partida **#1**
tem ~35 linhas; o das partidas **#2, #3 e #4 tem 2 linhas** (`Continue` e
`DesvioPorDI`). Segundo sintoma, mesma causa: `p2_forgotten` no jsonl tem 16
entradas na #1 e **`[]`** nas outras três.

Causa (`EnemyAI/game.gd`): `_print_action_stats` monta a lista percorrendo
`_all_moves(2)` (linha 241), e `_all_moves` (linha 259) faz
`main.find_node("P2ActionButtons")` e filtra `button.is_visible()` **no momento
em que a partida acaba** — com alguém morto/tela de KO, quase todo botão já está
invisível, então a lista volta com ~1 item. `_forgotten_moves` usa o mesmo
lookup e adoece igual.

**O `enemyai_stats.jsonl` NÃO é afetado** — `_append_stats_file` despeja
`_action_stats` direto, por isso o jsonl das 4 partidas está completo e correto
enquanto o texto do log está vazio. Toda a análise do §25 saiu do jsonl, então
continua válida; o que caiu foi só a afirmação sobre `counters tomados` (ver
correção no §25.1).

Conserto natural (não feito): capturar a lista de skills do assento no INÍCIO da
partida, quando os botões ainda estão visíveis, e usar essa cópia nos dois
lugares — em vez de ler `is_visible()` no fim. Alternativa mais barata: iterar
as chaves de `_action_stats` e só usar `_all_moves` quando ela vier não-vazia
(mas aí "skill nunca usada" some do relatório, que era o ponto dela existir).

---

## 27. Erros abertos do `EnemyAI` — lista consolidada em 2026-07-31

Ordem por peso. Tudo abaixo é medido (jsonl das 4 partidas do build 34 + leitura
de código), nada é suspeita solta. O que já foi consertado nesta sessão está no
§25.3 (gatilho do `REPEAT_FAIL_PENALTY`) e no §26 (DI de fuga por distância).

| # | Erro | Evidência | Onde |
|---|---|---|---|
| 1 | Presa em combo, DI é a única saída | `DesvioPorDI` = 2750 de 5085 do dano tomado (54%), escalando 293→582→914→961 | conceitual, não é um ponto único do código |
| 2 | Gate invertido de `combo_count` | 0 de 124 decisões em `Hurt*` com `combo_count > 0`; 61 de 216 decisões neutras da v2 pagam 3 sims à toa | `AIController.gd:1019` |
| 3 | Eval cego pro punish | `Swipe` escolhido com P1 em `Getup`/`Landing`/`ParryHigh`/`Step` a gap 23-24; saldo +356/-919 | `eval_move_v2`, previsão de jogada do oponente |
| 4 | Buraco do `SideKick` | 3 ocorrências separadas, 7-9 decisões travadas, eval idêntico `-189.067` | `_predicted_attack_threat` (§14.3), nunca investigado |
| 5 | ~~Defesa não funciona~~ **RETIRADO — a medição estava errada** | ver §28 | `game.gd` (instrumentação nova no build 40) |
| 6 | Relatório de texto vazio da partida #2 em diante | bloco `=== P2 ===` com 35 linhas na #1 e 2 linhas nas #2-#4; `p2_forgotten: []` | `game.gd:241/259`, ver §26.2 |
| 7 | Teto de tempo assimétrico | v2 estoura `MAX_DECISION_MS` em 4% das decisões (busca truncada); v1 não tem teto, pico 4,7 s | `AIController.gd:55` |

**Decisões do usuário que restringem o que pode ser mexido:**

- **Não melhorar a IA crua (v1).** Ela é o baseline de comparação. É por isso que
  o #2 continua aberto: o gate está em código compartilhado por `make_move`.
- **`_best_escape_di` mantém as 3 simulações** (~50 ms por decisão de hitstun) —
  preço aceito de propósito, não descuido. Ver memória
  `escape_di_distance_only_cost`.
- **Loop-fantasma de partida repetida sempre fora da análise** — ver §24.1 e a
  memória `log_analysis_ignore_restart_loop`.

**Próximo passo pendente desde o §25.3:** nenhuma partida rodou ainda com o
build 35 nem com o 36. Os dois esperam medição — se o `Swipe` some depois de 2
trocas ruins (35) e se o `DesvioPorDI` cai com o DI escolhido por distância (36).

---

## 28. Sessão de 2026-07-31 (tarde) — builds 37→40, e uma medição que era falsa

Builds: `37-punish-risk-and-parry-confirm` → `38-confirmed-threat-beats-coinflip`
→ `39-v3-punish-risk-fixed` → `40-defense-stats-direction`.
**O motor otimizado agora se chama v3** (`eval_move_v3`, `get_best_move_v3`,
`FRAME_ADVANTAGE_MODIFIER_V3`, rótulo de log `sim-v3`). As chaves
`optimized_p1`/`optimized_p2` do `_EnemyAIOptions.json` **não** foram renomeadas
de propósito — renomear quebraria a config salva em silêncio.

### 28.1. O `parried`/`blocked` do jsonl NUNCA mediu defesa

Lido no vanilla decompilado, não deduzido: `BaseChar.block_hitbox()` roda no
**defensor** e chama `on_blocked_melee_attack()` em `self` (`BaseChar.gd:1884`
→ `:2992`); o sinal `parried` sai do **parrier** (`:2048`). O `game.gd` vanilla
liga os dois com bind do próprio lutador (`:399-404`).

Nosso handler gravava só em `<sinal>.opponent` — ou seja o campo significa
**"esta ação MINHA foi counterada"**, não "eu defendi". Numa ação defensiva ele
é 0 por construção: ninguém dá parry num parry.

**Consequência:** todo "ParryHigh N usos / 0 parry" já registrado aqui é leitura
do campo errado. Isso derrubou o antigo erro #5 do §27 e também uma conclusão
minha nesta sessão ("defesa não funciona", build 39, 16 usos/0 parry).
**Não havia evidência de que o parry falha.** O que os dados de fato mostram no
build 39: `ParryHigh` 16 usos, 117 de dano tomado no total (~7,3 por uso) —
compatível com chip de bloqueio bem-sucedido, não com tomar golpe limpo.

**Build 40** adiciona `parry_ok`/`block_ok` (o lado defensivo) ao lado dos
campos antigos. Teste: `tools\test_defense_stats_direction.py` fixa as duas
direções. **Aguarda partida para medir.**

### 28.2. Consertado e confirmado: `Swipe` (erro #3 do §27)

O termo de punish passou a escalar pelo dano do golpe que o oponente consegue
encaixar na janela de desvantagem, em vez de só pela contagem de frames.
Medido: `Swipe` saiu de **8 usos / 1 acerto / net -203** para **16 usos /
10 acertos / net +61**. Razão de dano da partida inteira voltou a 0.99
(b37 0.37, b38 0.75) — o conserto não custou o resto do jogo.

### 28.3. Erros meus desta sessão, para não repetir

1. **Rotular log por ordem de arquivo.** Associei `godot_*.log` a builds por
   posição na listagem e reportei uma regressão de performance (464→550ms) que
   **não existe**. Números corretos, mediana da v3: 535/495/550/513ms nas builds
   36→39, com a v1 crua (controle) em 717/1323/738/694 — razão estável ~0,74.
   **Sempre confirmar a build pelo marcador dentro do log**, ou pelo campo
   `build` do jsonl (o print do `game.gd` ficou desatualizado por 2 builds e
   mentiu "34-log-score-config" em sessões que eram 36).
2. **Gate no sinal que não existe na hora da decisão.** O filtro anti-coinflip
   do build 38 exige ameaça *confirmada* (golpe já comprometido), mas a IA
   decide no `player_actionable` — exatamente quando o oponente também está
   escolhendo e nada está comprometido. O filtro é **código morto**: no log do
   b39 `['ParryHigh','DoubleJump'] => DoubleJump` ainda aparece, o que prova
   `force_defense == false` (se fosse true o DoubleJump teria sido descartado
   pelo guard de `damage > 0`). Reviver isso exige usar
   `_predicted_attack_threat` (a previsão real do `make_move`), não `confirmed`.
3. **`_state_frame_data(...).startup` é 0, não 999, quando o estado não tem
   hitbox que machuca** (fallback da linha ~653). Todo caller que compara tempo
   precisa exigir `damage > 0` antes — sem isso movimento lê como "instantâneo,
   ganha qualquer corrida".

---

## 29. Leitura das 4 partidas do build 40 + build 41 — sessão de 2026-08-03

Log: `%APPDATA%\YourOnlyMoveIsHUSTLE\logs\godot.log` (03/08, 14:07). P1 = `sim-cru`
(v1, controle), P2 = `sim-v3`. 4 partidas válidas, nenhuma fantasma.

| # | Resultado | HP final | Ações v3 | Dado/Tomado | Razão |
|---|---|---|---|---|---|
| 1 | derrota | 494 x 0 | 89 | 1006 / 1467 | 0.69 |
| 2 | derrota | 208 x 0 | 125 | 1292 / 1387 | 0.93 |
| 3 | vitória | 0 x 549 | 83 | 1500 / 951 | 1.58 |
| 4 | vitória | 0 x 144 | 105 | 1500 / 1381 | 1.09 |

2-2, razão agregada **1.11** (b39 0.99, b38 0.75, b37 0.37).
Tempo de decisão: mediana v3 **484 ms** contra 712 ms da v1 crua (razão 0,68),
p90 v3 1417 ms, pico 3321 ms. Sem regressão de performance.

### 29.1. Defesa: medida certa pela primeira vez, e não está quebrada

`ParryHigh` 15 usos, `parry_ok` 5, **dano tomado durante ParryHigh = 0**. Fecha
o assunto aberto no §28.1: parry funciona. Os ~10 usos sem `parry_ok` são parry
contra nada — golpe nenhum chegou. É turno desperdiçado, não falha defensiva.

### 29.2. Consertado: o balde do `DesvioPorDI` estava contaminado (build 41)

Bloqueio bem-sucedido também é `Continue` com dano (chip) e caía no mesmo balde —
prova: 4 `block_ok` registrados **dentro** de `DesvioPorDI` no build 40. Ou seja
os 46-61% do dano tomado que o §27 usa como erro #1 vinham somados com defesa
que deu certo. `game.gd::_settle_pending` agora separa em `DefesaChip`.
**Consequência: o número do erro #1 tem que ser remedido no build 41 antes de
qualquer tuning de DI.** Mesma lição do `parried` no §28.1 — medir o campo certo
primeiro.

### 29.3. Consertado: aproximação estéril não custava nada (build 41)

`DashForward` + `AirDashForward`: **52 usos, 0 de dano dado, saldo -385**. O
`PUNISH_RISK_WEIGHT` (§28.2) só cobra com `frame_advantage < 0`, e dash termina
neutro — entrar no alcance do oponente sem ameaça saía de graça, e o
`APPROACH_NUDGE` ainda pagava por isso.

Novo termo em `eval_move_v3`, logo abaixo do nudge: reusa
`_best_available_punish_damage` com janela fixa `APPROACH_RISK_WINDOW = 8`
(= `FD_THREAT_FRAMES`), peso `APPROACH_RISK_WEIGHT = 1.0`, os dois já em
`SCORE_CONFIG_VARS` (vão pro jsonl). Dispara só na aproximação **estéril**:
`damage_dealt == 0 and damage_taken == 0 and frame_advantage >= 0`, nenhum dos
dois em combo, distância fechada. O `frame_advantage >= 0` é o que evita cobrar
duas vezes o risco que o termo antigo já cobra. Teste:
`tools\test_approach_risk.py`. **Aguarda partida para medir.**

### 29.4. Consertado: relatório de texto e marcador de build do deploy

- Erro #6 do §27 tinha **invertido de lado**: agora a partida **#1** saía com 2
  linhas e as #2-#4 completas (34/25/32). Causa: `_all_moves` lê os botões
  *visíveis* do painel, que ainda não está montado no fim da primeira partida da
  sessão. Fallback pro que foi de fato usado. O jsonl nunca foi afetado.
- `deploy.ps1` imprimia `build anterior` / `build 27` — o padrão `build [\w-]+`
  pegava o primeiro match em ordem alfabética de arquivo, que é texto de
  comentário do `AIController.gd`. Agora ancora no `print("<Mod>: build ...")`.
  É exatamente a armadilha do §28.3 item 1 (confundir build com build).

### 29.5. Deixado de propósito para o próximo build

- **`ParryHigh` só com ameaça prevista** (§29.1): usar `_predicted_attack_threat`,
  não `confirmed` — ressuscita o filtro morto do build 38 (§28.3 item 2).
- **`Swipe`**: +229 na partida #2 e -218 na #4, 20 usos. É variância, não
  regressão do fix do §28.2. Precisa de mais partidas, não de mais peso.
- Um item por build, com medição no meio.

---

## 30. Build 42 — gate do escape DI invertido e parry contra nada (2026-08-03)

Duas mudanças de comportamento no mesmo build, de propósito, porque medem
coisas diferentes e não se cruzam. Ao ler o log da próxima sessão: o gate
aparece em **dano tomado em hitstun + tempo de decisão**, o prune de parry
aparece em **usos de `ParryHigh` sem ameaça**.

### 30.1. Erro #2 do §27 fechado: a condição estava invertida

`combo_count` conta o combo que o lutador **aplica** — é assim que
`eval_move_v3` lê (`evaluee_is_hit = opponent.combo_count > 0`). O gate do
escape DI em `make_move` usava `target_player.combo_count > 0`, ou seja
"eu estou combando": o oposto exato de "estou apanhando". Por isso 0 de 124
decisões em `Hurt*` passaram por ele no build 34, e 61 de 216 decisões neutras
pagaram 3 simulações à toa.

```gdscript
var being_comboed = (target_player.opponent.combo_count > 0) if optimized else (target_player.combo_count > 0)
```

A v1 crua fica com a condição antiga **de propósito** — é o controle de
comparação (decisão do usuário, §27). Consequência esperada: as 3 simulações
saem das decisões neutras (mediana de decisão da v3 deve cair) e passam a rodar
onde interessa, dentro do combo — o que ataca o erro #1 pela primeira vez de
verdade, já que até agora o DI de fuga nunca rodava em hitstun.

### 30.2. `ParryHigh` sai do sorteio quando não há ameaça

Build 40: 15 usos, 10 com zero dano tomado na janela. Espelho do filtro
`force_defense`: sem ameaça nenhuma (`threatened` = reativa OU jogada prevista
do oponente), candidato puramente defensivo sai do **sorteio de leeway**.
Três limites: só com `moves.size() > 1` (se defender for o melhor por nota,
continua ganhando sozinho), nunca esvazia a lista, e não roda com
`opponent.combo_count > 0` (aí defender é escapar — é o que o `ESCAPE_WEIGHT`
paga). `Burst` não casa com `_is_defensive`, então segue no sorteio.

Mesmo mecanismo já usado pro Burst e pro Continue: o desperdício vinha de
**sorteio**, não de nota — ver a memória `continue_overuse_root_cause`.

Teste: `tools\test_escape_di_gate_and_idle_parry.py`. **Aguarda partida.**

### 30.3. Fila do próximo build

- Medir 41 + 42 juntos numa sessão de 4 partidas antes de mexer em mais nada.
- Erro #4 (buraco do `SideKick`) e erro #7 (teto de tempo assimétrico) seguem
  abertos e nunca investigados.

---

## 31. Leitura das 4 partidas do build 42 — as duas mudanças deram em nada (2026-08-06)

Log: `%APPDATA%\YourOnlyMoveIsHUSTLE\logs\godot.log` (03/08, 16:18–17:19).
As partidas rodaram no mesmo dia em que o §30 foi escrito, **mas nunca foram
lidas** — o §30.2 ainda dizia "aguarda partida" com o dado já no disco.

| # | Resultado | HP final | Ações v3 | Dado/Tomado | Razão |
|---|---|---|---|---|---|
| 1 | vitória | 0 x 82 | 140 | 1500 / 1418 | 1.06 |
| 2 | derrota | 701 x 0 | 82 | 799 / 1503 | 0.53 |
| 3 | derrota | 451 x 0 | 99 | 1049 / 1450 | 0.72 |
| 4 | derrota | 559 x 0 | 85 | 941 / 1497 | 0.63 |

**1-3, razão agregada 0.73** (b40 1.11, b39 0.99, b38 0.75, b37 0.37). Dano dado
caiu 37% (6798 → 4289) com dano tomado quase igual (6144 → 5868): a queda é de
ofensiva, não de defesa.

### 31.1. O gate do escape DI dispara — e não muda o dano

Mesma medição nos dois logs (parser de `decisao levou Xms` + `AI N state:`,
classificando por `Hurt*` / `combo do oponente > 0` / neutro):

| bucket da v3 | build 40 | build 42 |
|---|---|---|
| hitstun (`Hurt*`) | 142 decisões, mediana **90 ms** | 148 decisões, mediana **144 ms** |
| neutro | 247, 693 ms | 242, 696 ms |
| geral | 484 ms | 450 ms |

O +54 ms na mediana de hitstun é o custo das 3 simulações, exatamente onde o
§30.1 previu. O gate corrigido está vivo.

E não serviu: `DesvioPorDI` foi de 40 usos / 2667 de dano tomado para 52 usos /
3265 — **66.7 por uso antes, 62.8 depois**. O erro #1 do §27 foi medido direito
pela primeira vez (as 3 simulações rodando de fato em hitstun) e o DI de fuga
não move o número. Escolher DI por distância final não é o que separa tomar 60
de tomar 30 num combo.

O neutro não caiu como o §30.1 previa (693 → 696): as simulações saíram de lá,
mas 50 ms somem no ruído de 700 ms.

### 31.2. O prune de parry ocioso não pegou

`ParryHigh` da v3: **9 → 11 usos** (controle v1: 24 → 23), `parry_ok` 2, dano
tomado durante 22. Ou seja ~8 dos 11 continuam sendo parry contra nada. O filtro
do §30.2 não está removendo o candidato — mesmo desfecho do filtro morto do
build 38 (§28.3), e a terceira vez que um filtro "sai do sorteio" é escrito e
não aparece na medição.

### 31.3. O que o build 41 fez (nunca medido sozinho)

`DashForward` + `AirDashForward`: 40 usos / saldo **-385** (b40) → 36 usos /
**-44** (b42). O `APPROACH_RISK_WEIGHT` do §29.3 funcionou — aproximação estéril
parou de sangrar. Mas o build 42 embute o 41 inteiro, então a queda de 37% no
dano dado tem dois suspeitos (o mesmo termo desencorajando entrada que valia a
pena, ou variância de 4 partidas) e nenhum jeito de separar com esses dados.
Violação da regra "um item por build, com medição no meio" (§29.5), e o preço
apareceu na hora.

`DefesaChip` não aparece em nenhuma das 4 partidas e `block_ok` dentro de
`DesvioPorDI` foi 4 → 0: a v3 não bloqueou nada com sucesso na sessão.

### 31.4. Ressalva de tamanho de amostra

n=4 por build, razão por partida de 0.53 a 1.06 (b40: 0.69 a 1.58), e a razão é
enviesada pelo vencedor bater no teto de 1500. 1-3 sozinho não prova regressão.
O que é sólido são os números por uso (`DesvioPorDI` 66.7 → 62.8, `ParryHigh`
9 → 11), que independem de quem ganhou.

---

## 32. Build 43 — v4: o turno resolvido como jogo simultâneo (2026-08-06)

### 32.1. Por que trocar a regra de decisão

Paradigma da v1 e da v3: **busca gulosa de 1 ply sobre modelo determinístico
exato**. Prevê a melhor jogada do oponente (uma busca completa no assento dele),
congela essa previsão, e responde ela por argmax. Não é Monte Carlo em nenhum
ponto — não há rollout aleatório, estatística de visitas nem backup; o único
sorteio é o desempate de leeway.

O problema não é profundidade. YOMI Hustle é **simultâneo**: best-response a uma
previsão pontual é exploitável por construção, e cicla (pedra-papel-tesoura
nunca estabiliza no argmax). Bate com o que os logs mostram desde o §28: a v3
não perde por enxergar pouco, perde escolhendo entre candidatos que já simulou —
e §29.1, §30.2, §31.2 são três tentativas seguidas de consertar isso por filtro
no **sorteio de leeway**, que é um empate arbitrário.

MCTS não é a saída: um rollout nosso é o motor do jogo por 21 frames, o orçamento
é `MAX_DECISION_MS = 1500` e a mediana real é 450 ms para ~20 candidatos. Isso dá
dezenas de simulações por decisão; MCTS quer milhares.

### 32.2. O que a v4 é

Mesma avaliação (`eval_move_v3`), mesma fase 1, mesmo motor. Muda só a escolha:

1. cardápio dele — fase 1 no assento do oponente (a v3 já pagava isso pra prever)
2. DI de fuga — igual ao build 42, contra o topo do cardápio dele
3. cardápio nosso — fase 1 contra esse mesmo topo, **que por isso vira a coluna 0
   da matriz de graça** (simulação determinística, mesma chamada)
4. matriz `V4_MATRIX_K` × `V4_MATRIX_K` — só K·(K−1) = 12 células novas com K=4
5. equilíbrio por regret matching (`V4_REGRET_ITERS = 200`, aritmética pura sobre
   a matriz pronta, zero simulação) e **sorteio pela estratégia mista**
6. fase 2 só para a ação sorteada

Custo estimado por decisão: ~57 simulações contra ~50 da v3 — a fase 1 dos dois
assentos já era paga.

Se um candidato domina, a mista sai pura e a v4 vira a v3. Mistura só onde o
jogo de fato pede mistura.

### 32.3. O que a v4 não herda, de propósito

`force_defense`, prune de parry ocioso e coinflip do Burst ficaram fora. Os três
consertam o **sorteio por leeway**; na v4 o sorteio é a própria estratégia de
equilíbrio. Se a v4 começar a defender de graça, o lugar de olhar é a matriz, não
um filtro novo.

### 32.4. Refatoração que veio junto (v3 não muda de comportamento)

- `_decision_ctx` e `_phase1_sweep` saíram de dentro de `get_best_move_v3`, linha
  por linha, porque a v4 roda a mesma fase 1 nos dois assentos. Nenhuma condição
  mudou — se mudar, v3 e v4 param de ser comparáveis.
- `_approx_eval_button` passou a devolver também **qual `data` simulou** (a v3
  ignora a chave); sem isso a coluna 0 não podia ser reaproveitada.
- `_finish_move` recebeu o rabo do `make_move` (fila real, bookkeeping da
  penalidade de repetição, ghost, log de tempo), compartilhado pelos três motores.
- `get_score_config()` agora carimba `engine` (`v1`/`v3`/`v4`) no jsonl — sem
  isso, build com v3 e build com v4 saem com o mesmo `_BUILD_TAG` e a leitura
  depois não separa (armadilha do §28.3).

### 32.5. Um erro achado pelo teste, que teria passado despercebido em partida

O corte de arrependimento positivo precisa ser um **epsilon**, não `> 0`. Com
candidatos empatados o arrependimento verdadeiro é zero, mas a soma em ponto
flutuante deixa resíduo de ~1e-14 — e `> 0` normalizava esse resíduo numa mistura
torta cheia de convicção, ou seja a escolha passava a ser decidida por ruído de
arredondamento. Consertado com `V4_REGRET_EPS` mais a matriz centrada na própria
média antes de resolver (a escala do `eval_move_v3` não tem significado próprio).

Teste: `tools\test_v4_mixed_equilibrium.py` — metade numérica (RPS → uniforme,
dominância → pura, invariância de escala) e metade estrutural. **Aguarda
partida.**

### 32.6. Como medir

Ligar `v4_p2` nas opções (liga a sim otimizada junto), deixar P1 na v1 crua como
controle de sempre, 4 partidas. O que olhar no log:

- `AI 2 [v4] mista: [...] contra [...]` — se a mista sai sempre pura, a matriz
  não está achando conflito e o paradigma não está fazendo diferença nenhuma.
- Tempo de decisão da v4 contra os 450 ms da v3 no build 42.
- `ParryHigh` sem `parry_ok` e `DesvioPorDI` por uso: os dois números que a v3
  não conseguiu mover.

---

## 33. Build 43 — primeira leitura de log: matriz nunca rodou (2026-08-06)

### 33.1. Resultado bruto

Sessão única em `godot.log` (89666 linhas), 3 partidas (não as 4 do plano de
§32.6), todas `EnemyAI: fim de partida, venceu P1 | P1=1/sim P2=1/sim`:

| partida | hp final (P1 x P2) |
|---|---|
| #1 | 109 x 0 |
| #2 | 366 x 0 |
| #3 | 320 x 0 |

P2 (v4) fechou com **0 HP nas três**, contra P1 na v1 crua de controle.

### 33.2. Achado principal — grep zero em `[v4] mista`

`grep -c "\[v4\] mista"` no log inteiro: **0**. A matriz nunca imprimiu uma
decisão sequer, apesar de 654 chamadas de decisão da v4 na sessão
(`grep -c "\[sim-v4\] decisao levou"`).

Causa já identificada e corrigida no código, achada por essa mesma ausência
(comentário `ponytail` datado 2026-08-06 em `AIController.gd:2535`,
`_v4_decide`): o passo 1 (cardápio do oponente) copiou da v3 o `allow_leeway`
condicionado a `difficulty>=2`. Faz sentido na v3, onde `allow_leeway` só
decide a variedade de um palpite que vira sorteio de UM jeito ou de outro. Na
v4 é fatal: com `difficulty<2` (o Medium usado no teste) `_v3_candidate_moves`
nunca deixa empate sobreviver, `opp_moves.size()` fica sempre 1, e o atalho
"nada pra misturar" (`AIController.gd:2580`) dispara em 100% das chamadas —
327 de 327, segundo o comentário. **Essas 3 partidas testaram a v3 disfarçada
de v4**, não o equilíbrio misto. Fix já está no código; o log ainda é de
antes dele. Falta rodar sessão nova pra medir a v4 de fato.

### 33.3. Mesmo sem misturar, ficou mais caro que a v3

Tempo de decisão (`decisao levou`, n=654): mediana 645 ms, média 821 ms, p90
1988 ms, **máximo 5337 ms** — contra os ~450 ms de baseline da v3 no build 42
(§32.1). 96 de 654 decisões (15%) estouraram `MAX_DECISION_MS=1500`. Como a
matriz nunca rodou (§33.2), o custo extra vem só dos passos 1 e 2 de
`_v4_decide` (varredura no assento do oponente + DI de fuga), que agora são
pagos em toda decisão em vez de só quando há conflito real pra resolver.

### 33.4. Sintomas antigos, sem mudança

- `DesvioPorDI`: dano tomado durante a fuga de 1228 / 724 / 664 nas 3
  partidas, frame adv médio sempre negativo (-2.5 a -3.9). Mesmo padrão de
  fuga-que-não-foge do §26/§31.
- `Continue`: 44x / 29x / 22x por partida. [[continue_overuse_root_cause]]
  ainda não resolvido, reaparece igual na v4.

### 33.5. Próximo passo

Rodar sessão nova com o fix de `allow_leeway` já aplicado, checar se
`[v4] mista` finalmente aparece e sai não-pura em algum ponto. Só aí os
números de §33.3 (tempo de decisão) e o resultado 0-3 viram leitura válida da
v4 — por enquanto medem a v3 com sobrecusto sem benefício.

---

## 34. Build 44 — observador de partida (2026-10-30)

Plano + validação: `docs/OBSERVADOR_PLANO.md`. F0 feita: `mods/EnemyAI/Observer.gd`
(só leitura) grava `D:\dev\yomi hustle\observer\<data>.jsonl` por partida
(turn/act/tl/ready/parry/block/clash/undo/match_end) + `.replay` em
`%APPDATA%\YourOnlyMoveIsHUSTLE\replay\enemyai_<data>.replay`. `AIController`
expõe `last_decision` (motor, palpite, caminho v4, mix, ms, estouro, desfecho
simulado — só v3/v4). Leitor: `python tools\analysis\observe.py [arquivo] [--resumo|--turno N]`.
Teste: `tools\tests\test_observer.py`. Deploy ok, **não rodou em partida ainda (F1 pendente)**.

Achado colateral (não consertado): o `frame_adv` do `enemyai_stats.jsonl` é
medido em `_process` sem checar `busy_interrupt` — o lado ocupado parece pronto
na abertura do turno e a média puxa pra 0. Usar a vantagem do observador.

**Mods do workshop desligados (2026-10-30)**, pedido do usuário pra medir limpo:
só `EnemyAI` + `SoupModOptions` (dependência do menu de opções) ligados. Os
outros 13, inclusive **MultiHustle** e o `AIController.zip` ("General AI",
`_AIOpponents`), viraram `.zip.off` — lista em `tools\build\mods_desligados.txt`.
Pra voltar: `tools\build\mods_religar.ps1` (jogo fechado). EnemyLocalCoop
não roda assim (precisa do MultiHustle).

**F1 (2026-10-30, build 44, Ninja x Cowboy, v4 x v4 Medium):** 1 arquivo, acts == frames
(104/104 os dois lados), 208 decisões == 208 `decisao levou`, custo 0,98 ms/turno, sem erro
novo no log. Achados da própria partida: v4 caiu em `pure` 206/208 (matriz mista rodou 2x),
palpite do oponente acertou 72/208 (35%), 11 decisões estouraram `MAX_DECISION_MS`.
Dois bugs do observador achados e corrigidos no **build 45** (`45-observer-ready-fix`):
`ready` não via o lado que age no turno do oponente (vantagem batia 19/199 com a sim), e
o hp final faltava na linha do tempo (partida acaba dentro do tick). Falta repetir F1/F2.

**F1/F2 repetidas (build 45, Ninja x Cowboy, v4 x v4 Medium, P2 venceu 1291 x 0):** acts ==
frames 55/55, 110 decisões == 110 no log, hp final da linha do tempo = 0 (bug 2 ok), custo
0,91 ms/turno, 0 estouros. **Observador validado.** Leitura de vantagem: a sim da IA é
truncada na janela (21 frames em Medium, 35 em Hard) — combo longo vira ~+12, não +72.
`observe.py` agora compara "vantagem*" com o mesmo corte (46/104 exatas, erro 11,4 vs 23,6 cru).

Achados pra investigar (não são do observador):
- Com palpite certo, a vantagem prevista fica **~4 frames abaixo** da real em quase todo
  turno de combo (11→15, 12→16, 5→9, ImpaleTeleport -4→0). Suspeita: `eval_move_v3` soma
  `hitlag_ticks` do avaliado no tick em que ele fica pronto (`evaluee_tick`), o jogo real não
  atrasa assim. Não verificado.
- T8: `HSlash2` contra `NunChukLight` com palpite certo — sim +110/-0, real +0/-77. Palpite
  acertou a ação, provavelmente não o data/timing.
- v4: 110/110 `pure` — matriz mista não rodou nenhuma vez nesta partida.

## 35. Build 46 — cardápio da v4 vira top-K (2026-10-30)

Causa do "v4 = v3" (§33, F1/F2 do §34): o cardápio de cada lado vinha do leeway
**relativo** da v3, `abs(best - eval) <= best * leeway`. Medido nas 318 decisões das 2
partidas do observador: 28% com nota negativa (janela negativa, só o melhor passa), 14% com
nota 0 (só empate exato), mediana positiva ~45 (janela de 20% ≈ 9 pontos). Cardápio do
oponente com 1 jogada em 295/318; matriz mista rodou 2x.

Mudança: `_v3_candidate_moves(..., menu_k)` — com `menu_k > 0` leva os K melhores da fase 1
pra fase 2 sem janela e devolve os K melhores ordenados. `_v4_menu` passa `V4_MENU_K = 3`
(export). v3 chama sem `menu_k` → intocada. Patches pós-fase-2 (force_defense, prune de
parry ocioso, coinflip do Burst) continuam valendo pros dois. Teste:
`tools\tests\test_v4_menu_topk.py`.

Esperado no observador: `v4_path` majoritariamente `mixed`, `opp_moves` com 2-3 itens.
Risco: custo — fase 2 com até 3 candidatos por lado + até 6 sims na matriz. Medir `ms`
e `over_budget`. **Aguarda partida.**

**Build 46 medido** (Ninja x Cowboy, v4 x v4 Medium, partida fechada antes do fim no tick
1927 — sem crash): matriz mista em 67/348 (era 2/318), cardápio do oponente com 3 em 177.
Mas mediana 833 ms (era 428), p90 2295, **111/348 acima de 1500 ms**. Causa: cardápio dele,
o nosso e a matriz tinham cada um o próprio teto de `MAX_DECISION_MS`; e o corte por prazo
no meio da fase 2 deixava o nosso cardápio com 1 jogada (v4 pura sem querer).

## 36. Build 47 — prazo único na decisão da v4 (2026-10-30)

`_v3_candidate_moves(..., deadline_ms)` aceita prazo externo. `_v4_decide` reparte
`MAX_DECISION_MS`: cardápio dele até 40% (`V4_OPP_MENU_SHARE`), o nosso até 80%
(`V4_MY_MENU_SHARE`), matriz até 100%. Com `menu_k > 0`, candidato que fica sem tempo de
fase 2 entra com a nota da fase 1 em vez de sumir. v3 intocada (sem prazo externo). Teste:
`test_v4_menu_topk.py`. Teto conhecido: fallbacks `reach_filtered`/`_best_escape_di` não
olham prazo. **Aguarda partida.**

**Build 47 medido** (Ninja x Cowboy, v4 x v4 Medium, partida completa, P2 venceu 789 x 0):
mediana 550 ms (era 833), p90 1478, máx 1556, 18/196 acima de 1500 (todas ≤ +56 ms —
fallbacks sem prazo). acts == frames 98/98. Mista em 47/196. **Mas** cardápio do oponente
`[Continue]` em 140/196 e ele fez outra coisa em 91 delas; no log, 156/360 cardápios
vazios sem nenhum "checking" (nenhum botão visível).

## 37. Build 48 — IA decidia com os botões do turno anterior (2026-10-30)

Lido no decompilado: candidatos vêm de `button.is_visible()` do `P{n}ActionButtons`; quem
recalcula visibilidade é `ActionButtons.update_buttons` via `UILayer.on_player_actionable`,
que o `main.setup_game_deferred` conecta **depois** do `add_child` do Game (a IA conecta no
`_ready`, antes) e que ainda faz `yield` até `game_paused`. Logo, na decisão, os painéis dos
**dois lados** mostram o turno anterior — painel de lutador ocupado no turno anterior = vazio
= cardápio `Continue`. Afeta todos os motores desde o mod original; provável peso grande no
palpite de 35% e no erro #3 do §27.

Fix (decisão do usuário: só v3/v4): `make_move` chama `_refresh_buttons` (=
`update_buttons(false)` do próprio jogo) nos dois painéis antes de decidir, se `optimized`.
v1 crua continua com o painel velho. Teste: `tools\tests\test_refresh_buttons.py`.
**Aguarda partida.** Esperado: cardápio do oponente `[Continue]` só quando ele está preso
de verdade; palpite sobe; mista sobe. Comparações v1 x v3/v4 antigas eram v3/v4 também com
painel velho — não comparar números de antes e depois do build 48 como se fossem a mesma IA.

**Build 48 medido** (Ninja x Cowboy, v4 x v4 Medium, completa, P1 venceu 84 x 0): refresh dos
painéis **não** resolveu — 203/494 cardápios vazios, `[Continue]` errado 109x. Mediana 436 ms,
7 estouros, mista 58/266, palpite 30%. O refresh fica (barato, e a hipótese do painel velho
continua correta no código), mas não era a causa principal.

## 38. Build 49 — cardápio do oponente na v4: gate e limite de dificuldade (2026-10-30)

Medido no build 48: em toda decisão o PRIMEIRO cardápio (o dele) saía vazio sem nenhum
"checking" no log. Longe (dist > 200): `[Continue]` em **52/52**; com 3 jogadas, 0. Perto: os
57 erros eram Dash/Fall/Burst/TechRoll/Getup (não-ataque) ou follow-up de combo dele.

Duas causas, ambas copiadas do `make_move` pra v4:
1. `limit_by_difficulty=true` — em Medium só passa `state.type` 1 (ataque), e o tipo 1 é
   cortado em `dist > 200` (`_phase1_sweep`). Longe nada sobra.
2. Gate `opponent.bursts_available > 0 or opponent.combo_count <= 0` — `combo_count` é o combo
   que o lutador APLICA (§27 #2), então pulava o cardápio dele justo quando ele combava a gente.

Fix (só `_v4_decide`): `opp_stuck = target_player.combo_count > 0 and opponent sem burst`
(ele dentro do NOSSO combo); fora disso, cardápio com `limit_by_difficulty=false`.
`_decision_info.opp_stuck` vai pro observador. `make_move` (v1/v3) continua com os dois furos.
`test_v4_mixed_equilibrium.py` atualizado (travava o gate antigo de propósito);
`test_v4_menu_topk.py` cobre o novo. **Aguarda partida.**

**Build 49 medido** (Ninja x Cowboy, v4 x v4 Medium, completa, P2 venceu 1200 x 0): **palpite
56%** (era 30%), `[Continue]` errado 2 (era 109 — os 2 são Getup/TechRoll saindo do nosso
combo), cardápios vazios no log 61/319 (era 203/494). Mista 60/178, mas 46/60 com prob máx
≥ 0,99 (quase pura) — não dá pra saber se é dominância real ou matriz com colunas quase
iguais: o observador não grava a matriz. Mediana 792 ms, p90 1260, 4 estouros (≤ +50 ms).
Sim com palpite certo: dano dado exato 77/95.

Pendências desta linha: (a) gravar a matriz da v4 no `last_decision` pra entender a mista
quase pura; (b) `make_move` (v1/v3) segue com gate invertido + `limit_by_difficulty` no
palpite; (c) nenhuma medição de força ainda (v4 x v3 / v4 x v1); (d) hitlag ~4 frames (§34).

## 39. Build 50 — matriz da v4 no observador (2026-10-30)

Só log: no caminho `mixed`, `last_decision` ganha `my_moves` e `matrix` (notas arredondadas a
0,1). `observe.py` classifica cada matriz: **dominante** (uma linha nossa ≥ todas em toda
coluna — pura legítima), **colunas iguais** (toda linha quase constante — sim não distingue as
jogadas dele, ou prazo estourou e repetiu a coluna 0) ou **conflito**. Resumo mostra
tipo × (pura/mista). Pergunta: os 46/60 "mistos quase puros" do build 49 são dominância
real ou colunas iguais? **Aguarda partida.**

**Build 50 medido** (Ninja x Cowboy, v4 x v4 Medium, completa, P2 venceu 764 x 0): palpite
**66%**, 0 estouros, mediana 620 ms. Matrizes (71): dominante 33 (31 puras), conflito 36 (19
puras, 17 mistas), colunas iguais 2. **Matriz saudável.** "Conflito/pura" = ponto de sela
(ex.: `GunReel [126,-13]` x `Dash [119.4,3]` → Dash puro, 3 garantido) — equilíbrio puro
legítimo, não bug. Coluna 0 sistematicamente alta = viés de SELEÇÃO: nosso cardápio é top-K
de respostas à jogada favorita dele (col 0), não às outras. Bônus de cardápio (≤15) não
explicam (diferenças ~90). O `3` repetido é `APPROACH_NUDGE` ("nada acontece, aproximou").

Ideia (não feita): nosso cardápio = união das melhores respostas a cada jogada do cardápio
dele, não só à col 0. Mais sims; só vale se a v4 já ganhar da v3.

**Próximo: força.** Série v4 x v3 (Medium), trocando de assento na metade.

## 40. Série de força v4 x v3 — build 50, Medium (2026-10-30)

6 partidas, motores trocados de assento na metade, Ninja/Cowboy alternados. Todas completas,
acts == frames em todas.

| # | P1 | P2 | venceu | hp P1/P2 |
|---|---|---|---|---|
| 1 | Ninja v4 | Cowboy v3 | v3 | 0/436 |
| 2 | Cowboy v4 | Ninja v3 | v4 | 550/0 |
| 3 | Ninja v4 | Cowboy v3 | v4 | 10/0 |
| 4 | Ninja v3 | Cowboy v4 | v4 | 0/64 |
| 5 | Ninja v3 | Cowboy v4 | v4 | 0/558 |
| 6 | Cowboy v3 | Ninja v4 | v4 | 0/410 |

**v4 5 x 1.** hp final médio v4 265 x v3 73. Palpite v4 47% x v3 28%. Mediana 631 x 393 ms,
>1500 ms: v4 14, v3 23. Amostra pequena (5x1 por sorte ≈ 22% bicaudal).

**Confundido:** a v4 leva também o palpite corrigido do §38 (sem `limit_by_difficulty`, gate de
combo certo) que o `make_move` da v3 não tem. A série NÃO separa matriz de palpite.
Config atual: P1 v3, P2 v4 (backup da original em `_EnemyAIOptions.json.bak-2026-10-30`).

## 41. Build 51 — palpite da v3 com as correções do §38 (2026-10-30)

Pra separar matriz de palpite na série do §40: `make_move` ganha `predict_opp` — v1 mantém o
gate antigo; v3 (`optimized`) usa `not (target_player.combo_count > 0 and opp sem burst)`. As
duas chamadas de palpite do oponente passam `limit_by_difficulty = not optimized` (v1 true,
v3 false). Não mexido: o gate do passo extra do Hard (`difficulty == 3 and
opponent.combo_count <= 0`) — mesmo erro de leitura, só roda em Hard. Teste:
`tools\tests\test_v3_prediction_fix.py`.

Plano: repetir a série v4 x v3 (6 partidas, trocando assento). Se a v4 continuar ganhando
com folga → a matriz ajuda. Se empatar → o ganho do §40 era do palpite, e a matriz só custa
~60% de tempo. Esperado também: palpite da v3 sobe de ~28% pra perto do da v4.

## 42. Serie v4 x v3 com build 51 -- metade 1 (2026-10-30)

3 partidas, P1 = v3, P2 = v4 (dificuldade 1, ambos optimized):

| arquivo | chars (P1 x P2) | vencedor | hp final P2 | turnos |
|---|---|---|---|---|
| 17-59-44 | Ninja x Cowboy | v4 | 304 | 136 |
| 18-07-38 | Ninja x Cowboy | v4 | 1021 | 58 |
| 18-44-04 | Cowboy x Ninja | v4 | 546 | 144 |

- v4 3x0. Palpite agora empatado: v3 153/338 (45%), v4 141/338 (42%) -- no §40 era 28% x 47%.
  Logo o ganho da v4 nao vem so do palpite.
- Custo: v3 ficou mais cara que a v4 (mediana ~1.4 s, 144/338 estouros, max 4.1 s) -- palpite sem
  limit_by_difficulty + busca propria, cada uma com prazo proprio. v4 mediana ~1.1 s, 54/338 estouros
  (prazo unico). Nao favorece a v4: a v3 tem MAIS tempo de busca.
- Proximo: assentos trocados (P1 = v4, P2 = v3) pra mais 3 partidas.

## 43. Serie v4 x v3 com build 51 -- metade 2 e conclusao (2026-10-30)

Assentos trocados (P1 = v4, P2 = v3), 4 partidas:

| arquivo | chars (P1 x P2) | vencedor | hp final do vencedor | turnos |
|---|---|---|---|---|
| 19-14-56 | Ninja x Cowboy | v3 | 60 | 189 |
| 19-57-34 | Ninja x Cowboy | v3 | 68 | 134 |
| 20-10-34 | Cowboy x Ninja | v4 | 1124 | 55 |
| 20-39-55 | Ninja x Cowboy | v4 | 344 | 134 |

Build 51 total: v4 5x2. Vitorias da v4 com folga (hp medio 668); derrotas apertadas (60, 68).
Palpite empatado nas 7 (v3 ~43%, v4 ~40%). Somado ao §40 (palpite confundido): v4 10x3.
- Confusao restante: personagem. Cowboy venceu 5/7; v4 de Cowboy 3x0, v4 de Ninja 2x2.
- Leitura: a matriz ajuda, efeito moderado; 7 partidas nao fecham estatisticamente (5/7, p~0.23).
- Opcoes trocadas de volta? NAO -- _EnemyAIOptions.json segue P1 = v4, P2 = v3.

## 44. Build 52 -- o "-4 frames" era do observador, nao da sim (2026-10-30)

Erro sim - real da vantagem* (7 partidas build 51, so palpite certo):
- sem dano: 421/483 exatos, media +0.9
- dei dano: 37/114 exatos, **-4 em 46/114**
- tomei dano: 18/64 exatos, media +7.4 (espalhado)

Causa: `state_hit_cancellable` liga no impacto, mas o jogo so poe `state_interruptable` (abre o turno)
quando o hitlag zera (BaseChar.tick, hitlag_ticks -= 1 ... if == 0 and state_hit_cancellable). A sim
ja faz isso certo (copia o ghost do jogo: ready = tick + hitlag_ticks, game.gd:1672). O Observer
marcava `ready` no impacto: turno real abriu 4 ticks depois do "ready" do atacante em 69/193 golpes.

Fix (build 52-observer-hitlag): Observer._scan exige `hitlag_ticks <= 0` pro hit_cancellable.
test_observer trava. Sim intocada.

Erro operacional: rodei deploy.ps1 sem argumento (default EnemyLocalCoop) -> criou
mods\EnemyLocalCoop.zip; removido na hora (copia original segue em mods\disabled\).
Proximo: 1-2 partidas pra confirmar "dei dano" ~exato; "tomei" (+7.4) fica pra olhar depois.

## 45. Build 52 confirmado + build 53 (copia do ghost) (2026-10-30)

Build 52 (3 partidas, P1 = v4): erro "dei dano" foi de 37/114 exatos (-4 em 46) pra 39/51 exatos;
turno abre no "ready" do atacante em 77/79 golpes. Sim estava certa; era o observador.
Placar 52: v3 (Cowboy) venceu 1, v4 venceu 2. Total com palpite corrigido (builds 51+52): v4 7x3.

Sobra real: oponente OCUPADO no meio de golpe (Continue forcado) e a gente ataca -- sim diz 0 de dano
tomado, real 33-203 (`tools/analysis/busy_miss.py -10`: 6/156 turnos, 586 hp; ex. v4 Uppercut x
ImpaleTeleport f11 custou 203 numa derrota por 36 de hp).

Suspeito: `fast_copy_to`/`fighter_fast_copy` (game.gd, experimental_speedup) pula 2 coisas que o vanilla
copia: `game.current_tick` (ghost reusado carregava o tick da ultima sim) e as variaveis dos states
(loop `states_map[...].copy_to` comentado como "nunca usado"). Golpe em andamento voltava ao default.
Fix (build 53-ghost-state-copy): copia current_tick + `current_state.copy_to(...)` so do state atual,
mesma ordem do vanilla. test_ghost_copy.py trava. NAO provado ainda: medir busy_miss nas proximas.
Se sobrar: copiar todos os states (como vanilla) ou testar experimental_speedup=false.

## 46. Build 53 medido (4 partidas, P1 = v4) (2026-10-30)

- busy_miss: 0/38 turnos (antes 6/156, ~1.5 esperado em 38) -- consistente com o fix, amostra pequena.
- vantagem* com palpite certo: 235/300 exatos (78%); "dei dano" 57/67 exatos. Sem erro de script no log.
- Custo caiu: mediana v4 ~670-830 ms (antes ~1.1-1.2 s), v3 ~660-930 ms (antes ~1.4 s), estouros v4 1-4
  por partida. Provavel: ghost reusado com current_tick inflado. Nao isolado.
- Placar: Cowboy venceu as 4 (v3 Cowboy 2x, v4 Cowboy 2x).
- Builds 51-53 (14 partidas): Cowboy 12x2. v4 de Cowboy 7-0, v3 de Cowboy 5-2; v4 de Ninja 2-5,
  v3 de Ninja 0-7. Motor: v4 9x5. Personagem domina; v4 tem vantagem consistente nos dois lados.

## 47. Análise de projétil/golpe longo/mods + rodador em lote, fase 1 (2026-11-27)

Sessão só de análise até a fase 1. Nada de score mudou; a única mudança de código é o modo lote (§47.5).

### 47.1. Projétil, "2 ondas" (shuriken + shuriken) e golpe longo — causas lidas no código

1. **Projétil cai no balde errado.** `_state_frame_data` (AIController.gd ~804) só lê `Hitbox` filhos do
   estado. A hitbox do projétil mora no objeto spawnado, então dano = 0 e o golpe vai pro balde
   `movement` (`_phase1_sweep`, ~2338). Na fase 2, `_evaluate_movement_button` poda a mira pra
   aproximar/afastar/neutro **só pelo eixo x**. Na fase 1 só simula `temp_data[0]`. A mesma função
   alimenta punish table (~708) e a ameaça prevista do oponente (~953): projétil do oponente ainda não
   lançado é invisível. O comentário em ~2349 já admite isso. Hitbox-no-objeto é dedução pelo código;
   a cena da shuriken não foi aberta.
2. **A janela para cedo demais.** `eval_move_v3` para quando os dois ficam livres (~1685) ou em 35
   frames (21 em dificuldade < 2, ~1648). Arremesso tem recovery curto: a sim acaba com a shuriken no
   ar, dano 0, vantagem ≈ 0. A segunda onda cai ainda mais longe.
3. **O segundo arremesso é penalizado.** `MOVE_VARIETY_PENALTY` (~1910) tira 25 por repetição nas
   últimas 3 escolhas reais, antes de saber se o golpe funcionou. Nota ≈ 0 − 25 perde pra qualquer
   movimento.
4. **O dano vai pro golpe errado.** `damage_dealt = opponent_start_hp - opponent.hp` (~1696) conta o
   dano de qualquer fonte. A shuriken do turno anterior credita o golpe avaliado no turno seguinte
   (eval e stats).
5. **Golpe longo.** (a) Depois de `opponent_ready_tick` o loop segue até o atacante terminar, mas o
   oponente do ghost não decide de novo: dano contra um boneco parado = superestima. (b) Se ninguém
   fica livre até o teto de 70, os dois ticks viram `current_frame` (~1690) e a vantagem vira 0: parece
   seguro. Qual efeito domina não foi medido.
6. **Multi-hit resumido num número só.** `_state_frame_data` usa startup mínimo + alcance máximo + o
   maior dano individual (não a soma). Afeta o gate de alcance (~2344), o motor frame (Easy) e a ameaça.
7. **Ameaça de projétil só no eixo x.** `_frames_to_reach` (~1012) ignora vy e o tamanho da hitbox;
   projétil parado (vx = 0) devolve -1 = nunca é ameaça.

Evidência: em `enemyai_stats.jsonl` (12.244 usos do P2), projétil quase nunca é escolhido (Fireball 9,
Orb 2) e **Shuriken nunca aparece**. GasBomb/CausticSpike/Summon/GunReel têm dano 0, e quase todos
registram frame_adv 0.

### 47.2. "Nível dos ataques" hoje

A dificuldade não escolhe quais golpes entram, só a precisão:
- motor frame no Easy (~546);
- leeway 0.5/0.15/0.01 (~1345);
- janela 21 vs 35 frames;
- passe extra no Hard.

`state.type <= difficulty` (~2329) só vale com `limit_by_difficulty`, que é `false` em toda chamada
própria (só a previsão do oponente da v1). Efeito colateral: dificuldade baixa corta a janela e mata
projétil sem querer.

Proposta (não implementada):
- **dano garantido × contestável**: garantido = até `min(ready ticks)`, peso cheio; contestável =
  depois disso, peso `PENDING_DAMAGE_WEIGHT` a calibrar. A sim segue enquanto houver objeto da IA vivo
  com hitbox, até o teto de 70;
- **perfil medido por golpe** (hits por tick, spawns, duração) gravado na fase 1 e guardado em cache
  por decisão, substituindo `_state_frame_data` como classificador;
- **isentar golpe que spawna** do `MOVE_VARIETY_PENALTY` enquanto o projétil anterior estiver vivo;
- **dificuldade** passa a mexer em leeway/profundidade, não no horizonte.

Antes de mexer: só logar ticks de dano × ready ticks por candidato.

### 47.3. Crash com personagem/golpe de mod

Mecanismo do §2: método em NIL mata o processo no release. Por que personagem de mod aciona mais:
- `fast_copy_to` (game.gd ~441) é cópia **parcial**: só `state_variables` + o state atual, objetos
  recriados por `filename`, `null` plantado em `objs_map` pra objeto desligado (o stand-in é um
  lutador, tipo errado pra código de projétil);
- mod que guarda referência fora disso fica com NIL no ghost;
- autor de mod testa só o `copy_to` do vanilla;
- a IA exercita toda variante de todo golpe, feito fuzzer;
- o `AIController` lê campos vanilla direto (`force_speed`, `type`, `data_ui_scene`,
  `interruptible_on_opponent_turn`, `can_feint()`…): em classe base diferente dá erro de script, a
  decisão aborta e a IA trava, mas o processo não morre.

Caminhos (não implementados):
1. `copy_to` oficial pra personagem não-vanilla — o toggle `experimental_speedup` já existe
   (AIController ~2211);
2. diário de crash: gravar (personagem, golpe) antes de simular pela primeira vez na sessão; se o jogo
   morrer, vai pra lista negra persistente;
3. `.get()` com valor padrão nos campos acima;
4. descartar variante de dado nula ou malformada.

Primeiro teste barato: desligar `experimental_speedup` contra o mod que crasha, com procdump ativado
(`crashdumps\tools\procdump64.exe`) + `tools/dump/dump_gdstack.py`.

### 47.4. Rodador em lote — opções avaliadas

- **A (escolhida):** jogo real, uma partida por processo, rodador externo reabre o exe, procdump
  ativado, "morreu sem resultado" = crash registrado.
- **B:** várias partidas por processo — é o caminho da revanche fantasma (§17/§21); só depois de A
  estável.
- **C:** `--no-window` / `time_scale` — experimento; não testado no release, o ghost usa Viewport, e o
  gargalo é o tempo de pensar da IA.
- **D:** simulador em Python — não roda o código do jogo nem dos mods; serve só pros testes de fórmula
  que já existem em `tools/tests`.

### 47.5. Fase 1 (prova de vida) — implementado, build `54-batch-boot`

- `ModMain.gd`: se a variável de ambiente `YOMI_BATCH` aponta pra um JSON `{"p1","p2","results"}`,
  repete o caminho do humano, lido do `main.gd`/`CharacterSelect.gd` decompilados:
  1. espera `Global.mods_loaded` + 10 frames;
  2. `Main._on_game_started(true)` (botão Singleplayer);
  3. `CharacterSelect.buffer_select(botão)` pra cada assento (botão casado por `text`);
  4. `CharacterSelect.go()`.

  Personagem não achado imprime a lista disponível e sai com código 2. Sem a variável (jogo aberto
  pela Steam) não muda nada.
- `game.gd::_ai_on_game_won`: em modo lote grava uma linha em `batch_results.jsonl` (build,
  personagens, vencedor, hp, tick, assentos, `match_s`, `total_s`) e chama `_ai_auto_quit()`.
  `_append_stats_file` passou a usar o helper novo `_append_jsonl`.
- Usa as opções salvas no menu do mod (autoplay, dificuldade e motor por assento); o JSON ainda não
  sobrescreve.
- Personagem de mod ainda não suportado: precisa do caminho assíncrono `async_loadButtonChar` da
  seleção.
- Disparo manual: `$env:YOMI_BATCH="D:\dev\yomi hustle\batch.json"; Start-Process <exe>`.

### 47.6. Fase 1 — resultado: **viável**

Execução de 2026-11-27: Ninja × Cowboy, opções salvas (autoplay, Medium/sim nos dois assentos).

- Exe aberto direto (`Start-Process`, com a Steam aberta; `steam_appid.txt` existe na pasta do jogo).
  Partida aberta sem nenhum clique, jogada até o fim, jogo fechado sozinho com **código 0 após 289 s**.
- `batch_results.jsonl`:
  `{"build":"54-batch-boot","p1":"Ninja","p2":"Cowboy","winner":2,"hp":{"p1":0,"p2":176},"tick":1313,"seats":{"1":"1/sim","2":"1/sim"},"match_s":281.93,"total_s":287.519}`.
  A abertura do jogo custou ~6 s (total_s − match_s). A partida custou ~4,7 min, e quase tudo é o
  tempo de pensar da IA.
- Log: `EnemyAI batch: iniciando Ninja x Cowboy`, `fim de partida`, `[MATCH_STATS] partida #1`, e o
  `enemyai_stats.jsonl` também recebeu a partida.
- Erros no log, todos **já existentes** (mesmas mensagens na sessão anterior, sem o modo lote):
  - `File must be opened` 2× no boot dos mods;
  - `_on_CharacterSelect_visibility_changed` (4 agora × 16 antes);
  - `Timer was not added` (1860 × 3463).
- "Build 54" aparece várias vezes por partida: é o `_ready` do ghost, normal.

Não testado ainda:
- sem a Steam aberta;
- personagem de mod;
- crash no meio do lote;
- `--no-window`.

**Próximo (fase 2):** rodador externo com fila de confrontos, procdump ativado, timeout, "morreu sem
linha em `batch_results.jsonl`" = crash, e relatório agregado.

## 48. Rodador em lote, fase 2 — build `55-batch-runner` (2026-11-27)

Escolha do usuário: fila só com personagens vanilla, **sem conserto de código automático** (nível d, custo de
tokens). Estão no ar: rodador, eventos ao vivo, diário de crash com lista negra e aviso pelo `Monitor`.

### 48.1. Mod

- `AIController.gd`:
  - `eval_move`/`eval_move_v3` viraram wrappers de `_eval_move_body`/`_eval_move_v3_body`;
  - antes da **primeira** simulação de cada par (`fighter.filename|golpe`) na sessão, o par vai pra
    `inflight_<assento>.txt`; o arquivo é esvaziado no fim da simulação;
  - `_decide` grava `{"ev":"decision","seat","t","action","ms"}` por turno;
  - `_apply_batch_blacklist` põe em `states_to_ignore` os golpes da lista vinda do `batch.json`.

  Tetos conhecidos (comentados no código):
  - par já provado na sessão que crasha depois sai como culpado desconhecido;
  - a lista negra é por nome de golpe e bloqueia o mesmo nome no outro personagem da partida;
  - `get_block_data` simula e não tem diário.
- `game.gd`: evento `match_start` no `_ready` e `match_end` no fim; resultado com `match_id`.
- Tudo inerte sem `YOMI_BATCH`.

### 48.2. Rodador — `tools/batch/run_batch.py [fila.json]`

- **Fila:** `tools/batch/queues/queue.json`, `{"matches":[{"p1","p2"}],"repeat":N}`.
- **Abertura:** cada confronto abre o exe pelo procdump (`-ma -e -x crashdumps`), com o `batch_<id>.json`
  próprio.
- **Watchdog** (mata o jogo quando dispara):
  - sem `match_start` em 120 s = `boot_hang`;
  - sem evento novo em 180 s = `hang`;
  - partida passou de 1800 s = `timeout`.
- **Crash** = processo saiu sem linha em `results.jsonl`.
- **Por incidente**, uma linha em `incidents.jsonl`: culpado (do inflight), dump novo, as 20 primeiras
  linhas do `dump_gdstack.py` e os últimos 10 eventos. O stdout imprime `INCIDENT ...` (é o que o
  `Monitor` vigia).
- **Tentativas e lista negra:** até 2 tentativas por confronto. O mesmo culpado 2× entra em
  `tools/batch/out/blacklist.json`, que é persistente e vai no `batch.json` seguinte.
- **Dumps:** guarda os 2 mais novos.
- **Fim:** `summary.json` + `BATCH DONE {...}`.
- Regras puras testadas em `tools/tests/test_run_batch.py`.

### 48.3. Primeiro lote — `tools/batch/out/20261127-095346`

| id | confronto | resultado | ticks | tempo | decisões | mediana / máx por decisão |
|---|---|---|---|---|---|---|
| 1-1 | Ninja × Cowboy | crash (forçado: `taskkill` depois de 8 eventos) | — | 204 s | 7 | 1,5 s / 4,7 s |
| 1-2 | Ninja × Cowboy (2ª tentativa) | ok, P1 venceu 585 × 0 | 2048 | 1420 s | 364 | 1,5 s / 10,3 s |
| 2-1 | Wizard × Robot | ok, P1 venceu 754 × 0 | 1317 | 780 s | 210 | 1,5 s / 10,9 s |

- **Crash e nova tentativa:** detectado e refeito sozinho. Culpado `None`, que é o correto: o kill não
  caiu durante uma primeira simulação. O procdump não gerou dump num kill externo, também esperado.
- **Lentidão:** 0,69 s/tick (1-2) e 0,59 s/tick (2-1) contra 0,22 s/tick na fase 1 sem procdump
  (289 s / 1313 ticks). O processo usa **1,00 de 12 núcleos** (medido), porque a decisão é síncrona na
  thread principal. Suspeitos: procdump anexado como debugger, ou janela sem foco. **Sem A/B ainda**;
  o tempo da fase 1 por decisão não foi medido (os eventos não existiam).

### 48.4. Próximos (ordem combinada)

1. A/B do procdump (opção `--no-procdump`; mesmo confronto, comparar ms por decisão). Se for ele:
   primeira tentativa sem procdump, segunda com. **Adiado pelo usuário (2026-11-27).** Fazer com 1
   processo só, porque com o paralelismo a disputa de CPU contamina a medida.
2. Paralelismo no rodador: uma pasta por partida, N processos. Threads dentro do jogo descartadas:
   a SceneTree do Godot 3 não é thread-safe e corrida aqui vira crash fatal.
3. Personagem de mod (`async_loadButtonChar`).
4. Correções de IA do §47.1–47.2, validadas pelo rodador.

## 49. Rodador em paralelo — `--jobs N` (2026-11-27)

O usuário priorizou o paralelismo (o A/B do procdump continua adiado, §48.4).

### 49.1. O que mudou em `tools/batch/run_batch.py`

- **Pasta própria por partida:** `out/<run>/<match_id>/` com `events.jsonl`, `result.jsonl`, `batch.json`
  e `inflight_*.txt`. Dumps em `crashdumps/<run>_<match_id>/` (a pasta é apagada se ficar vazia).
- **Execução:** `--jobs N` (padrão 3) via `ThreadPoolExecutor`, um confronto por worker.
- **Kill pelo PID:** `taskkill /F /T /PID <procdump>` derruba o procdump e o jogo filho dele. Antes era
  `/IM` e derrubava todos os jogos.
- **Locks:** um na lista negra + `incidents.jsonl`, um em `gdstack` + poda (uma partida não apaga o dump
  que outra está lendo), um no stdout.
- **Abertura:** `LAUNCH_GAP_S = 15` entre aberturas. `MATCH_TIMEOUT_S` subiu pra 3600.
- **`--no-procdump`:** já existe, pro A/B futuro.

### 49.2. Primeiro lote paralelo — `out/20261127-104325`, `--jobs 3`, com procdump

| id | confronto | resultado | ticks | tempo | s/tick | mediana / máx por decisão |
|---|---|---|---|---|---|---|
| 2-1 | Wizard × Robot | P1 venceu 957 × 0 | 899 | 472 s | 0,53 | 1,38 s / 9,4 s |
| 1-1 | Ninja × Cowboy | P1 venceu 743 × 0 | 1298 | 840 s | 0,65 | 1,48 s / 11,9 s |
| 3-1 | Mutant × Ninja | P2 venceu 814 × 0 | 1382 | 982 s | 0,71 | 1,39 s / **39,7 s** |

- **Vazão:** lote em 982 s contra 2294 s somando as três partidas, **2,3×**.
- **Sem disputa de CPU:** a mediana por decisão é igual à do lote sequencial (1,5 s).
- **Recursos:** 3 jogos = 2,97 de 12 núcleos e 1,37 GB de RAM. A Steam aceita várias instâncias.

### 49.3. O que o usuário viu na tela

- **"Não respondendo" frequente.** É a decisão síncrona travando o laço de mensagens por mais de ~5 s
  (máximos de 9–40 s). É só visual. Na caixa do Windows, clicar "Aguardar": "Fechar" = crash pro rodador.
- **"Uma sempre começa primeiro":** é o `LAUNCH_GAP_S`, de propósito.
- **Uma partida só começou depois de clicar na janela.** Hipótese, **não confirmada**: as 3 janelas abrem
  na mesma posição e com **vsync**; uma janela coberta pode ter a troca de quadro bloqueada pelo driver,
  e aí o laço para (a abertura automática espera `idle_frame`). O máximo de 39,7 s no 3-1 bate com isso.

  O jogo tem as opções "enable vsync" / "cap framerate" (strings no `.pck`) e nenhum tratamento de perda
  de foco.

  Testes:
  1. vsync desligado nas opções do jogo, com "cap framerate" ligado;
  2. no modo lote, janelas lado a lado via `OS.window_position`/`window_size` (`ModMain`).
- **Dividir núcleos/afinidade não ajuda:** cada jogo usa 1 núcleo só. Pro PC ficar fluido: prioridade
  `BelowNormal` no rodador; hoje o jogo sobe em `AboveNormal`.

### 49.4. Build `56-batch-novsync` — vsync desligado só no modo lote

`ModMain._batch_boot`: `OS.vsync_enabled = false` + `Engine.target_fps = 60`. Não chama `Global.set_vsync`,
que gravaria no `playerdata.json` (`"vsync": true` lá continua valendo pro jogo normal).

Lote `out/20261127-110400` (`--jobs 3`, mesma fila do §49.2): **3/3 ok**.

| confronto | com vsync (§49.2): tempo / s·tick / máx decisão | sem vsync: tempo / s·tick / máx decisão |
|---|---|---|
| Ninja × Cowboy | 840 s / 0,65 / 11,9 s | 564 s / 0,45 / 13,7 s |
| Wizard × Robot | 472 s / 0,53 / 9,4 s | 722 s / 0,59 / 16,2 s |
| Mutant × Ninja | 982 s / 0,71 / **39,7 s** | 702 s / 0,57 / 19,6 s |

- **Lote inteiro:** 722 s contra 982 s.
- **Pior decisão:** 19,6 s contra 39,7 s.
- **s/tick:** melhorou em 2 dos 3 confrontos.

Leitura: consistente com a hipótese, mas **é uma amostra só** e as partidas não são as mesmas (sorteio e
ticks diferentes). Decisões acima de 5 s continuam (8–19 por partida); isso é custo da própria IA, não
trava de janela. Falta o relato visual do usuário: alguma janela precisou de clique?

### 49.5. Pilha aprovada pra rodar sem o usuário (2026-11-27, ~11:40)

Aprovado: itens 1–6. Sem o usuário: **não** mudar score/lógica da IA, personagem de mod, `playerdata.json` ou
opções do jogo, e não apagar nada além da poda de dumps. Crash/travamento = registrar e seguir.

1. Terminar o A/B do procdump (`out/20261127-112202`, `queue_ab_procdump.json`). Se sem procdump for **≥30%
   mais rápido por tick**: o rodador passa a abrir a 1ª tentativa sem procdump e a 2ª com.
2. Deploy do build `57-batch-variants` e A/B `queue_ab_preview.json` (base × `sem_previa`, 2+2, jobs 4). Se
   `sem_previa` cortar **≥30% do `outside_s`**: vira padrão do modo lote.
3. Escala: 6 jogos juntos. Ficar com o maior N em que a mediana de ms/decisão sobe **<15%** sobre o jobs 3/4.
4. Lote de base: ~10 confrontos do elenco vanilla, com a melhor configuração. Só medida: crash, s/tick,
   vitórias.
5. Teste 2: só análise e proposta (`resync_pct`, `ms_per_sim`). Nenhuma mudança na IA.
6. Docs (§49.6+) + relatório final em `docs/RELATORIO_2026-11-27.md`.

Build 57 (pronto, sem deploy enquanto houver jogo aberto):
- `ModMain`: `opts.no_preview_ghost` desliga `%GhostButton`. Hipótese: `Main._on_player_actionable` →
  `start_ghost` instancia um `Game.tscn` inteiro por turno só pra prévia visual.
- Evento de decisão ganha `w` (relógio), `resync_ms` e `sims`.
- Rodador: `outside_s`, `resync_pct`, `ms_per_sim`, agrupamento `by_variant`, campos por partida
  (`variant`, `procdump`, o resto vai em `opts`).

Achado de leitura (game.gd vanilla `_physics_process`/`process_tick`): **1 tick por frame de física**
(60/s), sujeito a `Global.playback_speed_mod` (ausente no `playerdata.json` = padrão). A reprodução
pura de ~1250 ticks dá ~21 s, não os ~230 s de "resto" medidos.

### 49.6. Item 1 — A/B do procdump: **procdump custa ~2× por tick**

`out/20261127-112202`, Ninja × Cowboy ×4, jobs 4, todas ok:

| variante | n | s/tick | ms/decisão (mediana) | % do tempo pensando |
|---|---|---|---|---|
| com procdump | 2 | 0,543 (0,538 / 0,548) | 1366 | 60% |
| sem procdump | 2 | **0,266** (0,235 / 0,297) | 1102 | 78% |

- **Diferença por tick:** −51% sem procdump, acima da regra de ≥30%.
- **Onde pesa:** a decisão cai só ~19%; quase todo o ganho vem do tempo **fora** da IA (reprodução/UI).
  Com o procdump anexado como debugger, o laço do jogo fica mais lento.
- **Bate com a fase 1** (sem procdump, 0,22 s/tick).

Aplicado no rodador: `--procdump retry|always|never`, padrão **`retry`** (`want_procdump`):
- 1ª tentativa sem procdump; da 2ª em diante com, e a 2ª só existe depois de crash/trava;
- o campo `procdump` da fila manda sobre a política.

Custo: o primeiro crash de cada confronto não deixa dump, só o diário `inflight` + os eventos; o que se
repete deixa. Teste em `test_run_batch.py`.

### 49.7. Item 2 — A/B da prévia ghost: **hipótese derrubada**

`out/20261127-113802`, Ninja × Cowboy ×4, jobs 4, todas ok e sem procdump (política `retry`):

| variante | n | s/tick | ms/decisão | outside_s | resync_pct | ms/sim |
|---|---|---|---|---|---|---|
| base | 2 | 0,249 (0,179 / 0,319) | 974 | 83,7 | 33,5% | 37,2 |
| sem_previa | 2 | 0,258 (0,241 / 0,275) | 1046 | 81,0 | 36,0% | 38,2 |

- `outside_s` −3%, longe da regra de ≥30%. **`no_preview_ghost` fica como opção, não vira padrão.** Ou a
  prévia não roda em autoplay, ou é barata.
- O "resto" de ~230 s/partida do §49.3 era **o procdump**: sem ele, o tempo fora da IA caiu pra 54–114 s
  por partida (~0,06 s/tick).
- **Dados do item 5:**
  - ~28–39% de cada decisão é cópia do ghost (`resync_ms`);
  - uma simulação custa 25–49 ms;
  - ~25–30 simulações por decisão.
- Variância entre partidas iguais é grande: 0,179 × 0,319 s/tick no mesmo confronto e variante. Com n=2,
  só diferença grande é sinal.

### 49.8. Item 3 — 6 jogos juntos: **sem perda**

`out/20261127-114747`, Ninja × Cowboy ×6, jobs 6, todas ok, sem procdump.

| jobs | n | ms/sim | ms/decisão | s/tick | resync_pct |
|---|---|---|---|---|---|
| 4 (§49.7) | 4 | 37,2–38,2 | 974–1046 | 0,249–0,258 | 33–36% |
| **6** | 6 | **36,0** | 976 | 0,277 (0,231–0,312) | 33% |

- ms/sim não subiu, bem dentro da regra de <15%.
- **Padrão `--jobs` = 6.** 8+ não testado, fica como proposta.
- Vazão: 6 partidas em 484 s, ~45 partidas/h.

Furo de medição corrigido no build `58-resync-always`: `_resync_ms`/`_resync_calls` só eram somados com
`debug_state` ligado, o que teria zerado as métricas do teste 2 com o debug desligado. Agora sempre medem.

Achado: `_EnemyAIOptions.json` do usuário tem **`"debug_world_state": true`**. Com isso:
- `debug_print` imprime várias linhas por candidato (log de ~1,7 MB por partida);
- `_decide` imprime `world_state()` por decisão.

Não mexido (opção do usuário). Custo provavelmente pequeno, não medido. Proposta: variante `debug_off` no
modo lote.

### 49.9. Item 4 — base vanilla **interrompida por falta de memória**

`out/20261127-115719`, `queue_baseline.json` (10 pares do elenco), jobs 6. O **Claude Code matou o rodador**
porque o sistema ficou com memória criticamente baixa com a sessão ociosa. O `taskkill /T` não roda nesse
caso, mas os jogos morreram junto: a árvore do processo foi derrubada. Pela regra do harness, **não foi
reiniciado sem o usuário**.

Situação:
- **Terminaram (3):**
  - 3-1 Ninja × Robot: P2 venceu, 1013 ticks, 208 s;
  - 5-1 Cowboy × Wizard: P1 venceu, 970 ticks, 173 s;
  - 6-1 Cowboy × Robot: P1 venceu, 1120 ticks, 185 s.
- **Cortados no meio (6):** 1-1, 2-1, 4-1 (141–173 decisões cada), e 7-1, 8-1, 9-1 (4–24 decisões). Os 3
  últimos da 2ª onda ainda estavam começando.
- **Nunca começou:** 10-1.

Depois do kill: 6,8 GB livres de 23,9 GB. Os maiores consumidores eram outros programas (Memory Compression
2,1 GB, Discord, Steam, vmmem, navegador). O lote de 6 do §49.8 passou, este não: com 6 jogos (~455 MB cada
no começo da partida, crescimento ao longo da partida **não medido**) + o resto do PC, a margem acaba.

**`--jobs` padrão voltou pra 4.** Pra subir de novo:
- medir a RAM de cada jogo ao longo da partida (amostrar `WorkingSet64` no laço do rodador);
- o rodador não abrir jogo novo se a RAM livre estiver abaixo de um piso (por exemplo 4 GB).

## 50. Build 59b: medição da decisão por parte (2026-11-27)

Só medição, a IA não mudou. `game.gd`: `ai_copy_prof` (µs por parte de `fast_copy_to`/`fighter_fast_copy`)
e `ai_ghost_ticks` (contado em `simulate_one_tick` quando `is_ghost`). `AIController.gd`: `_mark(fase)` →
`_phase` {opp, esc, me} = [ms, sims] cumulativos. O evento de decisão leva `copy_us`, `ticks` e `phase`.
O lote `out/20261127-140119` (10 confrontos, 4 jogos, P1 = v4 e P2 = v3, os dois na dificuldade 1)
terminou 10/10 ok, com 1010 decisões por assento. Script: scratchpad `prof_report.py`.

| | v4 (P1) | v3 (P2) |
|---|---|---|
| ms da decisão med/p90/máx | 975 / 1523 / 2222 | 1174 / 3105 / 4155 |
| decisões > 1500 ms | 122 (12%) | 397 (39%) |
| simulações med | 26 | 33 |
| ticks por simulação med | 20 | 20 |
| cópia % do total | 32% | 34% |
| cópia ms/sim | 11,2 | 13,9 |
| — objetos (recriar com `instance()`) | **6,6** | **9,2** |
| — lutadores (os 2) | 4,6 | 4,7 |
| — dentro do lutador: change_state+copy 1,1; state_variables 1,05; laço hurtbox 0,85; init 0,75; hitboxes 0,5 | | |
| tick do ghost + avaliação (sem cópia) | 1,19 ms/tick | 1,30 ms/tick |
| simulações na previsão do oponente | 50% | 50% |

Conclusões:
- A hipótese do §49.7 estava com a ordem errada: o laço de hurtbox (0,85) e o `init()` (0,75) somam ~4%
  da simulação. O maior pedaço da cópia são os **objetos recriados**: ~18% (v4) e ~25% (v3) da simulação.
- ~65% da simulação são ticks do ghost (~20 ticks × ~1,2 ms). Parar a simulação cedo rende pouco na
  dificuldade 1 (`frames_to_simulate` = 60% de `FRAMES_TO_SIMULATE`); no Hard (padrão do 1v1) a janela
  é maior. Não foi medido.
- **Estouro de prazo**:
  - **v4:** o prazo só é checado entre botões, no laço de `_v3_candidate_moves` (~2575). Um botão
    com muitas variantes de data (QuickSlashAir, Geyser) roda todas e passa ~1 s do teto da fase "me".
  - **v3:** previsão e escolha têm um teto de 1500 ms cada, e 39% das decisões passam de 1,5 s.
- Previsão do oponente = metade das simulações nos dois motores. Na v4, a fase "opp" dá ~523 ms, perto do teto de 40% (600 ms).
- `has_projectile_armor` (§49.9, achado 1): **alarme falso**. `game.gd` atribui de novo com o campo certo
  na linha seguinte.

## 51. Build 60: 1v1 com v4, prazo por variante, opções por lado no lote (2026-11-27)

Pedido do usuário: "aplicar 1v1".
- **Achado:** o 1v1 contra humano rodava a IA **crua**. `optimized`/`use_v4` só eram lidos em autoplay,
  então o jogador nunca enfrentou v3/v4, nem prazo de decisão.
- **Mudanças em `AIController.gd`:**
  - fora do autoplay, a opção nova `v4_1v1` (padrão ligada; `ModOptions.gd`) liga a v4;
  - `_evaluate_button_cached` recebe o prazo e para entre variantes, mantendo a melhor já testada;
  - o juke só roda se ainda houver prazo;
  - `_apply_batch_seat_opts()`: `seat1`/`seat2` = {engine crua|v3|v4, difficulty, max_ms} na fila;
  - o print `motor ...` agora sai sempre, com o prazo.
- **Mudança em `game.gd`:** sub-medidas da cópia de objetos (`o_clean`, `o_new`, `o_copy`, `n_obj`,
  `n_fx`).
- **Lote `out/20261127-153125`** (`queue_1v1_engine.json`): 20 partidas no Hard (dificuldade 2, a do
  1v1), v4 × crua, com troca de lado e de personagem. 20/20 ok.

| | v4 | crua (o que o jogador enfrentava) |
|---|---|---|
| vitórias | 10 | 10 |
| ms med / p90 / p99 / máx | 948 / 1488 / 1591 / **1833** | 1798 / 4646 / 9190 / **15863** |
| decisões > 3 s | 0 | 536 de 2035 (26%) |
| simulações med | 25 | 53 |

- **Prazo por variante:** o máximo da v4 caiu de 2222 ms (build 59b, dificuldade 1) para 1833 ms no Hard.
- **A v4 não ficou mais fraca:** 10 × 10 contra a crua, com metade do tempo.
- **Item 3 (reaproveitar objetos) descartado como estava pensado.** Dos 5,9 ms/sim de objetos:
  - `instance()` custa 1,3 ms;
  - limpar custa 0,1 ms;
  - **`object.copy_to` custa 4,4 ms**, ~4 ms por objeto, com 1,1 objeto por simulação.

  Reaproveitar a instância economizaria só ~1,3 ms. O custo está no `copy_to` vanilla do objeto. A
  alternativa é uma cópia parcial, como `fighter_fast_copy`, mas isso pede teste de fidelidade do ghost
  antes.

## 52. Build 61b: cópia parcial de objeto + teste de fidelidade (2026-11-27)

Pedido do usuário: "3", ou seja teste 4 e depois a cópia parcial de objetos.
- **`game.gd`:**
  - `_ai_object_fast_copy` espelha `BaseObj.copy_to` (vanilla decompilado em `gdc_all/obj__BaseObj.txt`),
    mas copia só o estado atual e os da pilha;
  - `_ai_can_fast_copy` deixa no vanilla o objeto cujo script define `copy_to` próprio. Exemplos: `Gun`,
    `CausticSpike`; personagem de mod entra na mesma regra;
  - essa regra compara a contagem de `copy_to` com a do script base. O build 61 contava direto e marcava
    tudo como vanilla, porque `get_script_method_list` inclui os herdados;
  - a cópia parcial só liga com `opts.obj_fast` no lote. Fora do lote fica desligada.
- **`AIController.gd`:** `opts.copy_check` roda a mesma simulação com cópia vanilla 2× e parcial 1× quando
  há objeto em campo, e grava o evento `copy_check`.
- **Lote `out/20261127-172604`:** 30/30 ok.
  - **Fidelidade:** 32 532 simulações checadas. Dessas, 32 479 deram vanilla == vanilla, e em **todas
    elas a parcial também deu igual: 100%**. Foram 30 tipos de objeto.
  - **Não determinismo:** 53 (0,16%) deram vanilla ≠ vanilla, até sem objeto em campo. É um vazamento
    pequeno de estado entre simulações do ghost, que já existia antes; não investiguei.
  - **Velocidade:** sem ganho. Medido por objeto, a parcial gasta 4,26 ms e a vanilla 4,16 ms. O laço de
    todos os estados **não** é o custo. Sobra o `init()` de um objeto recém-instanciado mais o resto do
    `copy_to`; não medi por dentro.
- **Conclusão:** a cópia parcial é fiel, mas inútil. O próximo candidato é reaproveitar as instâncias de
  objeto do ghost entre simulações, evitando o `instance()` e o primeiro `init()`. Ganho estimado ~3
  ms/obj, ~9% por simulação. `copy_check` já serve pra validar isso.

## 53. Build 62: curva prazo x qualidade (parcial) + custo do init (2026-11-27)

- **Lote:** `tools/batch/queues/queue_curva.json` (40 partidas): v4 com prazo 500 e 1000 ms contra v4 com 1500 ms,
  Hard, 10 pares x 2 lados, `obj_fast` ligado. **Morto pelo harness por falta de RAM** depois de 22
  resultados (`tools/batch/out/20261127-204148`); não reiniciado. As 5 "falhas" do relatório são as
  partidas que estavam rodando na hora.
- **500 ms:** 2 vitórias em 19, HP final (500 menos 1500) média -626. Mediana da decisão 459 ms contra
  1185. **Corta qualidade de verdade, então não baixar pra 500.**
- **1000 ms:** só 3 partidas (as 3 perdidas, média -827), que não dão base. A comparação 1000 x 1500
  continua aberta e é o que falta rodar (20 partidas, ~30 min).
- **Picos:** máx de 18 e 19 s nas decisões; provavelmente travada de memória no fim do lote, não a IA
  (p90 = 570 e 1531).
- **Custo da cópia:** `o_init` = 4,29 dos 5,74 ms/sim de `o_copy` (75%). **Confirmado: o custo é o
  `init()` do objeto novo.** Reaproveitar instâncias do ghost é o candidato certo.
- **`debug_world_state`:** custo desprezível pela leitura do código (um print por decisão, depois de medir).
  Fechado sem lote.

## 54. Ponto de parada pra continuar depois (2026-11-27)

**Instalado:** build `62-curva` (`mods/EnemyAI.zip`). 1v1 humano = v4, prazo 1500 ms (opção `v4_1v1`, padrão ligado).
Cópia parcial de objeto e `copy_check` só ligam no modo lote (`obj_fast` / `copy_check` na fila).

**Feito nesta sessão (§50-53):**
- medição por parte da decisão (`copy_us`, `ticks`, `phase` no evento `decision`);
- 1v1 passou de IA crua pra v4: empata 10x10 com a crua no Hard, máx 1,8 s contra 15,9 s;
- opções por lado na fila (`seat1`/`seat2` = engine, difficulty, max_ms);
- cópia parcial de objeto: 100% fiel, mas sem ganho;
- custo real da cópia de objeto = `init()` (75%);
- prazo de 500 ms reprovado;
- `debug_world_state` sem custo relevante.

**Abertos, em ordem sugerida:**
1. ~~**Curva 1000 x 1500 ms:**~~ **FECHADO no §55: 1000 perde (15/40), padrão fica 1500.** 20 partidas. Filtrar `queue_curva.json` pra `variant == "v4_1000"`, rodar com
   `--jobs 3`, analisar com `curve_report.py` (abaixo). Se 1000 não perder, baixar o padrão do 1v1 pra 1000.
2. **Reaproveitar as instâncias de objeto do ghost** entre simulações (evita `instance()` + `init()`, ~4 ms
   por objeto por simulação). Validar com uma fila igual a `queue_obj_fast.json` com `copy_check: true`.
   Fica fiel se `fast == v1` em todos os casos com `v1 == v2`.
3. **Apagar a cópia parcial** (`_ai_object_fast_copy`, `_ai_can_fast_copy`, `ai_obj_fast` em game.gd) se o
   item 2 a substituir; manter `copy_check`.
4. **Pensar enquanto o humano escolhe** (decisão em fatias): o maior ganho que o jogador sente, mas precisa
   de teste manual no 1v1.
5. **Esperando decisão:** correções de pontuação (projétil, 2 ondas, dano garantido, repetição de
   projétil); dificuldade sem cortar a visão; escada de dificuldade; personagem de mod no lote; trava de
   memória no rodador; não determinismo de 0,16% no ghost (vanilla dá nota diferente dela mesma).

**Ferramentas:**
- **Rodar um lote:** `python tools/batch/run_batch.py <fila> --jobs 4` (`--concurrent` = 2º lote junto, §55) (3 se a RAM estiver apertada; o
  harness mata o lote com pouca memória, e não se reinicia sem o usuário pedir).
- **Saída:** `tools/batch/out/<data>/<partida>/` (`batch.json`, `events.jsonl`, `result.jsonl`).
- **Deploy:** `powershell -NoProfile -File tools/build/deploy.ps1 EnemyAI`. Mudar `_BUILD_TAG` e o print
  no `_ready` de game.gd.
- **Scripts de análise:** estavam no scratchpad, copiados pra `tools/analysis/`:
  - `engine_report.py`: motor x motor;
  - `obj_report.py`: copy_check / cópia;
  - `curve_report.py`: prazo;
  - `prof_report.py`: fases.

  Uso: `python tools/analysis/<script> tools/batch/out/<data>`.

## 55. Curva 1000 x 1500 ms fechada (2026-12-02)

- **Lotes:** `tools/batch/out/20261202-145827` (`--jobs 4`) e `20261202-150200` (`--jobs 2 --concurrent`, rodando
  junto, 6 jogos ao todo), ambos com a fila `tools/batch/queues/queue_curva_1000.json` (10 pares x 2 lados). 40/40 ok.
- **1000 ms contra 1500 ms:** 7/20 + 8/20 = **15/40 vitórias (37,5%)**. HP (1000 menos 1500): média -95 e -254,
  mediana -302 e -289, o mesmo sinal nos dois lotes. Teste binomial unilateral p ≈ 0,08.
- **Decisão:** mediana 837/820 ms contra 1152/1074 ms; máx 1,6-1,7 s contra 1,8 s.
- **Conclusão:** 1000 ms perde um pouco e ganha só ~0,3 s por decisão. **O padrão do 1v1 continua em 1500 ms.**
- **`run_batch.py --concurrent`:** novo, pula a checagem "jogo já aberto" pra rodar 2 lotes juntos. Ponto fraco:
  `blacklist.json` sem trava entre processos.
- **Próximo aberto:** item 2 do §54 (reaproveitar instâncias de objeto do ghost).

## 56. Partida contínua: a trava de ~300 ms por turno era o painel de botões (2026-12-02)

Pedido do usuário: partida o mais "só animação" possível, sem ligar pra inteligência da IA.
- **Medição dos lotes de hoje (§55, 4158 turnos):** animação mediana 183 ms por turno contra 1115 ms de
  decisão. A decisão roda no thread principal com o jogo parado, e os 2 assentos decidem em série. Pensar
  durante a animação esconderia só ~20% da trava.
- **Easy nos dois lados (motor "frame"):** a decisão cai pra 1 ms, mas sobravam **~300 ms fixos por turno**,
  tanto com animação de 1 tick quanto de 20.
- **Build 63/63b (`63b-turnprof`):** o evento `decision` ganhou o campo `tp`, que mede o turno anterior em
  ms:
  - `sub_first`: envio até o 1º tick;
  - `ticks_wall`: do 1º ao último tick;
  - `n`: ticks;
  - `last_decide`: último tick até a decisão;
  - `sub_cost`: custo do envio;
  - `fr`/`fr_max`/`phys`: frames entre o envio e o 1º tick.

  Resultado: o envio custa 0,1 ms e vem **1 frame único de ~280 ms** logo depois dele. Não é o jogo
  esperando, é trabalho no thread principal.
- **Causa (vanilla decompilado):** `Main._on_player_actionable` chama `UILayer.on_player_actionable`, que
  espera `game_paused` com `yield(idle_frame)` e depois chama `P1ActionButtons.activate()` +
  `P2ActionButtons.activate()`, remontando o painel dos 2 lados. A prévia ghost não é a causa: o A/B
  `no_preview_ghost` deu a mesma coisa.
- **Build 63c (`63c-noturnui`):** opção de lote `no_turn_ui`. Em autoplay, desconecta
  `game.player_actionable` de `Main._on_player_actionable`. Isso perde o painel, a prévia, o backup de
  replay e o `hooks.turn_ui_opened`. Lote `out/20261202-161444` (Easy × Easy, 4+4, 8/8 ok):

  | | sub_first | trava por turno | ms/tick |
  |---|---|---|---|
  | com painel | 284 | 306 | 12,3 (irregular) |
  | `no_turn_ui` | **7,7** | **24** | **16,7 (60 fps limpo)** |

  A trava cai de ~300 ms pra ~1,5 frame por turno. **É a partida contínua.**
- **Vale pros motores caros também:** a v4 paga os mesmos ~300 ms por turno, além da decisão.
- **`run_batch.py --concurrent`:** ver §55.
- **Aberto:**
  - virar opção no ModOptions pro jogo normal (IA × IA assistida);
  - decidir se o 1v1 contra humano pode pular a montagem dupla. Ali o painel do humano é necessário, mas
    o do lado da IA não.

## 57. Ponto de parada (2026-12-02)

**Instalado:** build `63c-noturnui` (`mods/EnemyAI.zip`). Igual ao 62 no jogo normal; as novidades só
ligam no lote:
- campo `tp` no evento `decision`, com `fr`/`fr_max`/`phys`. É só medida, ligada sempre, e custa 2
  leituras de relógio por tick;
- opção `no_turn_ui` na fila.

**Feito nesta sessão:**
- §55: curva 1000 × 1500 ms fechada. 1000 perde (15/40), o 1v1 fica em 1500;
- `run_batch.py --concurrent`;
- §56: causa da trava fixa de ~300 ms por turno = `UILayer` → `ActionButtons.activate()` dos 2 lados.
  `no_turn_ui` derruba pra ~24 ms, com a animação a 60 fps limpo.

**Mudanças no código:**
- `game.gd`: `ai_tp` (relógio do turno), `_physics_process` só contando frames (sem `._physics_process`:
  Godot 3 já chama todos os níveis da herança), contagem de frames no `_process`, `_BUILD_TAG`
  `63c-noturnui`;
- `AIController.gd`:
  - `_auto_submit` dividido em `_auto_submit` (mede e zera `ai_tp`) e `_auto_submit_inner` (o envio
    antigo);
  - `_turn_prof()`;
  - `_batch_opt(key)`;
  - o desconecte de `no_turn_ui` em `_start_decision_thread`.

**Filas novas:** `tools/batch/queues/queue_curva_1000.json` e `tools/batch/queues/queue_continuo.json` (Easy × Easy,
`easy_cont` contra `easy_noui`).

**Abertos, em ordem sugerida:**
1. **Modo contínuo no jogo normal:** opção no `ModOptions` ("Modo contínuo (IA x IA)") com Easy nos 2
   assentos + `no_turn_ui`. Alternativa: v4 + `no_turn_ui`.
2. **1v1 contra humano:** pular só a montagem do painel do lado da IA. O painel do humano precisa abrir.
3. Itens 2-5 do §54 continuam: reaproveitar os objetos do ghost, apagar a cópia parcial, pensar enquanto
   o humano escolhe, e os itens esperando decisão.

## 58. Bateria de testes do §57 (2026-12-02)

Pedido do usuário: "fazer todos os restos de testes". Build `63c` nos testes 1, 2, 4 e 5; `64-objreuse` nos
testes 3 e 7.

### 58.1. Testes 1 e 2: v4 com e sem o painel (`out/20261202-162739`, 4 jobs)

| | painel | `no_turn_ui` |
|---|---|---|
| trava/turno (mediana) | 83 ms | **36 ms** |
| s/tick | 0,219 | **0,185** (-16%) |
| decisão (mediana) | 1232 | 1201 |
| Continue | 22,6% | 21,8% |
| sims (mediana) | 21 | 24 |
| ok | 9 (1 crash + 1 trava) | 10/10 |

- O corte vale pra v4 e a IA não piora: ela monta o próprio cardápio com `_refresh_buttons`.
- **Crash:** Mutant × Ninja no lado com painel. Crash na 1ª tentativa e trava na 2ª, com procdump e sem
  dump. Mesma classe do §2, não ligada ao corte.

### 58.2. Teste 4: não determinismo do ghost (`out/20261202-162759`, 10 partidas, `copy_check`)

- **Taxa:** 38/28 101 (0,14%) com v1 ≠ v2.
- **Padrão por objeto:** **Lasso 17%** (6/35) e GasBomb+StickmanFireball 5,9%, contra 0,11% sem objeto.
- **Agrupado:** cai várias vezes na mesma decisão (1-1 tick 1037: 6 seguidas).
- **Sempre 2 estados:** o 3º valor bate com v1 ou com v2, nunca é novo. O estado vaza entre simulações; o
  suspeito é uma referência do Lasso (alvo/criador) apontando pro ghost anterior. **Não consertado:** mexe na
  cópia de toda simulação.

### 58.3. Teste 5: escada de dificuldade (`out/20261202-170724`, 30 partidas, v4, `no_turn_ui`)

| degrau | maior ganhou | HP maior-menor (mediana) |
|---|---|---|
| Easy × Medium | **9/10** | +1168 |
| Medium × Hard | 4/10 | -85 |
| Hard × Boss | 5/10 | -232 |

- **A escada só existe Easy → Medium.** Medium, Hard e Boss empatam: com a v4, os três batem no mesmo prazo
  de 1500 ms (decisão mediana ~1100-1200 ms), e os ajustes extras de Hard/Boss não cabem.
- Confirma o item "dificuldade sem cortar a visão" do §54.5: Hard/Boss precisam de mais prazo ou de outra
  alavanca.

### 58.4. Testes 3 e 7: reaproveitar os objetos do ghost (build `64-objreuse`)

- **Código (`game.gd`):** `ai_obj_reuse`, `_ai_detach_obj` (desconecta os sinais pro `Game` e tira da
  árvore), `_ai_reset_reused` (limpa pilha, fila e hitbox ativo), `pool` por `obj_name` em `fast_copy_to`.
  A partícula do objeto reaproveitado não é liberada. O `copy_to` vanilla roda por cima (o `init()` sai cedo).
- `AIController._copy_check` aceita `copy_check_mode: "reuse"`. Lote: `obj_reuse`.
- **Teste 7:** fidelidade com **8 jobs** (`out/20261202-172950`), 16/16 ok, sem morrer por RAM.
- **Fidelidade:** 52 978 determinísticas, das quais **52 869 com reuse == vanilla (99,79%)**. Foram 109
  diferentes, concentradas em RobotGrenade 64/8482, MagicMissile 28/3823, GasBombBubble 19/3314 e FlameWave
  18/3142. Diferença pequena (ex.: 53,4 contra 44,3). **Não é 100% fiel: algum campo fora de
  `state_variables` fica velho no objeto reaproveitado.** Suspeitos: hitbox inativo (o `copy_to` só copia o
  ativo) e variável de script que o objeto novo teria no padrão.
- **Velocidade** (`out/20261202-175255`, 4 jobs, 5+5):

  | | cópia ms/sim | objs | o_new | o_copy | decisão med |
  |---|---|---|---|---|---|
  | base | 11,46 | 7,12 | 1,56 | 5,42 | 1046 |
  | reuse | **6,23** | 1,83 | 0,22 | 1,05 | 895 |

  A cópia cai 46%, e o custo de objeto cai 74%.
- **Conclusão:** grande ganho, mas fidelidade de 99,79%. **Não liga por padrão.** Próximo passo: resetar
  todo hitbox (não só o ativo) e caçar o campo velho do RobotGrenade com `copy_check_mode: "reuse"`.

### 58.5. Teste 6: personagem de mod no lote

- **Código pronto (`ModMain.gd`):** se `css.isCustomChar(button.name)`, chama `css.async_loadButtonChar(button)`
  sem thread. Ele mesmo faz o `buffer_select`. Se não carregar, sai com código 3.
- **Não rodado:** todos os personagens de mod estão desligados (`.zip.off`, §49). Espera o ok do usuário pra
  religar um só durante o teste.

**Instalado agora:** `64-objreuse`. Todo o código novo só liga com flag do lote, então o jogo normal fica igual
ao do 62/63c.

## 59. Continuação da bateria (2026-12-02, build 65c-modwait)

**Escada com mais prazo** (`queue_ladder2.json`, `out/20261202-205344`): continua plana.
- Medium 1500 ms x Hard 2500 ms: Hard ganhou 5/10, HP +149 média.
- Hard 2500 ms x Boss 4000 ms: Boss ganhou 4/9 (1 falha), HP -179 média.
- Conclusão: mais prazo não vira força. Acima de ~1,5 s a v4 não acha jogada melhor. Hard/Boss precisam de
  outra alavanca (não prazo). Nada mudado nos padrões.

**Reaproveitamento de objetos, caça ao campo velho** (`_ai_reset_reused` em game.gd):
- Hipótese: var de script fora de `state_variables` (granada: `ticks_left`, `active`, `hitbox_out`) ficava da
  sim anterior. Reset novo: copia os valores iniciais de uma instância nova (fora da árvore) pras vars
  declaradas abaixo de BaseObj/BaseProjectile/ObjectState, no objeto e em cada estado; reexibe nós que o
  `disable()` escondeu.
- 1ª versão (65) gravava `null` nas `onready` (fora da árvore valem null) -> 8 crashes, quase todos com Robot.
  Corrigido pulando null (65b): 16/16 ok, sem crash.
- Fidelidade: 99,73% (42 072 checagens), igual aos 99,79% de antes. A divergência não vem dessas vars.
  Suspeitos que sobram: estado fora de script (sprite/animação, partículas filhas, `chara` nativo, hitbox
  inativa). `obj_reuse` continua desligado por padrão.

**Teste 6, personagem de mod no lote** (Diavolo, `queue_modchar.json`, `out/20261202-221750`):
- 1ª tentativa: 8/8 saíram com código 2 ("personagem nao achado"). Causa: botão de personagem de mod nasce
  frames depois (`CharacterSelect._process` -> `call_deferred("createButtons")`). Fix no `ModMain.gd`: espera
  até 300 frames pelo botão.
- Depois do fix: 4/4 ok. Diavolo ganhou 1/4. Decisão mediana 1056 ms, mas 34,75 ms/sim (vanilla ~11): mod vai
  pelo copy_to vanilla, sem cópia rápida.
- `DiavoloChar.zip` voltou pra `.zip.off` no fim (conferido).

**Instalado agora:** `65c-modwait`. Código novo só liga em modo lote.

## 60. Golpes que a IA não usa + menu congelado no no_turn_ui (2026-12-03, build 66c-menufix)

**Bug achado no caminho (sério):** com `no_turn_ui` (§56) ninguém chama `ActionButtons.activate()` ->
`update_buttons()`, e a visibilidade dos botões (o menu que a IA lê) ficava congelada no 1º turno. Cowboy x
Ninja Easy: 4 menus distintos em 394 decisões, contra 53 com o painel. Fix (`AIController._decide`, só no
lote com `no_turn_ui`): chama `update_buttons(false)` do painel da IA antes de decidir. Custo ~3 ms por
decisão, contra ~280 ms do painel inteiro. Depois do fix: 53 menus, igual à partida com painel.
**Invalida** os resultados com `no_turn_ui` de §56-§59: modo contínuo, "IA não piora sem painel" (testes 1+2),
as duas escadas, o teste do Diavolo e a velocidade do reaproveitamento. A fidelidade do reaproveitamento
compara sims e vale como está. Refazer o que importar.

**Diagnóstico** (`queue_avail_v4.json`, opt `log_avail` grava os botões visíveis por decisão + evento `menu`
uma vez por partida; `out/20261203-050357`, 10 partidas v4 Medium). Três causas:
1. **Agarrão nunca sai:** `Grab` disponível 119-233 vezes por personagem, escolhido 0-3. Daí `ForwardThrow`/
   `BackThrow` nunca aparecem. O dano mora no follow-up (próximo turno), fora do horizonte de 1 jogada da sim.
2. **Golpe que só paga depois (setup):** tiro do Cowboy. Quando disponível, o `Shoot2` é escolhido 4 de 10
   vezes, mas só fica disponível em 10 de 507 decisões, porque precisa sacar a arma antes (`Brandish` 11/283).
   Mesmo padrão em `StickyBomb` (3/322), `ConfusingTouch` (1/320), `Lasso` (5/283), stances.
3. **Super quase nunca:** Robot `Missile` 2/221, Cowboy `TimeSplitter` 0/40, Mutant `JukeCharge` 1/139. O
   `SUPER_MODIFIER = -0.5` por nível é pequeno perto de `DAMAGE_MODIFIER = 1` por ponto de HP, então não
   explica sozinho. Mais provável: o dano do super chega por projétil/efeito depois do fim da sim (mesmo
   problema de horizonte do item 2). Não confirmado.
- `Taunt` e `DefensiveBurst` estão fora por design (`states_to_ignore`). `CounterAttack*` não ficou visível
  nenhuma vez nas 10 partidas.
- Nada mudado no score (regra §49.5).

## 61. Cauda de projétil na simulação (2026-12-03, builds 67/67b)

- Problema (§60 item 2/3): a sim do candidato para quando os dois ficam livres, com o projétil ainda no ar,
  então o dano dele nunca entrava no score.
- Mudança (`_eval_move_v3_body`): se nasceu projétil do evaluee nesta sim (`get_fighter()`, fora dos objetos
  que já existiam antes), segue simulando até `PROJ_TAIL_TICKS` (40) ou o projétil sumir. O dano da cauda
  vale `PROJ_TAIL_WEIGHT` (0,5), porque o oponente fica parado e não desvia. Opção de lote por assento:
  `proj_tail`.
- A/B (v4 Medium, 40 partidas com lados trocados, `out/20261203-063159` + `-064945`):
  - Cauda ganhou 23/40 (p≈0,21), HP +62 média.
  - Por personagem com cauda: Robot 8/8, Wizard 7/8, Cowboy 6/8, Ninja 2/8, Mutant 0/8.
  - Uso de projétil subiu: MagicMissile 18% vs 8%, FlameWave 16% vs 6%, Robot Missile 5,5% vs 1,4%, GunThrow
    13% vs 6%. StickyBomb não mudou.
  - Mutant com cauda espera mais (Continue 32% vs 26%), e o ProjectileGrabGround sai do top. Causa não achada.
  - Custo +22 ms por decisão na mediana. 1 crash sem dump (Ninja x Cowboy); a repetição passou.
- **Default 0 (desligado)** no 67b até o usuário decidir.

## 62. Objetivo "dumb anime fight" + motor show (2026-12-03, build 68b-show-menu)

**Objetivo novo (usuário):** no modo IA x IA o mod é um show, não uma IA esperta. Vale com e sem personagem
de mod. Fluidez e espetáculo vêm antes da taxa de vitória.

**Refação dos testes invalidados pelo menu congelado** (`out/20261203-074041` + `-083017`, 74/74 ok):
- Escada: Easy→Medium 9/10; Medium→Hard 4/10; Hard→Boss 2/10; com prazo maior 4/10 e 4/10. Continua plana.
- Sem painel: 5/10 nas duas variantes, mesmo Continue (22,5%) e mesmas sims. A pausa por turno cai de 91 pra
  39 ms. Conclusão do §58 confirmada.
- Diavolo: 4/4 ok, perdeu as 4.

**Motor show** (`AIController._show_move`, `engine: "show"` no lote; opção `show_mode` no ModOptions, só com
autoplay):
- Sorteio ponderado nos botões visíveis, sem simulação. Peso por tipo: Super 6, Special 4, Attack 3, Movement
  1,5, Defense 0,5.
- Botão raro (visível em <20% das decisões até agora) pesa x3: tiro com arma sacada, arremesso, super.
- Repetir golpe recente pesa menos. Continue só quando não sobra outra opção.
- RNG próprio: o `fighter.randi_range` é estado da partida, e os modos de lançamento vão reproduzir a luta.
- Com show ligado, o painel de golpes não monta (mesmo caminho do `no_turn_ui`, com o fix do §60).
- Lote (`out/20261203-083934`, 10 x 10, 10 jogos ao mesmo tempo):

| | show | Easy (frame) |
|---|---|---|
| kit usado | 56% | 13% |
| tipos | Spc 38, Atk 32, Sup 18, Mov 9, Def 3 | Def 65, Spc 19, Atk 9, Mov 4, Sup 4 |
| Continue | 39% | 20% |
| luta (mediana) | 31,7 s | 19,1 s |
| intervalo entre decisões | 13 ms | 15,5 ms |

- O Continue alto do show é provavelmente golpe forçado no meio de combo (mais agressivo, mais combo).
  Não conferido com `log_avail`. Acerto de golpe não é medido ainda.

**Próximo:** modos de lançamento.
- "Partida completa": calcula a luta escondida, com barra mostrando os golpes escolhidos; Esc alterna a
  barra e o menu de Esc. Termina e toca.
- "Quase completa": começa a tocar com metade da vida calculada e segue calculando.

### 62b. Show com mira (build 69b-show-aim)

Usuário: "ataques aleatórios, não mirados; o mago jogou Geyser pra baixo".
- Causa: o show sorteava também a variante (direção/força), sem simular.
- Agora:
  - Sorteia até `SHOW_K` (5) golpes pelo peso de show.
  - Cada um simula até `SHOW_VARIANTS` (4) miras contra o oponente em Continue e fica com a melhor.
  - Escolha final: sorteio pelo peso de show entre os `SHOW_TOP` (3) de melhor nota.
  - Prazo `SHOW_MS` 400.
- Bug na 1ª versão (69): 20/20 crash na 1ª simulação, porque `ghost_viewport` só era achado no `make_move`.
  Fix: o `_show_move` faz a mesma preparação (`ghost_viewport`, `_sim_record`, `ReplayManager.resimulating`).
- No show a `difficulty` sobe pra no mínimo 2 (horizonte cheio de sim).
- Lote (`out/20261203-094149`, 10/10 ok):
  - Decisão med 206 ms, p90 445, máx 636.
  - Luta 24,6 s (o show sem mira dava 31,7: golpe acerta, luta acaba antes).
  - Kit 48%. Tipos Spc 38, Atk 31, Sup 20, Mov 8, Def 3.
  - Continue 38%, **todo forçado** (921/921 sem outro botão visível).

### §62c modo combo no motor show (build 70-show-combo, 2026-12-03)
- `_show_move`: quando `me.combo_count > 0` (eu combando), peso x2 em Atk/Spc/Sup, x0.4 Mov, x0.1 Def; testa ate 8 candidatos (SHOW_COMBO_K) em vez de 5; se algum conecta (`damage_dealt > 0` no sim), so os que conectam entram no top-3 sorteado.
- Liga/desliga por assento no lote: `show_combo` (padrao true). Evento `decision` ganhou `combo` (combo_count do decisor). Medidor: `tools/analysis/combo_report.py <out>`.
- A/B `out/20261203-144038` (queue_show3, 10+10, jobs 6, 20/20 ok): combo medio 1.69 -> 2.19 hits (+30%), p90 3 -> 4, max 13 x 12; decisoes combando 16% -> 18%; decisao med 215 -> 265 ms; luta 20.0 -> 21.1 s; kit 46% x 44%. Ganho modesto: o combo quebra mais pelo lado de quem apanha (burst/DI) e pelo horizonte do sim do que pela escolha.

## 63. Modo de lancamento Full (build 71-pre-full, 2026-12-03)
- Usuario: show = "cinema porem ativo e nao forcado" (nada de enfraquecer quem apanha); a IA show sera substituida no futuro, nao polir ela. Partir pros modos de lancamento em levas.
- Achado (game.gd vanilla decompilado): `_physics_process` chama `start_playback()` 120 ticks depois do `end_game`; Main._on_playback_requested -> `setup_game` com `ReplayManager.playback` = replay da luta inteira. Modo Full = calcular a luta escondida e acelerada e deixar esse replay ser o show.
- Codigo: game.gd `_ai_precompute_on/_ai_pre_start/_ai_pre_end`, override `start_playback`; `Engine.iterations_per_second` 1200 + vsync off + target_fps 0 durante o calculo, restaurados no start_playback. PreOverlay.gd (CanvasLayer 100): barra = maior % de HP perdido, ultimos 8 golpes, some enquanto o PausePanel (Esc vanilla) esta aberto. Opcao ModOptions `show_precompute`; lote `opts.precompute`. Replay game marca `_ai_is_replay` via meta `ai_pre_replay`.
- Lote `out/20261203-150748` (6 jogos show_combo, jobs 3): 6/6 ok; **replay termina com o mesmo tick/HP da luta calculada em 6/6** (determinismo ok). Carregamento 18-67 s (med ~36 s), replay 14-29 s. Ticks custam ~1 s; o resto e decisao (~170-230 ms x 106-252 decisoes).
- Nao verificado: overlay na tela (lote nao olha) e Esc alternando.
- Proxima leva: "almost full" -- calculo e ~1.3-2.5x mais lento que o replay, entao comecar na metade da vida trava; precisa ou decidir mais rapido no calculo ou comecar mais tarde (estimar pela taxa medida).

## 63b. Modo stream / "almost full" (build 72-pre-stream, 2026-12-03)
- Usuario escolheu "3" (IA mais rapida no calculo + inicio medido) e pediu validar so por lote.
- Arquitetura: ReplayManager e singleton (um `playback`, um `frames`), entao calculo e replay no mesmo processo brigam. Solucao: o jogo visivel grava o match_data (store_var) e abre um 2o processo do jogo (`OS.execute(exe, ["--no-window", "--enemyai-child=<cfg>"])`). O filho usa o boot do lote (ModMain._child_boot: carrega personagem de mod como main._load_replay_chars_and_wait e chama main._on_match_ready com o MESMO match_data), joga show com `show_ms` 100 e grava frames+tick+HP a cada 20 ticks/250 ms (StreamWriter.gd, tmp+rename).
- Visivel (PreStream.gd, filho do Main, sobrevive a troca de Game): o Game ao vivo fica parado (sem AIController, Global.frame_advance). Le o arquivo a cada 0.2 s, mostra a PreOverlay e comeca o replay vanilla (`md.replay = true`, `ReplayManager.playback`, `main._on_match_ready`) quando HP perdido >= 30% e (resto estimado / taxa medida) x 1.6 <= duracao estimada do replay (50 ticks/s). Durante o replay: `game.max_replay_tick = tick seguro` (senao a linha 781 do game.gd desliga o playback), `Global.frame_advance` segura se alcancar (solta so com 90 ticks de folga). Fim: apaga os temporarios no user dir.
- Lote: `opts.precompute = "stream"`; filho grava child_events/child_result no mesmo dir. Opcao ModOptions `show_stream` (junto com show_precompute).
- Resultados: `out/20261203-153341` 6/6 ok, espera 8-15 s (Full: 18-67 s), 1 pausa de 2.1 s em 6 lutas, HP final do replay == filho em 6/6. Diavolo (mod) `out/20261203-153653` 2/2 ok, espera 16-17 s, 0 pausas, HP ok; zip voltou pra .off. Temporarios limpos (conferido).
- Primeira versao (margem 1.3, 15%, sem folga): 17-33 pausas curtas por luta. Anomalia nao reproduzida: 1 tentativa (out/20261203-152535 1-2) so comecou no fim (164 s); a leitura nao tinha log ainda.
- Nao verificado: tela de carregamento/Esc na tela, processo filho fora do lote (aberto pela Steam). OS.kill no filho se o visivel sair antes.

## 63c. Roster completo no modo stream (2026-12-03)
- Vanilla 5x5 `out/20261203-155018` (jobs 3 = 6 processos): **25/25 ok, 0 pausas, HP replay == filho 25/25**, espera med 18.9 s, max 30.1 s (mais que os 8-15 s do §63b por dividir CPU).
- Mods (cada um vs Ninja e Cowboy vs ele) `out/20261203-160112`: nomes dos botoes Diavolo, YOMI CATCH, Undyne, Yharim, Goon, Beast (Remastered), Sans, Chara; Delta (_FuriousEmyDelta) nao gera botao. 14/14 ok fora Goon, HP ok em todos. Pausas: Sans 6 (48 s), Chara 5 (15 s), Undyne 3 (6 s).
- Causa: taxa do filho cai na luta (Sans 35 -> 6 ticks/s; objetos acumulam), a estimativa do inicio promete demais. Fix: `_ahead_ok` com taxa dos ultimos ~2 s vale pro inicio E pra soltar a pausa (so solta quando a conta garante nao alcancar de novo). `out/20261203-161256`: Sans 1 pausa cada (34 s, 59 s), Chara 0, Undyne 0, HP ok.
- Goon crasha antes do match_start **tambem sem stream** (goon_plain): pre-existente, fora do escopo (e um "boneco de treino" do autor do mod AIController).
- Lote: ModMain aceita nome interno (`getCharName(button.name)`) e grava `char_missing` com a lista de botoes no events. Analise: `tools/analysis/stream_report.py <out>`.
- Todos os mods de personagem de volta pra .zip.off (so SoupModOptions ligado, conferido).
- Aberto: personagem lento tipo Sans ainda pausa 30-60 s no meio do show -- alternativa seria detectar e cair pro modo Full, ou mostrar a barra durante a pausa.

## §63d stream: protecao filho morto/travado (build 73-stream-guard, 2026-12-03)
- PreStream: filho morto (OS.is_process_running, existe no 3.5) ou tick parado 10 s (45 s antes do 1o arquivo) -> `_give_up`: mata filho, para de segurar, replay acaba no ultimo tick recebido e o vanilla (game.gd:781) devolve a luta pro vivo; AIControllers do Game do replay terminam a luta. Sem arquivo nenhum: ReplayManager.init + luta ao vivo do tick 0.
- `_exit_tree` (Esc->menu = Global.reload, ou fechar jogo) mata filho + apaga temporarios.
- Opts de teste em lote: `test_kill_child_ms`, `test_quit_ms` + `test_quit_how` (menu|program). Fila: tools/batch/queues/queue_guard.json / queue_guard2.json.
- Lote: kill 5 s (antes do 1o arquivo) -> detecta em 3 ms, luta ao vivo ate o fim; kill 25 s (no meio do show, tick 1011) -> detecta ~1 s, luta termina ao vivo; menu/fechar no meio -> filho morre junto (ultimo tick do filho = tick do quit), 0 processo e 0 temporario sobrando. quit_* aparecem como "crash" no runner (sem result, esperado); retry com procdump fica ~10x mais lento -- usar `--procdump never` nesses testes.
- Taxa do `_ahead_ok` = min(recente ~2 s, media da luta): so recente deu 7/25 vanilla com pausa (4-5 s); com min 3/25 (pausa total 19 s), espera med 26 s (antes 17). 25/25 HP igual, 0 stream_dead falso.

## §64 bonus de armar ataque (builds 74-74c, 2026-12-03)
- Pedido do usuario: focar nos golpes nao usados (§60) com regra de "bonus ao armar". Nao existia regra de dano possivel x seguranca (so os riscos PUNISH/APPROACH/WALL_PIN).
- `_eval_move_v3_body`: SETUP_BONUS_WEIGHT 0.3 x dano do melhor golpe que o lutador alcanca no tick em que fica livre (cancel do estado atual, regra do ActionButtons.update_buttons) e que NAO esta nas categorias Grounded/Aerial. GRAB_HOLD_WEIGHT 0.8 x `_grab_damage` se o oponente termina em "Grabbed" (na pratica so Lasso; Grab comum arremessa direto e o dano ja entra no sim). Golpe sem hitbox (tiro) = SETUP_PROJ_DAMAGE 60. Fora: super, combo_only, candidato de movimento (tipo 0). Fase 1: golpe que abre categoria nova (`_opens_setup`) nao e cortado pelo filtro de alcance. Opts de lote por assento `setup_bonus`, `grab_hold`; evento decision ganhou `setup` {acao: [ganho, grab, golpe liberado]}; opt `dump_cats` grava categorias do lutador.
- Falsos positivos da 1a versao (is_usable oscila por projetil/combo/pulos) -> base = so pertencer a Grounded/Aerial.
- **Lista negra do lote tinha `SwordGuy|Brandish`** desde o build 69 (crash na 1a sim de qualquer golpe, §62b, culpa errada). Todo lote depois disso nunca simulava Brandish. Removido de tools/batch/out/blacklist.json.
- A/B v4 Medium 40 partidas lados trocados (`tools/batch/queues/queue_setup.json`, relatorio `analysis/setup_report.py`):
  - 74b (`out/20261203-194124`): regra 21x19, HP +78. Brandish 82/369 vs 21/511, Shoot2+ShootDodge2 24/81 vs 3/21, Lasso 17 vs 8. Robot 8/8, Wizard 6/8, Ninja 3/8, Cowboy 3/8, Mutant 1/8 (-569; dash virou 133 escolhas via ForwardDashFollowup).
  - 74c sem bonus pra movimento (`out/20261203-201318`): regra 18x21, HP -74. Brandish 92 vs 28, Shoot2 20 vs 4. Robot 6/8 +496, Wizard 5/7 +347, Cowboy 4/8 +118, Ninja 3/8 -366, Mutant 0/8 -912. Mutant ruim sem causa achada (mesmo padrao do §61 cauda de projetil).
- Grab comum segue raro (9/1607): nao e horizonte, e alcance/risco. Aberto.
- Estado: 74c instalado, regra LIGADA por padrao. Decisao pendente do usuario.

## §64b regra de armar: lote grande (build 74c, 2026-12-04)
- Lote `out/20261203-214345` (200 ok, 3 crash sem culpado e refeitos) + `out/20261203-201318`. Analise: `tools/analysis/setup_big.py`.
- Mesma config e mesmo confronto dao vencedores diferentes (0/39 pares iguais): 40 partidas nao separam efeito de ruido.
- A/B (n=159): com regra vence 47% [39-55], HP -77 +-121. **Sem efeito mensuravel na forca.**
- Mutant 0/32 com regra e 1/31 sem: a Mutant e fraca nessa IA, nao e efeito da regra (leitura do §64 estava errada).
  Por personagem, vitoria com x sem regra: Cowboy 53/66%, Ninja 38/55%, Robot 81/74%, Wizard 65/66%.
- A/A n=40 cada, sem x com regra: duracao 1373/1421 ticks, golpes distintos 33.0/32.9, entropia 4.34/4.36,
  Continue 24/23%, golpes de armar 6.3/9.0%. A regra so aumenta golpe de armar; variedade nao muda.

## §65 Mutant: juke completo (builds 74d-75d, 2026-12-04)
- Pred x real (`out/20261204-051702`, `analysis/pred_real.py`): todos superestimam dano dado ~2x; Mutant preve 19/decisao (outros 29-45) e toma ~2x mais.
- Auditoria painel extra (`tools/dump/extra_audit.py`): vanilla usa 7/32 chaves de get_extra; mods idem. Alarme por lote: campo `ex` no decision + `analysis/extra_report.py`.
- Juke: `_juke_options` = todas as direcoes do MutantExtra (custo 1/2/3 pips), custo `JUKE_PIP_VALUE*(1-pips/6)`. Opts de lote `juke_dirs` (1 = antigo), `juke_force` (1/-1).
  - 75: so fase 2 -> juke 22/2832, sem efeito. Mutant fica em 6 pips 70-83% das decisoes.
  - 75b: juke na triagem (fase 1) com bug (nota de juke reaproveitada sem juke) -> pior (1035 x 840 HP oponente).
  - 75c fix (juke viaja fase1->fase2->matriz v4): juke 4.3%, HP oponente 945 x 862 antigo. Sem ganho.
  - 75d teto (parcial 27 partidas, parado cedo): forcado 993 x proibido 928. **Juke nao e o gargalo da Mutant.**
- Proximo suspeito: defesa (toma 2x dano) / Continue 29%.
- §65d defesa (2026-12-04): Mutant toma +10% por design (`damage_taken_modifier 1.1`, Mutant.tscn), gravidade 0.65 -> combo sofrido 61 HP x 32-35 dos outros. IA: defesa 4.3% (Ninja 19.9%), ataque punido 16% (outros 9-14%), reacao em combo igual aos outros.
  Opt de lote `w` (qualquer SCORE_CONFIG_VARS por assento, build 75e). Teste DAMAGE_WEIGHT_TAKEN 4 (x2) so na Mutant, 16 partidas `out/20261204-092047`: cautelosa 1041 x 684 HP oponente, morre mais rapido. **Peso de cautela piora.**
- §65e crua x v4 (`out/20261204-093632`, 24 partidas, oponentes v4): Mutant crua 2/8, HP oponente 396; Mutant v4 1/8, 519. Controle Robot crua 4/8 (v4 ~71%).
  **A v4 nao ajuda a Mutant (talvez atrapalhe).** v4 escolhe GasBomb 6.1% (previsto 0 dado/0 tomado), ProjectileGrabGround 6.2% (real 11/uso), CausticSpike; crua escolhe Swipe/AirSwipe/ForwardDashFollowup (26-43 real/uso).
  Hipotese: a v4 prefere jogada de risco zero mesmo sem progresso; ruim pra personagem fragil de pressao.
- §65f build 76-mutant-crua: Mutant usa IA crua por padrao (`_char_engine_override` na 1a decisao, por `filename` contem /mutant/; vale autoplay e 1v1). Lote mantem motor pedido com seat opt `keep_engine`. Smoke 4 partidas `out/20261204-101526`: escolhas viraram as da crua (Swipe, ForwardDashFollowup, sem GasBomb). Atalho: tirar quando a v4 souber pressionar (hipotese risco-zero, §65e).
- §65g (2026-12-04): **revertido** o atalho do §65f. Regra do usuario: nada de IA/motor por personagem; a IA tem que ser generalizada pra qualquer personagem e situacao (vanilla e mod). Build 76b-no-char-ai.
- §66 v4 conservadora (build 76c-log-v4, seat opt `log_v4` grava cardapio/matriz/mix no decision). 4 partidas Mutant `out/20261204-103200`: 254 pure / 172 mixed.
  Celula -999999 (morrer na sim) aparece em 20/172 mixed, mas so mudaria 2 escolhas -> nao e a causa.
  Causa geral: equilibrio = minimax; linha "segura" sem dano ([13,13,13], GasBomb) vence ataque com 1 coluna ruim ([30,-117,-117]). Afeta qualquer personagem; Mutant (fragil, golpes de risco) sofre mais, Robot ganha. Historico v4 x v3: 7x3 (§40-43, build 51, poucas partidas).
- §66b v4 x v3 roster (`out/20261204-110935`, 24 partidas, 8 jogos): **v4 vence 83% [68-98], HP +617**. Por personagem com v4: Wizard 5/5, Robot 4/4, Cowboy 4/5, Ninja 4/5, Mutant 3/5. O equilibrio conservador ajuda no geral -- nao mexer. (crua x v4 na Mutant do §65e era 2/8 x 1/8: ruido.) Proximo: leitor generico do painel extra.

## §67 tabela de golpes usados/nao usados + leitor generico do painel (2026-12-04)
- Juke diag (build 77, `out/20261204-121808`, 148 testes): juke adianta acerto 11x (2.7 ticks), faz errar 39x (AirGrab/TwistAttack: IS_GRAB anda 25%), so acerta com juke 5x. Iniciativa ok 140/151. Sim fiel; juke raramente muda o resultado vs resposta prevista.
- Vanilla (v4 Medium, `out/20261203-214345`, analise em scratchpad/usage_vanilla.json): nunca usados = Taunt (sem efeito), DefensiveBurst (regra fixa state_specific_modifiers: positivo*0, negativo -999999), OffensiveBurst ~1%, CounterAttack* (opcao brace_enabled desligada na partida), throws (so depois de Grab conectar). Raros <1% quando disponiveis: Grab/BiteGrab/Sweep (so vence defesa; sim testa contra resposta mais provavel), Roll/SpotDodge/DashBackward, normais dominados (Stomp, GroundedPunch, SlideKick).
- Mods (`out/20261204-122633`, 28/28 ok, v4 Medium): usados/menu -- Beast(Rem) 48/66, Chara 49/113, Diavolo 49/73, Sans 28/46, Undyne 42/64, Yharim 47/72. YOMI CATCH = menu so "DEBUG" (personagem nao joga de verdade).
  Padrao nos mods: Super (Sup) quase todo sem uso (Chara 16/23, Yharim 10/18, Undyne 6/9, Diavolo 6/12); golpes de invocar/projetil/setup disponiveis centenas de vezes e nunca escolhidos (Diavolo *Command, Sans BoneStream 478, Undyne SetSpears 268/YellowSpearThrow, Yharim YShoot); alguns aereos nunca (Undyne UpwardsStabAir 295, Yharim YSlap/YUGroundAirKick 216).
- Build 78-panel-generic: `_panel_variants` le o painel extra de qualquer personagem (update_selected_move + toggles + 8Way sem sinal), `_try_panel_variants` (fase 2, ate PANEL_VARIANTS_MAX=6), fase 1 testa 1 variante sorteada; substitui o juke a mao. Opt lote `panel_max`. Smoke 11 personagens: usado gun_cancel (Cowboy), armor_enabled (Robot), hover (Wizard), juke (Mutant). 3 crashes (Robot "invalid digit"/vec_mul Nil): variante com valor nulo. 78b: trava de tipo (`_pv_same_shape`/`_pv_numeric`).
- §67b A/B leitor do painel (78c, `out/20261204-134853`, 20 ok): com painel 50% [28-72], HP -32 +-332 -> sem efeito na forca; fica ligado (mais kit usado, sem piora). Uso: Mutant juke 11, Wizard hover 6, Cowboy gun_cancel 7, Robot armor 3, Chara preload/attack_1/2.
- §67c motivo por botao (opt `log_p1`, campo `p1` no decision: "corte" = filtro inicial, "alcance", [balde, nota]):
  - Taunt/DefensiveBurst: `states_to_ignore` fixo (AIController.gd:75) -> nunca entram.
  - Projetil/invocacao/armadilha (Sans BoneStream -114, Undyne SetSpears/YellowSpearThrow/DoubleSpearSpawn, Diavolo *Command, Chara Save/Genocide/OnesTrueShadow, Yharim YCharge/YInstall): balde "movement" (estado sem dano proprio) com nota <= 0 -- dano chega depois do horizonte / vem de outro objeto. Correcao generica candidata = cauda de projetil (§61, PROJ_TAIL_TICKS, desligada).
  - Ataques com nota negativa (Undyne UpwardsStabAir -37, Chara Gouge/Ravenous/Sunderance): a sim diz que apanham -- escolha coerente.
  - Ataques com nota 0 (Diavolo KCAirComet, Yharim YUGroundAirKick): nao acertam na sim.
- §67d (2026-12-04) lote cauda+dificuldade (`out/20261204-143610`, build 78d) **morto pelo Claude Code por pouca memoria** com 11/32 (so cauda). Parcial cauda 55% [25-84] n=11, HP -157 +-407 (inconclusivo). Notas dos golpes de projetil/invocacao sobem com cauda (YInstall -202 -> -2, BoneStream -113 -> -93, SetSpears -16 -> -8, PunchCommand -16 -> -9) mas seguem <= 0. Dificuldade Hard K5 x Medium K3: nao rodou. Mods de personagem de volta pra .zip.off. Fila pronta: tools/batch/queues/queue_tail_dif.json.

- §67e (2026-12-04) **Cauda de projetil fechada: fica OFF.** Relancado com jobs 6 (`out/20261204-161548`, parado em 14 quando decidiu). Somado a §67d: com cauda 48% [28-68] n=25, HP -249 +-269. Uso de golpes de projetil/invocacao (BoneZone, KCRock, Brandish, GunThrow, Fireball...) 217 com cauda x 240 sem: nao aumenta. Golpe de setup nao e escolhido porque a eval de 1 turno nao ve o retorno, e somar cauda de dano nao muda isso.
  **Dificuldade Hard K5 x Medium K3** (`out/20261204-163627`, 10/10 ok): Hard 5/10. Na maioria dos pares o mesmo personagem venceu dos dois lados; quem decide e o personagem. Escada continua plana acima de Medium (bate com §58). Mais menu (K) nao ajuda.
  Mods de personagem de volta pra .zip.off. Fila so de dificuldade: tools/batch/queues/queue_dif.json.

- §68 (2026-12-04) **Custo de recurso generico (build 79-res-cost, opcao RES_COST, padrao 0).** Desconta do eval meter/burst gasto (liquido), lido de supers_available/super_meter/bursts_available/burst_meter do fighter simulado; ligado tambem tira a supressao fixa por nome dos bursts (state_specific_modifiers: positivo x0, negativo -999999 -- causa do OffensiveBurst 0 escolhas com 100-177 disponiveis em todo personagem). A/B RES_COST 1 (METER_BAR_COST 20, BURST_COST 40), `out/20261204-185858` 16/16 ok: **19% [0-38], HP -250 +-342 -- pior.** Usou menos super/burst (158 x 221), OffensiveBurst seguiu 0. IA ja gasta pouco; cobrar recurso piora. RES_COST fica 0. Proximo: RES_COST 0.01 = so tirar a supressao dos bursts.
- §68b (2026-12-04) RES_COST 0.01 (= so tira a supressao fixa dos bursts, custo ~0), `out/20261204-192153` 16/16 ok: **56% [32-81], HP +11 +-315 -- neutro.** Burst escolhido 16 x 8, mas OffensiveBurst seguiu 0 mesmo solto: o eval real dele ja e baixo (nao era so a supressao). Padrao fica RES_COST 0. Mods de volta pra .zip.off.
- §69 (2026-12-04) **Modelagem do oponente na v4 (build 80-exploit, opcao V4_EXPLOIT, padrao 0).** Mista final = (1-a)*equilibrio + a*melhor resposta a frequencia REAL com que o oponente escolheu cada coluna do cardapio previsto (game.get_action_history, janela 20; minimo 3 amostras). Generico, sem nome. A/B V4_EXPLOIT 0.5, `out/20261204-202712` 16/16 ok (+1 crash Ninja x Cowboy sem culpado, refeito): **50% [26-74], HP +24 +-360 -- neutro.** Grab/throw 83 x 68 (pouco). Fica 0.
  **Balanco §67e-§69:** cauda, dificuldade K5, custo de recurso, bursts soltos e exploit -- todos neutros ou piores. Forca da v4 esta num plato; o resultado e decidido pelo personagem. Proximas alavancas teriam que mudar o horizonte (2 turnos) ou a previsao.
- §70 (2026-12-04) **Diagnostico pelo mais fraco (meta: forca maxima por personagem).** Todos os lotes de hoje, previsto (`pred` = media dos sims da acao escolhida) x real ate a proxima decisao propria, fora combo/Continue: a sim **superestima o dano dado em todo personagem** (real/previsto: Diavolo 0,30, Mutant 0,37, Ninja 0,43, Cowboy 0,44, Wizard 0,47, Robot 0,51) e **subestima o tomado** (~1,3x). Mutant: GasBomb previsto perde 0,9 real 11,2; CausticSpike 1,9 x 21,4; ParryHigh 0 x 9. Os mais fracos tem o pior erro. Mutant: especiais 21% das decisoes, saldo -7,3/decisao (Ninja +13,8); Continue (preso) -22/decisao.
  Correcao generica: calibracao online por acao (opcao CALIB, build 81-calib, padrao 0) -- razao real/previsto do dado e desvio do tomado, por acao com prior do pool geral, decaimento 0,9; aplicada so nas avaliacoes da propria IA; _sim_record segue cru. Lote A/B CALIB 1 rodando (queue_calib.json).
- §70b (2026-12-04) A/B CALIB 1 (`out/20261204-210150`, 16 ok + 1 crash Undyne x Cowboy sem culpado, refeito): **com CALIB 50% [26-74], HP -155 +-377 -- neutro.** Padrao fica CALIB 0. Proximo: separar o erro previsto x real em "golpe real do oponente fora do cardapio previsto" x "dentro do cardapio e errou mesmo assim".
- §70c (2026-12-04) **Origem do erro previsto x real** (build 82-cell-log: `v4.cell` = previsto por golpe do oponente; `analysis/menu_miss.py`). Lote `out/20261204-214155` (10 vanilla): oponente fora do cardapio previsto em 34% das decisoes (real/prev 0,31, tomado 1,5x). Dentro do cardapio, celula exata: real/prev 0,59 -- a sim erra mesmo acertando o palpite. Maior parte em oponente=Continue (32,9 x 17,4) e WhiffInstantCancel (31,2 x 0,0, n=58).
  Rastreio WIC (82b, `out/20261204-215550`): o fantasma entra no WIC normal e fica livre no tick 2; o problema e geral: **quando o oponente fica livre antes do meu acerto, a sim o deixa parado em Wait** ate meu golpe acabar. No jogo real ele ganha turno (game.gd 1452-1482) e bloqueia/foge.
  82c (`out/20261204-220020`, 10 ok, `cell[2]` = dano com 1o acerto depois de opponent_ready_tick): celulas com >50% de dano tardio: previsto 93,8, real 1,0 (n=71). Acerto cedo: real/prev 0,78. Tirando o tardio, razao total 0,53 -> 0,80 (~35% do dano previsto era fantasma).
- §70d build 83-late-hit-w: opcao `LATE_HIT_WEIGHT` (padrao 1 = antes) multiplica damage_dealt do eval quando first_hit > opponent_ready_tick; _sim_record segue cru. A/B LATE_HIT_WEIGHT 0, 2 etapas x 16 vanilla (`tools/batch/queues/queue_late.json`, `out/20261204-221231` 10/16 + `out/20261204-222824` 7/16, 32/32 ok): **53% [36-70], HP +77 +-266 -- neutro.** Corrigir a previsao (35% do dano previsto era fantasma) nao muda a forca. Padrao fica LATE_HIT_WEIGHT 1. Por personagem com a opcao: Ninja 5/6, Wizard 5/6, Robot 6/8, Cowboy 1/6, Mutant 0/6 (= forca do personagem).
- §70e (2026-12-05) sondagem dos 3 caminhos (dados existentes): (1) cardapio previsto cobre 67% do golpe real; +historico 3 mais usados = 69%; o proprio oponente v4 joga fora do PROPRIO cardapio 41% -> pouco a ganhar. (2) defesa nos turnos livres: Cowboy 1%, Mutant 3% x Ninja 16%, Robot 20%, Wizard 14%; Cowboy/Mutant 4/20 e 1/20 vitorias. (3) vanilla: decisao p50 1,2 s, max 1,9 s, nada >3 s -- fluidez ok (pausas so nos mods em stream).
- §71 (2026-12-05) **Por que Cowboy/Mutant nao defendem** (log_p1, `out/20261205-033117`): ParryHigh nem esta visivel em 85% dos turnos livres do Cowboy (22/145; Ninja 212/255). Eles decidem no meio da cadeia dos proprios golpes (depois de Dash1k, AirDash1k, Brandish, GasBomb, Continue): a janela de cancel so oferece ataques. Quando a defesa esta visivel, entra no cardapio e e escolhida normal.
  Hipotese: a sim conta "livre" no tick de cancel mesmo sem defesa usavel -> vantagem de frames otimista pra golpe que prende em cadeia. Build 84-def-lock: opcao `DEF_LOCK_WEIGHT` (padrao 0) desconta da vantagem de frames os ticks restantes do estado quando ele nao cancela pra nenhuma defesa usavel (`_def_lock_ticks`, generico pelas listas de cancel). A/B peso 1 (`out/20261205-034003`, 16 ok): 44% [19-68], HP +122 +-365, e defesa do Cowboy nao mudou (2%). Diagnostico de quanto a trava dispara (84b, campo `v4.dl`) rodando.
  84b diag (`out/20261205-035459`): a trava dispara em 0,2% dos sims (~1 tick) -- hipotese errada. Os estados sem parry na decisao real (Dash, Brandish, 1000Cuts, AirDash2) sao `busy_interrupt`: o OPONENTE ficou livre primeiro e o Cowboy ainda estava no meio do golpe (game.gd 1452). Ja entra como vantagem de frames negativa. DEF_LOCK_WEIGHT fica 0 (opcao mantida, inofensiva).
- §72 (2026-12-05) build 85-opp-punish: opcao `OPP_PUNISH` (padrao 0). Na sim, quando o oponente fica livre e eu ainda estou preso (nao interruptible_on_opponent_turn), enfileira pra ele (`queued_action`, aplicado no tick_before do vanilla) o golpe de maior dano de `_punish_table_for` que alcanca (dist x) e sai dentro dos ticks restantes do meu estado, se cancelavel/usavel no estado dele na sim (`_ghost_can_use`). Smoke `out/20261205-040121` 2/2 ok, injeta em 4,5% dos sims. A/B 16 vanilla (`queue_op.json`) rodando.
  A/B OPP_PUNISH 1 (`out/20261205-040601`, 16 ok + 1 crash sem culpado Cowboy x Wizard no meio da partida, refeito): **50% [26-74], HP +14 +-401 -- neutro**; defesa/Continue nao mudam.
- §72b combinado LATE_HIT_WEIGHT 0 + OPP_PUNISH 1 ("sim realista"), 48 partidas (`queue_real.json`, `out/20261205-042502`, 48/48 ok): **52% [38-66], HP -2 +-221 -- neutro.** Distancia de distribuicao de golpes com x sem 0,15-0,21 = ruido de metades do proprio sem (0,14-0,22): as opcoes de realismo da sim quase nao mudam escolhas (mexem em 4-6% dos sims). Padroes ficam LATE_HIT_WEIGHT 1, OPP_PUNISH 0.
- §73 (2026-12-05) forca do personagem por motor: crua x crua e v3 x v3, 6 confrontos fraco x forte lados trocados (`queue_engines.json`, `out/20261205-050519`, 24/24 ok). Vitorias contra Ninja/Robot/Wizard no mesmo motor: **Cowboy crua 3/6, v3 5/6, v4 ~20% (4/20 + 3/9)**; **Mutant crua 3/6, v3 0/6, v4 ~5%**. Amostra pequena, mas o Cowboy fraco parece ser da v4 (na v3 vence), e a Mutant e fraca em v3 e v4 (crua empata). Proximo passo sugerido: comparar escolhas do Cowboy v3 x v4 nos mesmos confrontos (o que a v3 faz que a v4 nao). Testes parados a pedido do usuario em 2026-12-05.

## §74 Resumo da sessao 2026-12-04/05 (§70b-§73)

**Pergunta da sessao:** por que a forca da v4 esta num plato e o personagem decide a partida.

**Achados (em ordem de importancia):**
1. **Cowboy fraco parece ser defeito da v4, nao do personagem** (§73, amostra pequena): mesmo confronto, mesmo motor dos dois lados, Cowboy vence crua 3/6, **v3 5/6**, v4 ~20%. Mutant: crua 3/6, v3 0/6, v4 ~5% (fraca em v3/v4).
2. **~35% do dano que a sim preve e fantasma** (§70c): quando o oponente fica livre antes do meu acerto, a sim o deixa parado em `Wait`; no jogo real ele ganha turno (game.gd 1452-1482) e bloqueia/foge. Celulas com >50% de dano tardio: previsto 93,8, real 1,0. Tirando o tardio, real/previsto sobe de 0,53 pra 0,80.
3. **Oponente fora do cardapio previsto em 34% das decisoes** (tomado 1,5x o previsto). Pouco a ganhar: cardapio + historico cobre 69% (de 67%); o proprio oponente v4 joga fora do proprio cardapio 41%.
4. **Cowboy/Mutant quase nao defendem** (1-3% x 14-20%) porque decidem no meio dos proprios golpes (`busy_interrupt`: oponente ficou livre primeiro) -- a janela so oferece cancels de ataque, Parry nem aparece (Cowboy 85% dos turnos livres). Quando a defesa aparece, e escolhida normal.
5. **Fluidez vanilla ok:** decisao p50 1,2 s, max 1,9 s.

**A/Bs (todos neutros; nao repetir sem ideia nova):**
| Opcao (padrao) | Lote | Resultado |
|---|---|---|
| `CALIB 1` (0) | `out/20261204-210150` | 50% [26-74], 16 |
| `LATE_HIT_WEIGHT 0` (1) | `out/20261204-221231` + `-222824` | 53% [36-70], 32 |
| `DEF_LOCK_WEIGHT 1` (0) | `out/20261205-034003` | 44% [19-68], 16; trava dispara em 0,2% dos sims |
| `OPP_PUNISH 1` (0) | `out/20261205-040601` | 50% [26-74], 16 |
| `LATE_HIT 0 + OPP_PUNISH 1` | `out/20261205-042502` | 52% [38-66], 48 |
Motivo provavel: essas correcoes mexem em 4-6% dos sims; distribuicao de golpes com x sem (0,15-0,21) = ruido entre metades do proprio "sem" (0,14-0,22). Melhorar a precisao da sim nao muda a escolha.

**Codigo novo (AIController.gd, tudo desligado por padrao, build instalado 85-opp-punish):**
- `_cells_for` + campos de log em `log_v4`: `v4.cell` {golpe oponente: [dado, tomado, dado tardio]}, `v4.wic`, `v4.dl`, `v4.op`, `v4.st` (estado na decisao).
- `_sim_record` ganhou `ordy` (tick em que o oponente fica livre).
- `LATE_HIT_WEIGHT`, `DEF_LOCK_WEIGHT` (`_def_lock_ticks`), `OPP_PUNISH` (`_ghost_can_use`, `_sim_punish_pick`, `_punish_table_for` guarda `button`). Todos em SCORE_CONFIG_VARS (lote: seat opt `w`).

**Ferramentas novas (tools/batch/analysis):** `menu_miss.py` (erro previsto x real por dentro/fora do cardapio + celula), `ab_report.py` (A/B lado trocado somando lotes + defesa%/Continue% por personagem). Filas: `queue_cell`, `queue_def`, `queue_dl`, `queue_late`, `queue_deflock`, `queue_op`, `queue_real`, `queue_engines`.

**Crashes:** 3 sem culpado em ~190 partidas (Undyne x Cowboy no inicio; Cowboy x Wizard no meio, build 85) -- mesmo padrao esporadico de antes, refeitos pelo rodador.

**Proximo passo sugerido:** comparar escolhas do Cowboy v3 x v4 nos mesmos confrontos (`out/20261205-050519` tem v3; lotes v4 do dia tem o resto): o que a v3 escolhe que a v4 nao (ou o equilibrio da v4 corta). Confirmar antes com mais partidas v3 x v3 (6 e pouco).

## §75 Cowboy v3 x v4, mais partidas (2026-12-05 noite)
- Lote `out/20261205-223944` (`queue_cb34.json`, 24 ok + 1 crash refeito): Cowboy x Ninja/Robot/Wizard, lados trocados, mesmo motor nos 2 assentos. **v3 4/12, v4 3/12.** Somado a §73: **v3 9/18 = 50%** (o 5/6 era sorte), crua 3/6, **v4 ~10/41 = 24%**.
- Escolhas sem Continue (`analysis/char_engine_compare.py <Personagem> <out...>`): v3 Brandish 18%, Shoot2 9%, WhiffInstantCancel 9%; v4 Brandish 12%, AirDash2 8%, Dash 5%, Shoot2 5%. v3 escolhe Continue 64-73% dos turnos livres x v4 32%. Defesa igual (~3%).
- Ressalva: v4 x v4 tambem fortalece o oponente; nao separa "v4 ruim pro Cowboy" de "v4 boa pro Ninja/Robot/Wizard". Lote cruzado (Cowboy v4 x oponente v3 e vice-versa, `queue_cbx.json`) **parado a pedido do usuario** com 0 partidas (`out/20261205-231255` vazio). Desnecessario: §66b ja tem Cowboy v4 x v3 = 4/5.

## §76 Plano de forca (2026-12-05 noite)
- Plano completo em `docs/PLANO_FORCA_2026-12-05.md` (erros consolidados, o que ja tentamos, o que outros fizeram, fases).
- **Corrige o item 1 do §74:** nao e "v4 ruim de Cowboy". v4 vence v3 83% (§66b, Cowboy-v4 4/5); a v4 **amplia o desnivel** entre personagens (Cowboy v4xv4 24%, v3xv3 50%). E a v4 **empata com a crua** (10x10, §51): nenhum motor passou a crua de forma medida.
- Valor atrasado (`analysis/delayed_value.py out/2026*`, 1320 v4xv4): saldo de HP no turno da escolha x media por turno nos 3 seguintes -- Wizard +12,7/+9,5, Robot +9,7/+5,9, Ninja +6,6/+4,1, **Cowboy +6,7/+2,5**, Mutant +0,1/**-4,9**, Diavolo +0,5/-4,7. A forca acompanha o que acontece depois do horizonte de 1 turno (observacional, com vies de situacao).
- Metodo: DP do HP final 798/partida; n=16 so ve efeito >~25 pontos. "Neutro" dos §61-§72 = "nao e enorme".

## §77 Fase 1 + log de estado: build 86-vclock-sv (2026-12-05 noite)
Usuario escolheu a opcao A do plano (`docs/PLANO_FORCA_2026-12-05.md`): Fase 1 (medir certo) + log de estado da Fase 3 no mesmo build, coleta de noite.
- **Relogio virtual** (opt de lote `vclock`): os 10 testes de prazo da decisao (fase 1, fase 2, painel, matriz da v4, fatias do cardapio) usam `_clock_ms()` = sims x `VCLOCK_SIM_MS` (20) + ticks de ghost x `VCLOCK_TICK_MS` (1). Calibrado nos logs: decisao presa no prazo usa as MESMAS ~24 sims da livre, so que cada sim custa 2x (carga de 4 jogos); custo virtual ~ maquina livre. `_pv_rng` (unico RNG da decisao fora do RNG da luta) ganha semente da partida + assento.
- **Semente fixa** (`seed` na fila): override de `start_game` no game.gd grava `match_data.seed` (mesmo Dictionary do Main; ghost e replay leem dele).
- **Prova:** mesma fila 2x (`out/20261205-234303` x `-234808`, Cowboy x Ninja e Robot x Wizard): **2/2 lutas identicas** (vencedor, tick, HP). Teto virtual atingido em 10-16% das decisoes (antes ~27% com carga real), sims med 28.
- **Log novo no evento decision:** `mh` (assinatura do menu), `vms` (tempo virtual gasto), `sv` (opt `log_sv`: por lutador hp, mhp, res [barra, burst], x, y, no chao, parede, estado e tipo, livre, busy_interrupt, hit_cancel, combo, feints, menu = botoes visiveis por tipo [mov, atk, spc, sup, def], objetos vivos e o mais perto do oponente). Evento `cfg` por assento = config EFETIVA (motor, dificuldade, prazo, vclock, semente, pesos).
- **Rodador:** resumo gravado a cada partida (lote parado deixa resumo); imprime a lista negra no inicio; `check_events` confere cfg efetiva x pedida, menu congelado (<=3 assinaturas em >=30 decisoes) e `vhit`; fila com `pair`/`holder` + bloco `sprt` = GSPRT por pares (p0 0.5, p1 0.6, alpha/beta 0.05, min 10 pares) que para de abrir partidas quando decide. Testes em `tools/tests/test_run_batch.py`.
- **Ferramentas:** `tools/batch/make_queue.py collect|ab` (fila pareada com vclock/log_sv/no_turn_ui; ab sem --opt = A/A), `analysis/aa_check.py A B` (mesma fila 2x: iguais + 1a decisao diferente).
- **Tabela de poder** (DP do HP final 798/partida; vitoria vs 50%, alfa 5% bicaudal, poder 80%; partidas soltas, sem pareamento): 20 pontos ~47, 15 ~85, 10 ~194; HP 300 ~55, 200 ~125, 100 ~500. Com o pareamento reproduzivel, par sem efeito vale 0.5 exato, entao o necessario cai (quanto, medir).

## §78 Coleta 86 parada pela RAM + Fase 3.3 (2026-12-06)
- Coleta `queue_collect86.json` (400, 4 jobs) morta pelo Claude Code por pouca memoria em **114/400** (`tools/batch/out/20261206-001456`; 0 falhas; sementes 2000-2003 completas, 2004 com 14/25). RAM livre depois, sem jogo aberto: 3,9 de 23,9 GB (squalr 4,1 GB + Snapshot! 3,4 GB abertos). Nao reiniciada: precisa pedido do usuario. Restam 286.
- Fase 3.3 (`tools/analysis/value_fit.py`, 114 partidas, 23.408 decisoes; GroupKFold por partida; controle = personagem de cada lado em one-hot; LOCO = personagem fora do treino nos 2 lados). Valores na ordem base (saldo HP + tick) / base + identidade / completo / completo + identidade:
  - alvo vitoria, log-loss (menor melhor): linear 0.550 / 0.495 / 0.535 / 0.502; GBM 0.562 / 0.524 / 0.529 / 0.516. LOCO misto (Ninja e Robot pioram).
  - alvo saldo de HP daqui a 3 decisoes, R2 (maior melhor): linear 0.005 / 0.020 / 0.103 / 0.108; GBM 0.014 / 0.046 / 0.137 / 0.150. LOCO: nos 5 personagens base ~0 -> completo 0.086-0.107 (linear) e 0.089-0.132 (GBM).
  - horizonte (completo, linear/GBM): k=1 0.104/0.163, k=3 0.103/0.136, k=6 0.089/0.121; base ~0 em todos.
  - estados neutros (os 2 livres, combo 0; 66% das decisoes; mesma variancia do alvo): completo so 0.028 (linear) / 0.060 (GBM). O grosso do sinal esta nos estados com alguem preso ou em combo, que a avaliacao manual ja pontua em parte.
- **Decisao pelo criterio de corte:** Texel (alvo vitoria) REPROVA: o ganho sobre a base some com o controle de identidade (contagem de menu = impressao digital do personagem). Alternativa TD (saldo de HP daqui a k decisoes) PASSA: estado generico explica 10-16% contra ~1% da base, e vale em todo personagem fora do treino. Fase 3 segue com alvo saldo. Ressalva: R2 modesto, pequeno no neutro; so Fase 2 + SPRT dizem se muda decisao pra melhor.
- Proximo (aguarda usuario): 3.4 integrar V (alvo saldo, k 1-3; linear trivial em GDScript, GBM exportavel como arvores), `VALUE_W` padrao 0, depois Fase 2 + SPRT. Coleta restante opcional (mais dado pro GBM; mods pro LOCO).

## §79 Fase 3.4: valor aprendido ligado na IA, build 87-value (2026-12-06)
Usuario escolheu a opcao A (integrar V ja, com as 114 partidas do §78).
- **Modelo:** GBR classico (200 arvores, profundidade 3, lr 0.05, folha >= 20) no alvo saldo de HP daqui a 3 decisoes, com 37 features que a IA calcula no ghost: por lutador hp, barra, burst, no chao, parede, livre, busy_interrupt, hit_cancel, combo, feints, objetos, objeto mais perto do oponente, tipo de estado (one-hot 5); mais saldo de HP, distancia x, dy. Menu (vem da UI, nao existe no fim da sim) e tick sairam: R2 validado 0.139 -> 0.128. R2 de treino 0.182.
- **Exportacao:** `python value_fit.py <out> --export-gd mods/EnemyAI/ValueModel.gd` gera consts GDScript (arvore em heap completo; folha precoce = sempre esquerda) e confere o heap contra o sklearn (max 1e-14).
- **IA:** `export var VALUE_W = 0.0` (em SCORE_CONFIG_VARS, entao vale `{"w": {"VALUE_W": x}}` na fila e sai no cfg). No fim de `_eval_move_v3_body` (antes do `_sim_record`): `eval += VALUE_W * _value(evaluee, opponent, ghost_game)` se os dois vivos. Entra em tudo que usa a avaliacao v3 (fase 1, matriz da v4, previsao do oponente). V(s agora) e constante por decisao e nao muda ranking nem o equilibrio (matriz e centrada), entao nao e subtraido. Escala: 1% de HP vale ~3 pontos no eval (DEALT 4, TAKEN 2), entao 300 = V vale como dano real.
- **Verificacao:** build 87 com VALUE_W 0 = build 86 em 4/4 partidas do A/A (`out/20261206-041605` x `-235304`). V calculado no jogo (evento decision `v`, opt log_sv) = V do Python nas features do `sv` em 724/724 decisoes (pior 5e-7, arredondamento do JSON). Scripts: `analysis/value_check.py`, e `aa_check.py` agora imprime a taxa de mudanca por decisao do holder (Fase 2 barata: decisoes ate a 1a divergencia contra o A/A de mesma semente).
- **Escala real de V:** nas decisoes do A/A, V tem DP 0.023 (p5..p95 -0.041..+0.043); x300 = DP ~7 pontos de eval, como ~3 frames de vantagem ou ~3% de dano.
- **Fase 2 (VALUE_W 300 so no holder, mesma fila/semente do A/A, `out/20261206-042118`):** 20/20 partidas divergem; **15,5% das decisoes do holder mudam** (20 mudancas em 129 decisoes ate a 1a divergencia; mudanca so de direcao/data aparece uma decisao depois, entao e piso). Bem acima do corte de 3%, sem dominar. 10 pares: media 0.525 (nada a concluir).
- **Bug do rodador corrigido:** empate (KO duplo, winner 0) contava 0 pro holder no SPRT; agora 0.5 (fishtest). Teste em `tools/tests/test_run_batch.py`.
- **SPRT lancado:** `queue_v300_sprt.json` (v4+V300 x v4, sementes 3000-3014, ate 150 pares, p0 0.5 / p1 0.6, alfa = beta = 0.05), 4 jobs.
- **SPRT v4+V300 x v4 (confrontos diferentes, `out/20261206-044310`): H0 em 20 pares** (40 partidas, 0 falhas), media 0.475, LLR -4.07. Saldo de HP do holder por par -36 +- 58 (IC95 -149..+77). **Teste fraco por desenho:** 17/20 pares deram 0.5 (confronto desigual: cada lado ganha com o personagem forte, com ou sem V; Mutant perde todas em v4 x v4 com ou sem V), so 3 pares decidiram (2 contra, 1 a favor). Com tanto par travado em 0.5, a variancia estimada cai e o SPRT so exclui efeito GRANDE (media 0.6 exigiria virar ~20% dos pares). Licao: A/B de motor contra motor tem que ser em espelho (equivalente da abertura equilibrada do fishtest).
- `make_queue.py ab --mirror`: so A x A (5 confrontos por semente). **SPRT em espelho lancado:** `queue_v300_mirror.json` (VALUE_W 300, sementes 5000-5029, ate 150 pares).
- **SPRT em espelho (`out/20261206-052421`): H0 em 17 pares, media 0.294, LLR -3.64. V300 PIORA a IA.** Saldo de HP do holder por par -258 +- 90 (~2,9 EP). Todos os personagens perdem com V: Cowboy 2/8, Mutant 2/5, Ninja 3/8, Robot 2/8, Wizard 1/6. Holder com V escolhe **Continue 20,8% x 15,9%** sem V; o resto cai um pouco.
- **Mecanismo provavel:** V e correlacional. Aprendeu em jogo real que "estou em estado de ataque/ocupado" costuma vir antes de ganhar HP. No fim da sim de um Continue (seguir o golpe atual) o estado parece isso, e V soma de novo o que a sim ja contou (dano, frame advantage). R2 offline nao vira qualidade de decisao quando V compara folhas de candidatos (confusao entre correlacao e efeito da acao). **Decisao: V fica desligado** (VALUE_W 0 padrao; build 87 com 0 = build 86).
- **Crash deterministico:** Mutant x Mutant semente 5000, holder p1 (V ligado) morreu depois da decisao 180 (tick >= 1261; holder com 36 HP, oponente ProjectileGrabGround), no MESMO ponto nas 2 tentativas. Com vclock + semente o crash repete, entao a nova tentativa do rodador nao adianta; em compensacao e o 1o crash da classe ~1,5% que reproduz. Causa nao achada (o inflight so grava o 1o sim de cada golpe).

## §80 Fase 4: extensao seletiva, build 88-ext (2026-12-06)
Usuario escolheu a opcao A (Fase 4) depois do V reprovado (§79).
- **Ideia:** ver o turno seguinte simulando em vez de adivinhar (V era correlacional). Pra cada candidato nosso da matriz v4 (as linhas, <= V4_MENU_K), contra a jogada mais provavel dele (coluna 0): `_ext_value` repete a sim e, quando um lado fica livre com o outro ainda preso (nao livre, nao interruptible_on_opponent_turn, sem feint, sem negative_on_hit), enfileira pro livre o melhor golpe que alcanca e sai antes do preso soltar (`_sim_punish_pick`, a mesma escolha do OPP_PUNISH §72, agora dos dois lados: punish dele ou continuacao minha). Uma acao a mais por lado. Para com os dois livres sem nada pendente e sem projetil vivo, ou EXT_TICKS (120). Valor = saldo de dano (pontos de eval, pesos DEALT/TAKEN) alem do que a sim normal ja contou (dano cru do `_sim_record` da mesma chave).
- **Uso:** `_v4_extend` soma `EXT_W * valor` na linha inteira de cada candidato (todas as linhas ou nenhuma: falta de prazo -> "prazo", sem sim base -> "sem base"); no caminho "pure" (cardapio dele com 1 jogada) escolhe o argmax de eval + extensao. Seletivo = so os candidatos da matriz, nao a varredura da fase 1. Linha "quieta" sai com valor ~0 (custou a sim, nao muda nada).
- **Vanilla conferido** (BaseChar.tick_before decompilado): a fila e consumida no tick seguinte, troca de estado sem checar interruptable, e zera (`queued_action = None`). Injetar no meio da sim e seguro e nada se repete.
- `export var EXT_W = 0.0` (padrao desligado), `EXT_TICKS = 120`, os dois em SCORE_CONFIG_VARS. Evento decision ganhou `ext` (lista de somas por linha, ou o motivo).
- **Identidade:** build 88 com EXT_W 0 = A/A em 4/4 (`out/20261206-090511`).
- **Fase 2 (EXT_W 1 no holder, fila do A/A, `out/20261206-090959`):** 2,9% das decisoes do holder mudam (18 em 614 ate a 1a divergencia), no limite do corte de 3%. Diagnostico: a extensao rodou em 679 decisoes e **pulou por prazo em 634** (~47% das elegiveis; decisoes ja perto dos 1500 ms virtuais), "sem base" 56. Quando roda, 27% das linhas tem valor != 0 (p10 -19, mediana 5,6, p90 +37 pontos); em 28% das decisoes as linhas diferem > 5 pontos. Sim estendida custa ~117 ms virtuais (estimativa era 80).
- **88b-ext:** `EXT_BUDGET_MS = 400` = orcamento proprio da extensao POR CIMA do MAX_DECISION_MS (a fase 1 e a matriz ficam identicas as do motor sem extensao; §59 ja mostrou que prazo acima de 1500 nao fortalece a v4). EXT_COST_MS 80 -> 120.
- **Armadilha:** um replace por texto pegou tambem a linha `func _v4_extend(...)` e o parametro virou `deadline_ms + EXT_BUDGET_MS`; o checador do deploy (gdcheck) passou com PROBLEMS 0. Corrigido em ~1 min, nenhum jogo rodou com ele. Replace em .gd: conferir com grep tambem a linha `func`.
- **Smoke 88b** (Ninja x Ninja espelho, `out/20261206-093842`, 2/2 ok): extensao rodou em 188, prazo 4, sem base 18 (~90% de cobertura contra ~50% no 88). Tempo virtual mediano 1540 ms, max 1956. Partida Ninja x Ninja leva ~10 min com 2 jobs.
- **SPRT em espelho lancado:** `queue_ext1_mirror.json` (EXT_W 1 no holder, sementes 6000-6029, ate 150 pares).
- **Resultado do SPRT em espelho EXT_W 1** (`out/20261206-094914`, sementes 6000-6029, 299 ok, 1 partida com crash duplo):
  - 149 pares completos. **HP saldo do holder por par: +242 ± 69 (1 SE, z 3,5)**, o espelho do V300 (-258 ± 90).
  - Pair score 0,555 ± 0,028 (z 2,0); distribuição {0: 26, 0,25: 1, 0,5: 79, 1: 43}; jogos do holder 55,7%.
  - SPRT não fechou (LLR 0,71): um efeito de ~+5,5 pp fica entre p0 0,5 e p1 0,6 e pede bem mais pares.
  - Por personagem (30 pares cada, SE ~150 HP): Cowboy +469 (0,52), Mutant +418 (0,68), Wizard +493 (0,68), Ninja -76 (0,44), Robot -105 (0,45). Ninja e Robot estão dentro do ruído.
  - Lado: holder p1 0,567, holder p2 0,547.
  - Continue: holder 18,6% contra 20,4% do outro lado (-1,8 pp; o V300 subia +4,9 pp).
  - Custo: ms real mediano 1320 contra 1131 (+190 ms, +17%), p90 3478 contra 2871; vms mediano 1396 contra 1224, máximo 1960.
  - A extensão rodou em 65% das decisões do holder (21650/33325): pure/nulo 30%, prazo 1,5%, sem base 3,4%. 25% das linhas tiveram valor != 0.
  - **Crash:** par Ninja-Ninja-6026, holder p1 (263-1 e 263-2). Morreu nas duas tentativas logo depois da decisão do holder em t 1511 (HitGrab, HP 156 x 663); a extensão dessa decisão terminou e foi logada. Inflight vazio nos dois lados; o gdstack do dump (crashdumps/) veio vazio. Taxa 1/300 = 0,3%, abaixo da base de ~1,5% (plano §8), e crash parecido acontece sem opção nenhuma (13-1 e 7-1 de 2026-12-05). Não atribuído à extensão; fica aberto.
  - **Conclusão:** é a primeira alavanca de motor com ganho medido desde a v4 (HP z 3,5, vitória z 2,0). No build 88b segue com padrão 0.

## §81 Build 89-ext1: extensão ligada por padrão + A/B peso 2 contra 1 (2026-12-06)
O usuário escolheu a opção A depois do §80: ligar por padrão e afinar.
- `EXT_W` padrão 0 -> **1.0** (só o padrão mudou; o código é o mesmo do 88b). Deploy `89-ext1`.
- **A/B em espelho peso 2 contra peso 1** (`queue_ext2_vs1.json`; holder com `EXT_W` 2, o outro lado no padrão 1; sementes 8000-8004; 25 pares, 50 partidas; `--procdump never`).
- Lote pequeno de propósito: o usuário limitou a operação no PC até 21:00 (o lote de 300 do §80 levou 8,5 h). Uma trava em PowerShell mata o rodador e os jogos às 20:50 se ainda estiverem rodando. O summary.json é gravado a cada partida.
- Com 25 pares, o erro padrão do HP por par fica em ~170, então só um efeito grande decide. Se der inconclusivo, continuar em outra sessão com sementes novas (8005+).
- **Resultado peso 2 contra 1** (`out/20261206-183958`, 18:40-20:15, 48 ok, 2 partidas com crash duplo):
  - 23 pares completos. Pair score 0,489 ± 0,056 (z -0,2); distribuição {0: 3, 0,25: 1, 0,5: 16, 1: 3}.
  - HP saldo do lado com W2 por par: +151 ± 132 (z 1,15).
  - Por personagem (4-5 pares cada, só ruído): Cowboy +207, Mutant +4, Ninja -148, Robot +772, Wizard -210.
  - Continue 20,7% (W2) contra 21,1% (W1). Tempo igual nos dois lados (1363 contra 1355 ms): o peso não muda o custo.
  - **Inconclusivo, peso 1 continua como padrão.** Para decidir HP a z 2, faltam ~4x os pares (sementes 8005+).
- **Crashes do lote** (determinísticos: as duas tentativas morrem na mesma decisão, inflight vazio):
  - Par Wizard-Wizard-8000 (holder p1, W2): t 2176, última decisão do assento 1 = Jump, HP 206 x 26.
  - Par Ninja-Ninja-8003 (holder p2): t 1715, última decisão do assento 1 (W1 padrão) = GroundedPunch, HP 98 x 23.
  - **Taxa (corrigida em 2026-12-07; a primeira versão dizia 2/25, mas o lote teve 50 partidas):** 2/50 com extensão nos dois lados e 1/300 com extensão num lado só. Somando, 3/350 = 0,86%, abaixo da base de ~1,5%. Com essa base, 2 em 50 sai por acaso ~17% das vezes.
  - **A extensão não é necessária para esse crash.** A assinatura real (`WhiffInstantCancel` no turno anterior, assento 2 pensando) também aparece em crashes de antes dela: ver §82.

## §82 Ponto de retomada (2026-12-07): começar por aqui

**Instalado:** EnemyAI `89-ext1` = v4 + extensão seletiva ligada (`EXT_W` 1). Nada rodando.
- Para desligar a extensão: `export var EXT_W = 0.0` em `mods/EnemyAI/AIController.gd` (~419), trocar o tag `89-ext1` nos 2 lugares de `mods/EnemyAI/game.gd` e rodar `powershell -NoProfile -File tools/build/deploy.ps1 EnemyAI`.
- Em 2026-12-06 ofereci voltar para 0 por causa dos crashes; o usuário não respondeu a isso. Ficou ligada.

### Resultados de 05 a 07/12
| Etapa do plano | Build | Resultado | Lote |
|---|---|---|---|
| Fase 1: modo reproduzível + SPRT por pares (§77) | 86 | A/A com 10/10 pares idênticos | `out/20261205-235304` |
| Fase 3: valor aprendido V (§78-79) | 87 | piora: 0,29 por par, HP -258 ± 90. `VALUE_W` fica 0 | `out/20261206-052421` |
| Fase 4: extensão seletiva (§80) | 88b | **melhora**: 0,555 ± 0,028 por par (z 2,0), HP +242 ± 69 (z 3,5), 149 pares | `out/20261206-094914` |
| Peso 2 contra peso 1 (§81) | 89 | inconclusivo: 0,489 ± 0,056, HP +151 ± 132, 23 pares. Fica 1 | `out/20261206-183958` |

"±" = 1 erro padrão; HP = saldo do lado com a opção somado nas 2 partidas do par. Diretórios em `tools/batch/`.

### Crash: assinatura nova (lida dos logs, nada rodado)
1. Alguém usa `WhiffInstantCancel`.
2. O turno seguinte abre 2 ticks depois. O assento 1 decide e registra.
3. O jogo morre antes do registro do assento 2.

- O log sai sempre na ordem assento 1, assento 2, no mesmo tick (2039/2039 turnos, 20 partidas) e o arquivo é fechado a cada evento. Logo, a morte é com o **assento 2 pensando**.
- 6 dos 28 crashes com log têm essa assinatura (21%). Só 5,3% dos turnos normais vêm depois de um `WhiffInstantCancel` (2634/49699). Por acaso seria P ~0,003, com a ressalva de que achei o padrão olhando os próprios dados.
- Os outros 22 são de outro tipo: 15 morrem depois de os dois registrarem, 7 com o assento 2 pensando e sem `WhiffInstantCancel` antes.
- **Não depende da extensão:** 3 dos 6 são anteriores a ela (`20261202-162739` 7-1, `20261203-063159` 2-1, `20261204-065438` 56-1), e no par 6026 o assento que morreu pensando estava com `EXT_W` 0.
- Hipótese, não verificada: simular ou copiar o estado logo depois do `WhiffInstantCancel` chama método em NIL (§2).
- **Reproduzir:** `tools/batch/queues/queue_crash3.json` tem as 3 partidas (Ninja 6026, Wizard 8000, Ninja 8003; 7-13 min cada). O 6026 rodou no 88b, então a fila fixa `EXT_W` nos dois assentos. Fila montada, ainda não rodada.
- **Primeiro passo:** o `inflight_2.txt` sai vazio porque `_probe_begin` (`AIController.gd` ~2170) só grava a primeira simulação de cada (personagem, golpe).
  - Criar uma opção de lote (ex. `probe_all`) que pule o `_probed.has(key)`, e gravar também em `_ext_value` (~3680), que não passa por `_probe_begin`.
  - Rodar a fila: o que sobrar no `inflight_2.txt` é a simulação que mata. Se continuar vazio, o crash é fora das simulações (cardápio, DI, cópia do ghost).
  - Procdump não ajuda: o dump do 263-2 veio sem pilha GDScript e a repetição levou 33 min.

### Próximos passos (o usuário escolhe)
- **A (recomendado): caçar o crash.** Assinatura clara, 3 partidas que repetem, ~30 min de lote. Vale para todo modo de jogo.
- **B: mais pares de peso 2 contra 1.** `make_queue.py ab --mirror --seeds 15 --base-seed 8005 --opt '{"w": {"EXT_W": 2}}' --out q.json` (150 partidas, ~5 h) e somar os dois lotes no `ab_report.py`.
- **C: extensão com combo.** Hoje cada lado injeta no máximo 1 golpe (`step` 0 a 3 em `_ext_value`). Deixar voltar a 0 até 2 injeções e reajustar `EXT_TICKS`, `EXT_COST_MS` e `EXT_BUDGET_MS`. Testar em espelho contra o padrão.
- **D (nova): build 89 contra a IA crua, em espelho.** É a pergunta aberta do plano (seção 0, item 1: a v4 só empatava com a crua, 10x10). `make_queue.py ab --mirror --seeds 10 --base-seed 9000 --opt '{"engine": "crua"}' --out q.json`: o holder é a crua, o outro lado é a v4 do build 89. A fila gera certo. Não testei se a crua respeita o prazo virtual, e ela já levou até 15,9 s por decisão.
- Depois: Fase 5 do plano (modelo do oponente por situação). O resto da coleta da Fase 3.2 (286 partidas) só volta se V voltar.

### Como medir (cwd `tools/batch`)
1. Fila: `python make_queue.py ab --mirror --seeds N --base-seed <nova> --opt '<json do assento>' --out q.json`. A opção vai no holder; o outro lado fica no padrão do build. A/B de motor **só em espelho** (§79). O JSON com aspas simples funciona no PowerShell 7 e no Bash.
2. Checar RAM livre (9-10 GB bastaram) e rodar `python run_batch.py q.json --jobs 4`. Ritmo: 31-35 partidas por hora (300 = 8,5 h; 50 = 1 h 37).
3. No primeiro jogo, conferir o evento `cfg`: `score.<PESO>` por assento.
4. `python analysis/ab_report.py out/<dir> [out/<dir2> ...]`: pair score e HP por par, total e por personagem. Em 2026-12-07 passou a ler `holder`/`pair`; antes escolhia o assento errado nas filas novas. Conferido nos dois lotes da tabela e numa fila antiga (§72b).
5. Fase 2 (`analysis/aa_check.py <A/A> out/<dir>`): a base A/A `out/20261205-235304` é do build 86, **sem extensão**. Para testar opção nova em cima do 89, gerar base nova: `make_queue.py ab --seeds 1 --out q.json` (20 partidas), e a fila com a opção usa as mesmas sementes.
6. Se o usuário der hora limite: dimensionar pelo ritmo, usar `--procdump never` e armar em segundo plano uma trava que mata o `run_batch.py` e os `YourOnlyMoveIsHUSTLE.exe` antes da hora. O `summary.json` é gravado a cada partida, então nada se perde.

## §83 Crash do `data` nulo corrigido + vaga pra golpe que cria objeto (2026-12-08, builds 90-92)
Foco do usuário: IA **inimiga** (1v1 contra humano), não o modo show. Backup do 89: `backups/EnemyAI-89-ext1` (fonte e zip).
- **Padrão de instalação** (`ModOptions.gd`): `autoplay` desligado, "AI Player" = Player 2 (nascia em Off), Difficulty = Medium (nascia em Easy). Config já salva não muda. O lote força autoplay sozinho (`game.gd::_ready`).
- **Rastro de crash:** opção de lote `trace_from` = tick a partir do qual grava `trace.txt` na pasta da partida (cópia, cada tick simulado, painel, fase, envio). A última linha é o que rodava na morte. Separado do `inflight_*.txt`, que alimenta a lista negra.
- **Causa** (rastro em `out/20261208-103905`, repetições idênticas): morte dentro do tick simulado em `Summon` quadro 3 (2 partidas) e `Geyser` quadro 6. `best_score` começava em -999999 e só guardava `data` com nota maior; sim em que o lutador morre vale exatamente -999999. Com toda variante morrendo, o golpe saía como (golpe, `null`), e `data.duplicate()` / `PARTICLES[charges - 1].instance()` em NIL mata o processo.
- **Correção (92-datafix):** piso `NO_SCORE` nas 3 funções que escolhem variante; `_lacks_data` barra golpe com painel e sem `data` na triagem e no golpe injetado (`_sim_punish_pick`).
- **Prova** (`out/20261208-110541`): 3/3 terminam; todas as decisões iguais às do lote que morria até o ponto fatal, e a decisão que matava agora conclui.
- **Aberto:** taxa de crash nova não medida. Os crashes depois de os dois registrarem (15 de 28, §82) podem ser o mesmo `null` enviado pro jogo real: hipótese. O `AIController.gd` do EnemyLocalCoop tem o mesmo padrão (2 lugares), não corrigido.
- **Golpe que cria objeto** (chaves em `SCORE_CONFIG_VARS`, padrão 0): `SPAWN_SLOT` (o melhor que deixa objeto vivo na sim troca com o 3º do cardápio se nenhum dos 3 cria), `SPAWN_REPEAT_FREE` (sem punição de repetição com objeto nosso vivo), `MOVE_EVAL_V3` (golpe do balde movimento sem direção era refinado com a nota da crua, escala ~4x maior em dano, e misturado na matriz v4).
- **Resultado das 3 chaves juntas** (`out/20261208-112109`, 20 partidas em espelho, 0 crash): **pior**. 5/20 vitórias, par 0,25 ± 0,11 (z -2,2), HP/par -102 ± 157 (dentro do ruído). Uso subiu (objeto vivo: Wizard 58% -> 82%, Robot 28% -> 49%, Mutant 32% -> 44%, Cowboy 44% -> 52%; Ninja 89% -> 85%). A vaga (`rsv` no evento decision) entrou em 737 de 2756 decisões e foi escolhida em 99. Tempo por decisão igual (mediana 1316 x 1304 ms). Relatório: `analysis/spawn_report.py out/<dir>`.
- **Cada chave sozinha** (mesmas seeds, 20 partidas em espelho cada, 0 crash):
  - `SPAWN_SLOT` (`out/20261208-122157`): 12/20, par 0,60 ± 0,10, HP/par +308 ± 285. Melhor candidata, ainda dentro do ruído.
  - `MOVE_EVAL_V3` (`out/20261208-131018`): 10/20, par 0,525 ± 0,13, HP/par +76 ± 250. Neutra.
  - `SPAWN_REPEAT_FREE` (`out/20261208-135730`): 9/20, par 0,45 ± 0,05, HP/par -6 ± 252. Neutra, quase não muda o uso de objeto. Descartada.
  - Nenhuma sozinha explica o 0,25 das três juntas: combinação ou azar, não separado.
- **Estado (decisão do usuário, 2026-12-08):** `SPAWN_SLOT` = 1 por padrão desde o build 93, **sem ganho comprovado** (20 partidas). Prova adiada: `queue_slot100.json` (100 partidas, seeds 11000-11009, o outro lado com `SPAWN_SLOT` 0). As outras duas ficam em 0.
- **Paralelo:** 6 jogos = CPU 66%, 10,1 GB de RAM livres, ~1,2 GB privados por jogo. 5 jogos: 20 partidas em ~33 min. 8 ainda não medido em ritmo.

## §84 Níveis de dificuldade por erro proposital (2026-12-08, build `93-levels`)

- **Problema:** na v4, Medium/Hard/Boss são quase a mesma IA (§58.3, escada plana): o cardápio da v4 ignora a margem (`self_leeway`), sobra o horizonte de 60% no Medium e a regra de Burst no Boss.
- **Mudança:** `ERR_PCT` = chance por decisão de jogar um golpe da metade de cima da fase 1, nunca o 1º (`_pick_mistake`). -1 = tabela `ERR_BY_DIFFICULTY` (Medium 40, Hard 20, Boss 0; valores iniciais, a calibrar). No lote, -1 vale 0: A/B de motor em Hard não erra; para testar nível, passar `ERR_PCT` no `w` do assento. Evento decision ganhou `err`.
- **Meta proposta:** cada nível vence o de baixo em pelo menos 65%.
- **1ª medição** (`out/20261208-143615`, 30 partidas em espelho, 0 crash; `analysis/levels_report.py`): Medium x Easy 7/10 (HP +575), Hard x Medium 8/10 (+366), Boss x Hard 6/10 (+199). Escada na direção certa nos 3 degraus; 10 por degrau não fecha os 65%. Erro real: 31% no Medium e 16% no Hard (menor que a tabela: sem erro quando não há alternativa). Robot 0/2 em Medium x Easy e em Hard x Medium: olhar se repetir.
- **§95 (2026-12-20):** isto é autoplay. Contra humano, até o build 133, o Easy rodava a v4 inteira sem erro proposital (mais forte que o Medium); o motor `frame` só valia em autoplay. Corrigido no `134-audit`.

## §85 v4 do build 93 PERDE da crua em espelho (2026-12-08)

- `queue_v4_crua.json`, `out/20261208-151622`, 20 partidas em espelho, dificuldade 2, sem erro proposital, 6 jogos, 0 crash. Vencedor conferido nos arquivos crus e motores conferidos no evento `cfg`.
- **v4 4/20, par 0,20 ± 0,11 (z -2,7), HP/par -774 ± 401.** Cowboy 0/4, Mutant 0/4, Ninja 1/4, Robot 1/4, Wizard 2/4. O 10x10 do §51 era com personagens diferentes, relógio real e build antigo.
- **Tempo (6 jogos juntos):** v4 mediana 1138 / p95 3166 / máx 6109 ms, 6% > 3 s; crua 1840 / 6722 / 13517 ms, 28% > 3 s. Sims por decisão: 26 x 54.
- **Onde diferem** (correlação, causa não provada): a crua passa 32% das decisões batendo (combo > 0), a v4 13,7%. No neutro as duas dão Continue igual (14% x 15%), mas a crua se move/pula em 25% e a v4 em 7,8%. Batendo, a crua usa Jump em 11%; a v4 quase não usa Jump.
- **Hipóteses a separar:** (a) prazo (a v4 simula metade), (b) corte/nota da v4 mata movimento e continuação de combo, (c) `SPAWN_SLOT`/`EXT_W` (a EXT ganhou só contra a própria v4).
- Para jogar contra a crua: desligar "1v1: IA v4" nas opções do mod.
- **Prazo de 6 s na v4** (`queue_v4_crua_6s.json`, `out/20261208-155107`, mesmas seeds): **10/20, par 0,50 ± 0,105, HP/par -103 ± 288**. 4/20 -> 10/20: o prazo pesa, mas com custo parecido com o da crua (mediana 1,7 x 1,6 s; > 3 s em 23% x 25%) a v4 só empata. Sims 26 -> 42.
- **O movimento não voltou com mais tempo:** v4 no neutro 7,8% -> 8,9% (crua 26%), Jump 0,3% -> 0,5%. Então não é prazo. Comparação: `analysis/engine_vs.py`.
- **Suspeita pelo código, não testada:** `_approx_eval_button` (fase 1) simula só a 1ª variante de cada botão (`temp_data[0]`). A 1ª do Jump é o pulo reto para cima; as direções só são testadas na fase 2, depois do corte dos 3.
- **Confirmado no código:** `quick_data_lookup["Jump"][0]` = `{"x":0,"y":-100}` (reto para cima). Efeito na força: não testado. Correção candidata: na fase 1, usar a variante que aponta para o oponente.
- **Decisão do usuário:** mais prazo só no Boss (`BOSS_DECISION_MS` = 6000, build `94-boss6s`; `max_ms` do lote vence). Easy/Medium/Hard seguem em 1500. A meta do mod é usar o kit inteiro e funcionar com personagem de mod, sem nada específico. Teste curto: `queue_boss_smoke.json` (2 partidas, relógio real, 1 jogo por vez).
- **Triagem pela mira (`AIM_FIRST`, padrão 0, código desde `95-aim`):** `_variants_for` põe na frente a variante que mais aponta para o oponente, na fase 1 e no `_evaluate_button_cached` (mesma ordem, o cache reaproveita a variante 0). Não testada ainda. Fila pronta: `queue_aim_mods.json` (24 partidas, 6 personagens de mod em espelho) pelo `run_aim_mods.sh <saida do lote anterior>`, que liga Beast e Yharim só durante o lote (Diavolo, Sans, Undyne e Chara já estavam ligados desde 04/12).

## §86 Atualização do YOMI em 2026-12-08 16:21 travou o mod (corrigido no build `96-gameupd`)

- **Sintoma:** toda partida com `no_turn_ui` parava no 2º turno (`out/20261208-162804` e `out/20261208-163337`, 8/8 hang, qualquer dificuldade, com ou sem vclock). Os dois lados decidiam e enviavam, e nenhum tick real rodava.
- **Causa:** o Steam trocou o jogo (buildid 27068961, log do Steam 16:21:53). `ActionButtons.on_action_submitted` ganhou `if !active: return`. Com `no_turn_ui` ou show ninguém ativa o painel depois do 1º turno, então o envio era descartado.
- **Correção:** `_auto_submit_inner` liga `buttons.active` antes de enviar, só em autoplay e com o lutador ainda podendo agir.
- **Conferido no código novo:** laço de turno igual; `_facing_cache` é limpo por `set_facing` (nossa cópia chama) e `_hurtbox_cache` depende só do estado e do tick. O resto do diff (equilíbrio de golpes, `copy_to` novo que limpa `objs_map`) não foi revisado.
- **Scripts do jogo agora vêm em `.gd` puro no `.pck`:** `python tools/dump/pck_extract.py .gd <pasta>`, sem decompilar.
- **Medições antigas são da versão anterior do jogo.** Comparar força só entre lotes da mesma versão.
- **Não testado na versão nova:** 1v1 contra humano (caminho sem autoplay), modo show, personagens de mod.
- **Prova da correção** (`out/20261208-164703`): 5/5 terminam na versão nova, uma por personagem original (2 com Boss), 0 decisões repetidas no mesmo tick.
- **Espera real do Boss** (`out/20261208-165356`, 2 partidas, 1 jogo aberto, relógio real): mediana 1,4 s, p95 5,3 s, máx 5,9 s, 15% acima de 3 s. Hard: mediana 1,1 s, p95 1,8 s, máx 2,1 s, 0% acima de 3 s.
- **2ª quebra da atualização:** personagem de mod não carregava no lote (`out/20261208-170406`, todas as tentativas saíram em ~6 s, contadas como "crash" pelo rodador). O jogo tirou `css.async_loadButtonChar`; o carregamento agora é em thread. Build `97-modload`: `ModMain.gd` usa `css.start_char_load` e espera `css.loads_settled()` (lote e processo filho do show; o filho não foi testado). Conferência: `queue_mods_smoke.json` (Diavolo, Sans, Undyne e Chara), `out/20261208-171039`.
- **Decisão do usuário (2026-12-08):** não arrumar os mods dos outros, focar no EnemyAI. Teste com personagens de mod parado: os 4 carregam e lutam no build 97; Diavolo x Diavolo caiu aos 178 s (`out/20261208-171039`), causa não investigada (pode ser do mod, da atualização ou nossa).
- **Em curso:** `queue_aim_crua.json` (40 partidas em espelho contra a crua, 20 com `AIM_FIRST` 1 e 20 com 0, mesmas seeds, prazo 1500, personagens originais). As 20 com 0 são a nova base na versão atual do jogo.
- **Fila sem supervisão** (`run_chain.sh`, usuário saiu e pediu para continuar os lotes): `queue_aim_crua.json` (40), depois `queue_levels2.json` (60: Medium x Easy, Hard x Medium e Boss x Hard, 20 cada, Boss com 6 s), depois `queue_slot100.json` (até 100, SPRT a partir de 25 pares). Tudo no build 97.
- **`AIM_FIRST` contra a crua, 1ª rodada** (`out/20261208-173709`, build 97, versão nova do jogo, 40/40 ok, 0 crash, mesmas seeds): com 0, 5/20 (par 0,25 ± 0,08, HP/par -1086 ± 285); com 1, 8/20 (par 0,40 ± 0,10, HP/par -618 ± 249). Nos mesmos confrontos: 5 viraram vitória, 2 viraram derrota, HP +234 ± 185 por partida. Direção boa, dentro do ruído. Tempo igual (mediana ~1 s).
- **O movimento quase não mudou** (neutro 7,2% -> 7,4%; Jump no neutro 0,3% -> 1,1%; crua ~25% e ~4%). A triagem pela 1ª variante não explica a falta de movimento; falta olhar a nota.
- **Mais amostra na fila:** `queue_aim_crua2.json` (80 partidas, seeds 13002-13005), depois da cadeia.
- **Níveis, 2ª medição** (`out/20261208-182435`, build 97, versão nova, 60/60 ok, 0 crash, Boss com 6 s): Medium x Easy **17/20** (HP +740), Hard x Medium **16/20** (+453), Boss x Hard **13/20** (+322). Os 3 degraus batem a meta de 65% na amostra, o do Boss em cima da linha (IC 95%: 43% a 82%). Erro real: 31,6% no Medium, 14,7% no Hard. Percentuais ficam como estão. O aviso `motor frame != pedido v4` é só o Easy, que usa o motor simples.
- **Robot no Medium x Easy: 1/4 aqui e 0/2 na 1ª medição.** Nos outros 4 personagens o Medium fez 16/16 aqui. Causa não investigada.
- **Vaga reservada (`SPAWN_SLOT`), prova** (`out/20261208-193512`, build 97, 94/94 ok, 0 crash): **44/94, par 0,468 ± 0,047, HP/par -108 ± 123, SPRT H0** (parou sozinho em 47 pares). Sem ganho; o 12/20 de antes não se repetiu. Wizard 4/18 e Ninja 8/20, Cowboy 13/20: amostra por personagem pequena, não usar para regra por personagem. A vaga disparou em 2962 decisões e o golpe dela foi escolhido em 445.
- **Pendente:** voltar `SPAWN_SLOT` para 0 por padrão depois do `queue_aim_crua2.json` (não instalar build com lote rodando). Nesse lote a v4 usa `SPAWN_SLOT` 1 nos dois braços, igual à 1ª rodada.
- **`AIM_FIRST`, 2ª rodada** (`out/20261208-212551`, build 97, 80/80 ok, 0 crash, seeds 13002-13005): com 0, 16/40 (par 0,40 ± 0,08, HP/par -544 ± 234); com 1, 14/40 (par 0,35 ± 0,07, HP/par -543 ± 253). **Somando as duas rodadas: 21/60 x 22/60**, 13 viraram vitória e 12 viraram derrota, HP +79 ± 120 por partida. Sem ganho: `AIM_FIRST` fica em 0. O 5 -> 8 da 1ª rodada foi ruído.
- **Base atual da v4 (1,5 s) contra a crua: 21/60 = 35%** (par 0,35 ± 0,06, HP/par -725 ± 186). Movimento no neutro 7,6% x 24,3%; batendo 14,7% x 32,8%.
- **Build `98-slot0` instalado:** `SPAWN_SLOT` volta a 0 por padrão (44/94, acima).
- **20 partidas enganam:** vaga reservada (12/20) e mira (8/20 x 5/20) pareciam ganho e sumiram com mais amostra. Usar 40+ por braço contra a crua.
- **Próximo lote** (`queue_why_crua.json`, 120 partidas contra a crua, 40 por braço, seeds 13002-13005, build 98): `base`; `pen0` (zera REPEAT_FAIL, MOVE_VARIETY, PUNISH_RISK, APPROACH_RISK e WALL_PIN); `menu` (`V4_MENU_K` 6). Separa corte do cardápio de penalidades da nota como causa da falta de movimento e combo.
- **Resultado do `queue_why_crua.json`** (`out/20261208-231001`, build 98, 120/120 ok, 0 crash; vitórias da v4 contra a crua, 40 por braço):
  - `base`: 16,5/40, par 0,41 ± 0,09, HP/par -396 ± 266.
  - `pen0`: **19/40, par 0,475 ± 0,07, HP/par +21 ± 218.** Contra a base nos mesmos confrontos: 10 viraram vitória, 8 viraram derrota, HP +209 ± 153 por partida (z 1,4). Promissor, não provado. Movimento quase igual (8,7% x 7,6%).
  - `menu` (K 6): **8/40, par 0,20 ± 0,07, HP/par -941 ± 182.** Contra a base: 4 viraram vitória, 13 viraram derrota, HP -272 ± 139 (z -2,0). Piora. Move mais (11,6%, Jump 1,5%), mas com 1,5 s não dá tempo de refinar 6 golpes. K fica 3.
  - Nenhum dos dois explica a falta de movimento. A IA mexer mais não ganhou partida; talvez o movimento da crua não seja a causa.
- **Próximo lote:** `queue_pen0_crua2.json` (80 partidas, `base` x `pen0`, seeds 13006-13009) para confirmar ou descartar `pen0`.
- **`pen0`, 2ª rodada** (`out/20261209-010611`, 80/80 ok, 0 crash, seeds 13006-13009): base 16/40, `pen0` 13/40. **Somando: base 32,5/80 x `pen0` 32/80** (17 viraram vitória e 18 viraram derrota), mas o HP melhora +209 ± 109 por partida (z 1,9) nas duas rodadas. Sem as penalidades a IA perde por menos, sem ganhar mais partidas. Padrão não muda (meta = vitória). Pista: alguma das 5 penalidades custa HP; testar uma a uma só se valer o custo de lote.
- **Base da v4 (Hard, 1,5 s, build 98) contra a crua nesta versão do jogo: 32,5/80 = 41%**, somada à rodada do AIM: ~38% em 140 partidas.
- **Próximo lote:** `queue_hard3s_crua.json` (40 partidas, base com `max_ms` 3000, seeds 13006-13009, comparável com a base acima). Mede quanto o Hard ganharia com 3 s (1,5 s ~40%, 6 s 50% na versão antiga).
- **Hard com 3 s** (`out/20261209-022419`, 40/40 ok, 0 crash, seeds 13006-13009, comparado com a base de `out/20261209-010611`): **18/40 x 16/40**, par 0,45 ± 0,07 x 0,40 ± 0,09, HP/par -231 x -542. Nos mesmos confrontos: 8 viraram vitória, 6 viraram derrota, HP +156 ± 177. Ruído. Tempo: mediana 1,27 s, p95 3,5 s, 8% acima de 3 s (base 0,9 / 2,4 s / 2%). Dobrar o prazo do Hard não compra força medível; Hard fica em 1,5 s.
- **Fim da sessão sem supervisão (2026-12-09 ~03:30):** 534 partidas desde 18:24, 0 crash. Ficou provado: os níveis têm degraus (17/20, 16/20, 13/20). Sem ganho: `SPAWN_SLOT` (desligado no build 98), `AIM_FIRST`, `pen0` (só HP), `V4_MENU_K` 6 (piora), Hard 3 s. A v4 no Hard vence a crua ~40%; a diferença não vem do corte, das 5 penalidades nem do prazo até 3 s. Falta testar contra humano na versão nova do jogo.
- **Crash do usuário 2026-12-09 04:41:20** (build 98, jogando à mão): opções salvas com `show_mode` ligado (IA x IA). A partida show (motor show nos dois assentos) foi encerrada no tick ~124 (`stopping multiplayer`), o jogo voltou à seleção de personagem (erros de PNG do Sans e `pitch_scale`, ambos normais aqui) e morreu ~3 s depois do último log, sem nenhuma linha do EnemyAI. Dump do Windows: `crashdumps/user_20261209_0441.dmp` (13 MB, minidump sem heap, `dump_gdstack.py` não acha frames). Exceção: ACCESS_VIOLATION READ 0x38 na thread principal = mesma classe do §2.1 (método chamado em NIL), offset 0x1b9d7da no exe novo (nos dumps antigos 0x1ba69ba, exe anterior à atualização). Script culpado desconhecido. Para pegar a pilha da próxima: dump completo do Windows (`LocalDumps\YourOnlyMoveIsHUSTLE.exe`, DumpType 2, precisa de admin).
- **Decisão do usuário depois do crash (2026-12-09):** desligar os mods de personagem e simplificar o menu ao máximo.
  - Diavolo, Sans, Chara e Undyne viraram `.zip.off` na pasta do Workshop (os 13 mods de outros agora estão desligados, só SoupModOptions e StageWaterMod_v1.1.0 seguem ligados).
  - Build `99-menu`: o menu tem só "IA controla" (Desligada/P1/P2) e "Dificuldade". `ModOptions.get_setting` devolve o padrão para qualquer outra chave (`experimental_speedup` e `v4_1v1` = true; o resto null = desligado), então autoplay, modo show, IA crua, trash talk e log de estado não podem mais ser ligados por opção salva antiga. Lote não depende do menu. Menu antigo: `$TMP/ModOptions_antes_simplificar.gd`. Conferência: 1 partida em lote ok (`out/20261209-044847`); a tela do menu não foi vista.
- **2º crash do usuário, 2026-12-09 04:57:26** (build `99-menu`, mods de personagem já desligados): mesmo offset 0x1b9d7da, READ 0x38 na thread principal (`crashdumps/user_20261209_0457.dmp`, minidump). O jogo tinha acabado de abrir (~35 s), parado no menu e na seleção de personagem: nenhuma partida começou, nenhuma linha do EnemyAI depois do boot. Os dois crashes foram na seleção de personagem, nunca na luta; na sessão anterior (log de 04:56:47) uma partida Boss rodou e o jogo fechou normal. Único mod de outros ainda ligado era o StageWaterMod_v1.1.0 (erro de parse `CSLRandomStageSelection`, "Missing dependencies", engancha na seleção de fase): desligado (`.zip.off`). O lote nunca passa pela tela de fase, o que explicaria 0 crash em 534 partidas. Não provado. Pilha só com dump completo (`LocalDumps`, precisa de admin).
- **Causa dos crashes contra humano achada (2026-12-09 05:20, build `100-humanseat`):** 2 dumps completos novos (`%LOCALAPPDATA%/CrashDumps/YourOnlyMoveIsHUSTLE.exe.62588.dmp` e `.67684.dmp`, chave `LocalDumps` criada pelo usuário com DumpType 2 e DumpCount 2). `dump_gdstack.py`: `_start_decision_thread` -> `_decide` (-> `_batch_cfg`), a partir de `game.process_tick`; estado `Start` na pilha = 1º turno da partida. O godot.log não mostra a partida (o buffer se perde no crash), por isso parecia crash no menu.
  - **Causa:** fora do autoplay `ai_id` ficava 0. `_decide` monta o evento de decisão sempre (mesmo sem lote) e lê `game.get_player(ai_id)` -> NIL; `.get("juke_pips")` em NIL mata o processo no release. O lote nunca pegou porque roda sempre em autoplay (`ai_id` 1/2). O modo contra humano estava quebrado desde que esses campos entraram no evento.
  - **Correção:** no ramo 1v1 contra humano, `ai_id = id` (o assento que a IA controla). `game.gd` só usa `ai_id` para relatório.
  - Conferência: 1 partida em lote ok (autoplay); o caminho contra humano só o usuário testa.
  - Os mods de personagem e o StageWaterMod foram desligados à toa (não eram a causa); religar é tirar o `.off`.
- **Build `101-autolock` (2026-12-09, pedido do usuário):** contra humano a IA trava o próprio painel sozinha (`_decide` chama `_auto_submit` deferred quando o lutador dela pode agir, fora de multiplayer). Antes, como no mod original, o humano tinha que travar o P2 e a IA só trocava a jogada em `_edit_queue`. `_auto_submit_inner` liga `buttons.active` também fora do autoplay (guarda do jogo novo, §86). O painel do P2 continua na tela, travado; esconder não foi feito. Build 100 (`ai_id = id`) confirmado pelo usuário: sem crash. Conferência do 101: 1 partida em lote ok; contra humano só o usuário testa.
- **Build 101 não travava o P2** (usuário: ainda tinha que escolher os 2 lados). `UILayer.on_player_actionable` espera `game_paused` em `idle_frame` e só então chama `activate()` nos 2 painéis (`active=true`, `locked_in=false`), desfazendo o envio deferred da IA. **Build `102-waitpanel`:** `_submit_when_panel_open` espera `game.game_paused` (teto de 5 s) e mais 2 `idle_frame`, e envia se o lutador ainda pode agir. Conferência: 1 partida em lote ok (`out/20261209-054739`); contra humano só o usuário testa.
- **Build `103-hlog`:** registro próprio do modo contra humano em `%APPDATA%/YourOnlyMoveIsHUSTLE/enemyai_human.txt` (`_hlog`, uma linha por evento, arquivo fechado a cada linha). 1ª leitura (`enemyai_human_103.txt`): a IA decide e envia em todo turno, mas **`ab=False` (painel P2 não achado) e a decisão é sempre Continue**. Sem painel: menu de golpes vazio e o envio cai em `target_player.on_action_selected`, que não fecha o painel; o humano travava o P2 e `_edit_queue` trocava por Continue. Os builds 101 e 102 corrigiam a ordem do envio, que não era o problema. `player_actionable` chega 2 vezes por turno (2 decisões).
- **Build `104-findpanel`:** `_buttons_for` não guarda null no cache e busca com `find_node(nome, true, false)` (sem exigir owner). Causa exata do null não confirmada (cache cedo ou owner). Log ganhou `botoes=` (tamanho do menu). Conferência: 1 partida em lote ok (`out/20261209-061002`).
- **Causa real do P2 não travar e do Continue eterno (build `106-intseat`, 2026-12-09):** o log do 105 mostrou `main=/root/Main` e o painel em `/root/Main/UILayer/GameUI/BottomBar/ActionButtons/VBoxContainer2/P2ActionButtons`, ou seja, existia e a busca errava o nome. `target_player` (e `difficulty`) vêm do JSON de opções como float (2.0); `"P" + str(2 - id % 2)` com float é operador inválido e no release vira null, nome "PNullActionButtons" (o dump do 1º crash tinha a string `Null` na pilha). Correção: `int()` nos dois ao ler as opções. Lote nunca pegou: lá o assento é int. Os builds 101-105 eram tiros errados ou diagnóstico.
- **Build 106 confirmado pelo usuário (2026-12-09):** contra humano a IA trava o P2 sozinha e usa golpes. Log (`enemyai_human.txt`, 1 partida, 21 turnos): `ab=True` sempre, menu de 20-27 golpes, decisão mediana 714 ms, máx 1,9 s. Pendências vistas no log: (1) `player_actionable` chega 2x por turno e a IA decide 2x (tempo dobrado; o 2º envio é barrado porque o lutador já não pode agir); (2) 20 das 42 decisões com `botoes=1` (só Continue) com o P2 podendo agir, conferir se é a 2ª decisão do par.
- **Build `107-cleanup` (2026-12-09):** (1) contra humano a IA decide 1 vez por tick: `game.process_tick` emite `player_actionable` uma vez pelo P1 e outra pelo P2 no mesmo tick; `_last_human_tick` ignora a repetição e é zerado no sinal `undo` dos dois lutadores. (2) Registro de diagnóstico `_hlog` removido. (3) A 2ª busca do painel (perto do multihustle) usa `_buttons_for`. (4) Diavolo, Sans, Chara e Undyne religados; StageWaterMod continua desligado (erro de parse próprio). Usuário vai jogar ~10 partidas depois.
- **Repositório público** (pedido do usuário, 2026-12-09): `README.md` na raiz para portfólio; `.gitignore` deixa fora resultados de lote, observer, dumps, backups, logs, estatísticas e os docs velhos (`docs/README.md`, cópia do AIController).
- **Personagens de mod, IA x IA no build 107** (`queue_mods107.json`, `out/20261209-073802`, Hard v4 nos 2 lados, vclock): **8/8 ok, 0 crash** (Diavolo, Sans, Undyne e Chara contra os originais, cada um nos 2 lados). Sans é caro: decisão mediana em tempo real 2,4 s (Sans x Ninja) e 3,2 s (Cowboy x Sans), partidas de 31-46 min; os outros ficam em 0,75-1,9 s. Contra humano com personagem de mod: não testado.

## §87 v5: copia das variaveis proprias do personagem + cauda de objeto (2026-12-09, build 108-objtail)

- Sintoma: Diavolo (mod) quase nunca usa comando do Stand; perdeu 3/3. Diagnostico com `log_p1`: nao e prazo (so ~16 botoes visiveis por decisao, todos simulados); `PunchCommand`/`ChopCommand`/`GroundPunchCommand`/`TackleCommand` nunca passam de nota 3 (so o bonus de aproximar).
- Log `log_obj` (evento `obj_tail`): depois do comando o Stand do ghost seguia em `Wait`. Causa raiz: `Diavolo.copy_to(f)` leva `kingCrimsonID` (e outras) pro clone, mas `fighter_fast_copy` (game.gd, herdado do Workshop) nao chama `copy_to`, so `state_variables`. No ghost `kingCrimsonID` = null, `get_kc()` nulo, comando vira nada.
- Correcao generica (sem nada por personagem): `game.gd _ai_copy_char_vars` copia toda variavel de script declarada abaixo de `res://characters/BaseChar.gd` (so valor; Object pulado; Array/Dictionary com duplicate(true)); lista em cache por script. Liga com `CHAR_VARS`/opcao de assento `char_vars`. Vale pra vanilla tambem (ex.: `Robot.copy_to` leva armor_active, magnet_ticks_left, flying_dir...).
- `OBJ_TAIL_TICKS`/`obj_tail`: cauda da sim enquanto um objeto do evaluee que JA existia esta fora do estado de antes (Stand executando ordem). Peso PROJ_TAIL_WEIGHT 0,5. Sozinha nao muda nada (Stand nem agia).
- Depois da correcao (1 partida Diavolo x Cowboy, Hard): Stand age no ghost (Punch +18 ticks de cauda e volta pra Wait), 6/41 sims de comando com dano (antes 0); Cowboy terminou com 144 HP (antes 592); decisao mediana 572 ms (antes 1131).
- A/B espelho v5 (char_vars 1 + obj_tail 40) x v4, `queue_v5_ab1.json`, `out/20261209-100109`, PARADO a pedido em 21/48: v5 13/21 (62%), HP +206/partida. Diavolo 2/2 +607, Undyne 2/2 +942, Robot 2/3 +367, Wizard 2/4 +100, Mutant 1/2 +24, Cowboy 2/4 0, Chara 1/2 0, Ninja 1/2 -161. 0 crash. Pequeno demais pra decidir; padrao continua v4 (CHAR_VARS=0, OBJ_TAIL_TICKS=0).
- Proximo: usuario vai baixar mais mods de personagem pra testar a logica geral; depois completar o A/B (40+ por braco).
- **Escopo (usuario, 2026-12-09):** papel do mod = IA ver e escolher todos os golpes. Crash/bug no codigo de mod alheio nao se arruma: anota e tira o personagem do lote. So e nosso quando o GHOST diverge do jogo real.
- **Lote travado (boot_hang 20/20):** jogo novo (08/12) tem portao de crash no ModLoader: abertura que nao termina o boot deixa `lastLaunchOk:false` em `%APPDATA%/YourOnlyMoveIsHUSTLE/modded.json`; a seguinte abre sem mods e grava `modsEnabled:false`. Matar lote no meio (ou jogos paralelos ainda carregando) dispara. `run_batch.launch_gate` agora grava `{"modsEnabled":true,"lastLaunchOk":true}` antes de cada abertura.
- **Mods ligados:** 6 de personagem que estavam `.zip.off` religados (_tri_char_codex, _FuriousEmyDelta, _Goon, PROJECTCATCH, Yharim, _NewOldBeast) + 14 baixados hoje. Fora: MultiHustle, AIController (IA original), StageWaterMod. Roster 25 (20 de mod). `_Goku` = "Hope", `_Sooz` = "Unchained Drake".
- **Relatorio por botao:** `tools/analysis/move_usage.py <out> [md]` (precisa `log_p1`): usado / visto / cego (simulado >=3x, nota nunca >5) / cortado / nunca_visivel. Novos x novos (`out/20261209-104420`, v5): `docs/golpes_mods_novos_2026-12-09.md`. Kit visto em 64-76% (Gyre, DiegoAW, Guy, Lash, Drake). Cegos proprios = buff/modo (DiegoAW Timestop, Lash Unstoppable, Vessel Awakening). Vessel JJS: 26 golpes nunca disponiveis = kit do Sukuna, liberado por `host.awakened` (Sukunastate.is_usable) que o Awakening liga.
- **Build 109-ghostaudio:** `ObjectState.setup_audio` e `call_deferred`; ghost nasce e simula no mesmo frame -> `sfx_player` null. CalamityMod `DashForward._enter` chama `sfx_player.play()` sem guarda -> crash (2 dumps, pilha confirmada). `game.gd _ai_ready_audio` prepara audio dos states dos lutadores do ghost a cada copia e de todo objeto que nasce no ghost (`on_object_spawned`). Calamity x Guy: antes 4/4 crash, depois ok (mas 38 min, 3,1 s/decisao -> fora do A/B grande).
- **Simon:** crasha/trava nos proprios golpes (KickUp, MechaPunch, DiggingExpertise) tambem na v4 pura. Fora do escopo, tirado das filas.
- **Build 110-unlock:** `UNLOCK_MIN` (opcao `unlock_min`, padrao 0): golpes de dano usaveis (is_usable) na categoria do lugar (chao/ar) no inicio x quando o evaluee fica livre; >= UNLOCK_MIN novos = bonus de setup (SETUP_BONUS_WEIGHT x dano). O bonus §64 so via categoria de cancel nova, nunca flag de modo.
- Rodando: `queue_vessel_unlock.json` (checagem) e `queue_v5full_ab1.json` (espelho v5 = char_vars 1 + obj_tail 40 + unlock_min 3 x v4, 22 personagens, 44 partidas).
- **Vessel com unlock_min 3** (`out/20261209-114911`, 2 partidas): escolhe Awakening, kit usado 25 -> 45/68, nunca_visivel 26 -> 5 (Domain, WCS + CounterAttack). 2/2 vitorias.
- **A/B rodada 1 v5 completa x v4** (`out/20261209-115426`, espelho, 22 chars, 1 semente): 42 ok, pair score **0,450 +-0,072** (z -0,7), HP/par -138 +-201. Sem ganho. Muitos pares 0,5/HP 0 (confronto desequilibrado nao informa). Crashes: Delta x Delta 3x (abaixo), Diavolo x Diavolo 1 crash + 1 hang sem dump.
- **Build 111-datashape:** crash do Delta = nosso. `DeltaBlasterSpawn._frame_2` le `data.Aim.x`; o painel (BlasterSummon.gd, get_data proprio, filhos Aim + CPUParticles2D) manda `{"Aim":{x,y}}`, a varredura `get_data_structure` desembrulha painel com 1 controle reconhecido e mandava `{x,y}`. `_match_data_shape` (get_option_data): formato de referencia = get_data() do proprio painel (cache por cena); variante com outras chaves -> embrulha na chave unica ou vira o data padrao. Delta: DeltaBlasterSummon simulado 90x sem crash, nota ate 151 (`out/20261209-131226`, 4/4 ok com vanilla). Delta tambem tem kit transformado nunca disponivel (Transform*, *2: 55/136).
- Rodando: A/B rodada 2 (`queue_v5full_ab2.json`, sementes 21000, build 111).
- **A/B rodada 2** (`out/20261209-131910`, sementes 21000, build 111, 44/44 ok, 0 crash): pair 0,477 +-0,077. **Rodadas 1+2 (42 pares):** pair **0,464 +-0,052** (z -0,7), HP/par -47 +-138: v5 completa nao e mais forte. Ganham Alonso 1,00, Diavolo 1,00, Guy/Mutant/Vessel/Wizard 0,75; perdem Ninja/DiegoAW/Gyre 0,00, Cowboy/Robot/Knight/Undyne 0,25. Suspeita: unlock_min (parcial so char_vars+obj_tail tinha 13/21). Proximo: `queue_v5nounlock_ab1.json` (char_vars+obj_tail, sementes 20000 = mesmas da rodada 1).
- **A/B v5 sem unlock** (char_vars+obj_tail, `out/20261209-141503`, sementes 20000 = mesmas da rodada 1): 43 ok, pair **0,548 +-0,048** (z 1,0), HP/par -19 +-128. Mesmas sementes com unlock deram 0,450: unlock_min custa ~0,1 de pair score, fica desligado (so para teste de kit). Alonso x Alonso 1 crash + 1 hang sem inflight nem dump (igual Diavolo 11-1/11-2 da rodada 1: morte fora da sim, sem pilha, nao diagnosticavel). Rodando rodada 2 sem unlock (`queue_v5nounlock_ab2.json`, sementes 21000).
- **A/B v5 sem unlock rodada 2** (`out/20261209-151054`, sementes 21000, 44/44 ok): pair 0,568 +-0,060. **Rodadas 1+2 (43 pares): pair 0,558 +-0,038 (z 1,5), HP/par +76 +-107.** Contra v5 completa nas mesmas sementes (0,464): unlock_min confirmado como perda. Ganham Diavolo/Ninja 1,00, DiegoAW/Wizard/Drake 0,75; perdem Gyre/Lash/Robot 0,25. Ainda abaixo de z 2 (criterio do EXT §80): rodando rodada 3 (`queue_v5nounlock_ab3.json`, sementes 22000) antes de virar padrao.
- **A/B v5 sem unlock rodada 3** (`out/20261209-161433`, sementes 22000): SPRT parou cedo em H0 (12 pares, pair 0,375). **Total 3 rodadas, 55 pares: pair 0,518 +-0,037 (z 0,5), HP/par +12 +-97 = empate.** Conclusao: char_vars+obj_tail nao dao forca; ficam DESLIGADOS por padrao (servem p/ uso de kit: Diavolo Stand, Vessel). Rodadas 1-2 (0,558) eram ruido. Robot 0,17 em 3 pares = unico sinal de perda. Alonso x Alonso: crash + hang (12 s/decisao) em 2 das 3 rodadas sem unlock, sem dump/inflight; nao diagnosticado.
- **Robot (perda 0,17) = ruido.** Robot tem quase tudo em `extra_state_variables` (Robot.tscn); char_vars so acrescenta fly_fx_started, step_count, can_unlock_gratuitous (conquista), hit_with_loic (sem uso), chainsaw_arm_ghosts. Escolhas do Robot com/sem v5 (564 decisoes cada, 3 rodadas): mesma distribuicao (Continue 16/14%, SideKick 7/11%, ParryHigh 9/7%...), mesmo tempo (1814/1835 ms). **Bug achado e corrigido (build 112-charvarobj):** char_vars copiava Array com nos do jogo real (`chainsaw_arm_ghosts`), a sim do Chainsaw mexia nos sprites da partida real. `_ai_has_object` pula Array/Dict com Object. Robot x Robot e Diavolo x Robot ok com char_vars (`out/20261209-223442`).
- **Uso de kit com char_vars+obj_tail, build 112** (`out/20261209-225239`, 17 chars de mod, cada um p1 uma vez, 17/17 ok; relatorio `docs/golpes_kit_v5_2026-12-09.md`): cego 0-14 por personagem (Alonso 0, Goon 1, Drake 1, Knight 2, Delta 14, Chara 8, Undyne 7, Diavolo 6). Pendencias reais: Hope e YOMI CATCH.
- **Hope (_Goku) desistia no 1o turno = nosso.** Golpe "No Escape" titulo "No Escape (FORFEIT)": frame 0 da 500 de hitlag ao oponente + invulneravel, frame 170 `host.hp = 0` (alem do horizonte da sim). A sim so via a parte boa; Hope morria com 3-4 decisoes em toda partida. **Build 113-noforfeit:** `_apply_batch_blacklist` (roda em todo modo, nao so lote) poe em states_to_ignore todo estado cujo titulo/nome tem "forfeit"/"surrender". Casa so Hope "No Escape" e o Forfeit vanilla (varredura de todos os zips do Workshop + vanilla).
- **YOMI CATCH (PROJECTCATCH) = minijogo de tiro ao alvo, nao lutador:** so tem Continue, lanca orbes. Nada a enxergar; fora do escopo.
- **Alonso x Alonso: nao e a v5.** `queue_alonso_split.json` (`out/20261209-231734`): v4 pura crasha igual (1-1/1-2 identicos: t=1004, hp 690x119, decisao `minion_skydrop` x `Lighting_Fixture`, inflight vazio = morte no jogo real, nao na sim). Com `--procdump always` desde a abertura trava antes da 1a decisao (8/8 hang), por isso procdump agora e preso por pid 90 s depois de abrir (`crashdumps/alonso_crash`).
- **Hope conferida no build 113** (`out/20261209-234559` 2-1): Hope x Chara ok, partida inteira (Kamehameha, Solar Flare, Meteor Smash, Kiai Cannon, Grab...), nunca mais No Escape.
- **Alonso x Alonso = fora do escopo.** Dump com procdump preso 90 s depois (`crashdumps/alonso_crash`, 1,9 GB): pilha `CollisionBox.overlaps` <- `BaseChar.tick` <- `Tin_Rye_Alonso/.../Alonso.gd tick` <- `game.tick` <- `simulate_one_tick` (nosso override so conta ticks e chama o vanilla) <- `ghost_tick`. Reproduz com v4 pura, inflight vazio (nao e sim da IA), deterministico (t=1004). Colisao nula dentro do tick do proprio mod. Alonso fica no lote so contra outros (Alonso x outro rodou ok 2x no kit). Truque util: `--procdump always` faz Alonso travar na abertura; prender procdump -e -ma por pid depois do boot funciona.
- **Delta "cego" 14 = falso alarme.** Os golpes de curta distancia (Kick, Knee, Overhead, Axe, ChildU...) tem nota NEGATIVA na sim (Kick -147 a -2): a IA ve o golpe e ve que perde a troca; nao e divergencia. `move_usage.py` agora separa **perde** (nota nunca > 5 e ja negativa) de **cego** (nota sempre 0-5). Relatorio regenerado (`docs/golpes_kit_v5_2026-12-09.md`): cego real sobra so OffensiveBurst/InstantCancel (vanilla, situacional) e Chara MercyStart (poupar, sem dano). Kit v5 ve praticamente tudo que fica disponivel.
- **Delta nunca_visivel 54 = kit transformado travado por progressao.** Transform* exige `host.Fists and not Install and <traco de alma> and Magic >= 100` (Transform.gd is_usable); os *2 (Overhead2, Axe2...) e Blast* sao do modo transformado. Mesmo caso do Vessel: golpe de modo, horizonte da sim nao ve o ganho; unlock_min resolve o uso mas custa forca (§87 A/B). Limite conhecido, nao corrigido.

## 88. Revelacao (em desenvolvimento) e pacote para a Steam (2026-12-10)

- **Revelacao da jogada da IA (build 114):** prototipo em game.gd (`ai_reveal_arm`, override de `process_tick` que segura o turno 800 ms quando os 2 lados ja escolheram; aura colorida pelo tipo de golpe atras do personagem + letreiro com golpe, mira, DI, finta, reverso). Tingir o personagem com modulate escondia ele dentro do disco; aura via Polygon2D como 1o filho. Pedido real do usuario era outro: **brilhar no painel os botoes que a IA escolheu**. Fica **EM DESENVOLVIMENTO**: fora do menu, `reveal = false`; so o lote liga (opcao de assento `reveal`, `queue_reveal.json`).
- **Envio para a Steam:** o uploader do jogo (modloader/workshop_uploader/ModUploader.gd) le `%APPDATA%/YourOnlyMoveIsHUSTLE/modupload/`: um `.zip`, `preview.png` e `workshop_data.json` {name, desc, id, tags}; id vazio = item novo. Pasta montada com EnemyAI.zip (build 114), capa 640x360 tirada do demo.mp4 e descricao em BBCode (ingles). Tags: Tweaks, Clientside, Contains AI Code. `_metadata` 1.1.0 com link do GitHub. `requires` continua `[""]`: o ModLoader ignora soupModOptions como dependencia; o "Required item" tem que ser marcado na pagina da Steam depois do envio.
- Codigo do lote/stream/observador fica no zip: tudo e preload, tirar exigiria mexer em codigo que roda; inerte sem YOMI_BATCH. Zip 125 KB.
- Pacote final conferido: Cowboy x Ninja (Medium x Hard) e Guy x Gyre ok (`out/20261210-083056`).
- **Uso de kit na configuracao publicada** (build 114, char_vars/obj_tail OFF, `out/20261210-101050`, 17 chars, 16 ok; relatorio `docs/golpes_kit_publicado_2026-12-10.md`): usado 38-74% do menu (Gyre 74%, Drake 71%, Goon 69% ... Chara 40%, Delta 38%), praticamente igual ao relatorio com v5 ligada; cego real so OffensiveBurst/InstantCancel. Hope 5 -> 39 golpes (fix do forfeit). Diavolo sem char_vars usa 12 comandos do Stand (KCRock, KCUppercut, KCRush...; nota ate 112): o Stand cego de §87 nao aparece mais nesta partida (1 so registrada; v5 nao e necessaria para ele). Incidentes: Diavolo x Alonso crash na sim de `minion_toss` do Alonso e hang em `KCRock` (Alonso = mod com crash proprio, §87).

## 89. Erros cometidos e como nao repetir (2026-12-10, builds 115-119)

### 89.1. Apontados por dev de mod (o mod publicado 1.1.0 tinha os 3)

| Erro | Efeito | Regra daqui pra frente |
|---|---|---|
| `._ready()` e `._process(delta)` no game.gd (e no EnemyLocalCoop) | Godot 3 ja chama `_ready/_process/_physics_process/_enter_tree/_exit_tree/_input` de TODO nivel da heranca (call_multilevel). O super rodava o do jogo **2x**. O proprio arquivo ja sabia disso pro `_physics_process` (comentario) e mesmo assim chamava os outros | Nunca chamar `.` em callback do motor. So em metodo comum (`process_tick`, `on_player_acted`...). Trava: `tools/tests/test_clientside.py` |
| Observer e `enemyai_stats.jsonl` gravando em `D:/dev/yomi hustle/...` em toda partida | No PC de quem baixou: erro de arquivo ou pasta criada no D: da pessoa | Log de desenvolvimento so com `_ai_dev_logs()` (lote ou `user://enemyai_dev.flag`, criado so nesta maquina). Nada de caminho absoluto fora disso; se precisar, `user://` |
| `game.gd` (extensao global) mudando a partida real online | `_ai_fix_objs_map_nulls` no `simulate_one_tick` REAL troca nulo por lutador so neste PC = risco de dessincronia; IA e Observer criados online. E o `_metadata` dizia `client_side: true` | Online (`Network.multiplayer_active`) todo override passa direto pro vanilla (`_ai_online()`). Override novo em game.gd = guarda online obrigatoria, coberta pelo teste |

Antes de publicar na Workshop: `python tools/tests/test_clientside.py` + suite toda.

### 89.2. Varredura golpe por golpe (`tools/batch/sweep.py`): falsos positivos que custaram rodadas

1. `set_pos` com float e ignorado: todo golpe saiu da largada (-125/+125, 250 px). Sempre `int`. Conferir no evento (`diag.e0`) que a posicao pegou antes de confiar em 0 acertos.
2. Painel de golpe solto (sem `fighter`, fora da arvore) da `data` nula: `Roll` do Ninja crashou em `RollStartup._frame_2`, `StickyBomb` no proprio `get_data`. Montar como a IA (`activate_action_ui_data`).
3. Forcar golpe que o menu esconde (arremesso fora de agarrao) crasha e nunca acontece em partida: filtrar por botao visivel (`update_buttons`), como `_candidate_buttons_for`.
4. Menu lido no estado `Start` da largada esconde quase todo ataque de personagem de mod (Alonso 224 escondidos, 0 acertos): por o lutador em `Wait` antes.
5. Distancia 0 (os dois no mesmo ponto) crasha o Grab vanilla em `ThrowState._release` em todo personagem: minimo 10 px.
6. Controle vanilla (Ninja) na lista sempre: crash no vanilla = suspeitar do teste primeiro.
7. Primeira sonda do AirGrab crashou no jogo REAL: Stand recem-criado sem `init()` (state nulo).

### 89.3. Ferramenta e processo

- `run_batch.py` rodava `dump_gdstack.py` com `python -I`, que esconde o `minidump` (site do usuario): pilha de crash vinha vazia. Corrigido.
- Edit falhando em silencio depois de `sed` no mesmo arquivo: um deploy saiu sem a correcao (116b) e gastou uma rodada. Conferir o diff/grep antes do deploy.
- Teste em primeiro plano com `timeout` morre no limite e mata o resultado: lote longo sempre em segundo plano.
- `--gap 3` entre aberturas deu `boot_hang` em 5 personagens com 10 jogos; 6 s + reabertura automatica no `sweep.py`.

### 89.4. **GHOST DIFERENTE DO JOGO REAL: TODOS OS CASOS JA CONSERTADOS** (a classe de bug que mais custou)

> **Regra:** o ghost e REAPROVEITADO entre simulacoes (o original do AxNoodle fazia `free()` + `instance()` a cada sim: lento, mas sempre limpo). Entao **todo estado que o `copy_to` vanilla nao leva fica velho ou nulo no ghost.** Personagem de mod guarda estado em variavel propria, objeto criado por `call_deferred`, formato proprio de `data`. Na sim isso vira metodo em NIL = processo morto (release), ou IA cega.
>
> **Ao ver crash so com IA:** rodar o mesmo caminho na partida real (`tools/batch/sweep.py <char> --real`). Crasha so no ghost = **nosso**. Crasha nos dois = do mod alheio (anota e tira do lote).

| # | Build | Caso | O que ficava diferente no ghost | Efeito | Conserto |
|---|---|---|---|---|---|
| 1 | 53 | golpe em andamento | `fast_copy_to` nao copiava `game.current_tick` nem as variaveis do state atual | golpe do oponente "voltava ao inicio" na sim; IA atacava oponente ocupado e tomava 33-203 de dano | copia `current_tick` + `current_state.copy_to` |
| 2 | (herdado) | `objs_map` com NIL | `fast_copy_to` do Workshop planta `null` pra objeto descartado | metodo em NIL = crash | `_ai_fix_objs_map_nulls` poe um lutador vivo no lugar (ghost e partida real offline, `simulate_one_tick`; online desligado). O `null` deixou de ser plantado no build 134 (§95) |
| 3 | 108 | Diavolo: Stand inerte | `fighter_fast_copy` nao chama `copy_to` do personagem: `kingCrimsonID` null | comando do Stand virava nada na sim; IA nunca usava o Stand | `_ai_copy_char_vars` (variaveis abaixo de BaseChar.gd, so valor) |
| 4 | 109 | som nulo | `ObjectState.setup_audio` e `call_deferred`; ghost nasce e simula no mesmo frame: `sfx_player` null | CalamityMod `DashForward._enter` -> `sfx_player.play()` = crash | `_ai_ready_audio` prepara o audio na hora |
| 5 | 111 | Delta: formato do `data` | painel com `get_data` proprio manda `{"Aim":{x,y}}`, a IA mandava `{x,y}` | `DeltaBlasterSpawn._frame_2` le `data.Aim.x` = crash | `_match_data_shape` respeita o formato do painel |
| 6 | 115 | **Diavolo AirGrab (crash do usuario)** | copia rapida: `kingCrimsonID` null no ghost | `Diavolo.OnAirGrab` -> `kc.set_pos` em NIL = ACCESS VIOLATION | personagem de mod usa o `copy_to` completo (`ai_copy_to_ghost`) |
| 7 | **120** | **Alonso PinSummon** | `copy_to` vanilla nao leva variavel propria: `dolls` ficava com bonecos de sims anteriores ja liberados | `Alonso.tick` -> `get_pos()` em boneco liberado = crash (2/2; partida real 0) | copia completa tambem passa as variaveis proprias, trocando cada objeto pelo do ghost via `obj_name` (`_ai_ghost_obj`) |
| 8 | 113 | Hope "No Escape (FORFEIT)" | nao e copia: o `hp = 0` cai no frame 170, alem do horizonte da sim | a sim so via a parte boa; Hope desistia sozinho | `_apply_batch_blacklist` ignora estado com "forfeit"/"surrender" no titulo ou nome |
| 9 | 134 | campos so do ghost | `ghost_blocked_melee_attack` e os outros `ghost_*` nao entram em copia nenhuma | depois do 1o bloqueio simulado, `get_block_data` devolvia o timing do golpe anterior sem simular | zerado no inicio de `ai_copy_to_ghost`, por codigo nosso desde o 135. O 134 chamava `reset_ghost()` do jogo, que existiu so de 2026-12-20 a 12-21 (§96) |
| 10 | 134 | `_enter` no ghost | `change_state` roda `_enter`, que mexe nos dois lutadores (invulnerabilidade, combo, momentum) | sim das acoes reais batia com o jogo em 95,4% dos turnos | re-sync de variaveis de estado e velocidade depois das duas copias: 100% (§95) |
| 11 | 134 | ghost andando sozinho | `_process`/`_physics_process` ligados no ghost | 2.439 a 6.582 ticks por partida entre decisoes | desligados em `setup_ghost_game` (§95) |
| 12 | 134 | Prediction desligado | ghost herdava `prediction_enabled` false do menu vanilla | IA cega com a opcao desligada | ghost liga sempre (§95) |

**Casos 13 a 24 (builds 141-152): §97.6. Casos 25 a 41 (153-170): §98.** O reaproveitamento de objetos, que aqui era 99,7% fiel e ficava desligado, foi refeito no 145 e esta ligado (§97.5).

**Teste que pega essa classe:** `tools/batch/sweep.py` (todo golpe de todo personagem, 8 posicoes, ghost reaproveitado igual a IA) + `--real` pra separar nosso de alheio. Rodar antes de publicar, sempre que mexer na copia do ghost.

## 90. Kit completo por personagem: varredura em 5 camadas (2026-12-14/15, builds 122-126)

Pergunta: todo golpe de todo personagem executa? Medido por `tools/analysis/kit_audit.py`
(dump de todos os estados + grafo estatico de cancelamento) cruzado com as varreduras.
Relatorio: `docs/auditoria_kit_2026-12-15.md`. 22 personagens, 1434 botoes, 0 crash em todas.

| Camada | Como | Pendentes depois |
|---|---|---|
| Golpe sozinho, chao e ar (build 122) | `sweep.py` | 625 escondidos |
| Cadeia A>B (build 123) | `sweep.py --chain` (B so aparece dentro de A) | 387 |
| Estado forcado (build 125) | `--chain X --force`: A entra por change_state (Hold, Knockdown, sub-estado de mod) | 251 |
| Contexto de batalha (build 126) | `--ctx`: apanhando (Burst) / errou (WhiffInstantCancel) / Brace | 146 |

Armadilhas achadas:
- Hold/AirHold so aceitam comando no tick 0/1: varredura forcada le o menu antes do 1o tick.
- `busy_interrupt` (menu "ocupado": BusyNormal > WhiffInstantCancel) e ligado pelo `_process`
  vanilla quando chega a vez do oponente, NAO pelo `simulate_one_tick`. Sim que nao emula isso
  nunca ve WhiffInstantCancel. Vale para a IA tambem: conferir se o ghost da IA ve esse menu.
- CounterAttackHi/Low/Grab (Brace) exigem `brace_enabled` = regra da partida, desligada por padrao.

Sobram 146: recurso proprio 92, postura 52, 2 so codigo (Cowboy Holster, HardCounterHit).
Os 26 "supers de mod escondidos" eram recurso: is_usable lido no fonte (Delta Install/Magic/
Fists, Yharim charge/install, Vessel chants/WCS, Undyne determination, Cowboy has_gun, Wizard
pedra em campo). A auditoria agora classifica pelo why.usable da varredura (parado, barra
cheia), nao pelo usable do dump (tirado antes de encher a barra). Fora disso: 68 opcoes do painel extra e 278 estados de
ataque sem botao nunca exercitados.

Camada 5 (build 127-unlock, `sweep.py --unlock`, mapa de `tools/analysis/unlock_map.py` lendo o
is_usable do fonte: zip da Workshop ou .pck): poe no lutador a var que libera (so bool/int/float
do mesmo tipo) e stance = allowed_stances[0]. 0 crash. Pendentes 146 -> 56 (recurso 33, postura 21,
so codigo 2). Sobram: Vessel 19 (todos herdam Vesselstate.is_usable `awakened == false` e mesmo
assim escondidos -- condicao fora do is_usable lido), Chara niveis 2/3 (current_level exato),
Wizard Launch (precisa da pedra em campo = objeto), Alonso Pull/Ripline (corda presa).

Camada 6, painel extra (build 128-extra, `sweep.py --extra tools/batch/queues/extra_2026-12-15.json
--pos chao10 --pos ar10`, relatorio `tools/analysis/extra_effect.py` -> `docs/painel_extra_2026-12-15.md`):
68 opcoes de 15 personagens, 1 processo por opcao trocada + 1 com padroes, todos os golpes
visiveis. 0 crash. 20 opcoes mudam acerto/dano/duracao de algum golpe (Chara tele_domain 16 golpes,
Mutant juke_dir 11, Ninja release 9, Chara preload 9, Wizard fast_fall 8, Robot drive_cancel 3,
The Knight Sway* 2-3...). 48 sem efeito visivel na varredura de 1 golpe: dependem de objeto em
campo (bomba, orbe, minion, Stand), de turno seguinte ou sao cosmeticas (song, play_music, honk).
A IA ja le o painel desde o build 78 (`_panel_variants`, §67b A/B neutro); uso real medido em
`out/20261210-101050` + `out/20261211-085949`: 17 em ~5 mil decisoes (Chara preload, Mutant juke, Wizard hover).

### 2026-12-16: testes de fechamento (build 128-extra)
- Repro do crash do §82 (`queue_crash3.json`, `out/20261216-102656`): 3/3 ok. Junto com ~500 partidas
  vanilla sem crash depois do build 92 (§83), o crash do `WhiffInstantCancel` conta como fechado pelo
  piso `NO_SCORE`/`_lacks_data`. Crashes depois disso sao so com personagem de mod (fora do escopo).
- 38/38 testes estaticos `tools/tests` ok.
- §85 ja respondeu a "build 89 x crua": v4 perde 4/20 com 1,5 s, empata 10/20 com 6 s.
- Aberto, nao feito: `_ext_value` (`AIController.gd` ~3972) trata o lado preso (`b_stuck` = formula do
  `busy_interrupt` vanilla) como sem saida, mas no jogo real ele pode usar `WhiffInstantCancel` se tiver
  burst. Vies otimista no punish da extensao. Mudanca de motor: exige A/B em espelho.
- Prova adiada do `SPAWN_SLOT` (§83; `queue_slot100.json` intercalada por seed, `out/20261216-104338`,
  100/100 ok, 0 crash): com opcao 49/100, par 0,490 +-0,048 (z -0,21), HP/par -21 +-122. SPRT parou
  sem decidir (LLR -2,6 em 50 pares). **Neutro.** Por personagem nenhum sai do ruido (Mutant 0,60,
  Ninja 0,40, Wizard HP/par -266). Fica como esta: padrao **0** desde o build `98-slot0` (§86). [corrigido 2026-12-20: aqui dizia
  "fica ligado", mas o codigo tem `SPAWN_SLOT = 0`.]
- `EXT_ESCAPE` (build `129-extesc`, padrao 0): na extensao (`_ext_value`), lado preso com fuga usavel
  no menu "ocupado" (`_busy_escape`: `busy_interrupt_into`, ex. WhiffInstantCancel) deixa de contar
  como preso. A/B espelho `queue_extesc.json` (`out/20261216-140704`, 61 ok, 0 crash): SPRT **H0** em
  30 pares, par 0,492 +-0,042, HP/par -14 +-97. Muda decisoes (pares fora de 0,5: Wizard 0,25,
  Robot 0,67), mas sem ganho. Fica 0; o vies otimista do punish nao custa forca mensuravel.

## §91 SPSA dos pesos de avaliacao (2026-12-17, build `130-spsa`)
Pedido do usuario: frente A4 do plano (pesos a mao). Metodo: SPSA estilo fishtest (`tools/batch/spsa.py`),
11 pesos em escala log (`DAMAGE_WEIGHT_DEALT` fixo = ancora de escala), cada par = theta+cDelta x theta-cDelta
no mesmo personagem e semente, lados trocados; y = saldo de HP do par / 1000. c 0,25, a 0,15, 22 rodadas x 6 pares
(132 pares, 4,2 h, 0 falha). Estado/rodadas: `tools/batch/out/spsa_state.json`, log `out/spsa_run.log`.
- Andaram de forma consistente: `COMBO_PROXIMITY_WEIGHT` 9 -> 18,9; `BURST_COST` 40 -> 78,8;
  `V4_OPP_MENU_SHARE` 0,4 -> 0,19; `EXT_W` 1 -> 0,45; `BURST_RANGE_RISK_WEIGHT` 10 -> 14; `METER_BAR_COST` 20 -> 16,4;
  `APPROACH_NUDGE` 3 -> 2,5; `DAMAGE_WEIGHT_TAKEN` 2 -> 1,8. Os outros ficaram perto do padrao.
- Validacao em espelho, ajustado x padrao (`queue_spsa_val.json`, `out/20261217-160015`): SPRT **H1** em 20 pares,
  par 0,775 +-0,077, HP/par +826 +-252.
- Confirmacao sem parada (build 130 com os pesos ajustados de padrao, holder = pesos antigos,
  `queue_spsa_conf.json`, `out/20261217-163538`, 100/100 ok): antigos 0,230 +-0,046 (z -5,9), HP/par -931 +-147.
  Todo personagem a favor do ajustado (Wizard 0,95, Mutant 0,90, Robot 0,75, Ninja 0,65, Cowboy 0,60).
- **Contra a crua** (`queue_spsa_crua.json`, `out/20261217-175302`, 40 ok, holder = crua): crua 0,762 +-0,067,
  HP/par +817. A v4 ajustada faz 0,24 contra a crua, igual ao 0,20 do §85. **O ganho contra a v4 antiga nao
  aparece contra a crua**: o SPSA em espelho aprendeu a bater a v4 antiga, nao forca geral medida.
- Pesos ajustados ficam padrao no build 130 (ganham da v4 antiga, empatam com ela contra a crua). Nao publicado na
  Workshop. Proximo: SPSA contra a crua (theta+ e theta- jogam contra a crua, mesma semente), partindo destes pesos.
- **SPSA contra a crua** (2026-12-17/18, `spsa.py --opp crua --init-from out/spsa_state.json`, 12 rodadas x 6 Delta x
  4 partidas, 72 Delta, 5 h, 0 falha; estado `out/spsa_crua_state.json`). Pesos finais theta_c em
  `tools/batch/queues/theta_crua_weights.json`: `DAMAGE_WEIGHT_TAKEN` 4,3, `COMBO_PROXIMITY_WEIGHT` 30,4,
  `PUNISH_BONUS` 21, `FRAME_ADVANTAGE_MODIFIER_V3` 6, `BURST_COST` 45,9, `METER_BAR_COST` 24, `V4_OPP_MENU_SHARE` 0,40,
  `EXT_W` 0,31 (resto perto do 130).
- Validacao, mesmas sementes 32000-32015, holder = crua: theta_c x crua `out/20261217-233139` + `out/20261218-030926`
  (80 pares, crua 0,675); 130 x crua `out/20261217-175302` + `out/20261218-005714` + `out/20261218-043632`
  (80 pares; ultimo lote interrompido a pedido do usuario em 63/80 e completado em `out/20261218-055603`).
  Pareado nos 80 pares: crua 0,675 x theta_c, 0,778 x 130. **theta_c melhor contra a crua: par +0,103 +-0,051
  (z 2,0), HP/par +439 +-151 (z 2,9).** Por personagem (HP/par): Ninja +1298, Robot +399, Mutant +356, Wizard +138, Cowboy +3.
- Mas theta_c x 130 em espelho (`out/20261218-013143`, 60 pares, sem decisao do SPRT): par 0,492, HP/par -268 +-137
  (z -2,0; Mutant -1467, Ninja +665). Nao transitivo: theta_c joga melhor contra a crua e um pouco pior contra o 130.
- Estado: build 130 instalado com os pesos do SPSA em espelho; theta_c **nao** e padrao. Decisao pendente
  (usuario): trocar o padrao para theta_c (a crua e referencia externa, mais perto de humano que o espelho) ou manter.
- **Decisao do usuario (2026-12-18): theta_c vira padrao, build `131-spsac`.** Os 11 pesos do SPSA contra a crua estao
  em `AIController.gd` (comentario `§91 SPSA crua`). Deploy ok, 38/38 testes, smoke 2/2 (`out/20261218-075050`,
  cfg com os novos valores). Nao publicado na Workshop. `spsa.py` continua com os padroes antigos em `PARAMS`
  (x = log em relacao a eles); para um SPSA novo partindo do 131, usar `--init-from out/spsa_crua_state.json`.

## §92 Sonda de alcance `REACH_PROBE` (2026-12-18, build `132-reach`, padrao 0)
Achado ao ler guias de modding (`docs/NOTAS_COMUNIDADE_MODDING.md`): golpe de mod que move a hitbox por codigo
(`h.x = oponente - eu`) ou teleporta no `_enter` tem alcance estatico (`.tscn`) mentiroso, e o pre-filtro da fase 1
(`_phase1_sweep`, corte "alcance") descarta o golpe sem simular. Logs antigos: Chara `Severence` cortado 76/101.
- Mudanca: com `REACH_PROBE` = N > 0, golpe cortado por alcance e simulado ate N vezes por partida (chave
  "id|golpe"); se a sim der dano, vai pra `_reach_live` e nao e mais cortado. Diag `log_p1`: `sonda_acertou`,
  `sonda_errou`, `alcance_livre`.
- Vanilla (`out/20261218-081241`, Wizard/Ninja/Mutant espelho, N 3): 247 sondas, **0 acertos** -- corte vanilla
  correto, sonda inofensiva. Mods: as 10 partidas falharam com `char_missing` porque o **Steam estava fechado**
  (`mod_load.log`: `workshop subscriptions: 0`; personagem de mod so carrega com o Steam aberto). Falta rodar
  com Steam aberto (`queues/queue_reach_meas.json`) e A/B.

## §93 Teste do caminho contra humano no lote: `fake_human` (2026-12-18, build `133-fakehuman`)
Pedido do usuario: "teste humano" robotico. Opcao de lote `fake_human` = assento do humano falso:
`game.gd` cria **um** AIController sem `ai_id` (o caminho normal contra pessoa, assento lido das opcoes do mod) e
`FakeHuman.gd` joga o outro assento pela interface: espera 50-2500 ms, escolhe botao visivel e habilitado do
painel, emite `was_pressed` (igual ao clique) e chama `_on_submit_pressed` (igual ao Select). Painel de turno
ligado (`no_turn_ui` false). `human_difficulty` forca a dificuldade (o resto do caminho igual). Evento `human`.
- `queue_fakehuman.json` (Easy = dificuldade salva nas opcoes do usuario; motor frame so no nome: ate o 133 o
  Easy contra humano rodava a v4, ver §95) `out/20261218-083928`:
  5/5 ok. `queue_fakehuman2.json` (Medium/Hard/Boss, motor sim-v4) `out/20261218-084919`: 15/15 ok.
  **20/20 sem crash nem trava**, IA no assento 2, IA vence 20/20 do humano aleatorio (HP +1145 a +1392).
- Cobre o que o lote nao cobria (§86, memoria batch_misses_human_path): ai_id vindo das opcoes, painel de turno
  real, envio humano em momento aleatorio contra a thread da IA. Nao cobre: mouse/teclado de verdade, undo,
  painel de dados com escolha nao padrao, partida online.

## §94 Resumo da sessao 2026-12-17/18 (builds 130-133)
Ordem do que foi feito (detalhe nas secoes citadas):
1. **SPSA dos 11 pesos de avaliacao** (`tools/batch/spsa.py`, §91). Espelho (132 pares): ganha do padrao antigo em
   espelho (0,775 / 0,230 na confirmacao) mas **nao transfere** contra a crua. SPSA contra a crua (72 deltas, 5 h)
   = theta_c: contra a crua, par +0,103 +- 0,051 e HP +439 +- 151 sobre o 130 (80 pares). Build 130-spsa (espelho),
   depois **131-spsac = theta_c padrao** (decisao do usuario).
2. **Guias de modding do Discord** filtrados para a IA: `docs/NOTAS_COMUNIDADE_MODDING.md`.
3. **Sonda de alcance `REACH_PROBE`** (build 132, padrao 0, §92): vanilla 247 sondas, 0 acertos (corte correto).
4. **Humano falso no lote `fake_human`** (build 133, `FakeHuman.gd`, §93): 20/20 sem crash, todas as dificuldades.

Commits (locais, **sem push**): 37b0d81, 1b7fe6a, 747f9af, bb10872, 36cfc43, dd4ebca (+ este). Build no jogo:
133-fakehuman. Workshop continua no 1.1.0 (§88): nada disto foi publicado.
Filas `queues/spsa_r*.json` e `spsa_cruar*.json` sao geradas pelo `spsa.py` a cada rodada: ignoradas no git.

### Aberto
- ~~`REACH_PROBE` com personagens de mod~~: medido no §97 (273 sondas, 0 acertos), fica desligado.
- Dano de follow-up do hit-grab (Hitbox `followup_state`, 37 hitboxes de mod) fora dos dados estaticos.
- Estado `Grabbed` ausente na checagem de combo.
- Distancia v4 x crua (§85) segue; agarroes (A8); bug null-data do EnemyLocalCoop.
- Teste humano real: mouse/teclado, undo, painel de dados nao padrao, online.
- Push dos commits e publicacao na Workshop: decisao do usuario.

## §95 Auditoria geral (2026-12-20, build `134-audit`)
Pedido do usuario: verificar todos os arquivos e o planejamento por erros, com os testes que forem precisos. Lido:
todo o EnemyAI, todo o EnemyLocalCoop, todas as ferramentas; assinaturas dos overrides conferidas com o vanilla atual
(o jogo atualizou em 2026-12-20, buildid 27542235; o 133 no jogo novo: 7/7 ok).

### Bugs achados e corrigidos
1. **Parry sem timing desde o build 111 (inclui a 1.1.0 publicada).** `_match_data_shape` trocava o marcador
   `quick_data_lookup["ParryHigh"] = ["Parry"]` pelo padrao do painel, entao `get_block_data` nunca rodava: todo
   parry saia com timing 1 e altura padrao. 134a: 74/74 parries com timing 1. Corrigido: 63 parries, timing de 1 a
   18 (5 com 1), altura Low em 4.
2. **Grab nunca com Dash desde o 111.** `_match_data_shape` e `verify_data_structure` comparavam chaves com ordem
   (`keys() ==`): toda variante do Grab caia. Agora sem ordem. Nao provado em partida (A/B: 4 Grab em 53 partidas,
   todos Dash false; a v4 quase nao escolhe Grab); coberto por `tools/tests/test_audit_2026_12_20.py`.
3. **"homing" do SuperJump virava direcao fixa** (~0,3% dos usos) quando o 1o uso do painel era em combo e o formato
   ficava no cache. Variante de `quick_data_lookup` em painel vanilla nao passa mais por `_match_data_shape`.
4. **`ghost_blocked_melee_attack` velho no ghost reaproveitado:** depois do 1o bloqueio simulado, `get_block_data`
   devolvia o timing do golpe anterior sem simular. `ai_copy_to_ghost` comeca com `ghost.reset_ghost()` (e
   `ghost_hidden = true`, que o reset religa). **Desfeito pela atualizacao do jogo no dia seguinte, ver §96.**
5. **Easy contra humano nunca foi Easy.** `_decide` so usava o motor `frame` em autoplay; contra pessoa rodava a v4
   inteira com 0% de erro proposital (mais forte que o Medium, que erra 40%). Menu e README dizem "sem simulacao"; os
   testes de nivel (§84) eram so IA x IA. Agora o motor `frame` vale nos dois caminhos; `_frame_data_move` atualiza os
   dois paineis antes (`_refresh_buttons`) e cai pra Continue se o botao nao tem dado.
6. **Ghost andava sozinho entre decisoes:** 2.439 a 6.582 ticks por partida (`_process`/`_physics_process` ligados).
   `setup_ghost_game` desliga os dois.
7. **Prediction desligado no menu vanilla cegava a IA:** o ghost herdava `prediction_enabled` false (176 ms por
   decisao, 75 ticks por sim). `setup_ghost_game` liga sempre: 29,6 sims por decisao, 23,6 ticks por sim.
8. **Copia rapida sem re-sync:** `change_state` roda `_enter` no ghost, e `_enter` mexe nos dois lutadores
   (invulnerabilidade, `reset_combo`, momentum do oponente). `fast_copy_to` re-sincroniza variaveis de estado e
   velocidade depois das duas copias, como o `BaseObj.copy_to` vanilla.
9. `fast_copy_to` (herdado do Workshop) plantava `null` no `objs_map` para objeto descartado: removido.
   `_ai_fix_objs_map_nulls` fica para mod que grave nulo.
10. `_ai_copy_char_vars` deixava no ghost objeto da sim anterior ja liberado: agora zera.
11. v4: celula letal (-999999) envenenava a mistura do regret matching (~0,26% das decisoes): piso
    `V4_LETHAL = -1000`. O retorno de morte do `_eval_move_v3_body` nao tinha `damage_taken` (DI comparava com null).
12. `start_game` engolia o `false` do vanilla (personagem nao carregou; `main` testa `is bool`): agora devolve.
    `fast_start_game` morto removido. Mesmo conserto no EnemyLocalCoop, mais `best_score` inicial abaixo do placar de
    morte (o bug do §83).
13. Ferramentas: `gdcheck.py` saia 0 com problema (o `deploy.ps1` nao parava); `sweep.py` passava o `procdump`
    errado; `spsa.py` tirou `METER_BAR_COST`/`BURST_COST` (so valem com `RES_COST` > 0, que e 0: no §91 eram ruido);
    `hostderefs.py` tinha caminho de scratchpad fixo; docstrings com caminho velho.
14. Opcao de lote nova `match_data` (opcoes da partida do menu vanilla, ex. `{"prediction_enabled": false}`) e evento
    `copy_audit` (o que saiu diferente do real logo depois de copiar).

### Medicoes
- Auditoria da copia (134a) `out/20261220-135630`: 7/7 ok, 1.224 auditorias.
- **Fidelidade** (simular as acoes realmente enviadas e comparar com o que o jogo fez): copia velha
  `out/20261220-141340` 95,4% dos turnos iguais (HP certo em 98,3%; ghost vanilla novo a cada sim: 99,4%). Copiar
  todos os estados ou todas as variaveis do lutador nao mudou nada: nao precisa de copia generica de variavel. Copia
  corrigida `out/20261220-142155`: 207 turnos, **100% iguais**.
- **A/B parry corrigido x antigo** (espelho, v4 Medium, opcao de assento `new134`, `out/20261220-143606`, SPRT
  p0 0,5 / p1 0,6): **H0** em 24 pares (50 partidas, 0 crash; parado na hora em que fechou). Par 0,396 +- 0,074
  (z -1,42), HP/par -156 +- 197. Sem ganho de forca; abaixo de 0,5 mas dentro do ruido. A correcao fica (o
  comportamento antigo era errado). Os pesos theta_c (§91) foram ajustados com o parry quebrado.
- **Lote final `134-audit`** (`out/20261220-191556`, 4 jogos, Steam aberto): **13/13 ok, 0 crash**. Humano falso
  (IA no assento 2): Medium 1/1, Hard 3/3, Boss 2/2, todos com v4; **Easy 2/2 com motor `frame`, 0 sims, ~10 ms por
  decisao** (prova do bug 5; HP final 210 e 1500). Espelhos de mod (Chara, Undyne, Diavolo, Yharim, Sans) todos ate o fim
  (Sans empate por tempo).
- Custo da copia por sim (`resync_ms`/`sims`): Diavolo 58 ms, igual aos builds 115-120 (55-72): o 134 nao deixou a copia
  mais cara. Chara 140 ms (no 114 eram 9 ms, copia rapida): e a copia completa de personagem de mod (build 115); com o
  relogio virtual deu 4,7 s reais por decisao com 4 jogos juntos. Contra humano o prazo real corta as sims.

### Consequencia
Toda medicao desde o build 111 (2026-12-09: §87 em diante, inclusive SPSA/theta_c e crua do §91) rodou com parry sem
timing e Grab sem Dash. O Easy contra humano nunca tinha sido medido.

### Workshop
O pacote local `modupload/EnemyAI.zip` e o `114-reveal` / 1.1.0: tem os bugs 1, 2 e 5 e os do cliente que o README dava
como "corrigidos na 1.1.1" (`._ready()`, log em `D:/dev`, mexer na partida online). A 1.1.1 nunca foi publicada.

### Aberto
- Grab com Dash em partida (amostra do A/B pequena demais).
- Chara: 140 ms por copia (copia completa desde o 115). Sem medicao de Chara entre 115 e 133 pra comparar.
- Reajustar pesos com o parry certo (theta_c): decisao do usuario.
- EnemyLocalCoop (inerte sem MultiHustle): `fast_copy_to` nao copia `game.current_tick` nem zera os `ghost_*`;
  `verify_data_structure` ainda compara ordem das chaves.
- Coinflip do Burst: `Continue` entra na matriz da v4 com nota 0. `_v4_extend` desiste em ~2,7% das decisoes.
- `deploy.ps1` sem argumento empacota o EnemyLocalCoop. A blacklist esconde 3 golpes do Simon_Xee (resolvido, §97).
- `_ai_copy_char_vars` mantem Dictionary com objeto dentro. Nome de arquivo do observador tem resolucao de 1 s
  (partidas paralelas podem colidir; chance baixa).
- Do §92/§94: `REACH_PROBE` com mods, dano de follow-up do hit-grab, `Grabbed` na checagem de combo.
- Commit, push e Workshop: decisao do usuario.

## §96 Avaliacao geral e o jogo que mudou por baixo (2026-12-23, build `136-easy`)
Pedido do usuario: avaliar o projeto todo e continuar os testes.

### 1. A atualizacao do jogo desfez um conserto (build 135)
- O jogo atualizou em **2026-12-21 05:57** (buildid 27562286; a auditoria do §95 rodou no 27542235) e tirou
  `Game.reset_ghost()`, criado na atualizacao do dia 20. O 134 dependia dele pra zerar `ghost_blocked_melee_attack`.
  No release, metodo que nao existe em objeto valido e ignorado sem erro: o bug 4 do §95 voltou sozinho, lote verde.
- Medido no 134 com o jogo novo (`out/20261223-093426`, parado cedo porque decidiu): valor velho em **346 de 390**
  auditorias da copia; timing de parry igual a partida inteira em 3 de 3 assentos (7,7,7,7 / 4,4 / 12,12).
- 135: `ai_copy_to_ghost` zera os dois campos com codigo nosso. `out/20261223-093825`: 7/7 ok, 832 auditorias, **0**
  valor velho, 0 de 11 assentos v4 com timing constante.
- **Trava nova:** `tools/tests/test_vanilla_api.py` le os scripts do jogo instalado (~3 s) e falha se o mod usa nome
  que nao existe mais ou sobrescreve funcao com outra assinatura. Contra o 134 acusa so `game.gd .reset_ghost`. O
  `deploy.ps1` roda ele. **Depois de toda atualizacao do jogo: rodar esse teste primeiro.**
- Resto da atualizacao: 17 nomes sairam, so esse era usado; `BaseObj.copy_to` ganhou `reset_rumble()` (inofensivo).

### 2. Easy parado em parry (build 136)
- O motor `frame` so passou a valer contra humano no 134 (§95, bug 5) e ninguem tinha olhado o que ele faz. Contra o
  humano falso, o Ninja mandou `ParryAfterWhiff` em 84 de 198 turnos. Easy x Easy: Ninja com **721 parries seguidos**,
  a partida inteira, ninguem se mexeu.
- Causa: `Dash.gd` aplica a forca por codigo (`dash_speed * dir_x`), `_state_advance` lia 0, tudo fora de alcance
  empatava em 0 e o parry e o 1o botao da lista. Conserto: `_dash_advance`, e defesa sem ameaca perde o empate.
- Tambem: ameaca so adivinhada (oponente livre com golpe que alcanca) defende uma vez, nao duas seguidas; golpe ou
  projetil ja vindo defende sempre.
- Contra o Medium (40% de erro proposital), mesma semente: Ninja de 61% para **1%** de parry, 15 golpes distintos em
  vez de 10. Cowboy e Robot jogam igual a antes (o empate nao aparecia neles). O Medium continua vencendo.
- O motor `frame` e deterministico: mesma situacao, mesmo golpe. Espelho Easy x Easy entra em sincronia e nao mede nada.

### 3. Ghost da IA recriado a cada turno contra humano (build 136)
- `Main._start_ghost()` libera todo filho do `GhostViewport` a cada turno e a cada clique, e o ghost da IA morava la.
  Contra humano: recriado em 97 de 97 decisoes. O lote nao via porque `no_turn_ui` desliga o painel.
- Agora a IA tem viewport propria: 1 criacao por partida. Ganho pequeno: 32 ms por decisao no vanilla, 42 ms em
  Chara x Undyne (pico 115), de ~1.500. O que muda de verdade: o caminho contra humano fica igual ao testado em lote.
- Medida nova no evento `decision`: `gnew_ms` (tempo criando ghost nesta decisao).

### 4. Pendencias antigas fechadas com dado
- **Grab com Dash:** a v4 mandou Dash em 14 de 17 Grabs no lote final do 134 (antes do conserto, 0).
- **`Grabbed` fora da checagem de combo:** 1.214 de 145.610 turnos (0,8%) e o lado agarrado so tem `Continue`. Nada a fazer.

## §97 Testador de ataques refeito, mods novos e copia rapida pra mod (2026-12-23, builds `137-sweep` a `152-copia`)
Pedido do usuario: rever e melhorar a ferramenta que testa ataque em estado e angulo diferente, testar com os mods
baixados em 12-23, e no fim guardar a partida mais bonita do Archangel.

### 1. Validacao do 136 (`out/20261223-101735`, 10 partidas)
- 10/10 ok, 0 crash. Contra o humano falso: Easy ganhou 1 de 2, Medium, Hard (Cowboy) e Boss ganharam.
- **Hard perdeu com o Diavolo pra uma Undyne de entrada aleatoria (119 x 1450).** Causa: 95 ms por simulacao contra
  9-18 ms no vanilla; sobravam 13 simulacoes por decisao. 73% do prazo era copia do ghost (item 4).

### 2. O testador (`tools/batch/sweep.py` + `_ai_sweep*`)
Como estava: lista de personagens fixa no codigo (mod novo ficava de fora calado), so chao e ar, sempre virado pra
direita, oponente parado, uma mira por golpe, 10 jogos sem olhar RAM, e crash sem dizer de quem era a culpa.

- **Personagens:** pergunta ao proprio jogo. `--new` = so os que nunca passaram por uma varredura completa.
- **Situacoes** (`_SWEEP_POS`): alem de chao e ar, oponente no ar / eu caindo nele, virado pra esquerda, oponente na
  parede, bloqueando com timing errado, aparando no tick exato (aprendido na posicao anterior), atacando com o golpe
  mais rapido dele, com o mais lento, e caido. Distancia 300 e 450 so quando pedida.
- **Miras:** a que aponta pro oponente em toda situacao + uma nova por situacao; todas rodam ao menos uma vez.
- **`--full`:** cinco camadas em sequencia, cada uma so com o que faltou: golpe sozinho, cadeia A > B, estado forcado,
  contexto de batalha, recurso/postura liberados. Sai `auditoria.md`.
- **Culpa do crash:** repete na hora na partida real. `ghost` = defeito nosso; `mod` = do personagem.
- **RAM:** com 40 mods cada jogo come 2,2 GB (um chegou a 3,2); 6 jogos deixaram 783 MB. O rodador espera caber. (Medido direito no §98.6: 0,6 a 0,9 GB de RAM, 2,6 a 3,4 GB reservados.)
- **`copy_diff.py` (novo):** compara duas varreduras jogada por jogada. Prova de copia do ghost fiel.
- `unlock_map.py` errava o zip do personagem (nome repetido com o vanilla), nao lia arquivo CRLF, nao seguia
  `extends`, lia `if X < 3: return false` ao contrario e punha barra 1 onde a condicao pedia "pelo menos 1". Corrigido
  (`["min"|"max", n ou outra variavel]`); o `kit_dump` grava o caminho inteiro do script. Extrai o vanilla de uma vez:
  4 s no lugar de ~10 min.

### 3. Mods novos (`out/sweep-20261223-103829` e as 4 pastas irmas)
- 14 personagens, **9.932 simulacoes, 0 crash**; mais 177 nos golpes que dependem de recurso (`sweep-20261223-111830` e
  `-113528`), 0 crash. **810 de 870 botoes executados (93%)**.
- Os 60 que faltam (`sweep-20261223-103829/auditoria.md`) pedem situacao viva, nao recurso: selo do Ascender (dicionario
  na classe-mae), tipo de sangue do Bloodhound, objeto em campo (Unbridled, Simon, Archangel), golpe anterior (Sura, Miko).
- YOMI CATCH e modo de esporte, sem golpe de luta: fora das filas.
- **Alcance:** ate 200 px o filtro de distancia da IA nao corta acerto (1.241 acertos nos novos, 827 no vanilla). **A 300
  px corta 21 de 30 acertos** (`sweep-20261223-112003`, 1.394 sims, 21 personagens): golpe que teleporta ou anda por codigo,
  em 10 personagens (Chara `FoundYou`, Delta `DunkedOn`, Hope `Super Rush`, Unchained Drake `Spindash`..., e no vanilla
  Cowboy `ImpaleTeleport` e Mutant `TwistAttack`).
- A sonda do §92 (`REACH_PROBE` 3) foi medida com esses 10 personagens em luta (`20261223-114149` e `-114707`, parciais):
  **273 sondas, 0 acertos**. Golpe de longe ja passa pelo filtro na maioria das decisoes (`FoundYou`: 101 simuladas, 37
  cortadas) e, quando foi cortado, errou tambem na simulacao (na varredura o oponente fica parado; na luta, nao). A sonda
  so gastaria simulacao: fica desligada.

### 4. Copia do ghost com personagem de mod (build 138)
- O `copy_to` vanilla recopia todos os estados do lutador (200+) a cada simulacao. Agora so a 1a copia do turno faz
  isso; as outras pulam estado cujo `start_tick` e `current_real_tick` batem com o do real (ninguem entrou nele).
- Durante a copia, o mapa de estados do lutador real aponta esses estados pra um objeto que nao faz nada; nenhum mod le
  `states_map` no proprio `copy_to`.
- Prova (`copy_diff.py`, copia completa do vanilla x nova): **5.908 jogadas em 13 personagens, 0 diferenca** em acerto,
  dano, duracao, bloqueio e cancelamento. Entre eles os 9 que tem `copy_to` proprio (Diavolo, Delta, Gyre, Vessel,
  Unbridled, Sky Hunter, Seigen, Temptress, Asta).
- Auditoria campo a campo em 839 dessas: so sobra valor que o `is_usable()` do proprio golpe recalcula (custo do
  `TimeEraseSuper` do Diavolo), e so o testador chama `is_usable()` no ghost.
- Milissegundos por simulacao, mediana, antes e depois: Archangel 92 e 31, Asta 86 e 32, Undyne 89 e 30, Unbridled 93 e
  32, Gyre 87 e 35, Seigen 118 e 38, Sky Hunter 112 e 38, Chara 97 e 32, Temptress 101 e 41, Delta 125 e 43, Diavolo 159
  e 37, Alonso 131 e 42. Vanilla continua no `fast_copy_to` (item 5): 25 a 30.
- Varredura com a copia nova em 22 personagens de mod (`out/sweep-20261223-110544`): 9.947 simulacoes, 0 crash.

### 5. Objetos em campo reaproveitados (build 145, vale pros dois caminhos)
- O vanilla cria cada projetil, stand ou boneco de novo a cada copia, e o `init()` monta todos os estados dele: 32 ms por
  boneco do Alonso (3 em campo = 113 ms por copia, 10 simulacoes por decisao), 8 ms por granada do Robot.
- `_ai_take_objects` guarda os objetos da simulacao anterior do mesmo turno que estao inteiros (vivos, ligados, nenhum no
  filho liberado); `_ai_copy_objects` copia o real por cima, zera o que o `copy_to` vanilla assume novo (historico, fila,
  hitbox ativo, criador) e leva o que ele deixa de fora (variavel propria, hitbox parado).
- **Prova (`opts.copy_check`: a mesma simulacao com objeto novo, com objeto recem-criado por nos e com objeto
  reaproveitado): 10.513 simulacoes, 32 tipos de objeto, 2 notas diferentes** (`20261223-123308`, `-124124`,
  `-124709`). As 2 sao a granada do Robot, onde a nossa e a certa: o fusivel (`ticks_left`, `active`) nao vai na copia
  do vanilla, que preve sempre uma granada com 900 ticks.
- Depois dos consertos do item 6: mais 7.285 simulacoes no 146 (`20261223-130838`) e 585 no 150, 0 diferente.
- Milissegundos de copia por simulacao, em luta, builds 143 e 150: Archangel x Alonso 119 e 32; Undyne x Diavolo (humano
  falso) 45 e 29. Com personagem de mod a IA passou de 10 a 13 simulacoes por decisao pra 19 a 39 (vanilla: 26 a 30).
- `obj_fast` e o `obj_reuse` antigo (§52, §58, 99,7% fiel, desligados) foram apagados: `game.gd` ficou 200 linhas menor.

### 6. Doze defeitos da copia que so partida real mostra
A varredura parte sempre de lutador parado; a auditoria campo a campo (`opts.copy_audit: N`) dentro da luta achou:
1. **Super cobrado duas vezes, so com mod (141):** o `copy_to` vanilla copia as variaveis e so depois chama `change_state`,
   que roda o `_enter` do golpe em andamento no ghost. Medidor 116 virava 0, burst 381 virava -744, um movimento aereo a
   menos. O caminho vanilla ja re-sincronizava depois (§95). Agora os dois usam `_ai_resync_fighters`.
2. **Estado ja saido, so vanilla (143):** a copia rapida levava so o estado atual; `parried_last`, `fallback_state` ficavam da
   simulacao anterior (535 campos numa partida). Agora vai todo estado cujo `start_tick`, `current_real_tick` ou
   `exit_tick` nao bate.
3. **Historico de estados (145):** o `copy_to` vanilla so acrescenta em `states_stack`, porque o ghost dele e sempre novo; no
   nosso a pilha crescia 32 por copia. A copia ficava 2 a 3 vezes mais lenta ate o fim da luta (Diavolo: 32 ms no comeco,
   90 no fim) e o `_enter` via como golpe anterior o ultimo da simulacao passada. `_ai_sync_history`.
4. **Wizard flutuando (145):** `ghost_started_hovering` so existe no ghost e ninguem zerava. Depois da 1a simulacao com hover,
   toda simulacao do Wizard no ar flutuava, com hover desligado inclusive, ate o fim da luta. Mesma classe do bug do parry
   (§95). `_ai_reset_ghost_vars` devolve todo `ghost_*` a cada copia (Sky Hunter usa o mesmo truque).
5. **Wizard acelerado (145):** a faisca muda dash (8 vira 12) e pulo (1,5x) dentro do `tick()`, em estados parados, e so desfaz
   quando o contador zera; simulacao que acabava antes deixava o ghost rapido em todas as seguintes. `_AI_TOUCHED`. Varridos
   o vanilla e 55 zips de mod: nenhum outro caso com efeito na luta.
6. **Variavel de objeto reescrita pelo `_enter` da copia (145):** mesma classe do 1, em projetil. Re-sincroniza depois.
7. **Variavel propria de objeto pulada (146):** a lista de "variavel propria" descontava os nomes do BaseChar tambem em
   objeto. O anjo do Archangel, os ossos e canhoes do Delta, o Sougenmu do Seigen e o Nura do Sura tem `hp` proprio: o ghost
   via sempre a vida inicial e, com reuso, a que sobrou da simulacao passada. Agora a base e `BaseObj.gd` em objeto. E o
   cache da lista passou a ser por cena: 10 scripts de mod servem a cenas com `extra_state_variables` diferentes (Miko `lv`,
   Sky Hunter `Convergence_Mode`, Undyne `aiming`), e a segunda cena herdava a lista da primeira.
8. **Parametro do BaseChar que mod muda na luta (147):** `damage_taken_modifier`, `di_modifier`, `num_air_movements` e
   `num_feints` sao `export var`, nao estao em `state_variables` e o `copy_to` vanilla nao leva. Seigen (0,90 e 1,25),
   Unbridled `repent` (0,8), Chara `item_buff` (0,75), Delta Last Breath (2,0), Sky Hunter (1,6), Miko, Undyne e Simon
   mudam por evento: o ghost nao sabia do valor real e guardava o da simulacao passada. Agora todo `export` do BaseChar vai
   junto (`_ai_char_var_names`). Prova: Unbridled apanhava 160 na simulacao com a copia completa e 200 com a nova; na partida real, 200
   (`sweep-20261223-132942`).
9. **Golpe recusado pela propria copia (148):** o `_enter` que a copia roda ve variavel da sim passada e pode devolver outro
   estado. Seigen `grimblade` com cooldown > 0 devolve `Wait`: no ghost ele ficava parado e a IA nao via a espada vindo. Ha
   `_enter` que redireciona em 8 golpes vanilla e em mais de 50 de mod. `_ai_sync_machine` poe o estado certo sem `_enter`, e
   leva junto o historico e a fila de estados (o `copy_to` vanilla nao leva a fila).
10. **Variavel de estado que nasce nula (150):** `var dir` sem valor inicial fica fora do `property_list`, entao o
   `copy_to` do estado nao leva. Copia no meio do golpe usava nulo ou o valor da simulacao passada: `WallSlam` (a vitima ia
   pra parede oposta), Ninja `Fireball`, Robot `Chainsaw`, Cowboy `Shoot`, `HurtAerial.can_act`; e o `Liftoff` do Wizard, que
   corta 25% da velocidade ao sair se `queued_state` for "Landing", valor que ninguem zera. Agora vai junto, de todo estado
   mexido (`_ai_touched`), depois dos objetos, pra variavel que aponta pra objeto achar o par no ghost.
11. **Posicao do agarrao (151):** agarrao com `use_start_throw_pos` desligado e quadro sem posicao marcada segura a vitima na
   ultima `throw_pos_x/y` do lutador, que nao esta em `state_variables`: no ghost era a do agarrao da simulacao passada, 72 px
   fora (Simon `ForwardThrowSpiral`). Eu tinha lido o campo na auditoria e marcado como inofensivo; quem mostrou foi o `fid`.
   `_AI_LOOSE`, nos dois caminhos.
12. **Hitlag da simulacao passada (152):** simulacao que acabava no tick do acerto deixava `buffered_global_hitlag` no lutador, e a
   seguinte comecava com 4,8 ticks parados. 1 em 98 auditorias. Entrou na mesma lista, depois de ler as 70 variaveis do
   BaseChar que ficam fora de `state_variables`: o resto e tela, conquista ou menu.

**Prova final, `opts.fid: N`** (opcao permanente; era a sonda de teste do §95): a cada N turnos roda no ghost as jogadas que
os dois lados mandaram de verdade e compara, tick a tick, vida, estado e posicao com o que o jogo fez. Leitura:
`tools/analysis/copy_report.py`, junto com `copy_check` e `copy_audit`.
- **Build 150, 12 lutas com 20 personagens (5 vanilla, 15 mods), `20261223-134345`: 622 turnos, 0 diferentes do jogo.**
- Mais 11 lutas do 150 com humano falso ou objeto em campo (`-140254`): 269 turnos, 0. Quatro do Simon (`-141823`): 129
  turnos, 1 diferente, o item 11. Build 151, 10 lutas com os 10 personagens que faltavam (`-142344`): 467 turnos, 0.
- Prova do item 11 no 151 (`-143148`): `throw_pos` fora das 98 auditorias e 107 turnos de Simon, 0 diferente.
- **Build 152, ultima salva (`-144319`, 10 lutas): 415 turnos, 1 diferente (em Aberto).** 156 auditorias: `throw_pos` e hitlag
  sumiram, so sobra relogio de estado parado. **Total do dia: 2.045 turnos, 34 personagens, 2 divergencias: 1 consertada (item
  11), 1 aberta.**
- **Regressao** (`copy_diff.py` contra a copia completa do vanilla, 15 personagens): vanilla 0 diferenca em 2.333 jogadas,
  mods 0 em 2.226 (Alonso, Archangel, Chara, Diavolo, Undyne) e so as 3 do Unbridled em 2.241 (item 8, a nossa e a certa).
- A auditoria derrubou 5 lutas de 5 quando passou a chamar o `last_x_states()` do vanilla: ele usa `Array.reverse()`, que so
  existe no Godot 4, e no release metodo inexistente em tipo basico mata o processo. O `gdcheck.py` recusa esses nomes.
- Auditoria no 150: 66, so sobraram `throw_pos_x/y` (item 11), `current_tick` de estado parado (o proprio `copy_to` do vanilla
  grava `current_real_tick` ali; so o `Landing` le, e do estado que acabou de sair) e `queued_state` na copia de controle.

### 7. Crash e replay da luta
- O jogo guarda so os 30 replays automaticos e os 5 logs mais novos, divididos entre todos os jogos abertos: a luta que
  crashou sumia antes de alguem olhar. Agora cada luta do lote grava `luta.replay` a cada envio, na pasta dela.
- Num crash o rodador toca a mesma luta sem IA (`<rodada>-replay/`) e escreve `culpa`: `mod` = a luta sozinha derruba o jogo;
  `sim` = so morre com a IA simulando (nosso ou do ghost); `?` = o replay nao abriu.
- Conferido de ponta a ponta matando um jogo de proposito (`20261223-125555-e2e`): o replay abriu sozinho, chegou ao mesmo HP
  e saiu `culpa sim`.
- O crash que motivou isso (Temptress x Sura, `20261223-114941` 8-1, logo depois do tick 929, sem dump) **nao se repetiu**: a
  mesma luta 5 vezes no 145 (`20261223-125823`) terminou 5 de 5. Causa nao encontrada; se voltar, `culpa` diz o lado.

### 8. Validacao final
- **Build 150, `20261223-140254`: 12/12 ok, 0 crash.** Contra o humano falso (entrada aleatoria) a IA ganhou 7 de 10: Boss
  Wizard 1486 x 314; Hard Robot 1259 x 705, Ascender 1271 x 394, Bloodhound 1321 x 804, Seigen 1304 x 719, Wizard 1440 x 252;
  Medium Ninja 1496 x 659.
- As 3 derrotas: Easy Cowboy por 4 de vida (1337 x 1341); Hard Seigen contra Unbridled, 780 x 862, mas tirando 1.138 e levando
  720 (o Unbridled comeca com 2.000); Hard Diavolo contra Undyne (em Aberto).
- Archangel x Alonso, que no 143 travava num impasse (64% de `Warp`, 323 decisoes), teve vencedor: 1401 x 759, 35% de `Warp`,
  19 simulacoes por decisao no lugar de 10.
- Simon: os 3 golpes da lista negra (`KickUp`, `MechaPunch`, `WalkBase`) nao derrubam mais o jogo: 25 simulacoes no ghost, 24
  na partida real e ~50 cada um em 4 lutas. Lista esvaziada.
- **Build 152 (o instalado):** regressao das 15 varreduras refeita, 0 diferenca nova em 6.800 jogadas (so as 3 do Unbridled);
  suite estatica 40/40. Dez lutas (`20261223-144319`, 3 por vez): 10/10 ok, 0 crash. Humano falso, IA 5 de 5: Boss Wizard
  1500 x 563, Easy Cowboy 1400 x 1341, Hard Diavolo 886 x 564, Seigen 1500 x 282 (Archangel) e 1105 x 955 (Unbridled).

### 9. Gravar luta e escolher a mais bonita
- `opts.replay` (batch) toca um `.replay` sem IA e fecha 1,8 s depois do nocaute. `tools/media/record.py luta.replay saida.mp4
  --live --fps 30 --tail N` grava em velocidade real; JPEG direto pro ffmpeg, 34 s de luta em ~50 s.
- `tools/analysis/show_rank.py <rodada>`: nota de espetaculo de 0 a 6 + nome do `.replay` de cada partida.
- **Archangel (15 lutas, `20261223-114941`):** a mais bonita foi Undyne x Archangel, 0 x 424, 25 s, combos de 8 golpes (nota
  5,36). Salva em `Videos/YOMI_Archangel_x_Undyne_2026-12-23.mp4` (sem som) e no menu Replays do jogo como
  `ARCHANGEL_melhor_luta_vs_Undyne` (com som). Depois dela: Archangel x Undyne 0 x 17 em 45 s (5,12) e Wizard x Archangel
  0 x 1093 (5,01).

### Aberto
- Selo/sangue/objeto em campo no testador; estagio do painel extra fora do `--full`; dano de `followup_state` (hit-grab).
- ~~Divergencia do orbe do Wizard~~ (`20261223-144319` 1-1, tick 568, simulacao 136 x jogo 129): era o dono do projetil, §98.
- Diavolo no Hard contra a Undyne aleatoria: 119 x 1450 (136), 526 x 769 (143), 888 x 1150 (150), 886 x 564 (152). Melhorou com
  a copia rapida e fiel, mas varia muito de luta pra luta (`Wait` de 5% a 21%): precisa de mais partidas pra dizer algo.
- Pesos (theta_c) afinados com o parry quebrado: SPSA de novo ou v4 x crua, 4 a 5 h cada. Workshop segue na 1.1.0.

Ponto de parada: o do §98.

## §98 Prova da copia em replay e o que ela achou (2026-12-23, builds `153-fidreplay` a `170-atual`)

Continuacao do §97: a divergencia do orbe do Wizard virou 16 defeitos de copia e 1 de vazamento pra partida real, todos genericos.

### 1. Prova sem IA (`tools/batch/fid_replays.py`)
- `opts.fid` agora funciona dentro de `opts.replay`: ninguem decide, o jogo toca a luta gravada a 480 ticks/s e em cada turno o
  ghost joga as mesmas jogadas, depois de uma copia completa e de uma parcial. ~45 s por luta em vez de ~220 s, e deterministico: a
  mesma divergencia volta no mesmo tick.
- `python tools/batch/fid_replays.py --jobs 3`: 20 lutas ja gravadas em `out/`, uma por par, primeiro as que trazem personagem
  ainda nao visto (as 18 primeiras cobrem os 34). `--max 99` = todos os pares, `--char X` = so um personagem.
- `opts.fid_audit: <tick>`: no turno que divergiu, o ghost anda junto com o jogo e a auditoria roda a cada tick. Diz o que
  estava diferente antes do erro aparecer na vida. Com `fid: 9999` e o tick, uma luta de ~40 s.
- A auditoria comparava so numero e texto. Agora entra lista e dicionario sem objeto, caixas de dano e de colisao, caixas dos
  membros, dono, criador, `data` do estado atual e o gerador de sorteio. Doze dos dezesseis defeitos so apareceram assim.
- O lote nao enche mais o menu Replays do jogo (`Observer.gd`): eram 4.957 `enemyai_*.replay`, 270 MB, desde 12-04. A luta ja fica em
  `luta.replay` na pasta da partida, e o `show_rank.py` aponta pra ela. Os arquivos velhos continuam la: apagar e decisao do usuario.

### 2. Os defeitos (casos 25 a 31 e 33 a 41)
1. **Dono do projetil (154, era o orbe):** o objeto criado no ghost pegava o oponente como `fighter_owner`, porque
   `on_object_spawned` procura o dono pelo `id` e a copia so escrevia o `id` depois. Acerto em combo saia com `damage` em vez
   de `damage_in_combo`. Vale pra todo projetil ja em voo de todo personagem: 23 caixas do vanilla tem os dois valores
   diferentes (bala do Cowboy 150/90, orbital do Robot 215/110). O ghost do proprio jogo tem o mesmo erro.
2. **Objeto sem `is_ghost` (157, o mais grave):** o jogo marca todo objeto do ghost (`main.gd`, `fix_ghost_objects`); a nossa copia so
   marcava os lutadores. `ObjectState._tick_shared` pula os `_frame_N` ja vistos quando `is_ghost` e falso, e a lista dos vistos
   nao vai na copia: **estado que o objeto ja usou na luta rodava sem os `_frame_N` na simulacao.** Pega quem reusa estado:
   bonecos do Alonso, stand do Diavolo, drones, anjo. Ha `_frame_N` em 27 estados de projetil do vanilla e ~170 de mod. Alonso x
   Wizard, tick 689: no ghost os bonecos andavam duas vezes e acertavam o Wizard, no jogo nao.
   Segundo efeito: codigo `if not is_ghost` rodava na simulacao. No Archangel, projetil letal simulado podia esconder o HUD do
   jogo de verdade (`/root/Main/%HudLayer`).
3. **`set_vel` do mod (156):** a re-sincronia de velocidade chamava o `set_vel` do lutador, e o da Temptress multiplica por 1,25 no
   dash (4,65 virava 5,82, 1 px por tick); o do Seigen ignora a chamada. Agora escreve direto no `chara`.
4. **Listas de cancelamento (158):** `interrupt_into`, `interrupt_exceptions`, `hit_cancel_into`, `allowed_stances` mudam em jogo (parry
   poe e tira `AerialMovement`, o tiro do Cowboy troca 8 categorias, o Beast ganha `Empowered` em 17 golpes) e o `property_list`
   nao leva lista. Valia a da simulacao anterior; e a IA le isso pra saber o que da pra emendar.
5. **Cache de posicao e velocidade (158):** `get_pos()` e `get_vel()` leem um cache que so o tick renova. Quem apanha no fim do
   tick comeca o turno com o valor velho no jogo e com o novo no ghost (Alonso x Wizard: 10 contra 11 px). `_ai_sync_cache` copia
   o cache como esta.
6. **Rebatido troca de `id` e nao de dono (158):** `RudeBuster` do Sooz e o `Reflect` do Chara. O dono agora e copiado do dono.
7. **Caixas dos membros (155) e de colisao (160, 162):** a dos membros so anda no tick do estado, que a pausa de impacto segura; a
   simulacao colidia onde a anterior as deixou (achado lendo o codigo, nenhuma luta provou diferenca). A largura da de colisao muda
   em luta (`Plaything` da Temptress, voo do Simon, boneco preso do Alonso) e o `copy_to` do objeto nao leva: 14 no ghost, 12 no jogo.
   E a posicao das duas vai como o ultimo tick deixou (projetil preso no teto da fase ficava ate 51 px fora).
8. **Quadros do sprite (163, caso 33):** quem muda de forma troca `sprite.frames` no meio da luta (Vessel desperta, Undyne, Miko, Delta) ou
   o proprio no `sprite` (mecha do Simon), e no ghost ninguem desfazia: **um despertar simulado valia pra toda simulacao seguinte.** O
   agarrao acha a posicao da vitima pelo quadro (`ThrowState.update_throw_position`), entao o `CrushingBlow` do Vessel a deixava 22 px
   fora: 3 divergencias em 4 lutas dele. So aparece com a IA pensando (replay nao simula despertar), por isso o lote final leva
   lutas ao vivo tambem. `_ai_sync_cache` copia no, `frames`, `animation` e `frame`; a auditoria compara (`_sprite`). Varrido o resto que mora
   em no e nao em variavel (visivel, escala, grupo, estado criado em luta), vanilla e 55 zips: so som, luz e tela.
9. **Estado em que o ghost entrou durante a copia (165, caso 34):** o `change_state` da copia faz o golpe simulado sair, e a saida de um
   agarrao solta o OUTRO lutador em `Fall`. A copia ja tinha comparado o `Fall` dele com o do jogo (igual, entao pulado): ficava com
   `start_tick`, `same_as_last_state` e `entered_in_air` da simulacao passada. Visto no `TpGrab` da Temptress. `_ai_sync_machine` confere de
   novo todo estado do historico do ghost depois da copia, o que tambem cobre o caso antigo do `_enter` que recusa (Seigen).
10. **Golpe que muda a lista de cancelamento de outro (166, caso 35):** `Raiment` da Ascender poe e tira `faystyle_moves` em todos os golpes, e
   `Guillotine` e `Condemn` da Calamity poem `InstantCancel` no pouso. O golpe mudado nao rodou, entao os ticks diziam "igual". A IA le essa
   lista dentro da simulacao pra saber o que da pra emendar. `_ai_slim_map` compara `interrupt_into` e manda so as listas desses golpes
   (recopiar o golpe todo daria uma copia completa, 95 ms, a cada `Raiment` simulado). Durava so ate o fim da mesma decisao, porque a
   1a copia de cada turno e completa.
11. **O que so a auditoria de TODO turno mostrou (167 a 169, casos 36 a 40):**
   - 36: copiar os golpes do historico reaplica a caixa de um que ja acabou. O Simon levantava no ghost com a caixa de deitado (22x4 em
     vez de 12x14). `_ai_sync_cache` copia a caixa por ultimo.
   - 37: rebatido, o `RudeBuster` guarda em `creator` so o NOME do novo dono; a copia punha ali o no do antigo, e `get_fighter()` devolvia o
     lutador errado (13 vezes em 95 turnos de 2 lutas).
   - 38: `CharState` liga o `got_hit` do lutador em TODOS os golpes. O `GRAVEDIGGER` do Gyre (atordoa 999, vira 25) e o `ConjureWeapon` do
     Wizard guardam isso parados, sem mexer nos ticks. `_ai_watched` monta uma vez por personagem a lista de golpes a conferir.
   - 39: variavel propria de personagem do jogo nao ia no caminho rapido (opcao `char_vars`, desligada desde o §87). A opcao saiu, vai sempre;
     achado: `juke_startup_ticks` do Mutant.
   - 40: a copia punha em `spawn_data` o dado do golpe atual do objeto; a poca do Bloodhound le o do nascimento no 1o tick.
12. **O `_enter` que a copia roda num lutador escreve no golpe do OUTRO (170, caso 41):** `GehennaSuper` do Unbridled soma 4 ao `hitstun` do
   oponente ao entrar. A copia roda esse `_enter` depois de ja ter copiado o oponente: em toda simulacao dele ficava 4 quadros a mais preso (43
   contra 39). Agora o golpe atual dos dois vai de novo no fim (`_ai_sync_machine`), e o corpo inteiro tambem, nao so a velocidade
   (`_ai_sync_cache`): o `ClashLoop` do Delta poe a posicao do oponente ao entrar (por leitura). Os 106 `_enter`/`_exit` do vanilla e dos mods que
   mexem em outro lutador ou objeto foram lidos: o resto ja era ressincronizado, ou e so tela. Custa 0,85 ms por simulacao (~3%).
- Mesma leva, sem efeito provado: `previous_input` (Mutant), `HOLD_RESTARTS` (crescia 1 item por copia no Cowboy), lado da caixa de dano.
- Pontos cegos fechados por leitura: nocaute simulado nao deixa `game_finished` no ghost (`Game.tick()` sai antes em `is_ghost`), e das 97 variaveis da
  partida (`game.gd`) que a auditoria nao compara, as que o tick ou algum golpe le e alguem muda em luta ja vao na copia; `super_freeze_ticks` e
  `real_tick` nao vao, mas so mexem em pausa de tela e cor.
- Deixado como esta: `Flight_Connect` do Sky Hunter aponta pro lutador real de proposito (o mod mostra a previsao nele). Nos de
  enfeite que o mod lista em `extra_state_variables` (halo do Seigen, texto do Ascender) tambem: a previsao do jogo faz igual.

- **Como achar o resto de uma vez:** `sweep.py <personagens> --audit` copia de novo depois de cada golpe simulado e compara campo a campo com a
  partida real; `copy_report.py <pasta>` lista cada campo que sobrou e depois de qual golpe. ~0,2 s por simulacao, 34 personagens em 18 min.
  O `copy_diff.py` escondia essa classe: compara copia parcial com completa, e o que as duas esquecem dava igual (coluna `sobra`, apagada).

### 3. Pensar mexia na partida de verdade (caso 32, build 159)
- Golpe de mod escreve em `Global.current_game` (relogio, congelamento, distancia maxima). No jogo isso e sempre a partida real,
  **mesmo de dentro da simulacao**. Medido no testador: cada simulacao do `Raging Beast Grab` (Beast Remastered) que conecta soma 200
  ticks (3,3 s) no relogio da partida real, 13 de 19 simulacoes. A IA simula varias por turno. Nenhuma luta gravada passou
  do limite por causa disso (acabaram em nocaute); o que se via era o relogio subir.
- Mesma raiz, por leitura: `Ripline` do Alonso congela o jogo 15 ticks, `MessatsuFinishNEW` da Temptress mexe na distancia maxima entre os
  lutadores, `ARealAttack` do Chara mexe nos efeitos da tela, e o `Walk` do Miko le o tick da partida, parado durante a simulacao.
- Conserto de raiz: na copia e na simulacao da IA `Global.current_game` e o proprio ghost (`ai_copy_to_ghost`, `simulate_one_tick`), e o
  relogio e a distancia maxima vao na copia. A previsao do jogador fica como o jogo faz.
- **`TimeSkip` do Diavolo:** pega o ghost por `current_game.ghost_game` e chama `simulate_one_tick()` em chamada adiada, fora da nossa
  simulacao. Antes, com a previsao ligada, isso caia no ghost do jogador. Agora e nulo e o golpe sai cedo: a IA continua sem ver
  o pulo de quadros (a simulacao dela e sincrona), como antes.
- **O testador agora acusa isso:** le a partida real antes da copia e depois da simulacao, em toda jogada; linha `VAZOU` no fim do
  personagem. Antes do conserto: Beast (relogio) e Hope (`game_end_tick`). Depois: nada, e os 240 resultados iguais.
- A auditoria tambem diz qual lista o ghost e o jogo dividem (`-> mesma lista`). Achou o `data` dos estados: o `copy_state` nativo do jogo
  o passa por referencia, e `Dash` e 9 estados de mod escrevem nele. Nenhum efeito provado (so regravam o que ja esta la); desde o 162
  vai copia. O 160 tentou consertar so no `change_state` e o `copy_state` desfazia logo depois: a auditoria pegou.
- A leitura do vazamento montava a lista de variaveis 2 vezes por simulacao e deixava a varredura 2,5x mais lenta (38 a 48 ms por
  simulacao viravam 90 a 125). Agora monta uma vez so. A IA nao passa por ai: tempo por simulacao em luta igual ou menor que no 152.

### 4. Um crash de simulacao, e como reviver um
- No lote do 166, 1 luta em 86 morreu: Cowboy x Temptress, tick 234, IA simulando `WitchHunt` (`culpa: sim`). No do 169, outra, mesmo par e mesmo
  golpe (tick 570): **2 das 6 lutas ao vivo com a Temptress.** Repetir a luta do zero (10 lutas completas) nao trouxe de volta.
- **`follow: true`** (opcao nova de lote, com `replay`): toca a `luta.replay` da partida morta e a IA assume no ultimo turno gravado. Com
  `max_ms: 40000` no assento caiu em 4 de 4, ~24 s cada (na 2a morte, sem isso, 2 de 3); com `trace_from: 1` o `trace.txt` parou no 1o tick do golpe. O rastro da simulacao, que
  era mudo com personagem de mod, agora grava nos dois caminhos.
- **Causa, no mod:** `WitchHunt._enter()` devolve `"WitchHuntCombo"` quando `doing_combo()`, e o estado `WitchHuntCombo` usa o mesmo script:
  devolve a si mesmo sem fim e a pilha estoura. O botao so acende com `combo_count` 0 (`neutral_only`), mas o `doing_combo()` da Temptress
  tambem vale com o oponente em estado de dano. **Basta o oponente acabar de sair do combo:** combo ja em 0, golpe atual dele ainda e o de dano ate
  ele agir. Humano que aperta Witch Hunt nessa hora derruba o jogo igual; a IA cai porque simula o kit todo, dela e do oponente. Defeito de mod
  alheio: anotado, nao consertado (regra do usuario). Conserto do autor: `WitchHuntCombo` com script proprio, ou sem esse `_enter`.

### 5. Resultado (build `170-atual`, o instalado)
| Prova | Resultado |
|---|---|
| Varredura completa com `--audit`, 34 personagens (`sweep-20261223-181957`, build 164): 15.591 copias conferidas campo a campo | 0 crash, 0 `VAZOU`, todo golpe com o resultado da 160; as sobras viraram os casos 34 a 40 |
| Ninja batendo em cada um dos outros 33, 5 situacoes (`sweep-20261223-183846-vitima`, 165): 5.907 copias | 0 crash, so os casos do Gyre e do Wizard (38) |
| 5 lutas com quem se transforma, sem e com a correcao do sprite (`20261223-181054` e `-181452`) | 2 turnos diferentes sem, 0 com |
| Lote do 166 (`20261223-185120`), sem IA: 64 lutas gravadas, 34 personagens, 3.356 turnos; compara barra, burst e combo tambem | 0 diferentes fora do `TimeSkip` (2) e da barra do Miko (4) |
| Mesmo lote, ao vivo com `fid: 1`: 17 lutas, 24 personagens, 703 turnos | 0 diferentes; 1 luta caiu no crash do item 4 |
| **169**, varredura com `--audit` dos 5 do jogo, Gyre, Bloodhound e Drake (`sweep-20261223-200132`): 3.687 copias | **0 campos**, 0 crash, 0 `VAZOU`; 3.543 jogadas com o mesmo resultado do 164 |
| **169**, Ninja batendo em 8 vitimas (`sweep-20261223-200755-vitima`): 1.432 copias | **0 campos**, 0 crash |
| **169**, lutas gravadas sem IA (`20261223-202559` e `-204308`): 13 lutas, 25 personagens, 828 turnos | 0 diferentes; 1 campo = caso 41, corrigido no 170 |
| **169**, ao vivo com `fid: 1` (`20261223-201149`, morto pelo sistema na 9a luta, item 6): 9 lutas, 14 personagens, 300 turnos | 0 diferentes fora da barra do Miko (2) |
| **169**, contra "humano" nas 4 dificuldades (`20261223-202559`): 5 lutas, 201 turnos | 1 diferente = `AirGrabCommand` do Diavolo; IA (P2) venceu Boss, Hard (2) e Medium com folga; no Easy perdeu por 4 de vida (1341 x 1337) |
| **170** (`20261223-210828`), lutas gravadas sem IA: 22 lutas, 34 personagens, 1476 turnos | 0 diferentes fora do `TimeSkip` (1) e da barra do Miko (0) |
| **170**, mesma pasta, ao vivo com `fid: 1`: 6 lutas, 11 personagens, 180 turnos | 0 diferentes |
| **170**, mesma pasta, contra "humano": 4 lutas, 130 turnos | 0 diferentes; Boss 1438 x 485, Hard 1500 x 0, Medium 1239 x 729, Easy 1337 x 1341 (IA primeiro) |
| **170**, os tres juntos: 1895 auditorias, todo turno | **0 campos** |
| **170**, varredura com `--audit` de Unbridled, Delta, Cowboy e Mutant (`sweep-20261223-214808`): 1.998 copias | **0 campos**, 0 crash, 0 `VAZOU`; 1.926 jogadas com o mesmo resultado do 164 |
| Suite estatica / `gdcheck` | 41 de 41 / 0 problemas |

### 6. O rodador atrapalhava o PC do usuario (corrigido em `run_batch.py`)
- Lote do 169 morto pelo sistema em 9 de 40 lutas, com outro jogo pesado aberto no PC: a trava de memoria abria jogo com 1,3 GB de folga, e depois de
  10 min de espera abria de qualquer jeito. Medido: cada jogo usa 0,6 a 0,9 GB de RAM, mas **reserva 2,6 a 3,4 GB** (commit), pico nos primeiros
  20 s. Agora conta os dois (3 GB de commit e 1 GB de RAM por jogo), deixa 3,5 GB livres de cada e espera o quanto for. Com outro jogo pesado aberto da 1 ou 2
  por vez; `--jobs` virou so o teto.
- **Lote morto durante uma abertura desligava os mods do usuario:** o jogo grava `lastLaunchOk: false` ao abrir e so volta a `true` no fim do boot
  (~20 s). `mods_on()` regrava durante o boot: a marca fica 1,3 s em `false`.

### Aberto
- Selo/sangue/objeto em campo no testador; estagio do painel extra fora do `--full`; dano de `followup_state` (hit-grab).
- `TimeSkip` do Diavolo: a IA escolhe sem ver o pulo de quadros (item 3). Unica que ainda muda o rumo da simulacao: 2 turnos
  (`NeutralBurst` e `TimeSkipBurst`), mais 1 contra "humano" (`AirGrabCommand` que pega chama `TimeSkip(60)`; o `GrabCounter` tambem), auditados tick a tick: tudo igual ate o pulo, depois `framesToSkip` anda no jogo e fica parado no
  ghost. Efeito extra: quem desliga a invencibilidade do pulo e o laco dele, entao na simulacao o Diavolo segue invencivel ate o
  fim. Pesa pouco: 18 de 716 decisoes dele (2,5%), sem abuso.
  Resolver pediria regra por personagem, o que nao se faz.
- Barra do Miko no fim do combo: o mod so paga o bonus `!is_ghost` (`Miko.gd:1495`), entao a simulacao termina com 16 a menos. 4 turnos no
  lote final, nenhum outro campo diferente. A previsao do jogo faz igual.
- `hooks` (no de extensao novo do jogo, com `copy_to` proprio): o caminho rapido (dois personagens do jogo) nao chama. Nenhum mod instalado
  guarda estado ali; se aparecer um, e 1 linha no `fighter_fast_copy`.
- Diavolo no Hard contra a Undyne aleatoria varia muito de luta pra luta (§97, Aberto): precisa de mais partidas.
- Pesos (theta_c) afinados com o parry quebrado: SPSA de novo ou v4 x crua, 4 a 5 h cada. Workshop segue na 1.1.0.

### Ponto de parada (2026-12-23)
- **Instalado = fonte:** `EnemyAI` build `170-atual`. Builds 153 a 170 ainda sem commit; 10 commits locais sem push.
- **Pra retomar, nesta ordem:**
  1. O jogo atualizou? `buildid` em `steamapps/appmanifest_2212330.acf` diferente de **27629205** = sim. `python tools/tests/test_vanilla_api.py` so
     ve nome que sumiu; pra ver o que mudou, `pck_extract.py .gd <pasta>` e comparar. A de hoje, 14:22 ("hotfix 1"), mexeu em 15
     scripts, todos de lobby, rede e chat: luta gravada antes e tocada depois termina igual.
  2. Mexeu na copia do ghost? `python tools/batch/fid_replays.py --jobs 3` (20 lutas gravadas, 34 personagens, ~8 min; `--max 99` = todos os
     pares): tem que dar **0 diferentes** (fora golpe do Diavolo que chama `TimeSkip` e a barra do Miko no fim do combo). Divergiu: tocar a luta com `fid: 9999` e `fid_audit: <tick>`.
  3. Personagem novo ou copia mexida: `sweep.py <personagens> --audit --jobs 5 --gap 4` e `copy_report.py <pasta>`. Esperado: nenhuma linha
     `VAZOU` e **0 campos**. `--opponent X` audita X como vitima; `--pos` se repete
     (`--pos chao10 --pos ar10`). As pastas `sweep-20261223-113720`, `-105419` e `-111012` (copia completa, 15 personagens) ainda servem
     de referencia pro `copy_diff.py`: **nao apagar.**
  4. Caminho contra humano: `queue_aceitacao.json` (12 lutas, ~14 min).
- **Decisoes do usuario:** push; publicar a versao corrigida na Workshop (la ainda e a 1.1.0, com parry sem timing,
  Grab sem Dash e Easy jogando com o motor completo); refazer os pesos com o parry certo (SPSA ~5 h) ou medir v4 x crua (4 a 5 h).

## §99 Pesos da avaliacao refeitos com o parry certo (2026-12-23 e 24, builds `171-relogio` a `182-final`)
Pedido do usuario: reajustar os pesos, afinados no §91 com o parry e o Grab Dash quebrados (111 a 134).

### 1. O relogio virtual cobrava 1,65x o tempo de verdade
- Medido em 1 luta sozinha com o PC livre (Cowboy em espelho, `20261223-224051`): a v4 gasta 8,7 ms por simulacao + 0,75 ms por tick, e o `vclock`
  cobrava 20 + 1,0. Metade das decisoes da v4 parava no prazo virtual com 783 ms reais de media: **todo peso do §91 foi afinado com a IA pensando ~60% do
  tempo que ela tem contra o usuario.** Agora `VCLOCK_SIM_MS = 10`, `VCLOCK_TICK_MS = 0.8`, `EXT_COST_MS = 90` (era 120).
- A crua nao tem prazo nenhum (nunca le `MAX_DECISION_MS`): mediana 1,25 s, p90 2,9 s, maximo 4,65 s, 54 simulacoes contra 38 da v4. O `max_ms: 975` que
  a fila `queue_screen171.json` da pra ela nao faz nada.
- **Resultado com `vclock` de antes do 171 nao se compara com os novos.** Fora do lote nada muda, so a reserva da extensao (`EXT_COST_MS`).

### 2. Varredura no lugar do SPSA (`spsa.py --screen` / `--fit`)
- Relido o SPSA contra a crua do §91 (288 lutas): desvio de 956 de HP por par, passo pequeno. So `DAMAGE_WEIGHT_TAKEN` (z 3,0) e `V4_OPP_MENU_SHARE`
  (z 2,2) sairam do ruido; os outros andaram a esmo (`BURST_COST`, que nao tem efeito nenhum, foi de 40 a 78,8).
- Agora: 11 pesos, 2 valores cada, todos mexidos juntos em matriz de Hadamard (nenhum anda junto com outro), sempre contra a crua. 80 combinacoes e o oposto de
  cada uma = 320 lutas; toda luta informa sobre todo peso.
- Fila: `queues/queue_screen171.json` (sementes 50000 a 50079). Lote `out/20261223-230433`, 320/320 ok, 4 h com 10 jogos (~80 lutas por hora).
- **Resultado: nenhum peso importa de forma mensuravel nessas faixas.** Os 11 juntos dao chi2 12,9 com 11 graus de liberdade, que e ruido puro; o mais forte
  foi `PUNISH_BONUS` (+297 +-143 de HP por par, z 2,1), o que se espera por acaso em 11 testes. Ficam os do 131 (theta_c). A v4 fez 0,428 contra a crua (era
  0,325 no 131): o ganho veio do parry, do Grab e do relogio, nao dos pesos.
- Contar o que cada lado faz por decisao rendeu mais que mexer em peso: os itens 4 e 5 sairam das mesmas 320 lutas, sem rodar nada novo.

### 3. Rodador: mais jogos ao mesmo tempo com menos peso no PC
- **Perfil leve** (`light_profile()`), quando a fila so tem personagem do jogo: `%APPDATA%` proprio em `tools/batch/out/perfil` e mods da Workshop desligados pela
  lista do proprio jogo (`lists/mods/_current_state.ymhlist`). Abertura cai de 1,9 para 0,6 GB de RAM e de 2,6 para 1,3 GB reservados; o maior culpado era um mod
  de textura do Wizard (1,15 GB por jogo). O perfil do usuario nem e tocado, e a nuvem da Steam so olha a pasta dele.
- Depois da abertura o jogo desce pra prioridade baixa (ele mesmo sobe pra `AboveNormal` ao abrir, entao pedir no `Popen` nao adianta) e devolve a RAM
  que so a abertura usou: a luta roda na mesma velocidade com 0,1 a 0,4 GB.
- 10 jogos de uma vez com 7,7 GB de RAM livres; antes 6 deixavam 3,1.

### 4. A crua no P1 jogava com o menu atrasado: a referencia era mais fraca em metade das lutas
- A v4 vence 0,29 no P1 e 0,56 no P2 contra a mesma crua (160 lutas cada); v4 x v4 da 0,51. Todo lote v4 x crua desde 08/12 tem o mesmo degrau.
- Causa: so v3/v4 atualizam os dois paineis antes de decidir (decisao do usuario de 30/10, a crua ficou como era). O P1 decide primeiro, entao a crua no P1 le os
  botoes do turno anterior; no P2 o painel ja foi atualizado pela v4. Batendo em combo ela tira 20,8 por decisao no P1 e 27,5 no P2; com a opcao de lote
  `crua_fresh: true`, 27,6 no P1.
- **Usar `crua_fresh` em todo lote com a crua** (`spsa.py` ja poe). Os numeros antigos "v4 x crua" com lados trocados estao inflados: o nivel real da v4 era ~0,29.

### 5. A IA jogava contra uma fuga que nao vinha (`Burst`, `WhiffInstantCancel`)
- `_phase1_sweep` pula "Continue" de proposito (empatava no sorteio). Certo pro nosso cardapio, errado pro **previsto do rival**: preso, ele so tem no painel a
  saida de emergencia do sistema, e o cardapio dele saia sempre com ela. Entrou no build 48, quando a previsao deixou de filtrar por dificuldade; a crua filtra
  por tipo e cai em "Continue". Explica o §85 ("a crua passa 32% das decisoes batendo, a v4 13,7%"), que ficou sem causa.
- **Rival no nosso combo:** previsto `Burst` em 78% das decisoes, usado em 2 a 4%. As 320 lutas ja tem os dois casos, porque sem burst o codigo assume "Continue":

| batendo em combo | decisoes | dano por decisao | acerta |
|---|---|---|---|
| v4, rival com burst (previa `Burst`) | 3882 | **5,6** | 10% |
| v4, rival sem burst (previa "Continue") | 2275 | **21,3** | 29% |
| crua | 6802 | 24,2 | 35% |

- **Rival preso no proprio golpe:** previsto `WhiffInstantCancel` sempre que ele tem 75% do medidor de burst, usado em 13%. A IA nem punia o golpe perdido nem se
  defendia do golpe a caminho:

| rival preso no golpe | decisoes | se defende | dado | tomado | saldo |
|---|---|---|---|---|---|
| v4 prevendo que ele cancela | 1306 | 2% | 13,7 | 13,0 | **+0,6** |
| v4 prevendo que ele segue | 688 | 6% | 29,6 | 5,4 | **+24,2** |
| crua | 2943 | 14% | 16,6 | 4,4 | +12,2 |

- Hipotese errada antes dessa: o corte da vantagem de quadros quando o golpe fecha menos de 50 px. Testado em 45 lutas pareadas (`FA_HIT` 1 e 2,
  `out/20261224-031435`): +5 +-134 e +40 +-177 de HP, nada por decisao. Saiu do codigo.
- DI previsto pro rival usava o nosso vetor (dele pra nos): na simulacao ele voava na nossa direcao ao ser atingido; de verdade voa pra longe.
- Sem a fuga prevista: **+510 +-197 de HP por luta** (22 lutas pareadas contra a crua, `out/20261224-041407`); previsao certa em combo foi de 4% pra 94%. O conserto do
  DI sozinho nao ajudou (+235 +-164 em 21 lutas, dentro do ruido).

### 6. A simulacao pulava o passo "o jogador escolheu": rival atordoado valia como livre (build `181-turno`)
**Causa raiz do combo fraco da v4.**
- A cada turno o jogo liga `state_interruptable` nos **dois** lutadores (`Game.tick`), e so `BaseChar.on_action_selected` desliga, quando cada um escolhe. A nossa
  simulacao poe a acao direto na fila e nunca passava por ali. Quem ia de "Continue" (atordoado, ou com um golpe em andamento) valia como livre no tick 1.
- Rastreado em 5 lutas (3476 simulacoes em combo, `out/20261224-064808`): rival "livre" no tick 1 em **95%** delas, com 13 a 17 ticks de atordoamento pela frente:
  - vantagem de quadros em combo = 1 menos a duracao do nosso golpe, sempre negativa: os bonus de punicao e de seguir combo nunca entravam;
  - todo golpe era "tardio" (537 de 554), entao a IA nao separava combo de verdade de golpe que chega depois que o rival soltou;
  - a extensao (§80) dava um ataque de resposta pra quem estava atordoado.
- Conserto: `_sim_turn_taken(a, b)` desliga `state_interruptable` e `state_hit_cancellable` dos dois antes do primeiro tick, em `_eval_move_v3_body` e em
  `_ext_value`; a janela de punicao da extensao usa o hitstun que falta, nao o tamanho da animacao. A crua ficou como e: e a regua. Guardas: `test_sim_turn.py`, e
  `test_vanilla_api.py` avisa se `on_action_selected` do jogo passar a desligar outra marca.
- Depois (mesmas 5 lutas): livre no tick 1 em 0,2%; o tick previsto bate com o atordoamento que faltava em 88% (erro de ate 1).
- Contra a crua justa, na mesma fila: **+898 +-225 de HP por luta** (z 4,0; 82 lutas com o conserto e 8 sem, `out/20261224-070519` e `-074230`).
- **"Tardio" agora quer dizer alguma coisa.** Golpe que a simulacao promete, com a jogada do rival prevista certa (82 lutas):

| | no tempo: acerta | tardio: acerta |
|---|---|---|
| em combo | 84% de 818 | **3% de 177** |
| no neutro | 92% de 438 | 3% de 89 |

### 7. Pesos que dependiam da conta errada, refeitos em cima do conserto
Regressao nas mesmas 90 lutas, com personagem e lado descontados (HP por luta):

| opcao | efeito |
|---|---|
| `LATE_HIT_WEIGHT` 0 / 0,3 (desconta golpe tardio) | +27 +-160 / +46 +-167 |
| `FRAME_ADVANTAGE_MODIFIER_V3` 2,5 (era 6) | +38 +-151 |
| `MOVE_EVAL_V3` 1 | -220 +-155 |
| `COMBO_RAW` 2 (nota da crua em combo), `FA_CUT` 2, `CONT_MENU` 2 | +9 +-189, +76 +-187, +119 +-161 |

- **Nenhum saiu do ruido: ficam os valores de antes.** `COMBO_RAW`, `FA_CUT` e `CONT_MENU` sairam do codigo. O desconto do tardio tira mesmo essas escolhas (2,8 pra 0,5
  por luta em combo), mas o que entra no lugar rende o mesmo.
- **O §70d (`LATE_HIT_WEIGHT` neutro em dezembro) nao valia:** em combo todo golpe contava como tardio, e o desconto tambem zerava o cardapio previsto do rival.
  Repetido com a marca errada (45 lutas) deu -390 +-173 de HP: apagava os combos.
- Metodo que achou os itens 5 e 6: contar, por decisao e por situacao, o previsto contra o real em lutas ja rodadas (`log_v4: true` grava a celula escolhida). 320 lutas
  mexendo em peso nao mostraram nada; a contagem mostrou os dois defeitos sem rodar luta nova.

### 8. Nivel oficial (build `182-final`)
- `queues/queue_nivel182.json`: 5 personagens em espelho, 2 lados, sementes novas, contra a crua justa (`crua_fresh`), motor do Hard sem o erro de proposito. A fila tem 80 lutas;
  parada em 41, com o numero estavel (`out/20261224-081852`): **vence 71% +-7, +382 +-104 de HP por luta.** Antes dos itens 5 e 6: ~0,29 pela mesma regua (item 4).
- Somando as 82 lutas de A/B com o conserto (opcoes que nao mudaram nada): **72% +-4 em 123 lutas, +321 +-59 de HP.** Lado P1 77%, P2 67%.

| personagem | lutas | vence | HP por luta |
|---|---|---|---|
| Mutant | 21 | 95% | +665 +-99 |
| Robot | 25 | 92% | +704 +-81 |
| Wizard | 22 | 86% | +544 +-88 |
| Cowboy | 27 | 59% | +162 +-122 |
| **Ninja** | 28 | **36%** | **-301 +-120** |

- Vale pra Medium, Hard e Boss (motor v4). Easy usa o motor de frame data e nao mudou.
- **Aceite (`queue_aceitacao.json`, `out/20261224-085447` e `-090318`): 12/12 sem crash**, 10 contra humano simulado nas 4 dificuldades e 11 personagens de mod. 306
  comparacoes da copia com a partida, 1 diferente e de proposito do mod: a animacao de morte do Archangel (`Leave`) so toca com `!is_ghost`. Decisao do Hard contra
  humano: mediana 1,1 a 1,7 s, maximo 2,0 s; Boss, maximo 5,3 s; Easy, 15 ms.

### Aberto
- **Ninja e o unico em que a v4 ainda perde.** Preso no proprio golpe, no neutro, toma 314 de HP por luta (a crua, 144; a v4 nos outros quatro, 64 a 103). Em 42 de 44
  dessas vezes o rival so esperou (`Wait`, `BackSway`, `ParryHigh`) e puniu: o cardapio previsto sao os 3 melhores **ataques** dele contra nos parados, entao "ele espera e
  pune" nunca e testado, e a extensao so mede contra a coluna 0. Proximo passo natural: medir a extensao tambem contra o rival parado. Vale contra humano, que
  espera e pune. **Feito no §100: essa medida nao rende; o que ficou foi a memoria por situacao.**
- `MOVE_VARIETY_PENALTY` e `REPEAT_FAIL_PENALTY` leem o **nosso** historico, mas tambem descontam a jogada **prevista do rival** quando o nome e o mesmo (sempre, em espelho).
  So foi testado junto com `CONT_MENU`, que tendeu a perder; nao mexido. **Medido e consertado no §100.**

### Ponto de parada (2026-12-24)
- **Instalado = fonte:** `EnemyAI` build `182-final`. Builds 153 a 182 sem commit; 10 commits locais sem push.
- **Aceite com todos os mods ligados: `--jobs 1`** (~25 min). Com 6, varios jogos de ~2 GB abriram juntos e o Claude Code derrubou o lote por falta de memoria, sem luta pronta.
- **Pra retomar:** os 4 passos do "Ponto de parada" do §98 continuam valendo. Mexeu na avaliacao: `queue_nivel182.json` da o nivel em ~65 min (80 lutas, 10 jogos); trocar
  as sementes.
- **Decisoes do usuario:** commit; push; publicar na Workshop (la ainda e a 1.1.0, com parry sem timing, Grab sem Dash e os dois defeitos de agora).

## §100 "O rival espera e pune": defeito na previsao, memoria por situacao e por que o Ninja perde (2026-12-24, builds `183-cf` a `190-final`)
Pedido do usuario: melhorar o Ninja antes de salvar, ensinando a IA que o rival pode esperar e punir (item aberto do §99).
**O que ficou no jogo (`190-final`, sobre o `182-final`): os itens 1 e 2. O resto desta secao e o que foi medido e nao entrou.**

### 1. Defeito: o desconto pela NOSSA repeticao caia tambem na jogada prevista do rival
- `REPEAT_FAIL_PENALTY` e `MOVE_VARIETY_PENALTY` olhavam so o nome do golpe. A mesma funcao da nota serve pra prever o rival, entao a jogada dele com o nome de um golpe que **nos** acabamos
  de usar perdia 25 pontos por repeticao nossa (ate 75), mais 50 se esse golpe tinha falhado 2 vezes, e saia das 3 previstas. Era a suspeita aberta no fim do §99. Aparece em espelho e em nomes que todos tem (`DashForward`, `Jump`, `Grab`, `ParryHigh`).
- Medido em 165 lutas ja gravadas, comparando o mesmo golpe do mesmo personagem: a jogada real dele ficava fora da previsao em **78%** das vezes quando tinha o nome de um dos nossos 3 ultimos
  golpes, contra **48%** quando nao tinha (788 casos, diferenca +30 +-2 pontos). Atinge 7% a 9% das decisoes do neutro.
- Conserto: `var ours = id == target_player.id` em `_eval_move_v3_body`, usado nos dois descontos. Mesmo engano na finta: a nota da jogada dele contava as **nossas** fintas (`target_player.feints`).
  O motor original (`_eval_move`) fica como veio. **Licao: a nota serve pros dois lados; toda memoria nossa dentro dela precisa perguntar de quem e a jogada.**

### 2. Memoria por situacao (`TRAP_W`)
- Golpe nosso no neutro que custou 50 de HP ou mais em ate 4 decisoes, repetido depois na mesma luta:

| Situacao na repeticao | Vezes | Saldo em 4 decisoes | Rival repete a resposta |
|---|---|---|---|
| os dois no mesmo estado de antes, contra a crua (131 lados) | 28 | **-133 +-32** | 62% |
| os dois no mesmo estado, v4 contra v4 (68 lados) | 8 | **-100 +-39** | 38% |
| mesma situacao, mas a IA escolheu outro golpe: contra a crua / v4 contra v4 | 74 / 56 | -1 +-21 / +19 +-19 | |
| rival em outro estado, contra a crua | 387 | +16 +-8 | 7% |

- So a situacao igual importa. O golpe punido guarda o estado dos dois (`_situation`: golpe, nosso estado, estado dele) e o HP que custou; na mesma situacao perde esse HP na nota, sem nenhuma
  simulacao a mais. Vale o ultimo resultado, entao se desfaz sozinho. E o pedido ao pe da letra: 9 dos 28 casos sao o Ninja pulando com `JumpKick` num rival que espera e pune.
- E raro (0,1 a 0,5 vez por luta): nao muda a taxa de vitoria, tira a cara de quem cai duas vezes no mesmo truque.
- Tentada antes e descartada (`188`): guardar a jogada com que ele respondeu e refazer a escolha contra ela, em qualquer situacao. 94% dos casos sao situacao diferente, onde repetir e bom.
- Guarda dos dois itens: `test_trap.py`. `TRAP_W` 0 desliga a memoria.

### 3. Lutas do `190`
- Contra a regra do 182, 6 lutas gravadas so ate a metade (`out/20261224-145419`, uma terminou). Servem pra ver se os dois itens fazem o que dizem, nao pra medir forca:
  - previstas com o nome de um golpe nosso recente: **8,0%** de 699 no lado novo contra 2,1% de 516 no antigo, que era o desconto indevido tirando essas jogadas da lista;
  - jogada real com nome repetido fora da previsao: 44% de 16 contra 67% de 21 (poucos casos, direcao certa);
  - memoria: a situacao ja punida voltou 3 vezes no lado novo e o golpe punido nao foi repetido em nenhuma.
- **Sem A/B de forca.** O efeito esperado e de poucas dezenas de HP por luta. Em espelho o desvio e ~640 de HP por luta: pra ver 100 com 2 erros sao ~160 lutas (~5 h com 5 jogos).
- Aceite do `190-final`: 12 lutas (5 com personagem do jogo, 7 com personagem de mod; 10 contra humano simulado; `out/20261224-150356` e `-151252`) e 259 turnos simulados conferidos com a luta real, 0 diferentes fora da barra do Miko (1), sem crash.

### 4. Metodo: rastro contrafactual
- Build de rastro (fora do repositorio): em cada decisao de neutro, depois de escolher, o P2 simula **todos** os golpes dele contra a jogada que o P1 **realmente fez** (o P1 decide
  antes no mesmo tick), contra as previstas e contra "Continue". Da pra trocar a regra de decisao no papel e somar o HP que cada uma daria, sem rodar luta por regra.
- 763 decisoes em 34 lutas: `out/20261224-121809` (591, contra a crua), `-125159` e `-125738` (172, com a tabela inteira golpe x golpe, 24 delas contra a v4).
- Tres limites, todos custaram tempo hoje: mede uma decisao por vez, nao a posicao em que ela deixa a luta; quase tudo e contra a crua, que e previsivel; e o ganho "com o turno
  seguinte" e circular quando a regra usa a extensao, porque a regua e a mesma simulacao. **O que vale e o dano deste turno contra a jogada real, contra a v4 tambem, e depois luta de verdade.**

### 5. Regra larga: prometia +155 de HP por luta, perdeu (`185c`)
- 4 golpes nossos sem os filtros da v3, coluna "ele espera" e celula = 75% media da linha + 25% celula, em todo o neutro. No rastro, contra a crua: +155 +-62 de HP por luta.
- Luta de verdade contra a regra do 182 (`out/20261224-131719`, espelho, 24 lutas): **vence 25%, -240 +-130 de HP por luta.**
- Com 2 ou 3 previsoes o ataque dela rende quando a previsao acerta e perde quando erra (54% das vezes); a regra atual, que joga pelo pior caso, nao perde. A media confia na previsao:
  serve contra a crua, nao contra a v4, e provavelmente nem contra gente.

### 6. Rival no meio de um golpe (`186`): sem ganho, nao ficou
- 19% das decisoes de neutro tem **uma** previsao so: ele esta no meio de um golpe e so tem uma saida. Regra testada so ali: 4 golpes sem os filtros da v3, mais a coluna "ele continua".
- Rastro contra a crua (144 decisoes): +6,0 +-2,9 de HP por decisao neste turno. As duas regras na mesma posicao contra a v4 (62 decisoes, `-144514`): **-2,4 +-4,3**. Lutas de verdade contra a
  regra do 182 (12, `-140107` e `-143015`): +0,5 +-5,3 por decisao, -62 +-180 de HP por luta. O ganho era contra a crua.

### 7. Por que o Ninja perde da crua (34% de 29 lutas em espelho no §99, -312 +-118 de HP)
- Ele abre a defesa tanto quanto o rival (7,3 contra 6,8 vezes por luta), mas cada abertura rende 136 de HP contra 186. Os combos dos dois lados empatam; a diferenca e toda no neutro.
- De perto a v4 joga `GroundedPunch` ou `GroundedKick`; em 60 de 118 vezes a crua responde `BackSway`, que recua, e o golpe passa no vazio. Em 56 dessas 60 ela pune com `PalmStrike`:
  -179 de HP pra nos, +15 pra ela, **339 de HP por luta**.
- A mista do soco sai 99% porque ele ganha das 3 previstas (`GroundedSweep`, `NunChukLight`, `GroundedKick`): sao os melhores **ataques** dele contra nos **parados**. O recuo nunca entra. Contra
  ele o soco da 0 e deixa 220 de HP de troco; `DropKick`, que ja esta no cardapio, daria 115 e ainda ganha da 1a prevista.
- Por o recuo na previsao nao resolve de um jeito generico. No papel, nas 172 decisoes com a tabela inteira (HP por luta): melhor movimento dele como 4a coluna -41 +-25, no lugar da 3a -71 +-33,
  melhor resposta dele ao nosso golpe -21 +-40, melhor defesa dele +26 +-17.

### 8. Tentado e sem ganho (nao repetir sem dado novo)
Com 2 ou 3 previsoes (619 decisoes), nada sai do ruido em cima do 3 x 3: 4, 5, 6 ou 8 golpes; media no lugar do pior caso; coluna "ele espera" (**-4,4 +-2,2** de HP por decisao, com qualquer peso);
as jogadas que ele mais usou na luta como colunas, com ou sem peso pela frequencia; "Continue" como golpe nosso; peso da extensao 0,6 ou 1; extensao tambem contra "ele espera"; cardapio dele
sem filtro. Habito do rival (o que ele fez depois do mesmo golpe) acerta 20% em replay de gente.
- Gente espera mais que a IA original: em 29 replays humano x humano, 33% das escolhas simultaneas sao "Continue" (de 14 a 66% por jogador); a crua, 15%. A coluna "ele espera" renderia +14 de HP por
  decisao contra quem **sempre** espera e perde contra quem nao espera: com 33% empata.

### Aberto
- **O Ninja continua perdendo da crua em espelho.** A causa e a do item 7 (soco perto, ele recua e pune) e a memoria so evita a segunda vez, na mesma situacao. Colocar o recuo dele na previsao
  nao ajudou o Ninja no papel (-1 +-1 de HP por luta) e custou HP no total (-41 +-25).
- **Pista pro Boss (6 s):** por na tabela a melhor resposta do rival ao NOSSO golpe. Empata contra as jogadas reais, mas no pior caso (rival que responde certo sempre) sao +562 +-85 de HP por luta
  no papel, em 172 decisoes. Custa ~25 simulacoes a mais, que nao cabem em 1,5 s. Contra gente que aprende o padrao da IA e o que mais promete; falta testar em luta.
- **Notas em duas escalas:** 28% das linhas do nosso cardapio (movimento sem direcao e `Wait`) ainda trazem a nota da crua (`MOVE_EVAL_V3` 0). O A/B de ligar foi -220 +-155 no §99.

### Ponto de parada (2026-12-24)
- **Instalado = fonte:** `EnemyAI` build `190-final`. Builds 153 a 190 commitados e enviados ao GitHub em 2026-12-29, junto dos 10 commits locais que faltavam (45 testes Python ok).
- **Pra retomar:** os passos do "Ponto de parada" do §98 e do §99 continuam valendo. Pra comparar com o 182 sem trocar o build: `"w": {"TRAP_W": 0}` desliga a memoria; a guarda `ours` nao tem chave.
- **Decisao do usuario:** publicar na Workshop (la ainda e a 1.1.0, com parry sem timing, Grab sem Dash e os dois defeitos consertados no 182).

## §101 Pacote da 1.1.1 pra Workshop (2026-12-29, build `190-final`)
- Textos novos em `docs/workshop/`: `description.bbcode` (tambem dentro do `workshop_data.json`) e `changelog_1.1.1.bbcode`. Base: paginas do General AI, YOMIH AI, Speed Fix Fork e Expert AI.
- **Mod Options ja vem no jogo desde a 1.11.0**, no mesmo caminho `res://SoupModOptions/`. O mod avulso da Workshop nao e mais requisito.
- Prova: `queue_aceitacao.json` com o avulso desligado (`out/20261229-105418`): 12/12 sem crash, 10 contra humano simulado, nenhum erro de no `ModOptions` ausente no log. A tela do menu nao foi olhada.
- Rotulos do menu do mod em ingles; a opcao salva e o indice, entao nada muda pra quem ja tem o mod.
- Decisao do usuario: a pagina nao cita taxa de vitoria contra a IA original; fala de base consolidada e menos crash. **Proxima linha de trabalho: online, com o MultiHustle como suporte** (nada feito ainda; hoje todo override passa direto pro vanilla no online).
- `modupload` montada com o zip deste build. **1.1.1 publicada na Workshop em 2026-12-29 13:38** (descricao no ar conferida igual a do repositorio). Conferir na pagina se o Mod Options Menu saiu dos "Required items".

## §102 Revisao dos 3 pontos do dev de mod (2026-12-29, build `191-online`, 1.1.2, ainda nao publicada)
| Ponto | 1.1.0 | 1.1.1 | 191 |
|---|---|---|---|
| Log em pasta que nao existe | gravava em toda partida | desligado no PC dos outros, caminho `D:/dev` ainda no codigo | nenhum caminho absoluto no mod; a pasta vem de `YOMI_DEV_DIR` (lote) ou do texto de `user://enemyai_dev.flag` |
| `._ready()` / `._process()` | rodava 2x | corrigido | igual |
| Mexe no online | sim | nao em quem joga; **sim em quem assiste** | nao em nenhum dos dois |

- **Causa do furo de quem assiste:** `Network.multiplayer_active` tem getter que devolve false com `SteamLobby.SPECTATING` ou `Network.relay_spectating` (`Network.gd:261` do jogo). A guarda `_ai_online()` agora testa os tres.
- O mod continua estendendo `game.gd` (e assim que a IA entra na partida). No online cada override repassa direto pro do jogo.
- Guardas: `test_clientside.py`. **Nao testado:** assistir uma partida online de verdade (precisa de outra pessoa).
- Prova no jogo: 4 lutas contra humano simulado (`out/20261229-134817`, dificuldades Easy, Hard e Boss), 4/4 sem crash, log de desenvolvimento gravado na pasta que o rodador passou.

## §103 Diagnostico do MultiHustle 0.6.3 no jogo atual (2026-12-29)
- **Pausado:** o usuario vai pedir permissao ao autor (uGuardian) antes de continuar.
- Como vem da Workshop nao compila: `game.gd:1143` usa `ghost_time`, que o `game.gd` do jogo nao tem mais. O `EnemyLocalCoop/game.gd` cai junto (`players` nao declarado) e o jogo fecha ao comecar a luta (0xC0000005, 8 s).
- Com uma copia temporaria que declara `var ghost_time = 0.0`: a 2v2 abre, as 4 IAs acham o MultiHustle e decidem o 1o turno (177 a 254 ms cada, `difficulty` do perfil). O jogo fecha no 2o turno (0xC0000005, 18 s). **Causa nao investigada:** pode ser do MultiHustle ou nossa.
- Risco de base: ele reescreve ~20 funcoes inteiras do `game.gd` (`start_game` 177 linhas contra 254 no jogo, `apply_hitboxes`, `tick`, `ghost_tick`...), entao o que o jogo mudou nelas se perde. Nenhuma assinatura conflita.
- Online: a pagina diz "Currently Singleplayer ONLY"; no `ModMain.gd` dele as extensoes de `SteamLobby` estao comentadas.
- Teste: `python tools/batch/run_coop.py` (perfil isolado, copia corrigida so durante o teste, nada fica instalado).

### Ponto de parada (2026-12-29)
- **Instalado = fonte = `modupload`:** `EnemyAI` build `191-online`, versao 1.1.2. Tudo commitado e no GitHub.
- **Workshop:** no ar ainda a 1.1.1 (build 190, conferido em 2026-12-29). A 1.1.2 esta pronta: abrir o Workshop Mod Uploader, `refresh`, ID `3853844733`, colar `docs/workshop/changelog_1.1.2.bbcode` nas notas, enviar.
- **Depois de "publiquei":** conferir data e descricao pela API publica (`GetPublishedFileDetails`, sem chave; a pagina HTML da Steam da 429 depois de poucos pedidos) e trocar 1.1.1 por 1.1.2 no README e aqui.
- **Pendente do usuario:** enviar a 1.1.2; tirar o Mod Options Menu dos "Required items"; mandar a mensagem ao uGuardian (nao confirmado se ja foi); responder ao comentario de crash; opcional, video na galeria (`docs/media/demo.mp4`).
- **Plano do 2v2 (decisao do usuario):** 1o 2v2 offline com IAs, 2o 2v2 online com 2 jogadores contra 2 bots. Base MultiHustle se o autor permitir; se nao, achar outro caminho. Nada que use o MultiHustle e publicado sem a permissao.
- **Pra retomar o 2v2:** `python tools/batch/run_coop.py --secs 60` (jogo fechado) reproduz o crash do 2o turno em ~20 s. Primeiro passo: descobrir se a culpa e do MultiHustle ou do `EnemyLocalCoop`, ligando `random_ai` (sem simulacao). O `AIController.gd` do coop e de antes da v4: nao tem os consertos dos builds 92 a 191.
- **Se o uGuardian nao for atualizar:** publicar uma copia corrigida do mod dele exige outra permissao, alem da de depender dele.

## §104 2v2 proprio, dentro do Enemy AI (branch `feat/2v2`, 2026-12-29)
**Decisao do usuario:** nao usar o MultiHustle. O 2v2 entra no proprio Enemy AI, com botao de modo; so 1v1 ou 2v2. Ordem: 2v2 com 4 IAs, depois 2v2 local com um amigo, depois online. A etapa seguinte so comeca com a anterior testada com todos os personagens.

### Como funciona (`mods/EnemyAI/Duo.gd`)
- Extensao separada do `game.gd`, escrita a partir do codigo do jogo. Sem `match_data.duo`, toda funcao so repassa.
- 4 lutadores em `duo_f` (assentos 1 a 4). `p1`/`p2` viram uma visao: a dupla que o codigo do jogo enxerga naquele instante. Colisao e golpe rodam o codigo original uma vez por dupla inimiga.
- **Times por paridade: 1 e 3 contra 2 e 4.** O jogo calcula o inimigo de um objeto como `(id % 2) + 1` (`game.gd`, `apply_hitboxes`).
- `opponent` = inimigo vivo mais proximo, trocado so na abertura do turno e nunca no meio de combo ou agarrao.
- IA: cada decisao e uma dupla 1v1 (assento x oponente) num ghost normal de 2. Custo por decisao igual ao 1v1, mas ela nao ve os outros dois.
- Combo e contado por atacante (o contador fica no atacante). Combo compartilhado ainda nao existe.
- Teste: opcao de lote `duo: ["Wizard", "Robot"]` (assentos 3 e 4), fila `queue_duo1.json`.

### Opcao "Hide enemy move list" (`HidePanel.gd`), ligada por padrao
O painel do assento da IA fica transparente e sem clique, mas continua "visivel" pro jogo, porque a IA le o menu dele. Conferido em gravacao de uma luta Cowboy x Ninja com `fake_human`.

### Estudo do online com 4 lutadores (so leitura do `Network.gd`, nada testado)
- O jogo tem so 2 lados na rede (`opponent_player_id` devolve 1 ou 2; `action_inputs`, `commit_hashes`, `ticks` tem so as chaves 1 e 2).
- Cada turno: os dois mandam o hash da jogada (`multiplayer_commit_hash`), e so depois a jogada (`send_action_reveal`: action, data, extra). O hash cobre o `extra` inteiro.
- **Caminho proposto:** as jogadas dos 2 bots vao dentro do `extra` do host. O jogo ja entrega, confere o hash e grava no replay, sem canal novo. Todos escolhem em todo turno, entao sempre ha um envio do host pra carregar as dos bots.
- A escolha dos 4 personagens cabe no `match_data`, que ja e enviado inteiro (`send_match_data`).
- **A adaptar:** o amigo e o lado 2 na rede, mas joga no time do host: lado 2 da rede = assento 3 da luta.
- **Riscos:** o host precisa esperar os bots antes de travar a propria jogada; `client_side` do mod teria que mudar (os dois precisam do mod na mesma versao); espectador e reconexao nao estudados.

### Pedidos do usuario pra esta entrega
- Testar sempre primeiro com a IA no Easy.
- No fim dos testes e da entrega: repetir as lutas que ja causaram bug ou crash no Enemy AI (fila de regressao unica) e deixar essa repeticao agendada.

### Defeitos achados e corrigidos no 2v2
1. **Objeto de um terceiro na luta de 2** (bomba do Wizard, gancho do Ninja): a copia da simulacao so tem 2 lutadores, e o objeto procurava o dono (`creator`) que nao estava la; metodo em nulo mata o processo. Acontecia na sim da IA e na previa fantasma do jogo (`Main` chama `copy_to` direto). Conserto em `Duo.copy_to` e `Duo._ai_copy_to_ghost`: so copia objetos da dupla.
2. **Morto continuava jogando:** o codigo do jogo reabre p1 e p2 a cada turno. A IA de assento com 0 de vida nao decide mais.
3. **Replay de 2v2** apagava as entradas dos assentos 3 e 4 e nao trocava o oponente. Corrigido.
5. **Objeto do assento 3 ou 4 sem dono na sim** (Boss, bomba do Wizard no assento 3, tick 236): `fast_copy_to` refaz `objs_map` so com P1 e P2 antes de criar os objetos. Conserto em `Duo._ai_copy_objects`.
4. O ghost era destruido a cada troca de oponente; agora ha um por dupla (no maximo 2 por IA).

### Provas (2026-12-29)
- **1v1 igual ao build 191:** 992 decisoes em 6 lutas (3 Easy, 3 com simulacao), todas iguais (`queue_duo_reg1v1.json`).
- **2v2 Easy:** as 5 combinacoes de personagens do jogo terminam sem crash (`queue_duo_easy.json`).
- **Cuidado:** uma rodada saiu "ok" rodando 1v1, porque o deploy tinha falhado e o build instalado era o antigo. O rodador agora avisa `2V2 NAO RODOU` se nao houver assento 3.

### Ferramentas novas
- **Sensor de loop** (`tools/analysis/loop_report.py`): acha golpe ou ciclo de 1 a 4 golpes repetido por 8+ decisoes. Separa forcado, andando, produtivo e SUSPEITO. Roda no fim de todo lote (linhas `LOOP`).
- **Pular animacao** (opcao de lote `fast: true`): relogio solto e tela sem desenhar. Mesma luta, decisao por decisao; luta longa de 74 s para 28 s. No Boss ajuda pouco, porque o tempo e a IA pensando.
- **Regressao:** `queue_regress_all.json` agora tem as 22 lutas antigas (com mods) e as 6 do 2v2.
- **2v2 Boss:** as 5 combinacoes terminam sem crash, com limite de 240 ticks (`queue_duo_boss.json`). Medium nao testado no 2v2; luta Boss inteira tambem nao.
- **Condicao de vitoria do 2v2** (menu "2v2 win condition", `match_data.duo_win`): 0 = derrotar os dois (padrao), 1 = primeiro nocaute vence. Testado no Easy, 5 combinacoes + 1 no padrao, vencedor certo em todas (`queue_duo_win.json`). Por tempo, vence o time do lutador com mais vida, nao a soma do time.

### Regras e tela do 2v2 pedidas em 2026-12-29
- **Alvo da IA** (`Duo._duo_target_bonus`): distancia menos vantagens. Socorro a aliado em combo pesa mais; depois alvo indefeso e alvo com pouca vida. Pesos no olho, nao medidos contra o alvo mais proximo. A sim ainda nao enxerga os outros dois lutadores.
- **Ultimo vivo:** ganha uma vez metade do maximo de super e de burst (`_duo_last_stand`). Vida nao muda.
- **Fogo amigo** (menu "2v2 friendly fire", `match_data.duo_ff`, desligado): golpes e projeteis acertam o aliado; agarroes nao.
- **Tempo esgotado:** vence a maior soma de vida do time.
- **Tela:** time azul (1 e 3) e vermelho (2 e 4), seta na cabeca (escolha do usuario, `DuoIcon.gd`). Botao no canto troca a dupla mostrada (`DuoHud.gd`), so na tela de quem clica; vida em texto foi retirada a pedido. Botao = setas azul e vermelha (escolha do usuario). Trocar o HUD nao muda a luta: 634 decisoes iguais.
- **Combo da dupla** (escolha A do usuario): quem acerta uma vitima que o aliado ja esta combando continua a contagem dele (`Duo._duo_share_combo`). Evento `duo_combo`. O contador "hits" da tela continua por atacante.
- **Deploy falha calado se so olhar a ultima linha:** uma rodada valeu pro build antigo por isso. Parar se `deploy.ps1` sair com erro.
- Provas no Easy: `queue_duo_rules.json` 10/10 sem crash (5 com fogo amigo), bonus uma vez por luta.
- **Futuro:** reviver aliado; 2 contra 1 Boss (planejamento). **Descartado:** aviso de aliado em perigo, melhor de 3.

### Modo no menu, IA enxergando os 4 e hits somado (2026-12-29)
- **Menu** (`DuoMenu.gd`): botao "Mode: 1v1 / 2v2" na escolha de personagem do Singleplayer, listas do aliado e do 2o inimigo, aviso de que e offline. Escreve `match_data.duo`. A lista so mostra personagem ja carregado: o de mod entra depois de clicado uma vez na grade.
- **Contra humano:** `game._ai_human_controllers` poe uma IA em cada assento livre (`AIController.duo_seat`). Boss usa 1/3 do prazo, porque as 3 IAs pensam em fila.
- **IA enxerga os 4** (`AIController._duo_adjust`, `Duo.duo_copy_four`): cada finalista roda mais uma vez num ghost com os 4 lutadores, e a diferenca de dano entra na nota. So na v4, nao no Easy. Quem esta livre pra agir e nao e a IA nem o alvo fica parado na sim. Forca nao medida contra a versao sem isso (`DUO_W` 0 desliga).
- **Hits somado** (`DuoHud._physics_process`): so texto da tela; no lutador daria conquista da Steam por combo de dois.
- Teste do caminho humano: `queue_duo_human.json` (opcao de lote `duo_menu` = ms com o menu na tela).
- **Previa com os 4** (`Duo._duo_copy_preview`): o ghost do jogo nasce com `match_data.duo`, entao ja tem os 4; a copia do jogo roda por dupla e os objetos entram no fim. Avisos "Ready in" saem do humano e do alvo dele. Bot livre aparece sem golpe, pra previa nao entregar a escolha dele. Evento `duo_preview` no lote confere a copia (`bad` vazio) e o custo.

### Estrutura do online, 2a leitura (2026-12-29, so codigo do jogo, nada testado)
- **2 lados fixos:** `action_inputs`, `commit_hashes`, `ticks` e `opponent_player_id` so conhecem 1 e 2. Nao mexer nisso: a rede continua com 2 pessoas, e os 4 lutadores existem so na luta.
- **Turno:** cada lado manda o hash da jogada (`multiplayer_commit_hash`); com os dois hashes, manda a jogada (`send_action_reveal`), que cai em `player_objects[lado].on_action_selected`. O hash cobre `extra` inteiro, entao as jogadas dos bots viajam em `extra.duo_bots` do host, protegidas do mesmo jeito.
- **Assentos:** host = 1, amigo = 3 (times por paridade). Hoje `BaseChar.init` grava `player_objects[id]`; no 2v2, `player_objects[2]` tem que apontar pro lutador 3, e o painel do amigo (assento 3) tem que enviar como lado 2, porque `ActionButtons` so envia se `Network.player_id == player_id`.
- **Host espera os bots:** a jogada dele so trava depois de os 2 bots decidirem. Com bot morto, vai sem a jogada dele.
- **Humano morto:** o lado dele precisa enviar um `Continue` automatico, senao o outro espera pra sempre.
- **Sincronia:** `end_turn_simulation` so libera o turno com o mesmo tick nos 2 lados; compara tick, nao vida nem posicao. Pro 2v2, mandar junto uma soma das vidas e posicoes dos 4 pra pegar divergencia cedo.
- **Resync:** `send_opponent_replay_for_resim` manda `ReplayManager.frames` inteiro, que ja inclui os assentos 3 e 4. `p1/p2_undo_action` so conhecem 2.
- **Versao do mod:** com `client_side: true` o jogo nao compara o mod entre os 2 PCs. Trocar pra false impediria jogar 1v1 online com quem nao tem o mod. Melhor: manter true e fazer aperto de mao proprio (build + modo) antes de liberar o 2v2.
- **Teste sem amigo (provado em 2026-12-29):** `queue_net.json --jobs 2` abre 2 jogos no mesmo PC (`NetTest.gd`, opts.net host/join) e faz uma partida online 1v1 real pela conexao direta, so em 127.0.0.1. `net_report.py <pasta>` compara os 2 lados tick a tick. Nao cobre: Steam (exige 2 contas), atraso e perda de pacote de internet.
- **Lados sorteados:** `assign_players` embaralha; o host pode ser o lado 2. O 2v2 tem que mapear assento por quem e host, nao por `player_id`.
- **Quem vale na rede e `cl_port/Network.gd`** (extensao do proprio jogo): troca `register_player`, `host_game_direct`, `player_connected`. O cadastro leva a lista de mods (`_direct_mod_payload`); sem ela o host cai em `_compare_checksum`.
- **Copia de teste do jogo:** `python tools/batch/stage.py <copia>` + `YOMI_GAME_DIR=<copia>`: testa um build novo sem tocar no jogo instalado.
- **Sem estudo ainda:** espectadores (Steam e relay), revanche e desconexao no meio.

### ABERTO: crash raro no Boss 2v2 com 4 IAs (2026-12-29)
- Lote 20261229-171106 (sem procdump): caiu em 2 de 7, Robot x Wizard + Mutant/Cowboy no tick 163 e Wizard x Mutant no tick 134, depois das 4 decisoes, sem simulacao em voo (`inflight` vazio). Nenhum evento no Windows.
- Com procdump, as mesmas lutas: 10 de 10 ok (2 no build antigo, 8 no com o resync da previa). Humano simulado x 3 Boss com procdump: 2 partidas inteiras ok, 476 previas.
- Sem procdump, depois: 8 de 8 ok no build novo (20261229-184709) e 8 de 8 ok no antigo (20261229-185501). Ou seja, nem procdump nem o resync da previa explicam: a queda nao se repetiu em 26 tentativas. Cada par usa a mesma semente, entao sao 2 lutas repetidas, nao 26 lutas diferentes.
- Causa desconhecida. O `run_batch.py` agora grava o codigo de saida (`exit`): 0xc0000005 = crash do jogo, 0x1 = processo encerrado por fora.
- **Medium e Hard 2v2:** 10 de 10 ok ate 600 ticks (`queue_duo_mid.json`, 20261229-190327), sem loop suspeito.
- **Personagens de mod em 2v2** (`queue_duo_mods.json`: Diavolo, Sans, Undyne, Chara). A 1a rodada deu ok falso: virou 1v1 calado (aviso `2V2 NAO RODOU`). Tres defeitos consertados:
  1. O jogo so carrega personagem de mod no clique, dos lados 1 e 2. `DuoMenu.load_chars` carrega os 3 e 4 no Go, e a lista mostra os ainda nao carregados.
  2. Crash (Chara, tick 47): mods leem `Main.match_data.selected_characters[opponent.id]["name"]` (12 dos instalados). `_duo_start` cadastra 3 e 4.
  3. Luta sem fim (Undyne): a vez do aliado abria a escolha do lutador ocupado, que cancelava a propria transformacao; o tempo e o inimigo ficavam congelados. `_duo_lock_turn`/`_duo_apply_lock`: ocupado sem inimigo dele livre so faz Continue (evento `duo_lock`). Custo: WhiffInstantCancel e Burst tambem ficam fora nessa hora, igual ao 1v1.
- **Replay do 2v2** (`tools/analysis/replay_duo_check.py` compara tick final e vida dos 4): 19 de 19 iguais com personagens do jogo (Easy, Boss, jogador simulado). Com mods, 2 defeitos consertados:
  1. Assentos 3 e 4 de mod nao carregavam e o replay abria como 1v1. `DuoMenu._on_loaded_replay` carrega antes (religado no `_enter_tree`, porque `Global.reload` recria o Main).
  2. Introducao de mod (25 dos instalados) guarda as variaveis do oponente, id junto, e devolve a cada tick. Com troca de alvo, o lutador 3 virava id 1 e a jogada dele era gravada por cima da do 1. `_duo_keep_opening`: quem ainda esta no estado inicial fica com o 1o oponente. Depois: ids certos em 7359 ticks e replays iguais.
- **Previa enquanto o bot pensa:** `duo_think_begin` empresta o combo do aliado ao lutador real, e a previa copiava esse valor (dano menor). `_duo_copy_preview` agora devolve o valor proprio. As "27 de 40 diferentes" no Medium com mods nao eram previas do jogador: era a copia da IA desviada pra ca (ver "Ponto de parada", crash com mods).
- **Memoria:** 5 jogos juntos (3 Boss + 2 com mods) fizeram o sistema matar os lotes em 2026-12-29. Usar no maximo 2 jogos sem mods ou 1 com mods.
- Dump com mods ocupa ~5,7 GB e a captura deixa a luta ~3x mais lenta: usar `--procdump never` e ligar so pra um crash que se repete.
- **Rodada final do dia com a trava de turno instalada:** Boss 5/5 (20261229-195621, 240 ticks), jogador simulado 4/4 (195622), Easy 10/10 (200230), 1v1 992 decisoes identicas ao build publicado (195624). Previa: 5 de 858 diferentes do real (nao analisadas).

### Ponto de parada do 2v2 (2026-12-29, 21:50, pausado a pedido do usuario)

Branch `feat/2v2`, nada commitado (tudo em `git add`). Build 192-hide instalado no jogo = codigo atual. Workshop intocada.

- **Passou neste build:** 1v1 igual ao publicado (20261229-204908), Easy 10/10 (205252), regra de vitoria 6/6 (205547), jogador simulado 4/4 (205734), mods no Easy 4/4 (210153).
- **Crash repetivel com mods no Medium: ACHADO E CONSERTADO (22:20).** As 3 lutas caiam sempre nos ticks 157, 13 e 28. Com personagem de mod, `_ai_copy_to_ghost` chama `copy_to`, que o `Duo.gd` desviava pra copia da PREVIA quando o ghost tem 4 lutadores. Ela trocava a dupla no meio de `duo_copy_four`: o lutador 3 era escrito no corpo do 1, e um estado que so existe num deles (`HitGrab`) dava nulo. So no simulado (Medium pra cima) e so com mod. Conserto: `copy_to` nao desvia com `game.duo_four`. As 3 lutas passaram dos ticks.
  - Sinal que estava la: `duo_preview` em massa enquanto os bots pensavam. A previa de verdade aparece 1 vez por turno do jogador.
- **Captura de crash rapida:** rodar com `_NO_DEBUG_HEAP=1`. Sem isso o Windows liga o heap de depuracao no jogo aberto pelo procdump: a mesma luta passou de 4 min sem cair; com a variavel, dump em 30 s.
- **Trava repetivel (Diavolo x Sans + Undyne/Chara, Medium, tick 696): ACHADA E CONSERTADA (30/12).** Lancada durante a conta de acertos, a lanca do assento 3 nascia com o id emprestado (1) e ficava com ele: `_duo_pair_hits` so devolvia o id de quem ja existia. Na luta real contava como projetil do aliado; na sim do 3 faltava, e o `current_blue` do mod procura a lanca num laco sem fim. Agora objeto novo recebe o id do dono. Vale pra qualquer personagem que crie objeto ao acertar.
- **Combo zerado na copia de 4 (previa e sim da IA):** copiar um lutador em `Burst` roda o `_enter`, que zera o combo do oponente, e esse podia ser da dupla ja copiada. `_duo_pair_opp` prende o oponente a dupla durante a copia. Previas do jogador simulado: antes 8 linhas diferentes em 634, depois 0 em 582.
- **Rodada de 29-30/12 antes desses 2 consertos:** 1v1 identico, Easy 10/10, vitoria 6/6, jogador simulado 4/4, Boss curto 5/5, Boss completo 3/3 (5/5 somando a tarde), regressao 29/29, mods no Easy 4/4, mods no Boss 3/3, Medium 2/3 (a trava acima), replays 23/23 iguais.
- **Jogo travado:** `procdump64 -ma <pid>` e `tools/dump/dump_gdstack.py` (le dump sem excecao, thread principal).
- **Outro defeito aberto:** crash antigo do Boss 2v2 (2 vezes, nao se repetiu em 26+ tentativas).
- **Retomar a fila:** arquivos em `tools/batch/out/_retomar_2v2/` (fora do git). `final2.sh` pula fase com `BATCH DONE` no log; ajustar `O=` pra essa pasta e apagar `z_modshard.log`.
- **Depois dos testes:** 2v2 com amigo no mesmo PC (o usuario testa por ultimo), depois online.

#### Rodada de 2026-12-30 (madrugada) e dois defeitos novos

Suite inteira: 1v1 identico, Easy/regras/vitoria/humano simulado, Boss curto e completo, regressao 29/29 e mods
Easy todos ok. A trava do tick 696 (Undyne) nao voltou. Sobraram dois casos, ja corrigidos no codigo:

- **Luta que nunca acaba** (Diavolo x Sans + Undyne/Chara, Medium, 1 h de limite nas 2 tentativas, tick 3.800+ com
  limite 500). A transformacao da Undyne congela o oponente e soma 1 ao tempo por tick ate a cena terminar. Ela
  comecou contra a Chara, trocou de alvo pro Sans no meio, e a vez livre da Chara (que mirava nela) liberou um
  WhiffInstantCancel: cena cortada, `ANIM` ligado pra sempre. `_duo_holds`: com o oponente congelado (hitlag) nao
  troca de alvo nem ganha a vez pelo outro inimigo.
- **Replay diferente** (Boss, 25 de vida no fim). A IA sorteava com `target_player.randi_range`, o gerador do lutador
  ao vivo; o replay nao pensa e nao sorteia. So aparece quando o personagem usa sorteio no golpe. Agora
  `_ai_randi_range` usa um gerador da IA com o mesmo comeco (1v1 continuou identico, 992 decisoes). Quebraria o online.

Conferir: `_retomar_2v2/ver.sh` (6 lutas de mods + replays com sorteio por tick) e `_retomar_2v2/final5.sh` (resto).

**Resultado final (2026-12-30, 06h):** suite com as correcoes toda ok: 1v1 992 decisoes identicas, regras 10, vitoria 6,
humano simulado 4, Boss 5+3, regressao 29, mods Easy 4, mods Medium 3/3, mods Boss 3/3. Mais 8 lutas Easy longas com a
Undyne: a transformacao aconteceu em 3 e foi ate o fim (a trava barrou 20+ cancelamentos em cada uma das 2 conferidas).
Replays: 6/6 com mods iguais sorteio por sorteio, 22/23 no resto. O diferente era so do ambiente de teste: `luta.replay`
era gravado antes da trava trocar o golpe por Continue (ReplayManager.frames, o replay do jogo, estava certo).
`_duo_apply_lock` regrava o arquivo; repetido, igual.
Aberto: crash antigo do 2v2 no Boss (2 vezes, sem mods), nunca repetido, causa desconhecida.
**Proximo passo:** 2v2 com amigo no mesmo PC (o usuario testa por ultimo), depois online.

### Camera do 2v2 e prototipo do online (2026-12-30, 07h)

**Camera** (`DuoHud._frame_all`): o jogo so enquadra p1 e p2; em 14 lutas o 3 ou o 4 ficava fora da tela em ~30% do
tempo (estimado). Agora enquadra todos os vivos, abre o zoom na hora e fecha devagar. Medido quadro a quadro em 3 lutas: 0 fora,
menos quando o proprio mod foca a camera (`focused_object`, 77 de 598 quadros na luta de mods). Gravacao conferida.
Limite: no 2v2 a roda do mouse nao aproxima a ponto de cortar alguem.

**Online 2v2, prototipo so de teste** (`DuoNet.gd`; o menu nao oferece). 2 jogos no mesmo PC, 127.0.0.1, conexao direta:
- Lado 1 da rede = lutador 1, lado 2 = lutador 3, seja quem for o host (o sorteio de lados nao importa). Bots = 2 e 4.
- Cada um escolhe o seu na tela normal; o host monta `match_data` (escolha do lado 2 vai pro assento 3, bot no 2, regras juntas).
- So o host pensa pelos bots; as jogadas vao em `extra.duo_bots` da jogada dele. Morto envia `Continue` sozinho.
- Achado: o jogo abre a vez do p1 e do p2 em quadros separados e religa os dois; bot que envia no meio perde a vez e trava.
- Provas: 340 ticks Easy, 145 ticks ate o nocaute (host morto antes do fim) e 208 com bots Medium, 0 diferentes nos 4
  lutadores (vida, posicao, golpe, combo). 1v1 online 935 ticks 0 diferentes; 1v1 offline 992 identico; regras 10/10.
- Repetir: filas `queue_net_duo.json` e `queue_net_duo_full.json`; comparar com `_retomar_2v2/ndrep.py <lote>`.

**Falta pro online de verdade:** botao e lista de bots na tela online; aperto de mao de versao; travar o Select do host ate os
bots pensarem; desistencia e tempo esgotado (`UILayer` 1110/1120 usa `get_player(2)` = bot); painel de info do aliado;
espectador, revanche, queda e ressincronia; personagem de mod nos 2 PCs; Steam com 2 contas; ver a tela do convidado.

**Partida online inteira, gravada (20261230-070702):** vida cheia, bots Easy, 801 ticks, 0 diferentes, mesmo placar nos 2 PCs.
Video das duas telas: `_retomar_2v2/online.mp4` (gravador `netrec.py`). Vistos na tela, a corrigir na interface online:
- As barras abrem em 1 e 2: o convidado (lutador 3) nao ve a propria vida sem clicar na seta.
- Painel do aliado (balas do Cowboy) e relogio dele aparecem embaixo do bot 2.
- O fim mostra "P2 WIN" pra vitoria dos bots; o botao "Mode: 1v1" aparece na tela online sem fazer nada.

**2v2 online pronto pra ensaio (build `193-coop`, versao 1.2.0, 2026-12-30). Substitui o "Falta pro online de verdade" acima.**
Menu de verdade: na tela online de personagem o host tem o botao Mode, as 2 listas de bots e a dificuldade; o convidado ve o texto.
So liga se os 2 PCs tiverem o mesmo codigo do mod (md5 dos scripts, trocado pelo `sync_name_color` do jogo, ids 101/102).
Sem o mod ou com outra versao: 2v2 bloqueado com aviso, 1v1 normal. O jogo NAO compara a versao (mod `client_side`).
- Interface: cada pessoa abre na propria dupla; "You" so no proprio lutador (previa inclusive); um relogio so; "BLUE/RED WINS";
  chat escondido na luta; o resultado nao entra na estatistica de vitorias da Steam.
- Camera: `_frame_all` poe os pes entre y 70 e 225 (VIEW_H 155, VIEW_Y 32, `limit_bottom` segue o zoom). 1284 quadros: 0 fora, 0 atras dos botoes.
- Consertado: luta refeita (revanche, resync, replay do fim) travava ou caia: meta `ai_net_bots` e paineis dos bots presos na luta anterior.
- Host x convidado, 0 ticks diferentes: desistencia dos 2 lados, saida, queda do amigo, tempo esgotado, resync, revanche, Medium,
  Boss (4 pares, 153 a 201 ticks), personagem de mod, sem mod, outra versao (lotes 20261230-081521, -081959, -091356, -091400).
- Regressao: 1v1 offline 6/6 identicas; regras 10, vitoria 6, humano falso 4, Boss 5, mods 4, regressao 29: 0 crash.
- 1 host nao abriu (`boot_hang`, 8 jogos ao mesmo tempo, antes de qualquer evento); repetido ok e +3 pares ok. Causa nao achada.
- Partida inteira gravada na versao final: 865 ticks ate o fim, 0 diferentes, RED WINS nos 2 PCs (`_retomar_2v2/online_final.mp4`).
- "P1 WIN" no log do NetTest em teste cortado por tempo e o texto padrao escondido, nao o fim da luta.

**Nao testado:** Steam com 2 contas, relay, espectador, atraso de rede real. Conhecido: conquista pode contar pra pessoa do lado 2
por acao do bot 2 (`is_you()` usa id 2); `/em` do lado 2 sai no bot 2; o lobby da Steam mostra o bot como personagem do convidado.
Ferramentas: `tools/batch/out/_retomar_2v2/` (`netrec.py` grava as 2 telas, `ndrep.py` compara, `fin.sh` roda tudo, filas `g1/g2/h1/h2`).

**Rede ruim e resync (build `194-resync`, 1.2.0, 2026-12-30, pacote em `modupload`, envio e do usuario).** `lagproxy.py` (UDP entre os 2 jogos,
atraso/variacao/perda). 120 a 350 ms e ate 8% de perda, corte de 8 s: 0 ticks diferentes.
- **Resync com atraso travava ou caia** (sem atraso passava). 3 causas: cada PC escolhia sozinho o tick de volta; `Network.undo` era apagado
  por uma vez que abria no meio, e a luta nova nascia sem DuoNet; o aviso de tick do mais rapido se perdia enquanto o outro refazia.
  Agora: `DuoNet.resync` (troca o tick, "ok" dos 2), `Duo.duo_resync`, `_born_step` (a vez so reabre com as 2 lutas novas prontas).
  Provas: 20261230-102313 (2 na mesma luta, tick 0, pelo host, pouca vida), 0 diferentes.
- Lado 2: `/em` sai no lutador 3 e conquista do bot 2 nao conta mais (`_fix_side2`; conquista conferida so pela marca `is_in_replay`).
- Troca 2v2/1v1 na revanche, Mutant x4, Wizard Hard: 0 diferentes.
- Bateria final: 1v1 6/6 identicas, regras 10, vitoria 6, regressao 29, Boss 5, mods 4, online 32 ok. 3 `boot_hang` com a maquina cheia, refeitos ok.
- **Aberto:** 1 crash 0xc0000005 no 2v2 OFFLINE (20261230-103933/4-1, Mutant x Wizard, humano falso rapido, tick 980, depois das decisoes e antes
  da previa). Replay ok e 6 repeticoes com dump (`hr.json`) sem cair. Causa desconhecida.

**1.2.1 (build 198-dific, 2026-12-30), depois da 1a luta 2v2 pela Steam real (1.2.0 publicada as 11:30):**
- A luta abriu e rodou com 2 contas. Queixa: "o player 2 nao ve o menu dele". O menu existia, na direita, com a vida
  dele na esquerda; o menu cheio da esquerda era o do aliado (so previsao). Ocupado, o proprio menu so tem "Hold".
- `DuoHud._dock_menus`: o botao do canto troca vida e menu juntos; o player 2 ja abre com os dois na esquerda. So troca
  de lugar na tela, cada painel continua com o seu lado da rede. Volta ao normal no 1v1 e no replay.
- `DuoMenu._tip_build`: janela ao ligar o 2v2 (OK + checkbox "Don't show again", arquivo `user://enemyai_2v2_tip_off`).
- "freeze on ready" so da uma pausa curta na previa; "afterimages" OFF e o que tira as copias. O jogo nao tem opcao
  de prever so o proximo golpe.
- Checado: online 2v2, revanche, 2v2/1v1 e resync com 0 diferencas; telas do host, convidado e offline olhadas.
- `DuoMenu`: o botao "Mode" ficava em cima da grade quando ha muitos personagens de mod. Virou `1v1 | 2v2` encostado no topo,
  entre o P1 e as opcoes da luta, com as listas embaixo. Decisao do usuario: um visual so (3 vistas + botao View foram descartadas).
  `_mode` continua existindo escondido: guarda texto e trava, usados por NetTest e ModMain.
- Dificuldade no menu tambem no 2v2 offline (`match_data.duo_level`; comeca com o valor do Mod Options). `AIController._ready` roda
  ANTES de `Game.match_data` existir contra humano: ler de `main.match_data` (com `game.match_data` caiu 3 de 3).
- Listas ficavam travadas no offline depois de uma partida online: liberadas em `_refresh`.

**Times livres no offline (build 199-times):**
- `match_data.duo` = nomes dos assentos 3, 4, 5...; "" = vazio. Impar = azul, par = vermelho: 1x3 e `["", "B", "", "C"]` (1 contra 2, 4 e 6).
  O motor nao supoe mais 4 lutadores (`duo_side`, `duo_mates`, `duo_cover`). Mais de 4: outra linha em `DuoMenu.ROWS` e outra lista.
- `match_data.duo_humans` = pessoas neste PC (`[1]`, `[1, 2]` rival, `[1, 3]` aliada). Maximo 2: a tela tem 2 menus de golpe.
  Pessoa no assento 3 usa o menu P2 da tela (`duo_panels`); os bots leem paineis proprios, como no online.
- Fim por tempo compara a media de vida do time (na soma, o time de 3 ganharia sempre). Empate de tamanho: igual a antes.
- Previa: Main punha a jogada do menu P2 no lutador 2, que no online e um bot. Agora vai pro 3.
- Online segue 2 pessoas contra 2 bots.

**build 201-vistas:** botoes `1v1 / Teams` e View fixos no topo; View muda so as opcoes de time (3 vistas) (`user://enemyai_2v2_view`), pedidas de volta pelo usuario. Botao do canto embaixo do
botao de zoom, paginas sempre 1,2 | 3,4 | 5,6 (com amigo no mesmo PC tambem; o menu da pessoa 3 vai pra esquerda na pagina dela).
Previa "one turn" (`PreviewTurn.gd` + `Duo.ghost_tick`): o jogo simula 90 quadros fixos; aqui para quando alguem ocupado volta a poder escolher. Nao achei mod que faca isso.

**build 202-cartoes:** menu de times = cartoes lado a lado (P2, P3...), `+` poe, `x` tira ("None" saiu das listas). Maximo `MAX = 6` em `DuoMenu.gd`;
cada cartao novo sai do laco, basta subir o numero. So 1 amigo no mesmo PC (a tela tem 2 menus de golpe) e online continua 2 pessoas x 2 bots.
Testado: 1x5, 3x3 com amigo, 1x2, replay de 1x5 e 3x3 igual, 1x5 com mods ate o fim, 1x5 Boss (~1,5 s por decisao, por bot).

**build 203-pronto:** o usuario escolheu a vista 3: botao View e as vistas 1 e 2 sairam (a janela abre ao clicar em Teams; `Edit teams` reabre).
Quem falta dar Lock In: `Duo.duo_ready(seat)`; visto verde / tres pontos em `DuoIcon.gd`, texto "Waiting: ..." em `DuoHud.gd`. No convidado online os bots so aparecem prontos junto com o host.

**build 205-zoom:** numero dentro da seta (`duo_number`), etiqueta com o dono em cima da lista de golpes. Neste PC a lista segue o par mostrado
(`DuoHud._follow_lists`: some a de quem nao esta no par; quando a pessoa do par ja escolheu, pula pro par de quem falta; par so de bots mantem a ultima lista).
Zoom automatico tirado a pedido (`_frame_all`): so a roda do mouse / botao do jogo; a camera ainda segue o meio dos vivos.

**build 206-abas:** o botao de duas setas virou uma aba por par com os numeros (`_draw_tab`); em par so de bots a etiqueta da lista diz "(3 and 4 are bots)".
Numero na luta = numero do cartao (`match_data.duo_numbers`, assento -> numero): P2 no azul senta no 3, mas aparece como 2 azul. Pares do HUD
por numero, de qualquer time (`DuoHud._pairs`; o motor segue com `duo_cover`). Seta menor e do mesmo tamanho em qualquer zoom; "Waiting" com nome na cor do time.

**build 207-bots:** lugar de bot mostra so "3 BOT ENEMY" / "3 BOT ALLY" na cor do time; em par so de bots nenhuma lista de golpes aparece (na vez nova a tela volta pra pessoa).

**build 208-big:** opcao "Big bots" (`match_data.duo_big` = assentos com 2x de vida e tamanho; `Duo._duo_grow` dobra desenho, corpo, golpes e
agarroes; projetil e distancia andada nao). Golpes do bot aparecem na cor do time (`DuoMoves.gd`, marcas da abertura do turno em `duo_options`).
Online: 2v2 so com a mesma versao nos 2 PCs (`DuoMenu._peer_ok`), 1v1 online sem nada do mod (`PreviewTurn.plain_online`); `DuoLobby.gd` marca
"2v2"/"old" na lista da sala da Steam (so testado com cartao falso). Teste do amigo sem mod: opts `no_hello` + `net_force`.
**build 209-player:** o cartao do P2 estava em "Bot" no GO e a tela nao deixava claro: botao agora BOT / PLAYER (verde) e a linha "Players: ... Bots: ..."; o lote clica no botao de verdade.

**1.2.1 publicada 2026-12-30 16:59 (build 209). 1.2.2 (build 213-resync):** resync no 2v2 online fechava o jogo (0xc0000005) ou parava a luta.
Causa (2 dumps): `ActionButtons._send_ui_action` espera 2 quadros e chama `update_buttons`; luta refeita nesse meio = lutador que ja morreu.
Vale para os 2 menus da tela (clique ou Lock In da pessoa) e, no host, para os menus escondidos dos bots (`AIController._duo_panel`).
Correcao em `DuoNet`: `_shut_panels` fecha os da tela e para o `_process` de todos, 6 quadros depois a luta e refeita, `_open_panels` religa no fim de
`_born_step`. `_reopen` (reserva) reabre menu escondido com a vez aberta. 180 resyncs (`net_act` com `gap: 1`) sem falha; antes 1 a cada ~13 a 31.
O build 211 passou 48 resyncs e ainda caia: resync raro no teste (a cada 40 ticks) nao prova nada, usar `gap` baixo e `net_click`.
Pilha do dump: `dump_gdstack.py` precisa do pacote `minidump` (venv a parte). Com procdump ligado, 2 de 16 pares ficaram presos no boot, antes do mod.
1.2.2 publicada 2026-12-30 23:38 (conferida: tamanho, descricao, notas). Falta testar o resync pela Steam com 2 contas.

## §105 Fechamento da 1.2.2 e resposta ao dev de mod (2026-12-31, build `213-resync`, commit `7146c4e` em `feat/2v2`, enviada ao GitHub em 2026-12-31)
**Publicado em 2026-12-30:** 1.2.0, 1.2.1 (16:59) e 1.2.2 (23:38), item 3853844733.

**As 3 criticas do dev de mod, conferidas no codigo da 1.2.2:**
| Critica | 1.1.0 | 1.2.2 |
|---|---|---|
| Log em pasta que nao existe | gravava em `D:/dev/...` em toda partida | nenhum caminho fixo; log de dev so com `YOMI_DEV_DIR` ou `user://enemyai_dev.flag` |
| `._ready()` / `._process()` do base 2x | sim | zero chamadas |
| Muda o jogo online | sim | 1v1: IA e mudancas na luta desligadas, para quem joga e assiste. **2v2 online muda a luta nos 2 PCs, de proposito**, so com a mesma versao nos dois |

- O `_metadata` continua `client_side: true`: certo pro 1v1, nao pro 2v2. O mod ainda estende `game.gd`; fora do 2v2 `Duo.gd` repassa pro jogo.
- `test_clientside.py` nao foi rodado antes da 1.2.2 e dava alarme falso (`set:\n` num texto do `DuoMenu.gd` parecia caminho `X:\`). Regra ajustada:
  a letra do disco nao pode ter outra letra antes. Roda OK no codigo publicado.

**Bateria da 1.2.2 (arquivo final):** 6 lutas 2v2 online com resync, 2v2 online com revanche e amigo com outra versao (virou 1v1): 0 diferencas entre
os PCs; 3 replays iguais; 3 lutas 1v1 offline ok. Os 180 resyncs com `gap: 1` foram em 7 lutas, no mesmo codigo antes de empacotar.
Filas: `queue_net_resync_*.json`; como rodar: `tools/README.md`, "Online 2v2 tests".

**Ponto de parada, o que falta:**
1. Ensaio pela Steam com 2 contas: marca "2v2" verde na sala, luta curta, resync uma vez. Nunca feito.
2. Apagar `override.cfg` da pasta do jogo quando o usuario terminar os testes (liga `flush_stdout_on_print`, criado por nos).
3. Juntar `feat/2v2` na `main` (a branch ja esta no GitHub): so com o usuario mandando.
4. Assistir a um 2v2 sem o mod: provavelmente mostra uma luta errada. Nao testado.
5. Sem causa conhecida: 1 queda 2v2 offline (Mutant x Wizard, tick 980), 2 no 2v2 Boss, jogo preso no boot (2 de 16 pares com procdump). Nenhuma repetiu depois.
Ideias guardadas: reviver aliado, 2 contra 1 Boss. Voltar versao: `%APPDATA%/YourOnlyMoveIsHUSTLE/modupload_backup_1.2.1`.
