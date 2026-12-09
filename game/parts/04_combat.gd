extends "res://game/parts/03_spacing.gd"
## ============================================================================================================
## Gameplay, part 4 of 9: blocks, hits and what they set off. One object with the other parts (D-140, map in
## game/gameplay.gd).
##
## Lives here: deflecting (and awry deflects, D-134), homing to a boss or UFO, steering, explosions and chain
## reactions (D-135), a block (_on_block) and a hit (take_hit, _die), crates and power-ups landing, the snowball
## freeze and the custard pie, lasers and bursts, the shared moves of the animals and falling things (_fly, _polar,
## _strike...), the UFO's lift, and the boss music.
## ============================================================================================================

# ---------------------------------------------------------------- boss music and the UFO's lift
## Boss fights have their own music (D-138): on when one starts, the game music again when it's won or gets away
## (Config.MUSIC_BOSS "" = keep the game music). Audio.music ignores asking for the song already playing.
func _boss_music(on: bool) -> void:
	Audio.music(Config.MUSIC_BOSS if on and Config.MUSIC_BOSS != "" else Config.MUSIC_GAME)


## In a boss fight, a deflected shot bends toward the boss (forgivingly) and, reaching it, damages it. True if it
## hit (then it's spent).
func _home_to_boss(t: Dictionary, dt: float) -> bool:
	if _home_to(t, dt, boss.position, boss.hit_radius()):
		boss.hit(float(T.BOSS_DAMAGE.get(t["kind"], 1.0)), t["pos"])  # by kind: a burst's bullets 1 together, a rocket 2
		return true
	return false


## A deflected shot bends toward `at` (forgivingly, BOSS_HOME_TURN). True once it's within `radius` of it.
func _home_to(t: Dictionary, dt: float, at: Vector2, radius: float) -> bool:
	var pos: Vector2 = t["pos"]
	var to := at - pos
	if to.length() <= radius:
		return true
	var vel: Vector2 = t["vel"]
	var turn := clampf(angle_difference(vel.angle(), to.angle()), -T.BOSS_HOME_TURN * dt, T.BOSS_HOME_TURN * dt)
	t["vel"] = vel.rotated(turn)
	return false


# ---------------------------------------------------------------- the UFO (D-136)
## The beam lifts him (eased, over UFO_LIFT_TIME); once it lets go he falls under gravity and lands with a squash, a
## puff of dust and a little shake. dt is real time: he isn't slowed by slow motion.
func _update_lift(dt: float) -> void:
	if ufo.holding():
		var k := clampf(ufo.beam_t / T.UFO_LIFT_TIME, 0.0, 1.0)
		_lift_v = 0.0
		_set_lift(T.UFO_LIFT * (1.0 - (1.0 - k) * (1.0 - k)))
	elif lift > 0.0:
		_lift_v += T.UFO_FALL_G * dt
		_set_lift(maxf(0.0, lift - _lift_v * dt))
		if lift <= 0.0:
			_lift_v = 0.0
			soldier.land()
			var feet := Vector2(_center.x, _ground_y())
			_dust(feet + Vector2(-24, 0))
			_dust(feet + Vector2(24, 0))
			_shake = maxf(_shake, T.SHAKE_TIME * 0.4)
			Audio.sfx("click", 0.5)


## He's h px off the ground: the shield centre, the shield and the soldier move with him, and straight shots on their
## way re-aim at where he is now (so the lift never makes a shot miss him, or come in from somewhere unfair).
func _set_lift(h: float) -> void:
	if h == lift:
		return
	lift = h
	_center = _base_center - Vector2(0, h)
	shield.position = _center
	soldier.set_lift(h)
	_arr_ok = false
	_retarget_straight()
	if _pointer != Vector2.INF:
		aim_target = _aim_for(_pointer)  # a still finger keeps pointing where it is as he rises or falls: no jump


func _retarget_straight() -> void:
	for t in threats:
		if t["state"] != "in" or t.has("way") or t.get("dead", false):
			continue
		match t["kind"]:
			"missile", "rocket", "bullet":
				var v: Vector2 = t["vel"]
				t["vel"] = (_center - (t["pos"] as Vector2)).normalized() * v.length()
			"tesla":
				var v: Vector2 = t["vel"]
				t["vel"] = (_center - (t["core"] as Vector2)).normalized() * v.length()


