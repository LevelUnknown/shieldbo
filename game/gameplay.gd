extends Node2D
## ============================================================================================================
## SHIELDBO: one soldier on a jungle ridge, one energy shield. Drag to turn the shield and block what flies in:
## missiles, accelerating rockets, telegraphed lasers, weaving Tesla bolts, then (D-114) bouncing grenades,
## machine-gun bursts and homing missiles that sneak round the shield. A clean block sends the threat back and
## scores; three hits and the soldier is down. Supply crates (D-115) parachute in to heal him: don't block those.
##
## The contract with main.gd (keep these and the rest just works):
##   signal score_changed(score)   -> the HUD shows it
##   signal finished(result)       -> the game over card: {"score", "stats", "can_continue"}
##   func start()                  -> a new game (a restart makes a fresh copy of this scene)
##   func continue_game()          -> after "Continue" on the game over card
## The shell plays game_over / new_best / pause; this script only plays score (block), miss (hit), click (wave).
##
## Scene shape (built in code):  Gameplay
##                                 ├─ world    (shakes on a hit; input is read on the root so aim never jitters)
##                                 │   ├─ soldier (ground + soldier, drawn once)
##                                 │   ├─ shield  (drawn once, turned by rotation)
##                                 │   └─ fx      (threats, beams, sparks: redrawn every frame, at most ~15)
##                                 └─ overlay  (HP pips, the onboarding hand, the wave banner: never shakes)
## ============================================================================================================

signal score_changed(score: int)
signal finished(result: Dictionary)

const UI = preload("res://core/ui.gd")
const T = preload("res://game/tuning.gd")
const AIM_KEYS: Array[Key] = [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_A, KEY_D, KEY_W]
const Soldier = preload("res://game/soldier.gd")
const Shield = preload("res://game/shield.gd")
# Shapes for the new threats, built once here instead of as fresh arrays every frame
const NADE_OUTLINE := [Rect2(-11, -13, 22, 28), Rect2(-14, -9, 28, 20), Rect2(-7, -20, 14, 9), Rect2(2, -18, 9, 17)]
const CRATE_DOME := [Rect2(-14, -16, 28, 6), Rect2(-26, -10, 52, 8), Rect2(-32, -2, 64, 10)]
const CRATE_HEM := [-32.0, -10.0, 12.0]  # x of each scallop under the canopy
const CRATE_CORDS := [Vector2(-30, -12), Vector2(0, 0), Vector2(30, 12)]  # canopy x -> box x for each cord
const CRATE_FRAME := [Rect2(-22, 26, 44, 4), Rect2(-22, 66, 44, 4), Rect2(-22, 26, 4, 44), Rect2(18, 26, 4, 44)]
const NEVER_CLEARED := ["laser", "burst", "crate"]  # take_hit never sweeps these away (see take_hit)

# ---------------------------------------------------------------- state (public: the smoke test reads these)
var score := 0
var hp := T.MAX_HP
var running := false
var continued := false
var blocked := 0
var streak := 0
var best_streak := 0
var wave := 1
var hint_alpha := 1.0  # the onboarding hand: 1 until the first block, then fades out
var threats: Array[Dictionary] = []
var auto_spawn := true  # test hook (D-108): the smoke test turns waves and crates off so only its own threats fly

var aim := -PI / 2.0  # straight up
var aim_target := -PI / 2.0
var invuln := 0.0

var world := Node2D.new()
var soldier: Soldier = Soldier.new()
var shield: Shield = Shield.new()
var fx := Node2D.new()
var overlay := Node2D.new()

var _rect := Rect2(0, 0, 720, 1280)
var _center := Vector2(360, 1070)  # the shield's centre = the soldier's shoulders
var _spawn_in := 0.6
var _wave_time := 0.0
var _break_left := 0.0
var _banner := {}  # {text, sub, sub_col, age} while a "WAVE N" banner is showing
var _intro := ""  # D-116: the kind this wave unlocked, waiting to make its entrance alone
var _intro_alone := false  # ...and it's in the air now: the normal mix waits until it's dealt with
var _crate_in := 30.0  # seconds until the next supply crate (counts down only while he's hurt)
var _sparks: Array[Dictionary] = []  # little bursts: {pos, age, col, ang}
var _pops: Array[Dictionary] = []  # floating "+1" text from crates: {pos, age, text, col, cross}
var _born: Array[Dictionary] = []  # bullets fired this frame, added after the threat loop (reused, never reallocated)
var _rings: Array[Dictionary] = []  # the red flash ring on a hit: {age}
var _shake := 0.0
var _hint_t := 0.0
var _clock := 0.0  # for flicker and pulses
var _safe_top := 0.0  # UI.safe_top() asks the OS: cached on layout, not called every frame
var _dragged := false  # the player has really touched / dragged (hover alone doesn't count for the hint)
var _touch := -1  # the finger we follow; a second finger is ignored until this one lifts
var _onboard_side := 1.0  # onboarding missiles alternate left / right
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	# main.gd is PROCESS_MODE_ALWAYS (so Esc works while paused) and we'd inherit it: opt back in to pausing
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.add_child(soldier)
	world.add_child(shield)
	world.add_child(fx)
	add_child(overlay)
	fx.draw.connect(_draw_fx)
	overlay.draw.connect(_draw_overlay)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	# stretch "expand": the visible area can be wider or taller than 720x1280, so place everything from it
	_rect = get_viewport().get_visible_rect()
	var ground_y := _rect.end.y - T.GROUND_H
	_center = Vector2(_rect.get_center().x, ground_y - T.SHIELD_CENTER_UP)
	_safe_top = UI.safe_top()
	soldier.layout(_rect, ground_y)
	shield.position = _center


