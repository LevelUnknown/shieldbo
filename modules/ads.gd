extends Node
## (Module "ads", from Stardust Salvage's ads.gd.) Rewarded videos with Google AdMob (plugin by Poing Studios).
## Only on the Android app (and in the Godot editor, where the plugin shows a pretend ad). Everywhere else
## (web, PC) there are no ads and rewards are simply given. Use it through Services.rewarded(kind, done).
## Flow on Android: ask for consent (Google's pop-up, only shown in Europe/UK/Switzerland), start the ads SDK,
## then keep one video ready for each reward kind in Config.AD_UNITS.
## Lessons kept from Salvage: never load before the SDK is ready (it crashed, 1.0.2); a loaded video goes
## stale after about an hour (drop and reload it); failed loads retry with a growing wait; a missing video
## never punishes the player (the reward is given "free"); let go of the plugin's callbacks on exit.

signal no_video  # a video was asked for but none was ready: the reward was given free (the game can say so)

const TEST_UNIT := "ca-app-pub-3940256099942544/5224354917"  # Google's sample rewarded unit
const TEST_FILE := "user://test_ads.cfg"  # this device has been in test mode: test videos only, for good
const RETRY_SECS := 30.0  # a video that failed to load is tried again after this; each failure in a row doubles it
const RETRY_MAX_SECS := 600.0
const MAX_AGE_SECS := 50.0 * 60.0  # a loaded video is only good for about an hour
const CHECK_SECS := 60.0

var enabled := false  # ads exist on this device
var started := false  # consent asked and the SDK asked to start
var sdk_ready := false  # the SDK finished starting: only now may videos load
var no_ads := false  # "Remove Ads" bought: rewards without watching, and no ads SDK at all
var showing := false  # a video is on screen right now
var test_ads := false
var _ads := {}  # kind -> RewardedAd, loaded and ready
var _loading := {}
var _loaded_at := {}
var _fails := {}
var _retry_waiting := {}
var _earned := false
var _done: Callable


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if bool(Config.MODULES.get("shop", false)):
		var ShopScript: GDScript = load("res://modules/shop.gd")
		no_ads = ShopScript.saved_owned()
		Services.shop = ShopScript.new()
		Services.shop.name = "Shop"
		add_child(Services.shop)
	enabled = Engine.has_singleton("PoingGodotAdMob") or OS.has_feature("editor")
	test_ads = Config.ADMOB_TEST or FileAccess.file_exists(TEST_FILE)
	if not enabled or no_ads:
		return
	_begin()


func _exit_tree() -> void:
	# Let go of the videos and the plugin's saved callbacks first: left to the very end of shutdown they
	# crashed the engine on PC ("double free or corruption", Salvage 1.0.48).
	for k in _ads.keys():
		_ads[k].destroy()
	_ads.clear()
	MobileAds._current_on_initialization_complete_listener = null
	MobileAds._current_on_ad_inspector_closed_listener = null
	UserMessagingPlatform.active_consent_form = null
	UserMessagingPlatform._on_consent_form_load_success_listener_callback = null
	UserMessagingPlatform._on_consent_form_load_failure_listener_callback = null
	UserMessagingPlatform._on_privacy_options_form_dismissed_callback = null


func _begin() -> void:
	if OS.get_name() == "Android":
		_ask_consent()
		get_tree().create_timer(10.0).timeout.connect(_start)  # never wait forever for the consent step
	else:
		_start()  # editor: no consent step, pretend ads only


# ---------------------------------------------------------------- what the game asks
func wants_video(_kind: String) -> bool:
	return enabled and not no_ads


func set_no_ads(on: bool) -> void:
	no_ads = on
	if not on and enabled and not started:
		_begin()


func show_video(kind: String, done: Callable) -> void:
	# Play a video, then done(result): "earned" (watched it), "skipped" (closed it early), or "free"
	# (no ads here, or no video could load: never punish the player for that).
	if not wants_video(kind) or showing:
		done.call("free" if not showing else "skipped")
		return
	var ad: RewardedAd = _ads.get(kind)
	if ad != null and _is_stale(kind):
		_drop(kind)
		ad = null
	if ad == null:
		_load(kind)
		no_video.emit()
		done.call("free")
		return
	_ads.erase(kind)
	_loaded_at.erase(kind)
	showing = true
	get_tree().paused = true  # the game stands still while the video plays
	_earned = false
	_done = done
	var cb := FullScreenContentCallback.new()
	cb.on_ad_dismissed_full_screen_content = func() -> void: _finish(kind, ad, false)
	cb.on_ad_failed_to_show_full_screen_content = func(_err: AdError) -> void: _finish(kind, ad, true)
	ad.full_screen_content_callback = cb
	var reward := OnUserEarnedRewardListener.new()
	reward.on_user_earned_reward = func(_item: RewardedItem) -> void: _earned = true
	ad.show(reward)


