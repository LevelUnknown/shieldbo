extends Node2D
## ============================================================================================================
## SHIELDBO: one soldier on a jungle ridge, one energy shield. Drag to turn the shield and block what flies in:
## missiles, accelerating rockets, telegraphed lasers, weaving Tesla bolts, then (D-114) bouncing grenades,
## machine-gun bursts and homing missiles that sneak round the shield, then (D-121) arrow volleys, attack dogs and
## ninja cats, and the heavy wave: cannon balls, snowballs (they freeze the shield, never hurt), rockfalls and fire
## arrows, and (D-124) paper planes, boomerangs, bowling balls, coconut monkeys, water balloons, bee swarms, lightning
## clouds and custard pies (they blind, never hurt). After every 5th wave a boss fight (D-125, game/boss.gd); from
## wave 6 power-ups (D-126, game/powerups.gd) fall in the supply crate's slot. Blocked missiles and rockets go awry
## and blow up in mid-air (D-134), setting off threats near them (D-135); on waves 8, 13, 18... a UFO lifts him in a
## tractor beam (D-136, game/ufo.gd). A clean block sends the threat back and scores; three hits and the soldier is down. Supply crates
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
##                                 │   ├─ ufo     (the UFO event, D-136: behind him, its beam too)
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
const Boss = preload("res://game/boss.gd")
const PowerUps = preload("res://game/powerups.gd")
const Ufo = preload("res://game/ufo.gd")
const Freeze = preload("res://game/freeze.gd")
# Shapes for the new threats, built once here instead of as fresh arrays every frame
const NADE_OUTLINE := [Rect2(-11, -13, 22, 28), Rect2(-14, -9, 28, 20), Rect2(-7, -20, 14, 9), Rect2(2, -18, 9, 17)]
const CRATE_DOME := [Rect2(-14, -16, 28, 6), Rect2(-26, -10, 52, 8), Rect2(-32, -2, 64, 10)]
const CRATE_HEM := [-32.0, -10.0, 12.0]  # x of each scallop under the canopy
const CRATE_CORDS := [Vector2(-30, -12), Vector2(0, 0), Vector2(30, 12)]  # canopy x -> box x for each cord
const CRATE_FRAME := [Rect2(-22, 26, 44, 4), Rect2(-22, 66, 44, 4), Rect2(-22, 26, 4, 44), Rect2(18, 26, 4, 44)]
const NEVER_CLEARED := ["laser", "burst", "crate", "arrows", "cannon", "rockfall", "monkey", "swarm", "cloud"]  # take_hit
	# never sweeps these away: emitters far off at the edges, and a bee swarm's invisible leader
const CUSTOM := ["arrows", "arrow", "dog", "cat", "cannon", "ball", "snowball", "rockfall", "rock", "chip",
	"plane", "boomerang", "bowl", "monkey", "coconut", "shell", "balloon", "drop", "swarm", "bee", "cloud", "pie"]  # these
	# move and collide in their own functions (see _update_threats)
const DEBRIS := ["chip", "shell", "drop"]  # harmless bits flying off: a rock's chips, coconut halves, balloon droplets
const SILENT := ["rockfall", "swarm"]  # invisible controllers: nothing to pop at game over
const ANIMALS := ["dog", "cat", "monkey", "bee"]  # never popped or swept away: they run off or vanish in a puff (D-122)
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
# Round A's shapes (D-124), all rects, facing right (+x) where they have a front, their middle at (0, 0).
const PLANE_TOP := [Rect2(-18, -12, 10, 10), Rect2(-8, -9, 10, 7), Rect2(2, -6, 8, 4), Rect2(10, -3, 10, 3)]  # the
	# near wing, white; the far wing (PLANE_LOW) is the same stepped triangle mirrored, in shadow
const PLANE_LOW := [Rect2(-18, 2, 10, 10), Rect2(-8, 2, 10, 7), Rect2(2, 2, 8, 4), Rect2(10, 0, 10, 3)]
const BOOM_ARMS := [Rect2(-10, -10, 26, 9), Rect2(-10, -10, 9, 26)]  # an L of two wooden arms, spinning
const PALM := [Rect2(-34, 10, 28, 8), Rect2(6, 10, 28, 8), Rect2(-26, 2, 18, 8), Rect2(8, 2, 18, 8), Rect2(-8, 6, 16, 18)]
	# the monkey's palm tuft: fronds either side and its stubby top, drawn in front of the monkey
const MONKEY_FUR := [Rect2(-12, -34, 24, 24), Rect2(-19, -28, 7, 10), Rect2(12, -28, 7, 10), Rect2(-10, -12, 20, 18)]
	# head, ears, body
const SHELL := [Rect2(-10, -2, 20, 9), Rect2(-7, 7, 14, 4)]  # half a coconut, cut side up
const BOWL_HOLES := [Vector2(5, -9), Vector2(-3, -12), Vector2(-9, -5)]  # finger holes, turned as the ball rolls
const COCO_EYES := [Vector2(-4, -3), Vector2(3, -4), Vector2(0, 3)]  # a coconut's three dark "eyes"
const BEE_OFFSETS := [Vector2(0, 0), Vector2(26, -10), Vector2(-26, -10), Vector2(14, 18), Vector2(-14, 18),
	Vector2(0, -26)]  # where each bee flies in the swarm, round its middle
const CLOUD_SHAPE := [Rect2(-46, -6, 92, 22), Rect2(-32, -20, 36, 16), Rect2(-6, -28, 34, 24), Rect2(24, -14, 24, 12),
	Rect2(-52, 2, 16, 12)]  # a lumpy storm cloud
const PIE_SHAPE := [Rect2(-16, 4, 32, 7), Rect2(-15, -3, 30, 8), Rect2(-13, -9, 26, 7), Rect2(-9, -13, 8, 5),
	Rect2(2, -12, 7, 4)]  # tin, crust, cream, cream blobs (the cherry goes on top)
const SPLAT_SHAPE := [Rect2(-36, -28, 72, 56), Rect2(-48, -16, 96, 32), Rect2(-24, -40, 48, 80), Rect2(-30, 24, 10, 30),
	Rect2(6, 26, 8, 42), Rect2(28, 18, 9, 24), Rect2(40, -36, 14, 14), Rect2(-58, 20, 12, 12), Rect2(-10, -58, 12, 12)]
	# a custard splat on the screen (drawn 3x): the blob, its drips and flecks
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
var boss: Boss = Boss.new()  # the boss fight (D-125): drawn under the threats, its HP bar on the overlay
var power: PowerUps = PowerUps.new()  # the power-ups' timers and drawing (D-126)
var ufo: Ufo = Ufo.new()  # the UFO event (D-136): drawn behind the soldier and the threats
var lift := 0.0  # how high the UFO's beam holds him (public: the smoke test reads it)
var ufo_bonus := 0  # the last UFO bonus paid (public: the smoke test reads it)
var _lift_v := 0.0  # dropped by the beam: how fast he's falling
var _ufo_wave := 0  # the wave that has had its UFO (one a wave)
var _ufo_shot_in := 0.0  # the beam's next shot
var _base_center := Vector2(360, 1070)  # the shield centre with him on the ground
var fights := 0  # boss fights so far this run
var boss_bonus := 0  # the last boss bonus paid (public: the smoke test reads it)
var _spawn_hold := 0.0  # how long the next threat from the mix has been held for spacing (D-128)
var _pending_kind := ""  # ...and what it is (it stays the same kind while it's held)...
var _retry_in := 0.0  # ...and when it's tried again (every SPAWN_RETRY)
var spacing_moved := 0  # threats sent from another angle, held, or emitters held, for spacing (the tests read these)
var spacing_held := 0
var _gclock := 0.0  # game seconds (slowed by slow motion, like the threats): when things landed
var _landed: Array = []  # [when, angle] of recent blocks: an instant shot (laser, bolt) won't fire just after one
                         # far round the ring (D-128)
var _arr: Array = []  # every arrival coming up ([from, to, angle], _predict), worked out once a frame...
var _arr_src: Array = []  # ...and whose each one is
var _arr_ok := false  # (false: work them out again: a new frame, a new threat, a shot fired)
var _arr_born := 0
var _reward_due := false  # a boss was just beaten: drop its reward parachute after this frame's threat loop

