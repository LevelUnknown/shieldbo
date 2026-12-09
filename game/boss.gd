extends Node2D
## A boss fight (D-125). After every BOSS_EVERY-th wave a big cartoon machine comes in at the top, below the HUD:
## odd fights a helicopter (missiles and machine-gun bursts), even fights a giant robot crab (claw rockets and eye
## lasers). It attacks with the existing kinds, fired from its own guns through gameplay's spawn(); some go out to a
## side first and come in from 50-70 deg off overhead, so a fight can't be won with the shield held still. Shots
## the soldier deflects bend toward it and damage it by kind (BOSS_DAMAGE: gameplay steers them and calls hit()). Beaten, it falls apart in
## a cartoon explosion of bolts and smoke (never fire on the soldier) and pays BOSS_BONUS x the fight number; not
## beaten in BOSS_TIME, it flies (or scuttles) away.
##
## Owned by gameplay (game/gameplay.gd over game/parts/, D-140), a child of its world node just under the threats.
## Gameplay's _process calls update() every frame (slowed by slow motion, like every threat); parts/06_waves.gd
## starts and ends the fight (when act becomes "done"), parts/04_combat.gd steers deflects home to it
## (_home_to_boss), and parts/08_draw_fx.gd draws the HP bar on its overlay (draw_bar). It draws itself with rects only, in local coordinates, and moves by `position`.

signal defeated(bonus: int)
signal escaped  # time ran out: it's leaving

# Attack patterns, one entry per attack, cycled. side_*: out to a side, then in from 50-70 deg off overhead
const HELI_GENTLE := ["missile", "side_missile", "side_missile"]  # the first fight: missiles only, slowly, most of
	# them from the sides (so it can't be won by holding the shield up)
const HELI := ["twin_missile", "side_missile", "burst", "side_missile", "homing"]
const CRAB := ["rocket", "side_rocket", "laser", "homing"]
const CRAB_LATE := ["homing", "twin_rocket", "side_rocket", "laser", "side_rocket"]  # from BOSS_TWIN_FROM
# (in every pattern the attack after a homing missile is never a side shot: the homing one takes long to get there,
# and a side shot fired right after it would land at about the same time, often from the other side)
const T = preload("res://game/tuning.gd")
# The helicopter, facing right (+x), its middle at (0, 0): about 240 x 90 px
const HELI_HULL := [Rect2(-50, -30, 90, 48), Rect2(38, -22, 18, 34), Rect2(-110, -18, 64, 12), Rect2(-120, -38, 14, 32)]
	# body, nose, tail boom, tail fin
const HELI_PODS := [Rect2(-34, 18, 28, 10), Rect2(4, 18, 28, 10)]  # missile pods under the body
const HELI_SKIDS := [Rect2(-44, 34, 88, 5), Rect2(-32, 24, 5, 12), Rect2(26, 24, 5, 12)]
# The robot crab, facing the soldier (down), its middle at (0, 0): about 250 x 120 px
const CRAB_SHELL := [Rect2(-60, -26, 120, 44), Rect2(-48, -34, 96, 10), Rect2(-36, 18, 72, 8)]
const CRAB_ARMS := [Rect2(-86, -4, 30, 10), Rect2(56, -4, 30, 10)]
const CRAB_CLAWS := [Rect2(-112, -22, 30, 16), Rect2(-112, 2, 30, 12), Rect2(82, -22, 30, 16), Rect2(82, 2, 30, 12)]
const CRAB_STALKS := [Rect2(-22, -54, 6, 24), Rect2(16, -54, 6, 24)]
const CRAB_LEGS := [Rect2(-58, 16, 8, 26), Rect2(-40, 20, 8, 26), Rect2(32, 20, 8, 26), Rect2(50, 16, 8, 26)]

