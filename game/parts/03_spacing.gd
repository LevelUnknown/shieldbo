extends "res://game/parts/02_spawn.gd"
## ============================================================================================================
## Gameplay, part 3 of 9: arrival spacing (D-128). One object with the other parts (D-140, map in game/gameplay.gd).
##
## Lives here: spawn_spaced() (a new threat placed so it never lands too close in time to another far round the
## ring), the boss's check that its planned shots fit (_boss_clear), holding emitters until their shots fit
## (_hold_fire), the clash tests, and predicting when and where every threat lands (_predict and its straight,
## rocket, ballistic and homing helpers).
## ============================================================================================================

# ---------------------------------------------------------------- arrival spacing (D-128)
## A new threat, placed so it never lands within the gap (_gap) of another arrival more than SAFE_SPAN round the ring
## away: from `angle` (or, NAN, one of SPACING_TRIES random ones). If none fits, it's held (returns {}; the mix tries
## again every SPAWN_RETRY, adding dt each time) for up to SPAWN_HOLD_MAX, then sent from near the arrival it clashes
## with, so one shield covers both. Public: the smoke test uses it. The mix spawns this way; intros, crates and
## scripted spawns don't.
func spawn_spaced(kind: String, angle: float = NAN, dt: float = 0.0) -> Dictionary:
	var arr := _arrivals()
	var lo := -PI + T.SPAWN_EDGE_ANGLE
	var hi := -T.SPAWN_EDGE_ANGLE
	var last: Dictionary = {}
	var only_homing := true  # every clash so far was an unlocked homing missile's "any angle" window
	for i in (1 if not is_nan(angle) else T.SPACING_TRIES):
		var cand := _build(kind, angle if not is_nan(angle) else rng.randf_range(lo, hi), -1.0)
		var w := _predict(cand)
		if w.is_empty() or _clash(w, arr) < 0:
			if i > 0:
				spacing_moved += 1
			if _spawn_hold > 0.0:
				spacing_held += 1
			_spawn_hold = 0.0
			_commit(cand)
			return cand
		only_homing = only_homing and w.size() <= 3 and _find_clash({}, w, false).size() > 3
		last = cand
	if only_homing:
		# Only a homing missile in the way: no use waiting (it lands wherever the shield isn't, and it joins what
		# lands near its time on its own), so it comes in now
		_spawn_hold = 0.0
		_commit(last)
		return last
	if _spawn_hold < T.SPAWN_HOLD_MAX:
		_spawn_hold += dt
		return {}
	# Held as long as it may be: from near the arrival it clashes with, so one shield position covers both. Only an
	# arrival with a real angle can be met (an unlocked homing missile's "any angle" can't): with none, it comes from
	# the last angle tried (and a homing missile always goes on from where it is: it joins on its own)
	var cand2 := last
	var wl := _predict(last)
	if wl.size() <= 3:
		var to := _clash_angle(wl, {}, false)
		if not is_nan(to):
			cand2 = _build(kind, clampf(_unwrap(to) + rng.randf_range(-0.25, 0.25), lo, hi), -1.0)
			spacing_moved += 1
	_spawn_hold = 0.0
	_commit(cand2)
	return cand2


## May the boss fire these planned shots now (spacing, D-128)? Each is built where its gun is and its landing checked.
func _boss_clear(shots: Array) -> bool:
	var arr := _arrivals()
	for shot: Array in shots:
		var rel := boss.position + (shot[1] as Vector2) - _center
		var cand := _build(shot[0], rel.angle(), rel.length())
		if shot[2] != Vector2.INF:
			cand["way"] = shot[2]
		var w := _predict(cand)
		if not w.is_empty() and _clash(w, arr) >= 0:
			return false
	return true


