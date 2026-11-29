extends Node2D
## ============================================================================================================
## SHIELDBO: one soldier on a jungle ridge, one energy shield. Drag to turn the shield and block what flies in:
## missiles, accelerating rockets, telegraphed lasers, weaving Tesla bolts, then (D-114) bouncing grenades,
## machine-gun bursts and homing missiles that sneak round the shield, then (D-121) arrow volleys, attack dogs and
## ninja cats, and the heavy wave: cannon balls, snowballs (they freeze the shield, never hurt), rockfalls and fire
## arrows. A clean block sends the threat back and scores; three hits and the soldier is down. Supply crates
## (D-115) parachute in to heal him: don't block those. Animals are never hurt (D-122): they bounce off, run away
## or vanish in smoke.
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
const NEVER_CLEARED := ["laser", "burst", "crate", "arrows", "cannon", "rockfall"]  # take_hit never sweeps these
const CUSTOM := ["arrows", "arrow", "dog", "cat", "cannon", "ball", "snowball", "rockfall", "rock", "chip"]  # these
	# move and collide in their own functions (see _update_threats)
const ANIMALS := ["dog", "cat"]  # never popped or swept away: they run off or vanish in a puff (D-122)
# The animal wave's shapes (D-121), facing right, in 8-px blocks. The dog's middle is (0, 0), its feet at y = 24.
const DOG_COAT := [Rect2(-24, -8, 40, 16), Rect2(8, -24, 24, 24), Rect2(32, -16, 8, 16)]  # body, head, snout
const DOG_EAR := Rect2(8, -28, 10, 22)  # floppy, hanging down the back of the head
const DOG_TAIL := [Rect2(-32, -16, 8, 8), Rect2(-40, -24, 8, 8), Rect2(-32, -24, 8, 8)]  # base, then tip (wag)
const DOG_LEGS := [  # [back, front] for each pose: running (two frames), then flying through the air
	[Rect2(-24, 8, 8, 16), Rect2(8, 8, 8, 16)],
	[Rect2(-16, 8, 8, 16), Rect2(0, 8, 8, 16)],
	[Rect2(-36, 2, 16, 8), Rect2(16, 2, 16, 8)],
]
# The ninja cat, sitting: its middle is (0, 0), its feet at y = 24. Big head and eyes: cute, not fierce.
const CAT_SHAPE := [Rect2(-16, -32, 32, 24), Rect2(-16, -40, 8, 8), Rect2(8, -40, 8, 8), Rect2(-16, -44, 4, 4),
	Rect2(12, -44, 4, 4), Rect2(-14, -8, 26, 28), Rect2(-16, 20, 10, 4), Rect2(2, 20, 10, 4), Rect2(-24, 8, 10, 8),
	Rect2(-30, -6, 8, 16)]  # head, ears (pointy tips), body, feet, then the tail curling up behind
const CAT_BAND_TAILS := [Rect2(-26, -28, 12, 4), Rect2(-34, -24, 10, 4)]  # the headband's knot, flying back
const BOW := [Rect2(0, -30, 6, 10), Rect2(4, -22, 6, 12), Rect2(6, -10, 6, 20), Rect2(4, 10, 6, 12),
	Rect2(0, 20, 6, 10)]  # the archer's bow peeking in from the wall, bowed toward the soldier
const STAR := [Rect2(-12, -5, 24, 10), Rect2(-5, -12, 10, 24), Rect2(-19, -2, 38, 4), Rect2(-2, -19, 4, 38)]  # a
	# 4-point shuriken: two crossed bars, thick in the middle and thin at the points
# The heavy wave's shapes. Rock: a lumpy grey block, its middle at (0, 0), drawn smaller for small rocks and chips.
const ROCK_SHAPE := [Rect2(-14, -10, 28, 22), Rect2(-9, -16, 18, 8), Rect2(-18, -5, 6, 14), Rect2(12, -6, 6, 12),
	Rect2(-8, 12, 16, 4)]
const ROUND := [Rect2(-0.45, -1.0, 0.9, 2.0), Rect2(-0.8, -0.8, 1.6, 1.6), Rect2(-1.0, -0.45, 2.0, 0.9)]  # a chunky
	# disc of radius 1 (scaled)
const BARREL := [Rect2(-40, -10, 52, 20), Rect2(10, -14, 10, 28)]  # the cannon barrel and its muzzle ring
const PUFF_DIRS := [Vector2(1, 0), Vector2(0.7, -0.7), Vector2(0, -1), Vector2(-0.7, -0.7), Vector2(-1, 0),
	Vector2(-0.7, 0.7), Vector2(0, 1), Vector2(0.7, 0.7)]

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
var _born: Array[Dictionary] = []  # bullets, arrows and shurikens fired this frame, added after the threat loop
                                   # (reused, never reallocated)