var spawner: Callable  # gameplay's spawn(kind, angle, dist): how it fires
var clear_check: Callable  # gameplay's arrival spacing (D-128): may these planned shots go now?
var rng := RandomNumberGenerator.new()  # gameplay's own, shared: a run (and a bot run from --seed) replays exactly
var active := false
var kind := ""  # "heli" or "crab"
var fight := 0  # 1 for the first fight of the run, 2 for the second...
var hp := 0.0
var max_hp := 0.0
var act := ""  # enter -> fight -> explode or leave -> done
var act_t := 0.0
var time_left := 0.0
var _fire_in := 0.0
var _gap := 0.0
var _shots := 0
var _flash := 0.0
var _clock := 0.0
var _smoke_in := 0.0
var _from := Vector2.ZERO  # where it flew in from (and, exploding, where it shudders round)
var _home := Vector2.ZERO  # the middle of its sway
var _rect := Rect2(0, 0, 720, 1280)
var _center := Vector2(360, 1070)  # the soldier's shield centre: what it shoots at
var _bits: Array[Dictionary] = []  # its own sparks, smoke, bolts and nuts: {pos, vel, age, life, type, rot, spin}
var _pattern: Array = []
var _side := 1.0  # which side the next side shot goes out to (they alternate)
var _had_bits := false
var _planned: Array = []  # the next attack, worked out once (so a held one doesn't change): [[what, offset, way]]
var _held := 0.0


## Where it fights: the screen, the shield centre, and the line it hovers on (BOSS_Y under the HUD line).
func layout(rect: Rect2, center: Vector2, top_line: float) -> void:
	_rect = rect
	_center = center
	_home = Vector2(rect.get_center().x, top_line + T.BOSS_Y)


## The n-th fight of the run begins: it flies in from above the screen.
func begin(n: int) -> void:
	fight = n
	kind = "heli" if n % 2 == 1 else "crab"
	if kind == "heli":
		_pattern = HELI_GENTLE if n < T.BOSS_TWIN_FROM else HELI
	else:
		_pattern = CRAB if n < T.BOSS_TWIN_FROM else CRAB_LATE
	_gap = maxf(T.BOSS_GAP_MIN, T.BOSS_GAP_FIRST - T.BOSS_GAP_STEP * (n - 1))
	# HP from how much damage its attacks can do per second if all are blocked, so every fight lasts about
	# BOSS_FIGHT_TIME, whatever it fires and however fast
	var per_attack := 0.0
	for a: String in _pattern:
		per_attack += _damage_of(a)
	per_attack /= _pattern.size()
	max_hp = maxf(T.BOSS_HP_MIN, roundf(per_attack / _gap * (T.BOSS_FIGHT_TIME - T.BOSS_LEAD)))
	hp = max_hp
	_fire_in = 0.6
	_shots = 0
	_planned = []
	_held = 0.0
	time_left = T.BOSS_TIME
	act = "enter"
	act_t = 0.0
	active = true
	_from = Vector2(_home.x, _rect.position.y - 120.0)
	position = _from
	Audio.sfx("click", 0.45)


func fighting() -> bool:
	return active and act == "fight"


func entering() -> bool:
	return active and act == "enter"


func hit_radius() -> float:
	return T.BOSS_HIT_R


## After CONTINUE: hold its fire for the grace, and give back the time. An attack it was holding back (spacing) is
## dropped: it plans afresh after the grace.
func hold(secs: float) -> void:
	_fire_in = maxf(_fire_in, secs)
	time_left += secs
	_planned = []
	_held = 0.0


## The damage one attack does if it's blocked and comes back.
func _damage_of(attack: String) -> float:
	match attack:
		"missile", "side_missile":
			return T.BOSS_DAMAGE["missile"]
		"twin_missile":
			return 2.0 * T.BOSS_DAMAGE["missile"]
		"burst":
			return T.BURST_SHOTS * T.BOSS_DAMAGE["bullet"]
		"homing":
			return T.BOSS_DAMAGE["homing"]
		"rocket", "side_rocket":
			return T.BOSS_DAMAGE["rocket"]
		"twin_rocket":
			return 2.0 * T.BOSS_DAMAGE["rocket"]
		"laser":
			return T.BOSS_LASER_DAMAGE
	return 1.0


