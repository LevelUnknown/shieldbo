extends Node
## Leaderboard smoke test. Works with or without a server (Config.API_BASE): offline checks run when it is "", and
## with a server set it accepts either a live answer or "unreachable" (e.g. a sandbox without network). Drives the real app: the title with
## its Leaderboard button, the board offline, New name re-rolling offline, the board filled with sample rows (you at
## #7, then you at #57 below the top 10), Esc and the Android back button closing it, and the game over card's
## "WORLD RANK" line (hidden offline, fading in when a rank arrives). Prints PASS / FAIL lines and saves screenshots.
## Test only (not part of the game).
## Run: godot --path . res://game/tests/board_test.tscn ++ --shots=/some/folder

var main: Node
var out := ProjectSettings.globalize_path("user://shots_lb/")
var fails := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			out = a.trim_prefix("--shots=").trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(out)
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await wait(4.0)  # splash + loading
	var lb: Node = Services.leaderboard
	check("leaderboard module on", lb != null)
	var online := Config.API_BASE != ""
	print("server: ", Config.API_BASE if online else "(none yet)")
	await shot("lb_1_title")
	var lb_btn: Button = find_button(main.title, "Leaderboard")
	# Shown only with a server or in a debug build (this test runs a debug build, so it must be there)
	check("Leaderboard button only with a server or in debug", (lb_btn != null) == (Config.API_BASE != "" or OS.is_debug_build()))
	if lb_btn:
		var r := lb_btn.get_global_rect()
		var vis := get_viewport().get_visible_rect()
		check("Leaderboard button fits the screen", vis.encloses(r), str(r))
		for t in ["Leaderboard", "Settings", "How to play", "Credits"]:
			var b := find_button(main.title, t)
			check("title button %s is 90 tall" % t, b != null and b.size.y >= 90.0, str(b.size) if b else "missing")

	# ---- the board, offline: opened by the title's button (the real wiring through main.gd)
	lb_btn.pressed.emit()
	await wait(0.5)
	var board = main.board
	check("board opens from the title", board.visible)
	if online:
		await wait(6.0)  # give the server time to answer
		var st: String = board._status.text
		var live: bool = st == "" or st.begins_with("No scores yet")
		check("board answers or says unavailable", live or st == "Leaderboard not available yet", ("live" if live else "unreachable") + " '" + st + "'")
	else:
		check("offline status", board._status.text == "Leaderboard not available yet", board._status.text)
	check("shows your soldier name", board._name.text == lb.player and lb.player != "", board._name.text)
	check("name uses the soldier words", soldier_name(lb.player), lb.player)
	check("New name is a big touch target", board._rename.size.x >= 190.0 and board._rename.size.y >= 90.0, str(board._rename.size))
	await shot("lb_2_board_offline")
	var old_name: String = lb.player
	board._rename.pressed.emit()
	await wait(8.5 if online else 0.3)
	var renamed: bool = lb.player != old_name and board._name.text == lb.player and soldier_name(lb.player)
	if online:
		# Reachable server: a new reserved name. Unreachable: the old name stays and the button offers "Try again"
		var kept: bool = lb.player == old_name and board._rename.text == "Try again" and not board._rename.disabled
		check("New name renames or offers Try again", renamed or kept, old_name + " -> " + lb.player + " (" + board._rename.text + ")")
	else:
		check("New name re-rolls offline", renamed, old_name + " -> " + lb.player)
		check("New name button comes back", not board._rename.disabled and board._rename.text == "New name", board._rename.text)

	# ---- sample data: you at #7 (highlighted), then you at #57 (your rank under the list)
	var rows := sample_rows(lb.player, 7)
	board.show_rows(rows, 7)
	await wait(0.3)
	await shot("board_sample")
	var mine: StyleBoxFlat = board._rows[6].get_theme_stylebox("panel")
	check("your row (#7) in the accent", mine.bg_color == Config.color("accent"))
	check("only your row highlighted", board._rows[5].get_theme_stylebox("panel") != mine)
	check("status cleared with rows", board._status.text == "")
	check("no rank line when you're in the top 10", board._me.text == "")
	board.show_rows(sample_rows("Major Cobra 3", 0), 57, 1840)
	await wait(0.3)
	await shot("lb_4_board_rank57")
	check("your rank under the list", board._me.text.contains("#57"), board._me.text)
	board.show_rows([], 0)
	await wait(0.2)
	await shot("lb_5_board_empty")
	check("empty board", board._status.text.begins_with("No scores yet"), board._status.text)

	# ---- closing: Esc, then the Android back button (must close the board, not quit the app)
	await key(KEY_ESCAPE)
	check("Esc closes the board", not board.visible)
	board.open()
	await wait(0.4)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await wait(0.2)
	check("back button closes the board", not board.visible and Game.state == Game.State.TITLE)

	# ---- game over card: no rank line offline; a rank fades in when the post answers
	var result := {"score": 1840, "stats": {"Blocked": 46, "Wave": 4, "Best streak": 12}}
	main.gameover.open(result, false)
	await wait(1.6)
	check("no rank line offline", not main.gameover._rank.visible)
	main.gameover.close()
	await wait(0.2)
	lb.posting = true  # as if Services had just posted the score to a server
	lb.post_rank = 0
	main.gameover.open(result, false)
	await wait(0.3)
	var gap: bool = main.gameover._rank.visible and main.gameover._rank.modulate.a == 0.0
	# A late answer for an older post: counts as your rank, but must not end this card's wait
	var old_seq: int = lb._post_seq
	lb._post_seq += 1
	lb._posted(old_seq, {"rank": 99, "score": 900})
	await wait(0.1)
	check("older post's answer doesn't reach the card", lb.posting and lb.my_rank == 99 and main.gameover._rank.text == "",
		"posting %s my_rank %d text '%s'" % [lb.posting, lb.my_rank, main.gameover._rank.text])
	lb._posted(lb._post_seq, {"rank": 57, "score": 1840})
	await wait(1.4)
	await shot("lb_6_gameover_rank")
	check("rank line waits, then shows", gap and main.gameover._rank.text == "WORLD RANK  #57", main.gameover._rank.text)
	main.gameover.close()
	await wait(0.2)
	lb.posting = true
	main.gameover.open(result, false)
	await wait(0.3)
	lb._posted(lb._post_seq, {})  # the post failed: the line goes away
	await wait(0.1)
	check("failed post hides the line", not main.gameover._rank.visible)
	main.gameover.close()
	main.go_title()
	await wait(0.5)
	print("board test done: ", "ALL PASS" if fails == 0 else "%d FAIL" % fails)
	get_tree().quit()


func check(what: String, ok: bool, detail: String = "") -> void:
	if not ok:
		fails += 1
	print("PASS " if ok else "FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


func soldier_name(n: String) -> bool:
	var parts := n.split(" ")
	if parts.size() != 3 or not parts[2].is_valid_int():
		return false
	for set in Services.leaderboard.NAMES:
		if (set[0] as Array).has(parts[0]) and (set[1] as Array).has(parts[1]):
			return true
	return false


func sample_rows(me_name: String, me_rank: int) -> Array:
	var names := ["Commando Thunder 77", "Iron Rhino 12", "Silent Panther 99", "Sergeant Viper 4", "Lucky Otter 23",
		"Captain Falcon 61", "", "Brave Eagle 8", "Rookie Bolt 45", "Mighty Bulldog 30"]
	var rows := []
	var score := 48210
	for i in 10:
		rows.append({"rank": i + 1, "name": me_name if i + 1 == me_rank else (names[i] if names[i] != "" else "Rapid Moose 16"), "score": score})
		score = int(score * 0.83)
	return rows


func find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := find_button(c, text)
		if b:
			return b
	return null


func key(k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	Input.parse_input_event(ev)
	await wait(0.05)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.1)


func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + n + ".png")
