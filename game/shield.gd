extends Node2D
## The energy shield (D-133). Drawn once pointing right (+x); gameplay turns it by setting `rotation` to the aim
## angle, so aiming costs nothing per frame. The look: a gold frame (inner and outer rims, chunky caps at the tips), a
## see-through blue energy field between them with a faint hex pattern, and a red diamond "falcon" badge on the face.
## The moving parts are child nodes drawn once and only moved: a bright shimmer that sweeps along the field, and a
## Tesla-blue orb at each tip that pulses (scale). A clean block flashes it white-hot and swells it for a moment
## (cosmetic only: collision is T.SHIELD_RADIUS maths in gameplay). The golden shield power-up (D-126) redraws it
## GOLD_ARC times as wide with an amber field and a white-gold frame; in its last second only the colour flickers
## (the width it's drawn at is always the width it covers).

const T = preload("res://game/tuning.gd")
const FIELD_IN := 26.0  # the field band runs from SHIELD_RADIUS - FIELD_IN...
const FIELD_OUT := 6.0  # ...to SHIELD_RADIUS + FIELD_OUT
const SHIMMER_HALF := 0.09  # the shimmer's half-length (rad)

var wide := false  # drawn GOLD_ARC times as wide
var gold := false  # drawn in gold
var draws := 0  # how often the shield itself has been drawn (public: the smoke test checks it draws once)
var _shimmer := Node2D.new()
var _orbs: Array[Node2D] = []
var _t := 0.0
var _flash_ang := 0.0  # where the last block landed (local angle): the shimmer jumps there for a moment
var _flash_hold := 0.0
var _swell: Tween


func _ready() -> void:
	_shimmer.draw.connect(_draw_shimmer)
	add_child(_shimmer)
	for i in 2:
		var orb := Node2D.new()
		orb.draw.connect(_draw_orb.bind(orb))
		add_child(orb)
		_orbs.append(orb)
	_place_orbs()


## Only redrawn when something changes.
func set_gold(is_wide: bool, is_gold: bool) -> void:
	if is_wide != wide or is_gold != gold:
		var moved := is_wide != wide
		wide = is_wide
		gold = is_gold
		queue_redraw()
		if moved:
			_place_orbs()


func _half() -> float:
	return T.SHIELD_HALF_ARC * (T.GOLD_ARC if wide else 1.0)


func _place_orbs() -> void:
	var a := _half()
	for i in _orbs.size():
		_orbs[i].position = Vector2.from_angle(a if i == 0 else -a) * T.SHIELD_RADIUS


## The moving parts only move: the shimmer sweeps tip to tip and back, the orbs pulse.
func _process(delta: float) -> void:
	_t += delta
	var a := _half() - SHIMMER_HALF
	if _flash_hold > 0.0:
		_flash_hold -= delta
		_shimmer.rotation = clampf(_flash_ang, -a, a)
	else:
		_shimmer.rotation = a * sin(_t * 2.4)
	var s := 1.0 + 0.22 * sin(_t * 7.0)
	_orbs[0].scale = Vector2(s, s)
	_orbs[1].scale = Vector2(2.0 - s, 2.0 - s)  # out of step with the other: it reads as alive