var _rect := Rect2(0, 0, 720, 1280)
var _center := Vector2(360, 1070)  # the shield's centre = the soldier's shoulders
var _spawn_in := 0.6
var _wave_time := 0.0
var _break_left := 0.0
var _banner := {}  # {text, sub, sub_col, age} while a "WAVE N" banner is showing
var _intro := ""  # D-116: the kind this wave unlocked, waiting to make its entrance alone
var _intro_alone := false  # ...and it's in the air now: the normal mix waits until it's dealt with
var _intro_paused := 0.0  # how long this wave's clock has been paused for that solo entrance (at most INTRO_PAUSE_MAX)
var _crate_in := -1.0  # seconds until the next supply crate (counts down only while he's hurt; < 0: not drawn yet)
var _sparks: Array[Dictionary] = []  # little bursts: {pos, age, col, ang}
var _pops: Array[Dictionary] = []  # floating "+1" text from crates: {pos, age, text, col, cross}
var _born: Array[Dictionary] = []  # bullets, arrows and shurikens fired this frame, added after the threat loop
                                   # (reused, never reallocated)
var _rings: Array[Dictionary] = []  # the red flash ring on a hit: {age}
var _puffs: Array[Dictionary] = []  # smoke puffs where a ninja cat pops in or out: {pos, age}
var _smoke: Array[Dictionary] = []  # smoke trails behind deflects going awry and a crashing UFO: {pos, age} (capped)
var _booms: Array[Dictionary] = []  # an explosion's white flash: {pos, age}
var _font: Font  # for the dog's "WOOF!", looked up once
var frozen := 0.0  # seconds the shield stays frozen after a snowball (public: the smoke test reads it)
var splat := 0.0  # seconds left of a custard pie's cream on the screen (public: the smoke test reads it)
var cream := 0.0  # seconds left of cream on the shield after a blocked pie (public: the smoke test reads it)
var _splat_at := Vector2.ZERO
var _shake := 0.0
var _hint_t := 0.0
var _clock := 0.0  # for flicker and pulses
var _safe_top := 0.0  # UI.safe_top() asks the OS: cached on layout, not called every frame
var _dragged := false  # the player has really aimed: touched, dragged, or hovered the shield well off straight up
var _touch := -1  # the finger we follow; a second finger is ignored until this one lifts
var _onboard_side := 1.0  # onboarding missiles alternate left / right
var rng := RandomNumberGenerator.new()
var show_fps := false  # F3 or ?fps on the web: the frame rate and the freeze recorder's panel (D-139)
var freeze: Freeze = Freeze.new()  # the freeze recorder (D-139): watches the mouse, never changes aiming
# Web: the browser shows the system cursor a frame or two ahead of the game's own drawing, so the shield seems to
# drag behind it. While playing with a mouse we hide it and draw our own crosshair in the same frame as the shield.
var _reticle_on := OS.has_feature("web")
var _mouse_seen := false  # the last pointer was a real mouse (not a finger)
var _mouse_at := Vector2.ZERO
var _pointer := Vector2.INF  # where the finger or mouse last aimed from (INF: keys or no pointer): re-aimed when he
                             # moves (a UFO's lift), so a still finger never leaves the shield on a stale angle (D-131)
var _cursor_hidden := false  # a frame-rate readout: the web build with ?fps in the address, or F3 anywhere
var _fps_log_t := 0.0

enum Fly { NONE, BLOCKED, REACHED, GROUND, GONE }  # what happened to a falling thing this frame (_fly)


func _ready() -> void:
	# main.gd is PROCESS_MODE_ALWAYS (so Esc works while paused) and we'd inherit it: opt back in to pausing
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		show_fps = bool(JavaScriptBridge.eval("new URLSearchParams(window.location.search).has('fps')", true))
	add_child(world)
	world.add_child(ufo)  # first: its tractor beam shines behind the soldier and his shield, not over them
	world.add_child(soldier)
	world.add_child(shield)
	world.add_child(boss)
	world.add_child(fx)
	add_child(overlay)
	boss.spawner = spawn
	boss.clear_check = _boss_clear
	boss.rng = rng  # one random stream for the whole run: reproducible from a seed
	boss.defeated.connect(_on_boss_defeated)
	boss.escaped.connect(_on_boss_escaped)
	power.shield = shield
	ufo.smoke = _add_smoke
	ufo.boom = _explode
	ufo.downed.connect(_on_ufo_downed)
	ufo.bored.connect(_on_ufo_bored)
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
	_base_center = Vector2(_rect.get_center().x, ground_y - T.SHIELD_CENTER_UP)
	_center = _base_center - Vector2(0, lift)  # (a UFO's beam may be holding him up)
	_safe_top = UI.safe_top()
	soldier.layout(_rect, ground_y)
	shield.position = _center
	boss.layout(_rect, _base_center, _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR)
	ufo.layout(_rect, _base_center, ground_y)


# ---------------------------------------------------------------- the contract
func start() -> void:
	freeze.reset()
	rng.randomize()
	_crate_in = -1.0  # drawn when crates start (wave 3), not now: a test may seed rng first, and then a run replays
	running = true


func continue_game() -> void:
	freeze.reset()
	continued = true
	hp = 1
	clear_threats()
	soldier.reset()
	shield.modulate = Color.WHITE
	invuln = T.CONTINUE_GRACE
	frozen = 0.0
	splat = 0.0
	cream = 0.0
	power.clear()
	boss.hold(T.CONTINUE_GRACE)  # a boss fight resumes where it was, after the same grace (its held attack dropped)
	_boss_music(boss.active and boss.act != "explode" and boss.act != "leave")  # whichever music fits now
	ufo.leave()  # a UFO that was holding him goes, and he's back on the ground (D-136)
	_set_lift(0.0)
	_lift_v = 0.0
	_pending_kind = ""  # nothing from before the fall still waiting to come in
	_spawn_hold = 0.0
	_landed.clear()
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
	_pointer = Vector2.INF


func clear_threats() -> void:
	threats.clear()
	_landed.clear()
	_arr_ok = false


