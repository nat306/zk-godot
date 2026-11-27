extends Node
# Bedienung des Nebels (fog.gdshaderinc): Ctrl+L (Aktion togglelos wie in Zero-K) schaltet state.sight.enabled,
# ab Werk an. Die Einstellungen fog.helligkeit und fog.erkundet (widgets.cfg) gehen an die globalen
# Shader-Parameter zkg_fog_gain und zkg_fog_explored (project.godot).

const ID := "fog"
const ACTION := "togglelos"
const SETTINGS := [
	{"schluessel": "helligkeit", "typ": "zahl", "standard": 1.0, "bereich": [0.7, 1.5, 0.05]},
	{"schluessel": "erkundet", "typ": "bool", "standard": true},
]

var sight: RefCounted
var settings: RefCounted
var keys: RefCounted

func setup(coverage: RefCounted, store: RefCounted, bindings: RefCounted) -> void:
	sight = coverage
	settings = store
	keys = bindings
	settings.declare(ID, SETTINGS)
	var problem: String = keys.define(ACTION, ["Ctrl+L"], "global")
	if problem != "":
		push_error(problem)
	settings.changed.connect(func(id, _key):
		if id == ID:
			_publish())
	_publish()

func _publish() -> void:
	RenderingServer.global_shader_parameter_set(&"zkg_fog_gain", float(settings.value(ID, "helligkeit")))
	RenderingServer.global_shader_parameter_set(&"zkg_fog_explored", bool(settings.value(ID, "erkundet")))

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and keys.resolve(event) == ACTION:
		sight.enabled = not sight.enabled
		get_viewport().set_input_as_handled()
