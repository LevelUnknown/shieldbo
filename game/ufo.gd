extends Node2D
## The UFO event (D-136). Mid-wave on waves UFO_FIRST, +UFO_EVERY... a flying saucer drifts in over the soldier and
## lifts him UFO_LIFT px in a tractor beam. Shots keep coming at him up there; what he deflects homes in on the
## saucer (gameplay steers them: _home_to in game/parts/04_combat.gd) and UFO_HP hits bring it down in smoke and flames (UFO_BONUS). Not beaten
## in UFO_TIME it gets bored and flies off: no penalty. Either way he drops back to the ground.
##
## Owned by gameplay (game/gameplay.gd over game/parts/, D-140), a child of its world node under the threats, like
## the boss. Gameplay's _process calls update() every frame; the UFO event's start and end are in parts/06_waves.gd,
## and parts/04_combat.gd reads holding() and beam_t to lift him (_update_lift). Drawn once: the hull and dome are this node's own drawing; the
## alien (bobbing), the rim lights (redrawn at 8 Hz), the beam (a cone, faded in by modulate) with its rising bands
## and bits of grass and dirt, and the crash flames are child nodes that are only moved, or redrawn now and then.

signal downed(bonus: int)  # shot down
signal bored  # time's up: it's leaving

const T = preload("res://game/tuning.gd")
# The saucer, its middle at (0, 0): about 200 x 80 px
const HULL := [Rect2(-96, -6, 192, 18), Rect2(-76, -16, 152, 12), Rect2(-62, 12, 124, 10)]  # rim, top deck, belly
const DOME := [Rect2(-26, -50, 52, 8), Rect2(-36, -44, 72, 30)]  # the glass dome on top
const LIGHTS_X := [-78.0, -40.0, 0.0, 40.0, 78.0]
const LIGHT_COLS := ["panel_edge", "bad", "tesla", "good"]
const BITS := 6  # grass and dirt bits rising in the beam (capped)

var active := false
var act := ""  # enter -> beam -> crash or leave -> done
var act_t := 0.0
var beam_t := 0.0  # seconds since the beam came on (gameplay lifts him by it)
var hp := 0
var _from := Vector2.ZERO
var _home := Vector2.ZERO  # where it hovers, over his head
var _ground_y := 1140.0
var _rect := Rect2(0, 0, 720, 1280)
var _side := 1.0  # it comes in from (and leaves to) this side
var _vel := Vector2.ZERO  # crashing: its fall
var _spin := 0.0
var _smoke_in := 0.0
var _light_t := 0.0
var _light_step := 0
var _flame_t := 0.0
var smoke: Callable  # gameplay's _add_smoke(pos): its smoke trail when hurt and crashing
var boom: Callable  # gameplay's _explode(pos, chain): the crash
var rng := RandomNumberGenerator.new()  # its own (looks only), so it never shifts gameplay's seeded random stream

var _alien := Node2D.new()
var _glass := Node2D.new()
var _lights := Node2D.new()
var _beam := Node2D.new()
var _bands: Array[Node2D] = []
var _bits: Array[Node2D] = []
var _flames := Node2D.new()
var _beam_len := 300.0


func _ready() -> void:
	rng.randomize()
	visible = false
	_beam.draw.connect(_draw_beam)
	add_child(_beam)  # under the hull: it comes out of the belly
	for i in 3:
		var b := Node2D.new()
		b.draw.connect(_draw_band.bind(b))
		_beam.add_child(b)
		_bands.append(b)
	for i in BITS:
		var b := Node2D.new()
		b.draw.connect(_draw_bit.bind(b, i))
		_beam.add_child(b)
		_bits.append(b)
	_alien.draw.connect(_draw_alien)
	add_child(_alien)
	_glass.draw.connect(_draw_glass)
	add_child(_glass)
	_lights.draw.connect(_draw_lights)
	add_child(_lights)
	_flames.draw.connect(_draw_flames)
	_flames.visible = false
	add_child(_flames)


## Where it hovers: over the soldier's (grounded) shield centre, UFO_UP above it, and where the ground is.
func layout(rect: Rect2, center: Vector2, ground_y: float) -> void:
	_rect = rect
	_ground_y = ground_y
	_home = Vector2(center.x, center.y - T.UFO_UP)
	_beam_len = ground_y - _home.y - 16.0
	_beam.queue_redraw()