# ---------------------------------------------------------------- input
## Every real mouse move, before the GUI sees it: only for the freeze recorder (D-139). It never aims.
func _input(e: InputEvent) -> void:
	if running and e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION:
		freeze.saw_input((e as InputEventMouseMotion).position, wave, _clock)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_F3:
		show_fps = not show_fps  # frame-rate readout and the freeze recorder's panel on/off
		return
	if not running:
		return
	if e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION:
		freeze.saw_unhandled((e as InputEventMouseMotion).position)
	# Touch and mouse both just set where the finger is. Touch also arrives as an emulated mouse event, which is
	# harmless: setting the same target twice changes nothing.
	var at := Vector2.INF
	var real := true  # a press or drag, not a hovering mouse
	if e is InputEventScreenTouch:
		_mouse_seen = false  # a finger: no crosshair
		var st := e as InputEventScreenTouch
		if st.pressed and _touch == -1:
			_touch = st.index
			at = st.position
		elif not st.pressed and st.index == _touch:
			_touch = -1
			_pointer = Vector2.INF  # lifted: the shield stays where it was
	elif e is InputEventScreenDrag:
		if (e as InputEventScreenDrag).index == _touch:
			at = e.position
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		at = e.position
	elif e is InputEventMouseMotion:
		at = e.position
		real = (e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0
		if e.device != InputEvent.DEVICE_ID_EMULATION:  # a real mouse, not a finger's copy
			_mouse_seen = true
			_mouse_at = get_canvas_transform().affine_inverse() * e.position
	if at == Vector2.INF:
		return
	at = get_canvas_transform().affine_inverse() * at
	_pointer = at
	aim_target = _aim_for(at)
	# A press or drag has aimed; so has a mouse or trackpad hovering the shield well off straight up (the web plays by
	# hovering, and the onboarding hand must fade for those players too, not just resting where the cursor came in)
	if real or (_mouse_seen and absf(aim_target + PI / 2.0) > T.HOVER_AIMED):
		_dragged = true


## Where the shield points for a pointer at `at`.
func _aim_for(at: Vector2) -> float:
	# The shield points at the finger or pointer (D-101), with one rule for down by the soldier (D-131), where fingers
	# rest on him and trackpads rest in the grass: a pointer lower than a "lift" line counts as if it were on it. The
	# line is AIM_LIFT above his shoulders straight above him and comes down to them AIM_REACH to either side. So on
	# him, beside him or in the grass only left-right matters: straight below him is straight up (never a flip),
	# AIM_REACH to a side lays the shield flat (about 1 cm on a phone: it all plays in a small area round him), and
	# going lower never changes the aim. Higher up, and on the shield's own ring, it points exactly at the pointer.
	# One formula, so nothing jumps anywhere, and no dead zone (a finger on him works).
	var v := at - _center
	v.y = minf(v.y, -T.AIM_LIFT * maxf(0.0, 1.0 - absf(v.x) / T.AIM_REACH))
	return _clamp_aim(v.angle())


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
		_pointer = Vector2.INF  # keys aim now: a lift won't re-aim from an old pointer
	elif Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		aim_target = -PI / 2.0
		_dragged = true
		_pointer = Vector2.INF


func _show_crosshair(on: bool) -> void:
	if not _reticle_on or on == _cursor_hidden:
		return
	_cursor_hidden = on
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if on else Input.MOUSE_MODE_VISIBLE
	overlay.queue_redraw()  # now, not next frame: paused, the loop won't redraw and a stale cross would stay drawn


func _notification(what: int) -> void:
	# In a browser, switching tab or clicking outside the game loses the key-up, so a held arrow would stay "down"
	# and pin the shield to one side. Release the aiming keys whenever the window loses focus.
	# The finger's lift can be lost the same way (or eaten by the pause screen): forget it, or the first tap after an
	# auto-pause would be ignored as a "second finger".
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch = -1
	# The system cursor comes back on the pause menu, the game over card, when leaving the game or the canvas
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED or what == NOTIFICATION_WM_MOUSE_EXIT \
			or what == NOTIFICATION_WM_MOUSE_ENTER or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		freeze.reset()  # a gap in the mouse's moves is expected here: not a freeze
		if show_fps:
			overlay.queue_redraw()  # (paused: the panel lists all of them)
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_seen = false  # the cross comes back with the next mouse move over the game, where the mouse really is
		_show_crosshair(false)
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for k: Key in AIM_KEYS:
			if Input.is_physical_key_pressed(k):
				var up := InputEventKey.new()
				up.physical_keycode = k
				up.keycode = k
				up.pressed = false
				Input.parse_input_event(up)


func _clamp_aim(a: float) -> float:
	# Keep the shield in the upper half (plus a little below the horizon). A point below-left gives an angle near +PI
	# (aim_at() in the tests; and a pointer level with his shoulders far left, where the lift is 0, can give +PI too):
	# shift it to near -PI so the allowed range is one continuous stretch from -PI-pad to +pad. Keep this wrap.
	if a > PI / 2.0:
		a -= TAU
	return clampf(a, -PI - T.AIM_CLAMP_PAD, T.AIM_CLAMP_PAD)


# ---------------------------------------------------------------- the loop
func _process(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)  # a hitch never teleports a missile through the shield
	_clock += delta
	if _reticle_on:
		# Over the pause button (any HUD button) the normal pointer comes back (D-132): the button eats the mouse moves,
		# so our crosshair would freeze at its edge while the real cursor, hidden, went on to the button unseen. Whenever
		# the cross goes away we forget the mouse: it comes back with the next move that reaches the game, which also
		# says where it is (never at a stale spot, e.g. after RESUME or CONTINUE clicked somewhere else).
		if not running or get_viewport().gui_get_hovered_control() != null:
			_mouse_seen = false
		_show_crosshair(running and _mouse_seen)
	if running and not OS.has_feature("mobile"):
		freeze.tick(delta, wave, _clock, get_viewport().gui_get_hovered_control())
	if show_fps:
		_fps_log_t += delta
		if _fps_log_t >= 1.0:
			_fps_log_t = 0.0
			print("fps %d" % Engine.get_frames_per_second())  # also in the browser console, to compare machines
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
		splat = maxf(0.0, splat - dt)
		cream = maxf(0.0, cream - dt)
		power.update(dt)
		# Slow motion (D-126) slows every threat, spawn and the boss; the soldier, his shield and the effects run on
		var tdt := dt * power.time_scale()
		_gclock += tdt
		_arr_ok = false  # everything has moved: arrivals are worked out again (once) this frame
		boss.update(tdt, dt)
		if boss.active and boss.act == "done":
			boss.active = false
			_boss_music(false)  # (already back on the game music since the win or the escape: this is a safety net)
			_next_wave()  # beaten or gone: on to the wave after the boss
		ufo.update(tdt)
		_update_lift(dt)
		_update_waves(tdt)
		_update_threats(tdt)
		if _reward_due:
			_reward_due = false
			if running:  # (no parachute over the game over card if he fell in the same frame)
				_reward_drop()
		if invuln > 0.0:
			invuln -= dt
			# Blink at 12 Hz while nothing can hurt him
			soldier.body.visible = invuln <= 0.0 or int(invuln * 24.0) % 2 == 0
	else:
		ufo.update(dt)  # one leaving when he fell flies on off under the game over card...
		_update_lift(dt)  # ...and he drops to the ground
	fx.queue_redraw()
	overlay.queue_redraw()


func _age_effects(dt: float) -> void:
	# Effects keep going after the soldier falls, so the last moment plays out under the game over card
	for s in _sparks:
		s["age"] += dt
	_sparks = _sparks.filter(func(s: Dictionary) -> bool: return s["age"] < 0.3)
	if _sparks.size() > T.SPARKS_MAX:
		_sparks = _sparks.slice(_sparks.size() - T.SPARKS_MAX)  # (chain reactions can make a lot: the oldest go)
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
	i = _smoke.size() - 1
	while i >= 0:  # the same for smoke trails and explosion flashes
		_smoke[i]["age"] += dt
		if _smoke[i]["age"] >= T.SMOKE_TIME:
			_smoke.remove_at(i)
		i -= 1
	i = _booms.size() - 1
	while i >= 0:
		_booms[i]["age"] += dt
		if _booms[i]["age"] >= T.BOOM_TIME:
			_booms.remove_at(i)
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


## Drops come a little less often in later waves (D-129): DROP_LATER seconds more per wave after DROP_LATER_FROM, up
## to DROP_LATER_MAX, so a long run is decided by skill, not by healing.
func _drop_later() -> float:
	return minf(T.DROP_LATER_MAX, T.DROP_LATER * maxf(0.0, wave - T.DROP_LATER_FROM))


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


## Something for deflects to home in on right now: a boss in its fight, or a UFO holding him in its beam.
func _enemy_up() -> bool:
	return boss.fighting() or ufo.holding()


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



## How long the current wave lasts: WAVE_LENGTH, and WAVE_LENGTH_LATE from wave LATE_FROM on (D-124).
func wave_length() -> float:
	return T.WAVE_LENGTH if wave < T.LATE_FROM else T.WAVE_LENGTH_LATE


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


## How much faster than at the start things fly this wave: SPEED_STEP more a wave up to SPEED_CAP, then (the ramp goes
## on, D-129) SPEED_STEP_LATE more a wave after SPEED_LATE_FROM, up to SPEED_CAP_LATE.
func _speed_mult() -> float:
	var m := minf(T.SPEED_CAP, 1.0 + T.SPEED_STEP * maxf(0.0, wave - 2))
	return minf(T.SPEED_CAP_LATE, m + T.SPEED_STEP_LATE * maxf(0.0, wave - T.SPEED_LATE_FROM))


## The arrival gap this wave (D-128): ARRIVAL_GAP, shrinking to ARRIVAL_GAP_LATE over waves GAP_SHRINK_FROM..TO, and on
## at the same rate down to ARRIVAL_GAP_FLOOR.
func _gap() -> float:
	var k := maxf(0.0, float(wave - T.GAP_SHRINK_FROM) / float(T.GAP_SHRINK_TO - T.GAP_SHRINK_FROM))
	return maxf(T.ARRIVAL_GAP_FLOOR, lerpf(T.ARRIVAL_GAP, T.ARRIVAL_GAP_LATE, k))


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


## The launch velocity that carries a thrown thing from `from` to `to` in `secs` under gravity g.
func _lob(from: Vector2, to: Vector2, secs: float, g: float) -> Vector2:
	return Vector2((to.x - from.x) / secs, (to.y - from.y) / secs - 0.5 * g * secs)


func _ground_y() -> float:
	return _center.y + T.SHIELD_CENTER_UP + lift  # (the ground stays put when a UFO lifts him)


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


## An angle on the continuous stretch the shield's aim uses (an angle just below flat on the left is near -PI, not
## +PI): clamping to the spawn band needs it.
func _unwrap(a: float) -> float:
	return a - TAU if a > PI / 2.0 else a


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


func _shield_covers(angle: float) -> bool:
	return absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC * power.arc() + T.BLOCK_GRACE  # wider if golden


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


## How far from `from` along dir until it leaves box.
func _ray_from(from: Vector2, dir: Vector2, box: Rect2) -> float:
	var d := INF
	if dir.x > 0.001:
		d = minf(d, (box.end.x - from.x) / dir.x)
	elif dir.x < -0.001:
		d = minf(d, (box.position.x - from.x) / dir.x)
	if dir.y < -0.001:
		d = minf(d, (box.position.y - from.y) / dir.y)
	elif dir.y > 0.001:
		d = minf(d, (box.end.y - from.y) / dir.y)
	return maxf(0.0, d) if d < INF else 600.0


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


## A puff of smoke in a trail (capped at SMOKE_MAX: the oldest goes).
func _add_smoke(at: Vector2) -> void:
	if _smoke.size() >= T.SMOKE_MAX:
		_smoke.remove_at(0)
	_smoke.append({"pos": at, "age": 0.0})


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


## Blocked, or it just bit him, or a hit swept the area: the dog is knocked back in a hop, lands and runs off.
func _dog_knock(t: Dictionary) -> void:
	t["state"] = "out"  # harmless from here on, and it no longer holds up the next spawn
	t["act"] = "hop"
	t["act_t"] = 0.0
	t["g"] = T.DOG_GRAVITY
	t["vel"] = Vector2(float(t["side"]) * T.DOG_KNOCK_VX, -T.DOG_KNOCK_VY)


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


## The spot a ninja cat sits at in direction `a` from the shield centre: inside the edge, below the HUD.
func _cat_point(a: float) -> Vector2:
	var dir := Vector2.from_angle(a)
	return _center + dir * _edge_dist(dir, T.CAT_INSET, T.CAT_TOP_PAD)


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


func _bowl_knock(t: Dictionary) -> void:
	t["state"] = "out"
	t["act"] = "knock"
	t["act_t"] = 0.0
	t["g"] = T.BOWL_GRAVITY
	t["vel"] = Vector2(float(t["side"]) * T.BOWL_KNOCK_VX, -T.BOWL_KNOCK_VY)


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


func _splash(at: Vector2, dir: Vector2, col: String) -> void:
	Audio.sfx("click", 1.7, -4.0)  # splash
	for k in 3:
		_born.append({"kind": "drop", "pos": at, "age": 0.0, "state": "out", "r": 0.0, "phase": 0.0, "col": col,
			"vel": dir.rotated((k - 1) * 0.7) * T.DROP_SPEED, "g": 900.0, "rot": 0.0, "spin": 0.0})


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


## A bee buzzes off, away from the soldier: harmless from now on (D-122: never hurt, never deleted on screen).
func _bee_off(t: Dictionary) -> void:
	var away := ((t["pos"] as Vector2) - _center).normalized().rotated(rng.randf_range(-0.6, 0.6))
	t["state"] = "out"
	t["vel"] = away * T.BEE_BUZZ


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


## A zig-zag of 7 points from a to b, kinked sideways at random: the bolt and its preview (built once per cloud).
func _zigzag(a: Vector2, b: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var side := (b - a).normalized().orthogonal()
	for i in 7:
		var k := i / 6.0
		var kink := 0.0 if i == 0 or i == 6 else rng.randf_range(-16.0, 16.0)
		pts.append(a.lerp(b, k) + side * kink)
	return pts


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


## The teaching crate meets the shield: it shimmers through instead of bursting.
func _crate_shimmer(t: Dictionary, at: Vector2) -> void:
	t["shimmer"] = t["age"]
	for i in 6:
		var col := Config.color("shield") if i % 2 == 0 else Config.color("text")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": -PI / 2.0 + (i - 2.5) * 0.45})


func _crate_burst(at: Vector2, text: String = "+1") -> void:
	# Blocked a friend: it bursts and is lost. No HP lost and the streak stands; losing the heal (or the power-up) is
	# the cost, shown by its own dull pop (not the hit sound: nothing hurt him) and a greyed, crossed-out "+1" (or
	# the power's name) where it burst.
	Audio.sfx("click", 0.6)
	_pops.append({"pos": at, "age": 0.0, "text": text, "col": Config.color("muted"), "cross": true})
	for i in 8:
		var col := Config.color("text") if i % 2 == 0 else Config.color("soldier")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": TAU * i / 8.0 + rng.randf_range(-0.2, 0.2)})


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
	var smoke := Config.color("muted")
	for p in _smoke:
		# Smoke trails (D-134): a grey block growing and fading where the deflect was a moment ago
		var k: float = p["age"] / T.SMOKE_TIME
		var sz := 8.0 + 16.0 * k
		fx.draw_rect(Rect2((p["pos"] as Vector2) - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), Color(smoke, 0.6 * (1.0 - k)))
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
			"plane":
				_draw_plane(t)
			"boomerang":
				_draw_boomerang(t)
			"bowl":
				_draw_bowl(t)
			"monkey":
				_draw_monkey(t)
			"coconut":
				_draw_coconut(t["pos"], float(t["rot"]))
			"shell":
				_draw_shell(t)
			"balloon":
				_draw_balloon(t)
			"drop":
				var c: Color = Config.color(t["col"])
				fx.draw_rect(Rect2((t["pos"] as Vector2) - Vector2(6, 6), Vector2(12, 12)), Color(0, 0, 0, 0.7))
				fx.draw_rect(Rect2((t["pos"] as Vector2) - Vector2(4, 4), Vector2(8, 8)), c)
			"bee":
				_draw_bee(t)
			"cloud":
				_draw_cloud(t)
			"pie":
				_draw_pie(t["pos"], float(t["rot"]))
	if frozen > 0.0:
		_draw_frost()
	if cream > 0.0:
		_draw_cream()
	for b in _booms:
		# A mid-air explosion's flash (D-134): a white-hot block in a fire-coloured one, shrinking away
		var k: float = b["age"] / T.BOOM_TIME
		var w := 54.0 * (1.0 - 0.5 * k)
		var c: Vector2 = b["pos"]
		fx.draw_rect(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), Color(Config.color("fire"), 0.8 * (1.0 - k)))
		fx.draw_rect(Rect2(c - Vector2(w, w) * 0.3, Vector2(w, w) * 0.6), Color(1, 1, 1, 1.0 - k))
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
			var sz := 52 if (p["text"] as String).length() <= 3 else 36  # "+1" big, a power-up's name smaller
			var at: Vector2 = p["pos"] + Vector2(-200, -50.0 * k)
			var a := 1.0 if k < 0.5 else 1.0 - (k - 0.5) / 0.5
			fx.draw_string(font, at + Vector2(3, 3), p["text"], HORIZONTAL_ALIGNMENT_CENTER, 400, sz, Color(0, 0, 0, 0.8 * a))
			fx.draw_string(font, at, p["text"], HORIZONTAL_ALIGNMENT_CENTER, 400, sz, Color(p["col"], a))
			if p.get("cross", false):
				# A heal (or a power-up) that was lost: struck through
				var mid := at + Vector2(200, -18)
				fx.draw_line(mid + Vector2(-34, 10), mid + Vector2(34, -10), Color(0, 0, 0, 0.8 * a), 9.0)
				fx.draw_line(mid + Vector2(-32, 9), mid + Vector2(32, -9), Color(p["col"], a), 5.0)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _flicker(t: Dictionary) -> float:
	# 0..1, changes every 1/20 s: the NES-style flame flicker
	return fposmod(sin(floorf(_clock * 20.0) * 12.9898 + float(t["phase"]) * 78.233) * 43758.5453, 1.0)


## Which way to draw a missile or rocket: along its flight, or tumbling once a deflect has gone awry (D-134).
func _heading(t: Dictionary) -> float:
	return float(t["spin_ang"]) if t.has("spin_ang") else (t["vel"] as Vector2).angle()


func _draw_missile(t: Dictionary) -> void:
	fx.draw_set_transform(t["pos"], _heading(t), Vector2(1.3, 1.3))  # the smallest threat: drawn a bit bigger
	var trail := 10.0 + 10.0 * _flicker(t)
	fx.draw_rect(Rect2(-13.0 - trail, -4, trail, 8), Config.color("fire"))
	fx.draw_rect(Rect2(-13.0 - trail * 0.5, -2, trail * 0.5, 4), Color(1, 1, 0.75))
	fx.draw_rect(Rect2(-15, -6, 32, 12), Color(0, 0, 0, 0.85))  # outline
	fx.draw_rect(Rect2(-13, -4, 26, 8), Config.color("missile"))
	fx.draw_rect(Rect2(-13, -8, 6, 16), Config.color("missile").darkened(0.3))  # fins
	fx.draw_rect(Rect2(9, -4, 6, 8), Config.color("bad"))  # warhead
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_rocket(t: Dictionary) -> void:
	fx.draw_set_transform(t["pos"], _heading(t), Vector2.ONE)
	var flame := 18.0 + 22.0 * _flicker(t) * clampf(float(t["speed"]) / T.ROCKET_MAX, 0.4, 1.0)
	fx.draw_rect(Rect2(-20.0 - flame, -6, flame, 12), Config.color("fire"))
	fx.draw_rect(Rect2(-20.0 - flame * 0.6, -3, flame * 0.6, 6), Color(1, 1, 0.75))
	fx.draw_rect(Rect2(-23, -10, 46, 20), Color(0, 0, 0, 0.85))
	fx.draw_rect(Rect2(-20, -7, 40, 14), Config.color("rocket"))
	fx.draw_rect(Rect2(-6, -7, 6, 14), Config.color("text"))  # white band
	fx.draw_rect(Rect2(-20, -12, 8, 24), Config.color("rocket").darkened(0.35))  # fins
	fx.draw_rect(Rect2(14, -5, 8, 10), Config.color("missile"))  # nose cone
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var _arc_pts := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])  # a Tesla arc's
	# points, reused for every arc every frame (no allocation)


