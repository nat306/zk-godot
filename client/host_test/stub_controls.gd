extends Node
# Nachbau der Teile von input/controls.gd, die der Host benutzt; merkt sich die Aufrufe.

signal mode_changed

var order := ""
var placement := {"def": ""}
var where := "global"
var calls: Array = []
var settings: RefCounted = null

var scrolling := false
var interface_hidden := false
var ground_builds := {}  # as commands.gd

func preselection() -> Array:
	return []

func area_circle() -> Dictionary:
	return {}

func hovered_unit() -> int:
	return -1

func highlight(ids: Array) -> void:
	if not ids.is_empty():
		calls.append(["highlight", ids])

func set_camera_smoothness(_seconds: float) -> void:
	pass

func set_middle_scroll(_on: bool) -> void:
	pass

func set_confined(_on: bool) -> void:
	pass

func set_interface_hidden(on: bool) -> void:
	interface_hidden = on

func context() -> String:
	return where

# No stored input options (widget behaviour reads them at load).
func option(_key: String) -> Variant:
	return null

func start_order(type: String) -> void:
	calls.append(["order", type])
	order = type
	mode_changed.emit()

func start_build(def: String) -> void:
	calls.append(["build", def])

func cancel_mode() -> void:
	calls.append(["cancel"])
	order = ""
	mode_changed.emit()

func factory(def: String, anzahl: int, remove := false, behind := false) -> void:
	calls.append(["factory", def, anzahl, remove, behind])
