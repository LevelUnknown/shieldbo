# CLAUDE.md: how to work on a game made from Dai's Godot game template

This project started from `C:\Projects\godot-game-template`. Everything around the game is already built and
tested: the splash, loading, title, settings, how to play, credits, pause, game over and high-score screens, plus
saving, sound, the Android back button, auto-pause and the optional store modules.
**Your job is the gameplay, and only the gameplay, unless Dai asks otherwise.**

## Engine and shape
- Godot **4.7** (GDScript, GL Compatibility renderer). Portrait **720×1280**, stretch `canvas_items` + `expand`.
- Targets: the Android app (Google Play) and the web. Touch first; mouse and keyboard also work.
- UI is built in code (no .tscn for screens), like Stardust Salvage and Stardust Rockets.

## Where things live
| Path | What it is | Edit it? |
|---|---|---|
| `game/gameplay.tscn` + `game/gameplay.gd` | **The game.** Replace the placeholder "Catch the stars" | **Yes: this is the work** |
| `game/parts/01_state.gd` … `08_draw_fx.gd` | **The game's code, under `gameplay.gd`** (D-140): a chain, each part `extends` the one below, so it's one object. State + helpers, spawn, spacing, combat, kinds, waves, threat draws, fx/HUD draws. Map in `gameplay.gd`'s header; a part only calls down; prove a move with `tools/split_check.py` + `bot_test ++ --checksum` | Yes |
| `game/` (anything else) | New scripts, scenes, art and sounds for the game | Yes |
| `core/config.gd` | Name, colours, fonts, texts, music, modules on/off, ad units | Yes: per game |
| `assets/sounds/` | `click`, `pause`, `score`, `miss`, `game_over`, `new_best`, `music` | Replace freely (same names) |
| `main.gd` | The app shell: screen flow, pause, back button, focus loss | Only if Dai asks |
| `screens/*.gd` | Splash, loading, title, settings, info, pause, game over, HUD, background | Only if Dai asks |
| `core/*.gd` | Autoloads: Config, Save, Audio, Game, Services; `ui.gd` building blocks | Only if Dai asks |
| `modules/*.gd` | Ads, shop, review, updater, reminder, analytics, leaderboard (off by default) | Switch on in config |
| `claude/` | The graph: `graph.md`, `decisions.md`, `status-*.md` | Keep current (see below) |

## The gameplay contract (keep this and everything else just works)
```gdscript
signal score_changed(score: int)       # the HUD shows it
signal finished(result: Dictionary)    # the game over card: {"score", "stats": {"Label": value}, "title", "can_continue"}
func start() -> void                   # a new game (restart makes a fresh copy of the scene)
func continue_game() -> void           # optional: after CONTINUE on the game over card
```
- Pausing is automatic (`get_tree().paused`). Don't build your own pause screen.
- Sound: `Audio.sfx("score")`, `Audio.vibrate(20)`. Colours: `Config.color("accent")`. Keeping things:
  `Save.put("game", "level", 4)` / `Save.get_val("game", "level", 1)`. Stats: `Services.track("level_up", {...})`.
  Rewarded video: `Services.rewarded("continue", func(r): ...)`, where r is `"earned"`, `"skipped"` or `"free"`.
- Use `get_viewport().get_visible_rect()` for the real screen edges and `UI.safe_top()` to stay below a notch.
- Need more on the HUD (lives, level, timer)? Draw it in the gameplay scene; the template HUD shows score + pause.

## House style (match the Stardust games)
- Comments in plain English, saying *why*. A `##` header at the top of each script saying what it is.
- Draw once and move nodes where you can; avoid redrawing everything every frame on phones.
- Fingers are bigger than mice: generous hit areas. Teach by showing, not text.
- Never punish the player for a missing ad: the reward is given ("free").

## Check your work (every change)
1. Parse and run headless: `godot --headless --path . --quit-after 300`. Any `SCRIPT ERROR` = not done.
2. Smoke test with screenshots: `godot --path . res://tests/flow_test.tscn ++ --shots=<folder>`.
   Update the middle of `tests/flow_test.gd` (the taps) when the gameplay changes, then **look at the screenshots**.
3. Try it on a phone-shaped window (F5 in the editor opens 450×800).

## Graph engineering (Dai's way of running projects)
Work is a small graph, not one long loop. Read `claude/graph.md` first, then the newest `claude/status-*.md`.
- **Topology for each feature:** Planner → Builder → three Reviewers *in parallel* (Gameplay feel, Code,
  Mobile/performance) → Synthesizer → Gate (pass / fail back to Builder with the reasons).
  The agents are in `.claude/agents/`. Keep it to these nodes; don't add more without a reason.
- **Typed edges.** Every decision in `claude/decisions.md` links to others with one of: `supersedes`,
  `depends_on`, `decided_by`, `caused`, `implements`, `references`. Never a bare "related to".
- **Facts expire.** When a decision is replaced, add the new one with `supersedes D-00x` and mark the old one
  `status: superseded`. Never silently edit history.
- End each session with a new `claude/status-YYYY-MM-DD.md`: what changed, what's next, open questions.