## A cheap repeatable "random" 0..1 from a number: the crackle and sparks change with time but use no rng draws.
func _hash01(x: float) -> float:
	return fposmod(sin(x * 12.9898) * 43758.5453, 1.0)


func _draw_tesla(t: Dictionary) -> void:
	# A ball of lightning (D-137): a cyan glow, a chunky outlined orb with a white-hot core (that's where it collides),
	# a few short arcs crackling out of it that flick to new directions ~15 times a second, and a trail of fading
	# sparks behind. Deflected, it fizzles: dimmer and flickering as it flies off.
	var p: Vector2 = t["pos"]
	var v: Vector2 = t["vel"]
	var back := -v.normalized() if v.length() > 1.0 else Vector2.DOWN
	var col := Config.color("tesla")
	var out: bool = t["state"] != "in"
	var a := 1.0 if not out else 0.45 + 0.4 * _hash01(floorf(_clock * 20.0) + float(t["phase"]))
	var age: float = t["age"]
	for i in 5:  # the trail: sparks falling behind, smaller and fainter
		var q := p + back * (18.0 + 11.0 * i) + back.orthogonal() * (8.0 * (_hash01(floorf(age * 15.0) + i) - 0.5))
		var s := 11.0 - 1.8 * i
		fx.draw_rect(Rect2(q - Vector2(s, s) * 0.5, Vector2(s, s)), Color(col, (0.7 - 0.13 * i) * a))
	fx.draw_circle(p, 38.0, Color(col, 0.14 * a))
	fx.draw_circle(p, 27.0, Color(col, 0.24 * a))
	# Crackling arcs: 3 segments each, jagged by the bolt's own kinks (jag) and the moment
	var jag: PackedFloat32Array = t["jag"]
	var frame := floorf(age * 15.0)
	var sd0 := float(t["phase"]) * 3.7 + frame * 1.913
	for i in 4:
		var ang := TAU * i / 4.0 + 1.6 * _hash01(sd0 + i)
		var dir := Vector2.from_angle(ang)
		var side := dir.orthogonal()
		var ln := 14.0 + 14.0 * _hash01(sd0 + i * 7.1 + 0.5)
		_arc_pts[0] = p + dir * 12.0
		_arc_pts[1] = p + dir * (12.0 + ln * 0.35) + side * jag[i] * 0.6
		_arc_pts[2] = p + dir * (12.0 + ln * 0.7) - side * jag[i + 1] * 0.6
		_arc_pts[3] = p + dir * (12.0 + ln)
		fx.draw_polyline(_arc_pts, Color(0, 0, 0, 0.5 * a), 8.0)  # a dark edge so it reads against the sky
		fx.draw_polyline(_arc_pts, Color(col, a), 5.0)
		fx.draw_polyline(_arc_pts, Color(1, 1, 1, a), 2.0)
	# The orb: black outline, cyan ball, white-hot core
	fx.draw_circle(p, 15.0, Color(0, 0, 0, 0.85 * a))  # (the orb is its 12 px hit radius, plus the outline)
	fx.draw_circle(p, 12.0, Color(col, a))
	fx.draw_rect(Rect2(p + Vector2(-8, -9), Vector2(4, 4)), Color(1, 1, 1, 0.8 * a))  # a chunky glint
	fx.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), Color(1, 1, 1, a))


