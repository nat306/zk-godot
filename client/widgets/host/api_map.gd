extends RefCounted
# Karte und Kamera fuer Widgets, nur lesend (Recht "zustand"): Kartenbild und Bildausschnitt in
# Kartenkoordinaten (x Ost, y Sued, Elmos). Das Kartenbild stammt aus dem lokalen Spiel und braucht
# zusaetzlich das Recht "bilder" (ADR 0011 W4).

var _state: RefCounted
var _view: Node3D  # view/world_view.gd; im Host-Test ein blosser Knoten
var _pictures: bool

func _init(world: RefCounted, view: Node3D, pictures: bool) -> void:
	_state = world
	_view = view
	_pictures = pictures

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
