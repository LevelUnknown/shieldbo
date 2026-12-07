extends RefCounted
## The freeze recorder (D-139). Dai saw, twice on the web with a mouse, the crosshair and the shield stop following
## the mouse for 1-2 s while everything else kept moving, and it couldn't be reproduced. This watches the mouse on its
## way in and writes down each time it goes missing, so the next time he can press F3 (or open the game with ?fps)
## and send a screenshot of the panel. It only watches: it never changes aiming.
##
## An incident is one of:
##   GAME STALL        the game itself (or the browser tab) froze: a long frame, a long rAF gap or a long task
##   GAME UI ATE MOUSE a Control took the mouse moves for 0.5 s+ before they reached the game (which one is kept)
##   GODOT MISSED MOUSE the browser saw the mouse move for 0.5 s+ but no move reached Godot
##   BROWSER/MOUSE     no moves anywhere for 0.5 s+ (the browser saw none either, on the web), then the pointer
##                     turned up JUMP game px+ away (and, on the web, the browser's own pointer JUMP_CSS CSS px+)
## Units: Godot's mouse positions here are game px (the 720-wide view); the browser's are CSS px.
## The last MAX of them are kept with Save (section "diag"), so a reload doesn't lose them.
## Gameplay feeds it: saw_input() from _input (every real mouse move, before the GUI), saw_unhandled() from
## _unhandled_input (the moves that aim), tick() every frame while playing, and reset() whenever a gap is expected
## (paused, the mouse left the window, a new run).

const GAP := 0.5  # seconds without moves that count
const JUMP := 120.0  # game px the pointer must have jumped over such a gap (a fast flick after a rest can be ~60)
const JUMP_CSS := 60.0  # ...and, on the web, CSS px the browser's own pointer jumped between its moves either side
const STALL_FRAME := 0.25  # a frame (or rAF gap, or long tasks) this long means the game stalled
const MAX := 5
const POLL := 0.1  # the browser's numbers are read at most this often
# Installed once per page (web only): window-level capture listeners count the mouse's moves (a ring of their times),
# a requestAnimationFrame loop keeps the biggest gap between frames, and a PerformanceObserver adds up long tasks.
const JS := """
if (!window.__sbDiag) { (function () {
  var d = {moves: 0, lastMoveT: 0, lastX: 0, lastY: 0, rafGap: 0, longMs: 0, ring: new Float64Array(256),
    rx: new Float64Array(256), ry: new Float64Array(256), ri: 0};
  var ev = window.PointerEvent ? 'pointermove' : 'mousemove';
  window.addEventListener(ev, function (e) {
    if (ev === 'pointermove' && e.pointerType !== 'mouse') return;  // a finger or a pen: not the mouse
    d.moves++; d.lastMoveT = performance.now(); d.lastX = e.clientX; d.lastY = e.clientY;
    d.ring[d.ri] = d.lastMoveT; d.rx[d.ri] = e.clientX; d.ry[d.ri] = e.clientY; d.ri = (d.ri + 1) % 256;
  }, {capture: true, passive: true});
  var last = performance.now();
  function frame(t) { var g = t - last; last = t; if (g > d.rafGap) d.rafGap = g; requestAnimationFrame(frame); }
  requestAnimationFrame(frame);
  try { new PerformanceObserver(function (l) { l.getEntries().forEach(function (e) { d.longMs = Math.max(d.longMs, e.duration); }); })
    .observe({entryTypes: ['longtask']}); } catch (e) {}
  d.read = function () {
    var r = [d.moves, d.lastMoveT, d.lastX, d.lastY, d.rafGap, d.longMs, performance.now()].join(',');
    d.rafGap = 0; d.longMs = 0; return r;
  };
  d.between = function (a, b) { var n = 0; for (var i = 0; i < 256; i++) { if (d.ring[i] >= a && d.ring[i] <= b) n++; } return n; };
  // The browser's own jump (CSS px) from its last move before time a to its first move after time b (-1: unknown)
  d.jump = function (a, b) {
    var pi = -1, ni = -1;
    for (var i = 0; i < 256; i++) {
      var t = d.ring[i]; if (t <= 0) continue;
      if (t < a && (pi < 0 || t > d.ring[pi])) pi = i;
      if (t > b && (ni < 0 || t < d.ring[ni])) ni = i;
    }
    if (pi < 0 || ni < 0) return -1;
    return Math.hypot(d.rx[ni] - d.rx[pi], d.ry[ni] - d.ry[pi]);
  };
  window.__sbDiag = d;
})(); }
"""

