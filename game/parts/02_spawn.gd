extends "res://game/parts/01_state.gd"
## ============================================================================================================
## Gameplay, part 2 of 9: making threats. One object with the other parts (D-140, map in game/gameplay.gd).
##
## Lives here: spawn() and the build of every kind (where each one starts, its path, its speed), the emitters'
## placement on the walls (archer, cannon, bowling ball, cloud, dog, cat), lobs, grenades, and the shots emitters
## fire (bullets, arrows, rocks, coconuts, shurikens) plus the animals' leaps and hops.
## ============================================================================================================

const BEE_OFFSETS := [Vector2(0, 0), Vector2(26, -10), Vector2(-26, -10), Vector2(14, 18), Vector2(-14, 18),
	Vector2(0, -26)]  # where each bee flies in the swarm, round its middle


# ---------------------------------------------------------------- spawning
## Make a threat. kind "" = pick by this wave's weights. angle (from the shield centre, upper half) NAN = random.
## dist < 0 = just off the edge of the screen. Returns the new threat.
func spawn(kind: String = "", angle: float = NAN, dist: float = -1.0) -> Dictionary:
	var t := _build(kind, angle, dist)
	_commit(t)
	return t


## Puts a built threat into play, with what comes with it: a snowball's partner, a swarm's bees, a cat's smoke.
func _commit(t: Dictionary) -> void:
	_arr_ok = false  # a new arrival: spacing works them out again
	threats.append(t)
	if t.has("pair"):
		threats.append(t["pair"])
	if t["kind"] == "swarm":
		threats.append_array(t["bees"])  # after their leader, so they follow where it has just moved to
	elif t["kind"] == "cat":
		_puff(t["pos"])


