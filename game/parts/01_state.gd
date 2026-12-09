extends Node2D
## ============================================================================================================
## Gameplay, part 1 of 9 (the bottom): the state. D-140 splits gameplay.gd into a chain of scripts, each one
## `extends` the one below, so the game is still ONE object: every part reads and writes the same variables and
## calls what the parts below it define (never above: Godot checks that when it compiles). Map: game/gameplay.gd.
##
## Lives here: the signals of the contract, the preloads, the threat-kind lists (NEVER_CLEARED, CUSTOM, DEBRIS,
## SILENT, ANIMALS), every variable of the game (public ones are read by the smoke test), enum Fly; the small
## helpers everything uses (the arrival gap, the speed ramp, the ground line, angles, lobs, rays to the screen edge,
## aiming, the drop clock, the wave length); and the little effects (sparks, smoke, puffs, dust, splashes, blasts,
## crate bursts) with their ageing.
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
# The kind lists are sets (Dictionaries: `kind in CUSTOM` is a hash lookup, not a walk down a list: D-141)
const NEVER_CLEARED := {"laser": true, "burst": true, "crate": true, "arrows": true, "cannon": true, "rockfall": true,
	"monkey": true, "swarm": true, "cloud": true}  # take_hit never sweeps these away: emitters far off at the edges, and
	# a bee swarm's invisible leader
const CUSTOM := {"arrows": true, "arrow": true, "dog": true, "cat": true, "cannon": true, "ball": true, "snowball": true,
	"rockfall": true, "rock": true, "chip": true, "plane": true, "boomerang": true, "bowl": true, "monkey": true,
	"coconut": true, "shell": true, "balloon": true, "drop": true, "swarm": true, "bee": true, "cloud": true,
	"pie": true}  # these move and collide in their own functions (see _update_threats)
const DEBRIS := {"chip": true, "shell": true, "drop": true}  # harmless bits flying off: a rock's chips, coconut halves,
	# balloon droplets
const SILENT := {"rockfall": true, "swarm": true}  # invisible controllers: nothing to pop at game over
const ANIMALS := {"dog": true, "cat": true, "monkey": true, "bee": true}  # never popped or swept away: they run off or
	# vanish in a puff (D-122)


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
var _col: Dictionary[String, Color] = {}  # Config's colours, copied once in _ready for the draws: a lookup here
	# is much cheaper than a call into Config, dozens of times a frame (D-141). Config stays the source.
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
var _mobile := OS.has_feature("mobile")  # (asked once, not every frame: D-141)
var _reticle_on := OS.has_feature("web")
var _mouse_seen := false  # the last pointer was a real mouse (not a finger)
var _mouse_at := Vector2.ZERO
var _pointer := Vector2.INF  # where the finger or mouse last aimed from (INF: keys or no pointer): re-aimed when he
                             # moves (a UFO's lift), so a still finger never leaves the shield on a stale angle (D-131)
var _cursor_hidden := false  # a frame-rate readout: the web build with ?fps in the address, or F3 anywhere
var _fps_log_t := 0.0

enum Fly { NONE, BLOCKED, REACHED, GROUND, GONE }  # what happened to a falling thing this frame (_fly)


# ---------------------------------------------------------------- helpers and little effects (all parts use them)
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


func _clamp_aim(a: float) -> float:
	# Keep the shield in the upper half (plus a little below the horizon). A point below-left gives an angle near +PI
	# (aim_at() in the tests; and a pointer level with his shoulders far left, where the lift is 0, can give +PI too):
	# shift it to near -PI so the allowed range is one continuous stretch from -PI-pad to +pad. Keep this wrap.
	if a > PI / 2.0:
		a -= TAU
	return clampf(a, -PI - T.AIM_CLAMP_PAD, T.AIM_CLAMP_PAD)


