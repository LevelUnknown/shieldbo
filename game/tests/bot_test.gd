extends Node
## Bot playtest: a scripted player that plays the real game like a person would (it reacts after a delay, moves its
## "finger" at a human speed, aims a little off, and lets supply crates and power-ups through), then reports how far
## it got. Test only, not part of the game. Plays through the real shell (title -> game -> game over), no continue.
## Run fast and headless with fixed steps (game time, not wall time):
##   godot --headless --fixed-fps 60 --path . res://game/tests/bot_test.tscn ++ --skill=average --runs=5 --seed=1
## Skills: kid, average, good. Prints one line per run and a summary.
## --checksum: also prints "CHK run N <hex>" every 60 frames (a hash of frame, score, HP, wave, blocks, threats in the
## air and the random stream's state), so a refactor that must not change behaviour can be diffed run for run (D-140).

const SKILLS := {
	# react: seconds before a new threat is noticed; speed: finger turn speed (rad/s);
	# noise: aiming error (degrees, re-rolled every 0.3 s); think: seconds between decisions
	"kid": {"react": 0.38, "speed": 5.0, "noise": 10.0, "think": 0.12},
	"average": {"react": 0.26, "speed": 8.0, "noise": 6.0, "think": 0.08},
	"good": {"react": 0.18, "speed": 12.0, "noise": 3.0, "think": 0.05},
	"perfect": {"react": 0.0, "speed": 30.0, "noise": 0.0, "think": 0.0},  # not human: shows the game's ceiling
}
# Emitters and controllers: harmless themselves (their shots are what to block)
const IGNORE := ["arrows", "burst", "cat", "monkey", "cannon", "rockfall", "swarm", "crate"]
const RING := 132.0

var main: Node
var g: Node
var skill := "average"
var runs := 3
var rng := RandomNumberGenerator.new()
var _desired := -PI / 2.0
var _noise := 0.0
var _noise_t := 0.0
var _think_t := 0.0
var _prev_dist := {}  # threat id -> distance last frame (for closing speed)
var _next_id := 0
var _near := []  # [kind, dist] of threats close last frame, to blame a hit on
var _snap := []  # text of every incoming threat last frame
var _snapv := []  # [kind, angle, dist] of every incoming threat last frame
var unfair := {"two at once": 0, "out of reach": 0, "fair": 0}
var why := false
var checksum := false
var _trace := []  # last frames: "aim / nearest threats"


func _ready() -> void:
	var seed_val := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skill="):
			skill = a.trim_prefix("--skill=")
		elif a.begins_with("--runs="):
			runs = int(a.trim_prefix("--runs="))
		elif a == "--why":
			why = true
		elif a == "--checksum":
			checksum = true
		elif a.begins_with("--seed="):
			seed_val = int(a.trim_prefix("--seed="))
	rng.seed = seed_val
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(4.0)
	var results: Array[Dictionary] = []
	for i in runs:
		results.append(await play_one(i + 1))
	summary(results)
	get_tree().quit()


func play_one(n: int) -> Dictionary:
	main.start_game()
	await get_tree().process_frame
	g = main.gameplay
	g.rng.seed = rng.randi()  # a different game each run, reproducible from --seed
	g.ufo.rng.seed = g.rng.seed ^ 0x5AFE  # the UFO's own looks stream too (it randomizes itself), so UFO waves replay
	_prev_dist.clear()
	_desired = -PI / 2.0
	var hits := {}
	var bosses := []
	var last_hp: int = g.hp
	var last_fights := 0
	var t := 0.0
	var max_wave := 1
	var frame := 0
	while Game.state == Game.State.PLAYING and t < 1800.0:
		var dt := get_process_delta_time()
		t += dt
		frame += 1
		if checksum and frame % 60 == 0:
			var h := [frame, g.score, g.hp, g.wave, g.blocked, g.threats.size(), g.rng.state].hash()
			print("CHK run %d %08x" % [n, h & 0xFFFFFFFF])
		think(dt)
		if g.hp < last_hp:
			var who := "?"
			var best := 1e9
			for e in _near:
				if float(e[1]) < best:
					best = float(e[1])
					who = str(e[0])
			hits[who] = int(hits.get(who, 0)) + (last_hp - g.hp)
			var cls := classify()
			unfair[cls] = int(unfair[cls]) + 1
			if why:
				print("  HIT by %s at wave %d  aim %d°  (last frame: %s)" % [who, g.wave, int(rad_to_deg(g.aim)), ", ".join(_snap)])
				for tl in _trace:
					print("      ", tl)
		last_hp = g.hp
		max_wave = maxi(max_wave, g.wave)
		if g.fights != last_fights:
			last_fights = g.fights
			bosses.append({"fight": g.fights, "wave": g.wave, "t": t})
		if g.boss.active == false and not bosses.is_empty() and not bosses[-1].has("result"):
			bosses[-1]["result"] = "beaten" if g.boss_bonus > 0 and g.boss_bonus == 50 * int(bosses[-1]["fight"]) else "left"
			bosses[-1]["secs"] = snappedf(t - float(bosses[-1]["t"]), 0.1)
		remember_near()
		await get_tree().process_frame
	if g.hp < last_hp:  # the hit that ended the run (the loop stops the moment the game is over)
		var who := "?"
		var best := 1e9
		for e in _near:
			if float(e[1]) < best:
				best = float(e[1])
				who = str(e[0])
		hits[who] = int(hits.get(who, 0)) + (last_hp - g.hp)
		var cls2 := classify()
		unfair[cls2] = int(unfair[cls2]) + 1
		if why:
			print("  HIT by %s at wave %d  aim %d°  (last frame: %s)" % [who, g.wave, int(rad_to_deg(g.aim)), ", ".join(_snap)])
	var r := {"run": n, "wave": max_wave, "score": g.score, "secs": snappedf(t, 1.0), "blocked": g.blocked,
		"best_streak": g.best_streak, "hits": hits, "bosses": bosses}
	print("RUN %d  %s  wave %d  score %d  time %ds  blocked %d  best streak %d  hits %s  bosses %s" % [
		n, skill, r["wave"], r["score"], int(r["secs"]), r["blocked"], r["best_streak"], hits, boss_text(bosses)])
	main.go_title()
	await wait(1.0)
	return r