var incidents: Array = []  # newest last: {type, wave, t, ms, jump, fps, at, ui}
var js := false  # the browser side is there (web)
var _in_t := -1.0  # when the last real mouse move reached the game (_input), seconds...
var _in_pos := Vector2.ZERO  # ...and where (game px)
var _un_t := -1.0  # ...and the last one that got through to aiming (_unhandled_input)
var _un_pos := Vector2.ZERO
var _frame_max := 0.0  # the longest frame since the last move
var _js_raf_max := 0.0  # the browser's longest rAF gap (ms) since the last move...
var _js_long := 0.0  # ...and its single longest long task (ms)
var _mouse_seen := false  # a real mouse has moved (phones: never, so the browser is never asked anything)
var _js_moves := 0
var _js_last_move := 0.0  # performance.now() of the browser's last mouse move
var _js_offset := 0.0  # performance.now() - our clock (ms), from the last read
var _poll := 0.0
var _open: Dictionary = {}  # an incident still going on (UI ate the mouse, or Godot is missing moves)


func _init() -> void:
	incidents = Save.get_val("diag", "freezes", [])
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		JavaScriptBridge.eval(JS, true)
		js = true


func clear() -> void:
	incidents = []
	_open = {}
	reset()
	Save.put("diag", "freezes", incidents)


## A gap is expected from here (paused, the mouse left the window, a new run): start watching afresh.
func reset() -> void:
	_in_t = -1.0
	_un_t = -1.0
	_open = {}
	_frame_max = 0.0
	_js_raf_max = 0.0
	_js_long = 0.0


func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


## A real mouse move reached the game (_input, before the GUI). wave and run_t only label an incident.
func saw_input(pos: Vector2, wave: int, run_t: float) -> void:
	var t := now()
	_mouse_seen = true
	if _open.get("type", "") == "GODOT MISSED MOUSE":
		# Moves reach Godot again, however small the move: the incident lasted until now
		_close(t, pos.distance_to(_in_pos), "GAME STALL" if _stalled() else "")
	elif _in_t >= 0.0 and t - _in_t >= GAP and pos.distance_to(_in_pos) >= JUMP:
		var kind := ""
		if _stalled():
			kind = "GAME STALL"
		elif not js:
			kind = "BROWSER/MOUSE"  # (native: no browser numbers to tell otherwise)
		elif _browser_moves(_in_t, t) >= 3:
			kind = "GODOT MISSED MOUSE"  # the browser saw the mouse move through the gap; Godot didn't
		elif _browser_jump(_in_t, t) >= JUMP_CSS:
			kind = "BROWSER/MOUSE"  # nobody saw a move, and the browser's own pointer jumped too
		# (else: the browser saw a small move: a fast flick arriving in one frame, not a freeze)
		if kind != "":
			_add(kind, wave, run_t, t - _in_t, pos.distance_to(_in_pos), "")
	_in_t = t
	_in_pos = pos
	_frame_max = 0.0
	_js_raf_max = 0.0
	_js_long = 0.0


## A real mouse move got through to aiming (_unhandled_input).
func saw_unhandled(pos: Vector2) -> void:
	var t := now()
	if _open.get("type", "") == "GAME UI ATE MOUSE":
		_close(t, pos.distance_to(_un_pos), "")
	_un_t = t
	_un_pos = pos


## Every frame while playing. hovered: the Control under the mouse now (or null).
## The game (or the tab) froze during the quiet spell: a long frame, a long rAF gap or one long task.
func _stalled() -> bool:
	return _frame_max >= STALL_FRAME or _js_raf_max >= STALL_FRAME * 1000.0 or _js_long >= STALL_FRAME * 1000.0