## An emitter (gunner, archer, cannon, monkey, laser, cloud) decides in the last HOLD_LEAD of its warning: if its shots
## would land within the gap of something it must give way to (_find_clash) more than SAFE_SPAN round the ring, it
## waits, its warning kept at HOLD_LEAD and drawn dimmed ("holding"); once clear it's "armed" and the rest of its
## warning plays out (the last flash means "fires now"). Held REAIM_AFTER with no gap, an edge laser or gunner moves
## along the edge to within reach of what it clashes with and starts a fresh warning there (once); held HOLD_MAX in
## all, anything fires. A boss's guns are only held while the boss is fighting. True = wait this frame.
func _hold_fire(t: Dictionary, dt: float) -> bool:
	if t.get("armed", false) or _warn_left(t) > T.HOLD_LEAD:
		return false
	if t.has("follow") and not boss.fighting():
		t["armed"] = true
		return false
	var w := _predict(t)
	var clash := _find_clash(t, w, true)
	var held := float(t.get("held", 0.0))
	if clash.is_empty() or held >= T.HOLD_MAX:
		t["armed"] = true  # (held as long as it may be: it fires)
		t["holding"] = false
		return false
	# (moves only if the gap isn't about to open anyway: what it clashes with lands and is out of the way soon)
	if held >= T.REAIM_AFTER and (t["kind"] == "laser" or t["kind"] == "burst") and not t.has("follow") \
			and not t.get("moved", false) and float(clash[1]) + _gap() - float(w[0]) > 0.3:
		var to := _clash_angle(w, t, true)
		if not is_nan(to):  # (an unlocked homing missile has no angle to move to: it just waits for it)
			to = _unwrap(to)
			var now := _unwrap(((t["emitter"] as Vector2) - _center).angle())
			var ang := clampf(to + clampf(now - to, -0.6 * T.SAFE_SPAN, 0.6 * T.SAFE_SPAN),
				-PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)
			var dir := Vector2.from_angle(ang)
			t["emitter"] = _center + dir * _edge_dist(dir, 30.0 if t["kind"] == "laser" else 44.0)
			t["pos"] = t["emitter"]
			t["moved"] = true
			t["holding"] = false
			t["tele"] = float(t["age"]) + (maxf(T.MOVED_TELEGRAPH, T.LASER_TELEGRAPH_MIN) if t["kind"] == "laser"
				else T.MOVED_TELEGRAPH)
			spacing_moved += 1
			_arr_ok = false
			return true
	if held == 0.0:
		spacing_held += 1
	t["held"] = held + dt
	t["holding"] = true
	_pin_warn(t, T.HOLD_LEAD)
	return true


## Seconds of warning an emitter has left (INF while a cloud is still drifting in).
func _warn_left(t: Dictionary) -> float:
	match t["kind"]:
		"cloud":
			return T.CLOUD_TELEGRAPH - float(t["act_t"]) if t["act"] == "tele" else INF
		"monkey":
			return T.MONKEY_POP - float(t["act_t"]) if t["act"] == "pop" else INF
	return float(t["tele"]) - float(t["age"])


## Sets an emitter's warning to have `left` seconds to go.
func _pin_warn(t: Dictionary, left: float) -> void:
	match t["kind"]:
		"cloud":
			t["act_t"] = T.CLOUD_TELEGRAPH - left
		"monkey":
			t["act_t"] = T.MONKEY_POP - left
		_:
			t["tele"] = float(t["age"]) + left


## Does threat t's window w (it's `t`'s own, or where t would be) land within the gap of an arrival more than
## SAFE_SPAN away? The clashing arrival's window (one with a real angle if there is one), or [] if none. `by_rank`:
## only arrivals t must give way to count (_gives_way), and an instant shot (laser, bolt) also counts blocks of the
## last gap (it mustn't fire just after one far round the ring: no time to turn).
func _find_clash(t: Dictionary, w: Array, by_rank: bool) -> Array:
	if w.is_empty():
		return []
	var arr := _arrivals()
	var gap := _gap()
	var any: Array = []
	for i in arr.size():
		var src: Dictionary = _arr_src[i]
		if is_same(src, t) or not _overlap(w, arr[i], gap) or (by_rank and not _gives_way(t, src)):
			continue
		if (arr[i] as Array).size() <= 3:
			return arr[i]
		if any.is_empty():
			any = arr[i]
	if by_rank and (t["kind"] == "laser" or t["kind"] == "cloud"):
		for l: Array in _landed:
			var ago := _gclock - float(l[0])
			if ago <= gap and -ago >= float(w[0]) - gap and absf(angle_difference(float(l[1]), float(w[2]))) > T.SAFE_SPAN:
				return [-ago, -ago, l[1]]
	return any