var _rings: Array[Dictionary] = []  # the red flash ring on a hit: {age}
var _puffs: Array[Dictionary] = []  # smoke puffs where a ninja cat pops in or out: {pos, age}
var _font: Font  # for the dog's "WOOF!", looked up once
var frozen := 0.0  # seconds the shield stays frozen after a snowball (public: the smoke test reads it)
var _shake := 0.0
var _hint_t := 0.0
var _clock := 0.0  # for flicker and pulses
var _safe_top := 0.0  # UI.safe_top() asks the OS: cached on layout, not called every frame
var _dragged := false  # the player has really touched / dragged (hover alone doesn't count for the hint)
var _touch := -1  # the finger we follow; a second finger is ignored until this one lifts
var _onboard_side := 1.0  # onboarding missiles alternate left / right
var rng := RandomNumberGenerator.new()

enum Fly { NONE, BLOCKED, REACHED, GROUND, GONE }  # what happened to a falling thing this frame (_fly)


func _ready() -> void:
	# main.gd is PROCESS_MODE_ALWAYS (so Esc works while paused) and we'd inherit it: opt back in to pausing
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.add_child(soldier)
	world.add_child(shield)
	world.add_child(fx)
	add_child(overlay)
	_font = UI.font(true)
	if _font == null:
		_font = ThemeDB.fallback_font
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
	frozen = 0.0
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
	# The finger's lift can be lost the same way (or eaten by the pause screen): forget it, or the first tap after an
	# auto-pause would be ignored as a "second finger".
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch = -1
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
	var next := lerpf(aim, aim_target, 1.0 - exp(-T.AIM_SHARPNESS * dt))
	if frozen > 0.0:
		# A frozen shield (snowball) turns at most FROZEN_TURN rad/s, whether a finger or a key is turning it
		next = aim + clampf(next - aim, -T.FROZEN_TURN * dt, T.FROZEN_TURN * dt)
	aim = next
	shield.rotation = aim
	_age_effects(dt)
	if running:
		frozen = maxf(0.0, frozen - dt)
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
	var i := _puffs.size() - 1
	while i >= 0:  # aged in place, newest last: no new array every frame
		_puffs[i]["age"] += dt
		if _puffs[i]["age"] >= T.PUFF_TIME:
			_puffs.remove_at(i)
		i -= 1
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
	var fire := kind == "fire_arrows"  # a fire volley is the archer's volley, burning (it unlocks on its own wave)
	if fire:
		kind = "arrows"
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
			threats.append(t2)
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
			_puff(pos)
	threats.append(t)
	return t


## Distance from the shield centre along dir to a point `inset` px inside the screen edge, but never up under the
## notch, the score or the pause button (EMITTER_TOP_CLEAR, plus top_pad for something tall), where it'd be hidden.
func _edge_dist(dir: Vector2, inset: float, top_pad: float = 0.0) -> float:
	var box := _rect.grow(-inset)
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR + top_pad
	return _ray_to_edge(dir, Rect2(box.position.x, top, box.size.x, box.end.y - top))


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
	var pos: Vector2 = t["pos"]
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR
	if pos.y < top:
		pos.y = top  # thrown from up top: it appears below the HUD line, out of a little white puff, not behind it
		t["pos"] = pos
		t["pop"] = true
	var dist := pos.distance_to(_center)
	var g := T.SNOW_GRAVITY * m * m
	var room := maxf(0.0, pos.y - (_rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR))  # how high it may rise
	var drop := maxf(0.0, _center.y - pos.y)
	var most := (sqrt(2.0 * g * room) + sqrt(2.0 * g * (room + drop))) / g  # the longest flight that rises <= room
	var secs := minf(clampf(dist / (T.SNOW_SPEED * m), T.SNOW_T_MIN / m, T.SNOW_T_MAX / m), most)
	t["r"] = float(T.THREAT_R["snowball"])
	t["d_prev"] = dist
	t["g"] = g
	t["vel"] = _lob(pos, _center, secs, g)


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


## The ninja cat's second spot: CAT_HOP_MIN..MAX round from the first (seen from the soldier), staying inside the
## spawn band, at the screen edge.
func _cat_second_spot(first: float) -> Vector2:
	var lo := -PI + T.SPAWN_EDGE_ANGLE
	var hi := -T.SPAWN_EDGE_ANGLE
	var hop := rng.randf_range(T.CAT_HOP_MIN, T.CAT_HOP_MAX)
	var s := 1.0 if rng.randf() < 0.5 else -1.0
	var a := first + s * hop
	if a < lo or a > hi:
		a = first - s * hop  # no room that way: go round the other way
	a = clampf(a, lo, hi)
	var dir := Vector2.from_angle(a)
	return _center + dir * _edge_dist(dir, T.CAT_INSET, T.CAT_TOP_PAD)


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
				"chip":
					t["rot"] += float(t["spin"]) * dt
					done = _fly_out(t, dt, 1.0)
			if done:
				gone.append(t)
			if not running:
				break  # an arrow, a bite, a ball or a rock ended the game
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
		t["gone"] = true  # out of play: a ninja cat waiting on its fan reads this
		threats.erase(t)  # harmless after _die(): the list is already empty
	if running:
		threats.append_array(_born)
	_born.clear()


