extends "res://game/parts/08_draw_fx.gd"
## ============================================================================================================
## SHIELDBO: one soldier on a jungle ridge, one energy shield. Drag to turn the shield and block what flies in:
## missiles, accelerating rockets, telegraphed lasers, weaving Tesla bolts, then (D-114) bouncing grenades,
## machine-gun bursts and homing missiles that sneak round the shield, then (D-121) arrow volleys, attack dogs and
## ninja cats, and the heavy wave: cannon balls, snowballs (they freeze the shield, never hurt), rockfalls and fire
## arrows, and (D-124) paper planes, boomerangs, bowling balls, coconut monkeys, water balloons, bee swarms, lightning
## clouds and custard pies (they blind, never hurt). After every 5th wave a boss fight (D-125, game/boss.gd); from
## wave 6 power-ups (D-126, game/powerups.gd) fall in the supply crate's slot. Blocked missiles and rockets go awry
## and blow up in mid-air (D-134), setting off threats near them (D-135); on waves 8, 13, 18... a UFO lifts him in a
## tractor beam (D-136, game/ufo.gd). A clean block sends the threat back and scores; three hits and the soldier is down. Supply crates
## (D-115) parachute in to heal him: don't block those. Animals are never hurt (D-122): they bounce off, run away
## or vanish in smoke.
##
## The contract with main.gd (keep these and the rest just works):
##   signal score_changed(score)   -> the HUD shows it
##   signal finished(result)       -> the game over card: {"score", "stats", "can_continue"}
##   func start()                  -> a new game (a restart makes a fresh copy of this scene)
##   func continue_game()          -> after "Continue" on the game over card
## The shell plays game_over / new_best / pause; this script only plays score (block), miss (hit), click (wave).
##
## Scene shape (built in code):  Gameplay
##                                 ├─ world    (shakes on a hit; input is read on the root so aim never jitters)
##                                 │   ├─ ufo     (the UFO event, D-136: behind him, its beam too)
##                                 │   ├─ soldier (ground + soldier, drawn once)
##                                 │   ├─ shield  (drawn once, turned by rotation)
##                                 │   └─ fx      (threats, beams, sparks: redrawn every frame, at most ~15)
##                                 └─ overlay  (HP pips, the onboarding hand, the wave banner: never shakes)
##
## The code is one object split into a chain of scripts (D-140): each part `extends` the one below it, so
## everything above shares every variable and function below. A part only calls down (Godot checks it when it
## compiles); tools/split_check.py proves the split was cut and paste. Bottom to top:
##   game/parts/01_state.gd         signals, preloads, every variable, small helpers, little effects
##   game/parts/02_spawn.gd         spawn(): making each kind, emitters on the walls, the shots they fire
##   game/parts/03_spacing.gd       arrival spacing (D-128): spawn_spaced, holding fire, predicting landings
##   game/parts/04_combat.gd        blocks, deflects, explosions, hits, crates, power-ups, shared moves
##   game/parts/05_kinds.gd         _update_<kind> for every threat
##   game/parts/06_waves.gd         the threat loop, waves, the drop slot, boss fights, the UFO
##   game/parts/07_draw_threats.gd  threat shapes and their draws
##   game/parts/08_draw_fx.gd       _draw_fx, round A draws, the overlay (HP, crosshair, hand, banner)
##   game/gameplay.gd (this)        _ready, layout, the contract, test hooks (D-108), input, _process
## New code goes in the lowest part that has everything it calls.
## ============================================================================================================

func _ready() -> void:
	# main.gd is PROCESS_MODE_ALWAYS (so Esc works while paused) and we'd inherit it: opt back in to pausing
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		show_fps = bool(JavaScriptBridge.eval("new URLSearchParams(window.location.search).has('fps')", true))
	add_child(world)
	world.add_child(ufo)  # first: its tractor beam shines behind the soldier and his shield, not over them
	world.add_child(soldier)
	world.add_child(shield)
	world.add_child(boss)
	world.add_child(fx)
	add_child(overlay)
	boss.spawner = spawn
	boss.clear_check = _boss_clear
	boss.rng = rng  # one random stream for the whole run: reproducible from a seed
	boss.defeated.connect(_on_boss_defeated)
	boss.escaped.connect(_on_boss_escaped)
	power.shield = shield
	ufo.smoke = _add_smoke
	ufo.boom = _explode
	ufo.downed.connect(_on_ufo_downed)
	ufo.bored.connect(_on_ufo_bored)
	for k: String in Config.COLORS:
		_col[k] = Config.color(k)
	_font = UI.font(true)
	if _font == null:
		_font = ThemeDB.fallback_font
	fx.draw.connect(_draw_fx)
	overlay.draw.connect(_draw_overlay)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	# stretch "expand": the visible area can be wider or taller than 720x1280, so place everything from it
	_rect = get_viewport().get_visible_rect()
	var ground_y := _rect.end.y - T.GROUND_H
	_base_center = Vector2(_rect.get_center().x, ground_y - T.SHIELD_CENTER_UP)
	_center = _base_center - Vector2(0, lift)  # (a UFO's beam may be holding him up)
	_safe_top = UI.safe_top()
	soldier.layout(_rect, ground_y)
	shield.position = _center
	boss.layout(_rect, _base_center, _rect.position.y + _safe_top + T.EMITTER_TOP_CLEAR)
	ufo.layout(_rect, _base_center, ground_y)
	_build_pips()


