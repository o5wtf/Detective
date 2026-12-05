class_name InworldTtsBackend
extends SpeechBackend
## HTTP-поток Inworld TTS-2, EU. PCM без заголовка. Ключ в журнал не пишется.
## gemini_tts_backend.gd не трогаем: это отдельный бэкенд.


const MODEL := "inworld-tts-2"
const HOST := "api.eu.inworld.ai"
const URL := "https://api.eu.inworld.ai/tts/v1/voice:stream"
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
var _stopped := false
static var previous_lines: Dictionary = {}


func _ready() -> void:
	keeps_failed_line = true
	if api_key == "":
		api_key = LLMConfig.load_settings().inworld_key


func speak(line_id: String, text: String, voice_hint: String = "", style: String = "") -> void:
	_stopped = false
	var spoken := text.strip_edges()
	if spoken == "":
		speech_error.emit(line_id, "empty")
		return
	var made := await _synthesize(spoken, voice_hint, style)
	if _stopped:
		return
	if not made.get("ok", false):
		speech_error.emit(line_id, str(made.get("error", "bad_response")))
		return
	var pcm: PackedByteArray = made.get("pcm", PackedByteArray())
	_remember(voice_hint, spoken)
	_play(line_id, pcm)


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
	_stopped = true
	_playing = false
	_line_id = ""
	_pending = PackedVector2Array()
	if _player != null and is_instance_valid(_player):
		_player.stop()


func speaking() -> bool:
	return _playing


func _process(_delta: float) -> void:
	if not _playing or _playback == null:
		return
	var room := _playback.get_frames_available()
	if room <= 0 or _pending.is_empty():
		if _pending.is_empty() and not _player.playing:
			_finish_playback()
		return
	var take := mini(room, _pending.size())
	var chunk := _pending.slice(0, take)
	_pending = _pending.slice(take)
	_playback.push_buffer(chunk)


func _synthesize(text: String, voice_hint: String, style: String) -> Dictionary:
	if api_key.strip_edges() == "":
		return {"ok": false, "error": "auth", "pcm": PackedByteArray()}
	var voice := InworldVoices.voice_id(voice_hint)
	var plan := InworldSteering.unpack(style)
	var payload := InworldSteering.spoken_text(text, style)
	var count := payload.length()
	if SpendMeter.chars_today() + count > DAILY_CHARS:
		return {"ok": false, "error": "quota_daily", "pcm": PackedByteArray()}
	var key := _cache_key(text, voice, style)
	var cached := TtsCache.read(key)
	if not cached.is_empty():
		return {"ok": true, "error": "", "pcm": cached}
	var body := build_body(payload, voice, float(plan.get("rate", 1.0)), str(plan.get("delivery", "BALANCED")), _context(voice))
	var outcome: Dictionary = await _post(body)
	if _stopped:
		return {"ok": false, "error": "stopped", "pcm": PackedByteArray()}
	var status := int(outcome.get("status", 0))
	if status == 401 or status == 403:
		return {"ok": false, "error": "auth", "pcm": PackedByteArray()}
	if status != 200:
		var kind := "offline" if str(outcome.get("error", "")) == "offline" or str(outcome.get("error", "")) == "timeout" else "bad_response"
		return {"ok": false, "error": kind, "pcm": PackedByteArray()}
	var pcm := pcm_from_ndjson(str(outcome.get("body", "")))
	if pcm.is_empty():
		return {"ok": false, "error": "no_audio", "pcm": PackedByteArray()}
	TtsCache.write(key, pcm)
	SpendMeter.note_chars(MODEL, count)
	return {"ok": true, "error": "", "pcm": pcm}


func _post(body: String) -> Dictionary:
	var headers := PackedStringArray()
	headers.append("Authorization: Basic %s" % api_key.strip_edges())
	headers.append("Content-Type: application/json")
	if transport != null:
		return await transport.call("request", {"url": URL, "headers": headers, "body": body})
	return await HttpSession.exchange(self, URL, headers, body, TIMEOUT_S, "tts_first")


func _play(line_id: String, pcm: PackedByteArray) -> void:
	_line_id = line_id
	_pending = _frames(pcm)
	if DisplayServer.get_name() == "headless" or _pending.is_empty():
		var done := _line_id
		_line_id = ""
		_pending = PackedVector2Array()
		started.emit(done)
		finished.emit(done)
		return
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = SAMPLE_RATE
	generator.buffer_length = 0.5
	if _player == null or not is_instance_valid(_player):
		_player = AudioStreamPlayer.new()
		_player.name = "InworldPlayer"
		add_child(_player)
	_player.stream = generator
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	_playing = true
	started.emit(line_id)


func _finish_playback() -> void:
	var done := _line_id
	_playing = false
	_line_id = ""
	_playback = null
	if done != "":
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
	var tone := "iw1|%s|%.2f|%s|%s" % [
		str(plan.get("delivery", "")),
		float(plan.get("rate", 1.0)),
		str(plan.get("words", "")),
		str(plan.get("sound", "")),
	]
	return TtsCache.key_for("", "iw1|%s" % InworldVoices.voice_id(voice), tone, text)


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
	var pcm := PackedByteArray()
	var header := true
	for line in body.split("\n", false):
		var raw := line.strip_edges()
		if raw == "":
			continue
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is not Dictionary:
			continue
		var root := parsed as Dictionary
		var result: Dictionary = root.get("result", {}) if root.get("result") is Dictionary else root
		var audio := str(result.get("audioContent", "")).strip_edges()
		if audio == "":
			continue
		var chunk := Marshalls.base64_to_raw(audio)
		if header:
			chunk = strip_wav(chunk)
			header = false
		pcm.append_array(chunk)
	return pcm


static func strip_wav(chunk: PackedByteArray) -> PackedByteArray:
	if chunk.size() > 44 and chunk[0] == 82 and chunk[1] == 73 and chunk[2] == 70 and chunk[3] == 70:
		return chunk.slice(44)
	return chunk
