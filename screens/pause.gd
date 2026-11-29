extends CanvasLayer
## Pause menu: stops the game (get_tree().paused) and offers Resume, Restart, Settings and Home.
## main.gd opens it from the HUD's pause button, Esc / P, the Android back button, or when the app loses focus.

signal resume
signal restart
signal open_settings
signal home

const UI = preload("res://core/ui.gd")

var _card: PanelContainer
var _resume_btn: Button


func _init() -> void:
	layer = 50
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	add_child(root)
	root.add_child(UI.dim(0.55))
	var c := UI.center()
	root.add_child(c)
	_card = UI.card(540)
	c.add_child(_card)
	var v := UI.vbox(20)
	_card.add_child(v)
	v.add_child(UI.label("PAUSED", 58, Config.color("text"), true))
	_resume_btn = UI.button("RESUME", "primary", func() -> void: resume.emit(), 40)
	v.add_child(_resume_btn)
	v.add_child(UI.button("Restart", "secondary", func() -> void: restart.emit()))
	v.add_child(UI.button("Settings", "secondary", func() -> void: open_settings.emit()))
	v.add_child(UI.button("Home", "secondary", func() -> void: home.emit()))


func open() -> void:
	visible = true
	UI.pop_in.call_deferred(_card)
	_resume_btn.grab_focus.call_deferred()


func close() -> void:
	visible = false