# ---------------------------------------------------------------- moving and colliding
## A boss's side shot (D-125): straight out to its turning point, then, BOSS_WAY_TURN before it, curving in at
## BOSS_CURVE_RATE until it points at him; from there it's a plain straight shot, coming in 50-70 deg off overhead.
func _steer_way(t: Dictionary, dt: float) -> void:
	var pos: Vector2 = t["pos"]
	var vel: Vector2 = t["vel"]
	var to_way := (t["way"] as Vector2) - pos
	if not t.get("turning", false):
		if to_way.length() > T.BOSS_WAY_TURN:
			t["vel"] = to_way.normalized() * vel.length()
			return
		t["turning"] = true
	var want := (_center - pos).angle()
	var diff := angle_difference(vel.angle(), want)
	if absf(diff) <= T.BOSS_CURVE_RATE * dt:
		t.erase("way")  # lined up: straight in from here
		t["turned_at"] = t["age"]
		var speed := vel.length()
		if t["kind"] == "rocket":
			# A rocket speeds up from here: start it slow enough that the last stretch to the ring takes at least
			# BOSS_FINAL_MIN, however long it floated out
			var left := pos.distance_to(_center) - T.SHIELD_RADIUS - float(t["r"])
			var most := (left - 0.5 * T.ROCKET_ACCEL * T.BOSS_FINAL_MIN * T.BOSS_FINAL_MIN) / T.BOSS_FINAL_MIN
			speed = clampf(minf(speed, most), 60.0, speed)
			t["speed"] = speed
		t["vel"] = Vector2.from_angle(want) * speed
	else:
		t["vel"] = vel.rotated(signf(diff) * T.BOSS_CURVE_RATE * dt)


func _deflect(t: Dictionary) -> void:
	var n := ((t["pos"] as Vector2) - _center).normalized()
	var heavy: bool = t["kind"] == "ball"  # a cannon ball thuds away slower than it came
	var v: Vector2 = (t["vel"] as Vector2).bounce(n) * (T.CANNON_DEFLECT if heavy else T.DEFLECT_SPEED_MULT)
	if t["kind"] in T.AWRY_KINDS:
		t["mirror"] = v.angle()  # (the smoke test checks how far off a neat bounce it went)
		t["smoke_in"] = 0.0  # it trails smoke from now on
		if not _enemy_up():
			v = _awry(t, v, n)
	if t["kind"] == "grenade":
		# Flung well clear (it falls only gently from now on) rather than dropped back on his head
		v = v.normalized() * maxf(v.length(), T.GRENADE_DEFLECT_MIN)
		t["out_at"] = t["age"]
	t["vel"] = v
	t["state"] = "out"
	t["block_ang"] = n.angle()  # where on the ring it was blocked (the smoke test checks a volley's spread)
	t["block_t"] = t["age"]  # ...and when
	if t["kind"] == "arrow":
		t["spin"] = v.angle()  # from now on it's drawn spinning from this heading
	var at := _center + n * (T.SHIELD_RADIUS + float(t["r"]) + 1.0)
	t["pos"] = at
	if t["kind"] == "tesla":
		t["core"] = at  # carry on from where it bounced, still wiggling
		t["phase"] = -TAU * T.TESLA_FREQ * float(t["age"])
	if heavy:
		_shake = maxf(_shake, T.SHAKE_TIME * T.CANNON_SHAKE)  # a heavy thump you feel...
		Audio.sfx("click", 0.3)  # ...and hear
	_on_block(_center + n * T.SHIELD_RADIUS, int(t.get("points", 1)))  # cannon balls 3, fire arrows 2, the rest 1