func _shield_covers(angle: float) -> bool:
	return absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC + T.BLOCK_GRACE


func _deflect(t: Dictionary) -> void:
	var n := ((t["pos"] as Vector2) - _center).normalized()
	var heavy: bool = t["kind"] == "ball"  # a cannon ball thuds away slower than it came
	var v: Vector2 = (t["vel"] as Vector2).bounce(n) * (T.CANNON_DEFLECT if heavy else T.DEFLECT_SPEED_MULT)
	if t["kind"] == "grenade":
		# Flung well clear (it falls only gently from now on) rather than dropped back on his head
		v = v.normalized() * maxf(v.length(), T.GRENADE_DEFLECT_MIN)
		t["out_at"] = t["age"]
	t["vel"] = v
	t["state"] = "out"
	t["block_ang"] = n.angle()  # where on the ring it was blocked (the smoke test checks a volley's spread)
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


# ---------------------------------------------------------------- the animal wave (D-121, D-122)
## The archer: a bow glint for ARROW_TELEGRAPH, then ARROW_SHOTS arrows ARROW_GAP apart on (nearly) one arc; each
## arrow is its own threat. Then the bow fades away. Arrows go into `_born`, like bullets. True when finished.
func _update_archer(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t["state"] == "spent":
		return t["shot_age"] >= T.ARROW_BOW_FADE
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
				t["vel"] = _dog_leap(pos, side, float(t["g"]))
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


## The leap's launch velocity: an arc from `from` that passes through the crossing point (on the shield ring,
## DOG_CROSS above the horizon on the dog's side) and comes down on the soldier. Sideways it moves at a steady w, so
## it reaches the crossing point at a = to_cross / w and him at b = to_him / w. Asking the gravity arc
## y(t) = rel.y + vy * t + g t^2 / 2 to hit both points gives two equations; taking vy out of them leaves
## w^2 = g (to_cross - to_him) / 2 / ((cross.y - rel.y) / to_cross + rel.y / to_him), then vy from y(b) = 0.
func _dog_leap(from: Vector2, side: float, g: float) -> Vector2:
	var ring := T.SHIELD_RADIUS + float(T.THREAT_R["dog"])
	var cross := Vector2(side * cos(T.DOG_CROSS), -sin(T.DOG_CROSS)) * ring  # from the shield centre
	var rel := from - _center
	var to_him := absf(rel.x)
	var to_cross := to_him - absf(cross.x)
	var denom := (cross.y - rel.y) / to_cross + rel.y / to_him if to_cross > 1.0 else 0.0
	if denom >= 0.0:
		return _lob(from, _center, 0.6, g)  # never with the tuned numbers: just jump at him
	var w := sqrt(0.5 * g * (to_cross - to_him) / denom)
	var secs := to_him / w
	return Vector2(-side * w, (-rel.y - 0.5 * g * secs * secs) / secs)


## Blocked, or it just bit him, or a hit swept the area: the dog is knocked back in a hop, lands and runs off.
func _dog_knock(t: Dictionary) -> void:
	t["state"] = "out"  # harmless from here on, and it no longer holds up the next spawn
	t["act"] = "hop"
	t["act_t"] = 0.0
	t["g"] = T.DOG_GRAVITY
	t["vel"] = Vector2(float(t["side"]) * T.DOG_KNOCK_VX, -T.DOG_KNOCK_VY)


## The ninja cat: crouches at its spot (the warning), throws a shuriken, holds the pose, vanishes in a puff, pops up
## at its second spot and does it again, then vanishes for good. Only the shurikens collide. True when it's gone.
func _update_cat(t: Dictionary, dt: float) -> bool:
	t["act_t"] += dt
	match t["act"]:
		"crouch":
			if float(t["act_t"]) >= T.CAT_CROUCH:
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
				t["emitter"] = t["emitter2"]
				t["pos"] = t["emitter2"]
				_puff(t["emitter"])
				t["act"] = "crouch"
				t["act_t"] = 0.0
	return false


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


## A puff of smoke (grey, a cat's) or of snow (white, a splat).
func _puff(at: Vector2, white: bool = false) -> void:
	_puffs.append({"pos": at, "age": 0.0, "col": Config.color("text") if white else Config.color("muted")})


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


## The cannon: the barrel shows with its fuse fizzing for CANNON_TELEGRAPH, then BOOM (smoke, flash, sound) and the
## ball is away on its slow, high arc. Then the cannon fades. True when it's finished.
func _update_cannon(t: Dictionary, dt: float) -> bool:
	t["shot_age"] += dt
	if t["state"] == "spent":
		return t["shot_age"] >= T.CANNON_FADE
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


## The rockfall: invisible, it drops ROCK_COUNT rocks from the top, ROCK_GAP apart. True once all are dropped.
func _update_rockfall(t: Dictionary, dt: float) -> bool:
	var due := mini(T.ROCK_COUNT, floori(float(t["age"]) / T.ROCK_GAP) + 1)
	while int(t["dropped"]) < due:
		_born.append(_rock(t, int(t["dropped"])))
		t["dropped"] += 1
	return int(t["dropped"]) >= T.ROCK_COUNT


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


func _dust(at: Vector2) -> void:
	for i in 5:
		_sparks.append({"pos": at, "age": 0.0, "col": Config.color("muted"), "ang": -PI / 2.0 + (i - 2) * 0.55})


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


## A clean block: score (base + streak bonus), sound, buzz, the shield's flash and a burst of sparks. An animal's
## block (boing) gets a white-and-yellow star burst and a springy sound instead of fire: nothing got hurt (D-122).
func _on_block(at: Vector2, base: int, boing: bool = false) -> void:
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
	soldier.body.visible = true
	soldier.fall()
	shield.create_tween().tween_property(shield, "modulate:a", 0.0, 0.3)
	# Everything still in the air pops, so the game over card sits over a calm scene
	for t in threats:
		var p: Vector2 = t["pos"]
		if t["kind"] in ANIMALS:
			_puff(p)  # animals just vanish in smoke, never pop in flames (D-122)
		elif t["state"] != "in" or float(t.get("wait", 0.0)) > 0.0:
			continue  # already harmless (stuck arrows, spent bows and cannons, chips) or not thrown yet: just gone
		elif t["kind"] == "snowball":
			_puff(p, true)
		else:
			_sparks.append({"pos": p, "age": 0.0, "col": Config.color("fire"), "ang": rng.randf() * TAU})
	threats.clear()
	finished.emit({
		"score": score,
		"stats": {"Blocked": blocked, "Best streak": best_streak, "Wave": wave},
		"can_continue": not continued,
	})


# ---------------------------------------------------------------- drawing: threats and effects (fx node)
func _draw_fx() -> void:
	for p in _puffs:
		# A ninja cat's smoke, drawn under the threats so a cat popping in shows inside it: chunky grey blocks
		# bursting outward round a white flash, fading as they go
		var k: float = p["age"] / T.PUFF_TIME
		var c: Vector2 = p["pos"]
		var smoke := Color(p["col"], 0.85 * (1.0 - k))
		for d: Vector2 in PUFF_DIRS:
			var sz := 18.0 - 8.0 * k
			fx.draw_rect(Rect2(c + d * (16.0 + 40.0 * k) - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), smoke)
		if k < 0.5:
			var w := 40.0 * (1.0 - k)
			fx.draw_rect(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), Color(Config.color("text"), 0.7 * (1.0 - 2.0 * k)))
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
			"arrows":
				_draw_archer(t)
			"arrow":
				_draw_arrow(t)
			"dog":
				_draw_dog(t)
			"cat":
				_draw_cat(t)
			"shuriken":
				_draw_shuriken(t)
			"cannon":
				_draw_cannon(t)
			# Drawn a little bigger than they collide, like the missile: they must read on a small phone
			"ball":
				_draw_round(t["pos"], float(t["r"]) * 1.2, Config.color("ball"), Config.color("ball_edge"),
					Color(Config.color("ball_edge"), 0.45))
			"snowball":
				if float(t.get("wait", 0.0)) <= 0.0:
					_draw_round(t["pos"], float(t["r"]) * 1.3, Config.color("text"), Color(0, 0, 0, 0.85), Config.color("ice"))
			"rock":
				if float(t["wait"]) > 0.0:
					_draw_trickle(t)
				else:
					_draw_rock(t["pos"], float(t["rot"]), 1.25 * float(t["r"]) / float(T.THREAT_R["rock"]))
			"chip":
				_draw_rock(t["pos"], float(t["rot"]), 0.5)
	if frozen > 0.0:
		_draw_frost()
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