## Makes a threat (see spawn) without putting it into play, so arrival spacing (D-128) can look at where and when it
## would land first. No side effects.
func _build(kind: String, angle: float, dist: float) -> Dictionary:
	if kind == "":
		kind = _pick_kind()
	var fire := kind == "fire_arrows"  # a fire volley is the archer's volley, burning (it unlocks on its own wave)
	if fire:
		kind = "arrows"
	var powered := ""  # a power-up (D-126) is a supply crate carrying a power
	if kind in PowerUps.KINDS:
		powered = kind
		kind = "crate"
	if is_nan(angle):
		angle = rng.randf_range(-PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)
	var dir := Vector2.from_angle(angle)
	var auto := dist < 0.0
	if auto:
		# Lasers, gunners and ninja cats sit just inside the screen so they can be seen (the bigger ones a little
		# further in); everything else starts just outside
		match kind:
			"laser":
				dist = _edge_dist(dir, 30.0)
			"burst":
				dist = _edge_dist(dir, 44.0)
			"cat":
				dist = _edge_dist(dir, T.CAT_INSET, T.CAT_TOP_PAD)
			_:
				dist = _ray_to_edge(dir, _rect.grow(40.0))
	var pos := _center + dir * dist
	var m := _speed_mult()
	# A longer trip flies a bit faster, so reaction time is about the same on any screen shape (lasers don't fly)
	var reach := clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4)
	var t := {"kind": kind, "pos": pos, "age": 0.0, "state": "in", "r": float(T.THREAT_R.get(kind, 10.0)),
		"phase": rng.randf() * TAU, "d_prev": dist, "jag": PackedFloat32Array(), "jag_t": 0.0}
	match kind:
		"missile":
			var sp := T.ONBOARD_MISSILE_SPEED * reach if wave == 1 else T.MISSILE_SPEED * m * reach
			t["vel"] = -dir * sp
		"rocket":
			t["speed"] = T.ROCKET_START * m * reach
			t["max"] = T.ROCKET_MAX * m
			t["vel"] = -dir * float(t["speed"])
		"tesla":
			t["core"] = pos
			t["vel"] = -dir * T.TESLA_SPEED * m * reach
			t["phase"] = 0.0  # starts on its centre line, so it appears exactly where it was aimed from
			_rejag(t)
		"laser":
			t["emitter"] = pos
			t["vel"] = Vector2.ZERO
			t["tele"] = maxf(T.LASER_TELEGRAPH_MIN, T.LASER_TELEGRAPH / m)
		"grenade":
			_throw_grenade(t, auto, m)
		"burst":
			t["emitter"] = pos
			t["vel"] = Vector2.ZERO
			t["tele"] = T.BURST_TELEGRAPH
			t["shots"] = 0
			t["shot_age"] = 9.0  # time since the last shot: drives the muzzle flash and, once spent, the fade-out
			t["m"] = m
		"homing":
			t["vel"] = -dir * T.HOMING_SPEED * m * reach
			t["side"] = 1.0 if rng.randf() < 0.5 else -1.0  # which way round it goes if it starts dead on the shield
			t["locked"] = false
		"crate":
			t["core"] = pos
			t["vel"] = -dir * T.CRATE_SPEED * reach
			t["sway"] = 0.0
			# The very first crate on this device teaches by showing: it drifts through the shield with a shimmer
			# and always heals, so the player learns it's a friend before one can burst on them (D-115)
			t["teach"] = not Save.get_val("game", "crate_seen", false)
			t["shimmer"] = -1.0  # age when it passed through the shield (teaching crate only)
			if powered != "":
				t["power"] = powered
				t["teach"] = not Save.get_val("game", "power_seen_" + powered, false)  # the first of each kind too
		"arrows":
			t["fire"] = fire
			_place_archer(t, auto, m)
		"cannon":
			_place_cannon(t, auto, m)
		"snow":
			# Snowballs come in pairs: this one, and a second thrown a moment later from a little further round
			t["kind"] = "snowball"
			_lob_snow(t, m)
			var lo := -PI + T.SPAWN_EDGE_ANGLE
			var hi := -T.SPAWN_EDGE_ANGLE
			var a2 := angle + (T.SNOW_PAIR_GAP if rng.randf() < 0.5 else -T.SNOW_PAIR_GAP)
			if a2 < lo or a2 > hi:
				a2 = 2.0 * angle - a2  # no room that side: the other side
			var dir2 := Vector2.from_angle(a2)
			var t2 := {"kind": "snowball", "pos": _center + dir2 * _ray_to_edge(dir2, _rect.grow(40.0)), "age": 0.0,
				"state": "in", "phase": 0.0, "wait": T.SNOW_PAIR_DELAY}
			_lob_snow(t2, m)
			t["pair"] = t2
		"rockfall":
			# Invisible: it only drops ROCK_COUNT rocks from the top, ROCK_GAP apart (_update_rockfall)
			t["pos"] = Vector2(_center.x, _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR)
			t["vel"] = Vector2.ZERO
			t["dropped"] = 0
			t["m"] = m
		"dog":
			_place_dog(t, m)
		"cat":
			t["emitter"] = pos
			t["vel"] = Vector2.ZERO
			t["emitter2"] = _cat_second_spot(angle)
			t["act"] = "crouch"  # crouch -> throw -> gone -> (second spot) crouch -> throw -> away
			t["act_t"] = 0.0
			t["throws"] = 0
			t["m"] = m
		"plane":
			# Flies in polar terms round him: its distance shrinks steadily while its angle wobbles, then swerves
			t["rad"] = dist
			t["phi0"] = angle
			t["phi"] = angle
			t["speed"] = T.PLANE_SPEED * m * reach
			t["vel"] = -dir * float(t["speed"])
			var sw := 1.0 if rng.randf() < 0.5 else -1.0
			if angle + sw * T.PLANE_SWERVE > -T.SPAWN_EDGE_ANGLE or angle + sw * T.PLANE_SWERVE < -PI + T.SPAWN_EDGE_ANGLE:
				sw = -sw  # swerve the way that keeps it inside the spawn band (and the keys' reach)
			t["swerve_dir"] = sw
			t["swerve_at"] = -1.0  # age the swerve began
		"boomerang":
			t["m"] = m
			t["speed"] = T.BOOM_SPEED * m
			t["rot"] = 0.0
			_boomerang_from(t, _wall_point(t, 30.0, T.BOOM_UP_MIN), "throw")
		"bowl":
			_place_bowl(t, m)
		"monkey":
			t["emitter"] = _wall_point(t, -T.MONKEY_INSET, T.MONKEY_UP_MIN, T.MONKEY_TOP_PAD)
			t["pos"] = t["emitter"]
			t["vel"] = Vector2.ZERO
			t["act"] = "pop"  # pop -> throw -> duck
			t["act_t"] = 0.0
			t["m"] = m
		"balloon":
			t["col"] = "balloon" if rng.randf() < 0.5 else "balloon2"
			_lob_in(t, m, T.BALLOON_SPEED, T.BALLOON_T_MIN, T.BALLOON_T_MAX, T.BALLOON_GRAVITY)
		"swarm":
			# An invisible leader the six bees fly round. It heads for a waypoint halfway in but BEE_TURN round from
			# straight, then turns for him: the swarm arrives from a different angle than it set off. The bees only
			# know a small shared "flock" ({pos, vel, stung}) that the leader moves: no links back to the leader, so no
			# reference cycle to leak. The leader itself is "spent": it never holds up the mix, its bees do.
			var turn := T.BEE_TURN if rng.randf() < 0.5 else -T.BEE_TURN
			if angle + turn > -T.SPAWN_EDGE_ANGLE or angle + turn < -PI + T.SPAWN_EDGE_ANGLE:
				turn = -turn
			t["state"] = "spent"
			t["way"] = _center + Vector2.from_angle(angle + turn) * dist * 0.5
			t["speed"] = T.BEE_SPEED * m * reach
			t["vel"] = ((t["way"] as Vector2) - pos).normalized() * float(t["speed"])
			t["leg"] = 1
			var flock := {"pos": pos, "vel": t["vel"], "stung": false}
			t["flock"] = flock
			var bees: Array[Dictionary] = []
			for i in T.BEE_COUNT:
				bees.append({"kind": "bee", "pos": pos + (BEE_OFFSETS[i] as Vector2), "age": 0.0, "state": "in",
					"r": float(T.THREAT_R["bee"]), "phase": rng.randf() * TAU, "d_prev": dist, "flock": flock,
					"off": BEE_OFFSETS[i], "vel": Vector2.ZERO})
			t["bees"] = bees
		"cloud":
			_place_cloud(t, angle, m)
		"pie":
			t["pos"] = _wall_point(t, 30.0, T.PIE_UP_MIN)  # always lobbed in from a side wall
			t["rot"] = 0.0
			_lob_in(t, m, T.PIE_SPEED, T.PIE_T_MIN, T.PIE_T_MAX, T.PIE_GRAVITY)
	return t