## One frame of the player: pick the most urgent threat it has noticed, aim where it will cross the ring, move the
## finger there at a human speed (the game's own shield smoothing does the rest).
func think(dt: float) -> void:
	var sk: Dictionary = SKILLS[skill]
	var c: Vector2 = g.shield_center()
	_noise_t -= dt
	if _noise_t <= 0.0:
		_noise_t = 0.3
		_noise = deg_to_rad(rng.randf_range(-1.0, 1.0) * float(sk["noise"]))
	_think_t -= dt
	if _think_t <= 0.0:
		_think_t = float(sk["think"])
		var pick := choose(c, float(sk["react"]))
		if not is_nan(pick):
			_desired = pick
	var target := clampf(_desired + _noise, -PI - deg_to_rad(10.0), deg_to_rad(10.0))
	var step := float(sk["speed"]) * dt
	g.aim_target = move_toward(g.aim_target, target, step)
	g._dragged = true


## The angle to aim at now (NAN = keep going)
func choose(c: Vector2, react: float) -> float:
	var best_eta := 1e9
	var best_ang := NAN
	var crate_ang := NAN
	var crate_eta := 1e9
	var cands := []  # [eta, angle]
	for t: Dictionary in g.threats:
		var kind: String = t["kind"]
		if kind == "crate" and t["state"] == "in":
			var d: float = (t["pos"] as Vector2).distance_to(c)
			crate_eta = (d - RING) / 90.0
			crate_ang = ((t["pos"] as Vector2) - c).angle()
			continue
		if float(t.get("age", 0.0)) < react or t.get("dead", false):
			continue
		var eta := 1e9
		var ang := NAN
		if kind == "laser" and t["state"] == "in":
			eta = float(t["tele"]) - float(t["age"])
			ang = ((t["emitter"] as Vector2) - c).angle()
		elif kind == "cloud" and t.get("act", "") == "tele":
			eta = 0.9 - float(t["act_t"])
			ang = ((t["emitter"] as Vector2) - c).angle()
		elif t["state"] == "in" and not kind in IGNORE:
			var p: Vector2 = t["pos"]
			var d := p.distance_to(c)
			if not t.has("_bot"):
				_next_id += 1
				t["_bot"] = _next_id  # the bot's own tag, so it can follow this threat between frames
			var key: int = t["_bot"]
			# Closing speed: from its velocity when it has one, else from distance smoothed over frames (a Tesla
			# bolt's zig-zag makes the raw frame-to-frame change jumpy)
			var closing := 0.0
			if t.get("vel") is Vector2 and kind != "tesla":
				closing = -(t["vel"] as Vector2).dot((p - c).normalized())
			else:
				var prev: Array = _prev_dist.get(key, [d, 0.0])
				var raw := (float(prev[0]) - d) / maxf(get_process_delta_time(), 0.001)
				closing = lerpf(float(prev[1]), raw, 0.15) if float(prev[1]) != 0.0 else raw
				_prev_dist[key] = [d, closing]
			closing = maxf(30.0, closing)
			eta = maxf(0.0, d - RING) / closing
			if kind in ["dog", "bowl"]:
				eta = minf(eta, maxf(0.0, d - RING) / 300.0)  # a human watches the dog, not its speed now
			ang = (p - c).angle()
			if ang > PI / 2.0:
				ang -= TAU
		if not is_nan(ang):
			cands.append([eta, ang])
			if eta < best_eta:
				best_eta = eta
				best_ang = ang
	if is_nan(best_ang):
		return NAN
	# Cover as many of the soonest arrivals as one shield position can (it covers about 96°): take them in arrival
	# order while they all fit inside ~88° and arrive within 0.45 s of the first, then aim at the middle
	cands.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var lo := float(cands[0][1])
	var hi := lo
	for e in cands:
		var a := float(e[1])
		if float(e[0]) > best_eta + 0.45:
			break
		if maxf(hi, a) - minf(lo, a) <= deg_to_rad(88.0):
			lo = minf(lo, a)
			hi = maxf(hi, a)
	var aim := (lo + hi) / 2.0
	# Let a crate or power-up through if nothing urgent needs the same spot
	if not is_nan(crate_ang) and crate_eta < 0.8 and absf(angle_difference(aim, crate_ang)) < deg_to_rad(55.0) \
			and best_eta > crate_eta + 0.35:
		aim = crate_ang + (deg_to_rad(70.0) if aim >= crate_ang else -deg_to_rad(70.0))
	return aim


