extends InworldTtsBackend
## Только офлайн-проба. JSON-сообщения заменяют сеть, PCM идёт в обычный проигрыватель.
## Каждая новая реплика использует тот же имитатор соединения и новый contextId.

const MAX_TEXT_UNITS := 2000

var sent: Array[Dictionary] = []
var _sequence := 0
var _active_context := ""
var _slot: Dictionary = {}


func _post(body: String, on_chunk: Callable, stop_signal: Dictionary) -> Dictionary:
	if stop_signal.get("stop", false):
		return {"status": 0, "error": "stopped"}
	var create: Dictionary = JSON.parse_string(body)
	var text: String = create.text
	create.erase("text")
	if utf16_units(text) > MAX_TEXT_UNITS:
		# Не смешивать сравнение транспорта с сегментацией, текст целиком уходит в HTTP-фикстуру.
		return await super._post(body, on_chunk, stop_signal)
	create["autoMode"] = false
	_sequence += 1
	var id := "reply-%d" % _sequence
	var slot := {"on_chunk": on_chunk, "outcome": {}, "has_pcm": false}
	_active_context = id
	_slot = slot
	_send(id, "create", create)
	_send(id, "sendText", {"text": text})
	_send(id, "closeContext")
	var until := Time.get_ticks_msec() + 2000
	while slot.outcome.is_empty() and not stop_signal.get("stop", false) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if _active_context == id:
		_active_context = ""
		_slot = {}
	if stop_signal.get("stop", false):
		return {"status": 0, "error": "stopped"}
	return slot.outcome if not slot.outcome.is_empty() else {"status": 0, "error": "timeout"}


func stop() -> void:
	var id := _active_context
	var cancel: bool = id != "" and _slot.outcome.is_empty()
	_active_context = ""
	_slot = {}
	super.stop()
	if cancel:
		_send(id, "cancelContext")


func receive(message: String) -> void:
	var parsed: Variant = JSON.parse_string(message)
	if parsed is not Dictionary or parsed.get("result") is not Dictionary:
		disconnect_fixture()
		return
	var result: Dictionary = parsed.result
	if _active_context == "" or result.get("contextId", "") != _active_context or not _slot.outcome.is_empty():
		return
	var status: Dictionary = result.get("status", {})
	if int(status.get("code", 0)) != 0:
		_slot.outcome = {"status": 0, "error": "bad_response"}
	elif result.has("audioChunk"):
		var audio := str(result.audioChunk.get("audioContent", ""))
		if audio != "":
			_slot.has_pcm = true
			_slot.on_chunk.call(ndjson(audio))
	elif result.has("contextClosed"):
		_slot.outcome = {"status": 200, "reused": true} if _slot.has_pcm else {"status": 0, "error": "no_audio"}


func disconnect_fixture() -> void:
	if _active_context != "" and _slot.outcome.is_empty():
		_slot.outcome = {"status": 0, "error": "offline"}


func _send(id: String, action: String, data: Dictionary = {}) -> void:
	sent.append({"contextId": id, action: data})


static func ndjson(audio: String) -> PackedByteArray:
	return (JSON.stringify({"result": {"audioContent": audio}}) + "\n").to_utf8_buffer()


static func utf16_units(text: String) -> int:
	# String.to_utf16_buffer() Godot возвращает данные без BOM.
	return text.to_utf16_buffer().size() >> 1
