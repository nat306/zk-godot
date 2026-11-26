extends RefCounted
# Verbindung und Protokoll (protocol/PROTOCOL.md v0): lauscht auf 127.0.0.1:47800,
# liest Zeilen-JSON, meldet es als Signale und sendet move-Befehle. Kennt weder Szene noch Zustand.

signal connected
signal disconnected
signal hello(info: Dictionary)
signal frame_received(frame: int)
signal snapshot(units: Array)
signal unit_created(unit: Dictionary)
signal unit_removed(id: int)
signal command_accepted(command: String)
signal command_failed(command: String, code: String)  # command "-": ohne Bezug

const HOST := "127.0.0.1"
const PORT := 47800
const MAX_BUFFER := 4 * 1024 * 1024

var server := TCPServer.new()
var peer: StreamPeerTCP = null
var buffer := PackedByteArray()
var command_seq := 0

func listen() -> Error:
	return server.listen(PORT, HOST)

func poll() -> void:
	if peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			buffer.clear()
			print("Bridge verbunden")
			connected.emit()
		return
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_disconnect()
		return
	var n := peer.get_available_bytes()
	if n > 0:
		var res := peer.get_data(n)
		if res[0] == OK:
			buffer.append_array(res[1])
	var start := 0
	while true:
		var i := buffer.find(10, start)
		if i < 0:
			break
		_handle(buffer.slice(start, i).get_string_from_utf8())
		start = i + 1
	if start > 0:
		buffer = buffer.slice(start)
	if buffer.size() > MAX_BUFFER:
		push_warning("Zeile zu lang, trenne")
		_disconnect()

# Liefert die Befehls-id, leer wenn nicht gesendet.
func send_move(unit: int, target: Vector3) -> String:
	if peer == null or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return ""
	command_seq += 1
	# Zeitanteil haelt die id ueber Neustarts des Clients eindeutig.
	var id := "g%d-%d" % [int(Time.get_unix_time_from_system()), command_seq]
	var line := JSON.stringify({"protocol_version": 0, "msg": "command", "id": id, "seq": command_seq,
		"type": "move", "unit": unit, "target": [target.x, target.y, target.z]}) + "\n"
	if peer.put_data(line.to_utf8_buffer()) != OK:
		return ""
	print("move gesendet: id=%s unit=%d target=(%.1f, %.1f, %.1f)" % [id, unit, target.x, target.y, target.z])
	return id

func _disconnect() -> void:
	print("Bridge getrennt")
	if peer != null:
		peer.disconnect_from_host()
	peer = null
	buffer.clear()
	disconnected.emit()

func _handle(line: String) -> void:
	var msg = JSON.parse_string(line)
	if typeof(msg) != TYPE_DICTIONARY:
		push_warning("Ungueltige Zeile")
		return
	if int(msg.get("protocol_version", -1)) != 0:
		push_warning("Andere protocol_version")
		return
	match msg.get("msg", ""):
		"hello":
			print("hello: %s / %s / %s" % [msg.get("engine", "?"), msg.get("game", "?"), msg.get("map", "?")])
			hello.emit(msg)
		"status":
			if msg.has("command_id"):
				print("status: %s: %s" % [msg.get("command_id"), msg.get("text", "")])
				command_accepted.emit(str(msg.get("command_id")))
			else:
				frame_received.emit(int(msg.get("frame", 0)))
		"error":
			var command := str(msg.get("command_id", "-"))
			var code := str(msg.get("code", "?"))
			print("error: Fehler %s: %s command_id=%s" % [code, msg.get("text", ""), command])
			command_failed.emit(command, code)
		"snapshot":
			frame_received.emit(int(msg.get("frame", 0)))
			var units = msg.get("units", [])
			if units is Array:
				snapshot.emit(units.filter(_is_unit))
		"unit_created":
			if _is_unit(msg.get("unit")):
				unit_created.emit(msg.get("unit"))
		"unit_removed":
			unit_removed.emit(int(msg.get("id", -1)))

func _is_unit(u) -> bool:
	return u is Dictionary and u.has("id") and u.get("pos") is Array and u["pos"].size() == 3
