extends CanvasLayer
## The backdrop behind every screen: a soft two-colour gradient and slowly drifting specks.
## It sits below everything (layer -10). A game can hide it (visible = false) and draw its own world.

const DOTS := 70
const UI = preload("res://core/ui.gd")

var _rect: TextureRect
var _dots: Node2D


func _init() -> void:
	layer = -10


func _ready() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Config.color("bg_top"))
	grad.set_color(1, Config.color("bg_bottom"))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	tex.width = 8
	tex.height = 256
	_rect = TextureRect.new()
	_rect.texture = tex
	_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UI.full_rect(_rect)
	add_child(_rect)
	_dots = Specks.new()
	add_child(_dots)


class Specks extends Node2D:
	var pts: Array[Vector3] = []  # x, y, size (speed follows size: near specks move faster)
	var rng := RandomNumberGenerator.new()

	func _ready() -> void:
		rng.seed = 7
		var r := get_viewport().get_visible_rect()
		for i in DOTS:
			pts.append(Vector3(rng.randf() * r.size.x, rng.randf() * r.size.y, rng.randf_range(1.0, 3.6)))

	func _process(delta: float) -> void:
		var r := get_viewport().get_visible_rect()
		for i in pts.size():
			var p := pts[i]
			p.y += p.z * 9.0 * delta
			if p.y > r.size.y + 6.0:
				p.y = -6.0
				p.x = rng.randf() * r.size.x
			pts[i] = p
		queue_redraw()

	func _draw() -> void:
		var c: Color = Config.color("dots")
		for p in pts:
			draw_circle(Vector2(p.x, p.y), p.z, Color(c, 0.12 + p.z * 0.08))