func _draw() -> void:
	draws += 1
	var r := T.SHIELD_RADIUS
	var a := _half()
	var dark := Color(0, 0, 0, 0.85)
	var field := Config.color("soldier").lightened(0.2) if gold else Config.color("shield")
	var hex := Config.color("text") if gold else Config.color("shield_core").lightened(0.35)
	var frame := Config.color("panel_edge").lightened(0.55) if gold else Config.color("panel_edge")
	var mid := r - (FIELD_IN - FIELD_OUT) * 0.5  # the middle of the field band
	var band := FIELD_IN + FIELD_OUT
	# An energy tether out to the shield. It starts clear of the soldier's head, because the shield centre is
	# at his shoulders and a line from there would cut through his face whenever he aims straight up.
	var from := Vector2(56.0, 0)
	draw_line(from, Vector2(r - FIELD_IN, 0), Color(0, 0, 0, 0.9), 8.0)
	draw_line(from, Vector2(r - FIELD_IN, 0), Color(field, 0.9), 4.0)
	draw_rect(Rect2(from - Vector2(5, 5), Vector2(10, 10)), Color(0, 0, 0, 0.9))
	draw_rect(Rect2(from - Vector2(3, 3), Vector2(6, 6)), field)
	# A soft glow, then the see-through field (a dark wash first, so it reads against any sky)
	draw_arc(Vector2.ZERO, mid, -a - 0.05, a + 0.05, 48, Color(field, 0.16), band + 16.0)
	# (gold: a lighter wash and a more solid field, so it reads as gold, not olive)
	draw_arc(Vector2.ZERO, mid, -a, a, 48, Color(0, 0, 0, 0.12 if gold else 0.35), band)
	draw_arc(Vector2.ZERO, mid, -a, a, 48, Color(field, 0.62 if gold else 0.32), band)
	# The faint hex pattern: small hex outlines spread through the band, two staggered rows
	var n := 10 if not wide else 14
	for i in n:
		var ang := lerpf(-a + 0.08, a - 0.08, (i + 0.5) / n)
		var rr := mid + (7.0 if i % 2 == 0 else -7.0)
		_hex(Vector2.from_angle(ang) * rr, 7.0, Color(hex, 0.55))
	# The face: a bright line where things are blocked
	draw_arc(Vector2.ZERO, r, -a, a, 48, Color(field.lightened(0.4), 0.9), 3.0)
	# The gold frame: outer and inner rims, dark-edged
	draw_arc(Vector2.ZERO, r + FIELD_OUT, -a - 0.02, a + 0.02, 48, dark, 10.0)
	draw_arc(Vector2.ZERO, r + FIELD_OUT, -a, a, 48, frame, 5.0)
	draw_arc(Vector2.ZERO, r - FIELD_IN, -a - 0.02, a + 0.02, 48, dark, 8.0)
	draw_arc(Vector2.ZERO, r - FIELD_IN, -a, a, 48, frame.darkened(0.15), 4.0)
	# Chunky caps at the tips, tying the two rims together
	for s: float in [-1.0, 1.0]:
		draw_set_transform(Vector2.ZERO, s * a, Vector2.ONE)
		var cap := Rect2(r - FIELD_IN - 6.0, -5.0 if s > 0.0 else -3.0, band + 12.0, 8.0)
		draw_rect(cap.grow(2.0), dark)
		draw_rect(cap, frame)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# The "falcon" badge: a red diamond on the face, in the middle
	var c := Vector2(r + FIELD_OUT + 2.0, 0)
	var d := 11.0
	draw_colored_polygon(PackedVector2Array([c + Vector2(-d - 3, 0), c + Vector2(0, -d - 3), c + Vector2(d + 3, 0),
		c + Vector2(0, d + 3)]), dark)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-d, 0), c + Vector2(0, -d), c + Vector2(d, 0), c + Vector2(0, d)]),
		Config.color("bad"))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-d * 0.5, 0), c + Vector2(0, -d * 0.5), c + Vector2(d * 0.5, 0),
		c + Vector2(0, d * 0.5)]), Config.color("accent").lightened(0.3))
	draw_rect(Rect2(c + Vector2(-2, -6), Vector2(3, 3)), Color(1, 1, 1, 0.9))  # a glint


func _hex(c: Vector2, s: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 7:
		pts.append(c + Vector2.from_angle(TAU * k / 6.0) * s)
	draw_polyline(pts, col, 1.5)


func _draw_shimmer() -> void:
	var mid := T.SHIELD_RADIUS - (FIELD_IN - FIELD_OUT) * 0.5
	_shimmer.draw_arc(Vector2.ZERO, mid, -SHIMMER_HALF, SHIMMER_HALF, 8, Color(1, 1, 1, 0.22), FIELD_IN + FIELD_OUT - 4.0)
	_shimmer.draw_arc(Vector2.ZERO, T.SHIELD_RADIUS, -SHIMMER_HALF * 0.7, SHIMMER_HALF * 0.7, 6, Color(1, 1, 1, 0.85), 4.0)


func _draw_orb(orb: Node2D) -> void:
	var col := Config.color("tesla")
	orb.draw_circle(Vector2.ZERO, 12.0, Color(col, 0.3))
	orb.draw_rect(Rect2(-7, -7, 14, 14), Color(0, 0, 0, 0.85))
	orb.draw_rect(Rect2(-5, -5, 10, 10), col)
	orb.draw_rect(Rect2(-2, -2, 4, 4), Color.WHITE)


## A clean block: a white-hot flash and a quick swell that settle back, and the shimmer jumps to where it landed
## (`at`: local angle on the shield, NAN = leave it sweeping).
func flash(at: float = NAN) -> void:
	# Overbright modulate = a quick white-hot flash that settles back to blue
	modulate = Color(3, 3, 3)
	create_tween().tween_property(self, "modulate", Color.WHITE, 0.12)
	if _swell:
		_swell.kill()
	scale = Vector2(1.08, 1.08)
	_swell = create_tween()
	_swell.tween_property(self, "scale", Vector2.ONE, 0.12)
	if not is_nan(at):
		_flash_ang = at
		_flash_hold = 0.15
