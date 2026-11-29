extends Node
## Smoke test for Shieldbo (D-105): drives the real app through every screen (splash, loading, title, settings,
## how to play, a game, pause, game over, continue, title) and saves a screenshot of each. Prints what it saw;
## any SCRIPT ERROR = fail. A copy of the template's tests/flow_test.gd with the middle rewritten for Shieldbo,
## so the template's own test stays untouched.
## Run: godot --path . res://game/tests/flow_test.tscn ++ --shots=/some/folder

const T = preload("res://game/tuning.gd")

var main: Node
var out := ProjectSettings.globalize_path("user://shots/")  # or pass ++ --shots=/some/folder


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			out = a.trim_prefix("--shots=").trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(out)
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(0.5)
	await shot("1_splash")
	await wait(1.6)
	await shot("2_loading")
	await wait(1.0)
	await shot("3_title")
	main.settings.open()
	await wait(0.5)
	await shot("4_settings")
	main.settings.close()
	main.info.open("how_to")
	await wait(0.5)
	await shot("5_howto")
	main.info.close()

	# ---- the game: onboarding hand, a first block, then all four threats on screen
	main.start_game()
	await wait(0.6)
	var g = main.gameplay
	await shot("6a_onboarding")
	print("hint alpha at start: ", g.hint_alpha)
	g.aim_at(g.shield_center() + Vector2(0, -300))  # shield straight up, kept there for the whole test
	g.clear_threats()
	g.spawn("missile", -PI / 2.0, 450.0)
	var waited := 0.0
	while g.blocked < 1 and waited < 4.0:
		await wait(0.1)
		waited += 0.1
	await wait(0.25)
	await shot("6b_block")
	print("PASS first block" if g.blocked >= 1 else "FAIL first block")
	print("  blocked ", g.blocked, " score ", g.score, " hp ", g.hp)
	# Keyboard: hold Right, then A, then tap W, and check the shield followed
	g.clear_threats()
	var a0: float = g.aim
	await hold_key(KEY_RIGHT, 0.3)
	var a1: float = g.aim
	await hold_key(KEY_A, 0.6)
	var a2: float = g.aim
	await hold_key(KEY_W, 0.2)
	var a3: float = g.aim
	# Loose thresholds: the test waits by the clock but the game caps each frame step, so a slow machine turns less
	var kb_ok := a1 > a0 + 0.3 and a2 < a1 - 0.6 and a2 > -PI + 0.2 and absf(a3 + PI / 2.0) < 0.1
	print("PASS keyboard" if kb_ok else "FAIL keyboard", "  aims %.2f %.2f %.2f %.2f" % [a0, a1, a2, a3])
	# Web: a held key whose key-up is lost on focus loss must not stay down
	var press := InputEventKey.new()
	press.physical_keycode = KEY_RIGHT
	press.keycode = KEY_RIGHT
	press.pressed = true
	Input.parse_input_event(press)
	await wait(0.1)
	g.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await wait(0.05)
	print("PASS focus-release" if not Input.is_physical_key_pressed(KEY_RIGHT) else "FAIL focus-release")
	g.aim_at(g.shield_center() + Vector2(0, -300))
	g.clear_threats()
	g.aim_at(g.shield_center() + Vector2(0, -300))
	g.spawn("rocket", deg_to_rad(-150.0), 520.0)
	g.spawn("laser", deg_to_rad(-35.0))
	g.spawn("tesla", deg_to_rad(-60.0), 480.0)
	g.spawn("missile", deg_to_rad(-120.0), 500.0)
	await wait(0.5)
	await shot("6c_threats")
	print("threats on screen: ", g.threats.size())
	g.clear_threats()

	# ---- the later threats (D-114) and the supply crate (D-115). Waves and crates off: only our own threats fly.
	g.auto_spawn = false
	g.hp = 3
	# Grenades: follow each one with the shield all the way in. Lobs land short (and bounce) at random, so throw up
	# to six, from alternating walls, until both a straight lob and a bounced one have been seen. All must deflect.
	var lobs := 0
	var bounced := 0
	var nade_ok := true
	while lobs < 6 and (bounced == 0 or bounced == lobs):
		var b0: int = g.blocked
		var nade: Dictionary = g.spawn("grenade", deg_to_rad(-150.0 if lobs % 2 == 0 else -30.0))
		var st := await follow(g, nade, 5.0)
		lobs += 1
		bounced += 1 if nade["bounced"] else 0
		nade_ok = nade_ok and st == "out" and g.blocked == b0 + 1 and g.hp == 3
		await wait(0.3)
	print("PASS grenade-block" if nade_ok else "FAIL grenade-block", "  %d lobs, %d bounced first" % [lobs, bounced])
	g.clear_threats()
	# Machine gun: shield on the gunner, so all five bullets of the burst are blocked one by one
	var b1: int = g.blocked
	var s1: int = g.score
	var gun: Dictionary = g.spawn("burst", deg_to_rad(-60.0))
	g.aim_at(gun["emitter"])
	waited = 0.0
	while not g.threats.is_empty() and waited < 5.0:
		await wait(0.1)
		waited += 0.1
	var burst_ok: bool = g.blocked - b1 == 5 and g.hp == 3
	print("PASS burst-block" if burst_ok else "FAIL burst-block", "  blocks ", g.blocked - b1, " score +", g.score - s1)
	# Gunners and lasers straight overhead must sit below the notch and the HUD (score, pause), not under them
	g.clear_threats()
	var top_gun: Dictionary = g.spawn("burst", -PI / 2.0)
	var top_laser: Dictionary = g.spawn("laser", -PI / 2.0)
	var hud_line: float = g.get_viewport().get_visible_rect().position.y + g._safe_top + 120.0
	var below_hud: bool = top_gun["emitter"].y >= hud_line and top_laser["emitter"].y >= hud_line
	print("PASS emitter-below-hud" if below_hud else "FAIL emitter-below-hud",
		"  gunner y %.0f, laser y %.0f, must be >= %.0f" % [top_gun["emitter"].y, top_laser["emitter"].y, hud_line])
	g.clear_threats()
	# Homing: shield held straight up, missile launched from straight overhead (where the shield is). It should
	# bend round to the open side and reach the ring: blocked or a hit are both fine, getting lost is not.
	g.clear_threats()
	g.aim_at(g.shield_center() + Vector2(0, -300))
	var b2: int = g.blocked
	var hp2: int = g.hp
	var hm: Dictionary = g.spawn("homing", -PI / 2.0)
	var came_from := NAN
	waited = 0.0
	while hm["state"] == "in" and g.threats.has(hm) and waited < 12.0:
		var rel: Vector2 = hm["pos"] - g.shield_center()
		if is_nan(came_from) and rel.length() < T.HOMING_LOCK_DIST - 60.0:
			came_from = rel.angle()  # locked and lined up by now: its line in is fixed from here
		await get_tree().process_frame
		waited += get_process_delta_time()
	var homed := "blocked" if g.blocked > b2 else ("hit" if g.hp < hp2 else "lost")
	# With the shield held still it must come in well clear of the cover (never a coin toss on the shield's tip)
	var clear := rad_to_deg(absf(angle_difference(-PI / 2.0, came_from)) - T.SHIELD_HALF_ARC - T.BLOCK_GRACE)
	var homing_ok := homed != "lost" and clear >= 10.0
	print("PASS homing-hit-or-block" if homing_ok else "FAIL homing-hit-or-block",
		"  %s, came in from %.0f deg, %.1f deg outside the cover (launched from -90, shield still at -90)"
		% [homed, rad_to_deg(came_from), clear])
	await wait(1.1)  # let the hit's invulnerability blink run out
	g.clear_threats()
	# The first crate on a device teaches: it shimmers through the shield and heals even though it's blocked
	Save.put("game", "crate_seen", false)
	g.hp = 2
	g.aim_at(g.shield_center() + Vector2(0, -300))
	var teach: Dictionary = g.spawn("crate", -PI / 2.0, 420.0)
	waited = 0.0
	var teach_shot := false
	while g.threats.has(teach) and waited < 8.0:
		if not teach_shot and teach["shimmer"] >= 0.0:
			await wait(0.12)
			await shot("6f_crate_teach")
			teach_shot = true
		await wait(0.05)
		waited += 0.05
	var taught: bool = g.hp == 3 and teach_shot and Save.get_val("game", "crate_seen", false)
	print("PASS crate-teach" if taught else "FAIL crate-teach", "  hp ", g.hp, " shimmered ", teach_shot)
	# Supply crate, let through: shield turned flat left, away from it; it reaches him and heals 2 -> 3
	g.hp = 2
	g.aim_at(g.shield_center() + Vector2(-300, 0))
	var crate: Dictionary = g.spawn("crate", -PI / 2.0, 420.0)
	waited = 0.0
	while g.threats.has(crate) and waited < 8.0:
		await wait(0.05)
		waited += 0.05
	await wait(0.1)
	await shot("6e_crate_heal")
	print("PASS crate-heal" if g.hp == 3 else "FAIL crate-heal", "  hp ", g.hp)
	# Supply crate, blocked: shield straight up into its path; it bursts, no heal, no HP lost, not a block
	g.hp = 2
	var b3: int = g.blocked
	g.aim_at(g.shield_center() + Vector2(0, -300))
	var crate2: Dictionary = g.spawn("crate", -PI / 2.0, 420.0)
	waited = 0.0
	while g.threats.has(crate2) and waited < 8.0:
		await wait(0.05)
		waited += 0.05
	await wait(0.15)
	await shot("6g_crate_burst")
	var burst_crate: bool = g.hp == 2 and not g.threats.has(crate2) and g.blocked == b3
	print("PASS crate-burst" if burst_crate else "FAIL crate-burst", "  hp ", g.hp)
	# Gallery: all four new things on screen at once
	g.hp = 3
	g.clear_threats()
	g.aim_at(g.shield_center() + Vector2(0, -300))
	g.spawn("crate", deg_to_rad(-95.0), 640.0)
	for i in 20:  # keep the first short lob, so the shot shows its landing shadow
		var lob: Dictionary = g.spawn("grenade", deg_to_rad(-160.0))
		if lob.has("land_x"):
			break
		g.threats.erase(lob)
	g.spawn("burst", deg_to_rad(-40.0))
	g.spawn("homing", deg_to_rad(-118.0), 600.0)
	await wait(0.75)
	await shot("6d_new_threats")
	var kinds := {}
	for t: Dictionary in g.threats:
		kinds[t["kind"]] = kinds.get(t["kind"], 0) + 1
	print("new threats on screen: ", kinds)
	# D-116: right after an unlock the new kind comes first, alone, from about overhead; the mix waits for it
	g.clear_threats()
	g.wave = 5
	g.auto_spawn = true
	g._next_wave()  # -> wave 6: MACHINE GUN!
	var intro: Dictionary = {}
	var alone := true
	waited = 0.0
	while waited < 8.0:
		var live: Array = g.threats.filter(func(t: Dictionary) -> bool: return t["state"] == "in")
		if intro.is_empty() and not live.is_empty():
			intro = live[0]
			g.aim_at(intro["pos"])  # block it, so the intro ends quickly and cleanly
		var still_intro := false
		for t: Dictionary in live:
			if t["kind"] == "burst" or t["kind"] == "bullet":
				still_intro = true
			else:
				alone = false
		if not intro.is_empty() and not still_intro:
			break  # the gunner and all its bullets are dealt with
		await wait(0.05)
		waited += 0.05
	var intro_ang := rad_to_deg(((intro.get("pos", Vector2.ZERO) as Vector2) - g.shield_center()).angle())
	var intro_ok: bool = intro.get("kind", "") == "burst" and alone and absf(intro_ang + 90.0) <= 26.0
	print("PASS intro-alone" if intro_ok else "FAIL intro-alone",
		"  first %s from %.0f deg, alone %s" % [intro.get("kind", "none"), intro_ang, alone])
	# The rest of the run (pause, game over, continue) is the template flow: keep the sky quiet for it
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3

	# ---- pause must freeze the game: a missile's position may not change while paused
	var probe: Dictionary = g.spawn("missile", -PI / 2.0, 500.0)
	await wait(0.1)
	var before: Vector2 = probe["pos"]
	main.pause_game()
	var aim_paused: float = g.aim
	await hold_key(KEY_RIGHT, 0.45)
	var after: Vector2 = probe["pos"]
	print("PASS keys-ignored-paused" if is_equal_approx(g.aim, aim_paused) else "FAIL keys-ignored-paused")
	print("PASS pause-freeze" if before == after else "FAIL pause-freeze", "  moved ", before.distance_to(after))
	await shot("7_paused")
	print("paused: ", get_tree().paused, " state ", Game.state)
	main.resume_game()
	g.clear_threats()
	# Die in the middle of a new kind's solo entrance (wave 7: the homing missile is in the air), to check that
	# CONTINUE holds every spawn for the grace instead of resuming the mix at once
	g.auto_spawn = true
	g.wave = 6
	g._next_wave()
	waited = 0.0
	while not g._intro_alone and waited < 6.0:
		await wait(0.05)
		waited += 0.05
	var mid_intro: bool = g._intro_alone
	g.hp = 1
	g.take_hit()
	await wait(1.6)
	await shot("8_gameover")
	print("state ", Game.state, " best ", Save.best(), " games ", Save.games_played)
	main._on_continue()
	var quiet := 0.0
	while g.threats.is_empty() and quiet < 4.0:
		await get_tree().process_frame
		quiet += get_process_delta_time()
	g.auto_spawn = false
	g.clear_threats()
	print("PASS continue-grace" if mid_intro and quiet >= 1.4 else "FAIL continue-grace",
		"  died mid-intro %s, first spawn %.2f s after continue" % [mid_intro, quiet])
	print("after continue state ", Game.state, " hp ", g.hp, " running ", g.running)
	g.take_hit()
	# 1.6 s, not 1.0: the card opens 0.6 s after finished, and its score count-up (screens/gameover.gd) runs on
	# after close() frees the label, so leaving sooner hits a template race (reported, not ours to edit)
	await wait(1.6)
	main.go_title()
	await wait(0.6)
	await shot("9_title_with_best")
	get_tree().quit()


## Keep the shield pointed straight at threat t every frame until it's deflected, gone, or secs run out.
## Returns its final state: "out" = deflected.
func follow(g: Node, t: Dictionary, secs: float) -> String:
	var waited := 0.0
	while t["state"] == "in" and g.threats.has(t) and waited < secs:
		g.aim_at(t["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	return t["state"]


func hold_key(key: Key, secs: float) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = true
	Input.parse_input_event(ev)
	await wait(secs)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.05)


func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + n + ".png")