const TURRET_SCALE := 1.35  # the laser turret is drawn this big (D-137)...
const TURRET_MUZZLE := 41.0 * TURRET_SCALE  # ...its lens this far from the emitter point, toward him


func _draw_laser(t: Dictionary) -> void:
	# A laser turret pod on the edge (D-137): dark metal body, a barrel trained on him, a big magenta lens. Charging,
	# the lens swells and brightens and energy specks are sucked into it, while a thin sight line with bright dots
	# running along it shows exactly where the beam will go. Held for spacing (D-128) the line dims, no dots, no pulse;
	# in the true last 0.2 s it turns solid and bright: "fires now". Firing: a thick wobbling beam, a muzzle flare, a
	# splash where it lands (and the reflected beam when blocked), and the turret kicks back.
	var em: Vector2 = t["emitter"]
	var col := Config.color("laser")
	var dir := (_center - em).normalized()
	var turret := not t.has("follow")  # a boss's eye: the boss is its body
	var kick := 0.0
	if t["state"] != "in":
		kick = 6.0 * clampf(1.0 - float(t["beam_age"]) / 0.1, 0.0, 1.0)
	var muzzle := em + dir * ((TURRET_MUZZLE - kick) if turret else 0.0)
	var age: float = t["age"]
	if t["state"] == "in":
		var g := _glint(t)
		var holding: bool = t.get("holding", false)
		if holding:
			fx.draw_line(muzzle, _center, Color(col, 0.4), 4.0)  # still where it aims, so a child can see it
		elif float(t["tele"]) - age <= 0.2:
			fx.draw_line(muzzle, _center, col, 8.0)  # about to fire: solid, full strength, white-hot core
			fx.draw_line(muzzle, _center, Color.WHITE, 3.0)
		else:
			var a := 0.55 + 0.45 * (0.5 + 0.5 * sin(TAU * 10.0 * age))
			fx.draw_line(muzzle, _center, Color(col, a), 4.0)
			var span := muzzle.distance_to(_center) - T.SHIELD_RADIUS * 0.5
			for i in 4:  # bright dots running down the sight line toward him
				var u := fposmod(age * 1.4 + i / 4.0, 1.0)
				var q := muzzle + dir * span * u
				fx.draw_rect(Rect2(q - Vector2(8, 8), Vector2(16, 16)), Color(0, 0, 0, 0.6 * a))
				fx.draw_rect(Rect2(q - Vector2(6, 6), Vector2(12, 12)), Color(col, a))
				fx.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), Color(1, 1, 1, a))
		if not holding:
			for i in 5:  # energy specks spiralling into the lens
				var s := fposmod(age * 1.8 + i / 5.0, 1.0)
				var q := muzzle + Vector2.from_angle(TAU * i / 5.0 + age * 3.0) * 48.0 * (1.0 - s)
				fx.draw_rect(Rect2(q - Vector2(4, 4), Vector2(8, 8)), Color(col.lightened(0.3), 0.3 + 0.7 * s))
		fx.draw_circle(muzzle, 10.0 + 18.0 * g, Color(col, 0.15 + 0.2 * g))
	else:
		var k := 1.0 - float(t["beam_age"]) / T.LASER_BEAM_TIME
		var hit: Vector2 = t["hit_at"]
		var w := 1.0 + 0.15 * sin(float(t["beam_age"]) * 90.0)
		_beam(muzzle, hit, Color(col, k), w)
		if t["blocked"]:
			var b: Vector2 = t["bounce"]
			_beam(hit, hit + b * 1600.0, Color(col, k), w)
			fx.draw_circle(hit, 26.0 * k + 6.0, Color(1, 1, 1, 0.8 * k))  # the shield flashing white where it struck
		# Where it lands: a bright splash and a few sparks
		fx.draw_circle(hit, 18.0 * k + 4.0, Color(col, 0.6 * k))
		fx.draw_circle(hit, 9.0 * k + 2.0, Color(1, 1, 1, k))
		for i in 5:
			var sd := Vector2.from_angle(TAU * i / 5.0 + float(t["phase"]))
			var r0 := 14.0 + 30.0 * (1.0 - k)
			fx.draw_line(hit + sd * r0, hit + sd * (r0 + 12.0), Color(col.lightened(0.4), k), 4.0)
		# The muzzle flare
		fx.draw_circle(muzzle, 22.0 * k + 6.0, Color(col, 0.5 * k))
		fx.draw_circle(muzzle, 12.0 * k + 4.0, Color(1, 1, 1, k))
	if not turret:
		return
	# The turret, in its own transform: facing him, kicked back when it fires
	# (scaled up and drawn forward of the emitter point, which sits just inside the screen edge, so all of it shows)
	fx.draw_set_transform(em - dir * kick, dir.angle(), Vector2(TURRET_SCALE, TURRET_SCALE))
	var dark := Color(0, 0, 0, 0.85)
	var metal := Config.color("missile")
	fx.draw_rect(Rect2(-13, -19, 34, 38), dark)  # body outline
	fx.draw_rect(Rect2(15, -10, 26, 20), dark)  # barrel outline
	fx.draw_rect(Rect2(-10, -16, 28, 32), metal.darkened(0.5))
	fx.draw_rect(Rect2(-10, -16, 28, 6), metal.darkened(0.1))  # lit top edge
	fx.draw_rect(Rect2(-10, 10, 28, 6), metal.darkened(0.7))  # shaded bottom
	fx.draw_rect(Rect2(-4, -4, 8, 8), Config.color("bad"))  # a red status light
	fx.draw_rect(Rect2(18, -7, 20, 14), metal.darkened(0.25))  # the barrel
	fx.draw_rect(Rect2(22, -7, 3, 14), metal.darkened(0.6))  # its rings
	fx.draw_rect(Rect2(29, -7, 3, 14), metal.darkened(0.6))
	var g2 := _glint(t) if t["state"] == "in" else 1.0
	var lens := 7.0 + 4.0 * g2
	var lc := Vector2(TURRET_MUZZLE / TURRET_SCALE, 0)
	var firing_now: bool = t["state"] == "in" and not t.get("holding", false) and float(t["tele"]) - age <= 0.2
	fx.draw_circle(lc, lens + 3.0, dark)
	# (the lens flashes white in the last 0.2 s: "fires now")
	fx.draw_circle(lc, lens, Color.WHITE if firing_now and int(age * 20.0) % 2 == 0
		else col.lerp(Color.WHITE, 0.15 + 0.5 * g2 * g2))
	fx.draw_rect(Rect2(lc + Vector2(-4, -4), Vector2(4, 4)), Color(1, 1, 1, 0.9))  # its shine
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _beam(a: Vector2, b: Vector2, col: Color, w: float = 1.0) -> void:
	fx.draw_line(a, b, Color(col, 0.35 * col.a), 22.0 * w)
	fx.draw_line(a, b, col, 12.0 * w)
	fx.draw_line(a, b, Color(1, 1, 1, col.a), 5.0 * w)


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
	if t.has("follow"):
		# A boss's chin gun: the boss is its body, so only the glint and the muzzle flash, at its muzzle
		_gun_light(t, Vector2(4, 0))
		fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	fx.draw_rect(Rect2(6 - kick, -7, 30, 14), Color(0, 0, 0, 0.85 * a))  # barrel outline
	fx.draw_rect(Rect2(-18, -17, 30, 34), Color(0, 0, 0, 0.85 * a))  # body outline
	fx.draw_rect(Rect2(8 - kick, -4, 24, 8), Color(metal.darkened(0.45), a))
	fx.draw_rect(Rect2(28 - kick, -5, 6, 10), Color(metal, a))  # muzzle
	fx.draw_rect(Rect2(-15, -14, 24, 28), Color(Config.color("muted"), a))
	fx.draw_rect(Rect2(-15, -14, 24, 6), Color(Config.color("text"), a))  # lit top edge
	fx.draw_rect(Rect2(-15, 8, 24, 6), Color(metal.darkened(0.4), a))  # shaded bottom edge
	fx.draw_rect(Rect2(-5, -5, 8, 10), Color(Config.color("bad"), a))  # the red eye slit
	_gun_light(t, Vector2(38 - kick, 0))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## How far an emitter's warning glint has grown (0..1). Held for spacing (D-128) it dims right down and stays so; let
