extends CanvasLayer
## A simple text card with a title and a Close button: How to play, Credits, or anything else
## (open_text("TITLE", "Body text...")). Texts live in config.gd.

signal closed

const UI = preload("res://core/ui.gd")


func _init() -> void:
	layer = 60
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func open(which: String) -> void:
	match which:
		"how_to":
			open_text("HOW TO PLAY", Config.HOW_TO_PLAY)
		"credits":
			open_text("CREDITS", Config.CREDITS)
		_:
			open_text(which.to_upper(), "")


func open_text(title: String, body: String) -> void:
	for n in get_children():
		n.queue_free()
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	add_child(root)
	root.add_child(UI.dim(0.6))
	var c := UI.center()
	root.add_child(c)
	var card := UI.card(600)
	c.add_child(card)
	var v := UI.vbox(26)
	card.add_child(v)
	v.add_child(UI.label(title, 50, Config.color("text"), true))
	if body != "":
		v.add_child(UI.body(body, 27, 520))
	v.add_child(UI.button("CLOSE", "primary", close, 32))
	visible = true
	UI.pop_in.call_deferred(card)


func close() -> void:
	visible = false
	for n in get_children():
		n.queue_free()
	closed.emit()


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
