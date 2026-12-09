extends "res://game/parts/05_kinds.gd"
## ============================================================================================================
## Gameplay, part 6 of 9: the frame's threat loop, waves, bosses and the UFO. One object with the other parts
## (D-140, map in game/gameplay.gd).
##
## Lives here: _update_threats (every threat, every frame), the wave clock and the mix (_update_waves, _next_wave),
## the supply-crate and power-up slot, boss fights starting and ending (with the reward drop), and the UFO event.
## ============================================================================================================

# ---------------------------------------------------------------- the loop
func _update_waves(dt: float) -> void:
	if not auto_spawn:
		return
	_update_crate(dt)
	if boss.active:
		# A boss fight (D-125): no normal spawns, the boss does the attacking. A CONTINUE's grace still runs out.
		_break_left = maxf(0.0, _break_left - dt)
		return
	if ufo.active:
		# The UFO event (D-136): the wave's clock waits; while the beam holds him only its own shots come
		_break_left = maxf(0.0, _break_left - dt)
		_ufo_shots(dt)
		return
	if _ufo_due():
		# Its time has come: nothing new from the mix (and the clock waits) until the sky is clear, then it comes
		if _alive_in() == 0 and _break_left <= 0.0:
			start_ufo()
		return
	if wave == 1:
		# Onboarding (D-107): slow missiles from alternating sides, one at a time; the wave ends on blocks, not time
		if blocked >= T.ONBOARD_BLOCKS:
			_next_wave()
			return
		if _alive_in() == 0:
			_spawn_in -= dt
			if _spawn_in <= 0.0:
				_onboard_side = -_onboard_side
				var off := rng.randf_range(T.ONBOARD_SIDE_MIN, T.ONBOARD_SIDE_MAX)
				spawn("missile", -PI / 2.0 + _onboard_side * off, T.ONBOARD_DIST)
				_spawn_in = T.ONBOARD_INTERVAL
		return
	if (_intro == "" and not _intro_alone) or _intro_paused >= T.INTRO_PAUSE_MAX:
		_wave_time += dt
	else:
		_intro_paused += dt  # a new kind's solo entrance eats at most a little of the wave: no lull after a long one
	if _break_left > 0.0:
		_break_left -= dt  # a breather after the banner: nothing new spawns
	elif _intro != "":
		# D-116: the kind the banner just named comes first, alone and from about overhead, once the sky is clear,
		# so the player meets it before it's mixed in with everything else
		if _alive_in() == 0:
			spawn(_intro, -PI / 2.0 + rng.randf_range(-T.INTRO_SPREAD, T.INTRO_SPREAD))
			_intro = ""
			_intro_alone = true
	elif _intro_alone:
		if _alive_in() == 0:
			_intro_alone = false
			_spawn_in = T.INTRO_AFTER
	else:
		_spawn_in -= dt
		if _spawn_in <= 0.0:
			# (the ramp goes on, D-129: from DENSE_FROM the floor and the cap keep moving, to DENSE_TO)
			var dense := clampf(float(wave - T.DENSE_FROM) / float(T.DENSE_TO - T.DENSE_FROM), 0.0, 1.0)
			_spawn_in = maxf(lerpf(T.SPAWN_MIN, T.SPAWN_MIN_LATE, dense), T.SPAWN_BASE * pow(T.SPAWN_DECAY, wave - 2))
			var cap := roundi(lerpf(T.MAX_ALIVE_CAP, T.MAX_ALIVE_LATE, dense))
			if _pending_kind == "" and _alive_in() < mini(cap, T.MAX_ALIVE_BASE + wave):
				_pending_kind = _pick_kind()
				_retry_in = 0.0
		if _pending_kind != "":
			# (while it's held for spacing, it's tried again every SPAWN_RETRY)
			_retry_in -= dt
			if _retry_in <= 0.0:
				_retry_in = T.SPAWN_RETRY
				if not spawn_spaced(_pending_kind, NAN, T.SPAWN_RETRY).is_empty():
					_pending_kind = ""
	if _wave_time >= wave_length():
		if wave % T.BOSS_EVERY == 0:
			start_boss()  # between this wave and the next, so the unlock waves never move
		else:
			_next_wave()