## It comes in from above a side of the screen.
func begin() -> void:
	active = true
	visible = true
	act = "enter"
	act_t = 0.0
	beam_t = 0.0
	hp = T.UFO_HP
	_side = 1.0 if rng.randf() < 0.5 else -1.0
	_from = Vector2(_home.x + _side * (_rect.size.x * 0.5 + 140.0), _home.y - 260.0)
	position = _from
	rotation = 0.0
	modulate = Color.WHITE
	_beam.visible = false
	_beam.modulate.a = 0.0
	_flames.visible = false
	for i in _bits.size():
		_reset_bit(i, rng.randf())
	Audio.sfx("click", 0.4)


## The beam is on: he's held up.
func holding() -> bool:
	return active and act == "beam"


func hit_radius() -> float:
	return T.UFO_HIT_R


## A deflected shot reached it. Returns the hits still needed (0: down).
func hit() -> int:
	if act != "beam":
		return hp
	hp -= 1
	modulate = Color(3, 3, 3)
	create_tween().tween_property(self, "modulate", Color.WHITE, 0.12)
	Audio.sfx("click", 0.9)
	if hp <= 0:
		act = "crash"
		act_t = 0.0
		_vel = Vector2(-_side * 160.0, -120.0)  # knocked up and away, then down it goes
		_spin = -_side * 3.5
		_beam.visible = false
		_flames.visible = true
		downed.emit(T.UFO_BONUS)
	return hp


## Leave now (he fell, or CONTINUE): no crash, no bonus.
func leave() -> void:
	if active and (act == "enter" or act == "beam"):
		act = "leave"
		act_t = 0.0
		_beam.visible = false


func update(dt: float) -> void:
	if not active:
		return
	act_t += dt
	_alien.position.y = -4.0 * absf(sin(act_t * 5.0))  # the little alien bobs at the controls
	_light_t += dt
	if _light_t >= 0.125:  # the rim lights chase round at 8 Hz
		_light_t = 0.0
		_light_step += 1
		_lights.queue_redraw()
	match act:
		"enter":
			var k := clampf(act_t / T.UFO_ENTER, 0.0, 1.0)
			position = _from.lerp(_home, 1.0 - (1.0 - k) * (1.0 - k))  # glides in to a hover
			if k >= 1.0:
				act = "beam"
				act_t = 0.0
				_beam.visible = true
				create_tween().tween_property(_beam, "modulate:a", 1.0, 0.3)
				Audio.sfx("click", 0.5)
		"beam":
			beam_t += dt
			position = _home + Vector2(sin(act_t * 1.7) * 10.0, sin(act_t * 2.6) * 5.0)
			_move_beam(dt)
			if hp < T.UFO_HP:
				_trail(dt, 0.2)
			if act_t >= T.UFO_TIME:
				act = "leave"
				act_t = 0.0
				_beam.visible = false
				bored.emit()
		"leave":
			# Bored: it zips up and away off the side it came from
			position += Vector2(_side * (200.0 + 900.0 * act_t), -(160.0 + 500.0 * act_t)) * dt
			if not _rect.grow(160.0).has_point(position) or act_t >= 4.0:
				_done()
		"crash":
			_vel.y += T.UFO_CRASH_G * dt
			position += _vel * dt
			rotation += _spin * dt
			_trail(dt, 0.05)
			_flame_t += dt
			if _flame_t >= 1.0 / 12.0:
				_flame_t = 0.0
				_flames.queue_redraw()
			if position.y >= _ground_y - 20.0 or act_t >= 4.0:
				if boom.is_valid():
					for i in 3:
						boom.call(position + Vector2(rng.randf_range(-60, 60), rng.randf_range(-20, 10)), false)
				_done()


func _done() -> void:
	act = "done"
	active = false
	visible = false


func _trail(dt: float, every: float) -> void:
	_smoke_in -= dt
	if _smoke_in <= 0.0 and smoke.is_valid():
		_smoke_in = every
		smoke.call(position + Vector2(rng.randf_range(-50, 50), -10).rotated(rotation))


## The beam's bands rise up it; the bits of grass and dirt float up, spinning, and start again at the bottom.
func _move_beam(dt: float) -> void:
	for i in _bands.size():
		var b := _bands[i]
		var y := fposmod(_beam_len * (1.0 - beam_t * 0.6 - i / 3.0), _beam_len)
		b.position.y = 20.0 + y
		b.scale.x = _half_w(b.position.y)
	for i in _bits.size():
		var b := _bits[i]
		b.position.y -= (70.0 + 25.0 * (i % 3)) * dt
		b.rotation += (3.0 if i % 2 == 0 else -4.0) * dt
		if b.position.y < 30.0:
			_reset_bit(i, 0.0)


func _reset_bit(i: int, k: float) -> void:
	var b := _bits[i]
	b.position = Vector2(0, 20.0 + _beam_len * (1.0 - 0.9 * k))
	b.position.x = rng.randf_range(-0.7, 0.7) * _half_w(b.position.y)


