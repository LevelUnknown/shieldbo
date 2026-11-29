extends CanvasLayer
## Game over card: a title, your score counting up, NEW BEST (with a little celebration) or your best,
## up to three stats from the game, and PLAY AGAIN / HOME. A tap on the score skips the count-up.
## Optional: a "Continue" button (watch a video) when the gameplay says it can continue (result["can_continue"]).
## With the leaderboard module on, "WORLD RANK  #N" fades in when the server answers this score (nothing offline).

signal again
signal home
signal continue_game

const UI = preload("res://core/ui.gd")

var _card: PanelContainer
var _score: Label
var _count: Tween
var _final := 0
var _again_btn: Button
var _rank: Label  # "WORLD RANK  #N": arrives a moment after the card opens


func _init() -> void:
	layer = 35
	visible = false


func _ready() -> void:
	# Services posts the score as the game ends; the rank comes back whenever the server answers
	if Services.leaderboard:
		Services.leaderboard.posted.connect(_on_posted)


## result: {"score": int, "title": String (optional), "stats": {"Label": value, ...} (optional),
##          "can_continue": bool (optional)}
func open(result: Dictionary, new_best: bool) -> void:
	_stop_count()
	for n in get_children():
		n.queue_free()
	_final = int(result.get("score", 0))
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	add_child(root)
	root.add_child(UI.dim(0.45))
	var c := UI.center()
	root.add_child(c)
	_card = UI.card(580)
	c.add_child(_card)
	var v := UI.vbox(16)
	_card.add_child(v)
	v.add_child(UI.label(str(result.get("title", Config.GAME_OVER_TITLE)), 54, Config.color("text"), true))
	_score = UI.label("0", 110, Config.color("accent"), true)
	_score.mouse_filter = Control.MOUSE_FILTER_STOP
	_score.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and _count and _count.is_running():
			_count.kill()
			_score.text = UI.commas(_final))
	v.add_child(_score)
	var best_line := UI.label("NEW BEST!" if new_best else "BEST  " + UI.commas(Save.best()), 34 if new_best else 28,
		Config.color("good") if new_best else Config.color("muted"), new_best)
	v.add_child(best_line)
	# The line keeps its space (invisible) while the post is on its way, so the card doesn't jump when the rank
	# arrives. No leaderboard, offline (nothing was posted) or a zero score (never posted) = no line at all
	var lb := Services.leaderboard
	_rank = UI.label("", 28, Config.color("panel_edge"))
	_rank.modulate.a = 0.0
	_rank.visible = lb != null and _final > 0 and (lb.posting or lb.post_rank > 0)
	v.add_child(_rank)
	if _rank.visible and not lb.posting:
		_on_posted(lb.post_rank)  # the answer beat the card (it opens 0.6 s after the game ends)
	var stats: Dictionary = result.get("stats", {})
	if not stats.is_empty():
		var grid := UI.hbox(30)
		for k in stats.keys().slice(0, 3):
			var cell := UI.vbox(2)
			cell.add_child(UI.label(str(stats[k]), 36))
			cell.add_child(UI.label(str(k), 20, Config.color("muted")))
			grid.add_child(cell)
		v.add_child(grid)
	v.add_child(UI.spacer(8))
	if bool(result.get("can_continue", false)):
		var label := "CONTINUE  (watch a video)" if Services.wants_video("continue") else "CONTINUE"
		v.add_child(UI.button(label, "secondary", func() -> void: continue_game.emit(), 28))
	_again_btn = UI.button("PLAY AGAIN", "primary", func() -> void: again.emit(), 40)
	v.add_child(_again_btn)
	v.add_child(UI.button("Home", "ghost", func() -> void: home.emit()))
	visible = true
	UI.pop_in.call_deferred(_card)
	_again_btn.grab_focus.call_deferred()
	_count_up()
	if new_best:
		Audio.sfx("new_best")
		Audio.vibrate(60)
		best_line.pivot_offset = Vector2(250, 20)
		var tw := best_line.create_tween().set_loops(4)
		tw.tween_property(best_line, "scale", Vector2(1.12, 1.12), 0.18)
		tw.tween_property(best_line, "scale", Vector2.ONE, 0.18)
	else:
		Audio.sfx("game_over")


func close() -> void:
	visible = false
	_stop_count()
	for n in get_children():
		n.queue_free()


func _on_posted(rank: int) -> void:
	if not is_instance_valid(_rank) or not _rank.visible:
		return  # no card, or this card isn't waiting for a rank
	if rank <= 0:
		_rank.visible = false  # the post didn't work: drop the line rather than leave a gap
		return
	_rank.text = "WORLD RANK  #" + UI.commas(rank)
	_rank.create_tween().tween_property(_rank, "modulate:a", 1.0, 0.4)


func _count_up() -> void:
	var secs := clampf(0.4 + _final / 400.0, 0.4, 1.4)
	_count = create_tween()
	_count.tween_method(func(x: float) -> void: _score.text = UI.commas(int(x)), 0.0, float(_final), secs).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _stop_count() -> void:
	# The count-up tween belongs to this layer, not the score label, so it outlives the label: stop it before the
	# label is freed or it writes to a freed Label (a SCRIPT ERROR when Home or Play again is tapped mid count-up)
	if _count and _count.is_valid():
		_count.kill()
	_count = null
