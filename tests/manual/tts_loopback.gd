extends Node
## Локальный HTTP-сервер для реального HTTPClient. Отдаёт часть NDJSON и ждёт команды теста.

var server := TCPServer.new()
var requests: Array[Dictionary] = []
var _peer: StreamPeerTCP
var _input := PackedByteArray()
var _tail := PackedByteArray()


class Backend:
	extends InworldTtsBackend

	var url := ""

	func _post(body: String, on_chunk: Callable, stop_signal: Dictionary) -> Dictionary:
		return await HttpSession.exchange(self, url, PackedStringArray(["Content-Type: application/json"]),
			body, TIMEOUT_S, "", on_chunk, stop_signal)


func open() -> Error:
	return server.listen(0, "127.0.0.1")


func url() -> String:
	return "http://127.0.0.1:%d/tts/v1/voice:stream" % server.get_local_port()


func _process(_delta: float) -> void:
	if _peer == null:
		if not server.is_connection_available():
			return
		_peer = server.take_connection()
		_input.clear()
	_peer.poll()
	if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_close_peer()
		return
	var available := _peer.get_available_bytes()
	if available == 0:
		return
	var bytes: Array = _peer.get_data(available)
	if bytes[0] != OK:
		_close_peer()
		return
	_input.append_array(bytes[1])
	var boundary := _input.get_string_from_ascii().find("\r\n\r\n")
	if boundary < 0:
		return
	var length := -1
	for header in _input.slice(0, boundary).get_string_from_ascii().split("\r\n"):
		if header.to_lower().begins_with("content-length:"):
			length = int(header.get_slice(":", 1))
	var body := _input.slice(boundary + 4)
	if length < 0 or body.size() < length:
		return
	var request: Variant = JSON.parse_string(body.get_string_from_utf8())
	if request is not Dictionary:
		_close_peer()
		return
	requests.append(request)
	_input.clear()
	var first := _row(VoiceAudio.tone(2400, 1000 + requests.size()))
	_tail = _row(VoiceAudio.tone(2400, 3000 + requests.size()))
	var headers := "HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % (first.size() + _tail.size())
	_peer.put_data(headers.to_ascii_buffer() + first)


func complete() -> void:
	if _peer != null:
		_peer.put_data(_tail)
	_close_peer()


func drop() -> void:
	_close_peer()


func _exit_tree() -> void:
	_close_peer()
	server.stop()


func _close_peer() -> void:
	if _peer != null:
		_peer.disconnect_from_host()
		_peer = null


func _row(pcm: PackedByteArray) -> PackedByteArray:
	return (JSON.stringify({"result": {"audioContent": Marshalls.raw_to_base64(pcm)}}) + "\n").to_utf8_buffer()
