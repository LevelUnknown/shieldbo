extends CanvasLayer
## Leaderboard: your made-up soldier name (with a "New name" button), the top 10 soldiers, and your own rank when
## you're further down. Opened from the title, only when the leaderboard module is on (Config.MODULES). Until the
## server exists (Config.API_BASE "") it says "Leaderboard not available yet" and New name re-rolls on the phone.
## The card is made once and refilled, so reopening it or a slow answer never rebuilds it.

signal closed

const UI = preload("res://core/ui.gd")
const ROWS := 10
const ROW_H := 46  # 10 rows fit the card with room to spare on the shortest phone (1280 game pixels tall)

var _root: Control
var _card: PanelContainer
var _who: Control  # the name row (hidden if the leaderboard module is off)
var _name: Label
var _rename: Button
var _rows: Array[PanelContainer] = []
var _cells: Array = []  # per row: [rank, name, score] labels
var _status: Label
var _me: Label
var _back: Button
var _ask := 0  # which board request is the current one: a late answer to an older one is dropped
var _st_plain: StyleBoxFlat
var _st_stripe: StyleBoxFlat
var _st_mine: StyleBoxFlat


func _init() -> void:
	layer = 60
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func open() -> void:
	if _root == null:
		_build()
	_show_name()
	_rename.text = "New name"
	_rename.disabled = false
	visible = true
	_load()
	UI.pop_in.call_deferred(_card)
	_back.grab_focus.call_deferred()  # keyboard: Enter goes back, not to PLAY on the title underneath


func close() -> void:
	visible = false
	_ask += 1  # an answer still on its way is for a board nobody is looking at
	closed.emit()


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


## Fill the board. rows = [{"rank", "name", "score"}, ...] best first (modules/leaderboard.gd fetch_board);
## me = your rank (0 = not on the board yet); me_score = your best, shown with your rank when you're below the top 10.
## Public so a test can show sample rows without a server.
func show_rows(rows: Array, me: int, me_score: int = -1) -> void:
	if _root == null:
		_build()
	var lb := Services.leaderboard
	var me_shown := false
	for i in ROWS:
		var row := _rows[i]
		var r = rows[i] if i < rows.size() else null
		row.visible = r is Dictionary
		if not row.visible:
			continue
		var rank := int(r.get("rank", i + 1))
		var nm := str(r.get("name", ""))
		var mine: bool = rank == me if me > 0 else (lb != null and nm == str(lb.player))
		me_shown = me_shown or mine
		var cells: Array = _cells[i]
		cells[0].text = "#%d" % rank
		cells[1].text = nm
		cells[2].text = UI.commas(int(r.get("score", 0)))
		row.add_theme_stylebox_override("panel", _st_mine if mine else (_st_stripe if i % 2 == 0 else _st_plain))
		# Your row in the accent; the top three ranks in gold, like medals
		var rank_col := Config.color("panel_edge") if rank <= 3 else Config.color("muted")
		cells[0].add_theme_color_override("font_color", Config.color("accent_text") if mine else rank_col)
		cells[1].add_theme_color_override("font_color", Config.color("accent_text") if mine else Config.color("text"))
		cells[2].add_theme_color_override("font_color", Config.color("accent_text") if mine else Config.color("text"))
	_status.text = "" if not rows.is_empty() else "No scores yet.\nBe the first!"
	if me_shown or rows.is_empty():
		_me.text = ""
	elif me > 0:
		_me.text = "YOUR RANK  #%s" % UI.commas(me) + ("    %s" % UI.commas(me_score) if me_score >= 0 else "")
		_me.add_theme_color_override("font_color", Config.color("accent"))
	else:
		_me.text = "Finish a game to get on the board!"
		_me.add_theme_color_override("font_color", Config.color("muted"))


# ---------------------------------------------------------------- loading
func _load() -> void:
	_clear()
	var lb := Services.leaderboard
	if lb == null:
		_status.text = "Leaderboard not available yet"
		return
	_status.text = "Loading..."  # three dots, not the one-character ellipsis: a web font may not have that glyph
	_ask += 1
	var ask := _ask
	lb.fetch_board("all", ROWS, func(data: Dictionary) -> void:
		if ask != _ask:
			return  # closed, or a newer request went out (New name reloads)
		if data.is_empty():  # no server yet (API_BASE ""), no connection, or the server said no
			_status.text = "Leaderboard not available yet"
			return
		var rows = data.get("rows")
		var me = data.get("me")
		var rank := 0
		var best := -1
		if me is Dictionary and me.get("rank") != null:
			rank = int(me["rank"])
			best = int(me.get("score", -1))
		show_rows(rows if rows is Array else [], rank, best))