## The angle of an arrival window w clashes with that has a real one (not an unlocked homing missile's), or NAN.
## t: whose window it is ({} for one not in play yet).
func _clash_angle(w: Array, t: Dictionary, by_rank: bool) -> float:
	var c := _find_clash(t, w, by_rank)
	return float(c[2]) if c.size() == 3 else NAN


## Must emitter t give way to src's arrival? Always to shots already on their way and to emitters that are committed
## (armed, or firing); to another emitter still deciding only if it has held longer (a tie: the one listed first).
## So two emitters never wait for each other.
func _gives_way(t: Dictionary, src: Dictionary) -> bool:
	if not _deciding(src):
		return true
	var hs := float(src.get("held", 0.0))
	var ht := float(t.get("held", 0.0))
	if hs != ht:
		return hs > ht
	return threats.find(src) < threats.find(t)


## An emitter that hasn't committed to firing yet (it may still be held, or move).
func _deciding(t: Dictionary) -> bool:
	if t["state"] != "in" or t.get("armed", false):
		return false
	match t["kind"]:
		"laser", "cannon":
			return true
		"cloud":
			return t["act"] != "bolt"
		"burst", "arrows":
			return int(t["shots"]) == 0
		"monkey":
			return t["act"] == "pop"
		"cat":
			return t["act"] == "crouch"
	return false


## The first arrival in `arr` that lands within the gap of window w and more than SAFE_SPAN away from it (-1: none).
## A homing missile's window has no fixed angle (a 4th entry): anything landing then clashes with it.
func _clash(w: Array, arr: Array) -> int:
	var gap := _gap()
	for i in arr.size():
		if _overlap(w, arr[i], gap):
			return i
	return -1


func _overlap(w: Array, a: Array, gap: float) -> bool:
	return float(a[1]) >= float(w[0]) - gap and float(a[0]) <= float(w[1]) + gap \
		and (a.size() > 3 or w.size() > 3 or absf(angle_difference(float(a[2]), float(w[2]))) > T.SAFE_SPAN)


## Every arrival coming up, as [from, to, angle] (seconds from now, where on the ring), in threat order (then this
## frame's new shots); _arr_src says whose. Worked out once a frame (again after a new threat or a shot fired). Windows
## already over are left out.
func _arrivals() -> Array:
	if _arr_ok and _arr_born == _born.size():
		return _arr
	_arr = []
	_arr_src = []
	_add_arrivals(threats)
	_add_arrivals(_born)
	_arr_ok = true
	_arr_born = _born.size()
	return _arr


func _add_arrivals(list: Array[Dictionary]) -> void:
	for t in list:
		if t.get("dead", false):
			continue
		var w := _predict(t)
		if not w.is_empty() and float(w[1]) >= 0.0:
			_arr.append(w)
			_arr_src.append(t)


## A block just happened at `at` on the shield: remembered for the gap, for instant shots (_find_clash).
func _remember_landing(at: Vector2) -> void:
	while not _landed.is_empty() and _gclock - float(_landed[0][0]) > T.ARRIVAL_GAP:
		_landed.pop_front()
	_landed.append([_gclock, (at - _center).angle()])


