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
| `gdcheck.py` | Cheap GDScript lint: space indentation (Godot wants tabs), unbalanced brackets, `func` lines missing the colon or an indented body. Catches what would otherwise only show up as "mod failed to load". |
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

   On a crash it reads the dump with `dump/dump_gdstack.py` and stores the GDScript stack.
5. Matches run in a `ThreadPoolExecutor` with `--jobs N` workers. Launches are spaced by `LAUNCH_GAP_S`,
   because the game's ModLoader disables all mods after a launch that didn't finish booting
   (`modded.json: lastLaunchOk`), and launching too many at once trips it.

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
| `seat1` / `seat2` | per-seat AI config: `engine` (`crua`/`v3`/`v4`), `difficulty` 0-3, `max_ms` (decision deadline), and weight overrides (`char_vars`, `obj_tail`, `proj_tail`, `w: {CONST: value}`...) |
| `seed` | fixed fight RNG seed, so the same queue replays the same fight |
| `vclock` | virtual decision clock: the deadline counts simulations instead of milliseconds, so results don't depend on PC load (needed for A/A reproducibility) |
| `no_turn_ui` | skip the turn UI animation (faster) |
| `log_p1`, `log_v4`, `log_sv`, `log_obj`, `log_avail`, `log_juke` | extra event fields for specific reports in `analysis/` |
| `probe`, `sweep_*` | special test modes, used by `sweep.py` (below) |

Output: `tools/batch/out/<run>/<match_id>/` (`events.jsonl`, `result.jsonl`, `batch.json`) and per run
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

### sweep.py: every move of every character

Built to find **which move crashes the game when the AI simulates it** (the original bug: Diavolo's AirGrab
killed the game on hit). Instead of playing matches and waiting for a crash, it tests each move directly:

```
python tools/batch/sweep.py                         # whole ROSTER (Ninja + 17 character mods), 10 games at once
python tools/batch/sweep.py Alonso                  # one character
python tools/batch/sweep.py Alonso --only PinSummon --pos chao10   # one move, one position
python tools/batch/sweep.py Alonso --real           # same thing on the live match, no ghost
```

For each character it opens one game in `probe: sweep` mode (code in `mods/EnemyAI/game.gd`, `_ai_sweep`):

1. waits for the **first real turn**, so the intro has fully played (some characters only enter their normal stance at the end of the intro);
2. reads the move list from P1's action buttons;
3. for every move and every position (ground/air × 10, 25, 60, 120 px; position names are `chao`/`ar` + distance), it:
   - places both fighters and copies the match into the reused ghost **the same way the AI does**;
   - skips moves the menu would hide there;
   - builds the move's data panel the way the AI does;
   - queues the move, simulates up to `--ticks` ticks (stops early 10 ticks after a hit, or when the move ends);
4. writes `sweep` before and `sweep_ok` after each simulation.

**Full-kit modes** (builds 122-128, ESTADO §90): moves that never show in the idle menu.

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
stopping at the first one. Output: `relatorio.json` / `relatorio.md` in `tools/batch/out/sweep-<date>/`.

**`--real` is the important switch.** It runs the same moves on the live match instead of the ghost:

- crashes only in the ghost: the ghost copy differs from the real game, **our bug** (see the table below);
- crashes with `--real` too: a bug in the character mod itself, which isn't ours to fix; note it and drop the character from batch queues.

Other flags: `--jobs`, `--gap` (seconds between launches), `--copy auto|fast|full`, `--all` (also test moves
the menu hides), `--opponent`, `--dumps` (full dump on every crash, slow, ~1.5 GB each).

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
| inherited | `objs_map` nulls | fast copy left `null` for discarded objects | substitute a live fighter, ghost only |
| 108 | Diavolo's Stand did nothing | `kingCrimsonID` not copied | copy character-owned vars |
| 109 | null sound player | `setup_audio` is deferred, ghost simulates the same frame | prepare audio on copy |
| 111 | Delta crash | the move's `data` shape differed from the panel's | match the panel's shape |
| 115 | **Diavolo AirGrab crash** | `kingCrimsonID` null in the fast copy | mod characters use the full `copy_to` |
| 120 | **Alonso PinSummon crash** | `dolls` held freed nodes from earlier sims | copy character vars, remapping object refs to the ghost's by `obj_name` |

Full table in `docs/ESTADO_ATUAL.md` §89.4.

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
- `test_mod_char_copy.py`: character mods use the full ghost copy.
- `test_sweep.py`: the sweep's culprit detection.
- `test_ghost_copy.py`, `test_ghost_objs_map_nulls.py`: ghost copy fidelity.
- `test_run_batch.py`: runner bookkeeping.

All tests pass. Most are structural (they grep the GDScript source), so a rename or refactor can break one
without any behavior change: when that happens, point the test at the new name instead of deleting it.

---

## media/

- `record.py <queue> <out.gif|.mp4> [--tail 14] [--caption "text"]`: runs a one-match queue and records the
  end of the match. Uses `PrintWindow`, so it works with the game window covered.
- `charts.py`: draws the README charts (SVG, stdlib only) from numbers in the design log.

---

## Before publishing to the Workshop

1. `python tools/tests/test_clientside.py` and the full test suite
2. `python tools/batch/sweep.py`: 0 crashes
3. a batch of AI-vs-AI matches with character mods: all `ok`

Feel free to reuse anything here. If something is unclear, the matching section of `docs/ESTADO_ATUAL.md` has the history.
