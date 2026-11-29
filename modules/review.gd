extends Node
## (Module "review", from Stardust Salvage's review.gd.) Google Play's in-app review: the "Rate this game"
## sheet, shown inside the game. Android app only. Asked at a happy, calm moment (Services.game_finished asks
## after a NEW BEST). At most Config.REVIEW_MAX_ASKS times, Config.REVIEW_GAP_DAYS apart. Google decides whether
## the sheet really shows (it limits how often, and never tells the app), so an ask only means "we asked".
## The library comes in on export through addons/inapp_review (Maven). The calls go through Godot's
## JavaClassWrapper on Android's UI thread; the game thread only checks the answer (no Java callbacks).

signal result(text: String)  # test mode: what happened ("REVIEW: ASKED", or why not)

const SAVE_PATH := "user://review.cfg"
const GIVE_UP_SECS := 10.0
const AnalyticsScript = preload("res://modules/analytics.gd")

var asks := 0
var last_ask := 0
var busy := false

var _runtime
var _activity
var _lock := Mutex.new()  # _manager, _task, _err are written on Android's UI thread
var _manager
var _task
var _err := ""
var _waited := 0.0
var _test := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		asks = int(cfg.get_value("review", "asks", 0))
		last_ask = int(cfg.get_value("review", "last", 0))


func available() -> bool:
	return OS.get_name() == "Android" and Engine.has_singleton("AndroidRuntime")


func due() -> bool:
	return asks < Config.REVIEW_MAX_ASKS and Time.get_unix_time_from_system() - last_ask >= Config.REVIEW_GAP_DAYS * 86400


func moment(test: bool = false) -> void:
	if busy:
		return
	if not available():
		if test:
			result.emit("REVIEW: ANDROID ONLY")
		return
	if not test and (not due() or AnalyticsScript.on_test_lab()):
		return
	if Services.ads and Services.ads.showing:
		return
	_runtime = Engine.get_singleton("AndroidRuntime")
	_activity = _runtime.getActivity() if _runtime else null
	if _activity == null:
		if test:
			result.emit("REVIEW: NO ACTIVITY")
		return
	busy = true
	_test = test
	_waited = 0.0
	_lock.lock()
	_manager = null
	_task = null
	_err = ""
	_lock.unlock()
	_on_ui(_request)
	set_process(true)


func _on_ui(f: Callable) -> void:
	_activity.runOnUiThread(_runtime.createRunnableFromGodotCallable(f))


func _request() -> void:
	var factory = JavaClassWrapper.wrap("com.google.android.play.core.review.ReviewManagerFactory")
	var manager = factory.create(_activity) if factory else null
	var task = manager.requestReviewFlow() if manager else null
	var ex = JavaClassWrapper.get_exception()
	_lock.lock()
	_manager = manager
	_task = task
	if task == null:
		_err = "NO LIBRARY" if factory == null else ("ERROR " + str(ex) if ex else "NO TASK")
	_lock.unlock()


func _process(delta: float) -> void:
	_waited += delta
	_lock.lock()
	var task = _task
	var err := _err
	_lock.unlock()
	if err != "":
		_done("REVIEW: " + err)
		return
	if task == null or not task.isComplete():
		if _waited > GIVE_UP_SECS:
			_done("REVIEW: NO ANSWER")
		return
	if not task.isSuccessful():
		_done("REVIEW: NOT NOW " + str(task.getException()))
		return
	var info = task.getResult()
	var manager = _manager
	var activity = _activity
	if info == null or manager == null:
		_done("REVIEW: NO INFO")
		return
	_on_ui(func() -> void:
		manager.launchReviewFlow(activity, info))
	asks += 1
	last_ask = int(Time.get_unix_time_from_system())
	var cfg := ConfigFile.new()
	cfg.set_value("review", "asks", asks)
	cfg.set_value("review", "last", last_ask)
	cfg.save(SAVE_PATH)
	_done("REVIEW: ASKED")


func _done(text: String) -> void:
	set_process(false)
	busy = false
	print(text)  # (logcat)
	if _test:
		result.emit(text)
