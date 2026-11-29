extends CanvasLayer
## Studio splash: the logo (or the studio's name) fades in, holds, fades out. A tap skips it.
## Off with Config.SHOW_SPLASH = false (Poki doesn't allow splash screens; put the logo on the loading screen).

signal finished

const UI = preload("res://core/ui.gd")

var _done := false
var _root: Control


func _init() -> void:
	layer = 90


func _ready() -> void:
	_root = UI.full_rect(Control.new())
	_root.theme = UI.theme()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed or e is InputEventScreenTouch and e.pressed:
			_finish())
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Config.color("bg_top")
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(UI.full_rect(bg))
	var c := UI.center()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(c)
	var v := UI.vbox(10)
	c.add_child(v)
	if Config.STUDIO_LOGO != "" and ResourceLoader.exists(Config.STUDIO_LOGO):
		var t := TextureRect.new()
		t.texture = load(Config.STUDIO_LOGO)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.custom_minimum_size = Vector2(420, 420)
		v.add_child(t)
	else:
		v.add_child(UI.label(Config.STUDIO_NAME, 64, Config.color("accent"), true))
		v.add_child(UI.label("presents", 26, Config.color("muted")))
	v.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(v, "modulate:a", 1.0, 0.45)
	tw.tween_interval(maxf(0.2, Config.SPLASH_SECONDS - 0.9))
	tw.tween_property(v, "modulate:a", 0.0, 0.45)
	tw.tween_callback(_finish)


func _finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()
	queue_free()