## The homing missile (D-114): while far out it bends round toward the side the shield isn't covering (as fast as
## its turn rate allows), aiming well past the shield's edge; inside HOMING_LOCK_DIST it locks on (a click and a
## solid light), whips round to face him and from then on flies a straight line you can read and block.
func _steer_homing(t: Dictionary, dt: float) -> void:
	var pos: Vector2 = t["pos"]
	var vel: Vector2 = t["vel"]
	var d := pos.distance_to(_center)
	if not t["locked"] and d <= T.HOMING_LOCK_DIST:
		t["locked"] = true
		Audio.sfx("click", 1.6)  # the lock-on tell, with the seeker light going solid
	if t["locked"]:
		# Whip round to face him fast, then it's a straight line: aiming at a fixed point never turns once aligned
		var at_him := (_center - pos).angle()
		var whip := clampf(angle_difference(vel.angle(), at_him), -T.HOMING_LOCK_TURN * dt, T.HOMING_LOCK_TURN * dt)
		t["vel"] = Vector2.from_angle(vel.angle() + whip) * vel.length()
		return
	var phi := (pos - _center).angle()
	var gap := _homing_gap(phi, float(t["side"]))
	# Spacing (D-128): if something else will land about when it does, it comes in near that instead (within
	# HOMING_JOIN of it, on its own side), so one shield position covers both. Checked every 0.2 s.
	t["recheck"] = float(t.get("recheck", 0.0)) - dt
	if float(t["recheck"]) <= 0.0:
		t["recheck"] = 0.2
		t["join"] = _homing_join(t)
	var join: float = t.get("join", NAN)
	if not is_nan(join):
		gap = join
	var to_go := angle_difference(phi, gap)
	# Fly at him, turned off the straight line by up to HOMING_SWING in the direction that carries it round
	var ease := clampf((d - T.HOMING_LOCK_DIST) / T.HOMING_FADE, 0.0, 1.0)
	var swing := clampf(to_go * T.HOMING_GAIN, -T.HOMING_SWING, T.HOMING_SWING) * ease
	var wv := Vector2.from_angle((_center - pos).angle() - swing)
	# On a tall phone, going round the shield at long range would carry it off the side of the screen. Near a side
	# edge the outward part of its heading fades away, so it slides down the edge, always in sight.
	var room := (_rect.end.x - pos.x) if wv.x > 0.0 else (pos.x - _rect.position.x)
	wv.x *= clampf((room - T.HOMING_EDGE_MIN) / T.HOMING_EDGE_SOFT, 0.0, 1.0)
	if wv.length() < 0.2:
		wv = _center - pos  # nothing left of the heading (it was flat toward the edge): just come in
	var want := wv.angle()
	var cur := vel.angle()
	var turn := clampf(angle_difference(cur, want), -T.HOMING_TURN * dt, T.HOMING_TURN * dt)
	t["vel"] = Vector2.from_angle(cur + turn) * vel.length()


## A grenade reached the ground. The first time it bounces, losing GRENADE_BOUNCE_LOSS of its speed, and hops on
## at him; a second landing (never meant to happen) just fizzles. Returns true when it should be removed.
func _bounce_grenade(t: Dictionary) -> bool:
	var pos: Vector2 = t["pos"]
	if t["bounced"]:
		_blast(pos)
		return true
	t["bounced"] = true
	pos.y = _ground_y() - float(t["r"])
	t["pos"] = pos
	var speed := (t["vel"] as Vector2).length() * (1.0 - T.GRENADE_BOUNCE_LOSS)
	t["vel"] = _hop(pos, speed, float(t["m"]), float(t["g"]))
	for i in 4:  # a puff of dirt
		var a := -PI / 2.0 + (i - 1.5) * 0.5
		_sparks.append({"pos": pos + Vector2(0, 10), "age": 0.0, "col": Config.color("muted"), "ang": a})
	return false


