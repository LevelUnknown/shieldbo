extends Node
## (Module "updater", from Stardust Salvage's updater.gd.) In-app updates through Google Play (InappUpdate
## plugin, addons/inapp_update). Only in the Android app installed from Google Play; elsewhere it does nothing.
## A few seconds after the game starts it asks Play whether a newer version exists. If so, Play shows its own
## small "Update available" sheet; when the player agrees, it downloads in the background while they play.
## Once downloaded, the title screen shows "New version ready: tap to restart" (install()). Never forced.
## If the player says no, we don't ask again until tomorrow.

signal ready_to_install

const SAVE_PATH := "user://updater.cfg"
const DOWNLOADED := 11  # InstallStatus.DOWNLOADED

var downloaded := false
var _iu: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not Engine.has_singleton("InappUpdatePlugin"):
		return  # web, PC, editor, or not installed from Google Play
	_iu = load("res://addons/inapp_update/InappUpdate.gd").new()
	add_child(_iu)
	_iu.update_available.connect(_on_available)
	_iu.update_downloaded.connect(_on_downloaded)
	_iu.update_flow_canceled.connect(_on_declined)
	_iu.install_status_changed.connect(func(status: int) -> void:
		if status == DOWNLOADED:
			_on_downloaded())
	get_tree().create_timer(4.0).timeout.connect(_iu.check_for_update)


func install() -> void:
	if _iu and downloaded:
		_iu.complete_flexible_update()


func _on_available(_version_code: int, _priority: int) -> void:
	if _iu.get_install_status() == DOWNLOADED:  # downloaded last time, never installed
		_on_downloaded()
		return
	if downloaded or _asked_today() or not _iu.is_flexible_allowed():
		return
	_iu.start_flexible_update()


func _on_downloaded() -> void:
	if downloaded:
		return
	downloaded = true
	ready_to_install.emit()


func _on_declined() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("update", "declined_day", _today())
	cfg.save(SAVE_PATH)


func _asked_today() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(SAVE_PATH) == 0 and int(cfg.get_value("update", "declined_day", -1)) == _today()


static func _today() -> int:
	var bias: int = Time.get_time_zone_from_system().get("bias", 0)
	return int(floor((Time.get_unix_time_from_system() + bias * 60.0) / 86400.0))