func tick(dt: float, wave: int, run_t: float, hovered: Control) -> void:
	_frame_max = maxf(_frame_max, dt)
	var t := now()
	# Moves keep arriving but none get through to aiming: a Control is eating them (a button doing that is expected:
	# the normal pointer shows over it, D-132)
	if _open.is_empty() and _in_t >= 0.0 and _un_t >= 0.0 and _in_t - _un_t >= GAP and t - _in_t < 0.2 \
			and not (hovered is BaseButton):
		var ui := "?" if hovered == null else "%s (%s)" % [hovered.name, hovered.get_class()]
		_open = _add("GAME UI ATE MOUSE", wave, run_t, _in_t - _un_t, 0.0, ui)
	if not js or not _mouse_seen:
		return  # (a phone never has a real mouse: the browser is never asked)
	_poll -= dt
	if _poll > 0.0:
		return
	_poll = POLL
	var r := str(JavaScriptBridge.eval("window.__sbDiag ? window.__sbDiag.read() : ''", true)).split(",")
	if r.size() < 7:
		return
	_js_moves = int(r[0])
	_js_last_move = float(r[1])
	_js_raf_max = maxf(_js_raf_max, float(r[4]))
	_js_long = maxf(_js_long, float(r[5]))
	_js_offset = float(r[6]) - t * 1000.0
	# The browser sees the mouse moving, but no move has reached Godot for GAP: write it down now (it's finished,
	# with its real length, when moves come back)
	if _open.is_empty() and _in_t >= 0.0 and t - _in_t >= GAP and _js_last_move - (_in_t * 1000.0 + _js_offset) > GAP * 1000.0 \
			and _browser_moves(_in_t, t) >= 5:
		_open = _add("GODOT MISSED MOUSE", wave, run_t, t - _in_t, 0.0, "")


## The browser's mouse moves between two of our times (with 0.1 s of slack at each end for timing).
func _browser_moves(from: float, to: float) -> int:
	if not js:
		return 0
	var a := from * 1000.0 + _js_offset + 100.0
	var b := to * 1000.0 + _js_offset - 100.0
	if b <= a:
		return 0
	return int(JavaScriptBridge.eval("window.__sbDiag ? window.__sbDiag.between(%f, %f) : 0" % [a, b], true))


## The browser's own pointer jump (CSS px) across a quiet spell between two of our times (-1: unknown).
func _browser_jump(from: float, to: float) -> float:
	var a := from * 1000.0 + _js_offset + 100.0
	var b := to * 1000.0 + _js_offset - 100.0
	return float(JavaScriptBridge.eval("window.__sbDiag ? window.__sbDiag.jump(%f, %f) : -1" % [a, b], true))


func _add(kind: String, wave: int, run_t: float, secs: float, jump: float, ui: String) -> Dictionary:
	var e := {"type": kind, "wave": wave, "t": snappedf(run_t, 0.1), "ms": roundi(secs * 1000.0), "jump": roundi(jump),
		"fps": Engine.get_frames_per_second(), "at": Time.get_datetime_string_from_system(), "ui": ui}
	incidents.append(e)
	while incidents.size() > MAX:
		incidents.pop_front()
	Save.put("diag", "freezes", incidents)
	return e


## An incident that was going on is over: its real length, the jump, and (Godot missed moves) what it turned out to be.
func _close(t: float, jump: float, kind: String) -> void:
	var start := _in_t if _open["type"] == "GODOT MISSED MOUSE" else _un_t
	_open["ms"] = roundi((t - start) * 1000.0)
	_open["jump"] = roundi(jump)
	if kind == "GAME STALL":
		_open["type"] = kind
	_open = {}
	Save.put("diag", "freezes", incidents)


## The panel's lines, newest first, at most `most` incidents: "W2 0:41  1.4s  BROWSER/MOUSE  jump 230px  fps 120"
## (the jump in game px).
func lines(most: int = MAX) -> PackedStringArray:
	var out := PackedStringArray()
	for i in range(incidents.size() - 1, maxi(-1, incidents.size() - 1 - most), -1):
		var e: Dictionary = incidents[i]
		var t := int(e.get("t", 0.0))
		var s := "W%d %d:%02d  %.1fs  %s  jump %dpx  fps %d" % [int(e.get("wave", 0)), t / 60, t % 60,
			float(e.get("ms", 0)) / 1000.0, e.get("type", "?"), int(e.get("jump", 0)), int(e.get("fps", 0))]
		out.append(s)
		if str(e.get("ui", "")) != "":
			out.append("      under " + str(e["ui"]))  # which Control ate the moves, on its own line
	if out.is_empty():
		out.append("No freezes recorded")
	return out