## go, it flares up again through the last of the warning, so its brightest always means "fires now".
func _glint(t: Dictionary) -> float:
	if t.get("holding", false):
		return 0.15
	return clampf(float(t["age"]) / float(t["tele"]), 0.0, 1.0)


func _gun_light(t: Dictionary, tip: Vector2) -> void:
	# In the gun's transform: the white-hot glint growing at the muzzle through the warning, then a flash per shot
	if t["state"] == "in" and float(t["age"]) < float(t["tele"]):
		var k := _glint(t)
		var s := 5.0 + 13.0 * k * (0.7 + 0.3 * _flicker(t))
		fx.draw_rect(Rect2(tip - Vector2(s + 5.0, s + 5.0), Vector2(s + 5.0, s + 5.0) * 2.0), Color(Config.color("fire"), 0.3))
		fx.draw_rect(Rect2(tip - Vector2(s, 2), Vector2(s * 2.0, 4)), Color.WHITE)
		fx.draw_rect(Rect2(tip - Vector2(2, s), Vector2(4, s * 2.0)), Color.WHITE)
	elif float(t["shot_age"]) < 0.06:
		fx.draw_rect(Rect2(tip + Vector2(-2, -9), Vector2(20, 18)), Config.color("fire"))
		fx.draw_rect(Rect2(tip + Vector2(0, -4), Vector2(12, 8)), Color.WHITE)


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
	fx.draw_set_transform(t["pos"], _heading(t), Vector2(1.3, 1.3))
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
	if t.has("power"):
		power.draw_box(fx, t["power"])  # a power-up's box instead of the crate's (D-126)
		fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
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
		var k := _glint(t)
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
		var k := _glint(t)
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
	var half := T.SHIELD_HALF_ARC * power.arc()
	fx.draw_arc(_center, T.SHIELD_RADIUS, aim - half - 0.03, aim + half + 0.03, 24, Color(Config.color("ice"), 0.85 * a), 18.0)
	fx.draw_arc(_center, T.SHIELD_RADIUS + 3.0, aim - half * 0.85, aim + half * 0.85, 24, Color(1, 1, 1, 0.7 * a), 5.0)
	for i in 5:
		var at := _center + Vector2.from_angle(aim + half * 0.9 * (i / 2.0 - 1.0)) \
			* (T.SHIELD_RADIUS + (12.0 if i % 2 == 0 else -10.0))
		var sz := 3.0 + 5.0 * (0.5 + 0.5 * sin(_clock * 9.0 + i * 2.1))
		fx.draw_rect(Rect2(at - Vector2(sz, 1.5), Vector2(sz * 2.0, 3)), Color(1, 1, 1, a))
		fx.draw_rect(Rect2(at - Vector2(1.5, sz), Vector2(3, sz * 2.0)), Color(1, 1, 1, a))


# ---------------------------------------------------------------- drawing: round A (rects only, D-124)
func _draw_plane(t: Dictionary) -> void:
	# A white folded paper plane pointing where it flies: the near wing lit, the far wing and the fold in shadow
	fx.draw_set_transform(t["pos"], (t["vel"] as Vector2).angle(), Vector2(1.3, 1.3))
	var dark := Color(0, 0, 0, 0.85)
	for r: Rect2 in PLANE_TOP:
		fx.draw_rect(r.grow(2.5), dark)
	for r: Rect2 in PLANE_LOW:
		fx.draw_rect(r.grow(2.5), dark)
	for r: Rect2 in PLANE_LOW:
		fx.draw_rect(r, Config.color("muted"))
	for r: Rect2 in PLANE_TOP:
		fx.draw_rect(r, Config.color("text"))
	fx.draw_rect(Rect2(-18, -1.5, 36, 3), Config.color("muted").darkened(0.25))  # the centre fold
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_boomerang(t: Dictionary) -> void:
	# A wooden boomerang, spinning: two arms in an L, a light stripe along each
	fx.draw_set_transform(t["pos"], float(t["rot"]), Vector2(1.5, 1.5))
	for r: Rect2 in BOOM_ARMS:
		fx.draw_rect(r.grow(2.5), Color(0, 0, 0, 0.85))
	for r: Rect2 in BOOM_ARMS:
		fx.draw_rect(r, Config.color("wood"))
	fx.draw_rect(Rect2(-8, -8, 22, 3), Config.color("wood").lightened(0.4))
	fx.draw_rect(Rect2(-8, -8, 3, 22), Config.color("wood").lightened(0.4))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bowl(t: Dictionary) -> void:
	# A dark blue bowling ball with a light rim and three finger holes that turn as it rolls. Rumbling at the edge, it
	# shudders on the spot (the warning) with a puff of dust at its feet.
	var pos: Vector2 = t["pos"]
	var r: float = float(t["r"]) * 1.1
	if t["act"] == "rumble":
		pos.x += 2.5 * sin(float(t["age"]) * 70.0)
		var k := float(int(float(t["age"]) * 12.0) % 2)
		fx.draw_rect(Rect2(pos + Vector2(-r - 6.0 - 6.0 * k, r - 8.0), Vector2(8, 8)), Color(Config.color("muted"), 0.6))
	elif t["act"] == "hop" or t["act"] == "knock":
		var w := 22.0
		fx.draw_rect(Rect2(pos.x - w, _ground_y() - 3.0, w * 2.0, 6.0), Color(0, 0, 0, 0.35))  # its shadow
	_draw_round(pos, r, Config.color("bowl"), Config.color("bowl_edge"), Config.color("bowl").darkened(0.5))
	var rot: float = t["rot"]
	for off: Vector2 in BOWL_HOLES:
		fx.draw_rect(Rect2(pos + off.rotated(rot) - Vector2(3, 3), Vector2(6, 6)), Color(0, 0, 0, 0.95))


