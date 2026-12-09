extends "res://game/parts/04_combat.gd"
## ============================================================================================================
## Gameplay, part 5 of 9: one update per kind. One object with the other parts (D-140, map in game/gameplay.gd).
##
## Lives here: every _update_<kind>(t, dt), archer to custard pie, and the rockfall controller. Each moves one
## threat for a frame and says what happened to it; _update_threats (part 6) calls them.
## ============================================================================================================

# ---------------------------------------------------------------- the animal wave (D-121, D-122)
## The archer: a bow glint for ARROW_TELEGRAPH, then ARROW_SHOTS arrows ARROW_GAP apart on (nearly) one arc; each
## arrow is its own threat. Then the bow fades away. Arrows go into `_born`, like bullets. True when finished.
func _update_archer(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t["state"] == "spent":
		return t["shot_age"] >= T.ARROW_BOW_FADE
	if int(t["shots"]) == 0 and _hold_fire(t, dt):
		return false  # spacing (D-128): the bow stays drawn, its glint dimmed, a moment longer
	if t["age"] < t["tele"]:
		return false
	# Timed from the end of the glint, so a slow frame looses late arrows now instead of skipping them
	var due := mini(T.ARROW_SHOTS, floori((float(t["age"]) - float(t["tele"])) / T.ARROW_GAP) + 1)
	while int(t["shots"]) < due:
		_born.append(_arrow(t, int(t["shots"])))
		t["shots"] += 1
		t["shot_age"] = 0.0
		Audio.sfx("click", 1.3, -8.0)  # the twang
	if int(t["shots"]) >= T.ARROW_SHOTS:
		t["state"] = "spent"  # nothing more to loose: stops counting as a live threat
	return false


## An arrow in flight. Blocked: it spins away. Reaching him: a hit, unless he's blinking after one (then it flies
## through). Landing in the grass (a miss): it sticks there point first and fades: cosmetic only. True when finished.
func _update_arrow(t: Dictionary, dt: float) -> bool:
	var st: String = t["state"]
	if st == "stuck":
		return float(t["age"]) - float(t["stuck_at"]) >= T.ARROW_STICK + T.ARROW_FADE
	var g: float = t["g"] * (T.ARROW_OUT_GRAVITY if st == "out" else 1.0)
	var vel: Vector2 = (t["vel"] as Vector2) + Vector2(0.0, g * dt)
	t["vel"] = vel
	var pos: Vector2 = (t["pos"] as Vector2) + vel * dt
	t["pos"] = pos
	if st == "out":
		t["spin"] += T.ARROW_SPIN * dt
		return not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos) or pos.y > _ground_y() + 40.0
	if pos.y >= _ground_y() + 6.0:
		t["pos"] = Vector2(pos.x, _ground_y() + 6.0)
		t["state"] = "stuck"
		t["stuck_at"] = t["age"]
		t["stuck_ang"] = vel.angle()
		for i in 3:  # a little kick of dirt
			_sparks.append({"pos": t["pos"], "age": 0.0, "col": Config.color("muted"), "ang": -PI / 2.0 + (i - 1) * 0.6})
		return false
	var d := pos.distance_to(_center)
	var ring := T.SHIELD_RADIUS + float(t["r"])
	if float(t["d_prev"]) > ring and d <= ring and _shield_covers((pos - _center).angle()):
		_deflect(t)
		return false
	if d <= T.BODY_HIT_RADIUS and not t.get("through", false):
		if invuln > 0.0:
			t["through"] = true  # he's blinking: it passes through him and sticks in the grass behind
		else:
			_sparks.append({"pos": pos, "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
			_threat_hit()
			return true
	elif d > float(t["d_prev"]) and not _rect.grow(T.OFFSCREEN_MARGIN).has_point(pos):
		return true
	t["d_prev"] = d
	return false


## The attack dog: runs in along the ground until it's just inside the edge, stops there to bark (WOOF! on screen
## too, for muted phones) for DOG_STOP, runs on, crouches for DOG_CROUCH, then leaps on an arc worked out to meet the
## shield ring DOG_CROSS above the horizon on its side. The stop and the crouch never get shorter with the waves.
## Blocked or after a bite, it's knocked back, lands and runs off the way it came (D-122: never hurt). True once it
## has left the screen.
func _update_dog(t: Dictionary, dt: float) -> bool:
	var pos: Vector2 = t["pos"]
	var side: float = t["side"]
	var floor_y := _ground_y() - T.DOG_UP
	t["act_t"] += dt
	match t["act"]:
		"enter", "run":
			pos += (t["vel"] as Vector2) * dt
			pos.y = floor_y  # on the ground, wherever the ground is now (the screen may have been resized)
			var stop := _rect.size.x * 0.5 - T.DOG_HALF_W - 4.0  # all of it in sight, tail tip included
			if t["act"] == "enter" and absf(pos.x - _center.x) <= stop:
				pos.x = _center.x + side * stop
				t["act"] = "bark"
				t["act_t"] = 0.0
				t["bark_at"] = t["age"]
				Audio.sfx("click", 0.5)  # woof!
			elif absf(pos.x - _center.x) <= T.DOG_LEAP_DIST:
				pos.x = _center.x + side * T.DOG_LEAP_DIST
				t["act"] = "crouch"
				t["act_t"] = 0.0
		"bark":
			pos.y = floor_y
			if float(t["act_t"]) >= T.DOG_STOP:
				t["act"] = "run"
				t["act_t"] = 0.0
		"crouch":
			pos.y = floor_y
			if float(t["act_t"]) >= T.DOG_CROUCH:
				t["act"] = "leap"
				t["act_t"] = 0.0
				t["vel"] = _leap(pos, side, float(t["g"]), float(t["r"]), T.DOG_CROSS)
		"leap", "hop":
			var vel: Vector2 = (t["vel"] as Vector2) + Vector2(0.0, float(t["g"]) * dt)
			t["vel"] = vel
			pos += vel * dt
			if pos.y >= floor_y and vel.y > 0.0:
				pos.y = floor_y  # landed: off it goes, the way it came
				t["act"] = "flee"
				t["act_t"] = 0.0
				t["state"] = "out"
				t["vel"] = Vector2(side * T.DOG_FLEE_SPEED, 0.0)
		"flee":
			pos += (t["vel"] as Vector2) * dt
			pos.y = floor_y
			t["pos"] = pos
			return pos.x < _rect.position.x - 60.0 or pos.x > _rect.end.x + 60.0
	t["pos"] = pos
	if t["act"] != "leap" or t["state"] != "in":
		return false
	var d := pos.distance_to(_center)
	var ring := T.SHIELD_RADIUS + float(t["r"])
	var n := (pos - _center).normalized()
	if float(t["d_prev"]) > ring and d <= ring and _shield_covers(n.angle()):
		t["block_ang"] = n.angle()
		_dog_knock(t)
		_on_block(_center + n * T.SHIELD_RADIUS, 1, true)  # boing! it bounces off, unhurt
	elif d <= T.BODY_HIT_RADIUS:
		_dog_knock(t)  # first, so take_hit's sweep doesn't knock it a second time
		_threat_hit()  # the bite (blinking after a hit still protects)
	t["d_prev"] = d
	return false


## The ninja cat: crouches at its spot (the warning), throws a shuriken, holds the pose, vanishes in a puff, pops up
## at its second spot and does it again, then vanishes for good. Only the shurikens collide. True when it's gone.
## Spacing (D-128): it never waits, crouched. Its second spot is picked as it pops up, clear of what's coming then
## (_cat_spot); if its throw would still land with something it must give way to, it hops instead, once a throw.
func _update_cat(t: Dictionary, dt: float) -> bool:
	t["act_t"] += dt
	match t["act"]:
		"crouch":
			if float(t["act_t"]) >= T.CAT_CROUCH and not t.get("moved", false) \
					and not _find_clash(t, _predict(t), true).is_empty():
				_cat_hop(t, _cat_spot(t, _unwrap(((t["emitter"] as Vector2) - _center).angle())))
				t["moved"] = true
				t["armed"] = true  # it gave way once: committed now, everything else gives way to it
				t["held"] = T.HOLD_MAX
				spacing_moved += 1
			elif float(t["act_t"]) >= T.CAT_CROUCH:
				var fan: Array[Dictionary] = []
				for k in 3:  # a tight fan of three stars
					fan.append(_shuriken(t, k - 1))
				_born.append_array(fan)
				t["fan"] = fan  # it only comes back for its second throw once all three are dealt with
				t["throws"] += 1
				t["act"] = "throw"
				t["act_t"] = 0.0
				Audio.sfx("click", 2.2, -8.0)  # fwip
				if int(t["throws"]) >= T.CAT_THROWS:
					t["state"] = "spent"  # nothing more to throw: stops counting as a live threat
		"throw":
			if float(t["act_t"]) >= T.CAT_THROW_POSE:
				_puff(t["emitter"])
				if int(t["throws"]) >= T.CAT_THROWS:
					return true
				t["act"] = "gone"
				t["act_t"] = 0.0
		"gone":
			if float(t["act_t"]) >= T.CAT_BLINK and _fan_done(t["fan"]):
				# Its second spot, picked now (emitter2 was only a first guess): clear of whatever is coming by now
				var first := _unwrap(((t["emitter"] as Vector2) - _center).angle())
				t["emitter"] = t["emitter2"]
				t["act"] = "crouch"
				t["act_t"] = 0.0
				t["held"] = 0.0
				t["moved"] = false
				t["armed"] = false
				if not _find_clash(t, _predict(t), false).is_empty():
					t["emitter"] = _cat_spot(t, first)
					spacing_moved += 1
				t["pos"] = t["emitter"]
				_puff(t["emitter"])
				_arr_ok = false
	return false


# ---------------------------------------------------------------- the heavy wave: cannon, snowballs, rocks
## The cannon: the barrel shows with its fuse fizzing for CANNON_TELEGRAPH, then BOOM (smoke, flash, sound) and the
## ball is away on its slow, high arc. Then the cannon fades. True when it's finished.
func _update_cannon(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t["state"] == "spent":
		return t["shot_age"] >= T.CANNON_FADE
	if _hold_fire(t, dt):
		return false  # spacing (D-128): the fuse fizzes, dimmed, a moment longer
	if t["age"] < t["tele"]:
		return false
	var m: float = t["m"]
	var start: Vector2 = (t["emitter"] as Vector2) + Vector2.from_angle(float(t["aim"])) * 22.0
	_born.append({"kind": "ball", "pos": start, "age": 0.0, "state": "in", "r": float(T.THREAT_R["ball"]),
		"phase": 0.0, "d_prev": start.distance_to(_center), "g": t["g"], "points": T.CANNON_POINTS,
		"vel": _lob(start, _center, T.CANNON_FLIGHT / m, float(t["g"]))})
	t["state"] = "spent"  # fired: stops counting as a live threat (its ball counts now)
	t["shot_age"] = 0.0
	_puff(start)
	for i in 6:  # the muzzle flash inside the smoke
		var col := Config.color("fire") if i % 2 == 0 else Color.WHITE
		_sparks.append({"pos": start, "age": 0.0, "col": col, "ang": float(t["aim"]) + (i - 2.5) * 0.35})
	Audio.sfx("click", 0.4)  # BOOM
	return false


## The cannon ball: a slow, high arc at him. Blocked, it thuds away (3 points and a little shake: _deflect); it
## hits like any threat. True when it's finished.
func _update_ball(t: Dictionary, dt: float) -> bool:
	if t["state"] == "out":
		if _fly_out(t, dt, T.CANNON_OUT_GRAVITY):
			if (t["pos"] as Vector2).y > _ground_y():
				_dust(t["pos"])
				Audio.sfx("click", 0.3, -6.0)  # it lands with a thud
			return true
		return false
	match _fly(t, dt):
		Fly.BLOCKED:
			_deflect(t)
		Fly.REACHED:
			_sparks.append({"pos": t["pos"], "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
			_threat_hit()
			return true
		Fly.GROUND, Fly.GONE:
			return true
	return false


## A snowball. Blocked: it splats into a white puff (1 point). Reaching him: no HP lost and never the end of a run,
## but the streak is broken and the shield freezes for SNOW_FREEZE seconds (it turns at most FROZEN_TURN rad/s),
## unless he's still blinking after a hit. True when it's finished.
func _update_snowball(t: Dictionary, dt: float) -> bool:
	if float(t.get("wait", 0.0)) > 0.0:
		t["wait"] -= dt  # the second of a pair, not thrown yet (and not drawn)
		return false
	if t.get("pop", false):
		t["pop"] = false
		_puff(t["pos"], true)
	match _fly(t, dt):
		Fly.BLOCKED:
			var at := _center + ((t["pos"] as Vector2) - _center).normalized() * T.SHIELD_RADIUS
			_on_block(at, 1)
			_puff(at, true)
			return true
		Fly.REACHED:
			_freeze_shield()
			_puff(t["pos"], true)
			return true
		Fly.GROUND:
			_puff(Vector2((t["pos"] as Vector2).x, _ground_y()), true)
			return true
		Fly.GONE:
			return true
	return false


## The rockfall: invisible, it drops ROCK_COUNT rocks from the top, ROCK_GAP apart. True once all are dropped.
func _update_rockfall(t: Dictionary, dt: float) -> bool:
	var due := mini(T.ROCK_COUNT, floori(float(t["age"]) / T.ROCK_GAP) + 1)
	while int(t["dropped"]) < due:
		_born.append(_rock(t, int(t["dropped"])))
		t["dropped"] += 1
	return int(t["dropped"]) >= T.ROCK_COUNT


## A falling rock. Blocked: a small one bounces away, a big one cracks into two small chips that fly off harmlessly
## (1 point either way). It hits like any threat; one that misses thumps into the grass. True when it's finished.
func _update_rock(t: Dictionary, dt: float) -> bool:
	if float(t["wait"]) > 0.0:
		t["wait"] -= dt  # still trickling dust: it hasn't broken loose yet
		if float(t["wait"]) <= 0.0:
			_dust(t["pos"])
		return false
	t["rot"] += float(t["spin"]) * dt
	if t["state"] == "out":
		return _fly_out(t, dt, 1.0)
	match _fly(t, dt):
		Fly.BLOCKED:
			if not t["big"]:
				_deflect(t)
				return false
			var n := ((t["pos"] as Vector2) - _center).normalized()
			var at := _center + n * (T.SHIELD_RADIUS + float(t["r"]))
			_on_block(_center + n * T.SHIELD_RADIUS, 1)
			for k in 2:  # crack! two chips fly off either side of where it struck
				var dir := n.rotated(0.9 if k == 0 else -0.9)
				_born.append({"kind": "chip", "pos": at, "age": 0.0, "state": "out", "r": 0.0, "phase": 0.0,
					"vel": dir * T.CHIP_SPEED, "g": T.ROCK_GRAVITY, "rot": float(t["rot"]),
					"spin": T.ROCK_SPIN * (2.0 if k == 0 else -2.0)})
			_dust(at)
			Audio.sfx("click", 0.7)
			return true
		Fly.REACHED:
			_sparks.append({"pos": t["pos"], "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
			_threat_hit()
			return true
		Fly.GROUND:
			_dust(Vector2((t["pos"] as Vector2).x, _ground_y()))
			return true
		Fly.GONE:
			return true
	return false


# ---------------------------------------------------------------- round A (D-124)
## The paper plane: drifts in slowly on a gentle sine, then PLANE_SWERVE_AT before the ring it swerves PLANE_SWERVE
## round (a feint: block it where it ends up). True when it's finished.
func _update_plane(t: Dictionary, dt: float) -> bool:
	if t["state"] == "out":
		return _fly_off(t, dt)
	var ring := T.SHIELD_RADIUS + float(t["r"])
	if float(t["swerve_at"]) < 0.0 and (float(t["rad"]) - ring) / float(t["speed"]) <= T.PLANE_SWERVE_AT:
		t["swerve_at"] = t["age"]
	var s := 0.0
	if float(t["swerve_at"]) >= 0.0:
		s = smoothstep(0.0, 1.0, (float(t["age"]) - float(t["swerve_at"])) / T.PLANE_SWERVE_TIME)
	var wobble := T.PLANE_WOBBLE * sin(TAU * T.PLANE_WOBBLE_HZ * float(t["age"]) + float(t["phase"]))
	t["phi"] = float(t["phi0"]) + wobble + float(t["swerve_dir"]) * T.PLANE_SWERVE * s
	match _polar(t, dt):
		Fly.BLOCKED:
			_deflect(t)
		Fly.REACHED:
			_strike(t)
			return true
	return false


## The boomerang: swings in from a side wall. Blocked the first time, it zips back out and, BOOM_RETURN later (once
## out of sight), comes in again from the other wall; blocked then, it's gone for good. Either time it can hit.
func _update_boomerang(t: Dictionary, dt: float) -> bool:
	t["rot"] += T.BOOM_SPIN * dt
	if t["state"] == "out":
		return _fly_off(t, dt)
	if t["act"] == "back":
		t["act_t"] += dt
		t["pos"] = (t["pos"] as Vector2) + (t["vel"] as Vector2) * dt
		if float(t["act_t"]) >= T.BOOM_RETURN and not _rect.grow(30.0).has_point(t["pos"]):
			var start: Vector2 = t["start"]
			_boomerang_from(t, Vector2(2.0 * _center.x - start.x, start.y), "return")  # the other wall, same height
		return false
	var ring := T.SHIELD_RADIUS + float(t["r"])
	var p := clampf(1.0 - (float(t["rad"]) - ring) / maxf(float(t["rad0"]) - ring, 1.0), 0.0, 1.0)
	t["phi"] = float(t["phi0"]) + float(t["curve_dir"]) * T.BOOM_CURVE * p
	match _polar(t, dt):
		Fly.BLOCKED:
			if t["act"] == "throw":
				var n := Vector2.from_angle(float(t["phi"]))
				t["block_ang"] = n.angle()
				t["pos"] = _center + n * (ring + 1.0)
				t["vel"] = n * T.BOOM_BACK_SPEED
				t["act"] = "back"  # still "in": it's coming back, so it holds up the mix like any live threat
				t["act_t"] = 0.0
				_on_block(_center + n * T.SHIELD_RADIUS, 1)
			else:
				_deflect(t)
		Fly.REACHED:
			_strike(t)
			return true
	return false


## The bowling ball: rolls in along the ground until it's just inside the edge, stops there rumbling for BOWL_STOP,
## rolls on, then hops on an arc that meets the ring BOWL_CROSS above the horizon (like the dog's leap). Blocked (2
## points) or after hitting him, it thuds back in a hop, lands and rolls away the way it came. True once it's gone.
func _update_bowl(t: Dictionary, dt: float) -> bool:
	var pos: Vector2 = t["pos"]
	var side: float = t["side"]
	var r: float = t["r"]
	var floor_y := _ground_y() - r
	t["act_t"] += dt
	match t["act"]:
		"enter", "roll":
			pos += (t["vel"] as Vector2) * dt
			pos.y = floor_y  # on the ground, wherever the ground is now
			var stop := _rect.size.x * 0.5 - r - 10.0  # all of it in sight
			if t["act"] == "enter" and absf(pos.x - _center.x) <= stop:
				pos.x = _center.x + side * stop
				t["act"] = "rumble"
				t["act_t"] = 0.0
				Audio.sfx("click", 0.35)  # a low rumble
			elif absf(pos.x - _center.x) <= T.BOWL_HOP_DIST:
				pos.x = _center.x + side * T.BOWL_HOP_DIST
				t["act"] = "hop"
				t["vel"] = _leap(pos, side, float(t["g"]), r, T.BOWL_CROSS)
		"rumble":
			pos.y = floor_y
			if float(t["act_t"]) >= T.BOWL_STOP:
				t["act"] = "roll"
				t["act_t"] = 0.0
		"hop", "knock":
			var vel: Vector2 = (t["vel"] as Vector2) + Vector2(0.0, float(t["g"]) * dt)
			t["vel"] = vel
			pos += vel * dt
			if pos.y >= floor_y and vel.y > 0.0:
				pos.y = floor_y  # landed: it rolls away the way it came
				t["act"] = "away"
				t["state"] = "out"
				t["vel"] = Vector2(side * T.BOWL_AWAY_SPEED, 0.0)
		"away":
			pos += (t["vel"] as Vector2) * dt
			pos.y = floor_y
			t["rot"] += (t["vel"] as Vector2).x * dt / r
			t["pos"] = pos
			return pos.x < _rect.position.x - 60.0 or pos.x > _rect.end.x + 60.0
	if t["act"] != "rumble":
		t["rot"] += (t["vel"] as Vector2).x * dt / r  # it rolls as it goes
	t["pos"] = pos
	if t["act"] != "hop" or t["state"] != "in":
		return false
	var d := pos.distance_to(_center)
	var ring := T.SHIELD_RADIUS + r
	var n := (pos - _center).normalized()
	if float(t["d_prev"]) > ring and d <= ring and _shield_covers(n.angle()):
		t["block_ang"] = n.angle()
		_bowl_knock(t)
		_on_block(_center + n * T.SHIELD_RADIUS, T.BOWL_POINTS)
		Audio.sfx("click", 0.3)  # thud
	elif d <= T.BODY_HIT_RADIUS:
		_bowl_knock(t)  # first, so take_hit's sweep doesn't knock it a second time
		_threat_hit()
	t["d_prev"] = d
	return false


## The coconut monkey: pops up in its palm tuft (the warning), lobs a coconut, a second MONKEY_GAP later, then ducks
## back down. Only the coconuts collide. True when it's gone.
func _update_monkey(t: Dictionary, dt: float) -> bool:
	t["act_t"] += dt
	match t["act"]:
		"pop":
			if _hold_fire(t, dt):
				pass  # spacing (D-128): it waits, coconut raised, a moment longer
			elif float(t["act_t"]) >= T.MONKEY_POP:
				_born.append(_coconut(t, 0))
				t["act"] = "throw"
				t["act_t"] = 0.0
				Audio.sfx("click", 1.1, -6.0)
		"throw":
			if float(t["act_t"]) >= T.MONKEY_GAP:
				_born.append(_coconut(t, 1))
				t["state"] = "spent"  # nothing more to throw: stops counting as a live threat
				t["act"] = "duck"
				t["act_t"] = 0.0
				Audio.sfx("click", 1.1, -6.0)
		"duck":
			return float(t["act_t"]) >= T.MONKEY_DUCK
	return false


## A coconut. Blocked, it cracks in half (1 point): the halves fly off harmlessly. True when it's finished.
func _update_coconut(t: Dictionary, dt: float) -> bool:
	t["rot"] += float(t["spin"]) * dt
	match _fly(t, dt):
		Fly.BLOCKED:
			var n := ((t["pos"] as Vector2) - _center).normalized()
			t["block_ang"] = n.angle()
			_on_block(_center + n * T.SHIELD_RADIUS, 1)
			for k in 2:  # crack!
				_born.append({"kind": "shell", "pos": t["pos"], "age": 0.0, "state": "out", "r": 0.0, "phase": 0.0,
					"vel": n.rotated(0.8 if k == 0 else -0.8) * T.CHIP_SPEED, "g": T.ROCK_GRAVITY,
					"rot": 0.0 if k == 0 else PI, "spin": 8.0 if k == 0 else -8.0})
			Audio.sfx("click", 0.9)
			return true
		Fly.REACHED:
			_strike(t)
			return true
		Fly.GROUND, Fly.GONE:
			return true
	return false


## A water balloon. Blocked, it bursts into three harmless droplets that splash away (1 point); reaching him it hits
## and splashes him. True when it's finished.
func _update_balloon(t: Dictionary, dt: float) -> bool:
	if t.get("pop", false):
		t["pop"] = false
		_puff(t["pos"])
	match _fly(t, dt):
		Fly.BLOCKED:
			var n := ((t["pos"] as Vector2) - _center).normalized()
			t["block_ang"] = n.angle()
			_on_block(_center + n * T.SHIELD_RADIUS, 1)
			_splash(t["pos"], n, t["col"])
			return true
		Fly.REACHED:
			_splash(t["pos"], Vector2.UP, t["col"])
			_strike(t)
			return true
		Fly.GROUND:
			_splash(t["pos"], Vector2.UP, t["col"])
			return true
		Fly.GONE:
			return true
	return false


## The bee swarm's invisible leader: flies to its waypoint, turns for him, and is finished once all its bees are
## blocked, gone, or buzzing off.
func _update_swarm(t: Dictionary, dt: float) -> bool:
	var live := false
	for b: Dictionary in t["bees"]:
		if b["state"] == "in" and not b.get("gone", false):
			live = true
	if not live:
		return true
	var pos: Vector2 = t["pos"]
	var vel: Vector2 = t["vel"]
	if int(t["leg"]) == 1 and pos.distance_to(t["way"]) <= vel.length() * dt * 1.5:
		t["leg"] = 2  # halfway: turn for him
		vel = (_center - pos).normalized() * float(t["speed"])
		t["vel"] = vel
		Audio.sfx("click", 1.9, -12.0)  # a little buzz
	t["pos"] = pos + vel * dt
	var flock: Dictionary = t["flock"]
	flock["pos"] = t["pos"]
	flock["vel"] = vel
	return false


## One bee: flies at its spot round the flock, jiggling. Blocked, it buzzes off (1 point, a boing: it's fine). The
## first bee to reach him costs 1 HP for the whole swarm; then every other bee buzzes off on its own next update.
## True once it's off screen.
func _update_bee(t: Dictionary, dt: float) -> bool:
	if t["state"] == "out":
		return _fly_off(t, dt)
	var fl: Dictionary = t["flock"]
	if fl["stung"]:
		_bee_off(t)  # the swarm has stung once: the rest buzz off
		return false
	var ph: float = t["phase"]
	var age: float = t["age"]
	var pos: Vector2 = (fl["pos"] as Vector2) + (t["off"] as Vector2) + Vector2(sin(age * 7.0 + ph), cos(age * 9.0 + ph)) * 5.0
	t["vel"] = fl["vel"]
	t["pos"] = pos
	var d := pos.distance_to(_center)
	var ring := T.SHIELD_RADIUS + float(t["r"])
	var n := (pos - _center).normalized()
	if float(t["d_prev"]) > ring and d <= ring and _shield_covers(n.angle()):
		t["block_ang"] = n.angle()
		_on_block(_center + n * T.SHIELD_RADIUS, 1, true)
		_bee_off(t)
		return false
	if d <= T.BODY_HIT_RADIUS:
		fl["stung"] = true  # one sting for the whole swarm
		_bee_off(t)
		_threat_hit()
		return false
	t["d_prev"] = d
	return false


## The lightning cloud: drifts in level to its spot high above him, flashes for CLOUD_TELEGRAPH with a faint dashed
## preview of the bolt, then strikes, resolved at once against where the shield faces (like the laser, D-106).
## Blocked, the bolt splits off the shield (2 points). Then the cloud fades. True when it's finished.
func _update_cloud(t: Dictionary, dt: float) -> bool:
	t["act_t"] += dt
	var stop: Vector2 = t["emitter"]
	match t["act"]:
		"drift":
			var pos: Vector2 = (t["pos"] as Vector2) + (t["vel"] as Vector2) * dt
			if (pos.x - stop.x) * float(t["side"]) <= 0.0:
				pos = stop
				t["act"] = "tele"
				t["act_t"] = 0.0
				t["zig"] = _zigzag(stop + Vector2(0, 18), _center)  # the preview's path, worked out once
				Audio.sfx("click", 0.5, -8.0)  # a far-off rumble
			t["pos"] = pos
		"tele":
			if _hold_fire(t, dt):
				pass  # spacing (D-128): it waits, dimmed, a moment longer, then flashes out its last
			elif float(t["act_t"]) >= T.CLOUD_TELEGRAPH:
				var to_cloud := (stop - _center).normalized()
				t["act"] = "bolt"
				t["act_t"] = 0.0
				t["state"] = "beam"
				Audio.sfx("click", 0.6)  # crack!
				if _shield_covers(to_cloud.angle()):
					t["blocked"] = true
					t["hit_at"] = _center + to_cloud * T.SHIELD_RADIUS
					t["zig"] = _zigzag(stop + Vector2(0, 18), t["hit_at"])
					t["block_ang"] = to_cloud.angle()
					_on_block(t["hit_at"], T.CLOUD_POINTS)
				else:
					t["blocked"] = false
					t["hit_at"] = _center
					_threat_hit()
		"bolt":
			return float(t["act_t"]) >= T.BOLT_TIME + T.CLOUD_FADE
	return false


## A custard pie. Blocked, it splats on the shield (1 point, cream on the shield for PIE_CREAM). Reaching him: no HP,
## but cream covers part of the screen for PIE_SPLAT and the streak is broken (not while he's blinking).
func _update_pie(t: Dictionary, dt: float) -> bool:
	t["rot"] = 0.35 * sin(float(t["age"]) * 5.0)  # a gentle wobble in the air
	match _fly(t, dt):
		Fly.BLOCKED:
			var n := ((t["pos"] as Vector2) - _center).normalized()
			t["block_ang"] = n.angle()
			_on_block(_center + n * T.SHIELD_RADIUS, 1)
			cream = T.PIE_CREAM
			_puff(_center + n * T.SHIELD_RADIUS, true)
			Audio.sfx("click", 0.6, -4.0)  # splat
			return true
		Fly.REACHED:
			_puff(t["pos"], true)
			_pie_face()
			return true
		Fly.GROUND:
			_puff(t["pos"], true)
			return true
		Fly.GONE:
			return true
	return false
