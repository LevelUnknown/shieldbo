extends Node
## The app shell (main.tscn). Owns the screens and the flow between them, so the gameplay never has to:
##   splash -> loading -> title -> game -> (pause) -> game over -> again / home
## It also handles the things every game needs and nobody remembers: Esc / P to pause, the Android back
## button, pausing when the app loses focus, saving at the end of a game, and fading between screens.
## You shouldn't need to edit this file to make a new game: the game lives in game/gameplay.tscn.

const UI = preload("res://core/ui.gd")
const Background = preload("res://screens/background.gd")
const Splash = preload("res://screens/splash.gd")
const Loading = preload("res://screens/loading.gd")
const Title = preload("res://screens/title.gd")
const Settings = preload("res://screens/settings.gd")
const Info = preload("res://screens/info.gd")
const Board = preload("res://screens/board.gd")
const Pause = preload("res://screens/pause.gd")
const GameOver = preload("res://screens/gameover.gd")
const Hud = preload("res://screens/hud.gd")
const GAMEPLAY_SCENE := "res://game/gameplay.tscn"

var background: Background
var title: Title
var settings: Settings
var info: Info
var board: Board
var pause_menu: Pause
var gameover: GameOver
var hud: Hud
var gameplay: Node
var _fader: ColorRect
var _busy := false  # a fade is running: ignore extra taps


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # so Esc and the back button still work while paused
	background = Background.new()
	add_child(background)
	hud = Hud.new()
	add_child(hud)
	gameover = GameOver.new()
	add_child(gameover)
	title = Title.new()
	add_child(title)
	pause_menu = Pause.new()
	add_child(pause_menu)
	settings = Settings.new()
	add_child(settings)
	info = Info.new()
	add_child(info)
	board = Board.new()
	add_child(board)
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 200
	add_child(fade_layer)
	_fader = UI.full_rect(ColorRect.new()) as ColorRect
	_fader.color = Color(Config.color("bg_top"), 0.0)
	_fader.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(_fader)

	title.play.connect(func() -> void: _fade(start_game))
	title.open_settings.connect(settings.open)
	title.open_info.connect(info.open)
	title.open_board.connect(board.open)
	hud.pause_pressed.connect(pause_game)
	pause_menu.resume.connect(resume_game)
	pause_menu.restart.connect(func() -> void: _fade(start_game))
	pause_menu.open_settings.connect(settings.open)
	pause_menu.home.connect(func() -> void: _fade(go_title))
	gameover.again.connect(func() -> void: _fade(start_game))
	gameover.home.connect(func() -> void: _fade(go_title))
	gameover.continue_game.connect(_on_continue)

	if Config.SHOW_SPLASH:
		var splash := Splash.new()
		add_child(splash)
		await splash.finished
	var loading := Loading.new()
	add_child(loading)
	await loading.finished
	if Save.first_run and Config.SKIP_TITLE_FIRST_RUN:
		start_game()
	else:
		go_title()


# ---------------------------------------------------------------- the flow
func go_title() -> void:
	get_tree().paused = false
	_free_gameplay()
	hud.visible = false
	pause_menu.close()
	gameover.close()
	Game.set_state(Game.State.TITLE)
	Audio.music(Config.MUSIC_TITLE)
	title.open()


func start_game() -> void:
	get_tree().paused = false
	title.close()
	pause_menu.close()
	gameover.close()
	_free_gameplay()
	gameplay = (load(GAMEPLAY_SCENE) as PackedScene).instantiate()
	# main runs PROCESS_MODE_ALWAYS (so Esc and the back button work while paused); without this the game
	# would inherit that and keep playing behind the pause menu
	gameplay.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(gameplay)
	move_child(gameplay, 1)  # just above the background node; the screens are CanvasLayers and draw on top anyway
	if gameplay.has_signal("score_changed"):
		gameplay.score_changed.connect(hud.set_score)
	if gameplay.has_signal("finished"):
		gameplay.finished.connect(_on_finished)
	hud.reset()
	hud.visible = true
	Game.set_state(Game.State.PLAYING)
	Audio.music(Config.MUSIC_GAME)
	Services.track("game_start")
	if gameplay.has_method("start"):
		gameplay.start()


func pause_game() -> void:
	if Game.state != Game.State.PLAYING:
		return
	get_tree().paused = true
	Game.set_state(Game.State.PAUSED)
	Audio.sfx("pause")
	pause_menu.open()


func resume_game() -> void:
	if Game.state != Game.State.PAUSED:
		return
	pause_menu.close()
	get_tree().paused = false
	Game.set_state(Game.State.PLAYING)


func _on_finished(result: Dictionary) -> void:
	if Game.state == Game.State.PAUSED:
		# The round ended while paused (e.g. a game that keeps a timer running): drop the pause and show the card,
		# rather than ignoring it and leaving the player stuck in a finished run
		pause_menu.close()
		get_tree().paused = false
	elif Game.state != Game.State.PLAYING:
		return
	Game.set_state(Game.State.OVER)
	Game.last_result = result
	var new_best := Save.submit_score(int(result.get("score", 0)))
	Save.flush_now()
	Services.game_finished(result, new_best)
	await get_tree().create_timer(0.6).timeout  # let the last moment of the game be seen
	if Game.state == Game.State.OVER:
		gameover.open(result, new_best)


func _on_continue() -> void:
	Services.rewarded("continue", func(r: String) -> void:
		if r != "earned" and r != "free":
			return  # closed the video early: no continue, the card stays
		gameover.close()
		Game.set_state(Game.State.PLAYING)
		if gameplay and gameplay.has_method("continue_game"):
			gameplay.continue_game())


func _free_gameplay() -> void:
	if gameplay and is_instance_valid(gameplay):
		gameplay.queue_free()
	gameplay = null


func _fade(then: Callable) -> void:
	if _busy:
		return
	_busy = true
	var tw := create_tween()
	tw.tween_property(_fader, "color:a", 1.0, 0.16)
	tw.tween_callback(then)
	tw.tween_property(_fader, "color:a", 0.0, 0.22)
	tw.tween_callback(func() -> void: _busy = false)


# ---------------------------------------------------------------- keys, back button, focus
func _unhandled_input(e: InputEvent) -> void:
	var pause_key: bool = e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).keycode == KEY_P
	if e.is_action_pressed("ui_cancel") or pause_key:
		if Game.state == Game.State.PLAYING:
			pause_game()
			get_viewport().set_input_as_handled()
		elif Game.state == Game.State.PAUSED and not settings.visible:
			resume_game()
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button / gesture
			if settings.visible:
				settings.close()
			elif info.visible:
				info.close()
			elif board.visible:
				board.close()
			elif Game.state == Game.State.PLAYING:
				pause_game()
			elif Game.state == Game.State.PAUSED:
				resume_game()
			elif Game.state == Game.State.OVER:
				_fade(go_title)
			elif Game.state == Game.State.TITLE:
				get_tree().quit()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			# switched app, took a call, clicked outside the browser game: never lose a run to that
			if Services.ads and Services.ads.showing:
				return  # a rewarded video is on screen; the game resumes itself after it
			pause_game()
