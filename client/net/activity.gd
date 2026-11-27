extends Node
# Lebenszeichen fuer den ZK-Lag-Monitor (protocol/PROTOCOL.md, afk): Die Engine sieht Eingaben in Godot nicht
# und hielte den Spieler sonst fuer abwesend. Gemeldet wird nur auf echte Eingabe (Taste, Maustaste, Mausrad,
# Mausbewegung, Geste), hoechstens alle INTERVAL_MS; ohne Eingabe nie, auch nicht nachtraeglich.

const WorldState := preload("res://state/world_state.gd")
const INTERVAL_MS := 2000  # weit unter den 38 s, nach denen game_lagmonitor.lua auf abwesend stellt

var send := Callable()  # func(msg: Dictionary) -> bool
var clock := func() -> int: return Time.get_ticks_msec()  # fuer Tests ersetzbar
var _next := 0  # ab dieser Uhrzeit darf wieder gemeldet werden

func _input(event: InputEvent) -> void:
	if not is_activity(event) or not send.is_valid():
		return
	var now: int = clock.call()
	# Nicht gesendet (keine Verbindung): die naechste Eingabe versucht es sofort wieder.
	if now >= _next and send.call({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "afk"}):
		_next = now + INTERVAL_MS

static func is_activity(event: InputEvent) -> bool:
	if event is InputEventKey or event is InputEventMouseButton:
		return event.is_pressed()
	if event is InputEventMouseMotion:
		return event.relative != Vector2.ZERO
	return event is InputEventGesture
