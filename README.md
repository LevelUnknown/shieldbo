# Godot game template (Level Unknown)

A ready-made Godot 4.7 project for new games: every screen around the gameplay is already built, tested and
styled from one config file, so building a new game means building only the game.

Built from what worked in **Stardust Salvage** and **Stardust Rockets**, plus the Poki and CrazyGames
requirements for web games.

## What's in it
- **Screens:** studio splash → loading bar (+ "tap to start" on the web) → title (best score, PLAY, Settings,
  How to play, Credits, Quit on PC) → game with HUD (score, pause) → pause (Resume, Restart, Settings, Home) →
  game over (score counting up, NEW BEST, three stats, Continue, Play again, Home).
- **Settings:** music and sound volume, vibration (phones), full screen (PC app only), Remove Ads / Restore,
  daily reminder and privacy choices (when those modules are on), privacy policy link, reset progress, version.
- **Handled for you:** saving (settings, best score, games played), music and sound buses, Esc / P to pause, the
  Android back button, auto-pause when the app loses focus, screen fades, notch-safe HUD, phone and wide screens.
- **Optional modules (off):** AdMob rewarded ads with consent, Remove Ads purchase, in-app review, in-app updates,
  daily reminder, anonymous analytics, global leaderboard. See `modules/README.md`.
- **A placeholder game** ("Catch the stars") so it all plays from the first run.
- **Graph engineering:** `CLAUDE.md`, `claude/graph.md`, `claude/decisions.md`, status files, and the build
  agents in `.claude/agents/` (Planner → Builder → 3 parallel Reviewers → Gate).
- **A smoke test:** `tests/flow_test.tscn` plays through every screen and saves screenshots.

## Start a new game
Ask Claude: *"Start a new game from my template: <the idea>"* (the **new-godot-game** skill does the rest).
By hand:
1. Copy this folder to `C:\Projects\<new-game>` (leave out `.godot`).
2. Edit `core/config.gd` (name, colours, texts) and `project.godot` (`config/name`); in the Export dialog,
   change the Android package name.
3. Replace `game/gameplay.gd` (keep the contract at its top). Open in Godot 4.7 and press F5.

## Layout
```
main.gd / main.tscn     the app shell (screen flow)
core/                   Config, Save, Audio, Game, Services (autoloads) + ui.gd building blocks
screens/                splash, loading, title, settings, info, pause, gameover, hud, background
game/                   THE GAME (gameplay.tscn + gameplay.gd)
modules/                optional store and stats modules
assets/                 fonts (Titan One, Lilita One, OFL) and sounds
addons/                 Android plugins for the modules (disabled until needed)
claude/ .claude/agents  the graph and the build agents
tests/                  smoke test
web/shell.html          the web page around the game (a phone-shaped column on a computer screen)
```
