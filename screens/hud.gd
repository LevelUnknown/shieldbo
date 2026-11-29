extends CanvasLayer
## In-game HUD: the score at the top and a round pause button in the corner, kept below the phone's notch.
## The gameplay reports its score with its score_changed signal; main.gd passes it here.
## Games that need more on screen (lives, timer, level) add their own nodes in the gameplay scene.

signal pause_pressed

const UI = preload("res://core/ui.gd")

var _score: Label
var _shown := 0


func _init() -> void:
	layer = 10
	visible = false


func _ready() -> void:
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var top := UI.safe_top()
	_score = UI.label("0", 64, Config.color("text"), true)
	_score.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_score.position.y = top + 20
	_score.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_score.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_score)
	var pause := UI.round_button("II", func() -> void: pause_pressed.emit(), 84)
	pause.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	pause.position = Vector2(-84 - 24, top + 24)
	pause.focus_mode = Control.FOCUS_NONE
	root.add_child(pause)


func reset() -> void:
	_shown = 0
	_score.text = "0"


func set_score(s: int) -> void:
	if s == _shown:
		return
	var up := s > _shown
	_shown = s
	_score.text = UI.commas(s)
	if up:
		_score.pivot_offset = _score.size / 2
		var tw := _score.create_tween()
		tw.tween_property(_score, "scale", Vector2(1.18, 1.18), 0.06)
		tw.tween_property(_score, "scale", Vector2.ONE, 0.14)
