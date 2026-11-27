extends "res://widgets/host/api_widget.gd"
# Menueleiste und Esc-Menue nach dem EPIC-Menue: Knopf rechts neben Spieluhr und Pause, Menue mit
# Weiterspielen, "Maus festhalten" und Beenden samt Rueckfrage. Tasten wie ZK: F10 und Shift+Escape oeffnen
# und schliessen, Ctrl+Shift+Escape beendet sofort. Escape ohne Zusatztaste gehoert dem Menue nur, wenn es
# nichts abzubrechen gibt (keine Zielwahl oder Platzierung) und das Menue offen oder nichts gewaehlt ist;
# sonst behaelt die Taste ihre Bedeutung (input/controls.gd).

const View := preload("res://widgets/menu/panel.gd")
const GRAB := "maus_festhalten"

var panel: View
var page := ""  # "" zu, "menu", "confirm"

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.button_pressed.connect(_toggle)
	panel.resumed.connect(_show.bind(""))
	panel.grab_toggled.connect(func(): api.set_setting(GRAB, not _grab()))
	panel.quit_asked.connect(_show.bind("confirm"))
	panel.declined.connect(_show.bind(""))
	panel.confirmed.connect(_quit)
	api.bind("menu.toggle", _toggle)
	api.bind("menu.escape", _toggle)  # in der Rueckfrage heisst es Nein
	api.bind("menu.quitforce", _quit)
	api.state.selection_changed.connect(_claim_escape)
	api.mode_changed.connect(_claim_escape)
	api.keys_changed.connect(_refresh)
	api.setting_changed.connect(_on_setting)
	_apply_grab()
	_show("")

func stop() -> void:
	if api.intents != null:
		api.intents.confine_mouse(false)

func _grab() -> bool:
	return api.setting(GRAB) != false

func _apply_grab() -> void:
	if api.intents != null:
		api.intents.confine_mouse(_grab())

func _on_setting(_key: String) -> void:
	_apply_grab()
	_refresh()

func _show(next: String) -> void:
	page = next
	_claim_escape()
	_refresh()

func _refresh() -> void:
	panel.show_page(page, _grab(), api.key_label("menu.toggle"))

func _claim_escape() -> void:
	var mode: Dictionary = api.mode()
	api.enable_key("menu.escape", mode["order"] == "" and mode["build"] == ""
		and (page != "" or api.state.selected.is_empty()))

func _toggle() -> void:
	_show("menu" if page == "" else "")

func _quit() -> void:
	if api.intents != null:
		api.intents.quit()