func _draw_archer(t: Dictionary) -> void:
	# Only the bow peeks in from the wall (the archer is off-screen): a brown bow pointing along the volley's launch,
	# its string drawn back with an arrow nocked, and a white glint on the arrowhead growing through the warning.
	# Each arrow twangs the string straight for a moment; once all three are away the bow fades.
	var em: Vector2 = t["emitter"]
	var a := 1.0
	if t["state"] == "spent":
		a = 1.0 - clampf(float(t["shot_age"]) / T.ARROW_BOW_FADE, 0.0, 1.0)
	fx.draw_set_transform(em, float(t["aim"]), Vector2.ONE)
	var dark := Color(0, 0, 0, 0.85 * a)
	var wood := Color(Config.color("wood"), a)
	var nocked: bool = t["state"] == "in" and float(t["shot_age"]) > 0.08
	var pull := -12.0 if nocked else 0.0
	for r: Rect2 in BOW:
		fx.draw_rect(r.grow(3.0), dark)
	if nocked:
		fx.draw_rect(Rect2(pull - 4.0, -4, 34.0 - pull, 8), dark)
	for r: Rect2 in BOW:
		fx.draw_rect(r, wood)
	var string := Color(Config.color("text"), 0.9 * a)
	fx.draw_line(Vector2(2, -30), Vector2(2.0 + pull, 0), string, 2.0)
	fx.draw_line(Vector2(2.0 + pull, 0), Vector2(2, 30), string, 2.0)
	if nocked:
		fx.draw_rect(Rect2(pull, -1.5, 22.0 - pull, 3), wood)
		fx.draw_rect(Rect2(22, -3, 7, 6), Config.color("missile"))
		fx.draw_rect(Rect2(pull - 2.0, -4, 7, 2), Config.color("text"))
		fx.draw_rect(Rect2(pull - 2.0, 2, 7, 2), Config.color("text"))
		if t["fire"]:
			_flame(Vector2(26, 0), _flicker(t))  # a fire volley: the nocked arrow is already alight
	if t["state"] == "in" and float(t["age"]) < float(t["tele"]):
		var k := float(t["age"]) / float(t["tele"])
		var tip := Vector2(30, 0)
		var sz := 4.0 + 11.0 * k * (0.7 + 0.3 * _flicker(t))
		fx.draw_rect(Rect2(tip - Vector2(sz + 5.0, sz + 5.0), Vector2(sz + 5.0, sz + 5.0) * 2.0), Color(Config.color("fire"), 0.3))
		fx.draw_rect(Rect2(tip - Vector2(sz, 2), Vector2(sz * 2.0, 4)), Color.WHITE)
		fx.draw_rect(Rect2(tip - Vector2(2, sz), Vector2(4, sz * 2.0)), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_arrow(t: Dictionary) -> void:
	# A thin wooden arrow, grey head, white fletching. Flying it points along its arc; blocked it spins away; a miss
	# stands in the grass with its head buried, then fades.
	var st: String = t["state"]
	var ang: float = t["spin"]
	var a := 1.0
	if st == "in":
		ang = (t["vel"] as Vector2).angle()
	elif st == "stuck":
		ang = t["stuck_ang"]
		a = 1.0 - clampf((float(t["age"]) - float(t["stuck_at"]) - T.ARROW_STICK) / T.ARROW_FADE, 0.0, 1.0)
	fx.draw_set_transform(t["pos"], ang, Vector2(1.25, 1.25))
	var dark := Color(0, 0, 0, 0.85 * a)
	var wood := Color(Config.color("wood"), a)
	var white := Color(Config.color("text"), a)
	var burning: bool = t["fire"] and st != "stuck"
	if burning and st == "in":
		# A fire arrow's flickering flame trail
		var trail := 18.0 + 16.0 * _flicker(t)
		fx.draw_rect(Rect2(-24.0 - trail, -4, trail, 8), Color(Config.color("rocket"), 0.8))
		fx.draw_rect(Rect2(-22.0 - trail * 0.6, -2, trail * 0.6, 4), Config.color("fire"))
	var front := 0.0 if st == "stuck" else 14.0  # stuck: everything ahead of the middle is in the ground
	fx.draw_rect(Rect2(-27, -7, 13, 14), dark)  # fletching outline
	fx.draw_rect(Rect2(-27, -4, front + 27.0, 8), dark)
	if st != "stuck":
		fx.draw_rect(Rect2(11, -6, 14, 12), dark)
	fx.draw_rect(Rect2(-24, -1.5, front + 24.0, 3), wood)
	fx.draw_rect(Rect2(-25, -5, 9, 3), white)
	fx.draw_rect(Rect2(-25, 2, 9, 3), white)
	if st != "stuck":
		var grey := Color(Config.color("missile"), a)
		fx.draw_rect(Rect2(14, -4, 6, 8), grey)
		fx.draw_rect(Rect2(20, -2, 3, 4), grey)
	if burning:
		_flame(Vector2(17, 0), _flicker(t))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _flame(at: Vector2, f: float) -> void:
	# A burning tip in the current transform: a flickering glow, a red-orange flame, a hot yellow-white core
	var glow := 10.0 + 4.0 * f
	fx.draw_rect(Rect2(at - Vector2(glow, glow), Vector2(glow, glow) * 2.0), Color(Config.color("fire"), 0.3))
	fx.draw_rect(Rect2(at + Vector2(-7, -6 - 3.0 * f), Vector2(12, 12 + 3.0 * f)), Config.color("rocket"))
	fx.draw_rect(Rect2(at + Vector2(-4, -3 - 2.0 * f), Vector2(7, 7 + 2.0 * f)), Config.color("fire"))
	fx.draw_rect(Rect2(at + Vector2(-2, -1), Vector2(3, 3)), Color(1, 1, 0.75))


func _draw_dog(t: Dictionary) -> void:
	# A chunky, friendly brown dog: big eye, floppy dark ear, red collar with a gold tag, tongue out, tail wagging.
	# It runs in, stops to bark (WOOF!, its tail going like mad), crouches, leaps; knocked back it hops leaning back in
	# surprise, then scampers off facing away.
	var pos: Vector2 = t["pos"]
	var act: String = t["act"]
	var face: float = t["side"] if act == "flee" else -float(t["side"])  # +1 = facing right
	var squash := 0.8 if act == "crouch" else 1.0
	var tilt := 0.0
	var pose := int(float(t["age"]) * 12.0) % 2  # the two running frames
	if act == "leap":
		tilt = clampf((t["vel"] as Vector2).y / 1500.0, -0.35, 0.35) * face  # nose up rising, down falling
		pose = 2
	elif act == "hop":
		tilt = -0.45 * face
		pose = 2
	elif act == "crouch" or act == "bark":
		pose = 0
	if pose == 2:
		# Its shadow on the grass while it's in the air, smaller the higher it is
		var h := clampf((_ground_y() - T.DOG_UP - pos.y) / 200.0, 0.0, 1.0)
		var w := 30.0 - 14.0 * h
		fx.draw_rect(Rect2(pos.x - w, _ground_y() - 3.0, w * 2.0, 6.0), Color(0, 0, 0, 0.35))
	fx.draw_set_transform(pos + Vector2(0, 24.0 * (1.0 - squash)), tilt, Vector2(face, squash))
	var dark := Color(0, 0, 0, 0.9)
	var coat := Config.color("dog")
	var legs: Array = DOG_LEGS[pose]
	var tip: Rect2 = DOG_TAIL[1 + int(float(t["age"]) * (24.0 if act == "bark" else 10.0)) % 2]
	for r: Rect2 in DOG_COAT:
		fx.draw_rect(r.grow(3.0), dark)
	for r: Rect2 in legs:
		fx.draw_rect(r.grow(3.0), dark)
	fx.draw_rect((DOG_TAIL[0] as Rect2).grow(3.0), dark)
	fx.draw_rect(tip.grow(3.0), dark)
	fx.draw_rect(DOG_EAR.grow(3.0), dark)
	for r: Rect2 in legs:
		fx.draw_rect(r, coat.darkened(0.2))
	fx.draw_rect(DOG_TAIL[0], coat)
	fx.draw_rect(tip, coat)
	for r: Rect2 in DOG_COAT:
		fx.draw_rect(r, coat)
	fx.draw_rect(Rect2(-16, 4, 28, 4), coat.lightened(0.3))  # light belly
	fx.draw_rect(Rect2(16, -24, 16, 4), coat.lightened(0.3))  # lit top of the head
	fx.draw_rect(Rect2(10, -6, 7, 14), Config.color("bandana"))  # collar
	fx.draw_rect(Rect2(11, 6, 5, 5), Config.color("soldier"))  # its tag
	fx.draw_rect(DOG_EAR, Config.color("dog_dark"))
	fx.draw_rect(Rect2(20, -20, 8, 8), Config.color("text"))  # a big eye...
	fx.draw_rect(Rect2(24, -18, 4, 5), dark)  # ...looking ahead
	fx.draw_rect(Rect2(36, -19, 7, 6), dark)  # nose
	if act != "hop":
		fx.draw_rect(Rect2(29, 0, 6, 8), Config.color("tongue"))  # panting, not snarling
	if float(t["bark_at"]) >= 0.0 and float(t["age"]) - float(t["bark_at"]) < T.DOG_BARK_SHOW:
		# "Woof!": three little lines by its mouth
		var col := Config.color("text")
		fx.draw_line(Vector2(48, -18), Vector2(58, -26), col, 3.0)
		fx.draw_line(Vector2(50, -10), Vector2(62, -10), col, 3.0)
		fx.draw_line(Vector2(48, -2), Vector2(58, 6), col, 3.0)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if float(t["bark_at"]) >= 0.0 and float(t["age"]) - float(t["bark_at"]) < T.DOG_BARK_SHOW:
		# ...and "WOOF!" over its head, so a muted phone still warns. Drawn unflipped (text can't be mirrored), a bit
		# toward the middle of the screen so it never runs off the edge.
		var k := (float(t["age"]) - float(t["bark_at"])) / T.DOG_BARK_SHOW
		var at := pos + Vector2(face * 34.0 - 80.0, -46.0 - 10.0 * k)
		var a := 1.0 if k < 0.7 else (1.0 - k) / 0.3
		fx.draw_string(_font, at + Vector2(2, 2), "WOOF!", HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Color(0, 0, 0, 0.8 * a))
		fx.draw_string(_font, at, "WOOF!", HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Color(Config.color("text"), a))


func _draw_cat(t: Dictionary) -> void:
	# A chunky black ninja cat with a red headband and big white eyes, facing the soldier, outlined in grey so it
	# shows on the night sky. Crouched, the shuriken in its raised paw glints brighter (the warning); then it flings
	# its paw out, and it's gone in a puff.
	var act: String = t["act"]
	if act == "gone":
		return
	var em: Vector2 = t["emitter"]
	var face := 1.0 if _center.x >= em.x else -1.0
	var squash := 0.84 if act == "crouch" else 1.06
	fx.draw_set_transform(em + Vector2(0, 24.0 * (1.0 - squash)), 0.0, Vector2(face, squash))
	var edge := Config.color("cat_edge")
	var body := Config.color("cat")
	var paw := Rect2(10, -6, 22, 8) if act == "throw" else Rect2(10, -10, 9, 12)  # flung out / raised to throw
	var flutter := 2.0 * float(int(float(t["age"]) * 8.0) % 2)
	for r: Rect2 in CAT_SHAPE:
		fx.draw_rect(r.grow(3.0), edge)
	fx.draw_rect(paw.grow(3.0), edge)
	for r: Rect2 in CAT_SHAPE:
		fx.draw_rect(r, body)
	fx.draw_rect(paw, body)
	var red := Config.color("bandana")
	for r: Rect2 in CAT_BAND_TAILS:
		fx.draw_rect(Rect2(r.position + Vector2(0, flutter), r.size), red)
	fx.draw_rect(Rect2(-16, -30, 32, 6), red)  # the headband
	fx.draw_rect(Rect2(-13, -37, 4, 4), Config.color("tongue"))  # pink ear insides
	fx.draw_rect(Rect2(11, -37, 4, 4), Config.color("tongue"))
	fx.draw_rect(Rect2(-6, -22, 8, 8), Config.color("text"))  # big white eyes...
	fx.draw_rect(Rect2(6, -22, 8, 8), Config.color("text"))
	fx.draw_rect(Rect2(-1, -20, 3, 5), body)  # ...looking at him
	fx.draw_rect(Rect2(11, -20, 3, 5), body)
	fx.draw_rect(Rect2(12, -12, 4, 3), Config.color("tongue"))  # a little pink nose
	if act == "crouch":
		var k := clampf(float(t["act_t"]) / T.CAT_CROUCH, 0.0, 1.0)
		var tip := Vector2(16, -12)
		var sz := 4.0 + 10.0 * k
		fx.draw_rect(Rect2(tip - Vector2(sz + 4.0, sz + 4.0), Vector2(sz + 4.0, sz + 4.0) * 2.0), Color(Config.color("text"), 0.25))
		fx.draw_rect(Rect2(tip - Vector2(sz, 2), Vector2(sz * 2.0, 4)), Color.WHITE)
		fx.draw_rect(Rect2(tip - Vector2(2, sz), Vector2(4, sz * 2.0)), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_cannon(t: Dictionary) -> void:
	# Only the cannon's muzzle peeks out of the wall, aimed up along its ball's arc: an iron barrel edged in grey, its
	# fuse fizzing through the warning; at the BOOM it kicks back, then fades away.
	var em: Vector2 = t["emitter"]
	var a := 1.0
	var kick := 0.0
	if t["state"] == "spent":
		a = 1.0 - clampf(float(t["shot_age"]) / T.CANNON_FADE, 0.0, 1.0)
		kick = 10.0 if float(t["shot_age"]) < 0.15 else 0.0
	# Mirrored on the left wall (side -1), so the fuse is on the barrel's inner side, in sight
	fx.draw_set_transform(em - Vector2.from_angle(float(t["aim"])) * kick, float(t["aim"]), Vector2(1.0, float(t["side"])))
	var edge := Color(Config.color("ball_edge"), a)
	for r: Rect2 in BARREL:
		fx.draw_rect(r.grow(3.0), edge)
	for r: Rect2 in BARREL:
		fx.draw_rect(r, Color(Config.color("ball"), a))
	fx.draw_rect(Rect2(-38, -8, 46, 3), edge)  # the lit top of the barrel
	fx.draw_rect(Rect2(12, -12, 3, 24), edge)  # and of the muzzle ring
	if t["state"] == "in":
		# The fuse at the back, fizzing brighter as the BOOM nears
		var k := clampf(float(t["age"]) / float(t["tele"]), 0.0, 1.0)
		var tip := Vector2(-30, -16)
		var sz := 4.0 + 8.0 * k * (0.6 + 0.4 * _flicker(t))
		fx.draw_rect(Rect2(tip - Vector2(sz + 4.0, sz + 4.0), Vector2(sz + 4.0, sz + 4.0) * 2.0), Color(Config.color("fire"), 0.3))
		fx.draw_rect(Rect2(tip - Vector2(sz, 2), Vector2(sz * 2.0, 4)), Config.color("fire"))
		fx.draw_rect(Rect2(tip - Vector2(2, sz), Vector2(4, sz * 2.0)), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_round(at: Vector2, r: float, fill: Color, edge: Color, shade: Color) -> void:
	# A chunky ball of radius r (a cannon ball, a snowball): an outlined octagon of two blocks, shaded low on one side
	# and lit high on the other
	for q: Rect2 in ROUND:
		fx.draw_rect(Rect2(at + q.position * (r + 3.0), q.size * (r + 3.0)), edge)
	for q: Rect2 in ROUND:
		fx.draw_rect(Rect2(at + q.position * r, q.size * r), fill)
	fx.draw_rect(Rect2(at + Vector2(0.1, 0.25) * r, Vector2(0.5, 0.4) * r), shade)
	fx.draw_rect(Rect2(at + Vector2(-0.55, -0.6) * r, Vector2(0.35, 0.3) * r), Color(1, 1, 1, 0.8))


func _draw_rock(at: Vector2, rot: float, scale: float) -> void:
	# A lumpy grey rock, tumbling: dark outline, lit top-left, shaded bottom-right. Small rocks and chips are the same
	# rock drawn smaller.
	fx.draw_set_transform(at, rot, Vector2(scale, scale))
	var dark := Color(0, 0, 0, 0.9)
	var grey := Config.color("rock")
	for r: Rect2 in ROCK_SHAPE:
		fx.draw_rect(r.grow(3.0 / scale), dark)
	for r: Rect2 in ROCK_SHAPE:
		fx.draw_rect(r, grey)
	fx.draw_rect(Rect2(-12, -10, 12, 6), Config.color("missile"))
	fx.draw_rect(Rect2(-9, -16, 10, 4), Config.color("missile"))
	fx.draw_rect(Rect2(0, 6, 14, 6), grey.darkened(0.45))
	fx.draw_rect(Rect2(-6, -2, 6, 4), grey.darkened(0.45))  # a crack-like pit
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_trickle(t: Dictionary) -> void:
	# A rock about to break loose: grit and pebbles trickling down from where it will fall, thickening as it nears
	var p: Vector2 = t["pos"]
	var k := 1.0 - clampf(float(t["wait"]) / T.ROCK_WARN, 0.0, 1.0)
	var col := Color(Config.color("muted"), 0.5 + 0.5 * k)
	for i in 4:
		var fall := fmod(float(t["age"]) * 140.0 + i * 13.0, 46.0)  # each speck drops, then starts again at the top
		var sz := 4.0 + 3.0 * k
		fx.draw_rect(Rect2(p + Vector2((i - 1.5) * 9.0, fall - 8.0) - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), col)
	fx.draw_rect(Rect2(p + Vector2(-14, -12), Vector2(28, 6)), Color(Config.color("rock"), 0.6 * k))  # a crumbly lip


func _draw_frost() -> void:
	# A frozen shield: an icy white-blue crust over the arc with twinkling frost, melting away at the very end
	var a := clampf(frozen / 0.3, 0.0, 1.0)
	var half := T.SHIELD_HALF_ARC
	fx.draw_arc(_center, T.SHIELD_RADIUS, aim - half - 0.03, aim + half + 0.03, 24, Color(Config.color("ice"), 0.85 * a), 18.0)
	fx.draw_arc(_center, T.SHIELD_RADIUS + 3.0, aim - half * 0.85, aim + half * 0.85, 24, Color(1, 1, 1, 0.7 * a), 5.0)
	for i in 5:
		var at := _center + Vector2.from_angle(aim + half * 0.9 * (i / 2.0 - 1.0)) \
			* (T.SHIELD_RADIUS + (12.0 if i % 2 == 0 else -10.0))
		var sz := 3.0 + 5.0 * (0.5 + 0.5 * sin(_clock * 9.0 + i * 2.1))
		fx.draw_rect(Rect2(at - Vector2(sz, 1.5), Vector2(sz * 2.0, 3)), Color(1, 1, 1, a))
		fx.draw_rect(Rect2(at - Vector2(1.5, sz), Vector2(3, sz * 2.0)), Color(1, 1, 1, a))


func _draw_shuriken(t: Dictionary) -> void:
	# A small grey 4-point throwing star, spinning, dark-edged, with a hole in the middle: rects only, cheap to draw
	fx.draw_set_transform(t["pos"], float(t["age"]) * T.SHURIKEN_SPIN, Vector2(1.15, 1.15))
	for r: Rect2 in STAR:
		fx.draw_rect(r.grow(2.5), Color(0, 0, 0, 0.85))
	for r: Rect2 in STAR:
		fx.draw_rect(r, Config.color("missile"))
	fx.draw_rect(Rect2(-2, -11, 4, 5), Config.color("text"))  # a glint on one arm
	fx.draw_rect(Rect2(-3, -3, 6, 6), Color(0, 0, 0, 0.85))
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
