class_name InworldStt
extends SttBackend
## Поток Inworld STT-1 и резервный WAV POST. US-хост общий с озвучкой.

const HOST := "api.inworld.ai"
const URL := "https://" + HOST + "/stt/v1/transcribe"
const MODEL := LLMConfig.DEFAULT_STT_MODEL
const TIMEOUT_S := 20.0
const MIN_VOICED_S := 0.3
const PROMPT_LIMIT := 12

var api_key: String = ""
var transport: Object
var socket_factory: Callable
var _stop: Dictionary = {}
var _stream: InworldSttStream
var _timing_id := ""


func _ready() -> void:
	set_process(false)
	if api_key == "":
		api_key = LLMConfig.load_settings().inworld_key


func start_listen(timing_id: String) -> void:
	cancel_listen()
	_timing_id = timing_id
	if api_key.strip_edges().is_empty() or (transport != null and not socket_factory.is_valid()):
		return
	var peer: Object = socket_factory.call() if socket_factory.is_valid() else WebSocketPeer.new()
	var config := _config()
	config["inworldSttV1Config"] = {"vadThreshold": 0.0}
	_stream = InworldSttStream.new(peer, api_key.strip_edges(), config, timing_id)
	set_process(not _stream.done)


func push_audio(pcm: PackedByteArray) -> void:
	if _stream != null:
		_stream.push(pcm)


func finish_listen(wav: PackedByteArray) -> Dictionary:
	var stream := _stream
	if stream == null:
		return await transcribe(wav)
	if voiced_seconds(trim_silence(wav)) < MIN_VOICED_S:
		cancel_listen()
		return _failure("empty", GameLanguage.text("stt_repeat"))
	var attempt := _timing_id
	stream.finish()
	while not stream.done:
		await get_tree().process_frame
	if _stream != stream:
		return _failure("cancelled", "")
	_stream = null
	set_process(false)
	var result := stream.result()
	if not result.error.is_empty():
		TurnLog.timing(attempt, "", "stt_wav_fallback", result.error)
		return await transcribe(wav)
	return _transcript_result(result.text, result.usage)


func _process(_delta: float) -> void:
	_stream.poll()
	if _stream.done:
		set_process(false)


func _exit_tree() -> void:
	cancel_listen()


func cancel_listen() -> void:
	_stop["stop"] = true
	if _stream != null:
		_stream.cancel()
		_stream = null
	set_process(false)


func transcribe(wav: PackedByteArray) -> Dictionary:
	if api_key.strip_edges().is_empty():
		return _failure("auth", "Добавьте ключ Inworld US для распознавания в настройках.")
	var audio := trim_silence(wav)
	var seconds := voiced_seconds(audio)
	if seconds < MIN_VOICED_S:
		return _failure("empty", GameLanguage.text("stt_repeat"))
	var body := JSON.stringify({"transcribeConfig": _config(), "audioData": {"content": Marshalls.raw_to_base64(audio)}})
	var headers := PackedStringArray(["Authorization: Basic %s" % api_key.strip_edges(), "Content-Type: application/json"])
	var stop := {}
	_stop = stop
	var started := Time.get_ticks_msec()
	var outcome: Dictionary
	if transport != null:
		outcome = await transport.call("request", URL, headers, body, TIMEOUT_S)
	else:
		outcome = await HttpSession.exchange(self, URL, headers, body, TIMEOUT_S, "stt_first", Callable(), stop)
	if stop.get("stop", false):
		return _failure("cancelled", "")
	var result := _result(outcome, seconds)
	if outcome.has("reused"):
		result["reused"] = outcome.reused
	TurnTiming.note_stt("inworld", Time.get_ticks_msec() - started, str(result.error))
	return result


func _config() -> Dictionary:
	var config := {
		"modelId": MODEL, "audioEncoding": "LINEAR16",
		"sampleRateHertz": VoiceAudio.UPLOAD_RATE, "numberOfChannels": 1,
		"prompts": vocabulary(Game.people(), Game.evidence_rows()),
	}
	if Game.case_data is Dictionary:
		var language := str(Game.case_data.get("language", GameLanguage.CODE)).strip_edges()
		if language != "":
			config["language"] = language
	return config


