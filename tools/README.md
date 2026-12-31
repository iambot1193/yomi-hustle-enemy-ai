# tools/

Development tools for the Enemy AI mod. **Nothing in this folder ships in the mod zip**: `build/deploy.ps1`
packs only `mods/EnemyAI/`. Every command below runs from the repository root.

Most code comments and the long design log (`docs/ESTADO_ATUAL.md`) are in Portuguese. This file is the
English entry point; section numbers like §89 point into that log.

## Quick map

| Folder | What it is for | Most used command |
|---|---|---|
| [`build/`](#build) | check, pack and install the mod | `powershell -File tools/build/deploy.ps1 EnemyAI` |
| [`batch/`](#batch-headless-matches-in-parallel) | headless matches, many at once | `python tools/batch/run_batch.py tools/batch/queues/<queue>.json --jobs 6` |
| [`batch/sweep.py`](#sweeppy-every-move-of-every-character) | test every move of every character for crashes | `python tools/batch/sweep.py` |
| `batch/queues/` | match queues (JSON) of past runs, reusable | |
| `batch/out/`, `batch/logs/` | results and text logs (local only, gitignored) | |
| [`analysis/`](#analysis) | reports over `batch/out/` and `observer/` | `python tools/analysis/move_usage.py tools/batch/out/<run> md` |
| [`dump/`](#dump-reading-crashes-and-the-games-code) | crash dumps, and reading the base game's scripts | `python tools/dump/dump_gdstack.py <file.dmp>` |
| [`tests/`](#tests) | Python checks over the mod source (no game needed) | `for t in tools/tests/test_*.py; do python $t; done` |
| [`media/`](#media) | record a match to GIF/MP4, README charts | `python tools/media/record.py <queue> out.mp4` |

## Setup

- Windows, Python 3.10+, the game from Steam, and the mod deployed once (`build/deploy.ps1`).
- **Paths are hardcoded for my machine** (`D:\dev\yomi hustle`, `D:\Steam\...`). Edit the constants at the top of
  `batch/run_batch.py` (`ROOT`, `GAME_DIR`) and `build/deploy.ps1` (`$src`, `$dest`, `$check`) before using them elsewhere.
- Optional: `pip install minidump` (crash stacks), [ProcDump](https://learn.microsoft.com/sysinternals/downloads/procdump)
  at `crashdumps/tools/procdump64.exe` (full dumps on crash; without it a crash is still detected, just with no dump).
- Character mods are picked from the Workshop folder by their in-game name.

---

## build/

| File | What it does |
|---|---|
| `deploy.ps1 <ModFolder>` | Runs `gdcheck.py` on every `.gd`, strips the UTF-8 BOM (it breaks Godot's parser), zips `mods/<ModFolder>` and copies it to the game's `mods/` folder. Prints `PROBLEMS: 0` and `OK: build <tag>`. |
| `gdcheck.py` | Cheap GDScript lint: space indentation (Godot wants tabs), unbalanced brackets, `func` lines missing the colon or an indented body, and methods that only exist in Godot 4 (`Array.reverse()`...), which kill the release build. Catches what would otherwise only show up as "mod failed to load". |
| `zip_mod.py` | The zip step on its own. |
| `mods_desligados.txt`, `mods_religar.ps1` | List of Workshop mods I disabled (`.zip` -> `.zip.off`) to test in a clean game, and the script that turns them back on. |

The mod prints `EnemyAI: build <tag>` on load; the tag is the first line of `_ready` in `mods/EnemyAI/game.gd`.
Batch results carry the same tag, so you always know which build produced a result.

---

## batch/: headless matches in parallel

The idea: **one game process per match, several processes at once**, no human, no UI clicks. This is what made
testing fast enough to try many ideas: a decision change can be checked over 40+ matches in the time one
match takes by hand.

### How it works

1. `run_batch.py` writes a small JSON per match and starts the game with the environment variable
   `YOMI_BATCH=<that json>`.
2. `mods/EnemyAI/ModMain.gd` sees the variable and plays the menus by itself: Singleplayer, picks both
   characters, GO. Without the variable (game started from Steam) none of this code runs.
3. Both seats are AI. The mod appends one JSON line per event to `events.jsonl` (match start, every decision with
   timings, end of match) and one line to `result.jsonl`, then **closes the game**.
4. The runner watches `events.jsonl` live and classifies each match:
   - `ok`: a result line was written;
   - `crash`: the process died with no result;
   - `hang`: no new event for too long; the runner kills it;
   - `boot_hang`: no `match_start` within `BOOT_TIMEOUT_S`;
   - `timeout`: the match ran past its time limit.

   On a crash it reads the dump with `dump/dump_gdstack.py` and stores the GDScript stack. Then it **plays the same
   fight again without the AI** (`luta.replay`, rewritten at every move, so it survives the crash) and says whose bug
   it is: `culpa: mod` = the fight alone crashes the game, `culpa: sim` = it only dies while the AI simulates, `?` = the
   replay didn't open.
5. Matches run in a `ThreadPoolExecutor` with `--jobs N` workers. Launches are spaced by `LAUNCH_GAP_S`,
   because the game's ModLoader disables all mods after a launch that didn't finish booting
   (`modded.json: lastLaunchOk`), and launching too many at once trips it. The runner rewrites that flag while a game boots, so killing a batch
   doesn't leave your own next launch without mods.
6. The PC stays usable: a game only opens if 3.5 GB of RAM (and 2 GB of commit) would still be free, `--jobs` is just the
   ceiling. Once booted, each game drops to below-normal priority and gives back the RAM only the boot needed (a fight runs
   at full speed with 0.1 to 0.4 GB).
7. **Light profile:** when the queue has only the game's own characters, the games run with their own `%APPDATA%`
   (`tools/batch/out/perfil`) and every Workshop mod off. Same fight, decision by decision, with a third of the RAM and half
   the commit, and your own profile (`modded.json`, logs, replays) isn't touched.

### run_batch.py

```
python tools/batch/run_batch.py tools/batch/queues/queue_modcopy.json --jobs 4 [--procdump retry|always|never] [--concurrent]
```

Queue format:

```json
{"matches": [
  {"p1": "Ninja", "p2": "Cowboy", "variant": "baseline", "seed": 41000, "vclock": true, "no_turn_ui": true,
   "seat1": {"engine": "v4", "difficulty": 2}, "seat2": {"engine": "v4", "difficulty": 2}}
], "repeat": 1}
```

- `p1`, `p2`: in-game character names. `variant`: free label for reports. `pair`/`holder`: A/B pairing (see `make_queue.py`).
- `procdump`: per-match override of `--procdump`.
- Any other key is passed to the mod as an option. The common ones:

| Option | Meaning |
|---|---|
| `seat1` / `seat2` | per-seat AI config: `engine` (`crua`/`v3`/`v4`), `difficulty` 0-3, `max_ms` (decision deadline; `crua` has none and ignores it), and weight overrides (`obj_tail`, `proj_tail`, `w: {CONST: value}`...) |
| `seed` | fixed fight RNG seed, so the same queue replays the same fight |
| `vclock` | virtual decision clock: the deadline counts simulations instead of milliseconds, so results don't depend on PC load (needed for A/A reproducibility). Calibrated in build 171 on an idle PC (10 ms per simulation + 0.8 ms per tick); before that it charged 1.65x, so **virtual results from before 171 don't compare with newer ones** |
| `crua_fresh: true` | `crua` refreshes both button panels before deciding. **Always set it when `crua` is the reference**: without it `crua` as P1 decides with last turn's menus and plays weaker (20.8 instead of 27.6 damage per combo decision), so the same `v4` won 0.56 as P2 and 0.29 as P1 |
| `no_turn_ui` | skip the turn UI animation (faster) |
| `log_p1`, `log_v4`, `log_sv`, `log_obj`, `log_avail`, `log_juke` | extra event fields for specific reports in `analysis/` |
| `fid: N` | every N turns, plays in the ghost the moves both sides really sent and compares it, tick by tick, with what the match then did. **The final proof of the ghost copy: must be 100% equal.** Also works inside `replay`, with no AI (see `fid_replays.py`) |
| `fid_audit: <tick>` | on that turn the ghost walks in step with the match and `copy_audit` runs at every tick: shows what was already different before the mismatch reached the health bar. Use with `replay` and `fid: 9999` (~40 s) |
| `copy_check` | runs every simulation three times (fresh objects, then reused ones) and logs both scores: proves object reuse didn't change a result (blind to a fighter variable that leaks). `obj_reuse: false` turns the reuse off |
| `copy_audit: N` | every N decisions, compares the ghost with the real match field by field right after the copy: says which field leaked, and which list both sides share (`-> mesma lista`) (about 0.2 s each) |
| `replay` | plays a saved `.replay` with no AI and closes the game at the end |
| `follow: true` | with `replay`: the AI takes over at the last recorded turn. **Relives a crash that happened inside a simulation** (`culpa: sim`): point `replay` at the dead match's `luta.replay`, give the seat `max_ms: 40000` so it tries every move, then add `trace_from: 1`; the last line of `trace.txt` is what was running (~25 s per try, 4 out of 4 on the first one it was used for) |
| `probe`, `sweep_*` | special test modes, used by `sweep.py` (below) |

Output: `tools/batch/out/<run>/<match_id>/` (`events.jsonl`, `result.jsonl`, `batch.json`, `luta.replay`) and per run
`incidents.jsonl` + `summary.json`. Dumps go to `crashdumps/<run>_<match_id>/`.
Stdout lines `INCIDENT ...` and `BATCH DONE ...` are meant to be grepped or watched.

### make_queue.py

Builds reproducible queues:

```
python tools/batch/make_queue.py collect --seeds 16 --out tools/batch/queues/queue_collect.json
python tools/batch/make_queue.py ab --opt "{\"w\": {\"PROJ_TAIL_TICKS\": 40}}" --seeds 30 --out q.json
python tools/batch/make_queue.py ab --mirror --seeds 10 --out q.json      # no --opt = A/A control
```

`ab` makes **pairs**: same matchup and seed, the option on one side and then the other, so a result is a pair
score instead of a noisy win rate (`analysis/ab_report.py`). Lesson learned the hard way: 20-match arms produced
fake gains twice; comparisons here use 40+ pairs and an A/A control.

### spsa.py: tuning the evaluation weights

A weight is worth about as much as the luck of one fight, so small steps get lost in the noise. The screening moves
**every weight at once between two values**, in an orthogonal design (no weight ever moves together with another), always
against the raw original engine. Every fight then says something about every weight:

```
python tools/batch/spsa.py --screen 80 > q.json             # 80 combinations + the opposite of each = 320 fights
python tools/batch/run_batch.py q.json --jobs 10 --procdump never
python tools/batch/spsa.py --fit tools/batch/out/<run>      # effect of each weight in HP per pair, with its error (also reads a partial run)
```

Move only what clearly beats the error, then check the new set against the old one on fresh seeds. Without `--screen`/`--fit` it runs the
older SPSA loop (small random steps, ESTADO §91).

### sweep.py: every move of every character

Built to find **which move crashes the game when the AI simulates it** (the original bug: Diavolo's AirGrab
killed the game on hit). Instead of playing matches and waiting for a crash, it tests each move directly:

```
python tools/batch/sweep.py --new --full            # just downloaded mods: full kit of every character never swept
python tools/batch/sweep.py                         # every character the installed game shows, 5 games at once
python tools/batch/sweep.py Alonso                  # one character
python tools/batch/sweep.py Alonso --pos anti --pos canto          # only some situations (a whole group)
python tools/batch/sweep.py Alonso --only PinSummon --pos chao10   # one move, one position
python tools/batch/sweep.py Alonso --only PinSummon --pos chao10 --var 2 --real   # one aim, on the live match, no ghost
python tools/batch/sweep.py --pos chao300 --pos ar300   # moves that hit from far; read with analysis/reach_check.py
```

The character list comes from the game itself, so a new mod needs no code change. For each character it opens one
game in `probe: sweep` mode (code in `mods/EnemyAI/game.gd`, `_ai_sweep`):

1. waits for the **first real turn**, so the intro has fully played (some characters only enter their normal stance at the end of the intro);
2. reads the move list from P1's action buttons;
3. for every move and every situation in the table below, it:
   - places both fighters and copies the match into the AI's own ghost, **the same way the AI does**;
   - skips moves the menu would hide there;
   - takes the aims from the AI's own variant list: the one pointing at the opponent in every situation, plus one
     not yet tested, so each aim runs at least once (`--aims` runs all of them everywhere);
   - queues the move, simulates up to `--ticks` ticks (stops early 10 ticks after a hit, or when the move ends);
4. writes `sweep` before and `sweep_ok` after each simulation.

| Group (`--pos`) | Situation |
|---|---|
| `chao`, `ar` | both on the ground / both in the air, 10, 25, 60, 120 px (300 and 450 only when asked) |
| `anti`, `cima` | opponent in the air above / tested character jumping in, 25 and 60 px |
| `esq`, `canto` | facing left / opponent against the wall |
| `defende`, `apara` | opponent blocks with the wrong timing / parries on the exact tick |
| `ataca`, `contra` | opponent uses its fastest move (interrupts) / its slowest move (gets hit during it) |
| `caido` | opponent knocked down |

The table is `_SWEEP_POS` in `game.gd`; `sweep.py` reads the names from there and refuses an unknown one.

**Full-kit modes** (builds 122-128, ESTADO §90): moves that never show in the idle menu. `--full` runs the first four
in sequence, each one only with what the previous ones left untested, and writes `auditoria.md`.

| Mode | What it tests | Input file made by |
|---|---|---|
| `--chain X.json` | B from inside A (A queued, B injected when it shows in the menu) | `analysis/kit_report.py --chain-out` |
| `--chain X.json --force` | B from a state without a button (Hold, Knockdown): A entered by `change_state` | `analysis/kit_audit.py --from-out` |
| `--ctx X.json` | Burst / Brace (while getting hit), WhiffInstantCancel (after a whiff) | `analysis/kit_audit.py --ctx-out` |
| `--unlock X.json` | moves gated by a character resource or stance: sets the variables `is_usable` reads | `analysis/unlock_map.py` |
| `--extra X.json` | each extra-panel option flipped vs defaults, all visible moves | key list from the kit dump |

Reports: `analysis/kit_audit.py` (what was never executed, and why, from the static cancel graph),
`analysis/extra_effect.py` (which moves each panel option changes). The tools only test: the AI never
uses these per-character maps.

If the process dies, the culprit is the last `sweep` with no matching `sweep_ok`. `sweep.py` records it with
the GDScript stack and **relaunches from the next move**, so one run lists every crashing move instead of
stopping at the first one. Output in `tools/batch/out/sweep-<date>/`: `relatorio.json` and `relatorio.md` (crashes,
results per situation, attacks that never connected, aims left untested).

**Whose bug is it?** Every crash is replayed right away on the live match instead of the ghost (`--real` does it by hand):

- `ghost`: only crashes in the ghost, so the ghost copy differs from the real game, **our bug** (see the table below);
- `mod`: crashes on the live match too, a bug in the character mod itself, which isn't ours to fix; note it and drop the character from batch queues.

**Does thinking change the match?** The live match is read before each copy and again after the simulation. A `VAZOU` line
means simulating that move wrote into the live match (a character mod writing to `Global.current_game`): expected none.

Other flags: `--jobs`, `--gap` (seconds between launches), `--copy auto|fast|full`, `--audit` (below), `--all` (also test moves the menu hides), `--opponent`, `--dumps`
(full dump on every crash, slow, ~1.5 GB each). A launch waits until there is memory for one more game (~3 GB reserved each with 40 mods) and 3.5 GB left for everything else.

**Proving a change in the ghost copy**: sweep with the vanilla copy and with ours, then compare. Same move, same
situation, same result, or the copy is wrong (two runs of the same copy differ in 0 of 444 simulations):

```
python tools/batch/sweep.py --copy full Undyne Chara
python tools/batch/sweep.py Undyne Chara
python tools/analysis/copy_diff.py tools/batch/out/sweep-A tools/batch/out/sweep-B
```

A flaw both copies share doesn't show there. `--audit` compares the ghost with the match field by field after each
simulated move, and names the move that left something the next copy didn't clean (expected: no field listed):

```
python tools/batch/sweep.py --audit Undyne Chara
python tools/analysis/copy_report.py tools/batch/out/sweep-C
```

The sweep always starts from two idle fighters; a real fight is copied mid-move. The cheap way to prove that replays fights already recorded in `batch/out` (every batch match saves
`luta.replay`), with no AI: about 45 s a fight, and the same mismatch comes back at the same tick:

```
python tools/batch/fid_replays.py --jobs 3      # 20 fights, every character seen so far; --max 99 = every pair
```

Expected: `0 diferentes`. Two known exceptions, both the mod's own doing: Diavolo moves that call `TimeSkip`
(`NeutralBurst`, `TimeSkip*`, and `AirGrabCommand` or `GrabCounter` when they catch), which runs in deferred calls, outside a synchronous simulation; and Miko's super meter when a
combo ends (the bonus is behind `!is_ghost`), nothing else different. After that, a few live fights with `fid: 1`, where the ghost
carries thousands of the AI's own simulations (add `copy_audit: 1` to name the field), then:

```
python tools/analysis/copy_report.py            # newest run, or pass its folder
```

**False positives I hit, so the sweep now avoids them** (details in §89.2):
- `set_pos` silently ignores floats;
- a data panel not attached to a fighter returns null data;
- moves hidden by the menu crash and can't happen in a match;
- reading the menu before the intro ends hides most moves;
- the sweep must set `ReplayManager.resimulating` like the AI does, or vanilla throw release sounds hit a null player.

Ninja (vanilla) stays in the roster as a control: if a vanilla character crashes, suspect the test first.

### Ghost/real mismatches this found or explains

The AI predicts by simulating each option in a hidden copy of the match (the "ghost"). The original mod
created a fresh ghost for every simulation (always clean, but it froze the game for seconds per decision).
This fork **reuses** one ghost and copies the state over it. Anything the game's `copy_to` doesn't copy stays
stale or null in the ghost:

| Build | Case | What differed in the ghost | Fix |
|---|---|---|---|
| 53 | move in progress | game tick and current state vars not copied | copy them |
| inherited | `objs_map` nulls | fast copy left `null` for discarded objects | no longer planted (build 134); guard kept for mods that store `null` |
| 108 | Diavolo's Stand did nothing | `kingCrimsonID` not copied | copy character-owned vars |
| 109 | null sound player | `setup_audio` is deferred, ghost simulates the same frame | prepare audio on copy |
| 111 | Delta crash | the move's `data` shape differed from the panel's | match the panel's shape |
| 115 | **Diavolo AirGrab crash** | `kingCrimsonID` null in the fast copy | mod characters use the full `copy_to` |
| 120 | **Alonso PinSummon crash** | `dolls` held freed nodes from earlier sims | copy character vars, remapping object refs to the ghost's by `obj_name` |
| 134 | **parry timing from the previous sim** | ghost-only fields (`ghost_blocked_melee_attack`) are never copied | reset them before every copy. Own code since build 135: 134 called the game's `reset_ghost()`, which was added on 2026-12-20 and removed on 12-21 |
| 134 | sim matched the real turn only 95.4% of the time | `_enter` run by the copy changes both fighters | re-sync state vars and velocity after both copies (100%) |
| 134 | ghost ticking on its own | `_process`/`_physics_process` left on (2,400-6,600 ticks a match) | turned off |
| 134 | AI blind with Prediction off | ghost inherited `prediction_enabled = false` | ghost always predicts |
| 141-152 | twelve leaks: Wizard always hovering, super charged twice, Seigen's damage reduction, `WallSlam` side... | the game's `copy_to` assumes a brand new ghost: a field it doesn't write keeps the value of the previous simulation | write every one of them back (`_ai_reset_ghost_vars`, `_ai_sync_machine`, `_ai_copy_char_vars`); checked with `fid` |
| 154 | projectile hits in a combo dealt first-hit damage | the ghost's copy of a projectile in flight was owned by the opponent (`fighter_owner` looked up before `id` was set; the game's own ghost has this bug) | copy `id` before, and the owner itself after (a reflected projectile changes `id` but not owner) |
| 157 | **puppets, stands and drones lost their timed code** | field objects in the ghost weren't marked `is_ghost`, so a state already used in the match skipped its `_frame_N` functions, and `if not is_ghost` code ran inside simulations | mark them, like the game's `fix_ghost_objects` does |
| 156-158 | Temptress 1 px/tick too fast in a dash; cancel lists and cached position from the previous simulation | mods override `set_vel`; the state's `property_list` skips lists; `get_pos()` reads a cache only the tick renews | write to the body, copy the lists and the cache |
| 159 | **the AI's thinking changed the live match**: each simulated Raging Beast Grab added 200 ticks to its clock | character mods write to `Global.current_game`, which is the live match even inside a simulation | during our copy and our simulations `Global.current_game` is the ghost |
| 163 | throws placed the victim 22 px off once the AI had simulated a transformation | the new form's `sprite.frames` stayed in the ghost, and `ThrowState` looks the victim's position up by the current frame | copy the sprite node, frames, animation and frame |
| 165 | after a simulated throw, the victim's `Fall` kept the tick it was entered on in the previous simulation | leaving the throw during the copy drops the other fighter into `Fall`, after the copy had already judged that state unchanged | after copying, check again every state the ghost went through |
| 166 | the AI saw cancels that didn't exist, or missed ones that did (Ascender `Raiment`, Calamity `Guillotine`) | a move edits another move's `interrupt_into`; the edited one never ran, so its ticks looked unchanged | re-sync the cancel lists of every state whose `interrupt_into` differs, without copying the whole state |
| 167 | Simon got up in the simulation with the lying-down hurtbox (22x4 instead of 12x14); a deflected `RudeBuster` still belonged to its old owner | copying the moves of the history re-applies the hurtbox of one that already ended; `creator` becomes a plain name after a deflect, and the copy put the old owner's node there | copy the hurtbox last; keep the name |
| 169 | after one simulated hit, Gyre's `GRAVEDIGGER` lost its 999 hitstun; Mutant's juke delay and an object's birth data came from the previous simulation | every idle move hears `got_hit` and two of them store it; vanilla characters' own variables were only copied behind an option that was off; the copy overwrote `spawn_data` | watch `got_hit` like the other idle-written variables; always copy the character's own variables; keep `spawn_data` |
| 170 | with Unbridled, the AI saw the opponent stuck 4 frames longer than in the match | copying a fighter runs its move's `_enter`, and `GehennaSuper` adds 4 to the **opponent's** hitstun, already copied by then | copy both current moves and both bodies again, last |
| 182 | in combos the AI thought a stunned opponent could act from the first tick (95% of combo simulations), so true combos looked unsafe and every hit looked late | every turn the game sets `state_interruptable` on both fighters, and only `on_action_selected` clears it; the simulation queues the action directly | `_sim_turn_taken` clears it on both before the first tick (`test_sim_turn.py`) |
| 190 | the opponent's real move was missing from the prediction far more often when it shared a name with one of our last 3 moves (78% vs 48%) | the penalty for repeating **our own** moves compared only the move name, and the same score predicts the opponent | the penalty first checks whose move is being scored (`ours`, `test_trap.py`) |

Full table in `docs/ESTADO_ATUAL.md` §89.4, §97.6 and §98.

### Shell helpers

`run_chain.sh` (run several queues unattended, prints the game build before each), `rebateria.sh`,
`run_aim_mods.sh`: one-off chains kept as examples.

---

## analysis/

Each script takes one or more `tools/batch/out/<run>` folders and has a usage line at the top. The main ones:

| Script | Answers |
|---|---|
| `ab_report.py` | A/B result: pair score and HP per pair ± standard error (with `make_queue.py ab`) |
| `aa_check.py` | A/A reproducibility: does the same queue give the same fight? Shows the first decision that diverges |
| `move_usage.py` | per character, which menu buttons the AI used, saw, was "blind" to, or never had available (needs `log_p1`) |
| `copy_diff.py` | two sweeps, same characters: does a new ghost copy give the same result as the vanilla one, move by move? |
| `copy_report.py` | does the ghost behave exactly like the match? Reads the `fid`, `copy_check` and `copy_audit` events of a batch |
| `show_rank.py` | which match of a batch is the best to watch (long combos, variety, supers, lead changes, close finish), and its `.replay` file |
| `reach_check.py` | moves that hit from far but that the AI's range pre-filter would drop without simulating (reads a far sweep: `sweep.py --pos chao300 --pos ar300`) |
| `levels_report.py`, `ladder_report.py` | difficulty ladder: does a higher level beat a lower one? |
| `engine_vs.py`, `engine_report.py`, `char_engine_compare.py` | engine vs engine: time, simulations, wins, move mix |
| `pred_real.py`, `menu_miss.py`, `delayed_value.py` | predicted vs real damage, and why predictions miss |
| `value_fit.py`, `value_check.py` | fit the learned state value (`--export-gd` writes `mods/EnemyAI/ValueModel.gd`) and check the game computes it the same way |
| `prof_report.py`, `obj_report.py`, `reuse_report.py` | where decision time goes (copy, objects, simulation) |
| `observe.py`, `busy_miss.py` | read an `observer/` log (per-turn match record, dev mode only) turn by turn |
| `extra_report.py`, `juke_report.py`, `setup_report.py`, `setup_big.py`, `combo_report.py`, `show_report.py`, `stream_report.py`, `nondet_report.py`, `noui_report.py`, `curve_report.py`, `spawn_report.py` | single-question reports from specific experiments |
| `analyze_enemyai_stats.py` | aggregates `enemyai_stats.jsonl` (per-match move stats, dev mode only) |

---

## dump/: reading crashes and the game's code

In a Godot 3.5 release build, **calling a method on `null` doesn't raise a script error, it kills the process**
(ACCESS VIOLATION). No log line, no stack. These tools get the answer out of the Windows minidump instead of guessing:

| Script | What it does |
|---|---|
| `dump_gdstack.py <dmp>` | **Recovers the GDScript call stack** from a dump. Godot keeps a `GDScriptFunction*` per running frame whose first field is the script path; the tool scans the crashing thread's stack for them. Note: Godot strings on Windows are UTF-16. `run_batch.py` calls this automatically on every crash. |
| `dump_callee.py`, `dump_method.py` | name of the method that was being called on null |
| `dump_exception.py`, `disasm_crash_offset.py` | exception record and the native code at the fault address |
| `dump_identifiers.py`, `dump_scripts.py` | list StringNames / script paths present in the dump |
| `pck_extract.py <filter> [out_dir]` | list or extract files from the game's `.pck` (most scripts are plain `.gd`) |
| `gdc_decompile.py <file.gdc>` | Godot 3 bytecode to readable source, for the scripts shipped compiled |
| `extra_audit.py` | which keys each character's "extra" panel offers vs what the AI uses |

Reading the base game's code (`ActionButtons.gd`, `ThrowState.gd`, `BaseObj.copy_to`...) through
`pck_extract.py` is what turned most guesses into facts.

---

## tests/

Plain Python scripts that read the mod's source and assert on it, so they run in a second with no game:

```
for t in tools/tests/test_*.py; do python $t; done
```

They lock in fixes that are easy to undo by accident. Examples:

- `test_clientside.py`: the three points raised by a mod dev. No `._ready()`/`._process()` super calls (Godot 3
  already calls every level); dev logs only in dev mode; every `game.gd` override passes straight to vanilla online.
- `test_mod_char_copy.py`: character mods use the game's own ghost copy, minus the states nobody touched.
- `test_sweep.py`: the sweep's culprit detection.
- `test_ghost_copy.py`, `test_ghost_objs_map_nulls.py`: ghost copy fidelity. `test_fid_replays.py`: which recorded fights get replayed.
- `test_sim_turn.py`, `test_opp_hatches.py`: every simulation starts with both fighters' turn taken; the opponent's predicted menu skips burst escapes that almost never come.
- `test_trap.py`: a move punished in the same situation loses that HP in its score; our repetition penalty never touches the opponent's moves.
- `test_run_batch.py`: runner bookkeeping.
- `test_vanilla_api.py`: **run it after every game update.** Reads the scripts of the installed game and fails if the
  mod uses a method or field that no longer exists there, or overrides a `game.gd` method with a different signature.
  In a release build a missing method is silently skipped, so a batch of matches stays green while the AI is wrong.
- `test_audit_2026_12_20.py`: the 2026-12-20 audit (parry marker and Grab variants survive the panel shape, lethal
  cell and DI, Easy uses the frame engine against a human, ghost reset before copy, tool exit codes).

All tests pass. Most are structural (they grep the GDScript source), so a rename or refactor can break one
without any behavior change: when that happens, point the test at the new name instead of deleting it.

---

## media/

- `record.py <queue> <out.gif|.mp4> [--tail 14] [--caption "text"]`: runs a one-match queue and records the
  end of the match. Uses `PrintWindow`, so it works with the game window covered.
- `record.py <match.replay> <out.mp4> --live --fps 30 --tail 90`: plays a saved replay and records it at real speed,
  impact freezes included. No sound. Every batch match leaves `luta.replay` in its own folder, and `analysis/show_rank.py`
  says which one is worth recording. To see one in the game's Replays menu, copy it to `%APPDATA%/YourOnlyMoveIsHUSTLE/replay/`.
- `charts.py`: draws the README charts (SVG, stdlib only) from numbers in the design log.

---

## Online 2v2 tests (two games on one PC)

`NetTest.gd` opens the direct-connection lobby, picks the fighters and plays both people by itself. Test on a copy of
the game, so the installed one stays untouched (the copy also takes the non-script files from the installed mod zip):

```
python tools/batch/stage.py <copy>
YOMI_GAME_DIR=<copy> python tools/batch/run_batch.py tools/batch/queues/queue_net_resync_normal.json --jobs 2 --procdump never --concurrent
python tools/analysis/net_report.py <run folder>
```

- One queue = one pair, host and join, on the same `net_port`. Two pairs at once need two ports and a start a few
  seconds apart: run folders are named by the second, and a collision stops the second run.
- `net_act` `{who, at, do, n, gap}`: what a person does mid-fight (`resync`, `forfeit`, `quit`, `emote`, `kill`),
  repeated `n` times every `gap` ticks. For resync use `gap: 1`; rare resyncs hide the crash.
- `net_click`: a menu click on every frame, to catch clicks still pending when the fight is rebuilt.
- `net_friend`: `"none"` (friend without the mod, simulated) or `"old"` (another version). The match must become a normal 1v1.
- A `net_stuck` event means 8 s without a new tick. Right after the other side's `net_end` it is only the time limit.
- After a side's `net_end` it stops recording, so a resync next to the limit can show false differences.

## Before publishing to the Workshop

1. `python tools/tests/test_vanilla_api.py`, `python tools/tests/test_clientside.py` and the full test suite
2. `python tools/batch/sweep.py`: 0 crashes
3. a batch of AI-vs-AI matches with character mods: all `ok`

Feel free to reuse anything here. If something is unclear, the matching section of `docs/ESTADO_ATUAL.md` has the history.
