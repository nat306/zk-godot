extends "res://widgets/host/api_widget.gd"
# Sudden death circle (ZK gui_sudden_death.lua): from one minute before the start a ring around the centre and one
# closing in from outside, then the shrinking border; on the minimap the border all game long.

const Lines := preload("res://widgets/shared/pixel_lines.gd")
const MapMarks := preload("res://widgets/shared/map_marks.gd")
const LEAD_IN := 1800.0   # frames
const CLOSE := 0.97       # part of the lead-in after which the outer ring closes in
const MID_RADIUS := 120.0
const THIN_HEIGHT := 200.0
const END_FADE := 0.75    # seconds after the game
const MAP_WIDTH := 3.0
const MAX_SEGMENTS := 256

var centre := Lines.new()  # ring around the centre
var second := Lines.new()  # its smaller copy, later the ring closing in
var border := Lines.new()  # edge of the safe area
var fading := -1.0         # seconds since the game ended, -1: running
var done := false

func start() -> void:
	for node in [centre, second, border]:
		node.visible = false
		api.world.add_child(node)
	api.state.map_changed.connect(_reset)

func stop() -> void:
	MapMarks.show(api.id, [])

func _reset() -> void:
	fading = -1.0
	done = false
	for node in [centre, second, border]:
		node.forget()

# The rings at a frame, each {"radius", "colour", "width" (times the thickness)}; keys "centre", "second",
# "border" for those shown. fade: 1, falling after the game.
static func rings(death: Dictionary, frame: float, colour: Color, mid: Color, fade := 1.0) -> Dictionary:
	var out := {}
	if death.is_empty() or frame + LEAD_IN < death["frames"]:
		return out
	var progress: float = death["progress"]
	var radius := MID_RADIUS * (1.0 - progress)
	if radius < 0:
		return out
	var pre := minf(1.0, 1.0 - (death["frames"] - frame) / LEAD_IN)
	var alpha := pre * fade
	# As in ZK the fading factor applies to the middle colour's share of the opacity only.
	var mixed := func(part: float) -> Color:
		return Color(lerpf(mid.r, colour.r, part), lerpf(mid.g, colour.g, part), lerpf(mid.b, colour.b, part),
			part * colour.a + (1.0 - part) * mid.a * alpha)
	out["centre"] = {"radius": radius, "colour": mixed.call(progress), "width": 0.6}
	if pre < CLOSE:
		out["second"] = {"radius": radius * pre, "colour": mixed.call(progress), "width": 0.6}
	elif pre < 1.0:
		var part := (pre - CLOSE) / (1.0 - CLOSE)
		part = part * part * 2.0 if part < 0.5 else 1.0 - pow(-2.0 * part + 2.0, 2) / 2.0
		out["second"] = {"radius": part * death["start"] + (1.0 - part) * radius * pre,
			"colour": mixed.call(sqrt(maxf(part, 0.0))), "width": 0.4 * part + 0.6}
	if pre >= 1.0 and death.get("radius", -1.0) >= 0:
		out["border"] = {"radius": death["radius"], "colour": Color(colour, colour.a * alpha), "width": 1.0}
	return out

func _process(delta: float) -> void:
	if api == null or api.world == null:
		return
	var death: Dictionary = api.state.sudden_death
	if api.state.phase == "over":
		fading = maxf(fading, 0.0) + delta
		done = done or fading > END_FADE
	elif fading >= 0:
		_reset()
	var colour: Color = api.setting("color")
	var shown := {}
	if not done:
		var fade := 1.0 if fading < 0 else (END_FADE - fading) / END_FADE
		shown = rings(death, api.state.frame, colour, api.setting("mid_color"), fade)
	if api.interface_hidden():
		shown.erase("border")
	var width := 0.0
	if not shown.is_empty():
		var camera := get_viewport().get_camera_3d()
		width = api.setting("thickness") \
				* Lines.thickness_factor(Lines.camera_height(camera, api.map.ground), THIN_HEIGHT)
	for pair in [["centre", centre], ["second", second], ["border", border]]:
		var node: MeshInstance3D = pair[1]
		node.visible = shown.has(pair[0]) and shown[pair[0]]["radius"] >= 1.0
		if node.visible:
			var ring: Dictionary = shown[pair[0]]
			node.look(ring["colour"], width * ring["width"])
			node.ring(death["origin"], ring["radius"], clampi(int(ring["radius"]), 24, MAX_SEGMENTS), api.map.ground)
	MapMarks.show(api.id, [] if done else _map_ring(death, colour))

# Minimap: the border whenever it exists, opaque (ZK leaves the opacity undefined there).
func _map_ring(death: Dictionary, colour: Color) -> Array:
	var radius: float = death.get("radius", -1.0)
	if radius < 0:
		return []
	var points := []
	for i in 65:
		points.append(death["origin"] + Vector2.from_angle(TAU * (i % 64) / 64.0) * roundf(radius))
	return [{"points": points, "colour": Color(colour, 1.0), "width": MAP_WIDTH}]