# ---------------------------------------------------------------- the contract
func start() -> void:
	freeze.reset()
	rng.randomize()
	_crate_in = -1.0  # drawn when crates start (wave 3), not now: a test may seed rng first, and then a run replays
	running = true


func continue_game() -> void:
	freeze.reset()
	continued = true
	hp = 1
	clear_threats()
	soldier.reset()
	shield.modulate = Color.WHITE
	invuln = T.CONTINUE_GRACE
	frozen = 0.0
	splat = 0.0
	cream = 0.0
	power.clear()
	boss.hold(T.CONTINUE_GRACE)  # a boss fight resumes where it was, after the same grace (its held attack dropped)
	_boss_music(boss.active and boss.act != "explode" and boss.act != "leave")  # whichever music fits now
	ufo.leave()  # a UFO that was holding him goes, and he's back on the ground (D-136)
	_set_lift(0.0)
	_lift_v = 0.0
	_pending_kind = ""  # nothing from before the fall still waiting to come in
	_spawn_hold = 0.0
	_landed.clear()
	# The grace must hold every spawn path, not just the normal mix: an intro or a crate would otherwise drop in at
	# once. From wave 2 the wave break does that (onboarding has no break, so it waits on _spawn_in instead). A kind
	# that hadn't made its solo entrance yet (_intro) still gets it, after the grace.
	_spawn_in = T.CONTINUE_GRACE if wave == 1 else 0.0
	_break_left = maxf(_break_left, T.CONTINUE_GRACE)
	_intro_alone = false
	running = true


# ---------------------------------------------------------------- test hooks (D-108)
func shield_center() -> Vector2:
	return _center


func aim_at(pos: Vector2) -> void:
	# Point the shield at pos right now, skipping the smoothing (the test needs it exact)
	aim_target = _clamp_aim((pos - _center).angle())
	aim = aim_target
	shield.rotation = aim
	_dragged = true
	_pointer = Vector2.INF


func clear_threats() -> void:
	threats.clear()
	_landed.clear()
	_arr_ok = false


