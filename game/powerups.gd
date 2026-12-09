extends RefCounted
## Power-ups (D-126). They fall in the supply crate's slot as parachute drops: gameplay (game/parts/, D-140: the
## drop slot in 06_waves.gd, collecting in 04_combat.gd, the box drawn by 07_draw_threats.gd) spawns, moves and collides
## them as crates carrying a `power` (a crate while he's hurt, otherwise a power-up, never two drops at once). Let one
## through to collect it; block it and it bursts like a crate. The first of each kind on a device passes through the
## shield to teach it, like the first crate.
##   gold: the shield covers GOLD_ARC times as wide for GOLD_TIME, drawn in gold
##   slow: every threat and spawn runs at SLOW_SCALE for SLOW_TIME (the soldier and his shield don't), a blue tint
## This keeps their timers, tells gameplay how wide the shield is and how fast the threats run, and draws the drop's
## box and the timers on the HUD row (rects only).

const T = preload("res://game/tuning.gd")
const KINDS := ["gold", "slow"]
const NAMES := {"gold": "GOLD SHIELD!", "slow": "SLOW-MO!"}
const HOURGLASS := [Rect2(-9, -12, 18, 3), Rect2(-9, 9, 18, 3), Rect2(-7, -9, 14, 4), Rect2(-4, -5, 8, 4),
	Rect2(-2, -1, 4, 2), Rect2(-4, 1, 8, 4), Rect2(-7, 5, 14, 4)]  # frame bars, then the glass narrowing to its waist
const EMBLEM := [Rect2(-9, -10, 18, 12), Rect2(-7, 2, 14, 4), Rect2(-4, 6, 8, 3)]  # a little heater shield

var gold := 0.0  # seconds left of each (public: the smoke test reads them)
var slow := 0.0
var shield: Node2D  # the shield node, turned gold while the golden shield lasts


func activate(kind: String) -> void:
	if kind == "gold":
		gold = T.GOLD_TIME
		shield.set_gold(true, true)
	elif kind == "slow":
		slow = T.SLOW_TIME


## Counts both down (in real time: slow motion doesn't slow itself). In its last second the golden shield's colour
## flickers; it stays as wide as it covers until it really ends.
func update(dt: float) -> void:
	slow = maxf(0.0, slow - dt)
	if gold > 0.0:
		gold = maxf(0.0, gold - dt)
		shield.set_gold(gold > 0.0, gold > T.POWER_WARN or int(gold * 8.0) % 2 == 0)


func clear() -> void:
	gold = 0.0
	slow = 0.0
	shield.set_gold(false, false)


## How much wider than normal the shield covers right now.
func arc() -> float:
	return T.GOLD_ARC if gold > 0.0 else 1.0


## How fast threats and spawns run right now (1 = normal).
func time_scale() -> float:
	return T.SLOW_SCALE if slow > 0.0 else 1.0


## The blue slow-motion tint's strength (0 = none), flickering in the last second.
func tint() -> float:
	if slow <= 0.0:
		return 0.0
	return 0.14 if slow > T.POWER_WARN or int(slow * 8.0) % 2 == 0 else 0.05


## The drop's box under its parachute, in the crate's drawing transform (the box sits on y 31..65): a gold box with
## a shield emblem, or a blue one with an hourglass, instead of the crate's green cross.
func draw_box(ci: CanvasItem, kind: String) -> void:
	var dark := Color(0, 0, 0, 0.85)
	var col := Config.color("soldier") if kind == "gold" else Config.color("shield")
	ci.draw_rect(Rect2(-17, 31, 34, 34), dark)
	ci.draw_rect(Rect2(-14, 34, 28, 28), col)
	ci.draw_rect(Rect2(-14, 34, 28, 4), col.lightened(0.35))
	ci.draw_rect(Rect2(-14, 58, 28, 4), col.darkened(0.35))
	_icon(ci, kind, Vector2(0, 48), dark)


## The HUD row's timers, left to right from `at` (each chip's centre): a 36 px dark chip with a small icon and a bar
## along its bottom that runs down. Kept inside the HUD band, clear of where threats appear.
func draw_hud(ci: CanvasItem, at: Vector2) -> void:
	var x := at.x
	for kind: String in KINDS:
		var left: float = gold if kind == "gold" else slow
		if left <= 0.0:
			continue
		var full: float = T.GOLD_TIME if kind == "gold" else T.SLOW_TIME
		var c := Vector2(x, at.y)
		ci.draw_rect(Rect2(c - Vector2(18, 18), Vector2(36, 36)), Color(0, 0, 0, 0.6))
		ci.draw_set_transform(c + Vector2(0, -3), 0.0, Vector2(0.75, 0.75))
		_icon(ci, kind, Vector2.ZERO, Color(0, 0, 0, 0.85))
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var col := Config.color("soldier") if kind == "gold" else Config.color("shield")
		ci.draw_rect(Rect2(c + Vector2(-15, 10), Vector2(30, 6)), Color(0, 0, 0, 0.85))
		ci.draw_rect(Rect2(c + Vector2(-14, 11), Vector2(28.0 * left / full, 4)), col)
		x += 44.0


func _icon(ci: CanvasItem, kind: String, c: Vector2, dark: Color) -> void:
	var shapes: Array = EMBLEM if kind == "gold" else HOURGLASS
	var fill := Config.color("fire") if kind == "gold" else Config.color("text")
	for r: Rect2 in shapes:
		ci.draw_rect(Rect2(c + r.position - Vector2(2, 2), r.size + Vector2(4, 4)), dark)
	for r: Rect2 in shapes:
		ci.draw_rect(Rect2(c + r.position, r.size), fill)
	if kind == "slow":
		ci.draw_rect(Rect2(c + Vector2(-5, 6), Vector2(10, 3)), Config.color("fire"))  # sand in the bottom
