extends CanvasLayer
## Loading screen: the game's name, a progress bar for Config.PRELOAD (loaded on a background thread),
## then on the web "TAP TO START" (browsers only allow sound after a tap). Phones and PCs go straight on.
## Loaded resources are kept in Game.assets[path] so they never load twice.

signal finished

const UI = preload("res://core/ui.gd")

var _bar: ProgressBar
var _tap: Label
var _pending: Array[String] = []
var _total := 0
var _ready_to_go := false
var _done := false


func _init() -> void:
	layer = 80


func _ready() -> void:
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.gui_input.connect(_on_input)
	add_child(root)
	var c := UI.center()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	var v := UI.vbox(26)
	c.add_child(v)
	v.add_child(UI.label(Config.GAME_TITLE, 72, Config.color("text"), true))
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(440, 26)
	_bar.show_percentage = false
	_bar.add_theme_stylebox_override("background", UI.box(13, Config.color("secondary")))
	_bar.add_theme_stylebox_override("fill", UI.box(13, Config.color("accent")))
	v.add_child(_bar)
	_tap = UI.label("TAP TO START", 40, Config.color("accent"), true)
	_tap.modulate.a = 0.0
	v.add_child(_tap)
	v.add_child(UI.label(Config.STUDIO_NAME, 22, Config.color("muted")))  # Poki: the studio's name goes here, not on a splash
	for p in Config.PRELOAD:
		if ResourceLoader.exists(p) and ResourceLoader.load_threaded_request(p) == OK:
			_pending.append(p)
	_total = _pending.size()


func _process(_delta: float) -> void:
	if _ready_to_go:
		return
	var progress := 1.0
	if _total > 0:
		var sum := 0.0
		for p in _pending.duplicate():
			var arr := []
			var st := ResourceLoader.load_threaded_get_status(p, arr)
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				Game.assets[p] = ResourceLoader.load_threaded_get(p)
				_pending.erase(p)
			elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				push_warning("Couldn't preload " + p)
				_pending.erase(p)
			else:
				sum += float(arr[0]) if not arr.is_empty() else 0.0
		progress = (float(_total - _pending.size()) + sum) / float(_total)
	_bar.value = lerpf(_bar.value, progress * 100.0, 0.25)
	if _pending.is_empty() and _bar.value > 98.0:
		_bar.value = 100.0
		_ready_to_go = true
		if Game.is_web() and Config.TAP_TO_START_ON_WEB:
			var tw := create_tween().set_loops()
			tw.tween_property(_tap, "modulate:a", 1.0, 0.5)
			tw.tween_property(_tap, "modulate:a", 0.45, 0.5)
		else:
			get_tree().create_timer(0.15).timeout.connect(_finish)


func _on_input(e: InputEvent) -> void:
	if _ready_to_go and (e is InputEventMouseButton and e.pressed or e is InputEventScreenTouch and e.pressed):
		_finish()


func _unhandled_input(e: InputEvent) -> void:
	if _ready_to_go and e.is_action_pressed("ui_accept"):
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()
	var tw := create_tween()
	for n in get_children():
		tw.parallel().tween_property(n, "modulate:a", 0.0, 0.25)
	tw.tween_callback(queue_free)
