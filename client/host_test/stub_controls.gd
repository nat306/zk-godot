extends Node
# Nachbau der Teile von input/controls.gd, die der Host benutzt; merkt sich die Aufrufe.

signal mode_changed

var order := ""
var placement := {"def": ""}
var where := "global"
var calls: Array = []

func context() -> String:
	return where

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
