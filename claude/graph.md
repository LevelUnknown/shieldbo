# Project graph

Start here. This file is the map of the project: the parts (nodes) and how they connect (typed edges).
Decisions are in `decisions.md`; the latest state of work is the newest `status-*.md`.

Edge types (only these): `supersedes`, `depends_on`, `decided_by`, `caused`, `implements`, `references`.

## 1. The game (fill this in when the game is chosen)

| Node | What it is | Edges |
|---|---|---|
| G-IDEA | Shieldbo (D-119): a soldier of fortune armed only with a shield turns aside hordes of missiles, rockets, lasers and Tesla bolts; fun = the split-second "got it!" of a block, then the swarm gets thicker | `decided_by` D-100 |
| G-CORE | Soldier stands at the bottom centre; touch/drag/hover aims a shield arc toward the finger (on, beside or below him only left-right counts: ~1 cm to a side is flat, D-131); threats fly in from above and the sides; a block deflects it (score), a miss hits the soldier (lose 1 of 3 HP) | `implements` G-IDEA, `implements` T-CONTRACT, `depends_on` D-101, `decided_by` D-104, `decided_by` D-109, `decided_by` D-131, `decided_by` D-132, `decided_by` D-139 (freeze recorder: `game/freeze.gd`, F3 / ?fps panel), `decided_by` D-141 (measured speed pass, smaller web/Android pack), `decided_by` D-140 (code: `game/gameplay.gd` on top of a chain of `game/parts/01..08_*.gd`, one object; `_ready`, the contract, input and `_process` in `gameplay.gd`, state and helpers in `parts/01_state.gd`) |
| G-THREATS | 22 kinds (blocked missiles, rockets and homing missiles go awry and blow up in mid-air, setting off threats nearby): missile, rocket, laser, Tesla, grenade, machine-gun burst, homing, arrow volley, attack dog, ninja cat (3-star fans), cannon ball, snowball (freezes), rockfall, fire arrows, paper plane, boomerang, bowling ball, coconut monkey, water balloon, bee swarm, lightning cloud, custard pie (blinds); supply crate and power-ups are friends: let them through | `depends_on` G-CORE, `decided_by` D-102, D-106, D-114, D-115, D-121, D-122, D-123, D-124, D-127, D-134, D-135, D-137; code (D-140): making them `game/parts/02_spawn.gd`, spacing `03_spacing.gd`, blocks/hits/explosions `04_combat.gd`, each kind's update `05_kinds.gd`, drawing `07_draw_threats.gd` + `08_draw_fx.gd` |
| G-WIN-LOSE | Endless: 3 HP, round ends at 0; score = blocks (+streak bonus); one CONTINUE per run refills 1 HP | `depends_on` G-CORE |
| G-PROGRESS | Waves (20 s, 15 s from wave 15); unlocks 2–22, one new kind per wave, first spawn alone; boss fight after every 5th wave; a UFO mid-wave on waves 8, 13, 18... | `depends_on` G-CORE, `depends_on` G-THREATS, `decided_by` D-104, D-116, D-121, D-124, D-125, D-136; code: `game/parts/06_waves.gd` (D-140) |
| G-ONBOARD | Wave 1 = 4 blocks of slow missiles, one at a time, from alternating sides (35–60° off vertical, 550 px out); a pulsing hand ghost slides left-right in the grass under his feet (D-131), and the wave clock waits, until a real aim (touch, drag, or a hover that turns the shield >30°) + block; wave 2 starts after the 4th block | `depends_on` G-CORE, `decided_by` D-107, `decided_by` D-131 |
| G-BOARD | Leaderboard, game side: title button (debug or with a server), board screen `screens/board.gd`, WORLD RANK on the game over card, soldier names; server not deployed yet (API_BASE "") | `depends_on` T-MODULES, `decided_by` D-112, D-113 |
| G-BOSS | Boss fights: `game/boss.gd` (helicopter / robot crab, HP bar, deflects home to it, reward drop) | `depends_on` G-THREATS, `depends_on` G-AUDIO, `decided_by` D-125, D-138 |
| G-POWERUP | Golden shield, slow motion: `game/powerups.gd`, gold mode in `game/shield.gd` | `depends_on` G-THREATS, `decided_by` D-126, D-133 |
| G-UFO | UFO event: `game/ufo.gd` (waves 8, 13, 18...: a saucer lifts the hero in a tractor beam; deflects home to it, 3 hits = +25; else it gets bored and leaves) | `depends_on` G-THREATS, `depends_on` G-BOSS, `depends_on` G-CORE, `decided_by` D-136 |
| G-ART | Contra (Konami NES) palette in `core/config.gd`: night sky, jungle green, red-orange fire, gold, Lance blue; chunky pixel-ish shapes drawn in code (the shield: gold frame, see-through field, falcon badge; the laser turret and ball lightning) | `references` T-CONFIG, `decided_by` D-103, D-133, D-137 |
| G-AUDIO | Sounds in `assets/sounds/` (same names) + music; boss fights play `boss_music.ogg` (original chiptune, `tools/make_boss_music.py`) | `references` T-AUDIO, `decided_by` D-138 |
| G-TEST | `game/tests/flow_test.tscn` + `flow_test.gd`: this game's smoke test (copy of T-TEST with the gameplay middle rewritten: block, every kind, pointer aim through real mouse/touch events, pause-freeze, game over, continue, the shield drawn once, awry deflects, chain reactions, the UFO, boss music, the freeze recorder; 79 checks, ~13 min). Run: `godot --path . res://game/tests/flow_test.tscn ++ --shots=<folder>`. Plus `game/tests/bot_test.tscn` (a scripted player; `++ --checksum` prints a `CHK run N <hex>` hash every 60 frames so a refactor can be diffed run for run, D-140) and `tools/split_check.py` (proves the D-140 split was cut and paste); `game/tests/bench_test.tscn` (D-141: four fixed, seeded scenarios, wave 32 mix, crab boss, UFO, 40-threat stress; `BENCH {json}` per scenario with µs for _process, _draw_fx and _draw_overlay, and the end score + rng state, which a speed-only change must not move) | `references` T-TEST, `references` G-UFO, `decided_by` D-105, `depends_on` D-108, `decided_by` D-140, `decided_by` D-141 |