# ---------------------------------------------------------------- the contract
func start() -> void:
	rng.randomize()
	_crate_in = rng.randf_range(T.CRATE_EVERY_MIN, T.CRATE_EVERY_MAX)
	running = true


func continue_game() -> void:
	continued = true
	hp = 1
	clear_threats()
	soldier.reset()
	shield.modulate = Color.WHITE
	invuln = T.CONTINUE_GRACE
	# The grace must hold every spawn path, not just the normal mix: an intro or a crate would otherwise drop in at
	# once. From wave 2 the wave break does that (onboarding has no break, so it waits on _spawn_in instead). A kind
	# that hadn't made its solo entrance yet (_intro) still gets it, after the grace.
	_spawn_in = T.CONTINUE_GRACE if wave == 1 else 0.0
	_break_left = maxf(_break_left, T.CONTINUE_GRACE)
	_intro_alone = false
	running = true


# ---------------------------------------------------------------- test hooks (D-108)
func shield_center() -> Vector2:
	return _center


func aim_at(pos: Vector2) -> void:
	# Point the shield at pos right now, skipping the smoothing (the test needs it exact)
	aim_target = _clamp_aim((pos - _center).angle())
	aim = aim_target
	shield.rotation = aim
	_dragged = true


func clear_threats() -> void:
	threats.clear()