## A blocked missile, rocket or homing missile goes awry (D-134): knocked AWRY_TURN_MIN..MAX off the neat bounce either
## way, but always heading away from him; faster; tumbling, wobbling and drooping; and a fuse to blow up in mid-air.
func _awry(t: Dictionary, v: Vector2, n: Vector2) -> Vector2:
	var turn := rng.randf_range(T.AWRY_TURN_MIN, T.AWRY_TURN_MAX) * (1.0 if rng.randf() < 0.5 else -1.0)
	var dir := v.normalized().rotated(turn)
	if dir.dot(n) < T.AWRY_OUTWARD:
		dir = (dir + n).normalized()  # never flat along the shield or back at him
	var speed := minf(T.AWRY_SPEED_CAP, (v.length() / T.DEFLECT_SPEED_MULT) * rng.randf_range(T.AWRY_SPEED_MIN,
		T.AWRY_SPEED_MAX))
	# It must blow up where it can be seen: the fuse is at most AWRY_EDGE_FUSE of its time to the screen edge
	var from := _center + n * (T.SHIELD_RADIUS + float(t["r"]) + 1.0)
	var to_edge := _ray_from(from, dir, _rect) / speed
	t["fuse"] = minf(rng.randf_range(T.AWRY_FUSE_MIN, T.AWRY_FUSE_MAX), T.AWRY_EDGE_FUSE * to_edge)
	t["spin"] = rng.randf_range(T.AWRY_SPIN_MIN, T.AWRY_SPIN_MAX) * (1.0 if rng.randf() < 0.5 else -1.0)
	t["spin_ang"] = dir.angle()
	t["wob"] = rng.randf_range(T.AWRY_WOB_MIN, T.AWRY_WOB_MAX)
	t["awry_ang"] = dir.angle()  # (the smoke test reads it)
	return dir * speed


## One frame of an awry deflect: its heading wobbles, it droops a little, it tumbles, and it keeps heading away from
## him (it never comes back into the shield ring).
func _tumble(t: Dictionary, dt: float) -> void:
	var out := float(t["age"]) - float(t["block_t"])
	var v: Vector2 = t["vel"]
	v = v.rotated(sin(out * float(t["wob"])) * T.AWRY_WOB_TURN * dt)
	v.y += T.AWRY_GRAVITY * dt
	var away := ((t["pos"] as Vector2) - _center).normalized()
	var radial := v.dot(away)
	if radial < T.AWRY_OUTWARD * v.length():
		v += away * (T.AWRY_OUTWARD * v.length() - radial)
	t["vel"] = v
	t["spin_ang"] = float(t["spin_ang"]) + float(t["spin"]) * dt


## A deflect heading for the enemy in a fight (the boss, D-125, or a UFO, D-136). True once it got there (it's spent).
func _home_out(t: Dictionary, dt: float) -> bool:
	if boss.fighting():
		return not t.has("fuse") and _home_to_boss(t, dt)  # (one that went awry before the fight began just blows up)
	if ufo.holding() and not t.has("fuse") and _home_to(t, dt, ufo.position, ufo.hit_radius()):
		var left := ufo.hit()
		Audio.vibrate(25)
		if left > 0:
			_pops.append({"pos": ufo.position + Vector2(0, -70), "age": 0.0, "text": "HIT! %d MORE" % left,
				"col": Config.color("good")})
		return true
	return false


## A mid-air explosion (D-134): sparks and a white flash. With chain on (not in a boss fight), incoming threats within
## CHAIN_RADIUS are set off a moment later, each as the n-th link (D-135).
func _explode(at: Vector2, chain: bool, n: int = 1) -> void:
	_blast(at)
	if _booms.size() >= T.BOOMS_MAX:
		_booms.remove_at(0)
	_booms.append({"pos": at, "age": 0.0})
	Audio.sfx("miss", rng.randf_range(0.45, 0.6), -6.0)  # a low boom, not the hit sound's pitch
	if not chain or boss.active:
		return
	for t in threats:
		if t["state"] != "in" or t.get("dead", false) or t.has("chain_fuse") or not (t["kind"] in T.CHAINABLE) \
				or float(t.get("wait", 0.0)) > 0.0:
			continue
		if (t["pos"] as Vector2).distance_to(at) <= T.CHAIN_RADIUS:
			t["chain_fuse"] = T.CHAIN_FUSE + T.CHAIN_STEP * n
			t["chain_n"] = n + 1


## A threat caught in a blast goes off (D-135): +CHAIN_POINTS, not a block (the streak and Blocked don't change),
## and "CHAIN xN" pops up in gold where it went.
func _chain_pop(t: Dictionary) -> void:
	var at: Vector2 = t["pos"]
	var n := int(t["chain_n"])
	_explode(at, true, n)
	if not running:
		return
	score += T.CHAIN_POINTS
	score_changed.emit(score)
	_pops.append({"pos": at, "age": 0.0, "text": "CHAIN x%d" % n, "col": Config.color("panel_edge"), "cross": false})


## Test hook: an explosion at `at`, as if a deflect blew up there.
func detonate_at(at: Vector2) -> void:
	_explode(at, true)


