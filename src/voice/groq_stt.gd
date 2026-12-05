class_name GroqStt
extends SttBackend
## Groq whisper-large-v3-turbo. Ключ в тело и журнал не пишется.


const MODEL := "whisper-large-v3-turbo"
const URL := "https://api.groq.com/openai/v1/audio/transcriptions"
const TIMEOUT_S := 20.0
const MIN_VOICED_S := 0.3
const MAX_SECONDS := 30.0
const NO_SPEECH := 0.6
const MIN_LOGPROB := -1.0
const HALLUCINATIONS: PackedStringArray = [
	"продолжение следует",
	"субтитры сделал dimatorzok",
	"спасибо за просмотр",
]

var api_key: String = ""
var hint: String = ""
var prompt_language: String = "ru"
var transport: Object = null


func _ready() -> void:
	if api_key == "":
		api_key = LLMConfig.load_settings().groq_key


func set_hint(text: String) -> void:
	hint = text


func transcribe(wav: PackedByteArray) -> Dictionary:
	if api_key.strip_edges() == "":
		return {"ok": false, "text": "", "error": "auth", "message": "Нет ключа для распознавания.", "usage": {}}
	var voiced := trim_silence(wav)
	if voiced_seconds(voiced) < MIN_VOICED_S:
		return {"ok": false, "text": "", "error": "empty", "message": "", "usage": {}}
	var body := build_multipart(voiced, hint, prompt_language)
	var outcome: Dictionary = await _post(body)
	var status := int(outcome.get("status", 0))
	if status == 401 or status == 403:
		return {"ok": false, "text": "", "error": "auth", "message": "Ключ отклонён.", "usage": {}}
	if status != 200:
		var kind := "offline" if str(outcome.get("error", "")) == "offline" or str(outcome.get("error", "")) == "timeout" else "bad_response"
		return {"ok": false, "text": "", "error": kind, "message": UiStrings.NO_LINK if kind == "offline" else "Распознавание не удалось.", "usage": {}}
	var parsed := parse_verbose(str(outcome.get("body", "")))
	if parsed.get("ok", false):
		SpendMeter.note_audio_seconds(MODEL, voiced_seconds(voiced))
	return parsed


func _post(body: PackedByteArray) -> Dictionary:
	if transport != null:
		return await transport.call("request", URL, _headers(), body, TIMEOUT_S)
	return await HttpSession.exchange_raw(self, URL, _headers(), body, TIMEOUT_S, "stt_first")


func _headers() -> PackedStringArray:
	var headers := PackedStringArray()
	headers.append("Authorization: Bearer %s" % api_key.strip_edges())
	headers.append("Content-Type: multipart/form-data; boundary=%s" % _boundary())
	return headers


static func _boundary() -> String:
	return "DetectiveGroqBoundary"


static func build_multipart(wav: PackedByteArray, hint_text: String, language: String) -> PackedByteArray:
	var boundary := _boundary()
	var lang := language.strip_edges()
	if lang == "":
		lang = "ru"
	var chunks: Array[PackedByteArray] = []
	chunks.append(_field(boundary, "file", wav, "speech.wav", "audio/wav"))
	chunks.append(_field(boundary, "model", MODEL.to_utf8_buffer()))
	chunks.append(_field(boundary, "language", lang.to_utf8_buffer()))
	chunks.append(_field(boundary, "response_format", "verbose_json".to_utf8_buffer()))
	chunks.append(_field(boundary, "temperature", "0".to_utf8_buffer()))
	var prompt := hint_text.strip_edges()
	if prompt != "":
		chunks.append(_field(boundary, "prompt", prompt.to_utf8_buffer()))
	var out := PackedByteArray()
	for chunk in chunks:
		out.append_array(chunk)
	out.append_array(("--%s--\r\n" % boundary).to_utf8_buffer())
	return out


static func _field(boundary: String, name: String, data: PackedByteArray, filename: String = "", mime: String = "") -> PackedByteArray:
	var head := "--%s\r\nContent-Disposition: form-data; name=\"%s\"" % [boundary, name]
	if filename != "":
		head += "; filename=\"%s\"" % filename
	head += "\r\n"
	if mime != "":
		head += "Content-Type: %s\r\n" % mime
	head += "\r\n"
	var out := head.to_utf8_buffer()
	out.append_array(data)
	out.append_array("\r\n".to_utf8_buffer())
	return out


static func trim_silence(wav: PackedByteArray) -> PackedByteArray:
	if wav.size() <= 44:
		return PackedByteArray()
	var pcm := wav.slice(44)
	var frame := 640
	var start := 0
	while start + frame <= pcm.size() and _peak(pcm, start, frame) < 400:
		start += frame
	var finish := pcm.size()
	while finish - frame >= start and _peak(pcm, finish - frame, frame) < 400:
		finish -= frame
	if finish <= start:
		return PackedByteArray()
	var kept := pcm.slice(start, finish)
	var cap := int(MAX_SECONDS * 16000.0) * 2
	if kept.size() > cap:
		kept = kept.slice(0, cap)
	return VoiceAudio.wav_bytes(kept, VoiceAudio.UPLOAD_RATE)


static func voiced_seconds(wav: PackedByteArray) -> float:
	return float(maxi(wav.size() - 44, 0)) / 2.0 / 16000.0


static func parse_verbose(body: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(body)
	if parsed is not Dictionary:
		return {"ok": false, "text": "", "error": "bad_response", "usage": {}}
	var root := parsed as Dictionary
	var segments: Array = root.get("segments", []) if root.get("segments") is Array else []
	var kept := PackedStringArray()
	if segments.is_empty():
		var whole := str(root.get("text", "")).strip_edges()
		if whole != "" and not hallucination(whole):
			kept.append(whole)
	else:
		for raw in segments:
			if raw is not Dictionary:
				continue
			var row := raw as Dictionary
			if float(row.get("no_speech_prob", 0.0)) > NO_SPEECH:
				continue
			if float(row.get("avg_logprob", 0.0)) < MIN_LOGPROB:
				continue
			var piece := str(row.get("text", "")).strip_edges()
			if piece == "" or hallucination(piece):
				continue
			kept.append(piece)
	var text := " ".join(kept).strip_edges()
	if text == "" or hallucination(text):
		return {"ok": false, "text": "", "error": "empty", "usage": {}}
	return {"ok": true, "text": text, "error": "", "usage": {}}


static func hallucination(text: String) -> bool:
	var flat := text.strip_edges().to_lower()
	for marker in HALLUCINATIONS:
		if flat == marker or flat.contains(marker):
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