func privacy_button_needed() -> bool:
	if not enabled or OS.get_name() != "Android":
		return false
	return UserMessagingPlatform.consent_information.get_privacy_options_requirement_status() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED


func show_privacy_choices() -> void:
	if enabled and OS.get_name() == "Android":
		UserMessagingPlatform.show_privacy_options_form(func(_err) -> void: pass)


func set_test_ads(on: bool) -> void:
	# A hidden test mode (e.g. tap the title 5 times): Google's test videos only on this device, for good
	if not on or test_ads:
		return
	test_ads = true
	var f := FileAccess.open(TEST_FILE, FileAccess.WRITE)
	if f:
		f.store_string("1")
		f.close()
	for kind in _ads.keys():
		_drop(kind)


# ---------------------------------------------------------------- consent and start
func _ask_consent() -> void:
	var params := ConsentRequestParameters.new()
	params.tag_for_under_age_of_consent = false  # set true if the game is for children (Play target audience)
	UserMessagingPlatform.consent_information.update(params, _on_consent_info, func(_err) -> void: _start())


func _on_consent_info() -> void:
	var info := UserMessagingPlatform.consent_information
	if info.get_is_consent_form_available() and info.get_consent_status() == ConsentInformation.ConsentStatus.REQUIRED:
		UserMessagingPlatform.load_consent_form(
			func(form: ConsentForm) -> void: form.show(func(_err) -> void: _start()),
			func(_err) -> void: _start())
	else:
		_start()


func _start() -> void:
	if started:
		return
	started = true
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = func(_status: InitializationStatus) -> void: _on_sdk_ready()
	MobileAds.initialize(listener)


func _on_sdk_ready() -> void:
	if sdk_ready:
		return
	sdk_ready = true
	for kind in Config.AD_UNITS:
		_load(kind)
	var check := Timer.new()
	check.wait_time = CHECK_SECS
	check.timeout.connect(_refresh_stale)
	add_child(check)
	check.start()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_refresh_stale()


# ---------------------------------------------------------------- loading videos
func _unit(kind: String) -> String:
	var real := str(Config.AD_UNITS.get(kind, ""))
	return TEST_UNIT if test_ads or real == "" else real


func _is_stale(kind: String) -> bool:
	return Time.get_unix_time_from_system() - float(_loaded_at.get(kind, 0.0)) > MAX_AGE_SECS


func _drop(kind: String) -> void:
	var old: RewardedAd = _ads.get(kind)
	_ads.erase(kind)
	_loaded_at.erase(kind)
	if old != null:
		old.destroy()
	_load(kind)


func _refresh_stale() -> void:
	if not sdk_ready or showing:
		return
	for kind in _ads.keys():
		if _is_stale(kind):
			_drop(kind)


func _load(kind: String) -> void:
	if not sdk_ready or no_ads or _ads.has(kind) or _loading.get(kind, false):
		return
	_loading[kind] = true
	var unit := _unit(kind)
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd) -> void:
		_loading[kind] = false
		if unit != _unit(kind):  # test mode switched while it loaded: never keep a real video in test mode
			ad.destroy()
			_load(kind)
			return
		_fails[kind] = 0
		_ads[kind] = ad
		_loaded_at[kind] = Time.get_unix_time_from_system()
	cb.on_ad_failed_to_load = func(_err: LoadAdError) -> void:
		_loading[kind] = false
		_fails[kind] = int(_fails.get(kind, 0)) + 1
		_retry_later(kind)
	RewardedAdLoader.new().load(unit, AdRequest.new(), cb)


static func retry_delay(fails: int) -> float:
	return minf(RETRY_SECS * pow(2.0, maxi(0, fails - 1)), RETRY_MAX_SECS)


func _retry_later(kind: String) -> void:
	if _retry_waiting.get(kind, false):
		return
	_retry_waiting[kind] = true
	get_tree().create_timer(retry_delay(int(_fails.get(kind, 1)))).timeout.connect(func() -> void:
		_retry_waiting[kind] = false
		_load(kind))


func _finish(kind: String, ad: RewardedAd, failed: bool) -> void:
	await get_tree().create_timer(0.3, true, false, true).timeout  # the reward message can arrive just after the close
	showing = false
	get_tree().paused = false
	ad.destroy()
	var result := "earned" if _earned else ("free" if failed else "skipped")
	if result == "free":
		no_video.emit()
	_load(kind)  # the next one
	if _done.is_valid():
		_done.call(result)
