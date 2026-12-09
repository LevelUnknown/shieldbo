extends "res://game/parts/06_waves.gd"
## ============================================================================================================
## Gameplay, part 7 of 9: drawing the threats. One object with the other parts (D-140, map in game/gameplay.gd).
##
## Lives here: the threats' shapes (built once, as consts), the laser turret's size, and the draw of each kind
## from the missile to the animals and the heavy wave (with the flicker, heading and hash helpers they share).
## Round A's kinds (D-124: plane, boomerang, bowling ball, monkey, coconut, balloon, bee, cloud, pie) are drawn in
## 08_draw_fx.gd, next to _draw_fx.
## ============================================================================================================

# Shapes for the new threats, built once here instead of as fresh arrays every frame
const NADE_OUTLINE := [Rect2(-11, -13, 22, 28), Rect2(-14, -9, 28, 20), Rect2(-7, -20, 14, 9), Rect2(2, -18, 9, 17)]
const CRATE_DOME := [Rect2(-14, -16, 28, 6), Rect2(-26, -10, 52, 8), Rect2(-32, -2, 64, 10)]
const CRATE_HEM := [-32.0, -10.0, 12.0]  # x of each scallop under the canopy
const CRATE_CORDS := [Vector2(-30, -12), Vector2(0, 0), Vector2(30, 12)]  # canopy x -> box x for each cord
const CRATE_FRAME := [Rect2(-22, 26, 44, 4), Rect2(-22, 66, 44, 4), Rect2(-22, 26, 4, 44), Rect2(18, 26, 4, 44)]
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
const CLOUD_SHAPE := [Rect2(-46, -6, 92, 22), Rect2(-32, -20, 36, 16), Rect2(-6, -28, 34, 24), Rect2(24, -14, 24, 12),
	Rect2(-52, 2, 16, 12)]  # a lumpy storm cloud
const PIE_SHAPE := [Rect2(-16, 4, 32, 7), Rect2(-15, -3, 30, 8), Rect2(-13, -9, 26, 7), Rect2(-9, -13, 8, 5),
	Rect2(2, -12, 7, 4)]  # tin, crust, cream, cream blobs (the cherry goes on top)
const SPLAT_SHAPE := [Rect2(-36, -28, 72, 56), Rect2(-48, -16, 96, 32), Rect2(-24, -40, 48, 80), Rect2(-30, 24, 10, 30),
	Rect2(6, 26, 8, 42), Rect2(28, 18, 9, 24), Rect2(40, -36, 14, 14), Rect2(-58, 20, 12, 12), Rect2(-10, -58, 12, 12)]
	# a custard splat on the screen (drawn 3x): the blob, its drips and flecks
const PUFF_DIRS := [Vector2(1, 0), Vector2(0.7, -0.7), Vector2(0, -1), Vector2(-0.7, -0.7), Vector2(-1, 0),
	Vector2(-0.7, 0.7), Vector2(0, 1), Vector2(0.7, 0.7)]


# ---------------------------------------------------------------- drawing: threats and effects (fx node)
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
