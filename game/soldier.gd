extends Node2D
## The jungle ground strip and the soldier standing on it, in chunky 8-px NES blocks (G-ART).
## Drawn once and only redrawn when the screen size changes. The soldier is a child node ("body") so he can
## blink while invulnerable and fall over at game over without the ground blinking or falling with him.
## A UFO's tractor beam (D-136) lifts him (set_lift moves the body up); while he's off the ground his legs kick, the
## body redrawn at 8 Hz only then, and he lands with a squash.

const T = preload("res://game/tuning.gd")

# The soldier, 8 blocks wide and 14 tall, feet at the bottom centre. Letters pick the colour.
const SPRITE := [
	"..HHHH..",
	".BBBBBB.",
	"..SSSS..",
	"..SSSS..",
	"...SS...",
	".TTTTTT.",
	"STTKTTTS",
	"STTTKTTS",
	"S.TTTT.S",
	"..KKKK..",
	".TT..TT.",
	".TT..TT.",
	".TT..TT.",
	"KKK..KKK",
]
# The bandana's two tails flying out to the left of the head: [column, row] in the same block grid.
const TAILS := [[-1, 1], [-2, 1], [-3, 2], [-1, 2], [-2, 3]]

var body := Node2D.new()
var _rect := Rect2(0, 0, 720, 1280)
var _ground_y := 1140.0
var _lift := 0.0  # how high a tractor beam holds him off the ground (D-136)
var _kick := 0  # which leg is kicked out while he's lifted (0 = standing: none)
var _kick_t := 0.0
var landed := 0  # landings after a lift (public: the smoke test reads it)


func _ready() -> void:
	body.draw.connect(_draw_body)
	add_child(body)


## Where the ground top is and how big the screen is. Called by gameplay on start and on every resize.
func layout(rect: Rect2, ground_y: float) -> void:
	_rect = rect
	_ground_y = ground_y
	body.position = Vector2(rect.get_center().x, ground_y - _lift)
	queue_redraw()
	body.queue_redraw()


func reset() -> void:
	body.rotation = 0.0
	body.visible = true
	body.scale = Vector2.ONE
	set_lift(0.0)


## Held h px off the ground by a tractor beam (0 = standing). Only moves the body; it's redrawn when he leaves or
## touches the ground (the shadow) and, while lifted, at 8 Hz for his kicking legs.
func set_lift(h: float) -> void:
	var was := _lift
	_lift = maxf(0.0, h)
	body.position.y = _ground_y - _lift
	if (was > 0.0) != (_lift > 0.0):
		_kick = 1 if _lift > 0.0 else 0
		_kick_t = 0.0
		body.queue_redraw()


## Back on the ground after a lift: a squash that springs back.
func land() -> void:
	landed += 1
	body.scale = Vector2(1.25, 0.75)
	var tw := body.create_tween()
	tw.tween_property(body, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if _lift <= 0.0:
		return
	_kick_t += delta
	if _kick_t >= 0.125:  # 8 Hz: the legs kick one after the other
		_kick_t = 0.0
		_kick = -_kick
		body.queue_redraw()


func fall() -> void:
	# Topple backwards over his heels, like a Contra death
	var tw := body.create_tween()
	tw.tween_property(body, "rotation", -PI / 2.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


# ---------------------------------------------------------------- drawing
func _draw() -> void:
	var px := T.PIXEL
	var x0 := floorf(_rect.position.x / px) * px
	var x1 := _rect.end.x
	var ground := Config.color("ground")
	var top := Config.color("ground_top")
	# Dark jungle bushes behind the ground line: a lumpy skyline of blocks, the same every game
	var bush := Config.color("bg_bottom").darkened(0.35)
	var x := x0
	while x < x1:
		var h := px * (2.0 + roundf(2.0 + 1.6 * sin(x * 0.011) + 1.2 * sin(x * 0.037 + 1.3)))
		draw_rect(Rect2(x, _ground_y - h, px, h), bush)
		x += px
	# The ground itself, a bright lip, then grass tufts poking up and dark dirt specks below
	draw_rect(Rect2(_rect.position.x, _ground_y, _rect.size.x, _rect.end.y - _ground_y), ground)
	draw_rect(Rect2(_rect.position.x, _ground_y, _rect.size.x, px), top)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7  # a fixed seed: the jungle looks identical on every run and every resize
	x = x0
	while x < x1:
		var roll := rng.randi() % 9
		if roll == 0:
			draw_rect(Rect2(x, _ground_y - px * 2.0, px, px * 2.0), top)
		elif roll < 3:
			draw_rect(Rect2(x, _ground_y - px, px, px), top)
		x += px
	var dirt := ground.darkened(0.35)
	var y := _ground_y + px * 2.0
	while y < _rect.end.y:
		x = x0
		while x < x1:
			if rng.randi() % 7 == 0:
				draw_rect(Rect2(x, y, px, px), dirt)
			x += px
		y += px


func _draw_body() -> void:
	var px := T.PIXEL
	var cols := {
		"H": Config.color("panel"),
		"B": Config.color("bandana"),
		"S": Config.color("skin"),
		"T": Config.color("soldier"),
		"K": Config.color("panel"),
	}
	var rows := SPRITE.size()
	var origin := Vector2(-4.0 * px, -rows * px)  # top-left of the grid, feet at (0, 0)
	# A soft shadow on the ground under his boots (none while a beam holds him up)
	if _lift <= 0.0:
		body.draw_rect(Rect2(-5.0 * px, -2.0, 10.0 * px, 6.0), Color(0, 0, 0, 0.35))
	# Pass 1: a black outline, like an NES sprite, by drawing every block slightly larger in black
	var outline := Color(0, 0, 0, 0.9)
	for cell in _cells():
		var p: Vector2 = origin + Vector2(cell[0], cell[1]) * px
		body.draw_rect(Rect2(p - Vector2(3, 3), Vector2(px + 6, px + 6)), outline)
	# Pass 2: the colours. The right-hand side is a shade darker so he reads as solid, not flat
	for cell in _cells():
		var c: int = cell[0]
		var col: Color = cols[cell[2]]
		if c >= 5 and cell[2] in ["S", "T"]:
			col = col.darkened(0.18)
		body.draw_rect(Rect2(origin + Vector2(c, cell[1]) * px, Vector2(px, px)), col)
	# Eyes: two small dark squares, half a block, so the face has a direction
	var eye := Config.color("panel")
	body.draw_rect(Rect2(origin + Vector2(2.5 * px, 2.5 * px), Vector2(4, 4)), eye)
	body.draw_rect(Rect2(origin + Vector2(4.5 * px, 2.5 * px), Vector2(4, 4)), eye)


func _cells() -> Array:
	# Every filled block as [column, row, letter], tails included
	var out := []
	for r in SPRITE.size():
		var line: String = SPRITE[r]
		for c in line.length():
			if line[c] != ".":
				out.append([c, r, line[c]])
	for t in TAILS:
		out.append([t[0], t[1], "B"])
	if _kick != 0:
		# Lifted: one leg (the rows below the belt) kicks out a block sideways and up, the other hangs; they swap
		for cell in out:
			if cell[1] >= 11 and ((_kick > 0 and cell[0] < 4) or (_kick < 0 and cell[0] >= 4)):
				cell[0] += -1 if cell[0] < 4 else 1
				cell[1] -= 1
	return out
