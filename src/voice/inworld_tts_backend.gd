class_name InworldTtsBackend
extends SpeechBackend
## HTTP-поток Inworld TTS-2, US. PCM без заголовка. Ключ в журнал не пишется.


const MODEL := "inworld-tts-2"
const HOST := "api.inworld.ai"
const URL := "https://api.inworld.ai/tts/v1/voice:stream"
const SAMPLE_RATE := 24000
const DAILY_CHARS := 60000
const TIMEOUT_S := 20.0
const PREFILL_SECONDS := 0.06

var api_key: String = ""
var transport: Object = null
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _pending: PackedVector2Array = PackedVector2Array()
var _line_id := ""
var _playing := false
var prefill_seconds := PREFILL_SECONDS
var headless_playback := false
var _paused := false
var _active := {}
var _eof := false
var _received_frames := 0
var _capacity := 0
var _queued_frames := 0
var _audio_started := false
static var previous_lines: Dictionary = {}


func _ready() -> void:
	keeps_failed_line = true
	if api_key == "":
		api_key = LLMConfig.load_settings().inworld_key


func speak(line_id: String, text: String, voice_hint: String = "", style: String = "") -> void:
	stop()
	var spoken := text.strip_edges()
	if spoken == "":
		speech_error.emit(line_id, "empty")
		return
	var ticket := {"stop": false}
	_active = ticket
	_line_id = line_id
	_eof = false
	_received_frames = 0
	var receive := func(pcm: PackedByteArray) -> void:
		if not ticket.stop:
			_receive_pcm(pcm)
	var made := await _synthesize(spoken, voice_hint, style, line_id, receive, ticket)
	if ticket.stop:
		return
	_eof = true
	if not made.get("ok", false):
		var error := str(made.get("error", "bad_response"))
		var already_playing := _playing
		stop()
		TurnTiming.voice_event(line_id, "tts_error", error)
		if already_playing:
			finished.emit(line_id)
		else:
			speech_error.emit(line_id, error)
		return
	_remember(voice_hint, spoken)
	if _received_frames == 0:
		_receive_pcm(made.pcm)
	elif not _playing and not _pending.is_empty():
		_start_playback()
	if DisplayServer.get_name() == "headless" and not headless_playback and not _playing:
		started.emit(line_id)
		if not ticket.stop:
			_finish_playback()


func prefetch(text: String, voice_hint: String = "", style: String = "") -> String:
	var spoken := text.strip_edges()
	if spoken == "":
		return "skip"
	if not TtsCache.read(_cache_key(spoken, voice_hint, style)).is_empty():
		return "cached"
	var made: Dictionary = await _synthesize(spoken, voice_hint, style)
	return "stored" if made.get("ok", false) else "error"


func capture_line(text: String, voice_hint: String, style: String) -> Dictionary:
	return await _synthesize(text.strip_edges(), voice_hint, style)


func stop() -> void:
	if not _active.is_empty():
		_active["stop"] = true
	if _line_id != "":
		TurnTiming.voice_event(_line_id, "tts_interrupted")
	_eof = true
	_playing = false
	_line_id = ""
	_pending.clear()
	_playback = null
	if is_instance_valid(_player):
		_player.stop()


func suspend_playback() -> void:
	_paused = true
	if is_instance_valid(_player):
		_player.stream_paused = true


func resume_playback() -> void:
	_paused = false
	if is_instance_valid(_player):
		_player.stream_paused = false


func speaking() -> bool:
	return _playing


func _process(_delta: float) -> void:
	if not _playing or _playback == null or _player.stream_paused:
		return
	var room := _playback.get_frames_available()
	if not _audio_started and _queued_frames > _capacity - room:
		_audio_started = true
		TurnTiming.voice_event(_line_id, "playback_start")
	if _eof and _pending.is_empty() and room == _capacity:
		_finish_playback()
		return
	_fill(room)


func _fill(room: int) -> void:
	var take := mini(room, _pending.size())
	if take > 0 and _playback.push_buffer(_pending.slice(0, take)):
		_pending = _pending.slice(take)
		_queued_frames += take


