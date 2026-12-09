# Decisions

One entry per decision. Typed edges only: `supersedes`, `depends_on`, `decided_by`, `caused`, `implements`,
`references`. When a decision changes, add a new one that `supersedes` the old and set the old to
`status: superseded`. D-001 to D-099 came with the template; a game's own decisions start at D-100.

---
### D-001 Godot 4.7, GDScript, GL Compatibility
- status: active
- decided_by: Dai (Nov 2026)
- references: stardust-salvage, Stardust-Rockets (both Godot 4.7)
- why: same engine as both shipped games, so their proven code, export setup and Android plugins carry over.

### D-002 Portrait 720×1280, touch first, Android app + web
- status: active
- decided_by: Dai (Nov 2026)
- depends_on: D-001
- why: matches both Stardust games; one layout for phones and browsers (stretch `expand` fills any shape).

### D-003 The gameplay is one scene with a small contract
- status: active
- implements: T-CONTRACT
- why: the shell (screens, pause, saving, modules) never needs to know what the game is, so a new game only
  replaces `game/gameplay.tscn`. Contract: `score_changed`, `finished(result)`, `start()`, `continue_game()`.

### D-004 One config file per game
- status: active
- implements: T-CONFIG
- why: a reskin is one edit (name, palette, fonts, texts, music, modules) and gameplay reads the same colours.

### D-005 Store modules off by default, loaded only when switched on
- status: active
- decided_by: Dai (Nov 2026): ads + remove-ads, Play Store extras, stats + leaderboard
- depends_on: D-001
- why: from Salvage's ads/shop/review/updater/reminder/analytics/leaderboard; each needs set-up (IDs, Play
  Console, a server), so nothing runs until a game is ready for it. Web portals (CrazyGames) are not included.

### D-006 Web-portal friendly by default
- status: active
- references: Poki and CrazyGames developer requirements
- why: Poki forbids splash screens (Config.SHOW_SPLASH = false; the studio name shows on loading instead);
  CrazyGames forbids custom full-screen buttons on the web (Settings shows Full screen on a PC app only) and
  wants new players to land in gameplay (Config.SKIP_TITLE_FIRST_RUN). Gameplay start/stop events are signals
  on the Game autoload, ready for a portal SDK. Auto-pause on focus loss.

### D-007 Graph engineering for every game
- status: active
- decided_by: Dai (standing preference)
- why: Planner → Builder → parallel Reviewers → Synthesizer → Gate; typed decisions; dated status files.

---
<!-- The game's own decisions start here, at D-100 (what the game is). -->

### D-100 Shielded: what the game is
- status: active
- decided_by: Dai (2026-11-29)
- implements: G-IDEA
- why: "You are a fortune soldier and only have a shield. Missiles, rockets, laser, Tesla coil or whatever, you use
  the shield to fight off incoming hordes of enemies." No store modules for now (all MODULES stay false, per D-005).

### D-101 Control: the shield faces the finger
- status: active
- depends_on: D-100, D-002
- implements: G-CORE
- why: one-finger, touch-first, works the same with a mouse; aiming toward the threat is instantly readable
  without text. The soldier never moves, so the whole game is about the shield.

### D-102 Four threat kinds, unlocked by wave
- status: active
- depends_on: D-100
- implements: G-THREATS, G-PROGRESS
- why: the idea names missiles, rockets, lasers and Tesla coils; each asks for a different read (steady, fast,
  telegraphed, erratic), and unlocking them one by one teaches each before mixing them.

### D-103 Contra colours
- status: active
- decided_by: Dai (2026-11-29)
- implements: G-ART
- references: Contra (Konami, NES 1988) palette
- why: Dai asked for the Contra look. Palette lives in `core/config.gd` COLORS (D-004), extra gameplay keys added there.

### D-104 All gameplay tuning in one file: `game/tuning.gd`
- status: superseded (baseline numbers, by D-129)
- implements: G-CORE
- depends_on: D-004
- why: speeds, angles, wave pacing and sizes are consts in one place (preloaded as `T`), so balancing is one
  edit and never touches logic. Colours stay in `core/config.gd` (D-004).