# ---------------------------------------------------------------- input
func _unhandled_input(e: InputEvent) -> void:
	if not running:
		return
	# Touch and mouse both just set where the finger is. Touch also arrives as an emulated mouse event, which is
	# harmless: setting the same target twice changes nothing.
	var at := Vector2.INF
	var real := true  # a press or drag, not a hovering mouse
	if e is InputEventScreenTouch:
		var st := e as InputEventScreenTouch
		if st.pressed and _touch == -1:
			_touch = st.index
			at = st.position
		elif not st.pressed and st.index == _touch:
			_touch = -1
	elif e is InputEventScreenDrag:
		if (e as InputEventScreenDrag).index == _touch:
			at = e.position
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		at = e.position
	elif e is InputEventMouseMotion:
		at = e.position
		real = (e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0
	if at == Vector2.INF:
		return
	at = get_canvas_transform().affine_inverse() * at
	if at.distance_to(_center) < T.AIM_DEADZONE:
		return
	if real:
		_dragged = true
	if at.y > _center.y - 40.0:
		# A finger down by the soldier or on the ground: angles there flip wildly, so use left-right position
		# across the screen instead (left edge = shield flat left, right edge = flat right)
		var k := clampf((at.x - _rect.position.x) / _rect.size.x, 0.0, 1.0)
		aim_target = lerpf(-PI - T.AIM_CLAMP_PAD, T.AIM_CLAMP_PAD, k)
	else:
		aim_target = _clamp_aim((at - _center).angle())


func _keyboard_aim(dt: float) -> void:
	# Keys are polled each frame so a held key turns the shield smoothly (key-repeat events would stutter).
	# Physical keys: WASD stays in the same place on AZERTY and other layouts. Left/A turns toward flat-left,
	# Right/D toward flat-right, Up/W points straight up.
	var dir := 0.0
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		dir -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		dir += 1.0
	if dir != 0.0:
		# Turn from where the shield really is if it is still catching up with a mouse swing, so a key press never
		# makes it jump; while a key is held the shield trails by about speed / sharpness, so allow twice that.
		var from := aim_target if absf(aim_target - aim) < 2.0 * T.KEY_TURN_SPEED / T.AIM_SHARPNESS else aim
		# Keys stop at the spawn band: nothing ever comes from flatter than that, so going further only costs time
		aim_target = clampf(from + dir * T.KEY_TURN_SPEED * dt, -PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)
		_dragged = true
	elif Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		aim_target = -PI / 2.0
		_dragged = true


func _notification(what: int) -> void:
	# In a browser, switching tab or clicking outside the game loses the key-up, so a held arrow would stay "down"
	# and pin the shield to one side. Release the aiming keys whenever the window loses focus.
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for k: Key in AIM_KEYS:
			if Input.is_physical_key_pressed(k):
				var up := InputEventKey.new()
				up.physical_keycode = k
				up.keycode = k
				up.pressed = false
				Input.parse_input_event(up)


func _clamp_aim(a: float) -> float:
	# Keep the shield in the upper half (plus a little below the horizon). A touch below-left gives an angle near
	# +PI; shift it to near -PI so the allowed range is one continuous stretch from -PI-pad to +pad.
	if a > PI / 2.0:
		a -= TAU
	return clampf(a, -PI - T.AIM_CLAMP_PAD, T.AIM_CLAMP_PAD)


# ---------------------------------------------------------------- the loop
func _process(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)  # a hitch never teleports a missile through the shield
	_clock += delta
	if running:
		_keyboard_aim(dt)
	# Plain lerp, not lerp_angle: the allowed range is wider than PI, and lerp_angle would take the "short way"
	# round through the ground when swinging from far left to far right.
	aim = lerpf(aim, aim_target, 1.0 - exp(-T.AIM_SHARPNESS * dt))
	shield.rotation = aim
	_age_effects(dt)
	if running:
		_update_waves(dt)
		_update_threats(dt)
		if invuln > 0.0:
			invuln -= dt
			# Blink at 12 Hz while nothing can hurt him
			soldier.body.visible = invuln <= 0.0 or int(invuln * 24.0) % 2 == 0
	fx.queue_redraw()
	overlay.queue_redraw()


func _age_effects(dt: float) -> void:
	# Effects keep going after the soldier falls, so the last moment plays out under the game over card
	for s in _sparks:
		s["age"] += dt
	_sparks = _sparks.filter(func(s: Dictionary) -> bool: return s["age"] < 0.3)
	for r in _rings:
		r["age"] += dt
	_rings = _rings.filter(func(r: Dictionary) -> bool: return r["age"] < 0.4)
	if not _pops.is_empty():
		for p in _pops:
			p["age"] += dt
		_pops = _pops.filter(func(p: Dictionary) -> bool: return p["age"] < 0.8)
	_hint_t += dt
	if _dragged and blocked > 0 and hint_alpha > 0.0:
		hint_alpha = maxf(0.0, hint_alpha - dt / 0.3)
	if not _banner.is_empty():
		_banner["age"] += dt
		if _banner["age"] >= T.WAVE_BREAK:
			_banner = {}
	if _shake > 0.0:
		_shake -= dt
		var k := maxf(_shake, 0.0) / T.SHAKE_TIME
		world.position = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * T.SHAKE_PX * k
	else:
		world.position = Vector2.ZERO


func _update_waves(dt: float) -> void:
	if not auto_spawn:
		return
	_update_crate(dt)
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
	_wave_time += dt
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
			_spawn_in = maxf(T.SPAWN_MIN, T.SPAWN_BASE * pow(T.SPAWN_DECAY, wave - 2))
			if _alive_in() < mini(T.MAX_ALIVE_CAP, T.MAX_ALIVE_BASE + wave):
				spawn()
	if _wave_time >= T.WAVE_LENGTH:
		_next_wave()


## Supply crates (D-115): from wave 3, only while he's hurt, one at a time, every 25-35 s of being hurt (the clock
## stops during wave breaks and intros).
func _update_crate(dt: float) -> void:
	if wave < T.CRATE_FROM_WAVE or hp >= T.MAX_HP:
		return
	if _break_left > 0.0 or _intro != "" or _intro_alone:
		return  # never during the banner breather or a new kind's solo entrance: one new thing at a time
	for t in threats:
		if t["kind"] == "crate":
			return
	_crate_in -= dt
	if _crate_in <= 0.0:
		spawn("crate", -PI / 2.0 + rng.randf_range(-T.CRATE_SPREAD, T.CRATE_SPREAD))
		_crate_in = rng.randf_range(T.CRATE_EVERY_MIN, T.CRATE_EVERY_MAX)


func _next_wave() -> void:
	wave += 1
	_wave_time = 0.0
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


func _speed_mult() -> float:
	return minf(T.SPEED_CAP, 1.0 + T.SPEED_STEP * maxf(0.0, wave - 2))


# ---------------------------------------------------------------- spawning
## Make a threat. kind "" = pick by this wave's weights. angle (from the shield centre, upper half) NAN = random.
## dist < 0 = just off the edge of the screen. Returns the new threat.
func spawn(kind: String = "", angle: float = NAN, dist: float = -1.0) -> Dictionary:
	if kind == "":
		kind = _pick_kind()
	if is_nan(angle):
		angle = rng.randf_range(-PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)
	var dir := Vector2.from_angle(angle)
	var auto := dist < 0.0
	if auto:
		# Lasers and gunners sit just inside the screen so they can be seen (the bigger gunner a little further in);
		# everything else starts just outside
		var inset := -30.0 if kind == "laser" else (-44.0 if kind == "burst" else 40.0)
		var box := _rect.grow(inset)
		if kind == "laser" or kind == "burst":
			# ...but never up under the notch, the score or the pause button, where they'd be hidden
			var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
			box = Rect2(box.position.x, top, box.size.x, box.end.y - top)
		dist = _ray_to_edge(dir, box)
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
	threats.append(t)
	return t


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


## The launch velocity that carries a thrown thing from `from` to `to` in `secs` under gravity g.
func _lob(from: Vector2, to: Vector2, secs: float, g: float) -> Vector2:
	return Vector2((to.x - from.x) / secs, (to.y - from.y) / secs - 0.5 * g * secs)


func _ground_y() -> float:
	return _center.y + T.SHIELD_CENTER_UP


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


func _ray_to_edge(dir: Vector2, box: Rect2) -> float:
	# How far from the shield centre along dir until we leave box
	var t := INF
	if dir.x > 0.001:
		t = minf(t, (box.end.x - _center.x) / dir.x)
	elif dir.x < -0.001:
		t = minf(t, (box.position.x - _center.x) / dir.x)
	if dir.y < -0.001:
		t = minf(t, (box.position.y - _center.y) / dir.y)
	elif dir.y > 0.001:
		t = minf(t, (box.end.y - _center.y) / dir.y)
	return t if t < INF else 600.0


func _rejag(t: Dictionary) -> void:
	# New random kinks for the Tesla bolt's zig-zag: it crackles instead of sliding
	var j := PackedFloat32Array()
	for i in 6:
		j.append(rng.randf_range(-11.0, 11.0))
	t["jag"] = j
	t["jag_t"] = 0.05


# ---------------------------------------------------------------- moving and colliding
func _update_threats(dt: float) -> void:
	var gone: Array[Dictionary] = []
	for t in threats:
		if not running:
			break  # the last hit ended the game: _die() already cleared everything
		if t.get("dead", false):
			gone.append(t)  # swept away by a hit this frame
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
		if kind == "rocket":
			var sp := minf(float(t["max"]), float(t["speed"]) + T.ROCKET_ACCEL * dt)
			t["speed"] = sp
			if t["state"] == "in":
				t["vel"] = (t["vel"] as Vector2).normalized() * sp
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
			# Deflected: harmless, just fly off and vanish past the edge (a grenade blows up in the air first)
			if kind == "grenade" and (float(t["age"]) - float(t["out_at"]) >= T.GRENADE_OUT_FUSE \
					or pos.y >= _ground_y()):
				_blast(pos)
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
			if crossing and absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC - T.CRATE_COVER_TRIM:
				if t["teach"]:
					_crate_shimmer(t, _center + (pos - _center).normalized() * T.SHIELD_RADIUS)
				else:
					_crate_burst(pos)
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
		threats.erase(t)  # harmless after _die(): the list is already empty
	if running:
		threats.append_array(_born)
	_born.clear()


func _shield_covers(angle: float) -> bool:
	return absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC + T.BLOCK_GRACE


func _deflect(t: Dictionary) -> void:
	var n := ((t["pos"] as Vector2) - _center).normalized()
	var v: Vector2 = (t["vel"] as Vector2).bounce(n) * T.DEFLECT_SPEED_MULT
	if t["kind"] == "grenade":
		# Flung well clear (it falls only gently from now on) rather than dropped back on his head
		v = v.normalized() * maxf(v.length(), T.GRENADE_DEFLECT_MIN)
		t["out_at"] = t["age"]
	t["vel"] = v
	t["state"] = "out"
	var at := _center + n * (T.SHIELD_RADIUS + float(t["r"]) + 1.0)
	t["pos"] = at
	if t["kind"] == "tesla":
		t["core"] = at  # carry on from where it bounced, still wiggling
		t["phase"] = -TAU * T.TESLA_FREQ * float(t["age"])
	_on_block(_center + n * T.SHIELD_RADIUS, 1)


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
	var to_go := angle_difference(phi, _homing_gap(phi, float(t["side"])))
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
	# Of the hop times we allow (long enough to react to), take the one whose launch speed is closest to the
	# speed it kept: it looks like a real bounce and always lands on him
	var m: float = t["m"]
	var best := Vector2.ZERO
	var best_err := INF
	for i in 9:
		var secs := lerpf(T.GRENADE_HOP_T_MIN, T.GRENADE_HOP_T_MAX, i / 8.0) / m
		var v := _lob(pos, _center, secs, float(t["g"]))
		var err := absf(v.length() - speed)
		if err < best_err:
			best = v
			best_err = err
	t["vel"] = best
	for i in 4:  # a puff of dirt
		var a := -PI / 2.0 + (i - 1.5) * 0.5
		_sparks.append({"pos": pos + Vector2(0, 10), "age": 0.0, "col": Config.color("muted"), "ang": a})
	return false


## A grenade going off harmlessly (blocked, or fizzled): a ring of fire-coloured sparks.
func _blast(at: Vector2) -> void:
	for i in 10:
		var col := Config.color("fire") if i % 2 == 0 else Config.color("bad")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)})