func _receive_pcm(pcm: PackedByteArray) -> void:
	if pcm.is_empty():
		return
	_received_frames += pcm.size() / 2
	if DisplayServer.get_name() == "headless" and not headless_playback:
		return
	_pending.append_array(_frames(pcm))
	var threshold := int(ceilf(clampf(prefill_seconds, 0.06, 0.2) * SAMPLE_RATE))
	if not _playing and (_eof or _pending.size() >= threshold):
		_start_playback()


func _synthesize(text: String, voice_hint: String, style: String, line_id: String = "", receive: Callable = Callable(), stop_signal: Dictionary = {}) -> Dictionary:
	if api_key.strip_edges() == "":
		return {"ok": false, "error": "auth", "pcm": PackedByteArray()}
	var voice := InworldVoices.voice_id(voice_hint)
	var plan := InworldSteering.unpack(style)
	var payload := InworldSteering.spoken_text(text, style)
	var count := payload.length()
	var key := _cache_key(text, voice, style)
	var cached := TtsCache.read(key)
	if line_id != "":
		TurnTiming.voice_event(line_id, "tts_cache", not cached.is_empty())
	if not cached.is_empty():
		if line_id != "":
			TurnTiming.voice_event(line_id, "first_pcm")
		return {"ok": true, "error": "", "pcm": cached}
	if SpendMeter.chars_today() + count > DAILY_CHARS:
		return {"ok": false, "error": "quota_daily", "pcm": PackedByteArray()}
	var body := build_body(payload, voice, float(plan.get("rate", 1.0)), str(plan.get("delivery", "BALANCED")), _context(voice))
	if line_id != "":
		TurnTiming.voice_event(line_id, "tts_sent")
	var decoder := PcmDecoder.new()
	var feed := func(chunk: PackedByteArray) -> void:
		if stop_signal.get("stop", false):
			return
		_feed_pcm(decoder, chunk, receive, line_id)
	var outcome: Dictionary = await _post(body, feed, stop_signal)
	if line_id != "":
		TurnTiming.voice_event(line_id, "tts_eof", int(outcome.get("status", 0)))
		if outcome.has("reused"):
			TurnTiming.voice_event(line_id, "tts_reused", outcome.reused)
	if stop_signal.get("stop", false):
		return {"ok": false, "error": "stopped", "pcm": PackedByteArray()}
	var status := int(outcome.get("status", 0))
	if status == 401 or status == 403:
		return {"ok": false, "error": "auth", "pcm": PackedByteArray()}
	if status != 200 or not str(outcome.get("error", "")).is_empty():
		var kind := "offline" if str(outcome.get("error", "")) == "offline" or str(outcome.get("error", "")) == "timeout" else "bad_response"
		return {"ok": false, "error": kind, "pcm": PackedByteArray()}
	if decoder.bytes_read == 0:
		feed.call(str(outcome.get("body", "")).to_utf8_buffer())
	_feed_pcm(decoder, PackedByteArray([10]), receive, line_id)
	var pcm := decoder.pcm
	if decoder.failed or pcm.is_empty():
		return {"ok": false, "error": "no_audio", "pcm": PackedByteArray()}
	TtsCache.write(key, pcm)
	SpendMeter.note_chars(MODEL, count)
	return {"ok": true, "error": "", "pcm": pcm}


func _feed_pcm(decoder: PcmDecoder, data: PackedByteArray, receive: Callable, line_id: String) -> void:
	var offset := decoder.pcm.size()
	decoder.feed(data)
	if decoder.failed or decoder.pcm.size() == offset:
		return
	if line_id != "" and offset == 0:
		TurnTiming.voice_event(line_id, "first_pcm")
	if receive.is_valid():
		receive.call(decoder.pcm.slice(offset))


func _post(body: String, on_chunk: Callable, stop_signal: Dictionary) -> Dictionary:
	var headers := PackedStringArray()
	headers.append("Authorization: Basic %s" % api_key.strip_edges())
	headers.append("Content-Type: application/json")
	if transport != null:
		return await transport.call("request", {"url": URL, "headers": headers, "body": body, "on_chunk": on_chunk, "stop": stop_signal})
	return await HttpSession.exchange(self, URL, headers, body, TIMEOUT_S, "", on_chunk, stop_signal)


func _start_playback() -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = SAMPLE_RATE
	generator.buffer_length = 0.5
	if _player == null or not is_instance_valid(_player):
		_player = AudioStreamPlayer.new()
		_player.name = "InworldPlayer"
		add_child(_player)
	_player.stream = generator
	_player.play()
	_player.stream_paused = _paused
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	_capacity = _playback.get_frames_available()
	_queued_frames = 0
	_audio_started = false
	_playing = true
	_fill(_capacity)
	started.emit(_line_id)