### D-105 This game's smoke test lives in `game/tests/`
- status: active
- implements: G-TEST
- references: T-TEST
- why: the template's `tests/flow_test.gd` drives the template's sample gameplay and breaks for Shielded; it is
  left untouched (template file). `game/tests/flow_test.tscn` is a copy with the gameplay middle rewritten.
  Run: `godot --path . res://game/tests/flow_test.tscn ++ --shots=<folder>`.

### D-106 Lasers resolve the instant they fire, against the shield angle
- status: active
- implements: G-THREATS
- depends_on: D-102
- why: a beam has no travel time, so it is blocked if the shield faces the emitter when it fires (within the
  arc + grace), else it hits. The telegraph (5 px line, solid 6 px for the last 0.2 s) is the fair warning.
- references: D-137 (the telegraph's look is now D-137's: a sight line with travelling dots, 8 px with a white core
  and a white-flashing lens in the last 0.2 s; the timing here is unchanged)

### D-107 Onboarding: wave 1 ends after 4 blocks; clock and hint wait for a real drag + block
- status: active
- implements: G-ONBOARD
- depends_on: D-101
- why: round 1 Gate found wave 1 "played itself" (shield starts up, missiles came from above). Now onboarding
  missiles come one at a time from alternating sides, the hint stays until the player has actually dragged AND
  blocked, and wave 1 ends after `ONBOARD_BLOCKS` (4) blocks instead of on a timer, so nobody leaves it untaught.

### D-108 Gameplay exposes test hooks
- status: active
- implements: G-CORE
- references: G-TEST
- why: the smoke test needs to drive and read the game without input simulation: `hp`, `running`, `blocked`,
  `wave`, `threats`, `hint_alpha`, `aim_at(pos)`, `shield_center()`, `spawn(kind, angle, dist)`, `take_hit()`,
  `clear_threats()`. Not used by the shell.

### D-109 Gameplay sets PROCESS_MODE_PAUSABLE itself
- status: active
- implements: T-CONTRACT
- references: T-SHELL (`main.gd`)
- why: the shell runs PROCESS_MODE_ALWAYS (so Esc/back work while paused) and gameplay would inherit it and keep
  running under the pause card; so gameplay must opt in to pausing, first line of `_ready()`. Whether the
  template should do this for every game is an open question for Dai.

### D-110 Keyboard aiming
- status: active
- decided_by: Dai (2026-11-29, "make keyboard work")
- depends_on: D-101
- implements: G-CORE
- why: desktop and web players. Arrows/WASD (physical keys, so AZERTY works) turn the shield at 7 rad/s, clamped to
  the spawn band; Up/W points straight up. 4.5 rad/s failed the Gate: too slow to cross to a late laser.

### D-111 Gameplay releases aim keys on focus loss
- status: active
- depends_on: D-110
- references: T-SHELL
- why: on the web Godot loses the key-up when the tab or window loses focus, pinning the shield to one side. The
  web build also never auto-pauses (no APPLICATION_FOCUS_OUT on web): a shell fix, listed for Dai.

### D-112 Leaderboard: game side first, server later
- status: superseded (server part, by D-118)
- decided_by: Dai (2026-11-29)
- implements: G-BOARD
- depends_on: D-005
- why: Dai chose "game side only for now". Module on, API_BASE "" until a worker (copied from Stardust Salvage) is
  deployed. The title button shows only in debug builds or once API_BASE is set, so a release has no dead end.
  Dai approved editing screens/, modules/leaderboard.gd (and main.gd wiring) for this.

### D-113 Soldier-style player names
- status: active
- implements: G-BOARD, G-ART
- references: T-MODULES
- why: kid-safe made-up names ("Sergeant Viper 42") to fit the game; the server's worker must use the same lists.

### D-114 Grenades, machine-gun burst, homing missile at waves 5, 6, 7
- status: active
- decided_by: Dai (2026-11-29)
- depends_on: D-102
- implements: G-THREATS, G-PROGRESS
- why: each asks for a new read: a late bounce, holding steady, and a missile that hunts the open side (it locks 20°
  outside the cover with a click, so the dodge is fair).

### D-115 Supply crate: a friend you must not block
- status: active
- decided_by: Dai (2026-11-29)
- implements: G-THREATS
- why: +1 HP if it reaches him; it bursts only on the shield's face. Taught by showing: the first crate per install
  passes through the shield and heals. No crates during wave breaks or unlock intros.