## The machine gunner (D-114): a muzzle glint for BURST_TELEGRAPH, then BURST_SHOTS bullets BURST_GAP apart down
## one line; each bullet is its own threat and blocks or hits on its own. Then it fades away. New bullets go into
## `_born`, not straight into the threat list the caller is looping over. Returns true when it's finished.
func _update_burst(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t["state"] == "spent":
		return t["shot_age"] >= T.BURST_FADE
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


func _bullet(gun: Dictionary) -> Dictionary:
	var em: Vector2 = gun["emitter"]
	var dir := (_center - em).normalized()
	var muzzle := em + dir * 30.0
	var dist := muzzle.distance_to(_center)
	var reach := clampf(dist / T.ARRIVAL_REF_DIST, 1.0, 1.4)
	return {"kind": "bullet", "pos": muzzle, "age": 0.0, "state": "in", "r": float(T.THREAT_R["bullet"]),
		"phase": 0.0, "d_prev": dist, "vel": dir * T.BULLET_SPEED * float(gun["m"]) * reach}


func _crate_heal(t: Dictionary) -> void:
	if not running:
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


## The teaching crate meets the shield: it shimmers through instead of bursting.
func _crate_shimmer(t: Dictionary, at: Vector2) -> void:
	t["shimmer"] = t["age"]
	for i in 6:
		var col := Config.color("shield") if i % 2 == 0 else Config.color("text")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": -PI / 2.0 + (i - 2.5) * 0.45})


func _crate_burst(at: Vector2) -> void:
	# Blocked a friend: it bursts and is lost. No HP lost and the streak stands; losing the heal is the cost, shown
	# by its own dull pop (not the hit sound: nothing hurt him) and a greyed, crossed-out "+1" where it burst.
	Audio.sfx("click", 0.6)
	_pops.append({"pos": at, "age": 0.0, "text": "+1", "col": Config.color("muted"), "cross": true})
	for i in 8:
		var col := Config.color("text") if i % 2 == 0 else Config.color("soldier")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": TAU * i / 8.0 + rng.randf_range(-0.2, 0.2)})


## Returns true when the laser is finished and should be removed.
func _update_laser(t: Dictionary, dt: float) -> bool:
	if t["state"] == "in":
		if t["age"] < t["tele"]:
			return false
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
		else:
			t["blocked"] = false
			t["hit_at"] = _center
			_threat_hit()
		return false
	t["beam_age"] += dt
	return t["beam_age"] >= T.LASER_BEAM_TIME


func _on_block(at: Vector2, base: int) -> void:
	if not running:
		return
	blocked += 1
	streak += 1
	best_streak = maxi(best_streak, streak)
	score += base + floori(float(streak) / T.STREAK_STEP)
	score_changed.emit(score)
	Audio.sfx("score", 1.0 + minf(streak, 10) * 0.03)
	Audio.vibrate(15)
	shield.flash()
	for i in 8:
		var col := Config.color("fire") if i % 2 == 0 else Config.color("shield")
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
	# Emitters (lasers, gunners) are never near him, and a supply crate is a friend: it's never swept away (D-115).
	for t in threats:
		if not (t["kind"] in NEVER_CLEARED) and t["state"] == "in" \
				and (t["pos"] as Vector2).distance_to(_center) <= T.HIT_CLEAR_RADIUS:
			t["dead"] = true
	if hp <= 0:
		_die()


func _die() -> void:
	running = false
	invuln = 0.0
	soldier.body.visible = true
	soldier.fall()
	shield.create_tween().tween_property(shield, "modulate:a", 0.0, 0.3)
	# Everything still in the air pops, so the game over card sits over a calm scene
	for t in threats:
		var p: Vector2 = t["pos"]
		_sparks.append({"pos": p, "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
	threats.clear()
	finished.emit({
		"score": score,
		"stats": {"Blocked": blocked, "Best streak": best_streak, "Wave": wave},
		"can_continue": not continued,
	})


# ---------------------------------------------------------------- drawing: threats and effects (fx node)
func _draw_fx() -> void:
	for t in threats:
		match t["kind"]:
			"missile":
				_draw_missile(t)
			"rocket":
				_draw_rocket(t)
			"tesla":
				_draw_tesla(t)
			"laser":
				_draw_laser(t)
			"grenade":
				_draw_grenade(t)
			"burst":
				_draw_gunner(t)
			"bullet":
				_draw_bullet(t)
			"homing":
				_draw_homing(t)
			"crate":
				_draw_crate(t)
	for s in _sparks:
		var k: float = s["age"] / 0.3
		var dir := Vector2.from_angle(s["ang"])
		var p: Vector2 = s["pos"]
		fx.draw_line(p + dir * (6.0 + 30.0 * k), p + dir * (14.0 + 46.0 * k), Color(s["col"], 1.0 - k), 5.0)
	for r in _rings:
		var k: float = r["age"] / 0.4
		var c := _center + Vector2(0, 14)
		fx.draw_arc(c, 40.0 + 60.0 * k, 0, TAU, 40, Color(Config.color("bad"), 1.0 - k), 10.0 * (1.0 - k) + 2.0)
	if not _pops.is_empty():
		var font := UI.font(true)
		if font == null:
			font = ThemeDB.fallback_font
		for p in _pops:
			# Rises and fades: "+1" over his head when a crate heals him
			var k: float = p["age"] / 0.8
			var at: Vector2 = p["pos"] + Vector2(-100, -50.0 * k)
			var a := 1.0 if k < 0.5 else 1.0 - (k - 0.5) / 0.5
			fx.draw_string(font, at + Vector2(3, 3), p["text"], HORIZONTAL_ALIGNMENT_CENTER, 200, 52, Color(0, 0, 0, 0.8 * a))
			fx.draw_string(font, at, p["text"], HORIZONTAL_ALIGNMENT_CENTER, 200, 52, Color(p["col"], a))
			if p.get("cross", false):
				# A heal that was lost: struck through
				var mid := at + Vector2(100, -18)
				fx.draw_line(mid + Vector2(-34, 10), mid + Vector2(34, -10), Color(0, 0, 0, 0.8 * a), 9.0)
				fx.draw_line(mid + Vector2(-32, 9), mid + Vector2(32, -9), Color(p["col"], a), 5.0)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _flicker(t: Dictionary) -> float:
	# 0..1, changes every 1/20 s: the NES-style flame flicker
	return fposmod(sin(floorf(_clock * 20.0) * 12.9898 + float(t["phase"]) * 78.233) * 43758.5453, 1.0)


func _draw_missile(t: Dictionary) -> void:
	var v: Vector2 = t["vel"]
	fx.draw_set_transform(t["pos"], v.angle(), Vector2(1.3, 1.3))  # the smallest threat: drawn a bit bigger
	var trail := 10.0 + 10.0 * _flicker(t)
	fx.draw_rect(Rect2(-13.0 - trail, -4, trail, 8), Config.color("fire"))
	fx.draw_rect(Rect2(-13.0 - trail * 0.5, -2, trail * 0.5, 4), Color(1, 1, 0.75))
	fx.draw_rect(Rect2(-15, -6, 32, 12), Color(0, 0, 0, 0.85))  # outline
	fx.draw_rect(Rect2(-13, -4, 26, 8), Config.color("missile"))
	fx.draw_rect(Rect2(-13, -8, 6, 16), Config.color("missile").darkened(0.3))  # fins
	fx.draw_rect(Rect2(9, -4, 6, 8), Config.color("bad"))  # warhead
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_rocket(t: Dictionary) -> void:
	var v: Vector2 = t["vel"]
	fx.draw_set_transform(t["pos"], v.angle(), Vector2.ONE)
	var flame := 18.0 + 22.0 * _flicker(t) * clampf(float(t["speed"]) / T.ROCKET_MAX, 0.4, 1.0)
	fx.draw_rect(Rect2(-20.0 - flame, -6, flame, 12), Config.color("fire"))
	fx.draw_rect(Rect2(-20.0 - flame * 0.6, -3, flame * 0.6, 6), Color(1, 1, 0.75))
	fx.draw_rect(Rect2(-23, -10, 46, 20), Color(0, 0, 0, 0.85))
	fx.draw_rect(Rect2(-20, -7, 40, 14), Config.color("rocket"))
	fx.draw_rect(Rect2(-6, -7, 6, 14), Config.color("text"))  # white band
	fx.draw_rect(Rect2(-20, -12, 8, 24), Config.color("rocket").darkened(0.35))  # fins
	fx.draw_rect(Rect2(14, -5, 8, 10), Config.color("missile"))  # nose cone
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tesla(t: Dictionary) -> void:
	var p: Vector2 = t["pos"]
	var v: Vector2 = t["vel"]
	var along := v.normalized()
	var side := along.orthogonal()
	var col := Config.color("tesla")
	fx.draw_circle(p, 22.0, Color(col, 0.22))
	var jag: PackedFloat32Array = t["jag"]
	var pts := PackedVector2Array()
	for i in 6:  # 6 points = 5 jagged segments across the bolt
		pts.append(p + along * lerpf(-26.0, 26.0, i / 5.0) + side * jag[i])
	fx.draw_polyline(pts, Color(col, 0.5), 9.0)
	fx.draw_polyline(pts, col, 4.0)
	fx.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color.WHITE)


func _draw_laser(t: Dictionary) -> void:
	var em: Vector2 = t["emitter"]
	var col := Config.color("laser")
	if t["state"] == "in":
		# The telegraph: a pulsing dashed line showing exactly where the beam will go, and a charging emitter
		if float(t["tele"]) - float(t["age"]) <= 0.2:
			fx.draw_line(em, _center, col, 6.0)  # about to fire: solid, full strength
		else:
			var a := 0.55 + 0.45 * (0.5 + 0.5 * sin(TAU * 10.0 * float(t["age"])))
			fx.draw_dashed_line(em, _center, Color(col, a), 5.0, 14.0)
		var charge := clampf(float(t["age"]) / float(t["tele"]), 0.0, 1.0)
		fx.draw_circle(em, 6.0 + 14.0 * charge, Color(col, 0.25))
	else:
		var k := 1.0 - float(t["beam_age"]) / T.LASER_BEAM_TIME
		var hit: Vector2 = t["hit_at"]
		_beam(em, hit, Color(col, k))
		if t["blocked"]:
			var b: Vector2 = t["bounce"]
			_beam(hit, hit + b * 1600.0, Color(col, k))
	# The emitter: a chunky diamond
	var d := 12.0
	var diamond := PackedVector2Array([em + Vector2(0, -d), em + Vector2(d, 0), em + Vector2(0, d), em + Vector2(-d, 0)])
	fx.draw_colored_polygon(diamond, Color(0, 0, 0, 0.85))
	diamond = PackedVector2Array([em + Vector2(0, -d + 3), em + Vector2(d - 3, 0), em + Vector2(0, d - 3), em + Vector2(-d + 3, 0)])
	fx.draw_colored_polygon(diamond, col)
	fx.draw_rect(Rect2(em - Vector2(2, 2), Vector2(4, 4)), Color.WHITE)


func _beam(a: Vector2, b: Vector2, col: Color) -> void:
	fx.draw_line(a, b, col, 10.0)
	fx.draw_line(a, b, Color(1, 1, 1, col.a), 4.0)


func _draw_grenade(t: Dictionary) -> void:
	# A chunky pineapple grenade tumbling the way it was thrown, its fuse spitting sparks. Bright green with a dark
	# outline so it stands out against the night sky and, when it bounces, the jungle floor.
	if t.has("land_x") and not t["bounced"] and t["state"] == "in":
		# A short lob's shadow on the grass where it will land, darkening as it falls: the grenade is the same
		# green as the ground, so this says "it bounces here" before it does
		var k := clampf(float(t["age"]) / float(t["flight"]), 0.0, 1.0)
		var x := float(t["land_x"])
		var gy := _ground_y()
		var w := 14.0 + 12.0 * k
		var shade := Color(0, 0, 0, 0.35 + 0.45 * k)
		fx.draw_rect(Rect2(x - w, gy - 2.0, w * 2.0, 12.0), shade)
		fx.draw_rect(Rect2(x - w - 8.0, gy + 1.0, w * 2.0 + 16.0, 6.0), shade)
	fx.draw_set_transform(t["pos"], float(t["spin"]) * 6.0 * float(t["age"]), Vector2(1.25, 1.25))
	var dark := Color(0, 0, 0, 0.85)
	var body := Config.color("ground_top")
	var metal := Config.color("missile")
	for r: Rect2 in NADE_OUTLINE:
		fx.draw_rect(r, dark)
	fx.draw_rect(Rect2(-8, -10, 16, 22), body)
	fx.draw_rect(Rect2(-11, -6, 22, 14), body)
	fx.draw_rect(Rect2(-11, 0, 22, 3), Config.color("secondary"))  # the pineapple grooves
	fx.draw_rect(Rect2(-1.5, -10, 3, 22), Config.color("secondary"))
	fx.draw_rect(Rect2(-7, -7, 4, 4), Config.color("good"))  # shine
	fx.draw_rect(Rect2(-4, -17, 8, 6), metal)  # cap
	fx.draw_rect(Rect2(5, -15, 3, 11), metal.darkened(0.3))  # the spoon
	var f := _flicker(t)
	var s := 4.0 + 6.0 * f
	var tip := Vector2(0, -22)
	fx.draw_circle(tip, 9.0 + 5.0 * f, Color(Config.color("fire"), 0.35))
	fx.draw_rect(Rect2(tip - Vector2(s, 2), Vector2(s * 2.0, 4)), Config.color("fire"))
	fx.draw_rect(Rect2(tip - Vector2(2, s), Vector2(4, s * 2.0)), Config.color("fire"))
	fx.draw_rect(Rect2(tip - Vector2(2, 2), Vector2(4, 4)), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_gunner(t: Dictionary) -> void:
	# A machine-gun nest at the screen edge: a grey turret with a red eye, barrel trained on the soldier. The warning
	# is a white-hot glint growing at the muzzle; then each shot kicks the barrel back with a flash.
	var em: Vector2 = t["emitter"]
	var a := 1.0
	if t["state"] == "spent":
		a = 1.0 - clampf(float(t["shot_age"]) / T.BURST_FADE, 0.0, 1.0)
	fx.draw_set_transform(em, (_center - em).angle(), Vector2.ONE)
	var kick := 4.0 if float(t["shot_age"]) < 0.05 else 0.0
	var metal := Config.color("missile")
	fx.draw_rect(Rect2(6 - kick, -7, 30, 14), Color(0, 0, 0, 0.85 * a))  # barrel outline
	fx.draw_rect(Rect2(-18, -17, 30, 34), Color(0, 0, 0, 0.85 * a))  # body outline
	fx.draw_rect(Rect2(8 - kick, -4, 24, 8), Color(metal.darkened(0.45), a))
	fx.draw_rect(Rect2(28 - kick, -5, 6, 10), Color(metal, a))  # muzzle
	fx.draw_rect(Rect2(-15, -14, 24, 28), Color(Config.color("muted"), a))
	fx.draw_rect(Rect2(-15, -14, 24, 6), Color(Config.color("text"), a))  # lit top edge
	fx.draw_rect(Rect2(-15, 8, 24, 6), Color(metal.darkened(0.4), a))  # shaded bottom edge
	fx.draw_rect(Rect2(-5, -5, 8, 10), Color(Config.color("bad"), a))  # the red eye slit
	var tip := Vector2(38 - kick, 0)
	if t["state"] == "in" and float(t["age"]) < float(t["tele"]):
		var k := float(t["age"]) / float(t["tele"])
		var s := 5.0 + 13.0 * k * (0.7 + 0.3 * _flicker(t))
		fx.draw_circle(tip, s + 6.0, Color(Config.color("fire"), 0.35))
		fx.draw_rect(Rect2(tip - Vector2(s, 2), Vector2(s * 2.0, 4)), Color.WHITE)
		fx.draw_rect(Rect2(tip - Vector2(2, s), Vector2(4, s * 2.0)), Color.WHITE)
	elif float(t["shot_age"]) < 0.06:
		fx.draw_rect(Rect2(tip + Vector2(-2, -9), Vector2(20, 18)), Config.color("fire"))
		fx.draw_rect(Rect2(tip + Vector2(0, -4), Vector2(12, 8)), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bullet(t: Dictionary) -> void:
	# Small but bright: a white-tipped slug with a tracer streak, so a line of five reads as a burst
	var v: Vector2 = t["vel"]
	fx.draw_set_transform(t["pos"], v.angle(), Vector2.ONE)
	fx.draw_rect(Rect2(-38, -3, 26, 6), Color(Config.color("fire"), 0.55))
	fx.draw_rect(Rect2(-13, -7, 26, 14), Color(0, 0, 0, 0.85))
	fx.draw_rect(Rect2(-10, -4, 20, 8), Config.color("fire"))
	fx.draw_rect(Rect2(3, -4, 7, 8), Config.color("text"))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_homing(t: Dictionary) -> void:
	# The plain missile's shape in rocket red, with a seeker light in the nose: it blinks while hunting for a gap
	# and burns solid once locked on (from then on it flies straight). A blocked one goes dark.
	var v: Vector2 = t["vel"]
	fx.draw_set_transform(t["pos"], v.angle(), Vector2(1.3, 1.3))
	var trail := 10.0 + 10.0 * _flicker(t)
	fx.draw_rect(Rect2(-13.0 - trail, -4, trail, 8), Config.color("fire"))
	fx.draw_rect(Rect2(-13.0 - trail * 0.5, -2, trail * 0.5, 4), Color(1, 1, 0.75))
	fx.draw_rect(Rect2(-15, -6, 32, 12), Color(0, 0, 0, 0.85))
	fx.draw_rect(Rect2(-13, -4, 26, 8), Config.color("rocket"))
	fx.draw_rect(Rect2(-13, -8, 6, 16), Config.color("rocket").darkened(0.35))  # fins
	var light := Config.color("laser")
	var lit: bool = t["state"] == "in" and (t["locked"] or int(float(t["age"]) * 8.0) % 2 == 0)
	if lit:
		fx.draw_circle(Vector2(12, 0), 10.0, Color(light, 0.35))
	fx.draw_rect(Rect2(9, -4, 6, 8), light if lit else light.darkened(0.6))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_crate(t: Dictionary) -> void:
	# A gold supply box with a green cross under a white parachute, rocking gently with its sway. Drawn around the
	# canopy as a pivot, like a pendulum; the box (the part that collides) sits on t.pos when it hangs straight.
	fx.draw_set_transform((t["pos"] as Vector2) + Vector2(0, -48), -0.15 * float(t["sway"]), Vector2.ONE)
	var dark := Color(0, 0, 0, 0.85)
	var white := Config.color("text")
	var gold := Config.color("soldier")
	for r: Rect2 in CRATE_DOME:
		fx.draw_rect(r.grow(3), dark)
	for r: Rect2 in CRATE_DOME:
		fx.draw_rect(r, white)
	for x: float in CRATE_HEM:
		fx.draw_rect(Rect2(x, 6, 20, 4), Config.color("muted"))
	for c: Vector2 in CRATE_CORDS:
		fx.draw_line(Vector2(c.x, 10), Vector2(c.y, 34), Color(white, 0.85), 2.0)
	var since := float(t["age"]) - float(t["shimmer"])
	if t["shimmer"] >= 0.0 and since < 0.6:
		# The teaching crate slipping through the shield: a flickering shield-blue glow round the box
		var a := (1.0 - since / 0.6) * (0.6 + 0.4 * _flicker(t))
		fx.draw_rect(Rect2(-26, 22, 52, 52), Color(Config.color("shield"), 0.45 * a))
		for r: Rect2 in CRATE_FRAME:
			fx.draw_rect(r, Color(Config.color("shield"), a))  # a bright blue frame round the box
	fx.draw_rect(Rect2(-17, 31, 34, 34), dark)
	fx.draw_rect(Rect2(-14, 34, 28, 28), gold)
	fx.draw_rect(Rect2(-14, 34, 28, 4), gold.lightened(0.35))
	fx.draw_rect(Rect2(-14, 58, 28, 4), gold.darkened(0.35))
	fx.draw_rect(Rect2(-5, 39, 10, 18), dark)
	fx.draw_rect(Rect2(-9, 43, 18, 10), dark)
	fx.draw_rect(Rect2(-3, 41, 6, 14), Config.color("good"))
	fx.draw_rect(Rect2(-7, 45, 14, 6), Config.color("good"))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- drawing: HP, onboarding hand, wave banner
func _draw_overlay() -> void:
	var top := _safe_top
	for i in T.MAX_HP:
		_draw_pip(Vector2(_rect.position.x + 50 + i * 48, top + 66), i < hp)
	if hint_alpha > 0.0:
		_draw_hint()
	if not _banner.is_empty():
		_draw_banner()


func _draw_pip(c: Vector2, full: bool) -> void:
	# A tiny heater shield per hit point, top left (the HUD owns top centre and top right)
	var shape := PackedVector2Array([Vector2(-13, -15), Vector2(13, -15), Vector2(13, 3), Vector2(0, 17), Vector2(-13, 3)])
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for p in shape:
		outer.append(c + p * 1.25)
		inner.append(c + p * 0.55 + Vector2(0, -1))
	var a := 1.0 if full else 0.3
	overlay.draw_colored_polygon(outer, Color(0, 0, 0, 0.85 * a))
	overlay.draw_colored_polygon(_offset(shape, c), Color(Config.color("shield") if full else Config.color("muted"), a))
	if full:
		overlay.draw_colored_polygon(inner, Config.color("shield_core"))


func _offset(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + by)
	return out


func _draw_hint() -> void:
	# Teach by showing: a ghost finger sweeps along an arc above the soldier, with a dotted double arrow
	var col := Color(Config.color("muted"), 0.6 * hint_alpha)
	var radius := 260.0
	var spread := 0.6
	var a0 := -PI / 2.0 - spread - 0.12
	var a1 := -PI / 2.0 + spread + 0.12
	var steps := 14
	for i in steps + 1:
		var p := _center + Vector2.from_angle(lerpf(a0, a1, float(i) / steps)) * radius
		overlay.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), col)
	for end_a: float in [a0, a1]:
		var tip := _center + Vector2.from_angle(end_a) * radius
		var along := Vector2.from_angle(end_a + (PI / 2.0 if end_a > -PI / 2.0 else -PI / 2.0))
		var side := along.orthogonal()
		overlay.draw_colored_polygon(PackedVector2Array([tip + along * 16.0, tip + side * 11.0, tip - side * 11.0]), col)
	var s := 0.5 - 0.5 * cos(TAU * _hint_t / 1.6)
	var tip := _center + Vector2.from_angle(-PI / 2.0 + lerpf(-spread, spread, s)) * radius
	var sc := 1.0 + 0.15 * (0.5 + 0.5 * sin(TAU * 1.5 * _hint_t))
	overlay.draw_set_transform(tip, 0.0, Vector2(sc, sc))
	# A blocky pointing hand: fingertip at (0, 0), finger up, fist below
	var hand := Color(Config.color("text"), 0.75 * hint_alpha)
	var rects := [Rect2(-4, 0, 10, 26), Rect2(-12, 22, 32, 26), Rect2(-20, 28, 10, 14), Rect2(-8, 48, 24, 10)]
	for r: Rect2 in rects:
		overlay.draw_rect(r.grow(3), Color(0, 0, 0, 0.6 * hint_alpha))
	for r: Rect2 in rects:
		overlay.draw_rect(r, hand)
	overlay.draw_circle(Vector2(1, 0), 14.0 * sc, Color(Config.color("shield"), 0.35 * hint_alpha))
	overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_banner() -> void:
	var age: float = _banner["age"]
	var k := age / T.WAVE_BREAK
	var pop := 1.2 - 0.2 * minf(1.0, age / 0.2)  # pops in big, settles in 0.2 s
	var alpha := 1.0 if k < 0.6 else 1.0 - (k - 0.6) / 0.4
	var font := UI.font(true)
	if font == null:
		font = ThemeDB.fallback_font
	var at := Vector2(_rect.get_center().x, _rect.position.y + _rect.size.y * 0.42)
	overlay.draw_set_transform(at, 0.0, Vector2(pop, pop))
	var w := 700.0
	overlay.draw_string(font, Vector2(-w / 2.0 + 4, 4), _banner["text"], HORIZONTAL_ALIGNMENT_CENTER, w, 72,
		Color(Config.color("bandana"), alpha))
	overlay.draw_string(font, Vector2(-w / 2.0, 0), _banner["text"], HORIZONTAL_ALIGNMENT_CENTER, w, 72,
		Color(Config.color("panel_edge"), alpha))
	if _banner["sub"] != "":
		overlay.draw_string(font, Vector2(-w / 2.0 + 3, 63), _banner["sub"], HORIZONTAL_ALIGNMENT_CENTER, w, 40,
			Color(0, 0, 0, 0.8 * alpha))
		overlay.draw_string(font, Vector2(-w / 2.0, 60), _banner["sub"], HORIZONTAL_ALIGNMENT_CENTER, w, 40,
			Color(_banner["sub_col"], alpha))
	overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
