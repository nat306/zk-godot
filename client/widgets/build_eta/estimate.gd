extends RefCounted
# Time left of one construction or stockpile, as ZK gui_build_eta.lua estimates it from the progress seen. Build
# times are game seconds, stockpile times game frames. left: seconds, null while unknown; negative: being reclaimed.

var left = null
var negative := false
var _stockpile := false
var _first := true
var _time := 0.0
var _progress := 0.0
var _last = null  # previous raw estimate

func _init(time: float, progress: float, stockpile := false) -> void:
	_stockpile = stockpile
	_time = time
	_progress = progress

func sample(time: float, progress: float) -> void:
	var dt := time - _time
	var dp := progress - _progress
	if _stockpile:
		if dt < 30.0:
			return
		if dp <= 0.0:  # a missile was finished, or production stands still
			left = null
			_first = true
		elif _first:
			_first = progress <= 0.001
		else:
			_smooth(dt, (1.0 - progress) / (30.0 * dp / dt), false)
	else:
		if dt > 2.0:  # stood still: the old rate says nothing any more
			_first = true
			left = null
		if dt <= 0.5 or dp == 0.0:
			return
		var rate := dp / dt
		if _first:
			_first = progress <= 0.001
		elif rate > 0.0:
			_smooth(dt, (1.0 - progress) / rate, false)
		else:
			_smooth(dt, -progress / rate, true)
	_time = time
	_progress = progress

func _smooth(dt: float, estimate: float, falling: bool) -> void:
	if _last != null and dt < 2.0 and negative == falling:
		left = (estimate + _last - dt) / 2.0
	else:
		left = estimate
	negative = falling
	_last = estimate

# "m:ss", "?" while unknown.
static func text(seconds) -> String:
	if seconds == null:
		return "?"
	var whole := maxi(int(seconds), 0)
	return "%d:%02d" % [whole / 60, whole % 60]