func _clear() -> void:
	for row in _rows:
		row.visible = false
	_me.text = ""


func _show_name() -> void:
	var lb := Services.leaderboard
	_name.text = str(lb.player) if lb else ""
	_who.visible = lb != null


func _on_rename() -> void:
	var lb := Services.leaderboard
	if lb == null:
		return
	_rename.disabled = true
	_rename.text = "Finding..."
	lb.new_name(func(ok: bool) -> void:
		if not visible:
			return
		_rename.disabled = false
		_rename.text = "New name" if ok else "Try again"
		if ok:
			_show_name()
			_load())  # your row shows the new name


# ---------------------------------------------------------------- built once
func _build() -> void:
	_st_plain = UI.box(Config.CORNER - 4, Color(0, 0, 0, 0), Color(), 0, 0)
	_st_stripe = UI.box(Config.CORNER - 4, Color(1, 1, 1, 0.05), Color(), 0, 0)
	_st_mine = UI.box(Config.CORNER - 4, Config.color("accent"), Color(), 0, 0)
	for s in [_st_plain, _st_stripe, _st_mine]:
		s.content_margin_left = 14
		s.content_margin_right = 16

	_root = UI.full_rect(Control.new())
	_root.theme = UI.theme()
	add_child(_root)
	_root.add_child(UI.dim(0.6))
	var c := UI.center()
	_root.add_child(c)
	_card = UI.card(620)
	c.add_child(_card)
	var v := UI.vbox(16)
	_card.add_child(v)
	v.add_child(UI.label("LEADERBOARD", 52, Config.color("text"), true))

	# Your soldier name: made up from kid-safe words only, so the button is the only way to change it
	var who := UI.hbox(16)
	_who = who
	var nv := UI.vbox(0)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cap := UI.label("YOUR SOLDIER NAME", 18, Config.color("muted"))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	nv.add_child(cap)
	_name = UI.label("", 32, Config.color("panel_edge"))
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size.x = 200
	nv.add_child(_name)
	who.add_child(nv)
	_rename = UI.button("New name", "secondary", _on_rename, 24)
	_rename.custom_minimum_size = Vector2(190, 90)  # a big thumb target: it's the only control on this card besides BACK
	_rename.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.add_child(_rename)
	v.add_child(who)

	# The top 10, on a dark inset. The status line sits over the same space, so the card never changes size
	var inset := PanelContainer.new()
	inset.add_theme_stylebox_override("panel", UI.box(Config.CORNER, Color(0, 0, 0, 0.35), Color(Config.color("panel_edge"), 0.25), 2, 8))
	v.add_child(inset)
	var list := UI.vbox(2)
	list.alignment = BoxContainer.ALIGNMENT_BEGIN
	list.custom_minimum_size.y = ROWS * ROW_H + (ROWS - 1) * 2
	inset.add_child(list)
	for i in ROWS:
		var row := PanelContainer.new()
		row.custom_minimum_size.y = ROW_H
		row.visible = false
		var h := UI.hbox(12)
		row.add_child(h)
		var cells := []
		for col in 3:
			var l := UI.label("", 26)
			l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_RIGHT][col]
			if col == 0:
				l.custom_minimum_size.x = 62
			elif col == 1:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				l.custom_minimum_size.x = 120
			else:
				l.custom_minimum_size.x = 132
			h.add_child(l)
			cells.append(l)
		list.add_child(row)
		_rows.append(row)
		_cells.append(cells)
	_status = UI.label("", 28, Config.color("muted"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 400
	inset.add_child(_status)

	# Your rank when you're below the top 10 (or how to get on the board). Fixed height: no jump when it fills in
	_me = UI.label("", 26, Config.color("accent"))
	_me.custom_minimum_size.y = 36
	v.add_child(_me)
	_back = UI.button("BACK", "primary", close, 32)
	v.add_child(_back)
