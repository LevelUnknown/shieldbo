extends Node2D
## The glowing blue shield arc. Drawn once pointing right (+x); gameplay turns it by setting `rotation` to the
## aim angle, so aiming costs nothing per frame. A clean block makes it flash white for a moment.

const T = preload("res://game/tuning.gd")


func _draw() -> void:
	var r := T.SHIELD_RADIUS
	var a := T.SHIELD_HALF_ARC
	var blue := Config.color("shield")
	var core := Config.color("shield_core")
	# An energy tether out to the shield. It starts clear of the soldier's head, because the shield centre is
	# at his shoulders and a line from there would cut through his face whenever he aims straight up.
	var from := Vector2(56.0, 0)
	draw_line(from, Vector2(r - 8.0, 0), Color(0, 0, 0, 0.9), 8.0)
	draw_line(from, Vector2(r - 8.0, 0), Color(blue, 0.9), 4.0)
	draw_rect(Rect2(from - Vector2(5, 5), Vector2(10, 10)), Color(0, 0, 0, 0.9))
	draw_rect(Rect2(from - Vector2(3, 3), Vector2(6, 6)), blue)
	# Glow, a dark backing so it pops against any sky, the bright arc, then the deep-blue core
	draw_arc(Vector2.ZERO, r, -a - 0.04, a + 0.04, 32, Color(blue, 0.18), 34.0)
	draw_arc(Vector2.ZERO, r, -a - 0.02, a + 0.02, 32, Color(0, 0, 0, 0.85), 20.0)
	draw_arc(Vector2.ZERO, r, -a, a, 32, blue, 14.0)
	draw_arc(Vector2.ZERO, r - 1.0, -a + 0.03, a - 0.03, 32, core, 6.0)
	# Chunky white glints on the face of the shield: the "pixel" highlight
	for k in [-0.55, 0.0, 0.55]:
		var p := Vector2.from_angle(a * k) * (r + 3.0)
		draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color(1, 1, 1, 0.85))


func flash() -> void:
	# Overbright modulate = a quick white-hot flash that settles back to blue
	modulate = Color(3, 3, 3)
	create_tween().tween_property(self, "modulate", Color.WHITE, 0.12)