## The machine gunner (D-114): a muzzle glint for BURST_TELEGRAPH, then BURST_SHOTS bullets BURST_GAP apart down
## one line; each bullet is its own threat and blocks or hits on its own. Then it fades away. New bullets go into
## `_born`, not straight into the threat list the caller is looping over. Returns true when it's finished.
func _update_burst(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t.has("follow") and boss.active:
		t["emitter"] = boss.position + (t["follow"] as Vector2)  # a boss's chin gun moves with the boss
	if t["state"] == "spent":
		return t["shot_age"] >= T.BURST_FADE
	if int(t["shots"]) == 0 and _hold_fire(t, dt):
		return false  # spacing (D-128): the glint holds on, dimmed, a moment longer
	if t["age"] < t["tele"]:
		return false
	# Shots are timed from the end of the glint, so a slow frame fires late shots now instead of skipping them
	var due := mini(T.BURST_SHOTS, floori((float(t["age"]) - float(t["tele"])) / T.BURST_GAP) + 1)
	while int(t["shots"]) < due:
		_born.append(_bullet(t))
		t["shots"] += 1
		t["shot_age"] = 0.0
		Audio.sfx("click", 1.7, -6.0)
	if int(t["shots"]) >= T.BURST_SHOTS:
		t["state"] = "spent"  # nothing more to fire: stops counting as a live threat
	return false


# ---------------------------------------------------------------- the animal wave (D-121, D-122)
## Blocked, or it just bit him, or a hit swept the area: the dog is knocked back in a hop, lands and runs off.
func _dog_knock(t: Dictionary) -> void:
	t["state"] = "out"  # harmless from here on, and it no longer holds up the next spawn
	t["act"] = "hop"
	t["act_t"] = 0.0
	t["g"] = T.DOG_GRAVITY
	t["vel"] = Vector2(float(t["side"]) * T.DOG_KNOCK_VX, -T.DOG_KNOCK_VY)


## A ninja cat vanishes in a puff and pops up at `spot`, its crouch starting again (a full warning there).
func _cat_hop(t: Dictionary, spot: Vector2) -> void:
	_puff(t["emitter"])
	t["emitter"] = spot
	t["pos"] = spot
	t["act_t"] = 0.0
	_puff(spot)
	_arr_ok = false


## Where a crouching ninja cat (t, its crouch just starting) should pop up, CAT_HOP_MIN..CAT_HOP_MAX round from angle
## `from` either way (SPACING_TRIES tries): the first spot whose throw lands clear of every other arrival; failing that,
## within SAFE_SPAN of what it clashes with (one shield covers both), or the last spot tried if that's only a homing
## missile (it goes round to the open side on its own). Leaves t as it was.
func _cat_spot(t: Dictionary, from: float) -> Vector2:
	var lo := -PI + T.SPAWN_EDGE_ANGLE
	var hi := -T.SPAWN_EDGE_ANGLE
	var was: Vector2 = t["emitter"]
	var was_t: float = t["act_t"]
	t["act_t"] = 0.0
	var spot := was
	var to := NAN
	for i in T.SPACING_TRIES:
		var hop := rng.randf_range(T.CAT_HOP_MIN, T.CAT_HOP_MAX)
		var s := 1.0 if rng.randf() < 0.5 else -1.0
		var a := from + s * hop
		if a < lo or a > hi:
			a = from - s * hop  # no room that way: round the other way
		spot = _cat_point(clampf(a, lo, hi))
		t["emitter"] = spot
		var c := _find_clash(t, _predict(t), false)
		if c.is_empty():
			break
		if c.size() == 3 and is_nan(to):
			to = _unwrap(float(c[2]))
		if i == T.SPACING_TRIES - 1 and not is_nan(to):
			spot = _cat_point(clampf(to + rng.randf_range(-0.4, 0.4) * T.SAFE_SPAN, lo, hi))
	t["emitter"] = was
	t["act_t"] = was_t
	return spot


## One star of a throw: k = -1, 0, 1 across the fan. The fan is set where it matters, at the shield: star k is aimed
## through the point on the ring k * SHURIKEN_FAN / 2 round from the straight line, so the three always cross within
## SHURIKEN_FAN of each other (one held shield blocks all three) and all still fly at him. They leave the paw a
## little apart, the outer two just behind, so the throw reads as three stars.
## True once every star of a fan is blocked, has hit, or has left: it is no longer "in" or no longer in play.
func _fan_done(fan: Array[Dictionary]) -> bool:
	for star in fan:
		if star["state"] == "in" and not star.get("gone", false):
			return false
	return true


# ---------------------------------------------------------------- the heavy wave: cannon, snowballs, rocks
## Moves something falling under gravity t.g (state "in") and says what happened this frame: blocked by the shield,
## reached him, hit the ground, gone off screen, or nothing yet.
func _fly(t: Dictionary, dt: float) -> int:
	var vel: Vector2 = (t["vel"] as Vector2) + Vector2(0.0, float(t["g"]) * dt)
	t["vel"] = vel
	var pos: Vector2 = (t["pos"] as Vector2) + vel * dt
	t["pos"] = pos
	var d := pos.distance_to(_center)
	var prev: float = t["d_prev"]
	t["d_prev"] = d
	var ring := T.SHIELD_RADIUS + float(t["r"])
	if prev > ring and d <= ring and _shield_covers((pos - _center).angle()):
		return Fly.BLOCKED
	if d <= T.BODY_HIT_RADIUS:
		return Fly.REACHED
	if pos.y >= _ground_y():
		return Fly.GROUND
	if d > prev and not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos):
		return Fly.GONE
	return Fly.NONE