## A boss fight begins (D-125): the n-th of the run, a helicopter on odd fights and a robot crab on even ones.
## Public: the smoke test starts one directly.
func start_boss() -> void:
	fights += 1
	boss.begin(fights)
	_intro = ""
	_intro_alone = false
	var heli := fights % 2 == 1
	_boss_music(true)
	_banner = {"text": "BOSS!", "sub": "HELICOPTER!" if heli else "ROBO-CRAB!",
		"sub_col": Config.color("missile") if heli else Config.color("bandana"), "age": 0.0}
	Audio.sfx("click", 0.6)
	Services.track("boss", {"fight": fights, "wave": wave})


func _on_boss_defeated(bonus: int) -> void:
	if not running:
		return
	boss_bonus = bonus
	score += bonus
	score_changed.emit(score)
	_banner = {"text": "BOSS DOWN!", "sub": "+%d" % bonus, "sub_col": Config.color("panel_edge"), "age": 0.0}
	_boss_music(false)  # won: the game music comes back with the victory
	_shake = T.SHAKE_TIME * 0.6
	Audio.sfx("score", 0.8)
	Audio.vibrate(40)
	# Its shots still in the air (and its guns still charging) go puff: harmless. Only marked here, because this can
	# be called from inside the threat loop (a deflected shot just finished it)
	for t in threats:
		if t.get("boss", false) and t["state"] == "in":
			_puff(t["pos"] if not t.has("emitter") else t["emitter"])
			t["dead"] = true
	for t in _born:  # bullets its chin gun fired this very frame
		if t.get("boss", false):
			_puff(t["pos"])
			t["dead"] = true
	_reward_due = true


## A beaten boss's reward: a parachute drop straight away, a crate if he's hurt, otherwise a power-up (unless one is
## already falling: never two at once).
func _reward_drop() -> void:
	for t in threats:
		if t["kind"] == "crate":
			return
	var angle := -PI / 2.0 + rng.randf_range(-T.CRATE_SPREAD, T.CRATE_SPREAD)
	if hp < T.MAX_HP:
		spawn("crate", angle)
	else:
		spawn(PowerUps.KINDS[rng.randi() % PowerUps.KINDS.size()], angle)


func _on_boss_escaped() -> void:
	_banner = {"text": "IT GOT AWAY!", "sub": "", "sub_col": Color.WHITE, "age": 0.0}
	_boss_music(false)


# ---------------------------------------------------------------- the UFO (D-136)
## Is this wave one with a UFO (UFO_FIRST, then every UFO_EVERY)? Never wave 1, never a boss wave. Public: the test.
func ufo_wave(w: int) -> bool:
	return w >= T.UFO_FIRST and (w - T.UFO_FIRST) % T.UFO_EVERY == 0 and w % T.BOSS_EVERY != 0


## Its time has come this wave: the wave's solo intro is over, UFO_AFTER in, and it hasn't been yet.
func _ufo_due() -> bool:
	return ufo_wave(wave) and _ufo_wave != wave and _intro == "" and not _intro_alone and _wave_time >= T.UFO_AFTER \
		and not boss.active


## The UFO comes in (public: the smoke test starts one directly).
func start_ufo() -> void:
	_ufo_wave = wave
	_pending_kind = ""
	_spawn_hold = 0.0
	_ufo_shot_in = 0.6  # (counts down only while the beam holds him: the first shot 0.6 s into the beam)
	ufo.begin()
	_banner = {"text": "UFO!", "sub": "HIT THE UFO!", "sub_col": Config.color("good"), "age": 0.0}
	Audio.sfx("click", 0.6)
	Services.track("ufo", {"wave": wave})


## While the beam holds him: a missile, rocket or Tesla bolt every UFO_SHOT_EVERY, spaced like the mix (D-128).
func _ufo_shots(dt: float) -> void:
	if not ufo.holding():
		return
	_ufo_shot_in -= dt
	if _ufo_shot_in > 0.0:
		return
	var kind: String = T.UFO_KINDS[rng.randi() % T.UFO_KINDS.size()]
	if spawn_spaced(kind, NAN, T.SPAWN_RETRY).is_empty():
		_ufo_shot_in = T.SPAWN_RETRY  # held for spacing: tried again in a moment
	else:
		_ufo_shot_in = T.UFO_SHOT_EVERY


