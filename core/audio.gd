extends Node
## Autoload "Audio". Music and sound effects on their own buses (Music, SFX), following the Settings.
## Audio.sfx("click") plays res://assets/sounds/click.wav (or .ogg); a missing sound is simply skipped.
## Audio.music("res://assets/sounds/music.ogg") loops a song; Audio.vibrate(30) buzzes a phone (if allowed).

const SOUND_DIR := "res://assets/sounds/"
const VOICES := 8  # sound effects that can play at the same time

var _music: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}  # name -> AudioStream (or null when there is no such file)
var _last_ms := {}  # name -> when it last played (the same sound 30 times in one frame is just loud)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus and the pause screen still click
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.finished.connect(func() -> void: _music.play())  # loop any song, whatever its import settings
	add_child(_music)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_voices.append(p)
	Save.settings_changed.connect(apply_settings)
	apply_settings()


func apply_settings() -> void:
	_set_bus("Music", Save.music)
	_set_bus("SFX", Save.sfx)


func _set_bus(bus_name: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


func sfx(sound_name: String, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	var stream := _stream(sound_name)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(sound_name, -1000)) < 35:
		return
	_last_ms[sound_name] = now
	var p := _voices[_next]
	_next = (_next + 1) % VOICES
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()


func music(path: String) -> void:
	if path == "" or not ResourceLoader.exists(path):
		_music.stop()
		return
	var s: AudioStream = load(path)
	if _music.stream == s and _music.playing:
		return
	_music.stream = s
	_music.play()


func stop_music() -> void:
	_music.stop()


func vibrate(ms: int = 25) -> void:
	if Save.vibrate and (OS.has_feature("mobile") or OS.has_feature("web_android")):
		Input.vibrate_handheld(ms)


func _stream(sound_name: String) -> AudioStream:
	if _cache.has(sound_name):
		return _cache[sound_name]
	var found: AudioStream = null
	for ext in [".wav", ".ogg", ".mp3"]:
		if ResourceLoader.exists(SOUND_DIR + sound_name + ext):
			found = load(SOUND_DIR + sound_name + ext)
			break
	_cache[sound_name] = found
	return found