## The archer (D-121) stands off-screen high on the side wall the spawn angle points at; only its bow peeks in.
## Like the grenade, the angle picks the wall and the height (where it meets the wall), kept high and below the HUD.
## Given an exact spot (the smoke test), it shoots from there.
func _place_archer(t: Dictionary, auto: bool, m: float) -> void:
	var pos: Vector2 = t["pos"]
	var side := signf(pos.x - _center.x)
	if side == 0.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	if auto:
		var x := _rect.end.x - 14.0 if side > 0.0 else _rect.position.x + 14.0
		var dir := (pos - _center).normalized()
		var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
		var up := INF
		if absf(dir.x) > 0.001:
			up = absf(dir.y / dir.x) * absf(x - _center.x)  # where the spawn angle meets the wall
		pos = Vector2(x, maxf(top, _center.y - maxf(up, T.ARROW_UP_MIN)))
		t["pos"] = pos
	t["emitter"] = pos
	t["side"] = side
	t["vel"] = Vector2.ZERO
	t["tele"] = T.ARROW_TELEGRAPH
	t["shots"] = 0
	t["shot_age"] = 9.0  # time since the last arrow: drives the string's twang and, once spent, the fade-out
	t["m"] = m
	t["aim"] = (_arrow(t, 0)["vel"] as Vector2).angle()  # the bow is drawn pointing along the first arrow's launch