## A deflected shot reached it.
func hit(dmg: float, at: Vector2) -> void:
	if act != "fight":
		return
	hp = maxf(0.0, hp - dmg)
	if hp <= 0.001:
		hp = 0.0  # bullets do 0.2 each: float leftovers like 5e-17 count as beaten (the bar is already empty)
	_flash = 0.12
	Audio.sfx("click", 0.9)
	for i in 6:  # a white-and-yellow star where it struck
		_bits.append({"pos": at, "vel": Vector2.from_angle(TAU * i / 6.0) * 180.0, "age": 0.0, "life": 0.25,
			"type": 3, "rot": float(i % 2), "spin": 0.0})  # (a spark's rot picks white or yellow)
	if hp == 0.0:
		act = "explode"
		act_t = 0.0
		_from = position
		_smoke_in = 0.0
		defeated.emit(T.BOSS_BONUS * fight)


## dt runs the fight (slowed by slow motion, like every threat); real_dt ages its sparks, smoke and bolts.
func update(dt: float, real_dt: float) -> void:
	_clock += dt
	_flash = maxf(0.0, _flash - real_dt)
	_update_bits(real_dt)
	if not active:
		if _had_bits:
			queue_redraw()  # once more after the last bit has gone, to clear it
		_had_bits = not _bits.is_empty()
		return
	act_t += dt
	match act:
		"enter":
			var k := clampf(act_t / T.BOSS_ENTER, 0.0, 1.0)
			position = _from.lerp(_home, 1.0 - (1.0 - k) * (1.0 - k))  # eases in to a hover
			if k >= 1.0:
				act = "fight"
				act_t = 0.0
		"fight":
			time_left -= dt
			var sway := sin(_clock * TAU * T.BOSS_SWAY_HZ) * _rect.size.x * T.BOSS_SWAY
			position = _home + Vector2(sway, sin(_clock * 2.3) * 6.0)
			_fire_in -= dt
			if _fire_in <= 0.0:
				if _planned.is_empty():
					_planned = _plan()
				if _held < T.HOLD_MAX and clear_check.is_valid() and not clear_check.call(_planned):
					_held += dt  # spacing (D-128): its shots would land with something out of reach: a moment later
				else:
					_attack(_planned)
					_planned = []
					_held = 0.0
					_fire_in = _gap
			if hp < max_hp * 0.4:
				_smoke(real_dt)  # badly hurt: it trails smoke
			if time_left <= 0.0:
				act = "leave"
				act_t = 0.0
				escaped.emit()
		"leave":
			# The helicopter climbs away off the top; the crab scuttles off the nearer side. Done once all of it is out
			# of sight, however wide the screen (or after a few seconds whatever happens)
			var gone := false
			if kind == "heli":
				position.y -= (120.0 + 500.0 * act_t) * dt
				gone = position.y < _rect.position.y - 110.0
			else:
				position.x += signf(position.x - _rect.get_center().x + 0.1) * 420.0 * dt
				gone = absf(position.x - _rect.get_center().x) > _rect.size.x * 0.5 + 130.0
			if gone or act_t >= 4.0:
				act = "done"
		"explode":
			position = _from + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4))  # shuddering apart
			_smoke_in -= dt
			if _smoke_in <= 0.0:
				_smoke_in = 0.12
				_burst_apart()
			if act_t >= T.BOSS_BOOM:
				act = "done"
	queue_redraw()


## The next attack from its pattern, as shots [what, gun offset from its middle, turning point (INF: none)]: the
## helicopter's missile pods, chin gun and (homing) pods, the crab's claws and eyes. Side shots go out to alternating
## sides first, to a turning point 50-70 deg off overhead.
func _plan() -> Array:
	var attack: String = _pattern[_shots % _pattern.size()]
	var n := _shots + 1
	var pod := Vector2(-20.0 if n % 2 == 0 else 18.0, 32.0)  # helicopter: alternate pods
	var claw := Vector2(100.0 if n % 2 == 0 else -100.0, 0.0)  # crab: alternate claws
	var none := Vector2.INF
	match attack:
		"missile":
			return [["missile", pod, none]]
		"twin_missile":
			return [["missile", Vector2(-20, 32), none], ["missile", Vector2(18, 32), none]]
		"side_missile":
			return [["missile", Vector2(_side * 20.0, 32.0), _side_way()]]
		"burst":
			return [["burst", Vector2(_face() * 60.0, 18.0), none]]
		"homing":
			return [["homing", pod if kind == "heli" else claw, none]]
		"rocket":
			return [["rocket", claw, none]]
		"twin_rocket":
			return [["rocket", Vector2(-100, 0), none], ["rocket", Vector2(100, 0), none]]
		"side_rocket":
			return [["rocket", Vector2(_side * 100.0, 0.0), _side_way()]]
		"laser":
			return [["laser", Vector2(-19.0 if n % 2 == 0 else 19.0, -58.0), none]]
	return []