## When and where threat t will land on the ring: [from, to, angle], or [] if it won't (or can't be told): seconds
## from now, a window for bursts, volleys and pairs. Emitters still charging and animals still on the ground count by
## when their shots or leaps will land; a swarm counts once, by its leader.
func _predict(t: Dictionary) -> Array:
	var kind: String = t["kind"]
	var st: String = t["state"]
	var c := _center
	if kind in DEBRIS or kind == "crate" or kind == "bee":
		return []
	if kind == "swarm":
		var live := false
		for b: Dictionary in t["bees"]:
			live = live or (b["state"] == "in" and not b.get("gone", false))
		if not live:
			return []
		var pos: Vector2 = t["pos"]
		var ring := T.SHIELD_RADIUS + float(T.THREAT_R["bee"])
		var way: Vector2 = t["way"]
		var path := pos.distance_to(c) - ring
		var ang := (pos - c).angle()
		if int(t["leg"]) == 1:
			path = pos.distance_to(way) + way.distance_to(c) - ring
			ang = (way - c).angle()
		var eta := path / float(t["speed"])
		return [eta - 0.15, eta + 0.15, ang]  # the bees spread a little
	if st != "in":
		return []
	match kind:
		"laser":
			var e := maxf(0.0, float(t["tele"]) - float(t["age"]))
			return [e, e, ((t["emitter"] as Vector2) - c).angle()]
		"burst":
			var em: Vector2 = t["emitter"]
			var muzzle := em + (c - em).normalized() * 30.0
			var dist := muzzle.distance_to(c)
			var travel := (dist - T.SHIELD_RADIUS - float(T.THREAT_R["bullet"])) \
				/ (T.BULLET_SPEED * float(t["m"]) * clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4))
			var start := maxf(0.0, float(t["tele"]) - float(t["age"]))
			var left := T.BURST_SHOTS - int(t["shots"])
			return [start + travel, start + travel + (left - 1) * T.BURST_GAP, (em - c).angle()]
		"cloud":
			var stop: Vector2 = t["emitter"]
			var e := T.CLOUD_TELEGRAPH - float(t["act_t"])
			if t["act"] == "drift":
				e = absf(stop.x - (t["pos"] as Vector2).x) / maxf(absf((t["vel"] as Vector2).x), 1.0) + T.CLOUD_TELEGRAPH
			return [maxf(0.0, e), maxf(0.0, e), (stop - c).angle()]
		"arrows":
			if int(t["shots"]) > 0:
				return []  # its arrows are in the air: they count themselves
			var base := maxf(0.0, float(t["tele"]) - float(t["age"]))
			var a0 := _arrow(t, 0)
			var a2 := _arrow(t, T.ARROW_SHOTS - 1)
			var w0 := _ballistic(a0["pos"], a0["vel"], float(a0["g"]), float(a0["r"]), base)
			var w2 := _ballistic(a2["pos"], a2["vel"], float(a2["g"]), float(a2["r"]), base + (T.ARROW_SHOTS - 1) * T.ARROW_GAP)
			if w0.is_empty() or w2.is_empty():
				return []
			return [w0[0], w2[1], w0[2]]
		"cat":
			var spot: Vector2 = t["emitter"]
			var wait := maxf(0.0, T.CAT_CROUCH - float(t["act_t"]))
			if t["act"] == "throw":
				spot = t["emitter2"]
				wait = maxf(0.0, T.CAT_THROW_POSE - float(t["act_t"])) + T.CAT_BLINK + T.CAT_CROUCH
			elif t["act"] == "gone":
				spot = t["emitter2"]
				wait = maxf(0.0, T.CAT_BLINK - float(t["act_t"])) + T.CAT_CROUCH
			var dist := spot.distance_to(c)
			var travel := (dist - 24.0 - T.SHIELD_RADIUS) / (T.SHURIKEN_SPEED * float(t["m"]) * clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4))
			return [wait + travel, wait + travel, (spot - c).angle()]
		"cannon":
			var start: Vector2 = (t["emitter"] as Vector2) + Vector2.from_angle(float(t["aim"])) * 22.0
			var g: float = t["g"]
			return _ballistic(start, _lob(start, c, T.CANNON_FLIGHT / float(t["m"]), g), g, float(T.THREAT_R["ball"]),
				maxf(0.0, float(t["tele"]) - float(t["age"])))
		"monkey":
			if t["act"] == "duck":
				return []
			var first := 0 if t["act"] == "pop" else 1
			var wait := maxf(0.0, (T.MONKEY_POP if first == 0 else T.MONKEY_GAP) - float(t["act_t"]))
			var nut := _coconut(t, first)
			var w := _ballistic(nut["pos"], nut["vel"], float(nut["g"]), float(nut["r"]), wait)
			if w.is_empty():
				return []
			return [w[0], float(w[1]) + (T.MONKEY_GAP if first == 0 else 0.0), w[2]]
		"rockfall":
			var m: float = t["m"]
			var fall := sqrt(2.0 * (c.y - (t["pos"] as Vector2).y) / (T.ROCK_GRAVITY * m * m))
			return [T.ROCK_WARN + fall, T.ROCK_WARN + fall + (T.ROCK_COUNT - 1) * T.ROCK_GAP, -PI / 2.0]
		"dog", "bowl":
			var side: float = t["side"]
			var cross := T.DOG_CROSS if kind == "dog" else T.BOWL_CROSS
			var ang := -cross if side > 0.0 else -PI + cross
			var act: String = t["act"]
			if act == "leap" or act == "hop":
				return _ballistic(t["pos"], t["vel"], float(t["g"]), float(t["r"]), 0.0)
			# Still on the ground: the time until it leaps (run, stop, crouch), then the very leap it will make
			var pos: Vector2 = t["pos"]
			var jump := T.DOG_LEAP_DIST if kind == "dog" else T.BOWL_HOP_DIST
			var speed := maxf(absf((t["vel"] as Vector2).x), 1.0)
			var e := maxf(0.0, absf(pos.x - c.x) - jump) / speed
			if kind == "dog":
				e += T.DOG_CROUCH + (T.DOG_STOP if act == "enter" else 0.0) \
					- (float(t["act_t"]) if act == "bark" or act == "crouch" else 0.0)
				if act == "bark":
					e += T.DOG_STOP
			else:
				e += (T.BOWL_STOP if act == "enter" else 0.0) + (T.BOWL_STOP - float(t["act_t"]) if act == "rumble" else 0.0)
			var from := Vector2(c.x + side * jump, pos.y)
			var w := _ballistic(from, _leap(from, side, float(t["g"]), float(t["r"]), cross), float(t["g"]),
				float(t["r"]), maxf(0.0, e))
			return w if not w.is_empty() else [e, e, ang]
		"plane":
			var e := (float(t["rad"]) - T.SHIELD_RADIUS - float(t["r"])) / float(t["speed"])
			return [e, e, float(t["phi0"]) + float(t["swerve_dir"]) * T.PLANE_SWERVE]
		"boomerang":
			if t["act"] == "back":
				# Zipping back out: it comes in again from the other wall, at the same height, curving the other way
				var start: Vector2 = t["start"]
				var back := Vector2(2.0 * c.x - start.x, start.y) - c
				var eb := maxf(0.0, T.BOOM_RETURN - float(t["act_t"])) \
					+ (back.length() - T.SHIELD_RADIUS - float(t["r"])) / float(t["speed"])
				return [eb, eb + 0.3, back.angle() - float(t["curve_dir"]) * T.BOOM_CURVE]
			var e := (float(t["rad"]) - T.SHIELD_RADIUS - float(t["r"])) / float(t["speed"])
			return [e, e, float(t["phi0"]) + float(t["curve_dir"]) * T.BOOM_CURVE]
		"tesla":
			return _straight(t["core"], t["vel"], float(t["r"]))
		"rocket":
			var pos: Vector2 = t["pos"]
			var ring := T.SHIELD_RADIUS + float(t["r"])
			var sp: float = t["speed"]
			if t.has("way"):
				var way: Vector2 = t["way"]
				var e := pos.distance_to(way) / sp + _rocket_time(way.distance_to(c) - ring, sp, float(t["max"]))
				return [e, e, (way - c).angle()]
			var e2 := _rocket_time(pos.distance_to(c) - ring, sp, float(t["max"]))
			return [e2, e2, (pos - c).angle()]
		"homing":
			if t["locked"]:
				return _straight(t["pos"], t["vel"], float(t["r"]))
			var eta := _homing_eta(t)
			if not is_nan(float(t.get("join", NAN))):
				# It's joining something else's landing: it comes in near that, a known angle
				return [eta.x - 0.1, eta.y + 0.3, float(t["join"])]
			# Where it lands depends on where the shield is (it goes round to the open side): a window in time with no
			# fixed angle, so nothing else may land then (the 4th entry says "any angle")
			return [eta.x - 0.1, eta.y + 0.3, 0.0, true]
		"missile", "bullet", "shuriken":
			if t.has("way"):
				var pos: Vector2 = t["pos"]
				var way: Vector2 = t["way"]
				var sp := (t["vel"] as Vector2).length()
				var e := (pos.distance_to(way) + way.distance_to(c) - T.SHIELD_RADIUS - float(t["r"])) / maxf(sp, 1.0)
				return [e, e, (way - c).angle()]
			return _straight(t["pos"], t["vel"], float(t["r"]))
	if t.has("g"):
		# Lobbed or falling: arrows, coconuts, snowballs, balloons, pies, rocks, cannon balls, grenades
		var w := _ballistic(t["pos"], t["vel"], float(t["g"]), float(t["r"]), float(t.get("wait", 0.0)))
		if kind == "grenade" and w.is_empty() and not t["bounced"]:
			return _predict_hop(t)
		if not w.is_empty() and t.has("pair"):
			var p: Dictionary = t["pair"]
			if p["state"] == "in" and not p.get("gone", false) and not p.get("dead", false):  # (its partner's own)
				var w2 := _ballistic(p["pos"], p["vel"], float(p["g"]), float(p["r"]), float(p.get("wait", 0.0)))
				if not w2.is_empty():
					w[1] = maxf(float(w[1]), float(w2[1]))
		return w
	return []


