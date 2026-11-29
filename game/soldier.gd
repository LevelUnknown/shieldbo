extends Node2D
## The jungle ground strip and the soldier standing on it, in chunky 8-px NES blocks (G-ART).
## Drawn once and only redrawn when the screen size changes. The soldier is a child node ("body") so he can
## blink while invulnerable and fall over at game over without the ground blinking or falling with him.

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


func _ready() -> void:
	body.draw.connect(_draw_body)
	add_child(body)


## Where the ground top is and how big the screen is. Called by gameplay on start and on every resize.
func layout(rect: Rect2, ground_y: float) -> void:
	_rect = rect
	_ground_y = ground_y
	body.position = Vector2(rect.get_center().x, ground_y)
	queue_redraw()
	body.queue_redraw()


func reset() -> void:
	body.rotation = 0.0
	body.visible = true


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
	# A soft shadow on the ground under his boots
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
	return out
