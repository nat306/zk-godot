extends RefCounted
# Verbindung (protocol/PROTOCOL.md v3): lauscht auf 127.0.0.1:47800, rahmt Zeilen, liefert JSON-Objekte
# und sendet fertige Nachrichten. Deutet keine Nachricht; kennt weder Szene noch Zustand.

signal connected
signal disconnected
signal message(msg: Dictionary)

const HOST := "127.0.0.1"
const PORT := 47800
const MAX_BUFFER := 4 * 1024 * 1024
const MAX_LINE_OUT := 4096  # Vertrag: Client-Zeile hoechstens 4096 Byte

var port := PORT
var server := TCPServer.new()
var peer: StreamPeerTCP = null
var buffer := PackedByteArray()

func listen() -> Error:
	return server.listen(port, HOST)

func is_open() -> bool:
	return peer != null and peer.get_status() == StreamPeerTCP.STATUS_CONNECTED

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
	while peer != null:
		var i := buffer.find(10, start)
		if i < 0:
			break
		_handle(buffer.slice(start, i).get_string_from_utf8())
		start = i + 1
	if peer == null:
		return
	if start > 0:
		buffer = buffer.slice(start)
	if buffer.size() > MAX_BUFFER:
		push_warning("Zeile zu lang, trenne")
		_disconnect()

# Sendet ein Objekt als eine Zeile; false, wenn nicht verbunden, zu lang oder nicht gesendet.
func send(msg: Dictionary) -> bool:
	if not is_open():
		return false
	var line := (JSON.stringify(msg) + "\n").to_utf8_buffer()
	if line.size() > MAX_LINE_OUT:
		push_warning("Ausgehende Zeile zu lang (%d Byte)" % line.size())
		return false
	return peer.put_data(line) == OK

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
	message.emit(msg)
