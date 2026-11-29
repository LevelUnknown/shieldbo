extends CanvasLayer
## (Module "reminder", from Stardust Salvage's reminder.gd.) One friendly local notification a day.
## Uses the NotificationScheduler plugin (addons/NotificationSchedulerPlugin), Android app only.
## Nothing is sent anywhere: the phone itself schedules the reminder. Kind by design:
##   * asked once, after the Config.REMINDER_ASK_AFTER_GAMES-th finished game. No = never asked again.
##   * at most one a day, around Config.REMINDER_HOUR local time, and only the next day: opening the game
##     cancels the pending one and sets tomorrow's, so someone who stops playing gets just one.
##   * Settings has an on/off switch.

signal changed  # on/off changed (the Settings switch redraws)

const UI = preload("res://core/ui.gd")
const SAVE_PATH := "user://reminder.cfg"
const CHANNEL_ID := "daily_reminder"
const NOTIFY_ID := 7001

var on := false
var asked := false
var games := 0
var started := false  # the plugin started and the channel exists
var note := ""
var _ns: Node
var _from_settings := false


func _init() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == 0:
		on = bool(cfg.get_value("reminder", "on", false))
		asked = bool(cfg.get_value("reminder", "asked", false))
		games = int(cfg.get_value("reminder", "games", 0))
	if not available():
		return
	_ns = load("res://addons/NotificationSchedulerPlugin/NotificationScheduler.gd").new()
	add_child(_ns)
	_ns.initialization_completed.connect(_on_init)
	_ns.post_notifications_permission_granted.connect(func(_p: String) -> void: _set_on(true))
	_ns.post_notifications_permission_denied.connect(func(_p: String) -> void:
		_set_on(false)
		note = "Notifications are off for this game in your phone's settings."
		if _from_settings:
			_ns.open_app_info_settings()  # Android stops asking after two "no"s: let them switch it on there
		changed.emit())
	_ns.initialize()


func available() -> bool:
	return Engine.has_singleton("NotificationSchedulerPlugin")


func game_finished() -> void:
	games += 1
	_save()
	if started and not asked and not on and games >= Config.REMINDER_ASK_AFTER_GAMES:
		asked = true
		_save()
		get_tree().create_timer(1.6).timeout.connect(_show_ask)


func switch(want: bool, from_settings: bool = true) -> void:
	if not started:
		return
	asked = true
	note = ""
	_from_settings = from_settings
	if not want:
		_set_on(false)
	elif _ns.has_post_notifications_permission():
		_set_on(true)
	else:
		_ns.request_post_notifications_permission()  # the answer arrives as a signal


func _on_init() -> void:
	var ch = load("res://addons/NotificationSchedulerPlugin/model/NotificationChannel.gd").new()
	ch.set_id(CHANNEL_ID).set_name("Daily reminder").set_description("Once a day, a friendly reminder to play")
	_ns.create_notification_channel(ch)
	started = true
	if on and not _ns.has_post_notifications_permission():
		on = false  # switched off in the phone's settings meanwhile
		_save()
	_reschedule()
	changed.emit()


func _set_on(want: bool) -> void:
	on = want
	_save()
	_reschedule()
	changed.emit()


func _reschedule() -> void:
	if not started:
		return
	_ns.cancel(NOTIFY_ID)
	if not on:
		return
	var now := Time.get_datetime_dict_from_system()
	var secs_today: int = int(now["hour"]) * 3600 + int(now["minute"]) * 60 + int(now["second"])
	var delay: int = (86400 - secs_today) + Config.REMINDER_HOUR * 3600
	var texts: Array = Config.REMINDER_TEXTS
	var t: Array = texts[(_today_num() + 1) % texts.size()]
	var data = load("res://addons/NotificationSchedulerPlugin/model/NotificationData.gd").new()
	data.set_id(NOTIFY_ID).set_channel_id(CHANNEL_ID).set_title(t[0]).set_content(t[1]).set_small_icon_name(Config.REMINDER_ICON).set_delay(delay)
	_ns.schedule(data)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and started:
		_reschedule()


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("reminder", "on", on)
	cfg.set_value("reminder", "asked", asked)
	cfg.set_value("reminder", "games", games)
	cfg.save(SAVE_PATH)


static func _today_num() -> int:
	var bias: int = Time.get_time_zone_from_system().get("bias", 0)
	return int(floor((Time.get_unix_time_from_system() + bias * 60.0) / 86400.0))


func _show_ask() -> void:
	for n in get_children():
		if n != _ns:
			n.queue_free()
	var root := UI.full_rect(Control.new())
	root.theme = UI.theme()
	add_child(root)
	root.add_child(UI.dim(0.6))
	var c := UI.center()
	root.add_child(c)
	var card := UI.card(580)
	c.add_child(card)
	var v := UI.vbox(18)
	card.add_child(v)
	v.add_child(UI.label("DAILY REMINDER?", 44, Config.color("panel_edge"), true))
	v.add_child(UI.body("Want a friendly nudge once a day?\nAround %d:00. Switch it off any time in Settings." % Config.REMINDER_HOUR, 24, 500))
	var row := UI.hbox(14)
	v.add_child(row)
	var yes := UI.button("Yes, remind me", "primary", func() -> void:
		visible = false
		switch(true, false), 26)
	var no := UI.button("No thanks", "secondary", func() -> void: visible = false, 26)
	for b in [yes, no]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	visible = true
	UI.pop_in.call_deferred(card)
