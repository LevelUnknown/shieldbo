extends Node
## (Module "leaderboard", from Stardust Salvage's leaderboard.gd.) Global scores with a made-up player name.
## Names are built only from the kid-friendly words below: players can re-roll but never type one. The server
## should check the words too (keep the lists the same as in your worker). Editor and debug builds use the
## "_test" boards, so testing never shows on the real ones. Server endpoints (Config.API_BASE):
##   POST /api/score {i, n, b, s, ...extra}   POST /api/board {b, n, i}   POST /api/pilot {i, n}
## Stardust Salvage's worker.js (Cloudflare) implements these; copy and trim it for a new game.

signal posted(rank: int)  # a score post finished: your world rank, or 0 if it didn't work (the game over card listens)

# Shieldbo's soldier-style words (D-113): army ranks and call signs, all kid-safe. The server's worker must use the
# same lists (it rejects any name with a word it doesn't know), so change both together.
const NAMES := [
	[["Sergeant", "Private", "Corporal", "Major", "Captain", "Ranger", "Commando", "Rookie"],
		["Viper", "Falcon", "Cobra", "Thunder", "Blaze", "Wolf", "Hawk", "Tank", "Rocket", "Bolt"]],
	[["Steel", "Lucky", "Brave", "Rapid", "Mighty", "Silent", "Bold", "Iron"],
		["Badger", "Rhino", "Eagle", "Bear", "Bulldog", "Panther", "Shark", "Moose", "Otter", "Fox"]],
]
const SAVE_PATH := "user://player.cfg"
const AnalyticsScript = preload("res://modules/analytics.gd")

var install_id := ""
var player := ""  # the player's name (saved)
var test := false
var my_rank := 0
var posting := false  # a score post is on its way (the game over card keeps a line for the rank)
var post_rank := 0  # the rank from the last score post (0 = waiting, failed, or none yet)
var rng := RandomNumberGenerator.new()
var _last_post_ms := -100000  # the server takes one score per player every 10 s (this is when the latest slot starts)
var _post_seq := 0  # counts score posts: only the newest one may tell the game over card its rank


func setup(id: String) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	install_id = id
	test = OS.is_debug_build() or AnalyticsScript.on_test_lab()
	rng.randomize()
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		player = str(cfg.get_value("player", "name", ""))
	if player == "":
		player = random_name()
		_save()


func random_name() -> String:
	var st: Array = NAMES[rng.randi_range(0, NAMES.size() - 1)]
	var a: Array = st[0]
	var b: Array = st[1]
	return "%s %s %d" % [a[rng.randi_range(0, a.size() - 1)], b[rng.randi_range(0, b.size() - 1)], rng.randi_range(1, 99)]


func board_id(board: String) -> String:
	return board + ("_test" if test else "")


func post_score(board: String, score: int, extra: Dictionary, done: Callable) -> void:
	if Config.API_BASE == "":
		done.call({})
		return
	_post_seq += 1
	var seq := _post_seq
	posting = true
	post_rank = 0
	# Take this post's slot now, before waiting, so a post that starts during the wait queues behind it instead of
	# working out the same wait and going out at the same moment (the server would refuse one of them)
	var now := Time.get_ticks_msec()
	var wait := 11000 - (now - _last_post_ms)
	_last_post_ms = now + maxi(wait, 0)
	if wait > 0:
		await get_tree().create_timer(wait / 1000.0, true, false, true).timeout
	var body := {"i": install_id, "n": player, "b": board_id(board), "s": score,
		"v": str(ProjectSettings.get_setting("application/config/version", "")), "p": AnalyticsScript.platform()}
	body.merge(extra)
	_request("/api/score", body, func(code: int, data: Dictionary) -> void:
		if code == 409 and data.get("taken", false):  # another player has this name: pick a new one, try once more
			player = random_name()
			_save()
			body["n"] = player
			_request("/api/score", body, func(c2: int, d2: Dictionary) -> void:
				_posted(seq, d2 if c2 == 200 else {})
				done.call(d2 if c2 == 200 else {}))
		else:
			_posted(seq, data if code == 200 else {})
			done.call(data if code == 200 else {}))


func fetch_board(board: String, count: int, done: Callable) -> void:
	# done(data): data["rows"] = [{"rank", "name", "score"}...], data["me"] = your row (if any)
	_request("/api/board", {"b": board_id(board), "n": count, "i": install_id}, func(code: int, data: Dictionary) -> void:
		if code == 200 and data.get("me") is Dictionary:
			_note(data["me"])
		done.call(data if code == 200 else {}))


func new_name(done: Callable, tries: int = 3) -> void:
	# done(ok). With a server, the name is reserved there first so two players never share one. Without a server
	# (API_BASE "", before it exists) there is nothing to reserve against: just roll a different name here, so the
	# button still works offline. The server checks it when the first score is posted (409 = taken: re-rolled then).
	if Config.API_BASE == "":
		var fresh := random_name()
		while fresh == player:
			fresh = random_name()
		player = fresh
		_save()
		done.call(true)
		return
	var nm := random_name()
	_request("/api/pilot", {"i": install_id, "n": nm}, func(code: int, _data: Dictionary) -> void:
		if code == 200:
			player = nm
			_save()
			done.call(true)
		elif code == 409 and tries > 1:
			new_name(done, tries - 1)
		else:
			done.call(false))


func _note(r: Dictionary) -> void:
	if r.get("rank") != null:
		my_rank = int(r["rank"])


func _posted(seq: int, r: Dictionary) -> void:
	# The end of a score post, worked or not: the game over card is waiting to show "World rank #N" or nothing.
	# An older post's answer still counts as your rank, but only the newest post speaks to the card: otherwise a
	# late answer for the last game could end the wait for this one
	_note(r)
	if seq != _post_seq:
		return
	posting = false
	post_rank = int(r["rank"]) if r.get("rank") != null else 0
	posted.emit(post_rank)


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player)
	cfg.save(SAVE_PATH)


func _request(path: String, body: Dictionary, done: Callable) -> void:
	if install_id == "" or Config.API_BASE == "":
		done.call(0, {})
		return
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	req.request_completed.connect(func(_r: int, code: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
		req.queue_free()
		var data = JSON.parse_string(raw.get_string_from_utf8())
		done.call(code, data if data is Dictionary else {}))
	var err := req.request(Config.API_BASE + path, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		req.queue_free()
		done.call(0, {})