## Something harmless flying away under gravity (a deflected ball or rock, a chip). True once it's off screen or
## down in the ground.
func _fly_out(t: Dictionary, dt: float, gravity: float) -> bool:
	var vel: Vector2 = (t["vel"] as Vector2) + Vector2(0.0, float(t["g"]) * gravity * dt)
	t["vel"] = vel
	var pos: Vector2 = (t["pos"] as Vector2) + vel * dt
	t["pos"] = pos
	return not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos) or pos.y > _ground_y() + 30.0


func _freeze_shield() -> void:
	if not running or invuln > 0.0:
		return  # blinking after a hit protects from snow too
	frozen = T.SNOW_FREEZE  # a second snowball restarts the clock, it doesn't stack
	streak = 0  # a miss is a miss, even a harmless one
	Audio.sfx("click", 1.5, -4.0)  # a crisp crunch: not the hit sound, nothing hurt him
	Audio.vibrate(25)
	for i in 8:  # a burst of frost along the shield
		var at := _center + Vector2.from_angle(aim + T.SHIELD_HALF_ARC * (i / 3.5 - 1.0)) * T.SHIELD_RADIUS
		var col := Config.color("ice") if i % 2 == 0 else Config.color("text")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": aim + (i - 3.5) * 0.3})


# ---------------------------------------------------------------- round A (D-124)
## Moves a threat that flies in polar terms round the soldier (paper plane, boomerang): its distance t.rad shrinks at
## t.speed, at the angle t.phi the caller has just set. Keeps t.pos and t.vel (its heading, for drawing) up to date
## and checks the ring and his body.
func _polar(t: Dictionary, dt: float) -> int:
	var prev: float = t["rad"]
	var rad := prev - float(t["speed"]) * dt
	t["rad"] = rad
	var pos := _center + Vector2.from_angle(float(t["phi"])) * rad
	t["vel"] = (pos - (t["pos"] as Vector2)) / maxf(dt, 0.0001)
	t["pos"] = pos
	var ring := T.SHIELD_RADIUS + float(t["r"])
	if prev > ring and rad <= ring and _shield_covers(float(t["phi"])):
		return Fly.BLOCKED
	if rad <= T.BODY_HIT_RADIUS:
		return Fly.REACHED
	return Fly.NONE


## Something deflected flying straight off (a paper plane, a boomerang's last throw). True once it's off screen.
func _fly_off(t: Dictionary, dt: float) -> bool:
	t["pos"] = (t["pos"] as Vector2) + (t["vel"] as Vector2) * dt
	return not _rect.grow(T.OFFSCREEN_MARGIN).has_point(t["pos"])


