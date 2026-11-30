extends RefCounted
# Karte und Kamera fuer Widgets, nur lesend (Recht "zustand"): Kartenbild und Bildausschnitt in
# Kartenkoordinaten (x Ost, y Sued, Elmos). Das Kartenbild stammt aus dem lokalen Spiel und braucht
# zusaetzlich das Recht "bilder" (ADR 0011 W4). Der Sichtstand ist Spielzustand: Recht "zustand" genuegt.

signal sight_changed  # Sichtraster neu, geaendert oder nicht mehr bekannt, oder Nebel geschaltet

var _state: RefCounted
var _view: Node3D  # view/world_view.gd; im Host-Test ein blosser Knoten
var _pictures: bool

func _init(world: RefCounted, view: Node3D, pictures: bool) -> void:
	_state = world
	_view = view
	_pictures = pictures
	_state.sight.sight_changed.connect(_sight)

func close() -> void:
	_state.sight.sight_changed.disconnect(_sight)

# Sichtraster der eigenen Allianz, nur zum Lesen (der Client beschreibt dieselbe Textur weiter): R Sicht, G Radar,
# B eigener Stoersender, A schon erkundet, Zeile 0 im Norden. null, solange kein Raster bekannt ist.
func sight_texture() -> Texture2D:
	return _state.sight.texture if _state.sight.known else null

# Von der Sichttextur bedeckte Flaeche in Elmos ab der Nordwestecke (kann ueber die Karte hinausragen).
func sight_area() -> Vector2:
	return _state.sight.area() if _state.sight.known else Vector2.ZERO

# Nebel insgesamt an (Ctrl+L); schalten: api.intents.show_fog().
func fog_on() -> bool:
	return _state.sight.enabled

# Draufsicht der Karte (Norden oben) aus den fremden Assets, sonst (auch ohne "bilder") null.
func picture() -> Texture2D:
	var assets = null if _view == null or not _pictures else _view.get("assets")
	if assets == null or not assets.ok():
		return null
	var map: Dictionary = assets.map_for(_state.map_name, _state.map_size)
	if map.is_empty():
		return null
	var found: Texture2D = assets.texture(map, "preview")
	return found if found != null else assets.texture(map, "color")

# Punkt auf dem Gelaende ueber der Kartenstelle (x, z); ohne Gelaende auf Hoehe 0.
func ground(at: Vector2) -> Vector3:
	var flat := Vector3(at.x, 0, at.y)
	return flat if _view == null or not _view.has_method("ground") else _view.ground(flat)

# Where something shown above a unit sits: over the drawn (smoothed) place and above the health bar; null while
# the unit is not drawn.
func unit_top(id: int) -> Variant:
	var views = null if _view == null else _view.get("views")
	var drawn = null if views == null else views.get(id)
	return null if drawn == null else drawn.position + Vector3(0, drawn.radius * 1.7 + 16.0, 0)

# Place of a map point in the window: {"at": Vector2, "behind": bool}; empty without camera.
func project(at: Vector3) -> Dictionary:
	var camera = null if _view == null else _view.get("camera")
	if camera == null or not camera.is_inside_tree():
		return {}
	return {"at": camera.unproject_position(at), "behind": camera.is_position_behind(at)}

# true while the camera is so far out that the overview icons stand for the units.
func far_icons() -> bool:
	var icons = null if _view == null else _view.get("icons")
	return icons != null and icons.strength > 0.5

# Weiterleitung als Methode: eine Lambda hielte die api selbst am Leben.
func _sight() -> void:
	sight_changed.emit()

# Die vier Bildecken (oben links, im Uhrzeigersinn) auf der Hoehe des Blickpunkts; leer ohne Kamera.
# Eine Ebene statt des Gelaendes: je Bild billig und ohne Spruenge an Haengen.
func frame() -> PackedVector2Array:
	var camera = null if _view == null else _view.get("camera")
	var out := PackedVector2Array()
	if camera == null or not camera.is_inside_tree():
		return out
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var level := Plane(Vector3.UP, camera.focus.y)
	for corner in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]:
		var from: Vector3 = camera.project_ray_origin(corner)
		var along: Vector3 = camera.project_ray_normal(corner)
		var hit = level.intersects_ray(from, along)
		if hit == null:  # Ecke ueber dem Horizont
			hit = from + Vector3(along.x, 0, along.z).normalized() * camera.far
		out.append(Vector2(hit.x, hit.z))
	return out