## The cannon peeks out of the side wall the spawn angle points at, like the archer, kept low enough that even the
## top of its ball's high arc stays well below the HUD. Given an exact spot (the smoke test), it fires from there.
func _place_cannon(t: Dictionary, auto: bool, m: float) -> void:
	var pos: Vector2 = t["pos"]
	var side := signf(pos.x - _center.x)
	if side == 0.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	if auto:
		var x := _rect.end.x - 16.0 if side > 0.0 else _rect.position.x + 16.0
		var dir := (pos - _center).normalized()
		var up := T.CANNON_UP_MAX
		if absf(dir.x) > 0.001:
			up = absf(dir.y / dir.x) * absf(x - _center.x)  # where the spawn angle meets the wall
		var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
		pos = Vector2(x, maxf(top, _center.y - clampf(up, T.CANNON_UP_MIN, T.CANNON_UP_MAX)))
		t["pos"] = pos
	t["emitter"] = pos
	t["side"] = side
	t["vel"] = Vector2.ZERO
	t["tele"] = T.CANNON_TELEGRAPH
	t["shot_age"] = 9.0  # time since the BOOM: drives the kick back and the fade-out
	t["m"] = m
	t["g"] = T.CANNON_GRAVITY * m * m
	t["aim"] = _lob(pos, _center, T.CANNON_FLIGHT / m, float(t["g"])).angle()  # the barrel points along the arc


## A snowball's lob from where it is to the soldier. Its time in the air is capped so the top of the arc stays below
## the HUD line: thrown from the top it just drops (a lob up there would leave the screen), from a side it arcs.
func _lob_snow(t: Dictionary, m: float) -> void:
	t["r"] = float(T.THREAT_R["snowball"])
	_lob_in(t, m, T.SNOW_SPEED, T.SNOW_T_MIN, T.SNOW_T_MAX, T.SNOW_GRAVITY)


## A lob from where t is to the soldier (snowballs, balloons, pies): time in the air = distance / speed, kept between
## t_min and t_max (all over the speed multiplier), and capped so the arc never rises above the HUD line. Something
## starting above that line is moved down onto it and pops out of a little puff (t.pop).
func _lob_in(t: Dictionary, m: float, speed: float, t_min: float, t_max: float, gravity: float) -> void:
	var pos: Vector2 = t["pos"]
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
	if pos.y < top:
		pos.y = top  # thrown from up top: it appears below the HUD line, out of a little white puff, not behind it
		t["pos"] = pos
		t["pop"] = true
	var dist := pos.distance_to(_center)
	var g := gravity * m * m
	var room := pos.y - top  # how high it may rise
	var drop := maxf(0.0, _center.y - pos.y)
	var most := (sqrt(2.0 * g * room) + sqrt(2.0 * g * (room + drop))) / g  # the longest flight that rises <= room
	var secs := minf(clampf(dist / (speed * m), t_min / m, t_max / m), most)
	t["d_prev"] = dist
	t["g"] = g
	t["vel"] = _lob(pos, _center, secs, g)


## A spot on the side wall the spawn angle points at (like the archer's), `out` px past the edge (negative: inside),
## as high as the angle meets the wall but at least up_min above the shield centre and below the HUD line (plus
## top_pad for something tall). Sets t.side.
func _wall_point(t: Dictionary, out: float, up_min: float, top_pad: float = 0.0) -> Vector2:
	var pos: Vector2 = t["pos"]
	var side := signf(pos.x - _center.x)
	if absf(pos.x - _center.x) < 1.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	t["side"] = side
	var x := _rect.end.x + out if side > 0.0 else _rect.position.x - out
	var dir := (pos - _center).normalized()
	var up := INF
	if absf(dir.x) > 0.001:
		up = absf(dir.y / dir.x) * absf(x - _center.x)  # where the spawn angle meets the wall
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR + top_pad
	return Vector2(x, maxf(top, _center.y - maxf(up, up_min)))


