extends RefCounted
# Absichten eines Widgets (ADR 0011 W2): der Host reicht sie an input/controls.gd und die Befehle weiter.
# set_state(name, wert) folgt, sobald die Befehle Zustandsschalter kennen.

var _state: RefCounted
var _controls: Node
var _commands: Object

func _init(world: RefCounted, controls: Node, commands: Object) -> void:
	_state = world
	_controls = controls
	_commands = commands

# Nur eigene Einheiten bleiben in der Auswahl.
func select(ids: Array) -> void:
	_state.select(ids)

func start_order(name: String) -> void:
	_controls.start_order(name)

func start_build(def: String) -> void:
	_controls.start_build(def)

func factory(def: String, anzahl: int, remove := false, front := false) -> void:
	_commands.factory(def, anzahl, remove, front)

func cancel() -> void:
	_controls.cancel_mode()
