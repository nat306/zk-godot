extends "res://widgets/host/api_widget.gd"
# Predicted impact points and radii of allied missiles (ZK gui_missile_impacts.lua). Which missiles are reported
# is decided by the game (unit_missilewarn.lua): the own alliance's, for spectators with full view all.

const Lines := preload("res://widgets/shared/pixel_lines.gd")
const START_FADE := 8.0   # frames
const END_FADE := 12.0
const THIN_HEIGHT := 1000.0
const MAX_SEGMENTS := 256
# LuaRules/Configs/tracked_missiles.lua per weapon definition; other weapons draw nothing.
const TRACKED := {
	"staticnuke_crblmssl": {"setting": "color_nuke", "fade_in": 900.0, "multiplier": 0.985, "override": 0.0},
	"tacnuke_weapon": {"setting": "color_tacnuke", "fade_in": 150.0, "multiplier": 1.0, "override": 0.0},
	"empmissile_emp_weapon": {"setting": "color_emp", "fade_in": 300.0, "multiplier": 1.0, "override": 0.0},
	"napalmmissile_weapon": {"setting": "color_napalm", "fade_in": 150.0, "multiplier": 1.0, "override": 0.0},
	"seismic_seismic_weapon": {"setting": "color_seismic", "fade_in": 150.0, "multiplier": 0.9, "override": 0.0},
	"missileslow_weapon": {"setting": "color_slow", "fade_in": 150.0, "multiplier": 1.0, "override": 280.0},
	"shipcarrier_disarm_rocket": {"setting": "color_disarm", "fade_in": 300.0, "multiplier": 1.0, "override": 0.0},
	"subtacmissile_tacnuke": {"setting": "color_scylla", "fade_in": 150.0, "multiplier": 1.0, "override": 0.0},
}

var rings := {}  # missile id -> {"outer", "inner"} (pixel_lines.gd)

func start() -> void:
	api.state.map_changed.connect(_clear)

func stop() -> void:
	_clear()

func _clear() -> void:
	for id in rings.keys():
		_drop(id)

func _drop(id: int) -> void:
	for node in rings[id].values():
		node.queue_free()
	rings.erase(id)

# Opacities of a missile at a frame: {"inner" (-1: no inner circle), "outer", "part" (1 at launch, 0 at impact)}.
static func fade(missile: Dictionary, frame: float, alpha: float, fade_in: float) -> Dictionary:
	var part: float = (frame - missile["impact"]) / (missile["fire"] - missile["impact"])
	var inner := maxf(0.1, minf(1.0, (fade_in - part) / fade_in)) * alpha
	var outer := alpha
	if frame + END_FADE > missile["die"]:
		outer *= sqrt(maxf(0.0, missile["die"] - frame) / END_FADE)
	if frame < missile["fire"] + START_FADE:
		var rise := sqrt(maxf(0.0, frame - missile["fire"]) / START_FADE)
		inner *= rise
		outer *= rise
	return {"inner": inner if frame < missile["impact"] else -1.0, "outer": outer, "part": part}

func _process(_delta: float) -> void:
	if api == null or api.world == null:
		return
	api.world.visible = not api.interface_hidden()
	var frame: float = api.state.frame
	var shown := {}
	var missiles: Array = api.state.missiles
	if not missiles.is_empty():
		var camera := get_viewport().get_camera_3d()
		var width: float = api.setting("thickness") \
				* Lines.thickness_factor(Lines.camera_height(camera, api.map.ground), THIN_HEIGHT)
		for missile in missiles:
			if TRACKED.has(missile["def"]) and frame < missile["die"]:
				shown[missile["id"]] = true
				_show(missile, frame, width)
	for id in rings.keys():
		if not shown.has(id):
			_drop(id)

func _show(missile: Dictionary, frame: float, width: float) -> void:
	var config: Dictionary = TRACKED[missile["def"]]
	var id: int = missile["id"]
	if not rings.has(id):
		rings[id] = {"outer": Lines.new(), "inner": Lines.new()}
		for node in rings[id].values():
			api.world.add_child(node)
	var radius: float = config["override"] if config["override"] > 0 else floorf(missile["aoe"] * config["multiplier"])
	var alphas := fade(missile, frame, api.setting("alpha"), config["fade_in"])
	var colour: Color = api.setting(config["setting"])
	var middle := Vector2(missile["pos"].x, missile["pos"].z)
	var outer: MeshInstance3D = rings[id]["outer"]
	outer.look(Color(colour, alphas["outer"]), width)
	var segments := int(radius) if missile["homing"] else ceili(8 + radius * 0.4)
	outer.ring(middle, radius, clampi(segments, 8, MAX_SEGMENTS), api.map.ground)
	var inner: MeshInstance3D = rings[id]["inner"]
	inner.visible = alphas["inner"] >= 0
	if inner.visible:
		var part: float = alphas["part"]
		inner.look(Color(colour, alphas["inner"]), width)
		inner.ring(middle, maxf(2.0, radius * part), clampi(int(8 + radius * part), 8, MAX_SEGMENTS), api.map.ground)
