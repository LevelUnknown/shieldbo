extends Node
## Autoload "Game". Where the app is right now (title, playing, paused, game over) and the moments other
## parts want to hear about. Web portals (Poki, CrazyGames) want "gameplay start / stop" events: connect
## gameplay_started / gameplay_stopped to their SDK calls in one place instead of all over the game.

signal state_changed(state: State)
signal gameplay_started  # a game began or was resumed
signal gameplay_stopped  # paused, game over, or back to the title

enum State { BOOT, TITLE, PLAYING, PAUSED, OVER }

var state: State = State.BOOT
var assets := {}  # path -> resource, filled by the loading screen from Config.PRELOAD
var last_result := {}  # the last finished game's result (see game/gameplay.gd)


func set_state(s: State) -> void:
	if s == state:
		return
	var was_playing := state == State.PLAYING
	state = s
	state_changed.emit(s)
	if s == State.PLAYING and not was_playing:
		gameplay_started.emit()
	elif was_playing and s != State.PLAYING:
		gameplay_stopped.emit()


func is_web() -> bool:
	return OS.has_feature("web")


func is_touch() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or DisplayServer.is_touchscreen_available()


func can_quit() -> bool:
	# A Quit button makes sense on a PC only: phones use Home, browsers close the tab
	return not is_web() and not OS.has_feature("mobile")


func platform() -> String:
	if OS.has_feature("web"):
		if OS.has_feature("web_ios"):
			return "web-ios"
		if OS.has_feature("web_android"):
			return "web-android"
		return "web-desktop"
	return OS.get_name().to_lower()
