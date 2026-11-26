extends Control
# M1: lauscht auf 127.0.0.1:47800, liest Zeilen-JSON (protocol/PROTOCOL.md v0).

const HOST := "127.0.0.1"
const PORT := 47800

var server := TCPServer.new()
var peer: StreamPeerTCP = null
var buffer := PackedByteArray()
var hello_text := "-"
var frame_text := "-"

@onready var label: Label = $Label

func _ready() -> void:
	var err := server.listen(PORT, HOST)
	if err != OK:
		_show("Listen fehlgeschlagen (%d)" % err)
		return
	_show("Warte auf Bridge ...")

func _process(_delta: float) -> void:
	if peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			buffer.clear()
			print("Bridge verbunden")
		return
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		print("Bridge getrennt")
		peer = null
		_show("Warte auf Bridge ...")
		return
	var n := peer.get_available_bytes()
	if n > 0:
		var res := peer.get_data(n)
		if res[0] == OK:
			buffer.append_array(res[1])
	while true:
		var i := buffer.find(10)
		if i < 0:
			break
		var line := buffer.slice(0, i).get_string_from_utf8()
		buffer = buffer.slice(i + 1)
		_handle(line)

func _handle(line: String) -> void:
	var msg = JSON.parse_string(line)
	if typeof(msg) != TYPE_DICTIONARY:
		push_warning("Ungueltige Zeile: " + line)
		return
	if int(msg.get("protocol_version", -1)) != 0:
		push_warning("Andere protocol_version")
		return
	match msg.get("msg", ""):
		"hello":
			hello_text = "%s / %s / %s" % [msg.get("engine", "?"), msg.get("game", "?"), msg.get("map", "?")]
			print("hello: ", hello_text)
		"status":
			frame_text = str(msg.get("frame", "?"))
			print("status: ", msg.get("text", ""), " frame=", frame_text)
	_show("hello: %s\nFrame: %s" % [hello_text, frame_text])

func _show(t: String) -> void:
	label.text = t
