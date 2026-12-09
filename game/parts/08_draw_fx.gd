extends "res://game/parts/07_draw_threats.gd"
## ============================================================================================================
## Gameplay, part 8 of 9: drawing the fx layer and the overlay. One object with the other parts (D-140, map in
## game/gameplay.gd).
##
## Lives here: _draw_fx (the fx node: every threat, beam, spark and puff, each frame), round A's draws (D-124),
## the cream and shurikens, and the overlay (HP pips, the crosshair, the freeze panel, the pie splat, the
## onboarding hand and the wave banner).
## ============================================================================================================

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
		var font := _font  # (UI.font(true), or the fallback: looked up once in _ready)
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
var _pips: Array = []  # the HP pips' polygons, built once per layout (_build_pips, D-141)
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
		_draw_pip(i, i < hp)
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


func _draw_pip(i: int, full: bool) -> void:
	# A tiny heater shield per hit point, top left (the HUD owns top centre and top right). Its outline, face and core
	# are built once per layout (_build_pips), not every frame (D-141).
	var pip: Array = _pips[i]
	var a := 1.0 if full else 0.3
	overlay.draw_colored_polygon(pip[0], Color(0, 0, 0, 0.85 * a))
	overlay.draw_colored_polygon(pip[1], Color(Config.color("shield") if full else Config.color("muted"), a))
	if full:
		overlay.draw_colored_polygon(pip[2], Config.color("shield_core"))


## The HP pips' polygons in overlay coordinates: [outline, face, core] for each, top left under the notch. Called by
## _layout (the screen size or the notch changed).
func _build_pips() -> void:
	_pips.clear()
	var shape := PackedVector2Array([Vector2(-13, -15), Vector2(13, -15), Vector2(13, 3), Vector2(0, 17), Vector2(-13, 3)])
	for i in T.MAX_HP:
		var c := Vector2(_rect.position.x + 50 + i * 48, _safe_top + 66)
		var outer := PackedVector2Array()
		var inner := PackedVector2Array()
		for p in shape:
			outer.append(c + p * 1.25)
			inner.append(c + p * 0.55 + Vector2(0, -1))
		_pips.append([outer, _offset(shape, c), inner])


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
	var font := _font  # (UI.font(true), or the fallback: looked up once in _ready)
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
