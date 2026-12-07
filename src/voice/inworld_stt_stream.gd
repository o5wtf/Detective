class_name InworldSttStream
extends RefCounted
## Один сеанс на фразу. Локальная кнопка или VAD задают границу.

const URL := "wss://api.inworld.ai/stt/v1/transcribe:streamBidirectional"
const CHUNK_BYTES := 3200
const OUTBOUND_LIMIT := 64 * 1024
const CONNECT_MS := 3000
const FINAL_MS := 3000
# В ручном режиме лимит Inworld около 30 с. Длинные записи идут через WAV.
const MAX_BYTES := VoiceAudio.UPLOAD_RATE * 2 * 28

var _peer: Object
var _timing_id: String
var _config: String
var _connect_until: int
var _final_until := 0
var _configured := false
var _end_turn_sent := false
var _got_final := false
var _pending := PackedByteArray()
var _sent_bytes := 0
var _first_partial := false
var _final := ""
var _usage := {}
var done := false
var error := ""


func _init(peer: Object, api_key: String, config: Dictionary, timing_id: String) -> void:
	_peer = peer
	_timing_id = timing_id
	_config = JSON.stringify({"transcribeConfig": config, "audioProtocol": "BINARY"})
	_connect_until = Time.get_ticks_msec() + CONNECT_MS
	_peer.handshake_headers = PackedStringArray(["Authorization: Basic %s" % api_key])
	_note("stt_ws_connect")
	if _peer.connect_to_url(URL) != OK:
		_end("offline")


func push(pcm: PackedByteArray) -> void:
	if done or _final_until != 0 or pcm.is_empty():
		return
	if pcm.size() + _pending.size() + _sent_bytes > MAX_BYTES:
		_end("length")
		return
	_pending.append_array(pcm)
	poll()


func finish() -> void:
	if done or _final_until != 0:
		return
	_final_until = Time.get_ticks_msec() + FINAL_MS
	poll()


func cancel() -> void:
	if not done:
		_end("cancelled")


func poll() -> void:
	if done:
		return
	_peer.poll()
	while not done and _peer.get_available_packet_count() > 0:
		_receive(_peer.get_packet())
	if done:
		return
	if _got_final:
		_end("")
		return
	var state: int = _peer.get_ready_state()
	var now := Time.get_ticks_msec()
	if state == WebSocketPeer.STATE_CLOSED:
		_end("offline")
		return
	if (not _configured and now >= _connect_until) or (_final_until != 0 and now >= _final_until):
		_end("timeout")
		return
	if state != WebSocketPeer.STATE_OPEN:
		return
	if not _configured:
		if _peer.send_text(_config) != OK:
			_end("offline")
			return
		_configured = true
		_note("stt_ws_open")
	while (_pending.size() >= CHUNK_BYTES or (_final_until != 0 and not _pending.is_empty())) and _peer.get_current_outbound_buffered_amount() < OUTBOUND_LIMIT:
		var take := mini(CHUNK_BYTES, _pending.size())
		if _peer.send(_pending.slice(0, take), WebSocketPeer.WRITE_MODE_BINARY) != OK:
			_end("offline")
			return
		if _sent_bytes == 0:
			_note("stt_ws_first_audio")
		_sent_bytes += take
		_pending = _pending.slice(take)
	if _final_until != 0 and not _end_turn_sent and _pending.is_empty():
		if _peer.send_text(JSON.stringify({"endTurn": {}})) != OK:
			_end("offline")
			return
		_end_turn_sent = true
		_note("stt_ws_end_turn")


func result() -> Dictionary:
	return {"text": _final if error.is_empty() else "", "usage": _usage, "error": error}


func _receive(packet: PackedByteArray) -> void:
	var json := JSON.new()
	if json.parse(packet.get_string_from_utf8()) != OK or json.data is not Dictionary:
		_end("bad_response")
		return
	var message: Dictionary = json.data
	if message.has("error"):
		_end("bad_response")
		return
	var row: Dictionary = message.result if message.get("result") is Dictionary else {}
	if row.get("usage") is Dictionary:
		_usage = row.usage
	if row.get("transcription") is not Dictionary:
		return
	var transcription: Dictionary = row.transcription
	var raw: Variant = transcription.get("transcript", "")
	if raw is not String or transcription.get("isFinal", false) is not bool:
		_end("bad_response")
		return
	var text := (raw as String).strip_edges()
	if transcription.get("isFinal") == true:
		# При ручном VAD сервер держит сокет открытым после endTurn. Godot может
		# уничтожить входные пакеты при одновременном получении финала и WS Close.
		if _end_turn_sent and not _got_final:
			_final = text
			_got_final = true
			_note("stt_ws_final")
	elif not text.is_empty() and not _first_partial:
		_first_partial = true
		_note("stt_ws_partial")


func _end(reason: String) -> void:
	done = true
	error = reason
	_peer.close()
	_peer = null
	_pending.clear()
	var billed: Variant = _usage.get("transcribedAudioMs")
	var seconds := float(_sent_bytes) / (2.0 * VoiceAudio.UPLOAD_RATE)
	if (billed is int or billed is float) and billed >= 0:
		seconds = float(billed) / 1000.0
	if _sent_bytes > 0:
		SpendMeter.note_audio_seconds(InworldStt.MODEL, seconds)
		_note("stt_ws_audio_ms", roundi(seconds * 1000))
	_note("stt_ws_done", reason)


func _note(event: String, value: Variant = null) -> void:
	TurnLog.timing(_timing_id, "", event, value)
