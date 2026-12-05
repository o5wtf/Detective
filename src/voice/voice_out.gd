class_name VoiceOut
extends SpeechBackend
## Разъём «Озвучка» поверх GeminiTtsBackend. Сеть остаётся в главном потоке:
## опрос HTTP делает сам бэкенд, отдельный поток сюда не добавляется.
## Сначала кэш (ключ без модели), потом дневной лимит.


const MAX_TRIES := 5

var gemini: GeminiTtsBackend
var _gate: AttemptGate
var _token := 0
var _hold := false
var _held_ok := false
var _held_error := ""
var _player: AudioStreamPlayer
var _cache_line := ""


func _ready() -> void:
	keeps_failed_line = true
	gemini = GeminiTtsBackend.new()
	gemini.name = "GeminiTts"
	add_child(gemini)
	_gate = AttemptGate.new()
	_gate.inner = gemini.transport
	gemini.transport = _gate
	gemini.started.connect(_relay_started)
	gemini.finished.connect(_relay_finished)
	gemini.speech_error.connect(_relay_error)


func use_transport(next: Object) -> void:
	if _gate == null:
		_gate = AttemptGate.new()
	_gate.inner = next
	if gemini != null:
		gemini.transport = _gate


func speak(line_id: String, text: String, voice_hint: String = "", style: String = "") -> void:
	var token := _bump()
	var spoken := text.strip_edges()
	var voice := voice_hint.strip_edges()
	if voice == "":
		voice = VoiceCast.FEMALE
	if spoken == "":
		speech_error.emit(line_id, "empty")
		return
	var key := TtsCache.key_for("", voice, style, spoken)
	var cached := TtsCache.read(key)
	if not cached.is_empty():
		_play_cached(token, line_id, cached)
		return
	var models := VoiceBudget.plan()
	if models.is_empty():
		speech_error.emit(line_id, "quota_daily")
		return
	if _gate != null:
		_gate.left = MAX_TRIES
	var saved_model = TtsQuota.selected_override
	var saved_fallback = TtsQuota.fallback_override
	var last := "quota_daily"
	for model in models:
		if token != _token:
			_restore_quota(saved_model, saved_fallback)
			return
		_force_model(model)
		_hold = true
		_held_ok = false
		_held_error = ""
		await gemini.speak(line_id, spoken, voice, style)
		_hold = false
		if token != _token:
			_restore_quota(saved_model, saved_fallback)
			return
		if _held_ok:
			VoiceBudget.mark_success(model)
			_restore_quota(saved_model, saved_fallback)
			finished.emit(line_id)
			return
		last = _held_error if _held_error != "" else "bad_response"
		if _daily(last):
			VoiceBudget.mark_exhausted(model)
			continue
		_restore_quota(saved_model, saved_fallback)
		speech_error.emit(line_id, last)
		return
	_restore_quota(saved_model, saved_fallback)
	speech_error.emit(line_id, "quota_daily" if _daily(last) or last == "" else last)


func prefetch(text: String, voice_hint: String = "", style: String = "") -> String:
	var spoken := text.strip_edges()
	if spoken == "":
		return "skip"
	var voice := voice_hint.strip_edges()
	if voice == "":
		voice = VoiceCast.FEMALE
	if not TtsCache.read(TtsCache.key_for("", voice, style, spoken)).is_empty():
		return "cached"
	var models := VoiceBudget.plan()
	if models.is_empty() or gemini == null:
		return "error"
	var saved_model = TtsQuota.selected_override
	var saved_fallback = TtsQuota.fallback_override
	if _gate != null:
		_gate.left = MAX_TRIES
	var model := str(models[0])
	_force_model(model)
	var status := await gemini.prefetch(spoken, voice, style)
	if status == "stored":
		VoiceBudget.mark_success(model)
	_restore_quota(saved_model, saved_fallback)
	return status


func stop() -> void:
	_bump()
	_hold = false
	_stop_player()
	if gemini != null:
		gemini.stop()
	if _gate != null:
		_gate.cancel()


func suspend_playback() -> void:
	if _player != null and is_instance_valid(_player) and _player.playing:
		_player.stream_paused = true
	if gemini != null:
		gemini.suspend_playback()


func resume_playback() -> void:
	if _player != null and is_instance_valid(_player) and _player.stream_paused:
		_player.stream_paused = false
	if gemini != null:
		gemini.resume_playback()


func diagnostics() -> Dictionary:
	if gemini != null:
		return gemini.diagnostics()
	return {"has_feature": false, "voices": 0, "russian": 0, "voice_id": "", "error": ""}


func _play_cached(token: int, line_id: String, pcm: PackedByteArray) -> void:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = GeminiTtsBackend.SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	if _player == null or not is_instance_valid(_player):
		_player = AudioStreamPlayer.new()
		_player.name = "CachePlayer"
		_player.finished.connect(_cache_finished)
		add_child(_player)
	_cache_line = line_id
	_player.stream = stream
	_player.play()
	started.emit(line_id)
	if token != _token:
		_stop_player()


func _cache_finished() -> void:
	var line_id := _cache_line
	_cache_line = ""
	if line_id == "":
		return
	finished.emit(line_id)


func _stop_player() -> void:
	_cache_line = ""
	if _player != null and is_instance_valid(_player):
		_player.stop()


func _relay_started(line_id: String) -> void:
	started.emit(line_id)


func _relay_finished(_line_id: String) -> void:
	if _hold:
		_held_ok = true
		_held_error = ""


func _relay_error(_line_id: String, kind: String) -> void:
	if _hold:
		_held_ok = false
		_held_error = kind
		return
	speech_error.emit(_line_id, kind)


func _force_model(model: String) -> void:
	TtsQuota.selected_override = model
	TtsQuota.fallback_override = false
	TtsQuota.clear(model)


func _restore_quota(model, fallback) -> void:
	TtsQuota.selected_override = model
	TtsQuota.fallback_override = fallback


func _bump() -> int:
	_token += 1
	return _token


func _daily(kind: String) -> bool:
	return kind == "quota_daily" or kind.begins_with("Озвучка на сегодня")


class AttemptGate:
	extends RefCounted
	## Считает вызовы stream. Сам HTTP не открывает: его опрашивает транспорт бэкенда.

	var inner: Object = null
	var left: int = VoiceOut.MAX_TRIES

	func stream(request: Dictionary):
		if left <= 0:
			return {"ok": false, "error": "rate_limited", "status": 429, "retry_after": 0.0, "usage": {}}
		left -= 1
		if inner == null or not inner.has_method("stream"):
			return {"ok": false, "error": "offline", "status": 0, "usage": {}}
		var pending: Variant = inner.call("stream", request)
		if pending is Dictionary:
			return pending
		return await pending

	func cancel() -> void:
		if inner != null and inner.has_method("cancel"):
			inner.call("cancel")