func remember_near() -> void:
	_near.clear()
	_snap.clear()
	_snapv.clear()
	var cc: Vector2 = g.shield_center()
	for t: Dictionary in g.threats:
		if t["state"] in ["in", "beam"] and not t["kind"] in IGNORE:
			var pp: Vector2 = t["emitter"] if t["kind"] in ["laser", "cloud"] else t["pos"]
			var a := (pp - cc).angle()
			if a > PI / 2.0:
				a -= TAU
			var extra := ""
			if t["kind"] == "laser":
				extra = " fires in %.2f" % (float(t["tele"]) - float(t["age"]))
			_snap.append("%s %d° %dpx%s" % [t["kind"], int(rad_to_deg(a)), int(pp.distance_to(cc)), extra])
			var dd := pp.distance_to(cc)
			if t["kind"] in ["laser", "cloud"]:
				dd = 50.0 if (t["state"] == "beam" or float(t.get("tele", 9.0)) - float(t["age"]) < 0.25) else 1e6
			_snapv.append([t["kind"], a, dd])
	if why:
		var line := "aim %d tgt %d |" % [int(rad_to_deg(g.aim)), int(rad_to_deg(g.aim_target))]
		var ds := []
		for t2: Dictionary in g.threats:
			if t2["state"] == "in" and not t2["kind"] in IGNORE and t2["kind"] != "laser" and t2["kind"] != "cloud":
				var p2: Vector2 = t2["pos"]
				var d2 := p2.distance_to(cc)
				if d2 < 400.0:
					var a2 := (p2 - cc).angle()
					if a2 > PI / 2.0:
						a2 -= TAU
					ds.append("%s %d° %d" % [t2["kind"], int(rad_to_deg(a2)), int(d2)])
		_trace.append(line + " " + ", ".join(ds))
		if _trace.size() > 24:
			_trace.pop_front()
	var c: Vector2 = g.shield_center()
	for t: Dictionary in g.threats:
		if t["state"] in ["in", "beam"] and t["kind"] != "crate":
			var p: Vector2 = t["pos"]
			var d := p.distance_to(c)
			if t["kind"] in ["laser", "cloud"]:
				d = 50.0 if (t["state"] == "beam" or float(t.get("tele", 9.0)) - float(t["age"]) < 0.1) else 1e6
			if d < 260.0:
				_near.append([t["kind"], d])


## Could anyone have blocked this hit? "out of reach": it came from below where the shield can turn;
## "two at once": something else was about to land more than the shield's width away at the same moment.
func classify() -> String:
	var hitter: Array = []
	for e in _snapv:
		if hitter.is_empty() or float(e[2]) < float(hitter[2]):
			hitter = e
	if hitter.is_empty():
		return "fair"
	var a := float(hitter[1])
	if a > deg_to_rad(10.0 + 30.0) or a < -PI - deg_to_rad(10.0 + 30.0):
		return "out of reach"
	for e in _snapv:
		if e != hitter and float(e[2]) < 240.0 and absf(angle_difference(float(e[1]), a)) > deg_to_rad(96.0):
			return "two at once"
	return "fair"


func boss_text(bosses: Array) -> String:
	var parts := []
	for b in bosses:
		parts.append("#%d %s %ss" % [b["fight"], b.get("result", "died"), str(b.get("secs", "-"))])
	return "[" + ", ".join(parts) + "]"


func summary(results: Array[Dictionary]) -> void:
	var waves := []
	var scores := []
	var hits := {}
	for r in results:
		waves.append(r["wave"])
		scores.append(r["score"])
		for k in (r["hits"] as Dictionary):
			hits[k] = int(hits.get(k, 0)) + int(r["hits"][k])
	waves.sort()
	scores.sort()
	var keys := hits.keys()
	keys.sort_custom(func(a, b): return hits[a] > hits[b])
	var top := []
	for k in keys.slice(0, 6):
		top.append("%s %d" % [k, hits[k]])
	print("SUMMARY %s  runs %d  waves %s (median %d)  scores %s  most hits from: %s  |  hits: %s" % [
		skill, results.size(), waves, waves[waves.size() / 2], scores, ", ".join(top), unfair])


func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
