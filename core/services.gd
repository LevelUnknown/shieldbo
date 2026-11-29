extends Node
## Autoload "Services". Starts only the optional modules switched on in Config.MODULES, and gives the rest of
## the game one simple way to use them that works whether they are on or off:
##   Services.rewarded("continue", func(result): ...)   result: "earned", "skipped" or "free" (no ads here)
##   Services.track("level_up", {"level": 4})           anonymous stats (nothing happens when off)
##   Services.ads / .shop / .review / .updater / .reminder / .analytics / .leaderboard   (null when off)
## A module that is off is never loaded, so its Android plugin isn't needed until you switch it on.

const PATHS := {
	"analytics": "res://modules/analytics.gd",
	"ads": "res://modules/ads.gd",
	"review": "res://modules/review.gd",
	"updater": "res://modules/updater.gd",
	"reminder": "res://modules/reminder.gd",
	"leaderboard": "res://modules/leaderboard.gd",
}

var ads: Node
var shop: Node  # made by the ads module (it has to know about a purchase before any ad loads)
var review: Node
var updater: Node
var reminder: Node
var analytics: Node
var leaderboard: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for key in PATHS:
		if bool(Config.MODULES.get(key, false)):
			var n: Node = load(PATHS[key]).new()
			n.name = key.capitalize().replace(" ", "")
			add_child(n)
			set(key, n)
	if analytics:
		analytics.setup(Save.install_id)
		analytics.send("open", {"first": Save.first_run})
	if leaderboard:
		leaderboard.setup(Save.install_id)


func on(module: String) -> bool:
	return get(module) != null


# ---------------------------------------------------------------- the simple calls
func rewarded(kind: String, done: Callable) -> void:
	# Show a rewarded video. Without ads (web, PC, module off, or Remove Ads bought) the reward is simply given.
	if ads == null:
		done.call("free")
		return
	ads.show_video(kind, done)


func wants_video(kind: String) -> bool:
	# Should a button say "watch a video"? false = the reward is free on this device
	return ads != null and ads.wants_video(kind)


func track(event: String, data: Dictionary = {}) -> void:
	if analytics:
		analytics.send(event, data)


func game_finished(result: Dictionary, new_best: bool) -> void:
	# main.gd calls this once per finished game
	track("game_over", {"score": int(result.get("score", 0)), "best": new_best})
	if reminder:
		reminder.game_finished()
	if review and new_best:
		review.moment()  # a happy moment: ask for a rating (Google decides whether it really shows)
	if leaderboard and int(result.get("score", 0)) > 0:
		leaderboard.post_score("all", int(result.get("score", 0)), {}, func(_r: Dictionary) -> void: pass)