func _age_effects(dt: float) -> void:
	# Effects keep going after the soldier falls, so the last moment plays out under the game over card
	# All aged in place, newest last: no new arrays every frame (D-141)
	var i := _sparks.size() - 1
	while i >= 0:
		_sparks[i]["age"] += dt
		if _sparks[i]["age"] >= 0.3:
			_sparks.remove_at(i)
		i -= 1
	if _sparks.size() > T.SPARKS_MAX:  # (chain reactions can make a lot: the oldest go)
		for n in _sparks.size() - T.SPARKS_MAX:
			_sparks.pop_front()
	i = _rings.size() - 1
	while i >= 0:
		_rings[i]["age"] += dt
		if _rings[i]["age"] >= 0.4:
			_rings.remove_at(i)
		i -= 1
	i = _pops.size() - 1
	while i >= 0:
		_pops[i]["age"] += dt
		if _pops[i]["age"] >= 0.8:
			_pops.remove_at(i)
		i -= 1
	i = _puffs.size() - 1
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


## Drops come a little less often in later waves (D-129): DROP_LATER seconds more per wave after DROP_LATER_FROM, up
## to DROP_LATER_MAX, so a long run is decided by skill, not by healing.
func _drop_later() -> float:
	return minf(T.DROP_LATER_MAX, T.DROP_LATER * maxf(0.0, wave - T.DROP_LATER_FROM))


## Something for deflects to home in on right now: a boss in its fight, or a UFO holding him in its beam.
func _enemy_up() -> bool:
	return boss.fighting() or ufo.holding()


## How long the current wave lasts: WAVE_LENGTH, and WAVE_LENGTH_LATE from wave LATE_FROM on (D-124).
func wave_length() -> float:
	return T.WAVE_LENGTH if wave < T.LATE_FROM else T.WAVE_LENGTH_LATE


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


## Distance from the shield centre along dir to a point `inset` px inside the screen edge, but never up under the
## notch, the score or the pause button (EMITTER_TOP_CLEAR, plus top_pad for something tall), where it'd be hidden.
func _edge_dist(dir: Vector2, inset: float, top_pad: float = 0.0) -> float:
	var box := _rect.grow(-inset)
	var top := _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR + top_pad
	return _ray_to_edge(dir, Rect2(box.position.x, top, box.size.x, box.end.y - top))


## The launch velocity that carries a thrown thing from `from` to `to` in `secs` under gravity g.
func _lob(from: Vector2, to: Vector2, secs: float, g: float) -> Vector2:
	return Vector2((to.x - from.x) / secs, (to.y - from.y) / secs - 0.5 * g * secs)


func _ground_y() -> float:
	return _center.y + T.SHIELD_CENTER_UP + lift  # (the ground stays put when a UFO lifts him)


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


## An angle on the continuous stretch the shield's aim uses (an angle just below flat on the left is near -PI, not
## +PI): clamping to the spawn band needs it.
func _unwrap(a: float) -> float:
	return a - TAU if a > PI / 2.0 else a


func _shield_covers(angle: float) -> bool:
	return absf(angle_difference(aim, angle)) <= T.SHIELD_HALF_ARC * power.arc() + T.BLOCK_GRACE  # wider if golden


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


## A puff of smoke in a trail (capped at SMOKE_MAX: the oldest goes).
func _add_smoke(at: Vector2) -> void:
	if _smoke.size() >= T.SMOKE_MAX:
		_smoke.remove_at(0)
	_smoke.append({"pos": at, "age": 0.0})


## A grenade going off harmlessly (blocked, or fizzled): a ring of fire-coloured sparks.
func _blast(at: Vector2) -> void:
	for i in 10:
		var col := Config.color("fire") if i % 2 == 0 else Config.color("bad")
		_sparks.append({"pos": at, "age": 0.0, "col": col, "ang": TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)})


## A puff of smoke (grey, a cat's) or of snow (white, a splat).
func _puff(at: Vector2, white: bool = false) -> void:
	_puffs.append({"pos": at, "age": 0.0, "col": Config.color("text") if white else Config.color("muted")})


func _dust(at: Vector2) -> void:
	for i in 5:
		_sparks.append({"pos": at, "age": 0.0, "col": Config.color("muted"), "ang": -PI / 2.0 + (i - 2) * 0.55})


func _splash(at: Vector2, dir: Vector2, col: String) -> void:
	Audio.sfx("click", 1.7, -4.0)  # splash
	for k in 3:
		_born.append({"kind": "drop", "pos": at, "age": 0.0, "state": "out", "r": 0.0, "phase": 0.0, "col": col,
			"vel": dir.rotated((k - 1) * 0.7) * T.DROP_SPEED, "g": 900.0, "rot": 0.0, "spin": 0.0})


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