func _on_ufo_downed(bonus: int) -> void:
	if not running:
		return
	ufo_bonus = bonus
	score += bonus
	score_changed.emit(score)
	_banner = {"text": "UFO DOWN!", "sub": "", "sub_col": Config.color("panel_edge"), "age": 0.0}  # the "+25" pops beside the saucer instead
	_pops.append({"pos": ufo.position + Vector2(130, -30), "age": 0.0, "text": "+%d" % bonus,
		"col": Config.color("panel_edge")})
	_shake = T.SHAKE_TIME * 0.6
	Audio.sfx("score", 0.8)
	Audio.vibrate(40)


## Not shot down in time: it waves goodbye (nothing was lost: a 7-year-old shouldn't think he did something wrong).
func _on_ufo_bored() -> void:
	if running:
		_pops.append({"pos": ufo.position + Vector2(0, -80), "age": 0.0, "text": "BYE!", "col": Config.color("good")})


## The parachute drop slot. Supply crates (D-115): from wave 3, while he's hurt, every 25-35 s of being hurt.
## Power-ups (D-126): from wave 6, while he's not hurt, every 35-50 s. One drop at a time, and the clock stops during
## wave breaks, a new kind's solo entrance and a whole boss fight: one new thing at a time.
func _update_crate(dt: float) -> void:
	var hurt := hp < T.MAX_HP
	if wave < T.CRATE_FROM_WAVE or (not hurt and wave < T.POWERUP_FROM_WAVE):
		return
	if _break_left > 0.0 or _intro != "" or _intro_alone or boss.active or ufo.active:
		return  # (a boss fight pays its own reward parachute when it's beaten: _reward_drop)
	for t in threats:
		if t["kind"] == "crate":
			return  # a crate or a power-up is already falling
	if _crate_in < 0.0:
		_crate_in = rng.randf_range(T.CRATE_EVERY_MIN, T.CRATE_EVERY_MAX)  # the first one
	_crate_in -= dt
	if _crate_in <= 0.0:
		var angle := -PI / 2.0 + rng.randf_range(-T.CRATE_SPREAD, T.CRATE_SPREAD)
		if hurt:
			spawn("crate", angle)
			_crate_in = rng.randf_range(T.CRATE_EVERY_MIN, T.CRATE_EVERY_MAX) + _drop_later()
		else:
			spawn(PowerUps.KINDS[rng.randi() % PowerUps.KINDS.size()], angle)
			_crate_in = rng.randf_range(T.POWERUP_EVERY_MIN, T.POWERUP_EVERY_MAX) + _drop_later()


func _next_wave() -> void:
	wave += 1
	_pending_kind = ""
	_spawn_hold = 0.0
	_wave_time = 0.0
	_intro_paused = 0.0
	_break_left = T.WAVE_BREAK
	_spawn_in = 0.0
	_intro = T.UNLOCK.get(wave, "")
	_intro_alone = false
	var sub := ""
	var sub_col := Color.WHITE
	if _intro != "":
		sub = T.UNLOCK_TEXT[_intro]
		sub_col = Config.color(T.UNLOCK_COLOR[_intro])
	_banner = {"text": "WAVE %d" % wave, "sub": sub, "sub_col": sub_col, "age": 0.0}
	Audio.sfx("click", 0.8)
	Services.track("wave", {"wave": wave})


## Threats that can still hurt: incoming ones, and lasers and gunners still charging or firing (each bullet counts
## too). Deflected ones flying away don't count, so a good block never holds up the next spawn; nor does a crate,
## which is a friend and takes ages to drift down.
func _alive_in() -> int:
	var n := 0
	for t in threats:
		if t["state"] == "in" and t["kind"] != "crate" and not t.get("dead", false):
			n += 1
	return n


