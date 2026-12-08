extends Node
## Локальный HTTP-сервер для реального HTTPClient. Отдаёт часть NDJSON и ждёт команды теста.

const FINAL_CHUNK := "0\r\n\r\n"

var server := TCPServer.new()
var requests: Array[Dictionary] = []
var chunked := false
var clients: Array[Connection] = []


class Connection:
	var peer: StreamPeerTCP
	var input := PackedByteArray()
	var tail := PackedByteArray()
	var responding := false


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
	while server.is_connection_available():
		var client := Connection.new()
		client.peer = server.take_connection()
		clients.append(client)
	for client in clients.duplicate():
		_read(client)


func _read(client: Connection) -> void:
	var peer := client.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_close(client)
		return
	var available := peer.get_available_bytes()
	if client.responding or available == 0:
		return
	var bytes: Array = peer.get_data(available)
	if bytes[0] != OK:
		_close(client)
		return
	client.input.append_array(bytes[1])
	var boundary := client.input.get_string_from_ascii().find("\r\n\r\n")
	if boundary < 0:
		return
	var length := -1
	for header in client.input.slice(0, boundary).get_string_from_ascii().split("\r\n"):
		if header.to_lower().begins_with("content-length:"):
			length = int(header.get_slice(":", 1))
	var body := client.input.slice(boundary + 4)
	if length < 0 or body.size() < length:
		return
	var request: Variant = JSON.parse_string(body.get_string_from_utf8())
	if request is not Dictionary:
		_close(client)
		return
	requests.append(request)
	client.input.clear()
	client.responding = true
	var first := _row(VoiceAudio.tone(2400, 1000 + requests.size()))
	var second := _row(VoiceAudio.tone(2400, 3000 + requests.size()))
	var headers := "HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nConnection: close\r\n"
	if chunked:
		headers += "Transfer-Encoding: chunked\r\n\r\n"
		# HTTP и NDJSON имеют независимые границы, первый ряд разрезан внутри JSON.
		peer.put_data(headers.to_ascii_buffer() + _chunk(first.slice(0, 17)) + _chunk(first.slice(17)))
		client.tail = _chunk(second) + FINAL_CHUNK.to_ascii_buffer()
	else:
		headers += "Content-Length: %d\r\n\r\n" % (first.size() + second.size())
		peer.put_data(headers.to_ascii_buffer() + first)
		client.tail = second


func complete() -> void:
	if not clients.is_empty():
		var client := clients.front() as Connection
		client.peer.put_data(client.tail)
		_close(client)


func drop() -> void:
	if not clients.is_empty():
		_close(clients.front())


func _exit_tree() -> void:
	for client in clients.duplicate():
		_close(client)
	server.stop()


func _close(client: Connection) -> void:
	client.peer.disconnect_from_host()
	clients.erase(client)


func _row(pcm: PackedByteArray) -> PackedByteArray:
	return (JSON.stringify({"result": {"audioContent": Marshalls.raw_to_base64(pcm)}}) + "\n").to_utf8_buffer()


func _chunk(data: PackedByteArray) -> PackedByteArray:
	return ("%x\r\n" % data.size()).to_ascii_buffer() + data + "\r\n".to_ascii_buffer()
