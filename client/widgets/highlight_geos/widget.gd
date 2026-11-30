extends "res://widgets/host/api_widget.gd"
# Geothermal spots (ZK gui_highlight_geos.lua): yellow pillars and minimap crosses while a geothermal plant is
# placed, while the economy overlay is on (F4) and before the first frame. With the overlay on, a right click on
# a free spot with constructors only builds the plant.

const Lines := preload("res://widgets/shared/pixel_lines.gd")
const MapMarks := preload("res://widgets/shared/map_marks.gd")
const GEO := "energygeo"
const MEX := "staticmex"
# customParams.select_show_eco = 1 in the game's unit definitions: count as constructors without building mexes.
const SHOW_ECO := ["athena", "jumpscout", "staticcon", "striderhub"]
const PILLAR := 1000.0    # elmos
const PILLAR_WIDTH := 20.0
const REACH := 24.0       # elmos around the spot on both axes
const YELLOW := Color(1, 1, 0)
const MAP_COLOUR := Color(1, 1, 0, 0.7)
const MAP_WIDTH := 2.0
const CROSS := 60.0 / 4096.0  # half arm of a minimap cross, part of the longer map side

var showeco := false
var shown := false
var pillars: Array = []  # MeshInstance3D per spot

func start() -> void:
	showeco = api.setting("start_with_showeco")
	api.bind("highlight_geos.showeco", func(): showeco = not showeco)
	api.setting_changed.connect(func(_key): showeco = showeco or api.setting("start_with_showeco"))
	api.state.spots_changed.connect(_build)
	api.intents.ground_build(api.id, site)
	_build()

func stop() -> void:
	MapMarks.show(api.id, [])
	if api.intents != null:
		api.intents.ground_build(api.id, Callable())

func _build() -> void:
	for pillar in pillars:
		pillar.queue_free()
	pillars = []
	for at in api.state.geos:
		var pillar := Lines.new(true)
		pillar.look(YELLOW, PILLAR_WIDTH)
		pillar.strip(PackedVector3Array([at, at + Vector3(0, PILLAR, 0)]), [1.0, 0.0])
		api.world.add_child(pillar)
		pillars.append(pillar)
	shown = false
	MapMarks.show(api.id, [])

func wanted() -> bool:
	return api.state.phase != "" and (api.mode()["build"] == GEO or showeco or api.state.frame < 1)

func _process(_delta: float) -> void:
	if api == null or api.world == null:
		return
	var on := wanted()
	api.world.visible = on
	if on != shown:
		shown = on
		MapMarks.show(api.id, _crosses() if on else [])

func _crosses() -> Array:
	var arm: float = maxf(api.state.map_size.x, api.state.map_size.y) * CROSS
	var out := []
	for at in api.state.geos:
		var middle := Vector2(at.x, at.z)
		for way in [Vector2(arm, arm), Vector2(arm, -arm)]:
			out.append({"points": [middle - way, middle + way], "colour": MAP_COLOUR, "width": MAP_WIDTH})
	return out

# The selection is not empty and holds constructors only (ZK WG.selectionEntirelyCons).
func _cons_only() -> bool:
	var defs: Array = api.state.selected_defs()
	return not defs.is_empty() and defs.all(func(def):
		return def in SHOW_ECO or MEX in api.state.info(def).get("build_options", []))

# ZK DefaultCommand: {"def", "pos"} of the plant to build at the ground point, else empty. A known building on
# the spot blocks it (ZK TestBuildOrder).
func site(point: Vector2) -> Dictionary:
	if not showeco or not _cons_only():
		return {}
	for at in api.state.geos:
		if absf(point.x - at.x) < REACH and absf(point.y - at.z) < REACH:
			return {} if _occupied(Vector2(at.x, at.z)) else {"def": GEO, "pos": at}
	return {}

func _occupied(at: Vector2) -> bool:
	var size: Vector2 = api.state.info(GEO).get("footprint", Vector2(64, 64))
	var area := Rect2(at - size * 0.5, size)
	for mark in api.state.marks():
		var info: Dictionary = api.state.info(mark["defid"])
		if mark["visibility"] == "radar" or info.is_empty() or info["mobile"]:
			continue
		var other: Vector2 = info["footprint"]
		if area.intersects(Rect2(Vector2(mark["pos"].x, mark["pos"].z) - other * 0.5, other)):
			return true
	return false