## Fires a planned attack.
func _attack(shots: Array) -> void:
	_shots += 1
	var side_shot := false
	for shot: Array in shots:
		var t := _fire(shot[0], shot[1])
		if shot[2] != Vector2.INF:
			t["way"] = shot[2]
			side_shot = true
	if side_shot:
		_side = -_side


## Fires from a gun at `offset` from its middle. Returns the new threat, marked as the boss's (when it's beaten, its
## shots still in the air turn into puffs). Emitters (a burst's gun, a laser's eye) follow the boss as it sways.
func _fire(what: String, offset: Vector2) -> Dictionary:
	var rel := position + offset - _center
	var t: Dictionary = spawner.call(what, rel.angle(), rel.length())
	t["boss"] = true
	if what == "burst" or what == "laser":
		t["follow"] = offset
	Audio.sfx("click", 1.2, -6.0)
	return t


## A side shot's turning point, 50-70 deg off overhead on the current side: it flies out there, then curves in at him
## (gameplay steers it: _steer_way).
func _side_way() -> Vector2:
	var off := rng.randf_range(T.BOSS_SIDE_MIN, T.BOSS_SIDE_MAX)
	var way := _center + Vector2.from_angle(-PI / 2.0 + _side * off) * T.BOSS_WAY_DIST
	way.x = clampf(way.x, _rect.position.x + 40.0, _rect.end.x - 40.0)  # on screen, so it's always in sight
	return way


func _face() -> float:
	return 1.0 if _center.x >= position.x else -1.0


func _smoke(dt: float) -> void:
	_smoke_in -= dt
	if _smoke_in <= 0.0:
		_smoke_in = 0.25
		var at := position + (Vector2(-100.0 * _face(), -12.0) if kind == "heli" else Vector2(rng.randf_range(-40.0, 40.0), -20.0))
		_bits.append({"pos": at, "vel": Vector2(0, -40), "age": 0.0, "life": 0.7, "type": 2, "rot": 0.0, "spin": 0.0})


## Falling apart: a puff of smoke somewhere on it, and bolts and nuts flying off under gravity.
func _burst_apart() -> void:
	var at := position + Vector2(rng.randf_range(-80, 80), rng.randf_range(-30, 30))
	_bits.append({"pos": at, "vel": Vector2(0, -30), "age": 0.0, "life": 0.6, "type": 2, "rot": 0.0, "spin": 0.0})
	for k in 3:
		_bits.append({"pos": at, "vel": Vector2(rng.randf_range(-260, 260), rng.randf_range(-380, -120)), "age": 0.0,
			"life": 1.6, "type": k % 2, "rot": rng.randf() * TAU, "spin": rng.randf_range(-10, 10)})
	Audio.sfx("click", rng.randf_range(0.3, 0.5))


func _update_bits(dt: float) -> void:
	var i := _bits.size() - 1
	while i >= 0:  # in place, newest last: no new array every frame
		var b := _bits[i]
		b["age"] += dt
		if b["age"] >= b["life"]:
			_bits.remove_at(i)
		else:
			if int(b["type"]) <= 1:
				b["vel"] = (b["vel"] as Vector2) + Vector2(0, 900.0 * dt)  # bolts and nuts fall
			b["pos"] = (b["pos"] as Vector2) + (b["vel"] as Vector2) * dt
			b["rot"] += float(b["spin"]) * dt
		i -= 1