## The beam's half-width at y below the saucer's middle (a cone: narrow at the belly, wide on the ground).
func _half_w(y: float) -> float:
	return lerpf(36.0, 104.0, clampf((y - 20.0) / maxf(_beam_len, 1.0), 0.0, 1.0))


# ---------------------------------------------------------------- drawing (once, except the lights and flames)
func _draw() -> void:
	var dark := Color(0, 0, 0, 0.9)
	var hull := Config.color("missile")
	for r: Rect2 in DOME:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in DOME:
		draw_rect(r, Color(Config.color("tesla"), 0.35))
	for r: Rect2 in HULL:
		draw_rect(r.grow(3.0), dark)
	draw_rect(HULL[0], hull)
	draw_rect(HULL[1], hull.lightened(0.25))
	draw_rect(HULL[2], hull.darkened(0.35))
	draw_rect(Rect2(-96, -6, 192, 4), Color(1, 1, 1, 0.5))  # the rim's lit edge
	draw_rect(Rect2(-40, 22, 80, 4), dark)  # the beam hatch
	draw_rect(Rect2(-36, 22, 72, 2), Config.color("tesla"))


func _draw_alien() -> void:
	# A little green alien at the controls: big head, big black eyes, an antenna. Cute, not scary.
	var green := Config.color("good")
	var dark := Color(0, 0, 0, 0.9)
	_alien.draw_rect(Rect2(-2, -54, 4, 10), dark)
	_alien.draw_rect(Rect2(-4, -58, 8, 6), Config.color("bad"))  # the antenna's bobble
	_alien.draw_rect(Rect2(-17, -46, 34, 26), dark)
	_alien.draw_rect(Rect2(-14, -44, 28, 22), green)
	_alien.draw_rect(Rect2(-12, -22, 24, 8), green.darkened(0.25))  # shoulders, under the deck
	_alien.draw_rect(Rect2(-10, -38, 8, 10), dark)  # eyes
	_alien.draw_rect(Rect2(3, -38, 8, 10), dark)
	_alien.draw_rect(Rect2(-8, -37, 3, 3), Color.WHITE)
	_alien.draw_rect(Rect2(5, -37, 3, 3), Color.WHITE)
	_alien.draw_rect(Rect2(-4, -26, 8, 2), dark)  # a little smile


func _draw_glass() -> void:
	_glass.draw_rect(Rect2(-30, -46, 8, 4), Color(1, 1, 1, 0.6))  # a shine on the dome
	_glass.draw_rect(Rect2(-32, -40, 4, 10), Color(1, 1, 1, 0.4))


func _draw_lights() -> void:
	for i in LIGHTS_X.size():
		var col := Config.color(LIGHT_COLS[(i + _light_step) % LIGHT_COLS.size()])
		var p := Vector2(LIGHTS_X[i], 5)
		_lights.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color(0, 0, 0, 0.9))
		_lights.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), col)


func _draw_beam() -> void:
	var col := Config.color("tesla")
	var top := 20.0
	var bot := 20.0 + _beam_len
	var outer := PackedVector2Array([Vector2(-36, top), Vector2(36, top), Vector2(104, bot), Vector2(-104, bot)])
	_beam.draw_colored_polygon(outer, Color(col, 0.22))
	var inner := PackedVector2Array([Vector2(-18, top), Vector2(18, top), Vector2(60, bot), Vector2(-60, bot)])
	_beam.draw_colored_polygon(inner, Color(col, 0.18))
	_beam.draw_rect(Rect2(-104, bot - 6, 208, 6), Color(col, 0.35))  # where it meets the ground


func _draw_band(b: Node2D) -> void:
	b.draw_rect(Rect2(-1, -3, 2, 6), Color(1, 1, 1, 0.35))  # stretched across the cone by scale.x


func _draw_bit(b: Node2D, i: int) -> void:
	var col := Config.color("ground_top") if i % 2 == 0 else Config.color("ground").darkened(0.35)
	b.draw_rect(Rect2(-6, -6, 12, 12), Color(0, 0, 0, 0.7))
	b.draw_rect(Rect2(-4, -4, 8, 8), col)


func _draw_flames() -> void:
	# Crashing: chunky flickering flames on the hull (redrawn at 12 Hz)
	for i in 4:
		var x := -70.0 + i * 45.0 + rng.randf_range(-6, 6)
		var h := rng.randf_range(16, 34)
		_flames.draw_rect(Rect2(x - 9, -14 - h, 18, h), Config.color("fire"))
		_flames.draw_rect(Rect2(x - 4, -14 - h * 0.6, 8, h * 0.6), Color(1, 1, 0.75))
