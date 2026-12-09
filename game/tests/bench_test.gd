extends Node
## Performance bench (D-141): plays four fixed, seeded scenarios through the real game and times the gameplay's
## frame (its _process) and its two draws (_draw_fx on the fx node, _draw_overlay on the overlay) in microseconds.
## Test only, not part of the game. The soldier never dies (HP held at 1000) and doesn't aim, so each run is the
## same frames every time: the end score and random-stream state printed with the times must not change when the
## code is only made faster.
## Run (fixed steps, so game time is the same on any machine):
##   godot --headless --fixed-fps 60 --path . res://game/tests/bench_test.tscn
##   xvfb-run -a godot --fixed-fps 60 --path . res://game/tests/bench_test.tscn   (adds draw calls / primitives)
## Options: ++ --only=a,b,c,d   --frames=1800   --warm=120
## Prints one `BENCH {json}` line per scenario:
##   a  wave 32, the normal mix         b  wave 30, the robot crab boss (eye lasers)
##   c  wave 33, the UFO holding him    d  stress: 40 threats (8 Tesla, 4 lasers, every kind), a blast 5x a second

const T = preload("res://game/tuning.gd")

var main: Node
var g: Node
var warm := 120
var frames := 1800
var only := ["a", "b", "c", "d"]
var _measuring := false
var _fx_us: Array[int] = []
var _ov_us: Array[int] = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.trim_prefix("--only=").split(","))
		elif a.begins_with("--frames="):
			frames = int(a.trim_prefix("--frames="))
		elif a.begins_with("--warm="):
			warm = int(a.trim_prefix("--warm="))
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(4.0, true, false, true).timeout
	var seed_n := 0
	for s in ["a", "b", "c", "d"]:
		seed_n += 1
		if s in only:
			await scenario(s, seed_n)
	get_tree().quit()


func scenario(s: String, seed_n: int) -> void:
	main.start_game()
	await get_tree().process_frame
	g = main.gameplay
	g.rng.seed = 1000 + seed_n
	g.ufo.rng.seed = 2000 + seed_n
	g.set_process(false)  # the bench calls its _process itself, between two clock reads
	g.fx.draw.disconnect(g._draw_fx)
	g.overlay.draw.disconnect(g._draw_overlay)
	g.fx.draw.connect(_timed_fx)
	g.overlay.draw.connect(_timed_overlay)
	g.hint_alpha = 0.0
	g._dragged = true
	g._break_left = 0.0
	g._intro = ""
	var all_kinds: Array = (T.WEIGHTS[T.WEIGHTS.keys().max()] as Dictionary).keys()
	match s:
		"a":
			g.wave = 32
		"b":
			g.wave = 30
			g.fights = 5
			g.start_boss()  # the 6th fight: a robot crab
		"c":
			g.wave = 33
			g.start_ufo()
		"d":
			g.wave = 32
			g.auto_spawn = false
	var dt := 1.0 / 60.0
	var proc: Array[int] = []
	var threat_sum := 0
	var calls_sum := 0.0
	var prims_sum := 0.0
	_fx_us.clear()
	_ov_us.clear()
	var kind_i := 0
	for f in warm + frames:
		_measuring = f >= warm
		g.hp = 1000
		match s:
			"a", "c":
				g._wave_time = 0.0  # stay on this wave
				if s == "c" and not g.ufo.active:
					g.start_ufo()
			"b":
				g._wave_time = 0.0
				if not g.boss.active:
					g.fights = 5
					g.start_boss()
			"d":
				kind_i = _top_up(all_kinds, kind_i)
				if f % 12 == 0:  # 5 blasts a second, round him
					var ang := -PI + fmod(f * 0.37, PI)
					g.detonate_at(g.shield_center() + Vector2.from_angle(ang) * 260.0)
		var t0 := Time.get_ticks_usec()
		g._process(dt)
		var us := Time.get_ticks_usec() - t0
		if _measuring:
			proc.append(us)
			threat_sum += g.threats.size()
		await get_tree().process_frame
		if _measuring:
			calls_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			prims_sum += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_measuring = false
	var out := {"scenario": s, "frames": frames, "process": stats(proc), "fx": stats(_fx_us),
		"overlay": stats(_ov_us), "threats_avg": snappedf(float(threat_sum) / frames, 0.1),
		"draw_calls_avg": snappedf(calls_sum / frames, 0.1), "primitives_avg": snappedf(prims_sum / frames, 1.0),
		"score": g.score, "rng_state": str(g.rng.state)}
	print("BENCH " + JSON.stringify(out))


## Stress: tops the air up to 8 Tesla bolts, 4 lasers and 40 threats in all, the rest every kind in turn
## (at most 6 new ones a frame).
func _top_up(all_kinds: Array, kind_i: int) -> int:
	var tesla := 0
	var laser := 0
	for t: Dictionary in g.threats:
		if t["kind"] == "tesla":
			tesla += 1
		elif t["kind"] == "laser":
			laser += 1
	var made := 0
	while made < 6:
		var k := ""
		if tesla < 8:
			k = "tesla"
			tesla += 1
		elif laser < 4:
			k = "laser"
			laser += 1
		elif g.threats.size() < 40:
			k = all_kinds[kind_i % all_kinds.size()]
			kind_i += 1
		else:
			break
		g.spawn(k)
		made += 1
	return kind_i


func _timed_fx() -> void:
	var t0 := Time.get_ticks_usec()
	g._draw_fx()
	if _measuring:
		_fx_us.append(Time.get_ticks_usec() - t0)


func _timed_overlay() -> void:
	var t0 := Time.get_ticks_usec()
	g._draw_overlay()
	if _measuring:
		_ov_us.append(Time.get_ticks_usec() - t0)


func stats(v: Array[int]) -> Dictionary:
	if v.is_empty():
		return {}
	var s := v.duplicate()
	s.sort()
	var total := 0
	for x in s:
		total += x
	var at := func(p: float) -> int: return s[mini(s.size() - 1, int(p * s.size()))]
	return {"avg": snappedf(float(total) / s.size(), 0.1), "p50": at.call(0.5), "p95": at.call(0.95),
		"p99": at.call(0.99), "max": s[-1], "n": s.size()}