func _draw_monkey(t: Dictionary) -> void:
	# A cute monkey in a palm tuft at the wall, facing the soldier: it rises out of the fronds (the warning), arm up
	# with a coconut, throws twice, then ducks back down. The fronds are drawn in front, so it pops out of them.
	var em: Vector2 = t["emitter"]
	var face := -float(t["side"])
	var act: String = t["act"]
	var k: float = t["act_t"]
	var rise := 1.0
	if act == "pop":
		rise = clampf(k / 0.25, 0.0, 1.0)
	elif act == "duck":
		rise = 1.0 - clampf(k / T.MONKEY_DUCK, 0.0, 1.0)
	var sc := T.MONKEY_SCALE
	var drop := 30.0 * sc * (1.0 - rise)
	fx.draw_set_transform(em + Vector2(0, drop), 0.0, Vector2(face * sc, sc))
	var dark := Color(0, 0, 0, 0.85)
	var fur := Config.color("monkey")
	var face_col := Config.color("cream")
	var holding := act == "pop" or (act == "throw" and k > 0.15)  # a coconut in its raised paw, ready to throw
	var arm := Rect2(10, -40, 7, 22) if holding else Rect2(10, -16, 16, 7)
	for r: Rect2 in MONKEY_FUR:
		fx.draw_rect(r.grow(3.0), dark)
	fx.draw_rect(arm.grow(3.0), dark)
	for r: Rect2 in MONKEY_FUR:
		fx.draw_rect(r, fur)
	fx.draw_rect(arm, fur)
	fx.draw_rect(Rect2(-16, -25, 3, 5), face_col)  # ear insides
	fx.draw_rect(Rect2(13, -25, 3, 5), face_col)
	fx.draw_rect(Rect2(-8, -28, 16, 16), face_col)  # face...
	fx.draw_rect(Rect2(-6, -25, 4, 4), dark)  # ...big eyes...
	fx.draw_rect(Rect2(2, -25, 4, 4), dark)
	fx.draw_rect(Rect2(-4, -18, 8, 2), Config.color("monkey").darkened(0.4))  # ...a grin
	fx.draw_rect(Rect2(-6, -6, 12, 10), face_col)  # tummy
	if holding:
		fx.draw_set_transform(em + Vector2(face * 13.0, -46.0) * sc + Vector2(0, drop), 0.0, Vector2.ONE)
		_draw_coconut(Vector2.ZERO, 0.0)
	# The palm tuft in front: fronds and a stubby top
	fx.draw_set_transform(em, 0.0, Vector2(face * sc, sc))
	for r: Rect2 in PALM:
		fx.draw_rect(r.grow(3.0), dark)
	for r: Rect2 in PALM:
		fx.draw_rect(r, Config.color("ground_top"))
	fx.draw_rect(Rect2(-34, 14, 28, 3), Config.color("secondary"))  # vein shading
	fx.draw_rect(Rect2(6, 14, 28, 3), Config.color("secondary"))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_coconut(at: Vector2, rot: float) -> void:
	# A brown coconut with a wood-coloured rim and its three dark "eyes", turning as it flies
	_draw_round(at, 13.0, Config.color("coconut"), Config.color("wood"), Config.color("coconut").darkened(0.4))
	for off: Vector2 in COCO_EYES:
		fx.draw_rect(Rect2(at + off.rotated(rot) - Vector2(2, 2), Vector2(4, 4)), Color(0, 0, 0, 0.9))


func _draw_shell(t: Dictionary) -> void:
	# Half a cracked coconut flying off: brown shell, white flesh along the cut
	fx.draw_set_transform(t["pos"], float(t["rot"]), Vector2.ONE)
	for r: Rect2 in SHELL:
		fx.draw_rect(r.grow(2.0), Color(0, 0, 0, 0.85))
	for r: Rect2 in SHELL:
		fx.draw_rect(r, Config.color("coconut"))
	fx.draw_rect(Rect2(-8, -2, 16, 3), Config.color("text"))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_balloon(t: Dictionary) -> void:
	# A bright water balloon, wobbling as it flies: a round body, a shine, its knot below
	var c: Color = Config.color(t["col"])
	var wob := 1.0 + 0.07 * sin(float(t["age"]) * 12.0)
	fx.draw_set_transform(t["pos"], 0.0, Vector2(1.0 / wob, 1.1 * wob))
	_draw_round(Vector2.ZERO, 18.0, c, Color(0, 0, 0, 0.85), c.darkened(0.3))
	fx.draw_rect(Rect2(-5, 18, 10, 6), Color(0, 0, 0, 0.85))
	fx.draw_rect(Rect2(-3, 19, 6, 4), c.darkened(0.3))
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bee(t: Dictionary) -> void:
	# A cute bee: yellow with black stripes, a big eye, tiny white wings flapping, facing the way it flies
	var face := 1.0 if (t["vel"] as Vector2).x >= 0.0 else -1.0
	fx.draw_set_transform(t["pos"], 0.0, Vector2(face * 1.3, 1.3))
	var dark := Color(0, 0, 0, 0.9)
	var flap := 2.0 * float(int(float(t["age"]) * 30.0) % 2)
	fx.draw_rect(Rect2(-5, -12 - flap, 7, 6), Color(1, 1, 1, 0.75))  # wings
	fx.draw_rect(Rect2(1, -11 + flap * 0.5, 7, 5), Color(1, 1, 1, 0.75))
	fx.draw_rect(Rect2(-10, -8, 26, 16), dark)
	fx.draw_rect(Rect2(-8, -6, 16, 12), Config.color("soldier"))  # body
	fx.draw_rect(Rect2(-4, -6, 3, 12), dark)  # stripes
	fx.draw_rect(Rect2(2, -6, 3, 12), dark)
	fx.draw_rect(Rect2(8, -5, 6, 10), Config.color("soldier"))  # head
	fx.draw_rect(Rect2(10, -3, 3, 3), dark)  # eye
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_cloud(t: Dictionary) -> void:
	# A grey storm cloud. Waiting to strike it flashes, faster and faster, with a faint dashed preview of the bolt down
	# to him; then the bolt (split off the shield if blocked), then the cloud fades away.
	var pos: Vector2 = t["pos"]
	var act: String = t["act"]
	var a := 1.0
	var fill := Config.color("cloud")
	if act == "bolt":
		a = 1.0 - clampf((float(t["act_t"]) - T.BOLT_TIME) / T.CLOUD_FADE, 0.0, 1.0)
	elif act == "tele":
		var k := float(t["act_t"]) / T.CLOUD_TELEGRAPH
		var held: bool = t.get("holding", false)  # held for spacing (D-128): no flashing, the preview dimmed
		if not held and fposmod(float(t["act_t"]) * (3.0 + 9.0 * k), 1.0) < 0.3:
			fill = Config.color("text")  # the flash
		var zig: PackedVector2Array = t["zig"]
		var col := Color(Config.color("bolt"), 0.15 if held else 0.3 + 0.4 * k)
		for i in zig.size() - 1:
			fx.draw_dashed_line(zig[i], zig[i + 1], col, 3.0, 10.0)
	for r: Rect2 in CLOUD_SHAPE:
		fx.draw_rect(Rect2(pos + r.position - Vector2(3, 3), r.size + Vector2(6, 6)), Color(0, 0, 0, 0.85 * a))
	for r: Rect2 in CLOUD_SHAPE:
		fx.draw_rect(Rect2(pos + r.position, r.size), Color(fill, a))
	fx.draw_rect(Rect2(pos + Vector2(-28, -18), Vector2(30, 4)), Color(Config.color("missile"), a))  # lit tops
	fx.draw_rect(Rect2(pos + Vector2(-2, -26), Vector2(26, 4)), Color(Config.color("missile"), a))
	if act == "bolt" and float(t["act_t"]) < T.BOLT_TIME:
		var zig: PackedVector2Array = t["zig"]
		fx.draw_polyline(zig, Color(Config.color("bolt"), 0.6), 12.0)
		fx.draw_polyline(zig, Color.WHITE, 4.0)
		if t["blocked"]:
			# Split off the shield: two short forks flying off either side of the reflection
			var hit: Vector2 = t["hit_at"]
			var out := (hit - _center).normalized()
			for i in 2:
				var end := hit + out.rotated(-0.6 if i == 0 else 0.6) * 70.0
				fx.draw_line(hit, end, Color(Config.color("bolt"), 0.6), 9.0)
				fx.draw_line(hit, end, Color.WHITE, 3.0)