## 2. The template (already built: change only on purpose)

| Node | File | Edges |
|---|---|---|
| T-SHELL | `main.gd` (screen flow, pause, back button, focus loss) | `depends_on` T-SCREENS, T-CORE |
| T-SCREENS | `screens/` splash, loading, title, settings, info, pause, game over, HUD, background | `depends_on` T-UI |
| T-UI | `core/ui.gd` building blocks | `depends_on` T-CONFIG |
| T-CONFIG | `core/config.gd` | `decided_by` D-004 |
| T-CORE | autoloads Save, Audio, Game, Services | |
| T-AUDIO | `core/audio.gd` + `assets/sounds/` | `depends_on` T-CORE |
| T-MODULES | `modules/` (off by default) | `depends_on` T-CORE, `decided_by` D-005 |
| T-CONTRACT | gameplay ↔ shell: `score_changed`, `finished`, `start()`, `continue_game()` | `decided_by` D-003 |
| T-TEST | `tests/flow_test.gd` smoke test with screenshots. **No longer matches Shielded** (it uses the template's sample gameplay, e.g. `g.stars`); left untouched, superseded for this game by G-TEST | `references` T-SHELL |

G-CORE `implements` T-CONTRACT. Every G-node lives under `game/`; the gameplay code itself is `game/gameplay.gd`
(the top, the scene's script) over `game/parts/01_state.gd` … `08_draw_fx.gd` (D-140: each part `extends` the one
below, so it is one object; a part only calls down).

## 3. How work flows (the build topology)

```
            ┌──────────┐     ┌──────────┐
 request ──▶│ Planner  │────▶│ Builder  │
            └──────────┘     └────┬─────┘
                    ┌─────────────┼──────────────┐      (in parallel)
                    ▼             ▼              ▼
            ┌─────────────┐ ┌───────────┐ ┌───────────────┐
            │ Gameplay    │ │ Code      │ │ Mobile & perf │
            │ reviewer    │ │ reviewer  │ │ reviewer      │
            └──────┬──────┘ └─────┬─────┘ └───────┬───────┘
                   └──────────────┼───────────────┘
                                  ▼
                           ┌─────────────┐   fail: reasons ──▶ Builder
                           │ Synthesizer │──▶ Gate
                           └─────────────┘   pass: status file + Dai tries it
```

- **Planner** (`.claude/agents/planner.md`): turns the request into a short plan of graph nodes to add/change.
- **Builder** (`builder.md`): makes the change in `game/` (and config), runs the headless check and smoke test.
- **Reviewers** (`gameplay-reviewer.md`, `code-reviewer.md`, `mobile-reviewer.md`): read-only, each from one angle.
- **Synthesizer + Gate** (`gate.md`): merges the reviews, decides pass/fail, writes the status file.

Measure per feature: time to pass, number of Gate fails, and what failed (so the graph can improve).