func _finish_playback() -> void:
	var done := _line_id
	_playing = false
	_line_id = ""
	_playback = null
	if done != "":
		if is_instance_valid(_player):
			_player.stop()
		TurnTiming.voice_event(done, "playback_done")
		finished.emit(done)


func _frames(pcm: PackedByteArray) -> PackedVector2Array:
	var frames := PackedVector2Array()
	var index := 0
	while index + 1 < pcm.size():
		var sample := pcm[index] | (pcm[index + 1] << 8)
		if sample >= 32768:
			sample -= 65536
		var unit := float(sample) / 32768.0
		frames.append(Vector2(unit, unit))
		index += 2
	return frames


func _remember(voice: String, text: String) -> void:
	var id := InworldVoices.voice_id(voice)
	var rows: Array = previous_lines.get(id, [])
	rows.append(text)
	while rows.size() > 2:
		rows.pop_front()
	previous_lines[id] = rows


func _context(voice: String) -> Array:
	var rows: Array = previous_lines.get(voice, [])
	var out: Array = []
	for row in rows:
		var text := str(row).strip_edges()
		if text != "":
			out.append({"text": text})
	return out


static func _cache_key(text: String, voice: String, style: String) -> String:
	var plan := InworldSteering.unpack(style)
	var tone := "iw-us|%s|%.2f|%s|%s" % [
		str(plan.get("delivery", "")),
		float(plan.get("rate", 1.0)),
		str(plan.get("words", "")),
		str(plan.get("sound", "")),
	]
	return TtsCache.key_for("", "iw-us|%s" % InworldVoices.voice_id(voice), tone, text)


static func build_body(text: String, voice_id: String, rate: float, delivery: String, context: Array) -> String:
	var body := {
		"text": text,
		"voiceId": voice_id,
		"modelId": MODEL,
		"audioConfig": {
			"audioEncoding": "PCM",
			"sampleRateHertz": SAMPLE_RATE,
			"speakingRate": rate,
		},
		"deliveryMode": delivery,
		"applyTextNormalization": "ON",
		"language": "ru",
	}
	if not context.is_empty():
		body["synthesisContext"] = {"previousRequests": context}
	return JSON.stringify(body)


static func pcm_from_ndjson(body: String) -> PackedByteArray:
	var decoder := PcmDecoder.new()
	decoder.feed((body + "\n").to_utf8_buffer())
	return PackedByteArray() if decoder.failed else decoder.pcm


class PcmDecoder:
	var bytes_read := 0
	var pending := PackedByteArray()
	var pcm := PackedByteArray()
	var failed := false

	func feed(data: PackedByteArray) -> void:
		bytes_read += data.size()
		var start := 0
		for index in data.size():
			if data[index] != 10:
				continue
			pending.append_array(data.slice(start, index))
			_line(pending.get_string_from_utf8().strip_edges())
			pending.clear()
			if failed:
				return
			start = index + 1
		pending.append_array(data.slice(start))
		if pending.size() > 4 * 1024 * 1024:
			failed = true

	func _line(text: String) -> void:
		if text == "":
			return
		var parser := JSON.new()
		if parser.parse(text) != OK or parser.data is not Dictionary:
			failed = true
			return
		var root: Dictionary = parser.data
		if root.has("error") or root.get("result") is not Dictionary:
			failed = true
			return
		var result: Dictionary = root.result
		if not result.has("audioContent"):
			return
		var audio := str(result.audioContent)
		if audio == "":
			return
		var decoded := Marshalls.base64_to_raw(audio)
		if decoded.is_empty() or Marshalls.raw_to_base64(decoded) != audio:
			failed = true
			return
		if pcm.is_empty():
			decoded = InworldTtsBackend.strip_wav(decoded)
		if decoded.size() % 2 != 0:
			failed = true
			return
		pcm.append_array(decoded)


static func strip_wav(chunk: PackedByteArray) -> PackedByteArray:
	if chunk.size() > 44 and chunk[0] == 82 and chunk[1] == 73 and chunk[2] == 70 and chunk[3] == 70:
		return chunk.slice(44)
	return chunk