## (Re)throws a boomerang from `start`: it flies in polar terms round him, swinging BOOM_CURVE round toward overhead
## by the time it reaches the ring. act is "throw" the first time, "return" when it comes back from the other wall.
func _boomerang_from(t: Dictionary, start: Vector2, act: String) -> void:
	var rel := start - _center
	t["pos"] = start
	t["start"] = start
	t["rad0"] = rel.length()
	t["rad"] = rel.length()
	t["d_prev"] = rel.length()
	t["phi0"] = rel.angle()
	t["phi"] = rel.angle()
	t["curve_dir"] = 1.0 if rel.x < 0.0 else -1.0  # from the left its angle grows toward -90, from the right it shrinks
	t["vel"] = -rel.normalized() * float(t["speed"])
	t["act"] = act
	t["act_t"] = 0.0


## The bowling ball starts just off a side edge on the ground strip, like the dog: the spawn angle only picks the side.
func _place_bowl(t: Dictionary, m: float) -> void:
	var side := signf(((t["pos"] as Vector2) - _center).x)
	if absf(((t["pos"] as Vector2) - _center).x) < 1.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	var r: float = t["r"]
	var x := _rect.end.x + r + 16.0 if side > 0.0 else _rect.position.x - r - 16.0  # unseen
	var pos := Vector2(x, _ground_y() - r)
	var reach := clampf((absf(x - _center.x) - T.BOWL_HOP_DIST) / T.BOWL_RUN_REF, 1.0, 1.4)
	t["pos"] = pos
	t["d_prev"] = pos.distance_to(_center)
	t["side"] = side
	t["vel"] = Vector2(-side * T.BOWL_SPEED * m * reach, 0.0)
	t["act"] = "enter"  # enter -> rumble -> roll -> hop; then knock -> away once blocked or after hitting him
	t["act_t"] = 0.0
	t["g"] = T.BOWL_GRAVITY * m * m
	t["rot"] = 0.0


## The lightning cloud strikes from at most CLOUD_SPREAD off straight overhead (the spawn angle, pulled in), from high
## up just below the HUD line. It drifts in level from the side it's on (either side if dead overhead).
func _place_cloud(t: Dictionary, angle: float, m: float) -> void:
	var a := -PI / 2.0 + clampf(angle + PI / 2.0, -T.CLOUD_SPREAD, T.CLOUD_SPREAD)
	var dir := Vector2.from_angle(a)
	var y := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR + T.CLOUD_TOP_PAD
	var stop := _center + dir * ((_center.y - y) / -dir.y)
	stop.x = clampf(stop.x, _rect.position.x + T.CLOUD_HALF_W, _rect.end.x - T.CLOUD_HALF_W)  # all of it in sight
	var side := signf(stop.x - _center.x)
	if absf(stop.x - _center.x) < 1.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	t["pos"] = Vector2(_rect.end.x + 70.0 if side > 0.0 else _rect.position.x - 70.0, y)
	t["emitter"] = stop
	t["side"] = side
	t["vel"] = Vector2(-side * T.CLOUD_DRIFT * m, 0.0)
	t["act"] = "drift"  # drift -> tele -> bolt
	t["act_t"] = 0.0
	t["zig"] = PackedVector2Array()


## The attack dog (D-121) always starts just off a side edge on the ground strip: the spawn angle only picks the side.
func _place_dog(t: Dictionary, m: float) -> void:
	var side := signf(((t["pos"] as Vector2) - _center).x)
	if absf(((t["pos"] as Vector2) - _center).x) < 1.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	var x := _rect.end.x + T.DOG_HALF_W + 16.0 if side > 0.0 else _rect.position.x - T.DOG_HALF_W - 16.0  # unseen
	var pos := Vector2(x, _ground_y() - T.DOG_UP)
	# A longer run in (a wider screen) is run faster, so the warning time is about the same on every screen shape
	var reach := clampf((absf(x - _center.x) - T.DOG_LEAP_DIST) / T.DOG_RUN_REF, 1.0, 1.4)
	t["pos"] = pos
	t["d_prev"] = pos.distance_to(_center)
	t["side"] = side
	t["vel"] = Vector2(-side * T.DOG_SPEED * m * reach, 0.0)
	t["act"] = "enter"  # enter -> bark -> run -> crouch -> leap; then hop -> flee once blocked or after a bite
	t["act_t"] = 0.0
	t["g"] = T.DOG_GRAVITY * m * m
	t["m"] = m
	t["bark_at"] = -1.0  # age when it barked, stopped just inside the edge


