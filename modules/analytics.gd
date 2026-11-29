extends Node
## (Module "analytics", from Stardust Salvage.) Anonymous gameplay statistics: tiny event reports sent to
## Config.API_BASE + "/api/e". No names, emails or accounts: just a random ID made on first launch, so you can
## tell how many people play and whether they come back. Off in the editor and debug builds.
## Use it through Services.track("event", {...}).

var version := str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
var install_id := ""
var session_id := ""
var enabled := true
var lab := false  # on one of Google's test phones (Play Console pre-launch report): reports are marked


func setup(id: String) -> String:
	install_id = id if id.length() >= 16 else _random_id()
	session_id = _random_id()
	enabled = not OS.is_debug_build() and Config.API_BASE != ""
	lab = on_test_lab()
	return install_id


func send(event: String, data: Dictionary = {}) -> void:
	if not enabled or install_id == "":
		return
	var body := {
		"e": event,
		"i": install_id,
		"s": session_id,
		"p": platform(),
		"v": version if version != "" else "?",
		"d": data,
	}
	if lab:
		var marked := data.duplicate()
		marked["lab"] = 1
		body["d"] = marked
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	req.request_completed.connect(func(_r, _c, _h, _b) -> void: req.queue_free())
	var err := req.request(Config.API_BASE + "/api/e", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		req.queue_free()  # no connection, never mind: the game carries on


static func platform() -> String:
	if OS.has_feature("crazygames"):
		return "web-crazy"
	if OS.has_feature("web"):
		if OS.has_feature("web_ios"):
			return "web-ios"
		if OS.has_feature("web_android"):
			return "web-android"
		return "web-desktop"
	return OS.get_name().to_lower()


static var _lab_cache := -1


static func on_test_lab() -> bool:
	# Google's Firebase Test Lab phones (Play Console's pre-launch report) say so in a system setting
	if _lab_cache >= 0:
		return _lab_cache == 1
	_lab_cache = 0
	if OS.get_name() != "Android" or not Engine.has_singleton("AndroidRuntime"):
		return false
	var runtime = Engine.get_singleton("AndroidRuntime")
	var context = runtime.getApplicationContext() if runtime else null
	if context == null:
		return false
	var settings = JavaClassWrapper.wrap("android.provider.Settings$System")
	if settings == null:
		return false
	var value = settings.getString(context.getContentResolver(), "firebase.test.lab")
	if value != null and str(value) == "true":
		_lab_cache = 1
	return _lab_cache == 1


static func _random_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var s := ""
	for i in 24:
		s += "0123456789abcdefghijklmnopqrstuvwxyz"[rng.randi_range(0, 35)]
	return s
