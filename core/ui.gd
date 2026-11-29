extends RefCounted
## The building blocks every screen is made from, so all screens look and feel the same and a reskin is a
## Config edit. Screens are built in code (no .tscn), like Stardust Salvage: `const UI = preload("res://core/ui.gd")`.
##   UI.label("Hello", 40)  UI.button("PLAY", "primary", func(): ...)  UI.card()  UI.full_rect(control)

static var _fonts := {}
static var _theme: Theme


static func font(heading: bool = false) -> Font:
	var path: String = Config.FONT_HEADING if heading else Config.FONT_BODY
	if _fonts.has(path):
		return _fonts[path]
	var f: Font = null
	if path != "" and ResourceLoader.exists(path):
		f = load(path)
	_fonts[path] = f
	return f


static func theme() -> Theme:
	# One Theme for every screen: set on each screen's root Control
	if _theme:
		return _theme
	_theme = Theme.new()
	var f := font()
	if f:
		_theme.default_font = f
	_theme.default_font_size = 28
	_theme.set_color("font_color", "Label", Config.color("text"))
	return _theme


static func full_rect(c: Control) -> Control:
	# Fill the whole visible screen (the window can be wider or taller than 720x1280: stretch "expand")
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return c


static func label(text: String, size: int = 28, col: Color = Color(-1, 0, 0), heading: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Config.color("text") if col.r < 0 else col)
	if heading and font(true):
		l.add_theme_font_override("font", font(true))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.35))
	l.add_theme_constant_override("shadow_offset_y", 3 if size >= 40 else 2)
	return l


static func body(text: String, size: int = 26, width: float = 560.0) -> Label:
	var l := label(text, size, Config.color("text"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	return l


static func box(radius: int, bg: Color, edge: Color = Color(0, 0, 0, 0), edge_w: int = 0, pad: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if edge_w > 0:
		s.border_color = edge
		s.set_border_width_all(edge_w)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


static func card(width: float = 600.0) -> PanelContainer:
	# The rounded panel that menus sit in
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(width, 0)
	var s := box(Config.CORNER + 4, Config.color("panel"), Config.color("panel_edge"), 3, 34)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	s.shadow_offset = Vector2(0, 8)
	p.add_theme_stylebox_override("panel", s)
	return p


static func vbox(sep: int = 18) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	return v


static func hbox(sep: int = 16) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	return h


static func center() -> CenterContainer:
	return full_rect(CenterContainer.new()) as CenterContainer


static func spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(1, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func dim(alpha: float = 0.55) -> ColorRect:
	# A dark see-through layer behind an overlay that also swallows taps
	var d := ColorRect.new()
	d.color = Color(0, 0, 0.04, alpha)
	d.mouse_filter = Control.MOUSE_FILTER_STOP
	return full_rect(d) as ColorRect


## kind: "primary" (the one big action), "secondary", or "ghost" (text only)
static func button(text: String, kind: String = "secondary", cb: Callable = Callable(), size: int = 30) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", size + (12 if kind == "primary" else 0))
	if kind == "primary" and font(true):
		b.add_theme_font_override("font", font(true))
	var bg := Config.color("accent") if kind == "primary" else Config.color("secondary")
	var fg := Config.color("accent_text") if kind == "primary" else Config.color("text")
	if kind == "ghost":
		bg = Color(0, 0, 0, 0)
		fg = Config.color("muted")
	b.custom_minimum_size = Vector2(0, 104 if kind == "primary" else 78)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var c := bg
		if st == "hover":
			c = bg.lightened(0.08)
		elif st.contains("pressed"):
			c = bg.darkened(0.15)
		elif st == "disabled":
			c = bg.darkened(0.4)
		var s := box(Config.CORNER, c, Color(1, 1, 1, 0.9), 3 if st == "focus" else 0, 18)
		if kind == "primary" and not st.contains("pressed"):
			s.shadow_color = bg.darkened(0.55)
			s.shadow_offset = Vector2(0, 7)
			s.shadow_size = 1
		b.add_theme_stylebox_override(st, s)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", fg.darkened(0.4))
	b.pressed.connect(func() -> void:
		Audio.sfx("click")
		Audio.vibrate(12)
		pop(b))
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func round_button(text: String, cb: Callable, diameter: float = 84.0) -> Button:
	# Small round icon-style button (pause "II", close "X")
	var b := button(text, "secondary", cb, 34)
	b.custom_minimum_size = Vector2(diameter, diameter)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var s: StyleBoxFlat = b.get_theme_stylebox(st).duplicate()
		s.set_corner_radius_all(int(diameter / 2))
		s.content_margin_left = 0
		s.content_margin_right = 0
		s.content_margin_top = 0
		s.content_margin_bottom = 0
		b.add_theme_stylebox_override(st, s)
	return b


static func pop(c: Control) -> void:
	# A quick squash-and-back on press
	c.pivot_offset = c.size / 2
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(0.94, 0.94), 0.05)
	tw.tween_property(c, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func fade_in(c: CanvasItem, secs: float = 0.25) -> void:
	c.modulate.a = 0.0
	c.create_tween().tween_property(c, "modulate:a", 1.0, secs)


static func pop_in(c: Control) -> void:
	# For cards: grow in from slightly smaller
	c.pivot_offset = c.size / 2
	c.scale = Vector2(0.88, 0.88)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel()
	tw.tween_property(c, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.18)


static func commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


static func safe_top() -> float:
	# How far down from the top the phone's notch / status bar reaches, in game pixels
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	if win.y <= 0 or safe.size.y <= 0:
		return 0.0
	var vp := Engine.get_main_loop() as SceneTree
	var h: float = vp.root.get_visible_rect().size.y if vp else 1280.0
	return maxf(0.0, float(safe.position.y) * h / float(win.y))