## A grenade that will land short: its lob to the ground, then the very hop _bounce_grenade will give it, to the ring.
func _predict_hop(t: Dictionary) -> Array:
	var pos: Vector2 = t["pos"]
	var vel: Vector2 = t["vel"]
	var g: float = t["g"]
	var r: float = t["r"]
	var h := 1.0 / 30.0
	for i in 150:
		vel.y += g * h
		pos += vel * h
		if pos.y >= _ground_y() - r:
			pos.y = _ground_y() - r
			var hop := _hop(pos, vel.length() * (1.0 - T.GRENADE_BOUNCE_LOSS), float(t["m"]), g)
			return _ballistic(pos, hop, g, r, (i + 1) * h)
	return []


## A straight shot at constant speed: [eta, eta, angle], or [] if it isn't closing in.
func _straight(pos: Vector2, vel: Vector2, r: float) -> Array:
	var rel := pos - _center
	var closing := -vel.dot(rel.normalized())
	if closing < 20.0:
		return []
	var e := (rel.length() - T.SHIELD_RADIUS - r) / closing
	return [e, e, rel.angle()]


## Seconds for a rocket at speed sp, speeding up at ROCKET_ACCEL to at most top, to cover dist.
func _rocket_time(dist: float, sp: float, top: float) -> float:
	if dist <= 0.0:
		return 0.0
	var t_top := maxf(0.0, (top - sp) / T.ROCKET_ACCEL)
	var d_top := sp * t_top + 0.5 * T.ROCKET_ACCEL * t_top * t_top
	if dist <= d_top:
		return (-sp + sqrt(sp * sp + 2.0 * T.ROCKET_ACCEL * dist)) / T.ROCKET_ACCEL
	return t_top + (dist - d_top) / maxf(top, 1.0)


