extends Node
# --test-move: bewegt die erste eigene Einheit und beendet mit Exit 0, wenn sie ankommt.

const WorldState := preload("res://state/world_state.gd")
const DISTANCE := 400.0
const ARRIVED := 80.0
const TIMEOUT := 90.0

var state: WorldState
var send_move: Callable  # (unit, target) -> Befehls-id
var unit := -1
var target := Vector3.ZERO
var command := ""
var accepted := false
var time := 0.0
var report := 0.0
var done := false

func setup(world: WorldState, send: Callable) -> void:
	state = world
	send_move = send

func on_accepted(id: String) -> void:
	if id == command:
		accepted = true

func on_failed(id: String, code: String) -> void:
	if id == command:
		finish(false, "Fehler " + code)

func finish(ok: bool, text: String) -> void:
	if done:
		return
	done = true
	print("TEST %s: %s" % ["OK" if ok else "FAIL", text])
	get_tree().quit(0 if ok else 1)

func _process(delta: float) -> void:
	if done:
		return
	time += delta
	if unit < 0:
		_start()
		return
	if not state.units.has(unit):
		finish(false, "Einheit verschwunden")
		return
	var pos := state.position_of(unit)
	var rest := Vector2(pos.x - target.x, pos.z - target.z).length()
	report += delta
	var arrived := accepted and rest <= ARRIVED
	if report >= 1.0 or arrived or time > TIMEOUT:
		report = 0.0
		print("TEST pos: frame=%d pos=%s rest=%.1f" % [state.frame, _fmt(pos), rest])
	if arrived:
		finish(true, "Ziel erreicht, Start-Rest %.1f, jetzt %.1f" % [DISTANCE, rest])
	elif time > TIMEOUT:
		finish(false, "Ziel nicht erreicht, rest=%.1f accepted=%s" % [rest, accepted])

func _start() -> void:
	var own := state.own_units()
	# Erst nach Spielstart: vorher nimmt die Engine keine Befehle an.
	if own.is_empty() or state.frame < 90:
		if time > TIMEOUT:
			finish(false, "keine eigene Einheit")
		return
	unit = own[0]
	var start := state.position_of(unit)
	var toward := Vector3(state.map_size.x / 2.0 - start.x, 0, state.map_size.y / 2.0 - start.z)
	toward = toward.normalized() if toward.length() > 1.0 else Vector3.RIGHT
	target = start + toward * DISTANCE
	state.select(unit)
	print("TEST start: unit=%d defid=%s frame=%d pos=%s" % [unit, state.units[unit].get("defid"), state.frame, _fmt(start)])
	command = send_move.call(unit, target)
	if command == "":
		finish(false, "Senden fehlgeschlagen")
		return
	print("TEST ziel: ", _fmt(target))
	time = 0.0

func _fmt(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]