# ---------------------------------------------------------------- drawing (rects only)
func _draw() -> void:
	if active and act != "done":
		var a := 1.0
		if act == "explode":
			a = 1.0 - clampf((act_t - (T.BOSS_BOOM - 0.4)) / 0.4, 0.0, 1.0)  # gone at the end of the explosion
		var white := _flash > 0.0 or (act == "explode" and int(act_t * 16.0) % 2 == 0)
		if kind == "heli":
			_draw_heli(a, white)
		else:
			_draw_crab(a, white)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for b in _bits:
		var k: float = b["age"] / b["life"]
		var p: Vector2 = (b["pos"] as Vector2) - position
		match int(b["type"]):
			0, 1:  # a nut (a square with a hole) or a bolt (a long head-and-shank), tumbling
				draw_set_transform(p, b["rot"], Vector2.ONE)
				var grey := Color(Config.color("missile"), 1.0 - k * k)
				if int(b["type"]) == 0:
					draw_rect(Rect2(-6, -6, 12, 12), Color(0, 0, 0, 0.8 * (1.0 - k * k)))
					draw_rect(Rect2(-4, -4, 8, 8), grey)
					draw_rect(Rect2(-1.5, -1.5, 3, 3), Color(0, 0, 0, 0.8 * (1.0 - k * k)))  # its hole fades too
				else:
					draw_rect(Rect2(-8, -3, 16, 6), Color(0, 0, 0, 0.8 * (1.0 - k * k)))
					draw_rect(Rect2(-7, -2, 14, 4), grey)
					draw_rect(Rect2(-9, -4, 4, 8), grey)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			2:  # smoke: a grey square growing and fading
				var sz := 16.0 + 30.0 * k
				draw_rect(Rect2(p - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), Color(Config.color("muted"), 0.7 * (1.0 - k)))
			3:  # a hit spark: a short white-and-yellow ray
				var d := (b["vel"] as Vector2).normalized()
				var col := Config.color("text") if float(b["rot"]) == 0.0 else Config.color("soldier")
				draw_line(p + d * (4.0 + 30.0 * k), p + d * (12.0 + 40.0 * k), Color(col, 1.0 - k), 4.0)


func _draw_heli(a: float, white: bool) -> void:
	# A cartoon helicopter: grey body with a red stripe, a bubble windscreen with two cross eyes, a spinning rotor
	# (a bar that widens and narrows), tail rotor, missile pods and skids. It faces the soldier.
	var face := _face()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(face, 1.0))
	var dark := Color(0, 0, 0, 0.9 * a)
	var body := Color(Config.color("text") if white else Config.color("missile"), a)
	var metal := Color(Config.color("muted").darkened(0.45), a)
	var spin := absf(cos(_clock * 30.0))
	var w := 30.0 + 140.0 * spin
	draw_rect(Rect2(-w * 0.5 - 2.0, -50, w + 4.0, 10), dark)
	draw_rect(Rect2(-w * 0.5, -48, w, 6), metal)  # the rotor
	draw_rect(Rect2(-5, -44, 10, 16), dark)
	draw_rect(Rect2(-3, -42, 6, 14), metal)
	for r: Rect2 in HELI_HULL:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in HELI_PODS:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in HELI_SKIDS:
		draw_rect(r.grow(2.0), dark)
	for r: Rect2 in HELI_SKIDS:
		draw_rect(r, metal)
	for r: Rect2 in HELI_HULL:
		draw_rect(r, body)
	for r: Rect2 in HELI_PODS:
		draw_rect(r, metal)
		draw_rect(Rect2(r.end.x - 6.0, r.position.y, 6, r.size.y), Color(Config.color("rocket"), a))  # red tips
	draw_rect(Rect2(-50, -6, 90, 6), Color(Config.color("rocket"), a))  # the stripe
	draw_rect(Rect2(-108, -14, 60, 3), Color(Config.color("rocket"), a))
	draw_rect(Rect2(-50, 10, 90, 8), Color(body.darkened(0.3), a))  # its shaded belly
	var tr := 4.0 + 18.0 * absf(sin(_clock * 34.0))  # the tail rotor
	draw_rect(Rect2(-113.0 - tr * 0.5, -24, tr, 4), metal)
	draw_rect(Rect2(-115, -22.0 - tr * 0.5, 4, tr), metal)
	draw_rect(Rect2(12, -26, 34, 22), dark)
	draw_rect(Rect2(14, -24, 30, 18), Color(Config.color("ice"), a))  # windscreen
	draw_rect(Rect2(19, -19, 8, 8), Color(Config.color("text"), a))  # eyes...
	draw_rect(Rect2(31, -19, 8, 8), Color(Config.color("text"), a))
	draw_rect(Rect2(23, -16, 4, 5), dark)
	draw_rect(Rect2(35, -16, 4, 5), dark)
	draw_rect(Rect2(18, -23, 10, 3), dark)  # ...under cross brows (a cartoon baddie, not a scary one)
	draw_rect(Rect2(30, -22, 10, 3), dark)
	draw_rect(Rect2(52, 14, 14, 8), dark)  # the chin gun
	draw_rect(Rect2(54, 16, 12, 4), metal)