## Where and when something under gravity g crosses the ring, stepping its flight (1/30 s steps, at most 5 s):
## [eta, eta, angle] with `wait` added, or [] if it lands first.
func _ballistic(pos: Vector2, vel: Vector2, g: float, r: float, wait: float) -> Array:
	var ring := T.SHIELD_RADIUS + r
	var h := 1.0 / 30.0
	for i in 150:
		vel.y += g * h
		pos += vel * h
		var rel := pos - _center
		if rel.length() <= ring:
			return [wait + (i + 1) * h, wait + (i + 1) * h, rel.angle()]
		if pos.y > _ground_y():
			return []
	return []


# ---------------------------------------------------------------- moving and colliding
## Where this homing missile should come in to join the other things landing about when it would (within
## the gap): as near its own angle as it can while within HOMING_JOIN of all of them (the middle of them if they're
## spread wider than that). NAN: nothing else lands then, it goes round as usual.
func _homing_join(t: Dictionary) -> float:
	var eta := _homing_eta(t)
	var e := (eta.x + eta.y) * 0.5
	var lo := INF
	var hi := -INF
	var gap := _gap()
	var arr := _arrivals()
	for i in arr.size():
		var a: Array = arr[i]
		if not is_same(_arr_src[i], t) and a.size() <= 3 and float(a[1]) >= e - gap and float(a[0]) <= e + gap:
			var ang := float(a[2])
			if ang > PI / 2.0:
				ang -= TAU  # the same continuous stretch the shield's aim uses
			lo = minf(lo, ang)
			hi = maxf(hi, ang)
	if lo == INF:
		return NAN
	var phi := ((t["pos"] as Vector2) - _center).angle()
	if phi > PI / 2.0:
		phi -= TAU
	var at := (lo + hi) * 0.5 if hi - lo > 2.0 * T.HOMING_JOIN else clampf(phi, hi - T.HOMING_JOIN, lo + T.HOMING_JOIN)
	return clampf(at, -PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)