### D-116 First spawn after an unlock is the new kind, alone, from overhead
- status: active
- implements: G-ONBOARD, G-PROGRESS
- depends_on: D-114
- why: the banner names it, then the player meets it on its own before it joins the mix.

### D-117 Template shell fixes applied to Shielded
- status: active
- decided_by: Dai (2026-11-29, "yes" to fixing the template bugs)
- references: T-SHELL, T-SCREENS
- why: main.gd sets gameplay PROCESS_MODE_PAUSABLE and shows the game over card if a round ends while paused;
  screens/gameover.gd stops its count-up on close. Not yet applied to C:\Projects\godot-game-template (writing was
  blocked earlier; the fixed files were sent to Dai).

### D-118 Leaderboard server live at shielded.daiphung.com
- status: active
- decided_by: Dai (2026-11-29, set up in the Cloudflare dashboard)
- supersedes: D-112 (the "server later" part; the rest of D-112 stands)
- implements: G-BOARD
- references: server/worker.js, server/wrangler.jsonc
- why: worker "shielded" (trimmed from Stardust Salvage's worker: /api/score, /api/board, /api/pilot only), D1
  "shielded-scores" bound as DB, custom domain shielded.daiphung.com. Config.API_BASE set. Pasted in the dashboard;
  `npx wrangler deploy` in server/ also works. Confirmed working by Dai (WORLD RANK #1 on the game over card).

### D-119 The game is called Shieldbo
- status: active
- decided_by: Dai (2026-11-29, "ShieldBo? like in Rambo?")
- depends_on: D-100
- references: G-IDEA, G-ART, G-BOARD
- why: a playful 80s-action nod that fits the Contra look, and the soldier can be "Shieldbo". A quick web search found no
  game or app with the name. Keep it a nod: no Rambo name or likeness in the store listing or art. Changed: title,
  credits, project name, package com.levelunknown.shieldbo, APK name, web loading screen, leaderboard page. Kept: the
  folder C:\Projects\Shielded, the Cloudflare worker "shielded", D1 "shielded-scores" and shielded.daiphung.com.

### D-120 Code on GitHub; the server deploys from it
- status: active
- decided_by: Dai (2026-11-29)
- references: D-118, server/wrangler.jsonc
- why: private repo LevelUnknown/shieldbo (like stardust-salvage). The Cloudflare worker "shielded" is linked to it
  (Workers Builds: branch main, root directory server, deploy command `npx wrangler deploy`), so a push to main
  updates the leaderboard server; no more pasting code in the dashboard. Dai pushes from his PC.

### D-121 Arrows, attack dogs, ninja cats, cannon, snowballs, rockfall, fire arrows (waves 8–14)
- status: active
- decided_by: Dai (2026-11-30)
- depends_on: D-114, D-116
- implements: G-THREATS, G-PROGRESS
- why: Dai's list. Each asks for a new read: a 3-arrow volley from one angle, a dog that stops to bark then leaps
  (~1.1 s warning), a cat throwing two 3-star fans (the second only after the first is dealt with), a slow cannon
  ball worth 3, snowballs that freeze the shield (no HP), a rockfall from above, faster fire arrows worth 2.

### D-122 Animals are never hurt
- status: active
- decided_by: Dai (2026-11-30)
- implements: G-ART
- why: kid-safe and cartoony: a blocked dog bounces off with a boing and runs away; a cat vanishes in a puff; a dog
  that reaches him "bites" (1 HP) and runs off. No fire sparks or yelps on animals.

### D-123 Snowballs freeze instead of hurt
- status: active
- depends_on: D-121
- implements: G-THREATS
- why: a gentle threat for variety: a hit costs no HP and never ends a run, but caps how fast the shield turns
  (4.75 rad/s for touch and keys) for 1.5 s and resets the streak. No freeze during the post-hit blink.

### D-124 Eight more kinds at waves 15–22; 15 s waves from wave 15
- status: active
- decided_by: Dai (2026-11-30, "yes to all")
- depends_on: D-121, D-116
- implements: G-THREATS, G-PROGRESS
- why: paper plane (late swerve), boomerang (comes back once from the other side), bowling ball (rolls in, hops),
  coconut monkey (2 coconuts), water balloon (bursts into droplets), bee swarm (6 bees, 1 HP per swarm), lightning
  cloud (telegraphed strike from above), custard pie. Shorter late waves so players reach them.

### D-125 Boss fight after every 5th wave
- status: active
- decided_by: Dai (2026-11-30)
- implements: G-BOSS (game/boss.gd)
- why: a milestone every ~1.5 minutes. Helicopter (odd fights) and robot crab (even), cartoon faces, fall apart into
  nuts and bolts. Deflected shots home to the boss; damage by kind; HP set from the boss's damage rate so every fight
  lasts ~12–20 s; side shots make the player move (an idle shield loses). First fight is gentle (missiles only, 4 HP).
  Beaten: +50 × fight number and a reward parachute. 45 s timeout: "IT GOT AWAY!", no penalty.

### D-126 Power-ups: golden shield and slow motion
- status: active
- decided_by: Dai (2026-11-30)
- implements: G-POWERUP (game/powerups.gd)
- depends_on: D-115
- why: drops in the crate's slot from wave 6 (crate when hurt, else a power-up): golden shield (1.6× arc, 8 s) or
  slow motion (threats at 50 %, 5 s). Let them through to collect; the first of each kind teaches by passing through.

### D-127 Custard pie blinds instead of hurts
- status: active
- depends_on: D-123
- implements: G-THREATS
- why: a comic threat: a hit costs no HP but splats cream on the screen for 2 s (max 65 % opacity, kept high so it
  never hides a threat in time to matter) and resets the streak.

### D-128 Arrival spacing: nothing lands at the same moment out of one shield's reach
- status: active
- decided_by: Dai (2026-11-30, "yes" to fixing the unavoidable hits the bot found)
- caused: by the bot playtest (game/tests/bot_test.tscn): ~25% of hits were two threats landing together >96° apart
- implements: G-THREATS
- why: every threat has a predicted ring-arrival window. Mix spawns try other angles, then hold briefly; emitters
  decide in the last 0.4 s of their warning, give way only to shots in flight / armed or longer-held emitters, dim
  while held and re-flare; edge lasers/gunners can move along the edge; a ninja cat hops once (hidden by its puff);
  instant shots (laser, lightning, boss eye laser) also wait after a recent landing. Homing missiles join nearby
  arrivals. Tesla zig-zags fade near the shield so they stay in reach. ARRIVAL_GAP 0.7 s, shrinking over waves
  18–36 to a floor of 0.25 s (late-game skill, no "kill screen"). Result: unavoidable hits ~4% (was ~25%).

### D-129 Difficulty ramp retuned with the bot
- status: active
- supersedes: D-104 (its baseline ramp numbers; tuning.gd stays the one place for numbers)
- decided_by: Dai (2026-11-30, aim: an average player sees much more of the 22 kinds)
- implements: G-PROGRESS
- why: speed +0.08/wave to 2.3 then +0.03/wave to 2.8; spawn floor 0.22 s then 0.13 s and live cap 14→22 over waves
  20–35; drops less often after wave 8 (capped +40 s); the wave clock waits up to 3 s for a new kind's solo
  entrance. Bot medians (seeds 21/5): kid wave 9 (~3.3 min), average 18–19 (~6.5–7 min), good ~31 (~11 min),
  perfect 36–46. Run length to be judged on a phone playtest (levers: wave length 20→17 s, earlier density ramp).

### D-130 Web build at shielded.daiphung.com/play/
- status: active
- decided_by: Dai (2026-11-30, "add this game to the web so I can try it out")
- depends_on: D-120
- references: server/site/play/, server/worker.js
- why: the same Cloudflare worker serves the game, the API and the leaderboard page (one origin, no CORS). Godot's
  web export (single-threaded, res://web/shell.html) lives in server/site/play/; the ~40 MB engine is kept only as
  index.wasm.gz (Cloudflare's per-file limit is 25 MB) and served gzipped, as in Stardust Salvage. "/" goes to
  /play/. Rebuild: `godot --headless --path . --export-release "Web" /tmp/web/index.html`, copy everything except
  index.wasm into server/site/play/, `gzip -9 -c /tmp/web/index.wasm > server/site/play/index.wasm.gz`, push.

### D-131 Pointer aim: one rule, playable in ~2 cm round the soldier
- status: active
- decided_by: Dai (2026-12-02, agreed with a playtester that the controls need improving; his own idea: "lock the
  controller down to move left and right only"; the playtester: "work while staying in semi-circle", "playable
  within a 2cm area (or even one)")
- caused: by a friend's playtests of the web build: on a trackpad (video), "If I go below grass it goes back up. I
  cannot defend sides", "I have to go to the far right or left", "The grenades... not stoppable?"; then on a phone,
  "The most natural place for me to put my finger is on the guy. And doing that all is laggy AF"
- depends_on: D-101
- implements: G-CORE, G-ONBOARD
- references: D-130 (the web build he played), D-128 (everything is reachable within the keys' 15° limit)
- why: a 60 px dead zone round his shoulders ignored a finger on him ("laggy"), and a pointer lower than 40 px above
  the shoulders switched to a full-width left-right slider: crossing that line jumped the shield 33–40° back up, and
  the sides needed the screen edges. Now one formula: the shield points at the pointer, but a pointer below a "lift"
  line counts as if it were on it. The line is AIM_LIFT (100) above his shoulders straight above him and comes down to
  them AIM_REACH (100 px, ~1 cm on a phone) to either side. So on him, beside him or in the grass only left-right
  counts: straight below = straight up, half way = 45°, AIM_REACH = flat; going lower changes nothing; nothing jumps;
  no dead zone. On the shield's own ring (Dai drags the shield) and further up it points exactly at the pointer.
  Blocks need little travel: spawn-edge threats from ~4 mm to the side, low grenade bounces ~5 mm, dogs ~2.5 mm.
  Steepest turn 1.15°/px. The onboarding hand now slides in the grass under his feet (the small control) and fades
  for hover-only web players too (a hovering mouse that turns the shield >30° off straight up has aimed).
  Levers after a phone playtest: AIM_REACH = AIM_LIFT = 80 (less travel) or 120 (calmer).
  (A first version the same day, a flat rail 60 px up, passed the Gate but was replaced before shipping: on a phone
  it still needed ~2 cm a side, and it couldn't lay the shield flat by dragging the shield itself.)

### D-132 Web crosshair gives way to the normal pointer over buttons, and never comes back stale
- status: active
- decided_by: Dai (2026-12-02, "I can not get to the Pause icon with the cursor?")
- depends_on: D-130
- implements: G-CORE
- references: T-SCREENS (screens/hud.gd pause button), the web crosshair (status 2026-11-30, "Web crosshair")
- why: on the web the system cursor is hidden while playing with a mouse and gameplay draws its own cross, tracked in
  _unhandled_input. The HUD pause button eats mouse moves over it, so the cross froze at the button's edge while the
  hidden cursor went on unseen (a click still paused, blind). Now: over any HUD control the normal pointer shows;
  whenever the cross goes away (pointer over a button, paused, run over, mouse left the canvas) the game forgets the
  mouse, so the cross only returns with the next mouse move that reaches the game, which also says where it is (no
  stale cross after RESUME or CONTINUE). The cross is wiped at once on pause. Web-only: Android and touch unchanged.

### D-133 Shield look: gold frame, see-through energy field, falcon badge
- status: active
- decided_by: Dai (2026-12-07, "make the shield look a bit better")
- implements: G-ART, G-POWERUP
- depends_on: D-126 (the golden shield redraws it wider and amber)
- references: D-103 (Contra palette, chunky shapes drawn in code)
- why: the plain blue arc read as a line, not a shield. Now (game/shield.gd, drawn once): gold outer and inner rims
  with chunky tip caps, a see-through blue field band (SHIELD_RADIUS -26..+6) with a faint hex pattern, a bright face
  line, and a red diamond "falcon" badge on the face; the tether stays. Moving parts are child nodes drawn once and
  only moved: a bright shimmer sweeping tip to tip (it jumps to where a block lands) and a pulsing Tesla-blue orb at
  each tip. A block flashes it white and swells it 1.08 -> 1 over 0.12 s (cosmetic: collision is SHIELD_RADIUS maths).
  Gold mode: amber field and hexes, white-gold frame; the orbs move to the wider tips. The smoke test checks the
  shield itself is not redrawn during play (shield-draws-once).

### D-134 Deflects go awry and blow up in mid-air
- status: active
- decided_by: Dai (2026-12-07, "when the rockets bounce off ... it goes awry")
- implements: G-THREATS
- depends_on: D-125 (in a boss fight deflects still home in on the boss)
- why: a blocked missile, rocket or homing missile no longer flies back as a neat mirror: it's knocked 15-60 deg off
  the bounce either way (never flatter than 0.35 outward: it always heads away and never comes back into the ring),
  flies off 1.15-1.6x as fast (at most 700 px/s), tumbles, wobbles, droops a little (200 px/s^2), trails smoke (a capped list, 40
  puffs) and blows up in mid-air 0.5-1.2 s after the block (at most 0.7x its time to the screen edge, and at the
  edge as a backstop: it always blows up on screen) with sparks, a white flash and a low boom. A grenade keeps its own fuse but
  blows up the same way. In a boss fight (and a UFO's beam, D-136) they still home in on the enemy: smoke, no tumble,
  blowing up where they hit. Numbers in tuning.gd (AWRY_*, SMOKE_*).

### D-135 Chain reactions
- status: active
- decided_by: Dai (2026-12-07, "when the rockets bounce off ... it goes awry")
- implements: G-THREATS
- depends_on: D-134
- references: D-128 (spacing: unchanged; the bot's unavoidable-hit rate is the check), D-122 (animals never hurt)
- why: a mid-air blast sets off incoming threats within CHAIN_RADIUS (90 px), each 0.06 + 0.05 x n s later (so chains
  propagate), +2 each with "CHAIN xN" in gold where it went. Not a block: Blocked and the streak don't change, and it
  isn't remembered as a landing. Chainable: missile, rocket, homing, grenade, bullet, Tesla, shuriken, arrow,
  coconut, paper plane. Never: emitters, animals, crates and power-ups, debris, clouds, swarm controllers. Off in
  boss fights (the fight's length is set by its shots).

### D-136 UFO event: a tractor beam lifts the hero
- status: active
- decided_by: Dai (2026-12-07, "a space ship with a tractor beam that lifts our hero and drop back down ... be more
  creative")
- implements: G-UFO (game/ufo.gd), G-PROGRESS
- depends_on: D-125 (deflects home in on it like the boss), D-128 (its shots use the same spacing), D-131 (aim is
  relative to the shield centre, which moves up with him)
- why: a mid-wave surprise on waves 8, 13, 18, 23... (UFO_FIRST 8, UFO_EVERY 5: never a boss wave), after the wave's
  solo intro, at least 6 s in, once the sky is clear; one at a time, never wave 1 or a boss fight; the wave's clock
  waits meanwhile. A grey saucer with a Tesla dome, a little green alien and chasing rim lights glides in (1.5 s),
  shines its beam (a cone with rising bands and bits of grass) and lifts him 160 px over 1.2 s, legs kicking. During
  the beam only missiles, rockets and Tesla bolts come (the first 0.6 s in, then every ~1.1 s, spaced), re-aimed at
  where he is as he moves; a still finger keeps the shield pointing at it from where he is now (D-131: no jump);
  deflects home in on the UFO: 3 hits and it crashes in smoke and flames, +25, "UFO DOWN!". Not beaten in 8 s it gets
  bored and flies off with a "BYE!": no penalty. Either way he falls, lands with dust, a squash and a small shake. Taught by the
  "UFO!" / "HIT THE UFO!" banner (drawn higher while the UFO is up) and "HIT! 2 MORE" pops. Game over while lifted:
  the UFO leaves and he drops; CONTINUE: he's back on the ground.

### D-137 Laser turret and ball lightning: the laser and the Tesla bolt look the part
- status: active
- decided_by: Dai (2026-12-07, "let's fix the laser and the tesla coil. They look stupid.")
- implements: G-THREATS, G-ART
- references: D-102 (the first four threats), D-106 (the laser's telegraph and instant fire), D-103 (Contra palette,
  chunky shapes drawn in code)
- why: the laser was a tiny diamond at the edge and a thin dashed line; the Tesla bolt a small white square in a faint
  circle. Visual only (timing, telegraphs, collision, spacing and _predict unchanged). Laser: an outlined dark-metal
  turret pod (drawn 1.35x, forward of its edge point so it all shows) with a barrel trained on him and a big magenta
  lens; charging, the lens swells and brightens and energy specks are sucked in; the telegraph is a thin solid sight
  line (4 px) with bright dots running down it (held for spacing: 4 px at 0.4 alpha, no dots, no pulse; the last
  0.2 s: 8 px with a white core and the lens flashing white). Firing: a thick wobbling beam (glow, body, white core), a muzzle flare, a splash and sparks where it
  lands (a white flash on the shield when blocked, with the reflected beam), and the turret kicks back. A boss's eye
  laser keeps no body. Tesla: a ball of lightning: a two-ring cyan glow, an outlined cyan orb (its 12 px hit radius)
  with a white-hot core, four short jagged arcs that flick to new directions ~15 times a second (from its age and its
  own kinks: no random draws) and a trail of fading sparks; deflected, it fizzles (dim, flickering).

### D-138 Boss fights have their own music
- status: active
- decided_by: Dai (2026-12-07, "for boss level, lets have boss level music")
- implements: G-AUDIO, G-BOSS
- references: D-125 (boss fights), T-AUDIO (Audio.music on the Music bus: the volume setting applies)
- why: a boss fight should feel like a boss level. assets/sounds/boss_music.ogg is an original NES-style chiptune loop
  (E minor, 150 BPM, 16 bars: pulse lead, pulse arpeggio, triangle bass, noise drums; 25.6 s), made by Claude with
  tools/make_boss_music.py (a dev tool: not loaded by the game, kept out of exports). It is not Konami's music.
  Config.MUSIC_BOSS ("" = keep the game music) plays from the "BOSS!" banner and the game music comes back when the
  boss is beaten ("BOSS DOWN!") or gets away; after CONTINUE, whichever fits (a fight still on: boss music). Imported
  with loop on.

### D-139 A freeze recorder for the mouse (web): F3 / ?fps shows what happened
- status: active
- decided_by: Dai (2026-12-07, "yes" to adding a freeze recorder)
- caused: by his report, twice on the web (Windows Chrome, a mouse, wave 2): "only the crosshair and shield stop
  following your mouse while everything else kept moving", for 1-2 s; it couldn't be reproduced (headless Chromium
  and his PC's browser pane: 120 fps, no long tasks, no gaps)
- implements: G-CORE
- references: D-132 (the web crosshair and the pause button), D-130 (the web build)
- why: so the next one can be seen, not guessed. game/freeze.gd watches the mouse on its way in (gameplay _input,
  before the GUI) and to aiming (_unhandled_input), and on the web (a small script installed once per page) the
  browser's own mouse moves, rAF gaps and long tasks, read at most 10 times a second (only once a real mouse has
  moved: never on a phone). A gap of 0.5 s+ with a jump of 120 game px+ when moves come back (on the web the browser
  must have seen no moves in the gap and its own pointer jumped 60 CSS px+, else it's GODOT MISSED MOUSE, or nothing
  if the browser saw only a fast flick), or the browser seeing moves Godot doesn't (closed by Godot's next move,
  however small), or a Control taking the moves for 0.5 s+
  (not a button: over the pause button that is expected, D-132), is written down as GAME STALL, GAME UI ATE MOUSE
  (with the Control), GODOT MISSED MOUSE or BROWSER/MOUSE, with wave, run time, length, jump and fps. The last 5 are
  kept in Save ("diag") across reloads. GAME STALL means a long frame, a long rAF gap or one long task (not long
  tasks added up). F3 (or ?fps) shows the 2 newest while playing, all 5 when paused, under the HP pips with the frame
  rate, drawn (not a
  Control: it takes no input). Mouse only (touch and emulated moves are ignored); pause, unpause, focus loss and the
  mouse leaving the window start the watch afresh. It never changes aiming.

### D-140 gameplay.gd is split into a chain of parts in game/parts/ (one object)
- status: active
- decided_by: Dai (2026-12-09, "Can you do code optimization to the code base?")
- implements: G-CORE
- references: D-108 (the test hooks stay on the same object, unchanged), D-128 (arrival spacing: its own part,
  03_spacing.gd), T-CONTRACT (score_changed, finished, start(), continue_game() unchanged; gameplay.tscn and the
  script's path and uid unchanged)
- why: gameplay.gd had grown to 4,532 lines: hard to find things in and to review. It is now game/gameplay.gd (the
  top: _ready, layout, the contract, test hooks, input, _process; 315 lines) over eight parts, bottom to top
  01_state, 02_spawn, 03_spacing, 04_combat, 05_kinds, 06_waves, 07_draw_threats, 08_draw_fx. Each `extends` the one
  below, so it is still ONE object: no back-references, no `g.` rewrites, the same variables, the same random stream
  in the same order. Cut and paste only: tools/split_check.py proves every func/var/const/signal block of the old
  file is in exactly one part, byte for byte. A part only calls down (Godot checks it when it compiles), so new code
  goes in the lowest part that has what it calls. Proof it behaves the same: bot_test ++ --checksum (a hash of
  frame, score, HP, wave, blocks, threats and the rng state every 60 frames; the UFO's own looks stream is seeded
  from the run's seed too) gives identical lines before and after (16 runs, 9,475 lines: average seeds 1-3, good,
  kid, perfect), the flow test passes 79/79, and the bot's run time is the same (no cost from the longer chain).
- rejected: splitting into separate helper objects (a spawner, a drawer...) that hold a reference back to gameplay:
  every moved line would need `g.` in front, the hooks and signals would move, and a behaviour change would be hard
  to rule out. Also not done: speed changes, renames, rewrites inside functions (this was a pure reorganisation).

### D-141 A measured, behaviour-identical speed pass, and a smaller web/Android pack
- status: active
- decided_by: Dai (2026-12-09, "Can you do code optimization to the code base?")
- depends_on: D-140 (the split, and its checksum proof)
- implements: G-CORE, G-TEST
- references: D-130 (the web build: its download), D-135 (chain reactions: the stress scenario's blasts), D-139 (the
  freeze recorder: a GAME STALL is a long frame)
- why: measure first, keep only what measurably helps, change nothing the player can see. game/tests/bench_test.tscn
  times the gameplay's frame and draws in four fixed scenarios (median of 9 runs, p50 as the yardstick: it's the
  steady one). Kept: (1) no per-frame allocations: sparks, hit rings and "+1" pops aged in place, the HP pips'
  polygons built once per layout (_build_pips), the font and the "mobile" check looked up once; (2) Config's colours
  copied once in _ready into a typed Dictionary the draws read (Config stays the source); (3) the threat-kind lists
  (CUSTOM, DEBRIS... and T.CHAINABLE) are const Dictionary sets, so `kind in CUSTOM` is a hash lookup. Result
  (process / fx / overlay, average µs, before -> after): wave 32 mix 148/144/20 -> 140/123/12; crab boss 38/16/25 ->
  35/14/17; UFO 36/30/22 -> 34/27/13; stress (42 threats) 408/433/22 -> 382/392/13. Overlay -35-40%, fx -10-15%,
  process -5-8%. Same frames: bot_test --checksum identical on all 16 runs (9,475 lines) and the bench's end score
  and rng state unchanged; flow test 79/79.
- dropped (no measurable gain in A/B runs): removing threats by a mark instead of erase() and finding them by
  identity in _gives_way (the lists are ~40 long: the by-value compares cost next to nothing); hoisting _center and
  _ground_y() out of _ballistic's loop. Not touched: draw_circle and thick polylines (the draw calls: ~130 a frame in
  the mix, ~290 in the stress test, under xvfb), screens/background.gd (template), no fps cap.
- web/Android pack: the export filters leave out the AdMob plugin's demo assets (its music alone was 1.85 MB) and
  sample scenes, game/tests/*, tests/* and server/* (and server/.gdignore keeps Godot from importing the site's own
  PNGs); the five AdMob images its mock ad scripts load are kept. index.pck 3.70 MB -> 1.06 MB. Checked: the web
  build loads and plays in headless Chromium (no page errors); the Android pack exports with the same contents (the
  APK itself can't be built here).
