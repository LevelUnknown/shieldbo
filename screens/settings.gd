extends CanvasLayer
## Settings: music and sound volume, vibration (phones), full screen (PC app only: web portals forbid their own
## full-screen buttons), plus rows that appear only when their module is on: Remove Ads / Restore purchase,
## the daily reminder, and Google's privacy choices. Also the privacy policy link, Reset progress and the version.
## Opened from the title or the pause menu; it sits above both.

signal closed

const UI = preload("res://core/ui.gd")

var _root: Control
var _card: PanelContainer
var _list: VBoxContainer
var _reset_btn: Button
var _reset_armed := false
var _shop_note: Label


func _init() -> void:
	layer = 60
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS  # works while the game is paused


func open() -> void:
	_build()
	visible = true
	_card.reset_size()
	UI.pop_in.call_deferred(_card)


func close() -> void:
	visible = false
	for n in get_children():
		n.queue_free()
	closed.emit()


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _build() -> void:
	for n in get_children():
		n.queue_free()
	_reset_armed = false
	_root = UI.full_rect(Control.new())
	_root.theme = UI.theme()
	add_child(_root)
	_root.add_child(UI.dim(0.6))
	var c := UI.center()
	_root.add_child(c)
	_card = UI.card(600)
	c.add_child(_card)
	_list = UI.vbox(20)
	_card.add_child(_list)
	_list.add_child(UI.label("SETTINGS", 52, Config.color("text"), true))
	_list.add_child(_slider_row("Music", Save.music, func(v: float) -> void: Save.music = v))
	_list.add_child(_slider_row("Sound", Save.sfx, func(v: float) -> void:
		Save.sfx = v
		Audio.sfx("click")))
	if Game.is_touch():
		_list.add_child(_toggle_row("Vibration", Save.vibrate, func(on: bool) -> void:
			Save.vibrate = on
			Audio.vibrate(40)))
	if Game.can_quit():
		var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_list.add_child(_toggle_row("Full screen", fs, func(on: bool) -> void:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)))
	_module_rows()
	if Config.PRIVACY_URL != "":
		_list.add_child(UI.button("Privacy policy", "ghost", func() -> void: OS.shell_open(Config.PRIVACY_URL), 24))
	_reset_btn = UI.button("Reset progress", "ghost", _on_reset, 24)
	_list.add_child(_reset_btn)
	_list.add_child(UI.button("DONE", "primary", close, 34))
	var ver := UI.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 18, Config.color("muted"))
	_list.add_child(ver)


func _module_rows() -> void:
	var shop := Services.shop
	if shop and shop.available:
		var row := UI.hbox(12)
		var buy := UI.button(Config.SHOP_NAME + ("  " + shop.price if shop.price != "" else ""), "secondary", func() -> void: shop.buy(), 26)
		buy.disabled = shop.owned
		if shop.owned:
			buy.text = Config.SHOP_NAME + ": thank you!"
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(buy)
		row.add_child(UI.button("Restore", "ghost", func() -> void: shop.restore(), 22))
		_list.add_child(row)
		_shop_note = UI.body("", 20, 520)
		_shop_note.add_theme_color_override("font_color", Config.color("muted"))
		_list.add_child(_shop_note)
		if not shop.changed.is_connected(_on_shop_changed):
			shop.changed.connect(_on_shop_changed)
	var rem := Services.reminder
	if rem and rem.started:
		_list.add_child(_toggle_row("Daily reminder", rem.on, func(on: bool) -> void: rem.switch(on)))
	var ads := Services.ads
	if ads and ads.privacy_button_needed():
		_list.add_child(UI.button("Privacy choices", "ghost", func() -> void: ads.show_privacy_choices(), 24))


func _on_shop_changed() -> void:
	if visible:
		_build()
		_card.reset_size()
		if _shop_note:
			_shop_note.text = Services.shop.note


func _on_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset_btn.text = "Tap again to erase your scores"
		_reset_btn.add_theme_color_override("font_color", Config.color("bad"))
		get_tree().create_timer(3.0, true, false, true).timeout.connect(func() -> void:
			if is_instance_valid(_reset_btn) and _reset_armed:
				_reset_armed = false
				_reset_btn.text = "Reset progress"
				_reset_btn.add_theme_color_override("font_color", Config.color("muted")))
		return
	Save.reset_progress()
	_reset_armed = false
	_reset_btn.text = "Progress erased"
	_reset_btn.disabled = true


func _row(text: String) -> HBoxContainer:
	var row := UI.hbox(18)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var l := UI.label(text, 28)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size.x = 190
	row.add_child(l)
	return row


func _slider_row(text: String, value: float, cb: Callable) -> HBoxContainer:
	var row := _row(text)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(320, 56)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.add_theme_stylebox_override("slider", UI.box(8, Config.color("secondary"), Color(), 0, 6))
	s.add_theme_stylebox_override("grabber_area", UI.box(8, Config.color("accent"), Color(), 0, 6))
	s.add_theme_stylebox_override("grabber_area_highlight", UI.box(8, Config.color("accent").lightened(0.1), Color(), 0, 6))
	var knob := _knob()
	s.add_theme_icon_override("grabber", knob)
	s.add_theme_icon_override("grabber_highlight", knob)
	s.value_changed.connect(cb)
	row.add_child(s)
	return row


func _toggle_row(text: String, on: bool, cb: Callable) -> HBoxContainer:
	var row := _row(text)
	var b := UI.button("ON" if on else "OFF", "secondary", Callable(), 26)
	b.toggle_mode = true
	b.button_pressed = on
	b.custom_minimum_size = Vector2(150, 68)
	_tint(b, on)
	b.toggled.connect(func(now: bool) -> void:
		b.text = "ON" if now else "OFF"
		_tint(b, now)
		cb.call(now))
	row.add_child(b)
	return row


func _tint(b: Button, on: bool) -> void:
	var bg := Config.color("good").darkened(0.35) if on else Config.color("secondary")
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var s: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
		s.bg_color = bg if not st.contains("pressed") else bg.darkened(0.1)
		b.add_theme_stylebox_override(st, s)


func _knob() -> Texture2D:
	var img := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	var col := Config.color("text")
	for y in 40:
		for x in 40:
			var d := Vector2(x - 19.5, y - 19.5).length()
			img.set_pixel(x, y, Color(col, clampf(19.0 - d, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
