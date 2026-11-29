extends CanvasLayer
## Title screen (the main menu): the game's name, your best score, one big PLAY button, and small buttons for
## Leaderboard (module on, and a server set or a debug build), Settings, How to play and Credits (Quit on a PC
## only). Shown after loading and whenever you go Home.

signal play
signal open_settings
signal open_info(which: String)  # "how_to" or "credits"
signal open_board  # the leaderboard (screens/board.gd)

const UI = preload("res://core/ui.gd")

var _root: Control
var _best: Label
var _logo: Control
var _play: Button
var _breath: Tween
var _note: Button  # a line under PLAY for messages ("New version ready: tap to restart")


func _init() -> void:
	layer = 20
	visible = false


func _ready() -> void:
	_root = UI.full_rect(Control.new())
	_root.theme = UI.theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var c := UI.center()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(c)
	var v := UI.vbox(22)
	v.custom_minimum_size.x = 560
	c.add_child(v)
	if Config.GAME_LOGO != "" and ResourceLoader.exists(Config.GAME_LOGO):
		var t := TextureRect.new()
		t.texture = load(Config.GAME_LOGO)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.custom_minimum_size = Vector2(600, 340)
		_logo = t
	else:
		var tv := UI.vbox(4)
		var title := UI.label(Config.GAME_TITLE, 96, Config.color("text"), true)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.custom_minimum_size.x = 620
		tv.add_child(title)
		tv.add_child(UI.label(Config.TAGLINE, 28, Config.color("muted")))
		_logo = tv
	v.add_child(_logo)
	v.add_child(UI.spacer(30))
	_best = UI.label("", 30, Config.color("accent"))
	v.add_child(_best)
	_play = UI.button("PLAY", "primary", func() -> void: play.emit(), 44)
	_play.custom_minimum_size = Vector2(420, 128)
	_play.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_play)
	_note = UI.button("", "ghost", func() -> void:
		if Services.updater and Services.updater.downloaded:
			Services.updater.install(), 24)
	_note.visible = false
	v.add_child(_note)
	v.add_child(UI.spacer(16))
	var small: Array[Button] = []
	# The Leaderboard button only when there's a server to show (a shipped build without one would get a dead-end
	# "not available yet" screen); debug builds always have it, so the board can be tried before the server exists
	if Services.leaderboard and (Config.API_BASE != "" or OS.is_debug_build()):
		small.append(UI.button("Leaderboard", "secondary", func() -> void: open_board.emit()))
	small.append(UI.button("Settings", "secondary", func() -> void: open_settings.emit()))
	small.append(UI.button("How to play", "secondary", func() -> void: open_info.emit("how_to")))
	small.append(UI.button("Credits", "secondary", func() -> void: open_info.emit("credits")))
	# Three fit one row; four at 176 wide don't fit 720 (and a smaller font is hard to read on a phone), so with the
	# Leaderboard button they go two by two
	var row: Container
	if small.size() == 4:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 14)
		grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		row = grid
	else:
		row = UI.hbox(14)
	for b in small:
		# two by two: taller too (90), since a 2 x 2 block of 78-high buttons is easy to mis-tap on a phone
		b.custom_minimum_size = Vector2(273, 90) if small.size() == 4 else Vector2(176, b.custom_minimum_size.y)
		row.add_child(b)
	v.add_child(row)
	if Game.can_quit():
		v.add_child(UI.button("Quit", "ghost", func() -> void: get_tree().quit()))
	if Services.updater:
		Services.updater.ready_to_install.connect(_refresh)


func open() -> void:
	_refresh()
	visible = true
	UI.fade_in(_root, 0.3)
	_play.grab_focus.call_deferred()  # keyboard and gamepad: Enter plays
	# the logo breathes a little
	_logo.pivot_offset = _logo.size / 2
	if _breath:
		_breath.kill()
	_breath = _logo.create_tween().set_loops()
	_breath.tween_property(_logo, "scale", Vector2(1.03, 1.03), 1.4).set_trans(Tween.TRANS_SINE)
	_breath.tween_property(_logo, "scale", Vector2.ONE, 1.4).set_trans(Tween.TRANS_SINE)


func close() -> void:
	visible = false


func _refresh() -> void:
	var b := Save.best()
	_best.text = "BEST  " + UI.commas(b) if b > 0 else ""
	_note.visible = Services.updater != null and Services.updater.downloaded
	_note.text = "New version ready: tap to restart"
