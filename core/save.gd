extends Node
## Autoload "Save". One small file on the device (user://save.cfg) holds the settings, the best score and
## anything else the game wants to keep. Writes are batched: many changes in one frame make one write.
## Gameplay can keep its own things here too: Save.put("game", "level", 4) / Save.get_val("game", "level", 1).

signal settings_changed

const PATH := "user://save.cfg"

var _cfg := ConfigFile.new()
var _dirty := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg.load(PATH)  # missing on the first run: that's fine, defaults are used
	if get_val("app", "install_id", "") == "":
		put("app", "install_id", _random_id())
		put("app", "first_run", true)


# ---------------------------------------------------------------- general
func get_val(section: String, key: String, default: Variant = null) -> Variant:
	return _cfg.get_value(section, key, default)


func put(section: String, key: String, value: Variant) -> void:
	_cfg.set_value(section, key, value)
	if not _dirty:
		_dirty = true
		_flush.call_deferred()


func flush_now() -> void:
	if _dirty:
		_flush()


func _flush() -> void:
	_dirty = false
	_cfg.save(PATH)


func _notification(what: int) -> void:
	# the app is closing or going to the background (a phone may never "close"): make sure everything is written
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		flush_now()


# ---------------------------------------------------------------- settings
var music: float:
	get: return float(get_val("settings", "music", 0.7))
	set(v):
		put("settings", "music", clampf(v, 0.0, 1.0))
		settings_changed.emit()

var sfx: float:
	get: return float(get_val("settings", "sfx", 0.9))
	set(v):
		put("settings", "sfx", clampf(v, 0.0, 1.0))
		settings_changed.emit()

var vibrate: bool:
	get: return bool(get_val("settings", "vibrate", true))
	set(v):
		put("settings", "vibrate", v)
		settings_changed.emit()


# ---------------------------------------------------------------- progress
var install_id: String:
	get: return str(get_val("app", "install_id", ""))

var first_run: bool:  # true until the first game has been played
	get: return bool(get_val("app", "first_run", true))

var games_played: int:
	get: return int(get_val("stats", "games", 0))


func best(board: String = "main") -> int:
	return int(get_val("best", board, 0))


func submit_score(score: int, board: String = "main") -> bool:
	# Called once per finished game. Returns true for a new best.
	put("stats", "games", games_played + 1)
	put("app", "first_run", false)
	if score > best(board):
		put("best", board, score)
		return true
	return false


func reset_progress() -> void:
	# Settings and the install ID are kept; scores and game progress go.
	for section in _cfg.get_sections():
		if section != "settings" and section != "app":
			_cfg.erase_section(section)
	put("app", "first_run", true)


static func _random_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var s := ""
	for i in 24:
		s += "0123456789abcdefghijklmnopqrstuvwxyz"[rng.randi_range(0, 35)]
	return s