# ---------------------------------------------------------------- moving and colliding
func _update_threats(dt: float) -> void:
	var gone: Array[Dictionary] = []
	for t in threats:
		if not running:
			break  # the last hit ended the game: _die() already cleared everything
		if t.get("dead", false):
			gone.append(t)  # swept away by a hit this frame
			continue
		if t.has("chain_fuse"):
			# Caught in a blast (D-135): it goes off in a moment, harmless, right where it is
			t["chain_fuse"] = float(t["chain_fuse"]) - dt
			if float(t["chain_fuse"]) <= 0.0:
				_chain_pop(t)
				gone.append(t)
			continue
		t["age"] += dt
		var kind: String = t["kind"]
		if kind == "laser":
			if _update_laser(t, dt):
				gone.append(t)
			continue
		if kind == "burst":
			if _update_burst(t, dt):
				gone.append(t)
			continue
		if kind in CUSTOM:
			# The animal wave (D-121) and the heavy wave move and collide in their own functions: arcs, leaps,
			# hops, smoke, splats and cracks
			var done := false
			match kind:
				"arrows":
					done = _update_archer(t, dt)
				"arrow":
					done = _update_arrow(t, dt)
				"dog":
					done = _update_dog(t, dt)
				"cat":
					done = _update_cat(t, dt)
				"cannon":
					done = _update_cannon(t, dt)
				"ball":
					done = _update_ball(t, dt)
				"snowball":
					done = _update_snowball(t, dt)
				"rockfall":
					done = _update_rockfall(t, dt)
				"rock":
					done = _update_rock(t, dt)
				"chip", "shell", "drop":
					t["rot"] += float(t["spin"]) * dt
					done = _fly_out(t, dt, 1.0)
				"plane":
					done = _update_plane(t, dt)
				"boomerang":
					done = _update_boomerang(t, dt)
				"bowl":
					done = _update_bowl(t, dt)
				"monkey":
					done = _update_monkey(t, dt)
				"coconut":
					done = _update_coconut(t, dt)
				"balloon":
					done = _update_balloon(t, dt)
				"swarm":
					done = _update_swarm(t, dt)
				"bee":
					done = _update_bee(t, dt)
				"cloud":
					done = _update_cloud(t, dt)
				"pie":
					done = _update_pie(t, dt)
			if done:
				gone.append(t)
			if not running:
				break  # something that hits (an arrow, a bite, a ball, a rock...) ended the game
			continue
		if kind == "rocket":
			if not t.has("way"):  # a boss's side rocket floats out to its turning point and only then speeds up
				t["speed"] = minf(float(t["max"]), float(t["speed"]) + T.ROCKET_ACCEL * dt)
			if t["state"] == "in":
				t["vel"] = (t["vel"] as Vector2).normalized() * float(t["speed"])
		if t.has("way") and t["state"] == "in":
			_steer_way(t, dt)
		elif kind == "homing" and t["state"] == "in":
			_steer_homing(t, dt)
		elif kind == "grenade":
			var g: float = t["g"] * (T.GRENADE_OUT_GRAVITY if t["state"] == "out" else 1.0)
			t["vel"] = (t["vel"] as Vector2) + Vector2(0.0, g * dt)
		var vel: Vector2 = t["vel"]
		if kind == "tesla":
			t["jag_t"] -= dt
			if t["jag_t"] <= 0.0:
				_rejag(t)
			t["core"] = (t["core"] as Vector2) + vel * dt
			var side := vel.normalized().orthogonal()
			var wiggle := T.TESLA_AMP * sin(TAU * T.TESLA_FREQ * float(t["age"]) + float(t["phase"]))
			# The zig-zag fades out over the last TESLA_FADE px (D-128), so it crosses the ring where it was aimed
			wiggle *= clampf(((t["core"] as Vector2).distance_to(_center) - T.SHIELD_RADIUS) / T.TESLA_FADE, 0.0, 1.0)
			t["pos"] = (t["core"] as Vector2) + side * wiggle
		elif kind == "crate":
			# Drifts straight down its line under the parachute, swaying less and less as it nears him, so it
			# lands right on him rather than beside him
			var core: Vector2 = (t["core"] as Vector2) + vel * dt
			t["core"] = core
			var settle := clampf((core.distance_to(_center) - T.SHIELD_RADIUS) / T.CRATE_SWAY_SETTLE, 0.0, 1.0)
			t["sway"] = settle * sin(TAU * T.CRATE_SWAY_FREQ * float(t["age"]) + float(t["phase"]))
			t["pos"] = core + vel.normalized().orthogonal() * T.CRATE_SWAY * float(t["sway"])
		else:
			t["pos"] = (t["pos"] as Vector2) + vel * dt
		var pos: Vector2 = t["pos"]
		if t["state"] == "out":
			# Deflected: harmless. In a boss fight it bends toward the boss, and hurts it if it gets there (D-125); with
			# a UFO's beam on, toward the UFO (D-136). Otherwise a missile or rocket goes awry: it tumbles, smokes and
			# blows up in mid-air (D-134), setting off threats near it (D-135); a grenade blows up on its own fuse.
			# The rest just fly off and vanish past the edge.
			if kind != "crate" and _home_out(t, dt):
				if t.has("smoke_in"):
					_explode(pos, false)  # (no chain reactions in a fight)
				gone.append(t)
				continue
			if t.has("smoke_in"):
				t["smoke_in"] = float(t["smoke_in"]) - dt
				if float(t["smoke_in"]) <= 0.0:
					t["smoke_in"] = T.SMOKE_EVERY
					_add_smoke(pos - (t["vel"] as Vector2).normalized() * 16.0)
			if t.has("fuse"):
				_tumble(t, dt)
				# (a backstop: one about to leave the screen blows up at its edge, never vanishes silently)
				if float(t["age"]) - float(t["block_t"]) >= float(t["fuse"]) or pos.y >= _ground_y() \
						or not _rect.has_point(pos):
					pos = Vector2(clampf(pos.x, _rect.position.x + 4.0, _rect.end.x - 4.0),
						clampf(pos.y, _rect.position.y + 4.0, _rect.end.y - 4.0))
					t["boom_t"] = t["age"]
					t["boom_at"] = pos
					_explode(pos, true)
					gone.append(t)
					continue
			if kind == "grenade" and (float(t["age"]) - float(t["out_at"]) >= T.GRENADE_OUT_FUSE \
					or pos.y >= _ground_y()):
				t["boom_t"] = t["age"]
				_explode(pos, true)
				gone.append(t)
			elif not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos):
				gone.append(t)
			continue
		if kind == "grenade" and pos.y >= _ground_y() - float(t["r"]):
			if _bounce_grenade(t):
				gone.append(t)
				continue
			pos = t["pos"]
		var d := pos.distance_to(_center)
		var ring := T.SHIELD_RADIUS + float(t["r"])
		var crossing := float(t["d_prev"]) > ring and d <= ring
		if kind == "crate":
			# A friend (D-115): blocking it bursts it, letting it through heals him. Only the shield's face counts,
			# not the grace at its tips, and the teaching crate passes through with a shimmer instead.
			var angle := (pos - _center).angle()
			if crossing and absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC * power.arc() - T.CRATE_COVER_TRIM:
				if t["teach"]:
					_crate_shimmer(t, _center + (pos - _center).normalized() * T.SHIELD_RADIUS)
				else:
					_crate_burst(pos, "+1" if not t.has("power") else PowerUps.NAMES[t["power"]])
					gone.append(t)
			elif d <= T.BODY_HIT_RADIUS:
				_crate_heal(t)
				gone.append(t)
		elif crossing and _shield_covers((pos - _center).angle()):
			_deflect(t)
		elif d <= T.BODY_HIT_RADIUS:
			gone.append(t)
			_sparks.append({"pos": pos, "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
			_threat_hit()
			if not running:
				break
		elif d > float(t["d_prev"]) and not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos):
			gone.append(t)  # slipped past him (a wide Tesla wiggle can): never leave it counting forever off screen
		t["d_prev"] = d
	for t in gone:
		t["gone"] = true  # out of play: a ninja cat waiting on its fan reads this
		threats.erase(t)  # harmless after _die(): the list is already empty
	if running:
		threats.append_array(_born)
	_born.clear()