## The ninja cat's second spot, a first guess (it's picked for real as it pops up there: _update_cat): CAT_HOP_MIN..MAX
## round from the first (seen from the soldier), staying inside the spawn band, at the screen edge.
func _cat_second_spot(first: float) -> Vector2:
	var lo := -PI + T.SPAWN_EDGE_ANGLE
	var hi := -T.SPAWN_EDGE_ANGLE
	var hop := rng.randf_range(T.CAT_HOP_MIN, T.CAT_HOP_MAX)
	var s := 1.0 if rng.randf() < 0.5 else -1.0
	var a := first + s * hop
	if a < lo or a > hi:
		a = first - s * hop  # no room that way: go round the other way
	return _cat_point(clampf(a, lo, hi))


## A grenade is lobbed from a side wall in a gravity arc: either straight at him, or short so it lands on the ground
## outside the shield ring, bounces once and hops in (the hop is worked out when it lands: _bounce_grenade).
## When spawn() chose the spot (auto), it's moved onto the side wall: a grenade dropped from the top would just be a
## slow missile. Given an exact spot (the smoke test), it's thrown from there.
func _throw_grenade(t: Dictionary, auto: bool, m: float) -> void:
	var pos: Vector2 = t["pos"]
	var side := signf(pos.x - _center.x)
	if side == 0.0:
		side = 1.0 if rng.randf() < 0.5 else -1.0
	if auto:
		var x := _rect.end.x + 30.0 if side > 0.0 else _rect.position.x - 30.0
		var dir := (pos - _center).normalized()
		var up := T.GRENADE_UP_MAX
		if absf(dir.x) > 0.001:
			up = absf(dir.y / dir.x) * absf(x - _center.x)  # where the spawn angle meets the wall
		pos = Vector2(x, _center.y - clampf(up, T.GRENADE_UP_MIN, T.GRENADE_UP_MAX))
		t["pos"] = pos
		t["d_prev"] = pos.distance_to(_center)
	var g := T.GRENADE_GRAVITY * m * m
	t["g"] = g
	t["m"] = m
	t["bounced"] = false
	t["spin"] = -side  # tumbles the way it's thrown (drawing only)
	var target := _center
	var wide := absf(pos.x - _center.x)
	if wide > T.GRENADE_SHORT_MAX + 80.0 and rng.randf() < T.GRENADE_SHORT_CHANCE:
		var land := rng.randf_range(T.GRENADE_SHORT_MIN, T.GRENADE_SHORT_MAX)
		target = Vector2(_center.x + side * land, _ground_y() - float(t["r"]))
		t["land_x"] = target.x  # a short lob shows a shadow where it will land (drawing only)
	var flight := clampf(wide / (T.GRENADE_VX * m), T.GRENADE_T_MIN / m, T.GRENADE_T_MAX / m)
	t["flight"] = flight
	t["vel"] = _lob(pos, target, flight, g)


func _pick_kind() -> String:
	if wave <= 1:
		return "missile"
	var table: Dictionary = {}
	for w: int in T.WEIGHTS:
		if w <= wave:
			table = T.WEIGHTS[w]  # the keys are in ascending order, so the last match is the right table
	var total := 0
	for k: String in table:
		total += int(table[k])
	var roll := rng.randi_range(1, total)
	for k: String in table:
		roll -= int(table[k])
		if roll <= 0:
			return k
	return "missile"


func _rejag(t: Dictionary) -> void:
	# New random kinks for the Tesla bolt's zig-zag: it crackles instead of sliding
	var j := PackedFloat32Array()
	for i in 6:
		j.append(rng.randf_range(-11.0, 11.0))
	t["jag"] = j
	t["jag_t"] = 0.05


