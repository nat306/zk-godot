extends "res://widgets/host/api_widget.gd"
# Menu bar and Esc menu after the EPIC menu: button to the right of game clock and pause, menu with resume,
# "confine mouse" and quit with confirmation. Keys as in ZK: F10 and Shift+Escape open and close
# (Shift+Escape also cancels, see _shift_escape), Ctrl+Shift+Escape quits at once. Escape without modifiers belongs to the menu only when there is nothing to
# cancel (no target selection or placement) and the menu is open or nothing is selected; otherwise the key
# keeps its meaning (input/controls.gd). A running command line is cancelled first even then. While the
# application has no focus the pointer is free.

const View := preload("res://widgets/menu/panel.gd")
const GRAB := "confine_mouse"

var panel: View
var page := ""  # "" closed, "menu", "confirm"
var focused := true  # application focus; without it nothing confines the pointer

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
	api.bind("menu.shiftescape", _shift_escape)
	api.bind("menu.escape", _escape)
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

# Not every system releases the confinement itself when switching applications (macOS).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		focused = what == NOTIFICATION_APPLICATION_FOCUS_IN
		if api != null:
			_apply_grab()

func _grab() -> bool:
	return api.setting(GRAB) != false

func _apply_grab() -> void:
	if api.intents != null:
		api.intents.confine_mouse(focused and _grab())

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

# With the interface hidden (widgets/hud_hide) the menu would open unseen: show the interface and the menu.
func _toggle() -> void:
	if api.intents != null and api.intents.interface_hidden():
		api.intents.hide_interface(false)
		_show("menu")
		return
	_show("menu" if page == "" else "")

# Shift+Escape (ZK) opens and closes, and cancels like Escape without this widget: a running drag gesture,
# otherwise target selection or placement (input/controls.gd); in an open build tab both at once
# (build_menu.close), the tab itself stays. Shift is held while queueing and while dragging a build row, so
# the key must not let those commands through. The selection stays.
func _shift_escape() -> void:
	if api.intents != null and (not api.intents.cancel_drag() or api.menu.tab != ""):
		api.intents.cancel()
	_toggle()

# Escape: cancel a running command line first, otherwise open or close (in the confirmation: no).
func _escape() -> void:
	if api.intents == null or not api.intents.cancel_drag():
		_toggle()

func _quit() -> void:
	if api.intents != null:
		api.intents.quit()