## A threat reached him: a little burst where it struck, then the usual hit (blinking still protects).
func _strike(t: Dictionary) -> void:
	_sparks.append({"pos": t["pos"], "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
	_threat_hit()


func _bowl_knock(t: Dictionary) -> void:
	t["state"] = "out"
	t["act"] = "knock"
	t["act_t"] = 0.0
	t["g"] = T.BOWL_GRAVITY
	t["vel"] = Vector2(float(t["side"]) * T.BOWL_KNOCK_VX, -T.BOWL_KNOCK_VY)


## A bee buzzes off, away from the soldier: harmless from now on (D-122: never hurt, never deleted on screen).
func _bee_off(t: Dictionary) -> void:
	var away := ((t["pos"] as Vector2) - _center).normalized().rotated(rng.randf_range(-0.6, 0.6))
	t["state"] = "out"
	t["vel"] = away * T.BEE_BUZZ


func _pie_face() -> void:
	if not running or invuln > 0.0:
		return  # blinking after a hit protects from pies too
	streak = 0  # a miss is a miss, even a harmless one
	splat = T.PIE_SPLAT
	# High on the screen (where threats come from), its bottom (204 px below its middle, drawn 3x) always at least
	# PIE_SPLAT_CLEAR above the top of the shield ring: it blinds the sky, never the block itself
	var lowest := _center.y - T.SHIELD_RADIUS - T.PIE_SPLAT_CLEAR - 204.0
	_splat_at = Vector2(_rect.get_center().x + rng.randf_range(-120.0, 120.0), minf(lowest,
		_rect.position.y + _rect.size.y * rng.randf_range(T.PIE_SPLAT_Y_MIN, T.PIE_SPLAT_Y_MAX)))
	Audio.sfx("click", 0.6)  # splat
	Audio.vibrate(30)


func _crate_heal(t: Dictionary) -> void:
	if not running:
		return
	if t.has("power"):
		_collect_power(t)
		return
	if t["teach"]:
		Save.put("game", "crate_seen", true)  # lesson learned: from now on a blocked crate bursts
	hp = mini(T.MAX_HP, hp + 1)
	Audio.sfx("score", 1.4)
	Audio.vibrate(20)
	_pops.append({"pos": _center + Vector2(0, -60), "age": 0.0, "text": "+1", "col": Config.color("good")})
	for i in 8:
		var col := Config.color("good") if i % 2 == 0 else Config.color("soldier")
		_sparks.append({"pos": _center, "age": 0.0, "col": col, "ang": TAU * i / 8.0})


## A power-up let through (D-126): it starts at once, with a little fanfare and its name over his head.
func _collect_power(t: Dictionary) -> void:
	var kind: String = t["power"]
	if t["teach"]:
		Save.put("game", "power_seen_" + kind, true)  # lesson learned: from now on a blocked one bursts
	power.activate(kind)
	Audio.sfx("score", 1.6)
	Audio.vibrate(20)
	var col := Config.color("soldier") if kind == "gold" else Config.color("shield")
	_pops.append({"pos": _center + Vector2(0, -60), "age": 0.0, "text": PowerUps.NAMES[kind], "col": col})
	for i in 8:
		_sparks.append({"pos": _center, "age": 0.0, "col": col if i % 2 == 0 else Config.color("text"), "ang": TAU * i / 8.0})


## Returns true when the laser is finished and should be removed.
func _update_laser(t: Dictionary, dt: float) -> bool:
	if t["state"] == "in":
		if t.has("follow") and boss.active:
			t["emitter"] = boss.position + (t["follow"] as Vector2)  # a boss's eye laser moves with the boss
		if _hold_fire(t, dt) or t["age"] < t["tele"]:
			return false  # (spacing, D-128: held, its sight line dimmed and still, until it may fire)
		# Fire (D-106): it resolves instantly against where the shield faces right now
		var emitter: Vector2 = t["emitter"]
		var to_emitter := (emitter - _center).normalized()
		t["state"] = "beam"
		t["beam_age"] = 0.0
		if _shield_covers(to_emitter.angle()):
			t["blocked"] = true
			t["hit_at"] = _center + to_emitter * T.SHIELD_RADIUS
			t["bounce"] = (-to_emitter).bounce(Vector2.from_angle(aim))
			_on_block(t["hit_at"], 2)
			if boss.fighting():
				# In a boss fight the reflected beam goes straight back at the boss (D-125)
				t["bounce"] = (boss.position - (t["hit_at"] as Vector2)).normalized()
				boss.hit(T.BOSS_LASER_DAMAGE, boss.position)
		else:
			t["blocked"] = false
			t["hit_at"] = _center
			_threat_hit()
		return false
	t["beam_age"] += dt
	return t["beam_age"] >= T.LASER_BEAM_TIME


## A clean block: score (base + streak bonus), sound, buzz, the shield's flash and a burst of sparks. An animal's
## block (boing) gets a white-and-yellow star burst and a springy sound instead of fire: nothing got hurt (D-122).
func _on_block(at: Vector2, base: int, boing: bool = false) -> void:
	if not running:
		return
	_remember_landing(at)
	blocked += 1
	streak += 1
	best_streak = maxi(best_streak, streak)
	score += base + floori(float(streak) / T.STREAK_STEP)
	score_changed.emit(score)
	Audio.sfx("score", 1.0 + minf(streak, 10) * 0.03)
	Audio.vibrate(15)
	shield.flash(angle_difference(aim, (at - _center).angle()))  # the shimmer jumps to where it landed
	if boing:
		Audio.sfx("click", 1.3)  # boing
	for i in 8:
		var col := Config.color("fire") if i % 2 == 0 else Config.color("shield")
		if boing:
			col = Config.color("text") if i % 2 == 0 else Config.color("soldier")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": TAU * i / 8.0 + rng.randf_range(-0.2, 0.2)})


func _threat_hit() -> void:
	# A real threat reached him: invulnerability protects, unlike the take_hit() test hook
	if invuln > 0.0:
		return
	take_hit()


## Lose one HP. Always applies (the smoke test calls it directly).
func take_hit() -> void:
	if hp <= 0:
		return
	hp -= 1
	streak = 0
	Audio.sfx("miss")
	Audio.vibrate(60)
	_shake = T.SHAKE_TIME
	_rings.append({"age": 0.0})
	invuln = T.INVULN_TIME
	# Clear what's right on top of him, so one bad moment never becomes two hits in a row. Only marked here:
	# take_hit() can be called from inside the threat loop, so the list must not be swapped out under it.
	# Emitters (lasers, gunners, archers) are never near him, and a supply crate is a friend: it's never swept away
	# (D-115). Animals are never just deleted (D-122): a dog nearby is knocked back and runs off, a cat vanishes in
	# a puff of smoke.
	for t in threats:
		if t["kind"] in NEVER_CLEARED or t["state"] != "in" \
				or (t["pos"] as Vector2).distance_to(_center) > T.HIT_CLEAR_RADIUS:
			continue
		match t["kind"]:
			"dog":
				_dog_knock(t)
			"bowl":
				_bowl_knock(t)
			"bee":
				_bee_off(t)
			"cat":
				_puff(t["pos"])
				t["dead"] = true
			_:
				t["dead"] = true
	if hp <= 0:
		_die()


func _die() -> void:
	running = false
	invuln = 0.0
	frozen = 0.0
	splat = 0.0
	cream = 0.0
	power.clear()
	ufo.leave()  # a UFO holding him lets go and flies off (D-136); he drops to the ground (_update_lift) as he falls
	soldier.body.visible = true
	soldier.fall()
	shield.create_tween().tween_property(shield, "modulate:a", 0.0, 0.3)
	# Everything still in the air pops, so the game over card sits over a calm scene
	for t in threats:
		var p: Vector2 = t["pos"]
		if t["kind"] in ANIMALS:
			_puff(p)  # animals just vanish in smoke, never pop in flames (D-122)
		elif t["kind"] in SILENT or t["state"] != "in" or float(t.get("wait", 0.0)) > 0.0:
			continue  # already harmless (stuck arrows, spent bows and cannons, chips) or not thrown yet: just gone
		elif t["kind"] == "snowball" or t["kind"] == "pie" or t["kind"] == "balloon":
			_puff(p, true)
		else:
			_sparks.append({"pos": p, "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
	threats.clear()
	finished.emit({
		"score": score,
		"stats": {"Blocked": blocked, "Best streak": best_streak, "Wave": wave},
		"can_continue": not continued,
	})