# ---------------------------------------------------------------- moving and colliding
## A bounced grenade's hop at him: of the hop times allowed (long enough to react to), the one whose launch speed is
## closest to the speed it kept, so it looks like a real bounce and always lands on him.
func _hop(pos: Vector2, speed: float, m: float, g: float) -> Vector2:
	var best := Vector2.ZERO
	var best_err := INF
	for i in 9:
		var secs := lerpf(T.GRENADE_HOP_T_MIN, T.GRENADE_HOP_T_MAX, i / 8.0) / m
		var v := _lob(pos, _center, secs, g)
		var err := absf(v.length() - speed)
		if err < best_err:
			best = v
			best_err = err
	return best


func _bullet(gun: Dictionary) -> Dictionary:
	var em: Vector2 = gun["emitter"]
	var dir := (_center - em).normalized()
	var muzzle := em + dir * 30.0
	var dist := muzzle.distance_to(_center)
	var reach := clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4)
	return {"kind": "bullet", "pos": muzzle, "age": 0.0, "state": "in", "r": float(T.THREAT_R["bullet"]),
		"phase": 0.0, "d_prev": dist, "vel": dir * T.BULLET_SPEED * float(gun["m"]) * reach,
		"boss": gun.get("boss", false)}


# ---------------------------------------------------------------- the animal wave (D-121, D-122)
## One arrow of a volley: lobbed from the bow at the soldier. The i-th one hangs ARROW_FAN longer in the air, so the
## volley fans out a little but crosses the shield ring at nearly the same angle: one held shield blocks them all.
func _arrow(bow: Dictionary, i: int) -> Dictionary:
	var fire: bool = bow.get("fire", false)
	var m: float = float(bow["m"]) * (T.FIRE_ARROW_SPEED if fire else 1.0)  # fire: the same arc, played quicker
	var start: Vector2 = (bow["emitter"] as Vector2) + Vector2(-float(bow["side"]) * 14.0, 0.0)
	var g := T.ARROW_GRAVITY * m * m
	var secs := clampf(absf(_center.x - start.x) / (T.ARROW_VX * m), T.ARROW_T_MIN / m, T.ARROW_T_MAX / m)
	secs *= 1.0 + T.ARROW_FAN * i
	return {"kind": "arrow", "pos": start, "age": 0.0, "state": "in", "r": float(T.THREAT_R["arrow"]),
		"phase": rng.randf() * TAU, "d_prev": start.distance_to(_center), "vel": _lob(start, _center, secs, g), "g": g,
		"spin": 0.0, "fire": fire, "points": T.FIRE_ARROW_POINTS if fire else 1}


## A leap's launch velocity (the dog's, the bowling ball's hop): an arc from `from` that passes through the crossing
## point (on the shield ring of a thing of radius r, cross_ang above the horizon on its side) and comes down on the soldier. Sideways it moves at a steady w, so
## it reaches the crossing point at a = to_cross / w and him at b = to_him / w. Asking the gravity arc
## y(t) = rel.y + vy * t + g t^2 / 2 to hit both points gives two equations; taking vy out of them leaves
## w^2 = g (to_cross - to_him) / 2 / ((cross.y - rel.y) / to_cross + rel.y / to_him), then vy from y(b) = 0.
func _leap(from: Vector2, side: float, g: float, r: float, cross_ang: float) -> Vector2:
	var ring := T.SHIELD_RADIUS + r
	var cross := Vector2(side * cos(cross_ang), -sin(cross_ang)) * ring  # from the shield centre
	var rel := from - _center
	var to_him := absf(rel.x)
	var to_cross := to_him - absf(cross.x)
	var denom := (cross.y - rel.y) / to_cross + rel.y / to_him if to_cross > 1.0 else 0.0
	if denom >= 0.0:
		return _lob(from, _center, 0.6, g)  # never with the tuned numbers: just jump at him
	var w := sqrt(0.5 * g * (to_cross - to_him) / denom)
	var secs := to_him / w
	return Vector2(-side * w, (-rel.y - 0.5 * g * secs * secs) / secs)


## The spot a ninja cat sits at in direction `a` from the shield centre: inside the edge, below the HUD.
func _cat_point(a: float) -> Vector2:
	var dir := Vector2.from_angle(a)
	return _center + dir * _edge_dist(dir, T.CAT_INSET, T.CAT_TOP_PAD)