func _draw_crab(a: float, white: bool) -> void:
	# A giant robot crab on little jets: a red shell with rivets, big grey-and-red claws, eyes on stalks, wiggling legs
	var dark := Color(0, 0, 0, 0.9 * a)
	var shell := Color(Config.color("text") if white else Config.color("bandana"), a)
	var metal := Color(Config.color("missile"), a)
	var wig := 3.0 * sin(_clock * 14.0)
	for i in 2:  # the jets keeping it up
		var x := -30.0 if i == 0 else 22.0
		var f := 10.0 + 8.0 * absf(sin(_clock * 23.0 + i))
		draw_rect(Rect2(x, 26, 8, f), Color(Config.color("fire"), a))
		draw_rect(Rect2(x + 2.0, 26, 4, f * 0.6), Color(1, 1, 0.75, a))
	for i in CRAB_LEGS.size():
		var r: Rect2 = CRAB_LEGS[i]
		var leg := Rect2(r.position + Vector2(0, wig if i % 2 == 0 else -wig), r.size)
		draw_rect(leg.grow(2.0), dark)
		draw_rect(leg, metal)
	for r: Rect2 in CRAB_ARMS:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in CRAB_CLAWS:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in CRAB_STALKS:
		draw_rect(r.grow(2.0), dark)
	for r: Rect2 in CRAB_SHELL:
		draw_rect(r.grow(3.0), dark)
	for r: Rect2 in CRAB_ARMS:
		draw_rect(r, metal)
	for r: Rect2 in CRAB_CLAWS:
		draw_rect(r, shell)
	for r: Rect2 in CRAB_STALKS:
		draw_rect(r, metal)
	for r: Rect2 in CRAB_SHELL:
		draw_rect(r, shell)
	draw_rect(Rect2(-48, -34, 96, 4), Color(shell.lightened(0.3), a))  # the lit top of the shell
	for i in 5:  # rivets
		draw_rect(Rect2(-44 + i * 20, -16, 5, 5), metal)
	for i in 2:  # eyes on the stalks, looking down at him
		var x := -28.0 if i == 0 else 10.0
		draw_rect(Rect2(x - 2.0, -70, 22, 20), dark)
		draw_rect(Rect2(x, -68, 18, 16), Color(Config.color("text"), a))
		draw_rect(Rect2(x + 6.0, -60, 6, 7), dark)
	draw_rect(Rect2(-14, 4, 28, 5), dark)  # a grumpy little mouth


## The boss's HP bar, centred under the HUD: drawn on gameplay's overlay so it never shakes.
func draw_bar(ci: CanvasItem, top: float, font: Font) -> void:
	if not active or act == "done":
		return
	var w := 300.0
	var at := Vector2(_rect.get_center().x - w * 0.5, top + 108.0)
	var a := 1.0 if act != "leave" else 1.0 - clampf(act_t / T.BOSS_LEAVE, 0.0, 1.0)
	ci.draw_rect(Rect2(at - Vector2(3, 3), Vector2(w + 6.0, 20)), Color(0, 0, 0, 0.85 * a))
	ci.draw_rect(Rect2(at, Vector2(w, 14)), Color(Config.color("panel"), a))
	var k := hp / max_hp
	ci.draw_rect(Rect2(at, Vector2(w * k, 14)), Color(Config.color("bad"), a))
	ci.draw_rect(Rect2(at, Vector2(w * k, 4)), Color(Config.color("bad").lightened(0.4), a))
	ci.draw_string(font, at + Vector2(0, -6), "BOSS", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(Config.color("panel_edge"), a))