## When an unlocked homing missile will reach the ring: (soonest: straight in from here; likely: going round as it is
## now, at its present closing speed, until it locks on at HOMING_LOCK_DIST, then straight in). Going round the shield
## it closes slowly, so the straight-line guess alone is too early (D-128).
func _homing_eta(t: Dictionary) -> Vector2:
	var rel := (t["pos"] as Vector2) - _center
	var d := rel.length()
	var v := maxf((t["vel"] as Vector2).length(), 1.0)
	var ring := T.SHIELD_RADIUS + float(t["r"])
	var soonest := maxf(0.0, d - ring) / v
	var closing := clampf(-(t["vel"] as Vector2).dot(rel / maxf(d, 1.0)), v * cos(T.HOMING_SWING), v)
	var likely := maxf(0.0, d - T.HOMING_LOCK_DIST) / closing + maxf(0.0, minf(d, T.HOMING_LOCK_DIST) - ring) / v
	return Vector2(soonest, maxf(soonest, likely))


## The angle (from the shield centre) the homing missile wants to come in from: where it already is if the shield
## isn't there, else just past the shield's nearer edge, or its far edge if the near one is below the spawn band
## (nothing may come in flat along the ground).
func _homing_gap(phi: float, side: float) -> float:
	var cover := T.SHIELD_HALF_ARC + T.BLOCK_GRACE + T.HOMING_MARGIN
	var off := angle_difference(aim, phi)
	if absf(off) >= cover:
		return phi
	var s := signf(off) if off != 0.0 else side
	var lo := -PI + T.SPAWN_EDGE_ANGLE
	var hi := -T.SPAWN_EDGE_ANGLE
	var a := aim + s * cover
	if a < lo or a > hi:
		a = aim - s * cover
	return clampf(a, lo, hi)