func _shuriken(cat: Dictionary, k: int) -> Dictionary:
	var em: Vector2 = cat["emitter"]
	var dir := (_center - em).normalized()
	var start := em + dir * (24.0 - absf(k) * T.SHURIKEN_FAN_LAG) + dir.orthogonal() * (k * T.SHURIKEN_FAN_GAP)
	var ring := T.SHIELD_RADIUS + float(T.THREAT_R["shuriken"])
	var through := _center + (-dir).rotated(k * T.SHURIKEN_FAN * 0.5) * ring
	var dist := start.distance_to(_center)
	var reach := clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4)
	return {"kind": "shuriken", "pos": start, "age": 0.0, "state": "in", "r": float(T.THREAT_R["shuriken"]),
		"phase": 0.0, "d_prev": dist,
		"vel": (through - start).normalized() * T.SHURIKEN_SPEED * float(cat["m"]) * reach}


# ---------------------------------------------------------------- the heavy wave: cannon, snowballs, rocks
## One rock: trickles dust for ROCK_WARN just below the HUD line (the warning), up to ROCK_SPREAD either side of the
## soldier, then breaks loose and falls under gravity onto him, drifting in. The first of a fall is always big (so
## every fall can show a crack).
func _rock(fall: Dictionary, i: int) -> Dictionary:
	var m: float = fall["m"]
	var big := i == 0 or rng.randf() >= T.ROCK_SMALL_CHANCE
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
	var start := Vector2(_center.x + rng.randf_range(-T.ROCK_SPREAD, T.ROCK_SPREAD), top)
	var g := T.ROCK_GRAVITY * m * m
	var vy := T.ROCK_VY0 * m
	var secs := (-vy + sqrt(vy * vy + 2.0 * g * (_center.y - start.y))) / g  # time to fall to his shoulders
	return {"kind": "rock", "pos": start, "age": 0.0, "state": "in", "phase": 0.0, "big": big,
		"r": float(T.THREAT_R["rock"]) if big else T.ROCK_SMALL_R, "d_prev": start.distance_to(_center), "g": g,
		"vel": Vector2((_center.x - start.x) / secs, vy), "rot": rng.randf() * TAU,
		"spin": rng.randf_range(-T.ROCK_SPIN, T.ROCK_SPIN), "wait": T.ROCK_WARN}


# ---------------------------------------------------------------- round A (D-124)
## A coconut lobbed from the monkey's raised paw at the soldier, timed like an arrow of a volley: the second hangs
## COCONUT_FAN longer, so the pair crosses the ring within a few degrees (one held shield blocks both).
func _coconut(monkey: Dictionary, i: int) -> Dictionary:
	var m: float = monkey["m"]
	var start: Vector2 = (monkey["emitter"] as Vector2) + Vector2(-float(monkey["side"]) * 13.0, -46.0) * T.MONKEY_SCALE
	# (that's where its raised paw holds the coconut: see _draw_monkey)
	var g := T.COCONUT_GRAVITY * m * m
	var secs := clampf(absf(_center.x - start.x) / (T.COCONUT_VX * m), T.COCONUT_T_MIN / m, T.COCONUT_T_MAX / m)
	secs *= 1.0 + T.COCONUT_FAN * i
	return {"kind": "coconut", "pos": start, "age": 0.0, "state": "in", "r": float(T.THREAT_R["coconut"]),
		"phase": 0.0, "d_prev": start.distance_to(_center), "vel": _lob(start, _center, secs, g), "g": g,
		"rot": 0.0, "spin": -float(monkey["side"]) * 6.0}


## A zig-zag of 7 points from a to b, kinked sideways at random: the bolt and its preview (built once per cloud).
func _zigzag(a: Vector2, b: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var side := (b - a).normalized().orthogonal()
	for i in 7:
		var k := i / 6.0
		var kink := 0.0 if i == 0 or i == 6 else rng.randf_range(-16.0, 16.0)
		pts.append(a.lerp(b, k) + side * kink)
	return pts
