extends "res://widgets/host/api_widget.gd"
# Colours wrecks and rocks by the metal they hold (ZK gui_metal_features_gl4.lua). Only decides when; the
# colours live in the world view (view/wrecks.gd), so switching costs no rebuild.

const RECLAIM_ORDERS := ["reclaim", "resurrect"]
const MEX := "staticmex"
# customParams.select_show_eco = 1 in the game's unit definitions: count as constructors without building mexes.
const SHOW_ECO := ["athena", "jumpscout", "staticcon", "striderhub"]

var cons_selected := false
var shown := false

func start() -> void:
	api.state.selection_changed.connect(_selection)
	api.state.catalog_changed.connect(_selection)
	_selection()

# The selection is not empty and holds constructors only (ZK WG.selectionEntirelyCons).
func _selection() -> void:
	var defs: Array = api.state.selected_defs()
	cons_selected = not defs.is_empty() and defs.all(func(def):
		return def in SHOW_ECO or MEX in api.state.info(def).get("build_options", []))

func wanted() -> bool:
	if api.intents.interface_hidden() and api.setting("hide_with_ui"):
		return false
	var mode: String = api.setting("show")
	return api.setting("pregame") and api.state.frame < 1 or api.intents.active_order() in RECLAIM_ORDERS \
			or mode == "always" or mode == "constructors" and cons_selected

func _process(_delta: float) -> void:
	if api == null or api.intents == null:
		return
	var on := wanted()
	if on != shown:
		shown = on
		api.intents.metal_highlight(on)

func stop() -> void:
	if api.intents != null:
		api.intents.metal_highlight(false)
	shown = false