func _draw_pie(at: Vector2, rot: float) -> void:
	# A custard pie in a grey tin: golden crust, a heap of cream, a cherry on top
	fx.draw_set_transform(at, rot, Vector2(1.4, 1.4))
	for r: Rect2 in PIE_SHAPE:
		fx.draw_rect(r.grow(2.5), Color(0, 0, 0, 0.85))
	fx.draw_rect(PIE_SHAPE[0], Config.color("missile"))
	fx.draw_rect(PIE_SHAPE[1], Config.color("fire"))
	for i in range(2, PIE_SHAPE.size()):
		fx.draw_rect(PIE_SHAPE[i], Config.color("cream"))
	fx.draw_rect(Rect2(-3, -18, 6, 6), Config.color("bad"))  # the cherry
	fx.draw_rect(Rect2(-1, -17, 2, 2), Color.WHITE)
	fx.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_cream() -> void:
	# A blocked pie's cream, splattered over the shield's face for a moment
	var a := clampf(cream / 0.2, 0.0, 1.0)
	for i in 5:
		var at := _center + Vector2.from_angle(aim + T.SHIELD_HALF_ARC * power.arc() * 0.85 * (i / 2.0 - 1.0)) \
			* (T.SHIELD_RADIUS + 4.0)
		var sz := 9.0 + 4.0 * float(i % 2)
		fx.draw_rect(Rect2(at - Vector2(sz, sz), Vector2(sz, sz) * 2.0), Color(Config.color("cream"), a))
		fx.draw_rect(Rect2(at + Vector2(-3, sz - 2.0), Vector2(5, 9)), Color(Config.color("cream"), a))  # a drip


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
const CROSS_RECTS: Array[Rect2] = [Rect2(-15, -2, 9, 4), Rect2(6, -2, 9, 4), Rect2(-2, -15, 4, 9), Rect2(-2, 6, 4, 9)]


## The web crosshair: a small Contra-style cross in the shield's colour with a dark edge, drawn with rects only
func _draw_crosshair(p: Vector2) -> void:
	var col: Color = Config.color("shield")
	var edge := Color(0, 0, 0, 0.7)
	for r: Rect2 in CROSS_RECTS:
		overlay.draw_rect(Rect2(p + r.position - Vector2(2, 2), r.size + Vector2(4, 4)), edge)
		overlay.draw_rect(Rect2(p + r.position, r.size), col)
	overlay.draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), edge)
	overlay.draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color.WHITE)


func _draw_overlay() -> void:
	if _cursor_hidden:
		_draw_crosshair(_mouse_at)
	var top := _safe_top
	var tint := power.tint()
	if tint > 0.0:
		overlay.draw_rect(_rect, Color(Config.color("ice"), tint))  # slow motion: everything a little blue
	if splat > 0.0:
		_draw_splat()  # under the HP pips and timers: the cream blinds the sky, not the HUD
	for i in T.MAX_HP:
		_draw_pip(Vector2(_rect.position.x + 50 + i * 48, top + 66), i < hp)
	power.draw_hud(overlay, Vector2(_rect.position.x + 50, top + 106))  # under the HP pips, inside the HUD band
	boss.draw_bar(overlay, top, _font)
	if hint_alpha > 0.0:
		_draw_hint()
	if not _banner.is_empty():
		_draw_banner()
	if show_fps and _font:
		_draw_diag(top)


## F3 / ?fps (D-139): the frame rate and the freeze recorder's last incidents, newest first, top left under the HP
## pips and the power-up timers. Drawn, not a Control: it never takes a click or a mouse move.
func _draw_diag(top: float) -> void:
	var rows := freeze.lines(2 if running and not get_tree().paused else Freeze.MAX)  # playing: the 2 newest
	var at := Vector2(_rect.position.x + 14, top + 136)
	var h := 27.0 * (rows.size() + 1) + 12.0
	overlay.draw_rect(Rect2(at - Vector2(6, 4), Vector2(_rect.size.x - 16.0, h)), Color(0, 0, 0, 0.72))
	overlay.draw_string(_font, at + Vector2(0, 22), "FPS %d" % Engine.get_frames_per_second(), HORIZONTAL_ALIGNMENT_LEFT,
		-1, 22, Config.color("good"))
	for i in rows.size():
		overlay.draw_string(_font, at + Vector2(0, 49 + 27 * i), rows[i], HORIZONTAL_ALIGNMENT_LEFT,
			_rect.size.x - 32.0, 20, Color(1, 1, 1, 0.92))


func _draw_splat() -> void:
	# A custard pie in the face: a big cream splat over part of the screen (above the play, under the HUD), with drips
	# and flecks, solid at first, then fading away over the last part of PIE_SPLAT
	var a := T.PIE_SPLAT_ALPHA * clampf(splat / 1.2, 0.0, 1.0)  # never fully opaque
	overlay.draw_set_transform(_splat_at, 0.0, Vector2(3.0, 3.0))
	for r: Rect2 in SPLAT_SHAPE:
		overlay.draw_rect(r.grow(1.5), Color(Config.color("fire").darkened(0.2), 0.9 * a))
	for r: Rect2 in SPLAT_SHAPE:
		overlay.draw_rect(r, Color(Config.color("cream"), a))
	overlay.draw_rect(Rect2(-26, -22, 22, 8), Color(1, 1, 1, 0.8 * a))  # shine
	overlay.draw_rect(Rect2(-4, -8, 8, 8), Color(Config.color("bad"), a))  # the cherry
	overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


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
	# Teach by showing (D-131): a ghost finger slides left and right in the grass just under his feet, along a dotted
	# double arrow as wide as the whole control (AIM_REACH each side, about 1 cm on a phone). It teaches the small
	# movement, keeps the real finger off him, his shield and the sky, and works the same for a hovering mouse.
	var col := Color(Config.color("muted"), 0.75 * hint_alpha)
	var dark := Color(0, 0, 0, 0.6 * hint_alpha)  # a dark edge so the dots read on the grass
	var y := _center.y + T.SHIELD_CENTER_UP + T.HINT_BELOW_FEET
	var half: float = T.AIM_REACH
	var steps := 10
	for i in steps + 1:
		var p := Vector2(_center.x + lerpf(-half, half, float(i) / steps), y)
		overlay.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), dark)
		overlay.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), col)
	for side: float in [-1.0, 1.0]:
		var tip := Vector2(_center.x + side * (half + 22.0), y)
		var arrow := PackedVector2Array([tip, tip + Vector2(-side * 16.0, -11.0), tip + Vector2(-side * 16.0, 11.0)])
		overlay.draw_colored_polygon(PackedVector2Array([tip + Vector2(side * 3.0, 0), arrow[1] + Vector2(-side * 2.0, -3.0),
			arrow[2] + Vector2(-side * 2.0, 3.0)]), dark)
		overlay.draw_colored_polygon(arrow, col)
	var s := 0.5 - 0.5 * cos(TAU * _hint_t / 1.6)
	var tip := Vector2(_center.x + lerpf(-0.8, 0.8, s) * half, y)  # 80% each way: the shield nearly flat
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
	var at := Vector2(_rect.get_center().x, _rect.position.y + _rect.size.y * (0.42 if not ufo.active else 0.24))
	overlay.draw_set_transform(at, 0.0, Vector2(pop, pop))  # (higher while a UFO hovers, so it doesn't cover it)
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
