extends Node
## Smoke test: drives the real app through every screen (splash, loading, title, settings, how to play, a game,
## pause, game over, continue, title) and saves a screenshot of each. Prints what it saw; any SCRIPT ERROR = fail.
## Run: godot --path . res://tests/flow_test.tscn   (screenshots in user://shots/, or ++ --shots=C:/some/folder)
## When the gameplay is replaced, update the middle part (the taps) to suit the new game.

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
	main.start_game()
	await wait(2.2)
	var g = main.gameplay
	for i in 3:
		if not g.stars.is_empty():
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = true
			ev.position = g.stars[0]["pos"]
			Input.parse_input_event(ev)
		await wait(0.4)
	await shot("6_playing")
	print("score after taps: ", g.score, " state ", Game.state)
	main.pause_game()
	await wait(0.5)
	await shot("7_paused")
	print("paused: ", get_tree().paused, " state ", Game.state)
	main.resume_game()
	g.lives = 1
	g._miss()
	await wait(1.6)
	await shot("8_gameover")
	print("state ", Game.state, " best ", Save.best(), " games ", Save.games_played)
	main._on_continue()
	await wait(0.4)
	print("after continue state ", Game.state, " lives ", g.lives, " running ", g.running)
	g._miss()
	await wait(1.0)
	main.go_title()
	await wait(0.6)
	await shot("9_title_with_best")
	get_tree().quit()

func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + n + ".png")