static func _result(outcome: Dictionary, sent_seconds: float) -> Dictionary:
	var status := int(outcome.get("status", 0))
	var error := str(outcome.get("error", ""))
	if status == 401 or status == 403:
		return _failure("auth", "Ключ Inworld отклонён для распознавания.")
	if error in ["offline", "timeout"]:
		return _failure(error, UiStrings.NO_LINK)
	if status != 200 or error != "":
		return _failure("bad_response", "Распознавание не удалось.")
	var json := JSON.new()
	if json.parse(str(outcome.get("body", ""))) != OK or json.data is not Dictionary:
		return _failure("bad_response", "Распознавание не удалось.")
	var root: Dictionary = json.data
	if root.get("transcription") is not Dictionary:
		return _failure("bad_response", "Распознавание не удалось.")
	var transcript = root.transcription.get("transcript", "")
	if transcript is not String:
		return _failure("bad_response", "Распознавание не удалось.")
	var usage: Dictionary = root.usage if root.get("usage") is Dictionary else {}
	var ms = usage.get("transcribedAudioMs")
	var seconds := sent_seconds
	if (ms is float or ms is int) and ms >= 0:
		seconds = float(ms) / 1000.0
	SpendMeter.note_audio_seconds(MODEL, seconds)
	return _transcript_result(transcript, usage)


static func _transcript_result(transcript: String, usage: Dictionary) -> Dictionary:
	var text := transcript.strip_edges()
	if text == "" or hallucination(text):
		return _failure("empty", GameLanguage.text("stt_repeat"))
	return {"ok": true, "text": text, "error": "", "usage": usage}


static func _failure(kind: String, message: String) -> Dictionary:
	return {"ok": false, "text": "", "error": kind, "message": message, "usage": {}}


## Только две проекции экрана допроса: список собеседников и уже открытые улики/места.
static func vocabulary(people: Array, opened_evidence: Array) -> PackedStringArray:
	var candidates := PackedStringArray()
	for person in people:
		candidates.append(person.get("name", ""))
	for item in opened_evidence:
		candidates.append(item.get("title", ""))
	var words := PackedStringArray()
	var seen := {}
	var unsupported := RegEx.create_from_string(r"[^\p{L}\p{Nd}.,'():!?;-]+")
	var has_word := RegEx.create_from_string(r"[\p{L}\p{Nd}]")
	for raw in candidates:
		var term := raw.replace("’", "'").replace("‘", "'").replace("—", "-").replace("–", "-").replace("‑", "-")
		term = unsupported.sub(term, " ", true).strip_edges()
		var key := term.to_lower()
		if seen.has(key) or has_word.search(term) == null:
			continue
		words.append(term)
		seen[key] = true
		if words.size() == PROMPT_LIMIT:
			break
	return words


static func trim_silence(wav: PackedByteArray) -> PackedByteArray:
	if wav.size() <= 44:
		return PackedByteArray()
	var pcm := wav.slice(44)
	var frame := PhraseVad.FRAME_BYTES
	var start := 0
	while start + frame <= pcm.size() and _peak(pcm, start, frame) < MicClip.ENERGY:
		start += frame
	var finish := pcm.size()
	while finish - frame >= start and _peak(pcm, finish - frame, frame) < MicClip.ENERGY:
		finish -= frame
	if finish <= start:
		return PackedByteArray()
	return VoiceAudio.wav_bytes(pcm.slice(start, finish), VoiceAudio.UPLOAD_RATE)


static func voiced_seconds(wav: PackedByteArray) -> float:
	return float(maxi(wav.size() - 44, 0)) / 2.0 / VoiceAudio.UPLOAD_RATE


static func hallucination(text: String) -> bool:
	var flat := text.strip_edges().to_lower()
	for marker in ["продолжение следует", "субтитры сделал dimatorzok", "спасибо за просмотр"]:
		if flat.contains(marker):
			return true
	return false


static func _peak(pcm: PackedByteArray, offset: int, length: int) -> int:
	var peak := 0
	var index := offset
	while index + 1 < offset + length and index + 1 < pcm.size():
		var sample := pcm[index] | (pcm[index + 1] << 8)
		if sample >= 32768:
			sample -= 65536
		peak = maxi(peak, absi(sample))
		index += 2
	return peak
