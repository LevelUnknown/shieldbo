extends Node
## Smoke test for Shieldbo (D-105): drives the real app through every screen (splash, loading, title, settings,
## how to play, a game, pause, game over, continue, title) and saves a screenshot of each. Prints what it saw;
## any SCRIPT ERROR = fail. A copy of the template's tests/flow_test.gd with the middle rewritten for Shieldbo,
## so the template's own test stays untouched.
## Run: godot --path . res://game/tests/flow_test.tscn ++ --shots=/some/folder

const T = preload("res://game/tuning.gd")
const Boss = preload("res://game/boss.gd")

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
	await pointer_aim(g)
	await crosshair_button(g)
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
	# D-137 gallery: the laser turret charging, then firing (blocked: its beam bounces off), and ball lightning
	var las0: Dictionary = g.spawn("laser", deg_to_rad(-40.0))
	g.aim_at(las0["emitter"])
	while las0["state"] == "in" and float(las0["age"]) < float(las0["tele"]) * 0.6:
		await get_tree().process_frame
	await shot("6x_laser_charge")
	while las0["state"] == "in" and g.threats.has(las0):
		await get_tree().process_frame
	await shot("6x_laser_fire")
	g.clear_threats()
	g.aim_at(g.shield_center() + Vector2(0, -300))
	g.spawn("tesla", deg_to_rad(-55.0), 430.0)
	g.spawn("tesla", deg_to_rad(-100.0), 560.0)
	g.spawn("tesla", deg_to_rad(-145.0), 480.0)
	await wait(0.5)
	await shot("6x_tesla")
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
	await animals(g)
	await more(g)
	await round_a(g)
	await round_b(g)
	await fairness(g)
	await visuals_ufo(g)
	await freeze_recorder(g)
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
	g.frozen = 1.0  # as if a snowball had just hit: CONTINUE must start him with a free shield
	main._on_continue()
	var thawed: bool = g.frozen == 0.0
	var quiet := 0.0
	while g.threats.is_empty() and quiet < 4.0:
		await get_tree().process_frame
		quiet += get_process_delta_time()
	g.auto_spawn = false
	g.clear_threats()
	print("PASS continue-grace" if mid_intro and quiet >= 1.4 else "FAIL continue-grace",
		"  died mid-intro %s, first spawn %.2f s after continue" % [mid_intro, quiet])
	print("PASS continue-unfreezes" if thawed else "FAIL continue-unfreezes")
	print("after continue state ", Game.state, " hp ", g.hp, " running ", g.running)
	g.take_hit()
	# 1.6 s, not 1.0: the card opens 0.6 s after finished, and its score count-up (screens/gameover.gd) runs on
	# after close() frees the label, so leaving sooner hits a template race (reported, not ours to edit)
	await wait(1.6)
	main.go_title()
	await wait(0.6)
	await shot("9_title_with_best")
	get_tree().quit()