# ---------------------------------------------------------------- input
## Every real mouse move, before the GUI sees it: only for the freeze recorder (D-139). It never aims.
func _input(e: InputEvent) -> void:
	if running and e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION:
		freeze.saw_input((e as InputEventMouseMotion).position, wave, _clock)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_F3:
		show_fps = not show_fps  # frame-rate readout and the freeze recorder's panel on/off
		return
	if not running:
		return
	if e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION:
		freeze.saw_unhandled((e as InputEventMouseMotion).position)
	# Touch and mouse both just set where the finger is. Touch also arrives as an emulated mouse event, which is
	# harmless: setting the same target twice changes nothing.
	var at := Vector2.INF
	var real := true  # a press or drag, not a hovering mouse
	if e is InputEventScreenTouch:
		_mouse_seen = false  # a finger: no crosshair
		var st := e as InputEventScreenTouch
		if st.pressed and _touch == -1:
			_touch = st.index
			at = st.position
		elif not st.pressed and st.index == _touch:
			_touch = -1
			_pointer = Vector2.INF  # lifted: the shield stays where it was
	elif e is InputEventScreenDrag:
		if (e as InputEventScreenDrag).index == _touch:
			at = e.position
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		at = e.position
	elif e is InputEventMouseMotion:
		at = e.position
		real = (e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0
		if e.device != InputEvent.DEVICE_ID_EMULATION:  # a real mouse, not a finger's copy
			_mouse_seen = true
			_mouse_at = get_canvas_transform().affine_inverse() * e.position
	if at == Vector2.INF:
		return
	at = get_canvas_transform().affine_inverse() * at
	_pointer = at
	aim_target = _aim_for(at)
	# A press or drag has aimed; so has a mouse or trackpad hovering the shield well off straight up (the web plays by
	# hovering, and the onboarding hand must fade for those players too, not just resting where the cursor came in)
	if real or (_mouse_seen and absf(aim_target + PI / 2.0) > T.HOVER_AIMED):
		_dragged = true


func _keyboard_aim(dt: float) -> void:
	# Keys are polled each frame so a held key turns the shield smoothly (key-repeat events would stutter).
	# Physical keys: WASD stays in the same place on AZERTY and other layouts. Left/A turns toward flat-left,
	# Right/D toward flat-right, Up/W points straight up.
	var dir := 0.0
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		dir -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		dir += 1.0
	if dir != 0.0:
		# Turn from where the shield really is if it is still catching up with a mouse swing, so a key press never
		# makes it jump; while a key is held the shield trails by about speed / sharpness, so allow twice that.
		var from := aim_target if absf(aim_target - aim) < 2.0 * T.KEY_TURN_SPEED / T.AIM_SHARPNESS else aim
		# Keys stop at the spawn band: nothing ever comes from flatter than that, so going further only costs time
		aim_target = clampf(from + dir * T.KEY_TURN_SPEED * dt, -PI + T.SPAWN_EDGE_ANGLE, -T.SPAWN_EDGE_ANGLE)
		_dragged = true
		_pointer = Vector2.INF  # keys aim now: a lift won't re-aim from an old pointer
	elif Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		aim_target = -PI / 2.0
		_dragged = true
		_pointer = Vector2.INF


func _show_crosshair(on: bool) -> void:
	if not _reticle_on or on == _cursor_hidden:
		return
	_cursor_hidden = on
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if on else Input.MOUSE_MODE_VISIBLE
	overlay.queue_redraw()  # now, not next frame: paused, the loop won't redraw and a stale cross would stay drawn


func _notification(what: int) -> void:
	# In a browser, switching tab or clicking outside the game loses the key-up, so a held arrow would stay "down"
	# and pin the shield to one side. Release the aiming keys whenever the window loses focus.
	# The finger's lift can be lost the same way (or eaten by the pause screen): forget it, or the first tap after an
	# auto-pause would be ignored as a "second finger".
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch = -1
	# The system cursor comes back on the pause menu, the game over card, when leaving the game or the canvas
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED or what == NOTIFICATION_WM_MOUSE_EXIT \
			or what == NOTIFICATION_WM_MOUSE_ENTER or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		freeze.reset()  # a gap in the mouse's moves is expected here: not a freeze
		if show_fps:
			overlay.queue_redraw()  # (paused: the panel lists all of them)
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_seen = false  # the cross comes back with the next mouse move over the game, where the mouse really is
		_show_crosshair(false)
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for k: Key in AIM_KEYS:
			if Input.is_physical_key_pressed(k):
				var up := InputEventKey.new()
				up.physical_keycode = k
				up.keycode = k
				up.pressed = false
				Input.parse_input_event(up)


# ---------------------------------------------------------------- the loop
func _process(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)  # a hitch never teleports a missile through the shield
	_clock += delta
	if _reticle_on:
		# Over the pause button (any HUD button) the normal pointer comes back (D-132): the button eats the mouse moves,
		# so our crosshair would freeze at its edge while the real cursor, hidden, went on to the button unseen. Whenever
		# the cross goes away we forget the mouse: it comes back with the next move that reaches the game, which also
		# says where it is (never at a stale spot, e.g. after RESUME or CONTINUE clicked somewhere else).
		if not running or get_viewport().gui_get_hovered_control() != null:
			_mouse_seen = false
		_show_crosshair(running and _mouse_seen)
	if running and not _mobile:
		freeze.tick(delta, wave, _clock, get_viewport().gui_get_hovered_control())
	if show_fps:
		_fps_log_t += delta
		if _fps_log_t >= 1.0:
			_fps_log_t = 0.0
			print("fps %d" % Engine.get_frames_per_second())  # also in the browser console, to compare machines
	if running:
		_keyboard_aim(dt)
	# Plain lerp, not lerp_angle: the allowed range is wider than PI, and lerp_angle would take the "short way"
	# round through the ground when swinging from far left to far right.
	var next := lerpf(aim, aim_target, 1.0 - exp(-T.AIM_SHARPNESS * dt))
	if frozen > 0.0:
		# A frozen shield (snowball) turns at most FROZEN_TURN rad/s, whether a finger or a key is turning it
		next = aim + clampf(next - aim, -T.FROZEN_TURN * dt, T.FROZEN_TURN * dt)
	aim = next
	shield.rotation = aim
	_age_effects(dt)
	if running:
		frozen = maxf(0.0, frozen - dt)
		splat = maxf(0.0, splat - dt)
		cream = maxf(0.0, cream - dt)
		power.update(dt)
		# Slow motion (D-126) slows every threat, spawn and the boss; the soldier, his shield and the effects run on
		var tdt := dt * power.time_scale()
		_gclock += tdt
		_arr_ok = false  # everything has moved: arrivals are worked out again (once) this frame
		boss.update(tdt, dt)
		if boss.active and boss.act == "done":
			boss.active = false
			_boss_music(false)  # (already back on the game music since the win or the escape: this is a safety net)
			_next_wave()  # beaten or gone: on to the wave after the boss
		ufo.update(tdt)
		_update_lift(dt)
		_update_waves(tdt)
		_update_threats(tdt)
		if _reward_due:
			_reward_due = false
			if running:  # (no parachute over the game over card if he fell in the same frame)
				_reward_drop()
		if invuln > 0.0:
			invuln -= dt
			# Blink at 12 Hz while nothing can hurt him
			soldier.body.visible = invuln <= 0.0 or int(invuln * 24.0) % 2 == 0
	else:
		ufo.update(dt)  # one leaving when he fell flies on off under the game over card...
		_update_lift(dt)  # ...and he drops to the ground
	fx.queue_redraw()
	overlay.queue_redraw()