## The animal wave (D-121, D-122): arrow volleys, attack dogs, ninja cats. Waves and crates off, only ours fly.
func animals(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	var view: Rect2 = g.get_viewport().get_visible_rect()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	# Arrows: follow the volley's first arrow in with the shield, then HOLD that spot: all three must be blocked
	# there (one held position blocks a whole volley), crossing the ring within 10 degrees of each other
	g.aim_at(c + Vector2(0, -300))
	var b0: int = g.blocked
	var bow: Dictionary = g.spawn("arrows", deg_to_rad(-140.0))
	var first: Dictionary = {}
	var angs: Array[float] = []
	var waited := 0.0
	var shot_glint := false
	while not g.threats.is_empty() and waited < 6.0:
		if not shot_glint and bow["age"] >= 0.35:
			await shot("6k_volley_glint")  # the warning: the bow at the wall, its arrowhead glinting
			shot_glint = true
		for t: Dictionary in g.threats:
			if t["kind"] != "arrow":
				continue
			if first.is_empty():
				first = t
			if t.has("block_ang") and not t.has("counted"):
				t["counted"] = true
				angs.append(t["block_ang"])
		if not first.is_empty() and first["state"] == "in":
			g.aim_at(first["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	var spread := 0.0
	for a in angs:
		spread = maxf(spread, rad_to_deg(absf(angle_difference(angs[0], a))))
	var arrows_ok: bool = g.blocked - b0 == 3 and g.hp == 3 and spread <= 10.0
	print("PASS arrows-block" if arrows_ok else "FAIL arrows-block", "  blocks %d, crossed at %s deg, spread %.1f deg"
		% [g.blocked - b0, str(angs.map(func(a: float) -> int: return roundi(rad_to_deg(a)))), spread])
	# Dog, touch: a finger on the dog as it runs in (down by the ground only the finger's left-right position
	# counts, D-131), kept on it through the leap. It must be blocked, then hop back and run off the way it came.
	g.clear_threats()
	g.aim_at(c + Vector2(0, -300))
	var b1: int = g.blocked
	var dog: Dictionary = g.spawn("dog", deg_to_rad(-170.0))
	touch(dog["pos"], true)
	var shot_hop := false
	waited = 0.0
	while g.threats.has(dog) and waited < 6.0:
		if dog["state"] == "in":
			drag(dog["pos"])
		elif not shot_hop and dog["act"] == "hop":
			await wait(0.08)
			await shot("6i_dog_bounce")
			shot_hop = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	touch(dog["pos"], false)
	var cross := rad_to_deg(dog.get("block_ang", NAN))
	var dog_ok: bool = g.blocked - b1 == 1 and g.hp == 3 and not g.threats.has(dog) \
		and dog["pos"].x < view.position.x and absf(cross + 155.0) <= 6.0
	print("PASS dog-block" if dog_ok else "FAIL dog-block",
		"  blocks %d, crossed the ring at %.0f deg (25 above the left horizon = -155), left at x %.0f, aim %.0f"
		% [g.blocked - b1, cross, dog["pos"].x, rad_to_deg(g.aim)])
	# Dog at the speed cap: from its first pixel on screen to meeting the shield ring must still be >= 0.9 s (the
	# bark stop and the crouch don't speed up). Counted in game time (frame steps are capped like the game's).
	var wave_was: int = g.wave
	g.wave = 40  # (the late speed cap, D-129: reached about wave 35)
	g.aim_at(c + Vector2(-300, -140))  # low on the left, so it's blocked where it crosses
	var dogw: Dictionary = g.spawn("dog", deg_to_rad(-170.0))
	var game_t := 0.0
	var seen_t := -1.0
	var shot_woof := false
	waited = 0.0
	while dogw["state"] == "in" and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
		game_t += minf(get_process_delta_time(), 1.0 / 30.0)
		if seen_t < 0.0 and absf(dogw["pos"].x - c.x) <= view.size.x * 0.5 + T.DOG_HALF_W:
			seen_t = game_t
		if not shot_woof and dogw["act"] == "bark" and dogw["act_t"] >= 0.1:
			await shot("6p_dog_woof")
			shot_woof = true
	var warn := game_t - seen_t
	g.wave = wave_was
	var warn_ok: bool = seen_t >= 0.0 and warn >= 0.9 and dogw.has("block_ang")
	print("PASS dog-warning-cap" if warn_ok else "FAIL dog-warning-cap",
		"  %.2f s from its first pixel to the ring at the speed cap (x%.1f), must be >= 0.90"
		% [warn, T.SPEED_CAP_LATE])
	while g.threats.has(dogw):
		await wait(0.05)
	# Dog, keyboard: shield straight up, then hold the arrow key toward the dog (keys stop at the spawn band)
	g.aim_at(c + Vector2(0, -300))
	var b2: int = g.blocked
	var dog2: Dictionary = g.spawn("dog", deg_to_rad(-10.0))  # from the right
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_RIGHT
	ev.keycode = KEY_RIGHT
	ev.pressed = true
	Input.parse_input_event(ev)
	waited = 0.0
	while dog2["state"] == "in" and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	var kb_aim: float = rad_to_deg(g.aim)
	waited = 0.0
	while g.threats.has(dog2) and waited < 4.0:
		await wait(0.05)
		waited += 0.05
	var kb_ok: bool = g.blocked - b2 == 1 and g.hp == 3 and dog2["pos"].x > view.end.x
	print("PASS dog-block-keyboard" if kb_ok else "FAIL dog-block-keyboard",
		"  blocks %d, crossed at %.0f deg, shield at %.0f (keys stop at -15)"
		% [g.blocked - b2, rad_to_deg(dog2.get("block_ang", NAN)), kb_aim])
	# Dog, shield away: it bites (hp -1), then still runs off the screen; it's never just deleted
	g.aim_at(c + Vector2(300, 0))
	g.invuln = 0.0
	g.hp = 3
	var dog3: Dictionary = g.spawn("dog", deg_to_rad(-170.0))
	waited = 0.0
	while g.threats.has(dog3) and waited < 6.0:
		await wait(0.05)
		waited += 0.05
	var bite_ok: bool = g.hp == 2 and not g.threats.has(dog3) and dog3["pos"].x < view.position.x
	print("PASS dog-hit" if bite_ok else "FAIL dog-hit", "  hp %d, dog left at x %.0f" % [g.hp, dog3["pos"].x])
	await wait(1.1)  # the bite's blink runs out
	# Ninja cat: follow whichever shuriken is nearest (or the cat, between throws): both fans of three stars must be
	# blocked, and each fan must cross the ring within about 10 degrees
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	var b3: int = g.blocked
	var cat: Dictionary = g.spawn("cat", deg_to_rad(-120.0))
	var spot1: Vector2 = cat["emitter"]
	var shot_cat := false
	var star_angs: Array[float] = []
	var fan_waited := true
	waited = 0.0
	while not g.threats.is_empty() and waited < 8.0:
		var near: Dictionary = {}
		for t: Dictionary in g.threats:
			if t["kind"] == "shuriken" and t.has("block_ang") and not t.has("counted"):
				t["counted"] = true
				star_angs.append(t["block_ang"])
			if t["kind"] == "shuriken" and t["state"] == "in" and (near.is_empty()
					or t["pos"].distance_to(c) < near["pos"].distance_to(c)):
				near = t
		if not near.is_empty():
			g.aim_at(near["pos"])
		elif g.threats.has(cat) and cat["act"] != "gone":
			g.aim_at(cat["emitter"])
		if not shot_cat and int(cat["throws"]) == 1 and cat["act"] == "crouch":
			for st: Dictionary in cat["fan"]:  # it may only come back once its first fan is all dealt with
				fan_waited = fan_waited and (st["state"] != "in" or st.get("gone", false))
			await shot("6j_cat_second")
			shot_cat = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	var moved: float = spot1.distance_to(cat["emitter"])
	var fans: Array[float] = [fan_spread(star_angs.slice(0, 3)), fan_spread(star_angs.slice(3, 6))]
	var cat_ok: bool = g.blocked - b3 == 6 and g.hp == 3 and moved > 100.0 and fans.max() <= 12.0 \
		and shot_cat and fan_waited
	print("PASS cat-block" if cat_ok else "FAIL cat-block",
		"  blocks %d, fans crossed within %.1f and %.1f deg, second spot %.0f px from the first, came back after its"
		% [g.blocked - b3, fans[0], fans[1], moved], " first fan was dealt with: %s" % fan_waited)
	# The archer and the cat (both of its spots) never sit up under the notch or the HUD
	g.clear_threats()
	var hud_line: float = view.position.y + g._safe_top + 120.0
	var arch: Dictionary = g.spawn("arrows", -PI / 2.0)
	var cat2: Dictionary = g.spawn("cat", -PI / 2.0)
	var low_ok: bool = arch["emitter"].y >= hud_line and cat2["emitter"].y >= hud_line \
		and cat2["emitter2"].y >= hud_line
	print("PASS emitter-below-hud (archer, cat)" if low_ok else "FAIL emitter-below-hud (archer, cat)",
		"  archer y %.0f, cat y %.0f then %.0f, must be >= %.0f"
		% [arch["emitter"].y, cat2["emitter"].y, cat2["emitter2"].y, hud_line])
	g.clear_threats()
	# D-116 for dogs: right after "ATTACK DOGS!" the first one comes alone (from either side); the mix waits for it
	g.wave = 8
	g.auto_spawn = true
	g._next_wave()  # -> wave 9
	var intro: Dictionary = {}
	var alone := true
	waited = 0.0
	while waited < 8.0:
		var live: Array = g.threats.filter(func(t: Dictionary) -> bool: return t["state"] == "in")
		if intro.is_empty() and not live.is_empty():
			intro = live[0]
		var still := false
		for t: Dictionary in live:
			if t["kind"] == "dog":
				still = true
				g.aim_at(c + Vector2(signf(t["pos"].x - c.x) * 300.0, -140.0))  # low on its side: block it
			else:
				alone = false
		if not intro.is_empty() and not still:
			break
		await wait(0.05)
		waited += 0.05
	var dog_intro: bool = intro.get("kind", "") == "dog" and alone
	print("PASS intro-alone-dog" if dog_intro else "FAIL intro-alone-dog",
		"  first %s, alone %s, wave %d" % [intro.get("kind", "none"), alone, g.wave])
	g.auto_spawn = false
	g.clear_threats()
	# Gallery: an arrow volley in the air, a dog running in and a ninja cat crouching, all at once
	g.hp = 3
	g.invuln = 0.0
	g.aim_at(c + Vector2(-200, -260))
	g.spawn("arrows", deg_to_rad(-55.0))
	await wait(0.25)
	g.spawn("cat", deg_to_rad(-115.0))  # crouching by the shot, its smoke nearly gone
	await wait(0.15)
	g.spawn("dog", deg_to_rad(-170.0))
	await wait(0.4)
	await shot("6h_animals")
	var kinds := {}
	for t: Dictionary in g.threats:
		kinds[t["kind"]] = kinds.get(t["kind"], 0) + 1
	print("animals on screen: ", kinds)
	g.clear_threats()
	g.hp = 3


## The heavy wave: cannon, snowballs, rockfall, fire arrows. Waves and crates off, only ours fly.
func more(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	var view: Rect2 = g.get_viewport().get_visible_rect()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	# Cannon: follow the ball in. A block is worth 3 and gives a small shake. (Streak 0: no bonus in the sum.)
	g.streak = 0
	var s0: int = g.score
	var b0: int = g.blocked
	var gun: Dictionary = g.spawn("cannon", deg_to_rad(-150.0))  # on the left wall: its fuse must face into the screen
	var ball: Dictionary = {}
	var shook := 0.0
	var shot_boom := false
	var shot_fuse := false
	var waited := 0.0
	while not g.threats.is_empty() and waited < 6.0:
		if not shot_fuse and gun["state"] == "in" and gun["age"] >= 0.22:
			await shot("6q_cannon_fuse")
			shot_fuse = true
		for t: Dictionary in g.threats:
			if t["kind"] == "ball":
				ball = t
		if not ball.is_empty() and ball["state"] == "in":
			g.aim_at(ball["pos"])
			if not shot_boom and ball["age"] >= 0.12:
				await shot("6m_cannon_boom")
				shot_boom = true
		shook = maxf(shook, g._shake)
		await get_tree().process_frame
		waited += get_process_delta_time()
	var can_ok: bool = g.score - s0 == 3 and g.blocked - b0 == 1 and g.hp == 3 and shook > 0.0 \
		and shook < T.SHAKE_TIME
	print("PASS cannon-block" if can_ok else "FAIL cannon-block",
		"  score +%d, blocks %d, shake %.2f of a hit's %.2f" % [g.score - s0, g.blocked - b0, shook, T.SHAKE_TIME])
	# Snowball at 1 HP, shield turned away: it hits, but costs no HP, never ends the run, breaks the streak and
	# freezes the shield for 1.5 s. Frozen, the shield turns at most FROZEN_TURN rad/s, by finger or by key; a big
	# finger swing that takes ~0.1 s normally barely starts. Then it thaws and swings freely again.
	g.clear_threats()
	var swing_free: Array = await touch_swing(g)
	g.aim_at(c + Vector2(300, 0))
	g.hp = 1
	g.streak = 4
	g.spawn("snow", deg_to_rad(-120.0))
	waited = 0.0
	while g.frozen <= 0.0 and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var froze_at := Time.get_ticks_msec()
	var froze_start: float = g.frozen
	g.clear_threats()  # the pair's second snowball would restart the clock: keep the timing clean
	var hit_ok: bool = g.hp == 1 and g.running and g.streak == 0 and froze_start > T.SNOW_FREEZE - 0.1
	await wait(0.1)
	await shot("6n_frozen")
	var swing_frozen: Array = await touch_swing(g)
	g.aim_at(c + Vector2(300, -80))  # keys: from about flat right, hold Left
	var a0: float = g.aim
	var key := InputEventKey.new()
	key.physical_keycode = KEY_LEFT
	key.keycode = KEY_LEFT
	key.pressed = true
	Input.parse_input_event(key)
	var kb_secs: float = await game_wait(0.25)
	var kb_turn: float = absf(g.aim - a0)
	var lift := key.duplicate() as InputEventKey
	lift.pressed = false
	Input.parse_input_event(lift)
	await wait(0.05)
	var still: bool = g.frozen > 0.0
	waited = 0.0
	while g.frozen > 0.0 and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var froze_for := (Time.get_ticks_msec() - froze_at) / 1000.0
	var swing_after: Array = await touch_swing(g)
	# One frame of slack: the test and the game may count the frame the input landed in differently
	var capped: bool = swing_frozen[0] <= T.FROZEN_TURN * (swing_frozen[1] + 1.0 / 30.0) + 0.02 \
		and kb_turn <= T.FROZEN_TURN * (kb_secs + 1.0 / 30.0) + 0.02
	var freeze_ok: bool = hit_ok and still and capped and swing_free[0] > 2.0 * swing_frozen[0] \
		and swing_after[0] > 2.0 * swing_frozen[0] and froze_for >= 1.4 and froze_for <= 2.3
	print("PASS snowball-freeze" if freeze_ok else "FAIL snowball-freeze",
		"  hp %d running %s streak %d, frozen %.2f s (clock %.2f s); finger swing in ~0.1 s: %.2f free, %.2f frozen"
		% [g.hp, g.running, g.streak, froze_start, froze_for, swing_free[0], swing_frozen[0]],
		" (cap %.2f), %.2f thawed; keys frozen %.2f rad in %.2f s (cap %.2f)"
		% [T.FROZEN_TURN * swing_frozen[1], swing_after[0], kb_turn, kb_secs, T.FROZEN_TURN * kb_secs])
	g.hp = 3
	# While he's blinking after a hit, snow can't freeze him either
	g.clear_threats()
	g.aim_at(c + Vector2(300, 0))
	g.spawn("snow", deg_to_rad(-120.0))
	waited = 0.0
	while not g.threats.is_empty() and waited < 5.0:
		g.invuln = 0.5  # keep him blinking until both snowballs have arrived
		await get_tree().process_frame
		waited += get_process_delta_time()
	var blink_ok: bool = g.frozen == 0.0 and g.hp == 3 and g.threats.is_empty()
	g.invuln = 0.0
	g.soldier.body.visible = true
	print("PASS snowball-blink-no-freeze" if blink_ok else "FAIL snowball-blink-no-freeze",
		"  frozen %.2f, hp %d" % [g.frozen, g.hp])
	# Snowballs, blocked: both of the pair splat on the shield, 1 point each, no freeze
	g.clear_threats()
	var b1: int = g.blocked
	g.spawn("snow", deg_to_rad(-70.0))
	waited = 0.0
	while not g.threats.is_empty() and waited < 6.0:
		var near := nearest(g, "snowball")
		if not near.is_empty():
			g.aim_at(near["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	var snow_ok: bool = g.blocked - b1 == 2 and g.frozen == 0.0 and g.hp == 3
	print("PASS snowball-block" if snow_ok else "FAIL snowball-block",
		"  blocks %d, frozen %.2f" % [g.blocked - b1, g.frozen])
	# Rockfall: follow the nearest rock; all three blocked, and a big one cracks into two chips
	g.clear_threats()
	var b2: int = g.blocked
	g.spawn("rockfall")
	var chips := 0
	var shot_crack := false
	waited = 0.0
	while not g.threats.is_empty() and waited < 6.0:
		var near := nearest(g, "rock")
		if not near.is_empty():
			g.aim_at(near["pos"])
		var n := 0
		for t: Dictionary in g.threats:
			n += 1 if t["kind"] == "chip" else 0
		chips = maxi(chips, n)
		if n > 0 and not shot_crack:
			await wait(0.1)
			await shot("6o_rock_crack")
			shot_crack = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	var rocks_ok: bool = g.blocked - b2 == 3 and chips >= 2 and g.hp == 3
	print("PASS rocks-block" if rocks_ok else "FAIL rocks-block", "  blocks %d, chips %d" % [g.blocked - b2, chips])
	# Fire arrows: follow the volley's first arrow in, then hold; three blocks at 2 points each
	g.clear_threats()
	g.streak = 0
	var s3: int = g.score
	var b3: int = g.blocked
	g.aim_at(c + Vector2(0, -300))
	g.spawn("fire_arrows", deg_to_rad(-40.0))
	var first: Dictionary = {}
	var all_fire := true
	waited = 0.0
	while not g.threats.is_empty() and waited < 6.0:
		for t: Dictionary in g.threats:
			if t["kind"] == "arrow":
				all_fire = all_fire and t["fire"]
				if first.is_empty():
					first = t
		if not first.is_empty() and first["state"] == "in":
			g.aim_at(first["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	var fire_ok: bool = g.blocked - b3 == 3 and g.score - s3 == 6 and g.hp == 3 and all_fire
	print("PASS fire-arrows-block" if fire_ok else "FAIL fire-arrows-block",
		"  blocks %d, score +%d, all burning %s" % [g.blocked - b3, g.score - s3, all_fire])
	# The cannon never sits up under the notch or the HUD
	g.clear_threats()
	var hud_line: float = view.position.y + g._safe_top + 120.0
	var top_can: Dictionary = g.spawn("cannon", -PI / 2.0)
	print("PASS emitter-below-hud (cannon)" if top_can["emitter"].y >= hud_line else "FAIL emitter-below-hud (cannon)",
		"  cannon y %.0f, must be >= %.0f" % [top_can["emitter"].y, hud_line])
	g.clear_threats()
	# Gallery: a cannon ball, a rockfall, a fire volley and a pair of snowballs in the air at once
	g.hp = 3
	g.invuln = 0.0
	g.aim_at(c + Vector2(260, -120))
	g.spawn("snow", deg_to_rad(-140.0))  # from the left wall, so both of the pair are in sight for the shot
	await wait(0.05)
	g.spawn("cannon", deg_to_rad(-160.0))
	await wait(0.1)
	g.spawn("rockfall")
	await wait(0.1)
	g.spawn("fire_arrows", deg_to_rad(-40.0))
	await wait(0.8)
	await shot("6l_more")
	var kinds := {}
	for t: Dictionary in g.threats:
		kinds[t["kind"]] = kinds.get(t["kind"], 0) + 1
	print("heavy wave on screen: ", kinds)
	g.clear_threats()
	g.hp = 3
	g.frozen = 0.0


## Round A (D-124): paper planes, boomerangs, bowling balls, coconut monkeys, water balloons, bees, lightning, pies.
func round_a(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	var view: Rect2 = g.get_viewport().get_visible_rect()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	var w0: int = g.wave
	g.wave = 14
	var len14: float = g.wave_length()
	g.wave = 15
	var len15: float = g.wave_length()
	g.wave = w0
	print("PASS wave-length" if len14 == 20.0 and len15 == 15.0 else "FAIL wave-length",
		"  wave 14: %.0f s, wave 15: %.0f s" % [len14, len15])
	# Paper plane: follow it in; it swerves late (~25 deg) and must still be blocked
	var b0: int = g.blocked
	var plane: Dictionary = g.spawn("plane", deg_to_rad(-110.0))
	await follow(g, plane, 10.0)
	var swerve := rad_to_deg(absf(angle_difference(plane["phi0"], plane.get("block_ang", plane["phi0"]))))
	var plane_ok: bool = g.blocked - b0 == 1 and g.hp == 3 and plane["swerve_at"] >= 0.0 and swerve >= 18.0
	print("PASS plane-block" if plane_ok else "FAIL plane-block",
		"  blocks %d, came in %.0f deg round from where it set off (swerve %d deg + wobble)"
		% [g.blocked - b0, swerve, roundi(rad_to_deg(T.PLANE_SWERVE))])
	# Boomerang: follow it in and block it; it zips back out and comes in again from the OTHER wall; block that too
	g.clear_threats()
	var b1: int = g.blocked
	var boom: Dictionary = g.spawn("boomerang", deg_to_rad(-160.0))
	var first_x: float = boom["pos"].x - c.x
	var blocked_at := -1.0
	var back_x := 0.0
	var gap := 0.0
	var waited := 0.0
	while g.threats.has(boom) and waited < 10.0:
		if boom["act"] != "back" and boom["state"] == "in":
			g.aim_at(boom["pos"])
		if boom["act"] == "back" and blocked_at < 0.0:
			blocked_at = waited
		if boom["act"] == "return" and back_x == 0.0:
			back_x = boom["pos"].x - c.x
			gap = waited - blocked_at
		if boom["state"] == "out":
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	var first_blocked: bool = blocked_at >= 0.0
	print("PASS boomerang-block" if first_blocked and g.hp == 3 else "FAIL boomerang-block",
		"  first throw blocked: %s" % first_blocked)
	var ret_ok: bool = first_blocked and g.blocked - b1 == 2 and signf(back_x) == -signf(first_x) and g.hp == 3 \
		and gap >= 0.9
	print("PASS boomerang-returns" if ret_ok else "FAIL boomerang-returns",
		"  blocks %d, thrown from x %+.0f, came back from x %+.0f, %.2f s after the first block"
		% [g.blocked - b1, first_x, back_x, gap])
	# Bowling ball: follow it (touch-like aim); a block is worth 2. (Streak 0: no bonus in the sum.)
	g.clear_threats()
	g.streak = 0
	var s2: int = g.score
	var b2: int = g.blocked
	var bowl: Dictionary = g.spawn("bowl", deg_to_rad(-170.0))
	var shot_rumble := false
	waited = 0.0
	while bowl["state"] == "in" and waited < 6.0:
		g.aim_at(bowl["pos"] + Vector2(0, -40))  # at it (from above its middle, so the aim never dips)
		if not shot_rumble and bowl["act"] == "rumble" and bowl["act_t"] > 0.15:
			await shot("6r_bowl_rumble")
			shot_rumble = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	var bowl_ok: bool = g.blocked - b2 == 1 and g.score - s2 == 2 and g.hp == 3
	print("PASS bowling-block" if bowl_ok else "FAIL bowling-block", "  blocks %d, score +%d, crossed at %.0f deg"
		% [g.blocked - b2, g.score - s2, rad_to_deg(bowl.get("block_ang", NAN))])
	while g.threats.has(bowl):
		await wait(0.05)
	# Bowling ball, keyboard: shield straight up, hold the arrow key toward it (keys stop at the spawn band)
	g.aim_at(c + Vector2(0, -300))
	var b3: int = g.blocked
	var bowl2: Dictionary = g.spawn("bowl", deg_to_rad(-10.0))
	var key := InputEventKey.new()
	key.physical_keycode = KEY_RIGHT
	key.keycode = KEY_RIGHT
	key.pressed = true
	Input.parse_input_event(key)
	waited = 0.0
	while bowl2["state"] == "in" and waited < 6.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var lift := key.duplicate() as InputEventKey
	lift.pressed = false
	Input.parse_input_event(lift)
	var kb_ok: bool = g.blocked - b3 == 1 and g.hp == 3
	print("PASS bowling-block-keyboard" if kb_ok else "FAIL bowling-block-keyboard",
		"  blocks %d, crossed at %.0f deg, shield at %.0f" % [g.blocked - b3, rad_to_deg(bowl2.get("block_ang", NAN)),
		rad_to_deg(g.aim)])
	while g.threats.has(bowl2):
		await wait(0.05)
	# ...and from the left, holding Left
	g.aim_at(c + Vector2(0, -300))
	var b3l: int = g.blocked
	var bowl3: Dictionary = g.spawn("bowl", deg_to_rad(-170.0))
	var keyl := InputEventKey.new()
	keyl.physical_keycode = KEY_LEFT
	keyl.keycode = KEY_LEFT
	keyl.pressed = true
	Input.parse_input_event(keyl)
	waited = 0.0
	while bowl3["state"] == "in" and waited < 6.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var liftl := keyl.duplicate() as InputEventKey
	liftl.pressed = false
	Input.parse_input_event(liftl)
	print("PASS bowling-block-keyboard-left" if g.blocked - b3l == 1 and g.hp == 3 else "FAIL bowling-block-keyboard-left",
		"  blocks %d, crossed at %.0f deg" % [g.blocked - b3l, rad_to_deg(bowl3.get("block_ang", NAN))])
	while g.threats.has(bowl3):
		await wait(0.05)
	# Bowling ball, touch: a finger down on the ball, then real InputEventScreenDrag events following it in
	g.aim_at(c + Vector2(0, -300))
	var b3t: int = g.blocked
	var bowl4: Dictionary = g.spawn("bowl", deg_to_rad(-10.0))
	touch(bowl4["pos"], true)
	waited = 0.0
	while bowl4["state"] == "in" and waited < 6.0:
		drag(bowl4["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	touch(bowl4["pos"], false)
	print("PASS bowling-block-touch" if g.blocked - b3t == 1 and g.hp == 3 else "FAIL bowling-block-touch",
		"  blocks %d, crossed at %.0f deg, shield at %.0f" % [g.blocked - b3t, rad_to_deg(bowl4.get("block_ang", NAN)),
		rad_to_deg(g.aim)])
	while g.threats.has(bowl4):
		await wait(0.05)
	# Coconut monkey: follow the first coconut in, then hold: both blocked, crossing within 10 deg, each cracks
	g.clear_threats()
	g.aim_at(c + Vector2(0, -300))
	var b4: int = g.blocked
	g.spawn("monkey", deg_to_rad(-145.0))
	var first: Dictionary = {}
	var nuts: Array[Dictionary] = []  # kept: a cracked coconut leaves play the frame it's blocked
	var angs: Array[float] = []
	var shells := 0
	var shot_monkey := false
	waited = 0.0
	while not g.threats.is_empty() and waited < 6.0:
		var n := 0
		for t: Dictionary in g.threats:
			if t["kind"] == "coconut" and not nuts.has(t):
				nuts.append(t)
				if first.is_empty():
					first = t
			if t["kind"] == "shell":
				n += 1
			if t["kind"] == "monkey" and not shot_monkey and t["act"] == "pop" and t["act_t"] > 0.35:
				await shot("6r_monkey")
				shot_monkey = true
		shells = maxi(shells, n)
		if not first.is_empty() and first["state"] == "in" and not first.has("block_ang"):
			g.aim_at(first["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	for nut in nuts:
		if nut.has("block_ang"):
			angs.append(nut["block_ang"])
	var coco_ok: bool = g.blocked - b4 == 2 and shells >= 2 and g.hp == 3 and fan_spread2(angs) <= 10.0
	print("PASS coconut-block" if coco_ok else "FAIL coconut-block",
		"  blocks %d, crossed within %.1f deg, shells %d" % [g.blocked - b4, fan_spread2(angs), shells])
	# Water balloon: follow it; blocked it bursts into 3 droplets
	g.clear_threats()
	var b5: int = g.blocked
	var bal: Dictionary = g.spawn("balloon", deg_to_rad(-60.0))
	var drops := 0
	waited = 0.0
	while not g.threats.is_empty() and waited < 6.0:
		if bal["state"] == "in" and g.threats.has(bal):
			g.aim_at(bal["pos"])
		var n := 0
		for t: Dictionary in g.threats:
			n += 1 if t["kind"] == "drop" else 0
		drops = maxi(drops, n)
		await get_tree().process_frame
		waited += get_process_delta_time()
	print("PASS balloon-block" if g.blocked - b5 == 1 and drops >= 3 and g.hp == 3 else "FAIL balloon-block",
		"  blocks %d, droplets %d" % [g.blocked - b5, drops])
	# Bees: keep the shield on the swarm: every bee blocked (1 each), nobody stung
	g.clear_threats()
	var b6: int = g.blocked
	var sw: Dictionary = g.spawn("swarm", deg_to_rad(-100.0))
	var shot_bees := false
	waited = 0.0
	while not g.threats.is_empty() and waited < 12.0:
		g.aim_at(sw["pos"])
		if not shot_bees and sw["pos"].distance_to(c) < 420.0:
			await shot("6r_bees")
			shot_bees = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	print("PASS bees-block" if g.blocked - b6 == T.BEE_COUNT and g.hp == 3 else "FAIL bees-block",
		"  blocks %d of %d, hp %d" % [g.blocked - b6, T.BEE_COUNT, g.hp])
	# Bees, shield away: the swarm stings once for 1 HP, however many bees get there (blinking is kept off, so a
	# per-bee sting would show), and the rest buzz off
	g.clear_threats()
	g.aim_at(c + Vector2(300, 0))
	g.hp = 3
	var sw2: Dictionary = g.spawn("swarm", deg_to_rad(-120.0))
	waited = 0.0
	while not g.threats.is_empty() and waited < 12.0:
		g.invuln = 0.0
		await get_tree().process_frame
		waited += get_process_delta_time()
	g.soldier.body.visible = true
	var stung: bool = sw2["flock"]["stung"]
	var bees_ok: bool = g.hp == 2 and stung and g.threats.is_empty()
	print("PASS bees-one-hp" if bees_ok else "FAIL bees-one-hp", "  hp %d, stung %s, all buzzed off %s"
		% [g.hp, stung, g.threats.is_empty()])
	await wait(1.1)
	# Lightning: shield on the cloud's spot; when it strikes, the bolt splits off the shield for 2 points
	g.clear_threats()
	g.hp = 3
	g.streak = 0
	var s7: int = g.score
	var cloud: Dictionary = g.spawn("cloud", deg_to_rad(-70.0))
	g.aim_at(cloud["emitter"])
	var shot_cloud := false
	var shot_bolt := false
	waited = 0.0
	while g.threats.has(cloud) and waited < 8.0:
		if not shot_cloud and cloud["act"] == "tele" and cloud["act_t"] > 0.5:
			await shot("6r_cloud")
			shot_cloud = true
		if not shot_bolt and cloud["act"] == "bolt":
			await shot("6r_bolt")
			shot_bolt = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	print("PASS lightning-block" if g.score - s7 == 2 and cloud.get("blocked", false) and g.hp == 3
		else "FAIL lightning-block", "  score +%d, blocked %s" % [g.score - s7, cloud.get("blocked", false)])
	# Custard pie, blocked: 1 point, cream on the shield for a moment, nothing on the screen
	g.clear_threats()
	var b8: int = g.blocked
	var pie: Dictionary = g.spawn("pie", deg_to_rad(-150.0))
	var creamed := false
	waited = 0.0
	while g.threats.has(pie) and waited < 6.0:
		g.aim_at(pie["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
		creamed = creamed or g.cream > 0.0
	print("PASS pie-block" if g.blocked - b8 == 1 and creamed and g.splat == 0.0 else "FAIL pie-block",
		"  blocks %d, cream on the shield %s, splat %.2f" % [g.blocked - b8, creamed, g.splat])
	# Custard pie in the face: no HP, a cream splat on the screen, the streak broken; gone after 2 s
	g.clear_threats()
	g.aim_at(c + Vector2(-300, 0))
	g.streak = 3
	var pie2: Dictionary = g.spawn("pie", deg_to_rad(-30.0))
	waited = 0.0
	while g.splat <= 0.0 and waited < 6.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var splat_at := Time.get_ticks_msec()
	var splat0: float = g.splat
	var splat_ok: bool = g.hp == 3 and g.running and g.streak == 0 and splat0 > T.PIE_SPLAT - 0.1
	await wait(0.3)
	await shot("6r_pie_splat")
	waited = 0.0
	while g.splat > 0.0 and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var lasted := (Time.get_ticks_msec() - splat_at) / 1000.0
	var splat_bottom: float = g._splat_at.y + 204.0  # SPLAT_SHAPE's lowest drip, drawn 3x
	var ring_top: float = c.y - T.SHIELD_RADIUS
	splat_ok = splat_ok and lasted >= 1.8 and lasted <= 2.8 and splat_bottom <= ring_top - T.PIE_SPLAT_CLEAR
	print("PASS pie-splat" if splat_ok else "FAIL pie-splat",
		"  hp %d, streak %d, splat %.2f s, gone after %.2f s, its bottom %.0f px above the ring"
		% [g.hp, g.streak, splat0, lasted, ring_top - splat_bottom])
	# The monkey and the cloud never sit up under the notch or the HUD
	g.clear_threats()
	var hud_line: float = view.position.y + g._safe_top + 120.0
	var mk: Dictionary = g.spawn("monkey", -PI / 2.0)
	var cl: Dictionary = g.spawn("cloud", -PI / 2.0)
	# What's checked is the top of what's drawn: the monkey's raised coconut, the cloud's top puffs
	var mk_top: float = mk["emitter"].y - T.MONKEY_REACH
	var cl_top: float = cl["emitter"].y - T.CLOUD_REACH
	var low_ok: bool = mk_top >= hud_line and cl_top >= hud_line and cl["pos"].y - T.CLOUD_REACH >= hud_line
	print("PASS emitter-below-hud (monkey, cloud)" if low_ok else "FAIL emitter-below-hud (monkey, cloud)",
		"  drawn tops: monkey's coconut y %.0f, cloud y %.0f, must be >= %.0f" % [mk_top, cl_top, hud_line])
	g.clear_threats()
	# Gallery: all eight in the air at once
	g.hp = 3
	g.invuln = 0.0
	g.aim_at(c + Vector2(0, -300))
	g.spawn("cloud", deg_to_rad(-75.0))
	g.spawn("bowl", deg_to_rad(-170.0))
	g.spawn("plane", deg_to_rad(-120.0))
	g.spawn("swarm", deg_to_rad(-60.0))
	await wait(0.15)
	g.spawn("boomerang", deg_to_rad(-20.0))
	g.spawn("monkey", deg_to_rad(-150.0))
	await wait(0.2)
	g.spawn("balloon", deg_to_rad(-95.0))
	g.spawn("pie", deg_to_rad(-160.0))
	await wait(0.45)
	await shot("6r_round_a")
	var kinds := {}
	for t: Dictionary in g.threats:
		kinds[t["kind"]] = kinds.get(t["kind"], 0) + 1
	print("round A on screen: ", kinds)
	g.clear_threats()
	g.hp = 3
	g.splat = 0.0
	g.cream = 0.0


## Round B: boss fights (D-125) and power-ups (D-126).
func round_b(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	# The boss comes when wave 5's clock runs out, instead of wave 6 (unlock waves don't move)
	g.wave = 5
	g.fights = 0
	g._break_left = 0.0
	g._intro = ""
	g._intro_alone = false
	g._wave_time = g.wave_length() - 0.05
	g.auto_spawn = true
	await wait(0.3)
	var appeared: bool = g.boss.active and g.boss.kind == "heli" and g.wave == 5 and g.boss.fight == 1
	print("PASS boss-appears" if appeared else "FAIL boss-appears",
		"  active %s, %s, fight %d, hp %.0f, still wave %d"
		% [g.boss.active, g.boss.kind, g.boss.fight, g.boss.max_hp, g.wave])
	# Held still, straight up, the shield can't win it: side shots come in 50-70 deg off overhead and hit him
	g.aim_at(c + Vector2(0, -300))
	var waited := 0.0
	while g.hp == 3 and waited < 14.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var idle_hurt: bool = g.hp < 3
	print("PASS boss-not-idle" if idle_hurt else "FAIL boss-not-idle",
		"  shield held straight up: hit after %.1f s (boss hp %.1f of %.1f)" % [waited, g.boss.hp, g.boss.max_hp])
	await wait(1.1)
	# A full fight, played by a simple scripted player (a laser about to fire first, else the nearest shot): the
	# deflects bend into the boss and damage it; it lasts BOSS_FIGHT_TIME-ish; beaten: +50 x fight 1, "BOSS DOWN!",
	# its shots in the air go puff, a reward parachute drops, then wave 6
	g.clear_threats()
	g.hp = 3
	g.fights = 0
	g.start_boss()
	var full: float = g.boss.max_hp
	var first_dmg := -1.0
	var music_fight := ""
	var before: int = g.score
	waited = 0.0
	while g.boss.act != "explode" and g.boss.active and waited < 45.0:
		boss_bot(g)
		g.hp = 3
		before = g.score
		await get_tree().process_frame
		waited += get_process_delta_time()
		if first_dmg < 0.0 and g.boss.hp < full:
			first_dmg = waited
			music_fight = music_now()
			await wait(0.05)
			await shot("6s_boss_heli")
	var heli_len := waited
	var jump: int = g.score - before
	var banner: String = g._banner.get("text", "")
	var boss_left := 0
	for t: Dictionary in g.threats:
		if t.get("boss", false) and t["state"] == "in" and not t.get("dead", false):
			boss_left += 1
	await wait(0.35)
	await shot("6s_boss_boom")  # falling apart: bolts, nuts and smoke
	var reward := ""
	for t: Dictionary in g.threats:
		if t["kind"] == "crate":
			reward = t.get("power", "crate")
	print("PASS boss-damaged-by-deflect" if first_dmg >= 0.0 else "FAIL boss-damaged-by-deflect",
		"  first damage %.1f s into the fight, hp %.1f to start" % [first_dmg, full])
	waited = 0.0
	while g.boss.active and waited < 4.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	g.auto_spawn = false
	var music_won := music_now()
	var down_ok: bool = g.boss_bonus == T.BOSS_BONUS and jump >= T.BOSS_BONUS and banner == "BOSS DOWN!" \
		and not g.boss.active and g.wave == 6 and boss_left == 0 and reward != ""
	print("PASS boss-defeated" if down_ok else "FAIL boss-defeated",
		"  bonus %d (score +%d that moment), banner %s, its shots left in the air %d, reward %s, then wave %d"
		% [g.boss_bonus, jump, banner, boss_left, reward, g.wave])
	g.clear_threats()
	await wait(0.5)
	g.clear_threats()
	# The second fight (the robot crab), played the same way: both fights must last 12-20 s
	g.wave = 10
	g.fights = 1
	g.start_boss()
	var crab_ok: bool = g.boss.kind == "crab"
	var shot_crab := false
	var side_rockets: Array[Dictionary] = []  # kept, to time their last stretch after they've gone
	waited = 0.0
	while g.boss.act != "explode" and g.boss.active and waited < 45.0:
		boss_bot(g)
		g.hp = 3
		for t: Dictionary in g.threats:
			if t["kind"] == "rocket" and t.has("turned_at") and not side_rockets.has(t):
				side_rockets.append(t)
		if not shot_crab and g.boss.act == "fight" and g.boss.act_t > 1.2:
			await shot("6t_boss_crab")
			shot_crab = true
		await get_tree().process_frame
		waited += get_process_delta_time()
	var crab_len := waited
	var len_ok: bool = crab_ok and heli_len >= 12.0 and heli_len <= 20.0 and crab_len >= 12.0 and crab_len <= 20.0
	print("PASS boss-fight-length" if len_ok else "FAIL boss-fight-length",
		"  played through: helicopter %.1f s, crab %.1f s (want 12-20)" % [heli_len, crab_len])
	# A side rocket's last stretch (from its turn to the ring) takes at least BOSS_FINAL_MIN; and in every boss
	# pattern the attack after a homing missile isn't a side shot (they'd land together, from opposite sides)
	var stretch := 99.0
	for r: Dictionary in side_rockets:
		if r.has("block_t"):
			stretch = minf(stretch, float(r["block_t"]) - float(r["turned_at"]))
	var spacing_ok := true
	for pat: Array in [Boss.HELI_GENTLE, Boss.HELI, Boss.CRAB, Boss.CRAB_LATE]:
		for i in pat.size():
			if pat[i] == "homing" and (pat[(i + 1) % pat.size()] as String).begins_with("side_"):
				spacing_ok = false
	print("PASS boss-side-timing" if side_rockets.size() > 0 and stretch >= T.BOSS_FINAL_MIN and spacing_ok
		else "FAIL boss-side-timing", "  %d side rockets, shortest last stretch %.2f s (>= %.1f), homing spacing %s"
		% [side_rockets.size(), stretch, T.BOSS_FINAL_MIN, spacing_ok])
	while g.boss.active:
		await wait(0.05)
	g.clear_threats()
	await wait(0.3)
	g.clear_threats()
	# Out of time, the crab scuttles away: "IT GOT AWAY!", no bonus, no penalty, on to the next wave
	g.wave = 10
	g.fights = 1
	g.start_boss()
	waited = 0.0
	while g.boss.act != "fight" and waited < 4.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var bonus_was: int = g.boss_bonus
	var score_was: int = g.score
	var hp_left: float = g.boss.hp
	g.aim_at(c + Vector2(0, -300))
	g.boss.time_left = 0.2
	var got_away := ""
	waited = 0.0
	while g.boss.active and waited < 6.0:
		g.hp = 3
		if got_away == "" and g.boss.act == "leave":
			got_away = g._banner.get("text", "")
		await get_tree().process_frame
		waited += get_process_delta_time()
	var left_ok: bool = not g.boss.active and g.boss_bonus == bonus_was and g.wave == 11 \
		and g.score - score_was < T.BOSS_BONUS and g.boss.hp == hp_left and got_away == "IT GOT AWAY!"
	var music_away := music_now()
	var music_ok := music_fight == Config.MUSIC_BOSS and music_won == Config.MUSIC_GAME and music_away == Config.MUSIC_GAME
	print("PASS boss-music" if music_ok else "FAIL boss-music",
		"  in the fight %s, after the win %s, after IT GOT AWAY %s" % [music_fight, music_won, music_away])
	print("PASS boss-timeout-leaves" if left_ok else "FAIL boss-timeout-leaves",
		"  crab with %.1f hp left gone after %.1f s, banner %s, bonus unchanged %s, wave %d"
		% [g.boss.hp, waited, got_away, g.boss_bonus == bonus_was, g.wave])
	g.clear_threats()
	g.hp = 3
	await wait(0.3)
	g.clear_threats()
	# CONTINUE in the middle of a fight: the fight resumes (its grace runs out), and once it's won a crate drops
	# (he's hurt). Waves on, as in a real game
	g.wave = 5
	g.fights = 0
	g.auto_spawn = true
	g.start_boss()
	waited = 0.0
	while not (g.boss.act == "fight" and g.boss.act_t > 1.0) and waited < 5.0:
		boss_bot(g)
		await get_tree().process_frame
		waited += get_process_delta_time()
	g.hp = 1
	g.take_hit()
	await wait(1.6)
	main._on_continue()
	var resumed: bool = g.running and g.boss.active and g.hp == 1
	waited = 0.0
	while g.boss.act != "explode" and g.boss.active and waited < 45.0:
		boss_bot(g)
		g.hp = 2  # hurt, so the reward is a crate
		await get_tree().process_frame
		waited += get_process_delta_time()
	var grace_over: bool = g._break_left <= 0.0
	await wait(0.2)
	var crate := false
	for t: Dictionary in g.threats:
		crate = crate or (t["kind"] == "crate" and not t.has("power"))
	print("PASS boss-continue-crate" if resumed and crate and grace_over else "FAIL boss-continue-crate",
		"  resumed %s, the grace ran out in the fight %s, a crate after the win %s" % [resumed, grace_over, crate])
	while g.boss.active:
		await wait(0.05)
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	await wait(0.3)
	g.clear_threats()
	# Power-ups (not the teaching kind): blocked, one bursts like a crate: no power, not a block, no HP lost
	Save.put("game", "power_seen_gold", true)
	Save.put("game", "power_seen_slow", true)
	g.power.clear()
	g.aim_at(c + Vector2(0, -300))
	var b0: int = g.blocked
	var drop: Dictionary = g.spawn("gold", -PI / 2.0, 420.0)
	waited = 0.0
	while g.threats.has(drop) and waited < 8.0:
		await wait(0.05)
		waited += 0.05
	print("PASS powerup-burst-when-blocked" if g.power.gold == 0.0 and g.blocked == b0 and g.hp == 3
		and not g.threats.has(drop) else "FAIL powerup-burst-when-blocked", "  gold %.1f, blocks +%d"
		% [g.power.gold, g.blocked - b0])
	# Golden shield: let one through (shield flat left), then a missile 58 deg off the shield's middle (outside the
	# normal 48 deg cover, inside the golden 72) is blocked with the shield held straight up
	g.aim_at(c + Vector2(-300, 0))
	g.spawn("gold", -PI / 2.0, 420.0)
	waited = 0.0
	while g.power.gold <= 0.0 and waited < 8.0:
		await wait(0.05)
		waited += 0.05
	var got_gold: bool = g.power.gold > 0.0
	g.clear_threats()
	g.aim_at(c + Vector2(0, -300))
	var off := T.SHIELD_HALF_ARC + T.BLOCK_GRACE + deg_to_rad(10.0)
	var b1: int = g.blocked
	var mis: Dictionary = g.spawn("missile", -PI / 2.0 + off, 450.0)
	waited = 0.0
	while mis["state"] == "in" and g.threats.has(mis) and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var gold_cover := rad_to_deg(T.SHIELD_HALF_ARC * T.GOLD_ARC + T.BLOCK_GRACE)
	print("PASS powerup-gold" if got_gold and g.blocked == b1 + 1 and g.hp == 3 else "FAIL powerup-gold",
		"  collected %s; a missile %.0f deg off the middle blocked %s (normal cover %.0f, golden %.0f)"
		% [got_gold, rad_to_deg(off), g.blocked == b1 + 1, rad_to_deg(T.SHIELD_HALF_ARC + T.BLOCK_GRACE), gold_cover])
	# Slow motion: let one through; threats then run at half speed for 5 s, then at full speed again
	g.power.clear()
	g.clear_threats()
	g.aim_at(c + Vector2(-300, 0))
	g.spawn("slow", -PI / 2.0, 420.0)
	waited = 0.0
	while g.power.slow <= 0.0 and waited < 8.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var slow_at := Time.get_ticks_msec()
	g.clear_threats()
	var v_slow: float = await missile_speed(g)
	await wait(0.2)
	await shot("6u_slowmo")
	waited = 0.0
	while g.power.slow > 0.0 and waited < 8.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var lasted := (Time.get_ticks_msec() - slow_at) / 1000.0
	var v_norm: float = await missile_speed(g)
	var ratio := v_slow / maxf(v_norm, 1.0)
	print("PASS powerup-slowmo" if absf(ratio - T.SLOW_SCALE) < 0.08 and lasted >= 4.7 and lasted <= 5.9
		else "FAIL powerup-slowmo", "  missile %.0f px/s slowed, %.0f px/s after (x%.2f); lasted %.2f s"
		% [v_slow, v_norm, ratio, lasted])
	# The first of each kind on a device teaches: it passes through the shield (held straight up) and is collected
	Save.put("game", "power_seen_slow", false)
	g.power.clear()
	g.clear_threats()
	g.aim_at(c + Vector2(0, -300))
	var teach: Dictionary = g.spawn("slow", -PI / 2.0, 420.0)
	waited = 0.0
	while g.threats.has(teach) and waited < 8.0:
		await wait(0.05)
		waited += 0.05
	print("PASS powerup-teach" if g.power.slow > 0.0 and teach["shimmer"] >= 0.0
		and Save.get_val("game", "power_seen_slow", false) else "FAIL powerup-teach",
		"  shimmered through %s, collected %s" % [teach["shimmer"] >= 0.0, g.power.slow > 0.0])
	# Gallery: both power-ups running (gold shield, blue slow-motion tint, both timers on the HUD row) and a drop
	# of each kind falling
	g.power.clear()
	g.clear_threats()
	g.power.activate("gold")
	g.power.activate("slow")
	g.aim_at(c + Vector2(0, -300))
	g.spawn("gold", deg_to_rad(-112.0), 560.0)
	g.spawn("slow", deg_to_rad(-70.0), 700.0)
	g.spawn("missile", deg_to_rad(-140.0), 520.0)
	await wait(0.4)
	await shot("6u_powerups")
	g.power.clear()
	g.clear_threats()
	g.hp = 3


## F7 (D-128): arrival spacing and the Tesla bolt's reach.
func fairness(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	g.power.clear()
	# Two missiles scripted to land at the same moment from opposite sides (-160 and -20 deg, far beyond one shield):
	# the second goes through the spacing, so it's held (or moved) and both can be blocked
	var probe: Dictionary = g._build("missile", deg_to_rad(-20.0), -1.0)
	var m1: Dictionary = g.spawn("missile", deg_to_rad(-160.0), probe["pos"].distance_to(c))
	var w1: Array = g._predict(m1)
	var w_probe: Array = g._predict(probe)
	var m2: Dictionary = {}
	var held := 0.0
	while m2.is_empty() and held < 3.0:
		m2 = g.spawn_spaced("missile", deg_to_rad(-20.0), get_process_delta_time())
		if m2.is_empty():
			await get_tree().process_frame
			held += get_process_delta_time()
	var w1b: Array = g._predict(m1)
	var w2: Array = g._predict(m2)
	var apart := absf(float(w2[0]) - float(w1b[0]))
	var spread := rad_to_deg(absf(angle_difference(float(w2[2]), float(w1b[2]))))
	var spaced: bool = apart >= T.ARRIVAL_GAP - 0.05 or spread <= rad_to_deg(T.SAFE_SPAN)
	# ...and played out by a simple player (nearest first), both are blocked
	var b0: int = g.blocked
	var waited := 0.0
	while not g.threats.is_empty() and waited < 6.0:
		var near := nearest_in(g)
		if not near.is_empty():
			g.aim_at(near["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	var spacing_ok: bool = absf(float(w1[0]) - float(w_probe[0])) < 0.1 and spaced and g.blocked - b0 == 2 and g.hp == 3
	print("PASS spacing" if spacing_ok else "FAIL spacing",
		"  scripted to land together (%.2f s vs %.2f s); second held %.2f s: lands %.2f s apart, %.0f deg apart; blocks %d"
		% [w1[0], w_probe[0], held, apart, spread, g.blocked - b0])
	# A Tesla bolt sent in at the lowest angle on either side crosses the ring inside the reachable band (its zig-zag
	# fades out near the shield): the shield at the keys' limit on that side blocks it
	var reach_ok := true
	var angs := []
	for a: float in [-16.0, -164.0]:
		g.clear_threats()
		g.aim_at(c + Vector2.from_angle(deg_to_rad(a)) * 300.0)
		var bolt: Dictionary = g.spawn("tesla", deg_to_rad(a))
		waited = 0.0
		while bolt["state"] == "in" and g.threats.has(bolt) and waited < 6.0:
			await get_tree().process_frame
			waited += get_process_delta_time()
		var crossed := rad_to_deg(bolt.get("block_ang", NAN))
		angs.append(roundi(crossed))
		reach_ok = reach_ok and not is_nan(crossed) and crossed <= -rad_to_deg(T.SPAWN_EDGE_ANGLE) + 2.0 \
			and crossed >= -180.0 + rad_to_deg(T.SPAWN_EDGE_ANGLE) - 2.0
	print("PASS tesla-reach" if reach_ok and g.hp == 3 else "FAIL tesla-reach",
		"  sent in at -16 and -164 deg, crossed the ring at %s deg (band -165..-15)" % str(angs))
	var wave_was: int = g.wave
	g.wave = 5
	# An instant shot never fires just after a block far round the ring: a laser due in 0.3 s at -25 deg and a
	# missile landing in 0.72 s at -150 deg. The laser holds, its line dimmed (and still), until the gap after the
	# missile's block has nearly passed (or it moves within reach of it), then plays out its last HOLD_LEAD: a player
	# with no reaction time (the bot's "perfect": the finger turns at 30 rad/s, the shield's own smoothing) blocks both
	# Twice: a fresh laser (it may move within reach of the missile instead), then one that has already moved once
	# (it can't again, so it must wait out the gap after the block)
	var b1 := 0
	var clock := 0.0
	var inst_ok := true
	var inst_txt := []
	for pinned: bool in [false, true]:
		g.clear_threats()
		b1 = g.blocked
		var mis: Dictionary = g.spawn("missile", deg_to_rad(-150.0), 600.0)
		var dm: float = T.SHIELD_RADIUS + float(mis["r"]) + mis["vel"].length() * 0.72
		mis["pos"] = c + Vector2.from_angle(deg_to_rad(-150.0)) * dm
		mis["d_prev"] = dm
		var las: Dictionary = g.spawn("laser", deg_to_rad(-25.0))
		las["tele"] = 0.3
		las["moved"] = pinned
		clock = 0.0
		var landed_at := -1.0
		var fired_at := -1.0
		var solid_held := false
		var shot_held := pinned
		while (las["state"] == "in" or mis["state"] == "in") and clock < 4.0:
			instant_player(g, get_process_delta_time())
			if not shot_held and las.get("holding", false) and float(las.get("held", 0.0)) > 0.25:
				await shot("6z_laser_held")  # its line dimmed and still while it waits (no "fires now" look)
				shot_held = true
			await get_tree().process_frame
			clock += minf(get_process_delta_time(), 1.0 / 30.0)
			if landed_at < 0.0 and mis["state"] != "in":
				landed_at = clock
			if fired_at < 0.0 and las["state"] != "in":
				fired_at = clock
			solid_held = solid_held or (las.get("holding", false) and float(las["tele"]) - float(las["age"]) <= 0.2)
		var after := fired_at - landed_at
		var round_from := rad_to_deg(absf(angle_difference(((las["emitter"] as Vector2) - c).angle(), deg_to_rad(-150.0))))
		inst_ok = inst_ok and g.blocked - b1 == 2 and g.hp == 3 and las.get("blocked", false) and landed_at > 0.0 \
			and (after >= T.ARRIVAL_GAP - 0.05 or (not pinned and round_from <= rad_to_deg(T.SAFE_SPAN))) \
			and not solid_held and float(las.get("held", 0.0)) > 0.0
		inst_txt.append("%s: missile blocked at %.2f s, laser fired %.2f s later %.0f deg round from it, held %.2f s, dashed %s, blocks %d"
			% ["fresh" if not pinned else "moved once", landed_at, after, round_from, float(las.get("held", 0.0)),
			not solid_held, g.blocked - b1])
	print("PASS laser-after-block" if inst_ok else "FAIL laser-after-block",
		"  %s (gap %.2f, span %.0f)" % [" | ".join(inst_txt), T.ARRIVAL_GAP, rad_to_deg(T.SAFE_SPAN)])
	# Two emitters never wait for each other: two lasers due together at -25 and -155 deg. The one listed first goes
	# on time; the other gives way to it (not both held to HOLD_MAX and then fired together)
	g.clear_threats()
	b1 = g.blocked
	var la: Dictionary = g.spawn("laser", deg_to_rad(-25.0))
	var lb: Dictionary = g.spawn("laser", deg_to_rad(-155.0))
	la["tele"] = 0.8
	lb["tele"] = 0.8
	clock = 0.0
	var fa := -1.0
	var fb := -1.0
	while (la["state"] == "in" or lb["state"] == "in") and clock < 4.0:
		instant_player(g, get_process_delta_time())
		await get_tree().process_frame
		clock += minf(get_process_delta_time(), 1.0 / 30.0)
		if fa < 0.0 and la["state"] != "in":
			fa = clock
		if fb < 0.0 and lb["state"] != "in":
			fb = clock
	var rank_ok: bool = g.blocked - b1 == 2 and g.hp == 3 and absf(fa - 0.8) < 0.05 and fb - fa >= T.ARRIVAL_GAP - 0.05 \
		and float(lb.get("held", 0.0)) < T.HOLD_MAX
	print("PASS spacing-rank" if rank_ok else "FAIL spacing-rank",
		"  first fired at %.2f s (due 0.80), second %.2f s after it (held %.2f s, max %.1f), blocks %d"
		% [fa, fb - fa, float(lb.get("held", 0.0)), T.HOLD_MAX, g.blocked - b1])
	# The ramp goes on after wave 18 (D-129): faster up to SPEED_CAP_LATE, a shrinking gap, drops no rarer than
	# DROP_LATER_MAX more
	var ramp := []
	for wv: int in [T.GAP_SHRINK_FROM, 22, T.GAP_SHRINK_TO, 35, 60]:
		g.wave = wv
		ramp.append([wv, snappedf(g._speed_mult(), 0.01), snappedf(g._gap(), 0.01), g._drop_later()])
	var ramp_ok: bool = ramp[1][1] > ramp[0][1] and ramp[2][1] > ramp[1][1] and ramp[3][1] > ramp[2][1] \
		and is_equal_approx(ramp[4][1], T.SPEED_CAP_LATE) and is_equal_approx(ramp[0][2], T.ARRIVAL_GAP) \
		and ramp[1][2] < ramp[0][2] and is_equal_approx(ramp[2][2], T.ARRIVAL_GAP_LATE) and ramp[3][2] < ramp[2][2] \
		and is_equal_approx(ramp[4][2], T.ARRIVAL_GAP_FLOOR) and is_equal_approx(ramp[4][3], T.DROP_LATER_MAX)
	print("PASS late-ramp" if ramp_ok else "FAIL late-ramp", "  [wave, speed, gap, drops later]: %s" % str(ramp))
	g.wave = wave_was
	g.clear_threats()
	g.hp = 3


## D-133..D-136: the shield's new look (drawn once), deflects going awry and blowing up in mid-air, chain reactions,
## and the UFO event.
func visuals_ufo(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0
	g.power.clear()
	g.aim_at(c + Vector2(0, -300))
	# The shield is drawn once: a second of play (a missile coming in and blocked, the shimmer and orbs moving) never
	# redraws it
	var draws0: int = g.shield.draws
	g.spawn("missile", deg_to_rad(-80.0), 330.0)
	await wait(0.45)
	await shot("6u_shield")
	await wait(0.55)
	var once: bool = g.shield.draws == draws0
	print("PASS shield-draws-once" if once else "FAIL shield-draws-once",
		"  drawn %d times in 1 s of play (want 0)" % [g.shield.draws - draws0])
	g.clear_threats()
	g.power.activate("gold")
	g.aim_at(c + Vector2(-200, -260))
	await wait(0.3)
	await shot("6u_shield_gold")
	g.power.clear()
	g.aim_at(c + Vector2(0, -300))
	g.clear_threats()
	await wait(0.2)
	# Deflects go awry (D-134): six blocks from straight overhead, shield straight up. Each leaves at least 10 deg off
	# a neat mirror bounce, heading away from him, never comes back into the ring, and blows up 0.5-1.2 s after the
	# block, in mid-air; no HP lost
	var awry_ok := true
	var offs := []
	var fuses := []
	var shot_awry := false
	for i in 6:
		g.clear_threats()
		var m: Dictionary = g.spawn("missile", -PI / 2.0, 420.0)
		var waited := 0.0
		while m["state"] == "in" and g.threats.has(m) and waited < 5.0:
			await get_tree().process_frame
			waited += get_process_delta_time()
		var deflected: bool = m["state"] == "out" and m.has("awry_ang")
		var off := rad_to_deg(absf(angle_difference(float(m.get("mirror", 0.0)), float(m.get("awry_ang", 0.0)))))
		var outward: bool = deflected and Vector2.from_angle(float(m["awry_ang"])).dot(((m["pos"] as Vector2) - c).normalized()) > 0.3
		var min_d := INF
		waited = 0.0
		while g.threats.has(m) and waited < 3.0:
			min_d = minf(min_d, (m["pos"] as Vector2).distance_to(c))
			if not shot_awry and i == 2 and float(m["age"]) - float(m["block_t"]) > 0.35:
				await shot("6w_awry")
				shot_awry = true
			await get_tree().process_frame
			waited += get_process_delta_time()
		var fuse := float(m.get("boom_t", -9.0)) - float(m.get("block_t", 0.0))
		offs.append(roundi(off))
		fuses.append(snappedf(fuse, 0.01))
		awry_ok = awry_ok and deflected and off >= 10.0 and outward and min_d > T.SHIELD_RADIUS \
			and fuse >= T.AWRY_FUSE_MIN - 0.02 and fuse <= T.AWRY_FUSE_MAX + 0.05 and m.has("boom_t") and g.hp == 3
	print("PASS deflect-awry" if awry_ok else "FAIL deflect-awry",
		"  off a mirror bounce by %s deg, blew up %s s after the block, hp %d" % [str(offs), str(fuses), g.hp])
	# ...and rockets at late-game top speed, blocked all round the band, still blow up on screen (never vanish off it)
	var view: Rect2 = g.get_viewport().get_visible_rect()
	var wave_keep: int = g.wave
	g.wave = 35
	var rockets_ok := true
	var where := []
	for deg: float in [-90.0, -30.0, -150.0, -20.0, -160.0, -60.0]:
		g.clear_threats()
		var r: Dictionary = g.spawn("rocket", deg_to_rad(deg), 460.0)
		r["speed"] = r["max"]
		var waited := 0.0
		while r["state"] == "in" and g.threats.has(r) and waited < 3.0:
			g.aim_at(r["pos"])
			await get_tree().process_frame
			waited += get_process_delta_time()
		var min_d := INF
		waited = 0.0
		while r["state"] == "out" and g.threats.has(r) and waited < 3.0:
			min_d = minf(min_d, (r["pos"] as Vector2).distance_to(c))
			await get_tree().process_frame
			waited += get_process_delta_time()
		var at: Vector2 = r.get("boom_at", Vector2.INF)
		where.append("%d:%s" % [int(deg), "boom" if view.has_point(at) else "LOST"])
		rockets_ok = rockets_ok and r.has("fuse") and view.has_point(at) and min_d > T.SHIELD_RADIUS and g.hp == 3
	g.wave = wave_keep
	print("PASS deflect-awry-rockets" if rockets_ok else "FAIL deflect-awry-rockets",
		"  rockets at %.0f px/s blocked from %s: every one blew up on screen, never back in the ring, hp %d"
		% [T.ROCKET_MAX * g._speed_mult(), " ".join(where), g.hp])
	# Chain reaction (D-135): a blast beside an incoming missile sets it off a moment later: gone, +2, "CHAIN x2",
	# not a block, no HP lost
	g.clear_threats()
	g.aim_at(c + Vector2(-300, 0))  # away from it
	var b: Dictionary = g.spawn("missile", deg_to_rad(-60.0), 520.0)
	await wait(0.1)
	var s0: int = g.score
	var bl0: int = g.blocked
	g.detonate_at((b["pos"] as Vector2) + Vector2(40, 0))
	await wait(0.3)
	var popped := false
	for p: Dictionary in g._pops:
		popped = popped or p["text"] == "CHAIN x2"
	var chain_ok: bool = not g.threats.has(b) and g.score - s0 == T.CHAIN_POINTS and popped and g.blocked == bl0 \
		and g.hp == 3
	print("PASS chain-reaction" if chain_ok else "FAIL chain-reaction",
		"  missile gone %s, score +%d, \"CHAIN x2\" %s, blocks +%d" % [not g.threats.has(b), g.score - s0, popped, g.blocked - bl0])
	# ...but never in a boss fight
	g.clear_threats()
	var wave_was: int = g.wave
	g.fights = 0
	g.start_boss()
	await wait(0.2)
	var b2: Dictionary = g.spawn("missile", deg_to_rad(-60.0), 520.0)
	await wait(0.05)
	g.detonate_at((b2["pos"] as Vector2) + Vector2(40, 0))
	await wait(0.3)
	var off_ok: bool = g.threats.has(b2) and not b2.has("chain_fuse")
	print("PASS chain-off-in-boss" if off_ok else "FAIL chain-off-in-boss", "  missile still coming %s" % off_ok)
	g.clear_threats()
	var waited2 := 0.0
	while g.boss.act != "fight" and waited2 < 4.0:
		await get_tree().process_frame
		waited2 += get_process_delta_time()
	g.boss.time_left = 0.05
	while g.boss.active and waited2 < 10.0:
		g.clear_threats()
		g.hp = 3
		await get_tree().process_frame
		waited2 += get_process_delta_time()
	g.clear_threats()
	g.wave = wave_was
	g._banner = {}
	await wait(0.2)

	# ---- the UFO (D-136). Which waves: 8, 13, 18, 23..., never before 8, never a boss wave
	var which := []
	var never_boss := true
	for w in range(1, 41):
		if g.ufo_wave(w):
			which.append(w)
			never_boss = never_boss and w % T.BOSS_EVERY != 0
	# ...and in a real wave 8 (waves on, a scripted player blocking), it comes after the wave's solo intro, at least
	# UFO_AFTER in, with the sky clear
	g.hp = 3
	g.wave = 7
	g.auto_spawn = true
	g._next_wave()
	var waited := 0.0
	var at_time := -1.0
	var intro_done := false
	var clear := false
	while waited < 30.0:
		var near := nearest_in(g)
		if not near.is_empty():
			g.aim_at(near["pos"] if near["kind"] != "arrows" else near["emitter"])
		g.hp = 3
		if g.ufo.active:
			at_time = g._wave_time
			intro_done = g._intro == "" and not g._intro_alone
			clear = g._alive_in() == 0
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	var appears_ok: bool = which.slice(0, 4) == [8, 13, 18, 23] and never_boss and g.wave == 8 and at_time >= T.UFO_AFTER \
		and intro_done and clear and g._banner.get("text", "") == "UFO!"
	print("PASS ufo-appears" if appears_ok else "FAIL ufo-appears",
		"  waves %s, never a boss wave %s; in wave %d at %.1f s, after the intro %s, sky clear %s, banner %s"
		% [str(which), never_boss, g.wave, at_time, intro_done, clear, g._banner.get("text", "")])
	# The beam's first shot comes within about a second of it taking hold (it lasts UFO_TIME: plenty of chances)
	var hold_wait := 0.0
	while not g.ufo.holding() and hold_wait < 4.0:
		g.clear_threats()
		await get_tree().process_frame
		hold_wait += get_process_delta_time()
	g.clear_threats()
	var first := 0.0
	while g.threats.is_empty() and first < 3.0:
		await get_tree().process_frame
		first += minf(get_process_delta_time(), 1.0 / 30.0)
	var first_kind: String = g.threats[0]["kind"] if not g.threats.is_empty() else "none"
	print("PASS ufo-first-shot" if first <= 1.0 and first_kind in T.UFO_KINDS else "FAIL ufo-first-shot",
		"  first beam shot (%s) %.2f s after the beam took hold (want <= 1)" % [first_kind, first])
	# Lifted: he goes up UFO_LIFT, and a missile sent in now (at where he is) is blocked with the shield aimed from
	# where he is now. Only our own shots from here
	g.auto_spawn = false
	g.clear_threats()
	waited = 0.0
	while g.lift < T.UFO_LIFT - 0.5 and waited < 5.0:
		g.clear_threats()
		await get_tree().process_frame
		waited += get_process_delta_time()
	var up: float = c.y - (g.shield_center() as Vector2).y
	var b3: int = g.blocked
	var hp3: int = g.hp
	var m3: Dictionary = g.spawn("missile", deg_to_rad(-40.0), 420.0)
	await wait(0.6)
	await shot("6v_ufo_beam")
	waited = 0.0
	while m3["state"] == "in" and g.threats.has(m3) and waited < 4.0:
		g.aim_at(m3["pos"])
		await get_tree().process_frame
		waited += get_process_delta_time()
	var lift_ok: bool = absf(up - T.UFO_LIFT) < 1.0 and g.blocked == b3 + 1 and g.hp == hp3 and g.ufo.holding()
	print("PASS ufo-lifts-and-blocks" if lift_ok else "FAIL ufo-lifts-and-blocks",
		"  shield centre %.0f px higher (want %.0f), missile blocked %s, hp %d, still in the beam %s"
		% [up, T.UFO_LIFT, g.blocked == b3 + 1, g.hp, g.ufo.holding()])
	# Shot down: three deflects home in on it; +UFO_BONUS, "UFO DOWN!", he drops and lands
	var s4: int = g.score
	var blocks4: int = g.blocked
	var shot_crash := false
	waited = 0.0
	var landed0: int = g.soldier.landed
	var banner := ""
	var shots := 0
	while g.ufo.holding() and waited < 12.0:
		var live := nearest_in(g)
		if live.is_empty():
			g.spawn("missile", deg_to_rad(-60.0 if shots % 2 == 0 else -120.0), 380.0)
			shots += 1
		else:
			g.aim_at(live["pos"])
		g.hp = 3
		await get_tree().process_frame
		waited += get_process_delta_time()
	banner = g._banner.get("text", "")
	var bonus_paid: int = g.score - s4 - (g.blocked - blocks4)  # what the blocks don't explain
	waited = 0.0
	while (g.lift > 0.0 or g.ufo.active) and waited < 6.0:
		if not shot_crash and g.ufo.act == "crash" and g.ufo.act_t > 0.3:
			await shot("6v_ufo_crash")
			shot_crash = true
		g.clear_threats()
		await get_tree().process_frame
		waited += get_process_delta_time()
	var down_ok: bool = g.ufo_bonus == T.UFO_BONUS and bonus_paid >= T.UFO_BONUS and banner == "UFO DOWN!" \
		and g.lift == 0.0 and g.soldier.landed == landed0 + 1 and not g.ufo.active and shot_crash
	print("PASS ufo-shot-down" if down_ok else "FAIL ufo-shot-down",
		"  %d shots, bonus %d (score +%d beyond the blocks), banner %s, back on the ground %s, landed %s"
		% [shots, g.ufo_bonus, bonus_paid, banner, g.lift == 0.0, g.soldier.landed == landed0 + 1])
	# Not shot down: after UFO_TIME it gets bored and flies off: no points, no penalty, he's back on the ground
	g.clear_threats()
	await wait(0.4)
	var s5: int = g.score
	var hp5: int = g.hp
	g.start_ufo()
	waited = 0.0
	var beam_at := -1.0
	var gone_at := -1.0
	while waited < 16.0:
		g.clear_threats()
		if beam_at < 0.0 and g.ufo.holding():
			beam_at = waited
		if beam_at >= 0.0 and gone_at < 0.0 and not g.ufo.holding():
			gone_at = waited
		if gone_at >= 0.0 and not g.ufo.active and g.lift == 0.0:
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	var beam_len := gone_at - beam_at
	var bored_ok: bool = absf(beam_len - T.UFO_TIME) < 0.4 and g.score == s5 and g.hp == hp5 and g.lift == 0.0 \
		and not g.ufo.active
	print("PASS ufo-bored" if bored_ok else "FAIL ufo-bored",
		"  beam on %.1f s (want %.0f), score +%d, hp %d -> %d, grounded %s, gone %s"
		% [beam_len, T.UFO_TIME, g.score - s5, hp5, g.hp, g.lift == 0.0, not g.ufo.active])
	# A still finger (or resting mouse) while he rises: the shield keeps pointing at it from where he is now, turning
	# smoothly as he goes up (no jump when it next moves), and the same as he drops back down (D-131)
	g.clear_threats()
	var finger := c + Vector2(-150, -100)
	hover(finger)
	await get_tree().process_frame
	var aim0: float = g.aim_target
	var worst := 0.0
	var prev_aim: float = g.aim_target
	var top_ok := false
	g.start_ufo()
	waited = 0.0
	while waited < 5.0:
		g.clear_threats()
		await get_tree().process_frame
		waited += get_process_delta_time()
		worst = maxf(worst, absf(g.aim_target - prev_aim))
		prev_aim = g.aim_target
		if g.lift >= T.UFO_LIFT - 0.5:
			top_ok = absf(g.aim_target - g._aim_for(finger)) < 0.0001
			break
	var at_top: float = g.aim_target
	g.ufo.leave()
	waited = 0.0
	while (g.lift > 0.0 or g.ufo.active) and waited < 6.0:
		g.clear_threats()
		await get_tree().process_frame
		waited += get_process_delta_time()
		worst = maxf(worst, absf(g.aim_target - prev_aim))
		prev_aim = g.aim_target
	var back_ok: bool = absf(g.aim_target - aim0) < 0.0001
	var still_ok := top_ok and back_ok and absf(at_top - aim0) > deg_to_rad(10.0) and worst < deg_to_rad(10.0)
	print("PASS ufo-still-finger" if still_ok else "FAIL ufo-still-finger",
		"  aim %.0f deg on the ground, %.0f deg lifted (follows the finger %s), back to it %s, biggest step a frame %.1f deg"
		% [rad_to_deg(aim0), rad_to_deg(at_top), top_ok, back_ok, rad_to_deg(worst)])
	g.aim_at(c + Vector2(0, -300))
	# Falling while lifted: CONTINUE puts him back on the ground, the UFO gone
	g.clear_threats()
	g.start_ufo()
	waited = 0.0
	while g.lift < 100.0 and waited < 5.0:
		g.clear_threats()
		await get_tree().process_frame
		waited += get_process_delta_time()
	var was_up: float = g.lift
	var continued_was: bool = g.continued
	g.continued = false
	g.hp = 1
	g.take_hit()
	await wait(1.6)
	main._on_continue()
	await wait(0.3)
	var feet_y: float = g.soldier.body.position.y
	var ground_y: float = (c.y + T.SHIELD_CENTER_UP)
	var cont_ok: bool = was_up >= 100.0 and g.running and g.lift == 0.0 and absf(feet_y - ground_y) < 0.5 \
		and (g.shield_center() as Vector2).distance_to(c) < 0.5 and not g.ufo.holding()
	print("PASS ufo-continue" if cont_ok else "FAIL ufo-continue",
		"  lifted %.0f px when he fell; after CONTINUE: running %s, lift %.0f, feet at %.0f (ground %.0f), UFO holding %s"
		% [was_up, g.running, g.lift, feet_y, ground_y, g.ufo.holding()])
	g.continued = continued_was
	waited = 0.0
	while g.ufo.active and waited < 5.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.invuln = 0.0


## D-139: the freeze recorder. A mouse that goes quiet for 0.8 s and turns up 200 px away is written down as
## BROWSER/MOUSE (native: no browser numbers to tell otherwise); mouse moves eaten by a Control for 0.6 s+ as GAME UI
## ATE MOUSE, naming the Control; F3 shows the panel. Earlier sections hover the test mouse about with gaps, so the
## record is cleared first; then a quiet second of play must record nothing.
func freeze_recorder(g: Node) -> void:
	var c: Vector2 = g.shield_center()
	g.auto_spawn = false
	g.clear_threats()
	g.hp = 3
	g.freeze.clear()
	var a := c + Vector2(-120, -300)
	hover(a)
	await wait(1.0)
	var quiet: bool = g.freeze.incidents.is_empty()
	hover(a + Vector2(30, 0))  # a small move after a pause: not a freeze
	await wait(0.8)
	hover(a + Vector2(230, 0))
	await get_tree().process_frame
	var inc: Array = g.freeze.incidents
	var e1: Dictionary = inc[-1] if inc.size() == 1 else {}
	var jump_ok: bool = e1.get("type", "") == "BROWSER/MOUSE" and absi(int(e1.get("jump", 0)) - 200) <= 2 \
		and int(e1.get("ms", 0)) >= 700
	# A Control (mouse filter STOP) over the game for 0.7 s while the mouse keeps moving
	var layer := CanvasLayer.new()
	layer.layer = 50
	var blocker := Control.new()
	blocker.name = "FreezeTestBlocker"
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(blocker)
	get_tree().root.add_child(layer)
	await get_tree().process_frame
	var t := 0.0
	var x := 0.0
	while t < 0.75:
		x += 3.0
		hover(a + Vector2(x, 0))
		await get_tree().process_frame
		t += get_process_delta_time()
	layer.queue_free()
	await get_tree().process_frame
	hover(a + Vector2(x + 3.0, 0))
	await get_tree().process_frame
	var e2: Dictionary = g.freeze.incidents[-1] if g.freeze.incidents.size() == 2 else {}
	var ui_ok: bool = e2.get("type", "") == "GAME UI ATE MOUSE" and str(e2.get("ui", "")).begins_with("FreezeTestBlocker") \
		and int(e2.get("ms", 0)) >= 500
	# F3 shows the panel (and the line format)
	var was: bool = g.show_fps
	await hold_key(KEY_F3, 0.05)
	var on: bool = g.show_fps != was
	await wait(0.2)
	await shot("6y_freeze_panel")
	var rows: PackedStringArray = g.freeze.lines()
	await hold_key(KEY_F3, 0.05)
	var kept: int = (Save.get_val("diag", "freezes", []) as Array).size()  # (read now: it's the live list)
	# A "Godot missed the mouse" spell that was being written down ends with the next move however small (on the web
	# the browser's numbers open it; here it's opened by hand): it lasted until then
	var b := a + Vector2(-60, 40)
	hover(b)
	await wait(0.6)
	g.freeze._open = g.freeze._add("GODOT MISSED MOUSE", g.wave, 0.0, 0.5, 0.0, "")
	hover(b + Vector2(10, 0))
	await get_tree().process_frame
	var e3: Dictionary = g.freeze.incidents[-1]
	var missed_ok: bool = g.freeze._open.is_empty() and e3.get("type", "") == "GODOT MISSED MOUSE" \
		and int(e3.get("ms", 0)) >= 550 and int(e3.get("jump", 0)) == 10
	var ok: bool = quiet and jump_ok and ui_ok and on and g.show_fps == was and kept == 2 \
		and rows[0].begins_with("W%d " % g.wave) and rows[1].begins_with("      under FreezeTestBlocker") and missed_ok
	print("PASS freeze-recorder" if ok else "FAIL freeze-recorder",
		"  quiet second: none %s; gap + 200 px jump: %s; Control eating moves: %s; F3 panel %s; kept %d: %s; "
		% [quiet, str(e1), str(e2), on, kept, " | ".join(rows)], "missed spell closed by a 10 px move: %s"
		% str(e3))
	g.freeze.clear()
	g.aim_at(c + Vector2(0, -300))


## The song playing now (its resource path), "" if none
func music_now() -> String:
	var p: AudioStreamPlayer = Audio._music
	return p.stream.resource_path if p.stream != null and p.playing else ""


## One frame of a player with no reaction time (like the bot's "perfect"): the finger heads, at 30 rad/s, for where the
## soonest arrival will land (a laser: its emitter), by the game's own prediction; the shield's smoothing does the rest.
func instant_player(g: Node, dt: float) -> void:
	var best := INF
	var ang := NAN
	for t: Dictionary in g.threats:
		var w: Array = g._predict(t)
		if w.is_empty() or w.size() > 3 or float(w[0]) >= best:
			continue
		best = float(w[0])
		ang = float(w[2])
		if ang > PI / 2.0:
			ang -= TAU
	if not is_nan(ang):
		g.aim_target = move_toward(g.aim_target, ang, 30.0 * minf(dt, 1.0 / 30.0))
		g._dragged = true


## One frame of a scripted boss-fight player: a laser about to fire comes first, otherwise the nearest shot coming in.
func boss_bot(g: Node) -> void:
	for t: Dictionary in g.threats:
		if t["kind"] == "laser" and t["state"] == "in" and float(t["tele"]) - float(t["age"]) < 0.35:
			g.aim_at(t["emitter"])
			return
	var best: Dictionary = {}
	var c: Vector2 = g.shield_center()
	for t: Dictionary in g.threats:
		if t["state"] != "in" or t["kind"] == "crate" or t["kind"] == "laser" or t["kind"] == "burst":
			continue
		if best.is_empty() or t["pos"].distance_to(c) < best["pos"].distance_to(c):
			best = t
	if not best.is_empty():
		g.aim_at(best["pos"])


## The nearest still-incoming threat (any kind but a friendly drop), or {} if none
func nearest_in(g: Node) -> Dictionary:
	var best: Dictionary = {}
	var c: Vector2 = g.shield_center()
	for t: Dictionary in g.threats:
		if t["state"] == "in" and t["kind"] != "crate" \
				and (best.is_empty() or t["pos"].distance_to(c) < best["pos"].distance_to(c)):
			best = t
	return best


## A missile's speed right now, in px per (unslowed) game second: launched far off, watched for 0.3 s, removed.
func missile_speed(g: Node) -> float:
	var m: Dictionary = g.spawn("missile", deg_to_rad(-60.0), 800.0)
	var p0: Vector2 = m["pos"]
	var secs: float = await game_wait(0.3)
	var v: float = p0.distance_to(m["pos"]) / secs
	g.threats.erase(m)
	return v


## How far apart (degrees) a set of blocks were on the shield ring (any count)
func fan_spread2(angs: Array[float]) -> float:
	var out := 0.0
	for a in angs:
		for b in angs:
			out = maxf(out, rad_to_deg(absf(angle_difference(a, b))))
	return out if angs.size() >= 2 else 999.0


## Swing the shield by finger from flat left to flat right (a touch down by the ground at the right edge) and see how
## far it turned in about 0.1 s of game time. Returns [radians turned, game seconds it had].
func touch_swing(g: Node) -> Array:
	var c: Vector2 = g.shield_center()
	var view: Rect2 = g.get_viewport().get_visible_rect()
	g.aim_at(c + Vector2(-300, 0))
	var a0: float = g.aim
	var at := Vector2(view.end.x - 10.0, c.y + 60.0)
	touch(at, true)
	var secs: float = await game_wait(0.1)
	var turned: float = absf(g.aim - a0)
	touch(at, false)
	return [turned, secs]


## Pointer aim (D-131), through real input events: a hovering mouse or trackpad (as on the web) and a finger.
## The playtests: a trackpad resting in the grass (going lower flipped the shield back up; the sides needed the screen
## edges) and a phone finger resting on the soldier (a dead zone ignored it; "should be playable within a 2 cm area").
## Now: nothing jumps on the way down or across, going lower changes nothing, AIM_REACH (~1 cm) beside him is flat,
## the spawn band is 80% of the way there, straight below him is straight up, a finger aims like the mouse, and on the
## shield's own ring it points exactly at the pointer.
func pointer_aim(g: Node) -> void:
	g.clear_threats()
	var c: Vector2 = g.shield_center()
	var view: Rect2 = g.get_viewport().get_visible_rect()
	var grass_y := view.end.y - 40.0
	var on_him_y := c.y + 20.0  # a finger on his chest
	var reach: float = T.AIM_REACH
	# Above flat on the pointer's side, in degrees (aim is -PI..0 across the top: -PI = flat left)
	var lift := func(a: float) -> float: return rad_to_deg(minf(absf(a), absf(a + PI)))
	# The web plays by hovering: a mouse resting near straight up hasn't aimed yet; hovering the shield well to one
	# side has, so the onboarding hand can fade (a hover-only player used to keep the hand for the whole run)
	g._dragged = false
	hover(Vector2(c.x + 10.0, c.y - 300.0))
	var rest_ok: bool = not g._dragged
	hover(Vector2(c.x - 0.8 * reach, grass_y))
	var hover_ok: bool = g._dragged
	# The steepest the shield should turn per px of pointer (where the lift line is steepest), with 20% slack: a 4 px
	# step bigger than that is a jump
	var steep: float = (T.AIM_LIFT * T.AIM_LIFT + reach * reach) / (T.AIM_LIFT * reach * reach)
	var worst_step := 0.0  # the biggest change between two pointer samples 4 px apart
	var below_drift := 0.0  # how much the aim moved once the pointer was lower than his shoulders
	for dx: float in [-200.0, -reach, -0.6 * reach, -0.2 * reach, 0.2 * reach, 0.6 * reach, reach, 200.0]:
		var prev := NAN
		var low_aim := NAN
		var y := c.y - 240.0
		while y <= grass_y:  # down from well above him into the grass
			hover(Vector2(c.x + dx, y))
			var a: float = g.aim_target
			if not is_nan(prev):
				worst_step = maxf(worst_step, absf(a - prev))
			if y > c.y:
				if is_nan(low_aim):
					low_aim = a
				below_drift = maxf(below_drift, absf(a - low_aim))
			prev = a
			y += 4.0
	var sideways_ok := true  # left to right across him, on him and in the grass: always turning right, never back
	for row_y: float in [on_him_y, grass_y]:
		var prev := NAN
		var x := c.x - 200.0
		while x <= c.x + 200.0:
			hover(Vector2(x, row_y))
			var a: float = g.aim_target
			if not is_nan(prev):
				worst_step = maxf(worst_step, absf(a - prev))
				sideways_ok = sideways_ok and a >= prev - 0.0001
			prev = a
			x += 4.0
	hover(Vector2(c.x - reach, grass_y))
	var flat_l: float = lift.call(g.aim_target)
	var left_side: bool = g.aim_target < -PI / 2.0
	hover(Vector2(c.x + reach, on_him_y))
	var flat_r: float = lift.call(g.aim_target)
	var right_side: bool = g.aim_target > -PI / 2.0
	hover(Vector2(c.x + 0.8 * reach, grass_y))
	var band: float = lift.call(g.aim_target)
	hover(Vector2(c.x, grass_y))
	var under: float = absf(rad_to_deg(g.aim_target + PI / 2.0))  # a flip to one side would read about 90
	var ring_err := 0.0  # pointer on the shield's ring: the shield should be right under it
	for deg: float in [5.0, 20.0, 45.0, 70.0, 90.0, 120.0, 160.0, 175.0]:
		var want := -deg_to_rad(deg)
		hover(c + Vector2.from_angle(want) * T.SHIELD_RADIUS)
		ring_err = maxf(ring_err, absf(rad_to_deg(g.aim_target - want)))
	touch(Vector2(c.x - 0.8 * reach, on_him_y), true)  # a finger beside him aims like the mouse there
	var finger: float = g.aim_target
	touch(Vector2(c.x - 0.8 * reach, on_him_y), false)
	hover(Vector2(c.x - 0.8 * reach, on_him_y))
	var finger_same := absf(finger - g.aim_target) < 0.0001
	await wait(0.3)  # let the shield settle, then show it
	await shot("6c_pointer_beside_him")
	var ok := worst_step < 4.0 * steep * 1.2 and below_drift < 0.0001 and sideways_ok and left_side and right_side \
		and flat_l < 1.0 and flat_r < 1.0 and band <= rad_to_deg(T.SPAWN_EDGE_ANGLE) and under <= 1.0 \
		and ring_err < 1.0 and finger_same and rest_ok and hover_ok
	print("PASS pointer-aim" if ok else "FAIL pointer-aim",
		"  biggest step %.1f deg, drift below his shoulders %.2f deg, never turns back %s, %d px beside him %.1f / %.1f"
		% [rad_to_deg(worst_step), rad_to_deg(below_drift), sideways_ok, roundi(reach), flat_l, flat_r],
		" deg above flat, 80%% of that %.0f, straight below %.1f off vertical, on the ring off by %.2f, finger = mouse %s"
		% [band, under, ring_err, finger_same], ", hover: resting not aimed %s, to one side aimed %s" % [rest_ok, hover_ok])
	g.aim_at(c + Vector2(0, -300))


## The web crosshair and the pause button (D-132). The crosshair is web-only, so switch it on here. Over the sky the
## system cursor is hidden and our cross drawn; over the pause button the normal pointer comes back (the button eats
## the mouse moves, so the cross used to freeze at its edge while the hidden cursor went on unseen); off it, the
## cross again. Pausing gives the pointer back too.
func crosshair_button(g: Node) -> void:
	var btns: Array[Node] = main.hud.find_children("*", "BaseButton", true, false)
	var pause_btn := btns[0] as Control if not btns.is_empty() else null
	if pause_btn == null:
		print("FAIL crosshair-button  no pause button found in the HUD")
		return
	g._reticle_on = true
	var c: Vector2 = g.shield_center()
	hover(c + Vector2(0, -400))
	await get_tree().process_frame
	await get_tree().process_frame
	var sky: bool = g._cursor_hidden and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN
	hover(pause_btn.get_global_rect().get_center())
	await get_tree().process_frame
	await get_tree().process_frame
	var over: bool = not g._cursor_hidden and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
	await shot("6c_pointer_on_pause")
	hover(c + Vector2(-60, -400))
	await get_tree().process_frame
	await get_tree().process_frame
	var back: bool = g._cursor_hidden
	var draws := [0]  # the cross must be wiped at once on pause (paused, the game loop doesn't redraw)
	var count := func() -> void: draws[0] += 1
	g.overlay.draw.connect(count)
	main.pause_game()
	await wait(0.2)
	g.overlay.draw.disconnect(count)
	var paused: bool = not g._cursor_hidden and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and draws[0] >= 1
	# RESUME is clicked in the middle of the screen: no cross at the old spot by the pause button; the pointer shows
	# until the mouse moves, then the cross is right where it moved to
	main.resume_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var resumed: bool = not g._cursor_hidden
	var moved_to := c + Vector2(40, -500)
	hover(moved_to)
	await get_tree().process_frame
	await get_tree().process_frame
	var follows: bool = g._cursor_hidden and (g._mouse_at as Vector2).distance_to(moved_to) < 0.5
	g._reticle_on = false
	g._cursor_hidden = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var ok := sky and over and back and paused and resumed and follows
	print("PASS crosshair-button" if ok else "FAIL crosshair-button",
		"  sky: cross %s, on pause button: pointer %s, off it: cross %s, paused: pointer + wiped %s" % [sky, over, back, paused],
		", resumed: pointer %s, then cross where the mouse moved %s" % [resumed, follows])


## A mouse or trackpad moving with no button held (it still aims: the web build plays by hovering)
func hover(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	get_viewport().push_input(ev, true)


## Wait about secs of game time and return how much passed. Timers and the wall clock can't be compared with a turn
## rate: a slow frame (a screenshot) is stepped at most 1/30 s by the game, so count the steps the same way.
func game_wait(secs: float) -> float:
	var t := 0.0
	while t < secs:
		await get_tree().process_frame
		t += minf(get_process_delta_time(), 1.0 / 30.0)
	return t


## The threat of this kind, still incoming, nearest the shield (or {} if none)
func nearest(g: Node, kind: String) -> Dictionary:
	var best: Dictionary = {}
	var c: Vector2 = g.shield_center()
	for t: Dictionary in g.threats:
		if t["kind"] == kind and t["state"] == "in" \
				and (best.is_empty() or t["pos"].distance_to(c) < best["pos"].distance_to(c)):
			best = t
	return best


## How far apart (degrees) a fan's blocks were on the shield ring
func fan_spread(angs: Array[float]) -> float:
	var out := 0.0
	for a in angs:
		for b in angs:
			out = maxf(out, rad_to_deg(absf(angle_difference(a, b))))
	return out if angs.size() == 3 else 999.0


## A finger touching down (or lifting) at pos, in game coordinates, through the real input path
func touch(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = pressed
	ev.position = pos
	get_viewport().push_input(ev, true)


func drag(pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = pos
	get_viewport().push_input(ev, true)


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
