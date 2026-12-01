class_name GeminiTtsBackend
extends SpeechBackend
## Gemini 3.8 Flash-Lite TTS. PCM 24 кГц начинается с первого целого сэмпла.
## События SSE разбираются по мере чтения тела. При ошибке после повторов
## системный голос не включается: это решает очередь.


const MODEL := "gemini-3.8-flash-lite-tts"
const SAMPLE_RATE := 24000
const BUFFER_SECONDS := 1.0
## Меньше 0.15 с, но не ниже одного короткого буфера: иначе на устройстве слышны разрывы.
const PREFILL_SECONDS := 0.06
const PREFILL_MIN_SECONDS := 0.04
const MAX_ATTEMPTS := 3
## Короткий 429 (в минуту) можно повторить, но не дольше этой паузы.
## Ожидание окна VoiceRateLimiter длиннее этого — реплика пропускается, без минутной паузы.
const SHORT_RETRY_CAP_S := 2.0
const INPUT_USD_PER_MILLION := 0.50
const OUTPUT_USD_PER_MILLION := 6.0
## Тот же учёт токенов, что у lite. Минута flash ~$0.014 против ~$0.009 у lite.
const FLASH_INPUT_USD_PER_MILLION := 0.50 * (0.014 / 0.009)
const FLASH_OUTPUT_USD_PER_MILLION := 6.0 * (0.014 / 0.009)

var transport: Object = null
var api_key: String = ""
var limiter: VoiceRateLimiter = VoiceRateLimiter.new()
var sink: Object = null
var use_cache: bool = true
var _instant: bool = false
var _clock_s: float = 0.0
var _generation: int = 0
var _player: AudioStreamPlayer = null
var _playback: AudioStreamGeneratorPlayback = null
var _line_id: String = ""
var _started_line: bool = false
var _download_done: bool = false
var _device_capacity: int = 0
var _pcm_carry: PackedByteArray = PackedByteArray()
var _pending: PackedVector2Array = PackedVector2Array()
var _capture: PackedByteArray = PackedByteArray()
var _silent: bool = false
var _live: bool = false
var _prefetch_gen: int = 0
var _closed_line: String = ""
var _fail_kind: String = ""
var _active_text: String = ""
var _active_voice: String = ""
var _active_style: String = ""
var _active_model: String = ""
var _wait_timer: Timer = null
var _voiced_model: String = ""
var _cache_text: String = ""
var _cache_voice: String = ""
var _cache_style: String = ""
var _capture_stored: bool = false
var _filler_job: bool = false
## Вызывается один раз перед ожиданием лимита. Нужен, чтобы живая реплика обогнала подготовку.
var before_wait: Callable = Callable()


func _ready() -> void:
	keeps_failed_line = true
	if api_key == "":
		var config := LLMConfig.load_settings()
		api_key = config.api_key
	if transport == null:
		var live := GeminiTtsTransport.new()
		transport = live
		add_child(live)


func speak(line_id: String, text: String, voice_hint: String = "", style: String = "") -> void:
	_begin_live()
	var token := _generation
	var spoken := text.strip_edges()
	_closed_line = ""
	_fail_kind = ""
	_line_id = line_id
	_capture_stored = false
	_cache_text = ""
	_reset_audio()
	_line_id = line_id
	if spoken == "":
		_finish_speak(token, line_id, spoken, "", style)
		return
	var voice := voice_hint.strip_edges()
	if voice == "":
		voice = VoiceCast.FEMALE
	var fetched: Dictionary = await _fetch(token, spoken, voice, style, false)
	if _closed_line == line_id or token != _generation:
		if _closed_line != line_id:
			_fail_kind = "stopped"
			_finish_speak(token, line_id, spoken, voice, style)
		return
	if not fetched.get("ok", false):
		_fail_kind = format_voice_error(str(fetched.get("error", "bad_response")), int(fetched.get("status", 0)), api_key)
		_finish_speak(token, line_id, spoken, voice, style)
		return
	_announce(str(fetched.get("model", "")), str(fetched.get("reason", "")))
	if fetched.get("cached", false):
		await _wait_until_heard(token)
		_finish_speak(token, line_id, spoken, voice, style)
		return
	_note_usage(str(fetched.get("model", "")), fetched.get("usage", {}))
	_store_capture(spoken, voice, style)
	_download_done = true
	_maybe_open(true)
	if _started_line:
		await _wait_until_heard(token)
	else:
		_fail_kind = format_voice_error("no_audio", int(fetched.get("status", 200)), api_key)
	_finish_speak(token, line_id, spoken, voice, style)


func prefetch(text: String, voice_hint: String = "", style: String = "") -> String:
	var token := _prefetch_gen
	_capture_stored = false
	var spoken := text.strip_edges()
	if spoken == "":
		return "skip"
	var voice := voice_hint.strip_edges()
	if voice == "":
		voice = VoiceCast.FEMALE
	var fetched: Dictionary = await _fetch(token, spoken, voice, style, true)
	if token != _prefetch_gen or _live or str(fetched.get("error", "")) == "stopped":
		_silent = false
		return "yielded"
	_silent = false
	if not fetched.get("ok", false):
		return "error"
	if fetched.get("cached", false):
		return "cached"
	_note_usage(str(fetched.get("model", "")), fetched.get("usage", {}))
	if use_cache and not _capture_stored:
		var cache_text := _cache_text if _cache_text != "" else spoken
		var cache_voice := _cache_voice if _cache_voice != "" else voice
		var cache_style := _cache_style if _cache_style != "" else style
		TtsCache.write(_cache_key(cache_text, cache_voice, cache_style, str(fetched.get("model", ""))), _capture)
	_reset_audio()
	return "stored"


func capture_filler(text: String, voice: String, model: String) -> Dictionary:
	var empty := PackedByteArray()
	if _live or _filler_job:
		return {"ok": false, "error": "busy", "pcm": empty}
	var key := TtsCache.key_for(model, voice, "", text)
	var cached := TtsCache.read(key)
	if not cached.is_empty():
		return {"ok": true, "error": "", "pcm": cached}
	if limiter.delay_for(_now()) > 0.0:
		return {"ok": false, "error": "limited", "pcm": empty}
	limiter.mark(_now())
	_filler_job = true
	_capture = PackedByteArray()
	_line_id = "filler"
	var result: Dictionary = await _send(text, voice, "", model)
	var pcm := _capture.duplicate()
	_capture = PackedByteArray()
	_line_id = ""
	_filler_job = false
	if not result.get("ok", false):
		return {
			"ok": false,
			"error": str(result.get("error", "bad_response")),
			"retry_after": float(result.get("retry_after", 1.0)),
			"pcm": empty,
		}
	if pcm.is_empty():
		return {"ok": false, "error": "no_audio", "pcm": empty}
	TtsCache.write(key, pcm)
	return {"ok": true, "error": "", "pcm": pcm}


func stop() -> void:
	_generation += 1
	_prefetch_gen += 1
	_cancel_wait()
	_live = false
	_silent = false
	_reset_audio()
	_close_playback()
	if transport != null and transport.has_method("cancel"):
		transport.call("cancel")


func diagnostics() -> Dictionary:
	return {"has_feature": true, "voices": 0, "russian": 0, "voice_id": "", "error": ""}


static func build_request(text: String, voice_name: String, style: String) -> Dictionary:
	var part := {"text": text}
	var tone := style.strip_edges()
	if tone != "":
		part["speechMetadata"] = {"style": tone}
	return {
		"contents": [{"role": "user", "parts": [part]}],
		"generationConfig": {
			"responseModalities": ["AUDIO"],
			"speechConfig": {
				"voiceConfig": {
					"prebuiltVoiceConfig": {"voiceName": voice_name},
				},
			},
		},
	}


static func format_voice_error(kind: String, status: int, secret: String = "") -> String:
	var clean := kind.strip_edges()
	if clean == "":
		clean = "bad_response"
	var shown := clean
	if status > 0:
		shown = "%s http=%d" % [clean, status]
	shown = _redact(shown, secret)
	var friendly := _friendly_voice_error(clean, status)
	if friendly == "":
		return shown
	_log_technical(shown)
	return _redact(friendly, secret)


static func _friendly_voice_error(kind: String, _status: int) -> String:
	match kind:
		"gemini_key":
			return "Нет ключа Gemini"
		"quota_daily":
			return "Озвучка на сегодня исчерпана, обновится в %s" % _quota_clock()
		"rate_limited":
			return "Слишком много запросов озвучки. Повторите чуть позже."
		"timeout":
			return "Озвучка не ответила вовремя."
		_:
			return ""


static func _quota_clock() -> String:
	var until := PacificTime.next_midnight_utc(int(Time.get_unix_time_from_system()))
	var stamp := PacificTime.format_local(until)
	var parts := stamp.split(" ")
	if parts.size() >= 2:
		return str(parts[1])
	return stamp


static func _log_technical(line: String) -> void:
	var text := line.strip_edges()
	if text == "":
		return
	DirAccess.make_dir_absolute("user://logs")
	var path := "user://logs/errors.log"
	var prior := ""
	if FileAccess.file_exists(path):
		prior = FileAccess.get_file_as_string(path)
	if prior.length() > 1024 * 1024:
		prior = prior.substr(prior.length() - 512 * 1024)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(prior)
	file.store_line(text)
	file.close()


static func _redact(shown: String, secret: String) -> String:
	var hidden := secret.strip_edges()
	if hidden.length() >= 8 and shown.contains(hidden):
		shown = shown.replace(hidden, "[redacted]")
	return shown


## Чтение тела только пока статус ещё BODY. Иначе движок печатает condition error.
static func body_chunk(status: int, reader: Callable) -> PackedByteArray:
	if status != HTTPClient.STATUS_BODY or not reader.is_valid():
		return PackedByteArray()
	var data: Variant = reader.call()
	if data is PackedByteArray:
		return data
	return PackedByteArray()


## Склеивает PCM16 между кусками. Нечётный хвост остаётся до следующего куска.
static func take_aligned(carry: PackedByteArray, incoming: PackedByteArray) -> Dictionary:
	var joined := PackedByteArray()
	joined.append_array(carry)
	joined.append_array(incoming)
	var even := joined.size() - (joined.size() % 2)
	return {"ready": joined.slice(0, even), "carry": joined.slice(even)}


static func pcm16_to_frames(bytes: PackedByteArray) -> PackedVector2Array:
	var count := int(bytes.size() / 2)
	var frames := PackedVector2Array()
	frames.resize(count)
	for index in count:
		var sample := int(bytes[index * 2]) | (int(bytes[index * 2 + 1]) << 8)
		if sample >= 32768:
			sample -= 65536
		var amp := float(sample) / 32768.0
		frames[index] = Vector2(amp, amp)
	return frames


func _fetch(token: int, spoken: String, voice: String, style: String, silent_job: bool) -> Dictionary:
	if before_wait.is_valid():
		var hook := before_wait
		before_wait = Callable()
		await hook.call()
	if token != _generation and not silent_job:
		return {"ok": false, "error": "stopped", "status": 0}
	if silent_job and (token != _prefetch_gen or _live):
		return {"ok": false, "error": "stopped", "status": 0}
	var now := TtsQuota.now_unix()
	var choice := TtsQuota.choose(now)
	var model := str(choice.get("model", TtsQuota.selected()))
	var reason := str(choice.get("reason", "primary"))
	var probe := bool(choice.get("probe", false))
	if bool(choice.get("skip", false)):
		return {"ok": false, "error": "quota_daily", "status": 429, "model": model, "reason": reason}
	var hops := 0
	while hops < TtsQuota.chain().size():
		hops += 1
		var parts := _cache_parts(spoken, voice, style)
		var key := _cache_key(str(parts.get("text", "")), str(parts.get("voice", "")), str(parts.get("style", "")), model)
		if use_cache and not TtsCache.read(key).is_empty():
			if not silent_job:
				_push_pcm(TtsCache.read(key))
				_download_done = true
				_maybe_open(true)
			return {"ok": true, "cached": true, "model": model, "reason": "cache", "status": 200, "usage": {}}
		if api_key.strip_edges() == "":
			return {"ok": false, "error": "gemini_key", "status": 0, "model": model, "reason": reason}
		if probe:
			TtsQuota.mark_probe(now)
			probe = false
		if silent_job:
			_silent = true
			_line_id = "prefetch"
		var result: Dictionary = await _one_model(token, spoken, voice, style, model, silent_job)
		if str(result.get("error", "")) == "stopped":
			return result
		if result.get("ok", false):
			if model == TtsQuota.selected():
				TtsQuota.clear(model)
			_voiced_model = model
			_cache_text = str(parts.get("text", spoken))
			_cache_voice = str(parts.get("voice", voice))
			_cache_style = str(parts.get("style", style))
			return {
				"ok": true,
				"cached": false,
				"model": model,
				"reason": reason,
				"status": int(result.get("status", 200)),
				"usage": result.get("usage", {}),
			}
		var kind := str(result.get("error", "bad_response"))
		if kind == "quota_daily" and TtsQuota.fallback_enabled():
			TtsQuota.mark_exhausted(model, TtsQuota.now_unix())
			var nxt := TtsQuota.next_open(model, TtsQuota.now_unix())
			if nxt != "":
				model = nxt
				reason = "quota_daily"
				_reset_audio()
				if silent_job:
					_line_id = "prefetch"
				continue
		return {"ok": false, "error": kind, "status": int(result.get("status", 0)), "model": model, "reason": reason, "message": str(result.get("message", ""))}
	return {"ok": false, "error": "quota_daily", "status": 429, "model": model, "reason": reason}


func _cache_parts(spoken: String, voice: String, style: String) -> Dictionary:
	return {"text": spoken, "voice": voice, "style": style}


func _one_model(token: int, spoken: String, voice: String, style: String, model: String, silent_job: bool) -> Dictionary:
	var attempt := 0
	var result: Dictionary = {"ok": false, "error": "bad_response", "status": 0, "usage": {}}
	while attempt < MAX_ATTEMPTS:
		if (not silent_job and token != _generation) or (silent_job and (token != _prefetch_gen or _live)):
			return {"ok": false, "error": "stopped", "status": 0, "usage": {}}
		var wait := limiter.delay_for(_now())
		if wait > SHORT_RETRY_CAP_S:
			return {"ok": false, "error": "rate_limited", "status": 429, "retry_after": wait, "usage": {}}
		if wait > 0.0:
			if _instant:
				if silent_job:
					await get_tree().process_frame
				if (not silent_job and token != _generation) or (silent_job and (token != _prefetch_gen or _live)):
					return {"ok": false, "error": "stopped", "status": 0, "usage": {}}
				_clock_s += wait
			else:
				await _sleep(minf(wait, 1.0) if silent_job else wait)
		if (not silent_job and token != _generation) or (silent_job and (token != _prefetch_gen or _live)):
			return {"ok": false, "error": "stopped", "status": 0, "usage": {}}
		limiter.mark(_now())
		_reset_audio()
		_line_id = "prefetch" if silent_job else _line_id
		if not silent_job:
			_line_id = _line_id if _line_id != "" else "line"
		result = await _send(spoken, voice, style, model)
		if _closed_line == _line_id and not silent_job:
			return {"ok": false, "error": "stopped", "status": 0, "usage": {}}
		if str(result.get("error", "")) == "stopped":
			return result
		if result.get("ok", false):
			return result
		var kind := str(result.get("error", "bad_response"))
		if kind == "":
			kind = "bad_response"
		attempt += 1
		_reset_audio()
		if not silent_job:
			_line_id = _line_id
		if attempt >= MAX_ATTEMPTS or not _retries(kind):
			result["error"] = kind
			return result
		var pause := float(result.get("retry_after", 1.0))
		if pause < 0.0:
			pause = 1.0
		if kind == "rate_limited":
			pause = minf(pause, SHORT_RETRY_CAP_S)
		if _instant:
			_clock_s += pause
		else:
			await _sleep(pause)
	return result


func _announce(model: String, reason: String) -> void:
	var line := "tts model=%s reason=%s" % [model, reason]
	if is_instance_valid(Speaker):
		Speaker.note_line(line)
	TurnTiming.note_tts(model, reason)


func _send(text: String, voice_name: String, style: String, model: String) -> Dictionary:
	var request := {
		"path": "/v1beta/models/%s:streamGenerateContent?alt=sse" % model,
		"body": build_request(text, voice_name, style),
		"timeout_s": 30.0,
		"api_key": api_key,
		"on_chunk": _push_pcm,
	}
	if not _filler_job:
		TurnTiming.mark("tts_sent")
	_active_text = text
	_active_voice = voice_name
	_active_style = style
	_active_model = model
	if transport is GeminiTtsTransport:
		(transport as GeminiTtsTransport).on_settled = _on_transport_done
	var pending: Variant = transport.call("stream", request)
	if pending is Dictionary:
		return pending
	return await pending


func _process(_delta: float) -> void:
	if _filler_job or _line_id == "" or _closed_line == _line_id:
		return
	_feed()
	if _download_done and _started_line and _heard():
		_finish_speak(_generation, _line_id, _active_text, _active_voice, _active_style)


func _on_transport_done(outcome: Dictionary) -> void:
	if _filler_job:
		_log_tts(outcome)
		return
	_log_tts(outcome)
	if _closed_line == _line_id:
		return
	if not bool(outcome.get("ok", false)):
		var kind := str(outcome.get("error", "bad_response"))
		if kind == "" or kind == "stopped" or kind == "quota_daily" or _retries(kind):
			return
		_fail_kind = format_voice_error(kind, int(outcome.get("status", 0)), api_key)
		_finish_speak(_generation, _line_id, _active_text, _active_voice, _active_style)
		return
	_download_done = true
	_maybe_open(true)
	if _started_line and _heard():
		_finish_speak(_generation, _line_id, _active_text, _active_voice, _active_style)
	elif not _started_line:
		_fail_kind = format_voice_error("no_audio", int(outcome.get("status", 200)), api_key)
		_finish_speak(_generation, _line_id, _active_text, _active_voice, _active_style)


func _log_tts(outcome: Dictionary) -> void:
	var diag: Dictionary = outcome.get("diag", {})
	if diag.is_empty():
		return
	var line := "tts status=%s type=%s bytes=%s events=%s audio=%s exit=%s" % [
		str(diag.get("status", "")),
		str(diag.get("content_type", "")),
		str(diag.get("bytes", 0)),
		str(diag.get("events", 0)),
		str(diag.get("audio", 0)),
		str(diag.get("exit", "")),
	]
	if is_instance_valid(Speaker):
		Speaker.note_line(line)


func _push_pcm(bytes: PackedByteArray) -> void:
	if _line_id == "":
		return
	var aligned := take_aligned(_pcm_carry, bytes)
	_pcm_carry = aligned["carry"] as PackedByteArray
	var ready := aligned["ready"] as PackedByteArray
	if ready.is_empty():
		return
	var frames := pcm16_to_frames(ready)
	if frames.is_empty():
		return
	_capture.append_array(ready)
	if _filler_job:
		return
	_pending.append_array(frames)
	TurnTiming.mark("first_audio")
	if not _started_line and is_instance_valid(Speaker):
		Speaker.stop_filler()
	_maybe_open(false)
	_feed()


func _begin_live() -> void:
	_live = true
	_prefetch_gen += 1
	_silent = false
	if transport != null and transport.has_method("cancel"):
		transport.call("cancel")


func _end_live() -> void:
	_live = false


func _cache_key(text: String, voice: String, style: String, model: String) -> String:
	return TtsCache.key_for(model, voice, style, text)


func _play_cached(token: int, text: String, voice: String, style: String, model: String) -> bool:
	if not use_cache or token != _generation:
		return false
	var cached := TtsCache.read(_cache_key(text, voice, style, model))
	if cached.is_empty():
		return false
	_push_pcm(cached)
	_download_done = true
	_maybe_open(true)
	return _started_line


func _store_capture(text: String, voice: String, style: String) -> void:
	if _capture_stored or not use_cache or _capture.is_empty():
		return
	var model := _active_model
	if model == "":
		model = _voiced_model if _voiced_model != "" else MODEL
	var cache_text := _cache_text if _cache_text != "" else text
	var cache_voice := _cache_voice if _cache_voice != "" else voice
	var cache_style := _cache_style if _cache_style != "" else style
	TtsCache.write(_cache_key(cache_text, cache_voice, cache_style, model), _capture)
	_capture_stored = true


func _maybe_open(download_finished: bool) -> void:
	if _silent or _started_line or _line_id == "" or _pending.is_empty():
		return
	var hardware := sink == null
	var prefill := maxf(PREFILL_SECONDS, PREFILL_MIN_SECONDS)
	if hardware and not download_finished and _pending.size() < int(SAMPLE_RATE * prefill):
		return
	_started_line = true
	_open_playback()
	TurnTiming.mark("playback_start")
	started.emit(_line_id)


func _feed() -> void:
	if not _started_line or _pending.is_empty():
		return
	var room := _frames_room()
	if room <= 0:
		return
	var count := mini(room, _pending.size())
	var batch := _pending.slice(0, count)
	_pending = _pending.slice(count)
	_write(batch)


func _frames_room() -> int:
	if sink != null:
		if sink.has_method("frames_available"):
			return maxi(int(sink.call("frames_available")), 0)
		return _pending.size()
	if _playback != null:
		return maxi(_playback.get_frames_available(), 0)
	return 0


func _device_buffered() -> int:
	if sink != null:
		if sink.has_method("buffered_frames"):
			return maxi(int(sink.call("buffered_frames")), 0)
		return 0
	if _playback == null:
		return 0
	var available := maxi(_playback.get_frames_available(), 0)
	if available > _device_capacity:
		_device_capacity = available
	if _device_capacity <= 0:
		return 1
	return maxi(_device_capacity - available, 0)


func _heard() -> bool:
	return _download_done and _pending.is_empty() and _device_buffered() == 0


func _wait_until_heard(token: int) -> void:
	var steps := 0
	while token == _generation:
		_maybe_open(true)
		_feed()
		if _heard():
			return
		steps += 1
		if steps > 100000:
			_fail_kind = "playback"
			return
		if _instant:
			if sink != null and sink.has_method("advance"):
				sink.call("advance")
			else:
				_fail_kind = "playback"
				return
		else:
			await get_tree().process_frame
	_fail_kind = "stopped"


func _finish_speak(token: int, line_id: String, spoken: String, voice: String, style: String) -> void:
	if _closed_line == line_id:
		_end_live()
		return
	var kind := _fail_kind
	if spoken == "":
		kind = "empty"
	elif token != _generation:
		kind = "stopped"
	elif kind == "" and _started_line and _heard():
		_store_capture(spoken, voice, style)
		kind = ""
	elif kind == "":
		kind = "no_audio" if not _started_line else "playback"
	_closed_line = line_id
	if kind == "":
		finished.emit(line_id)
	else:
		speech_error.emit(line_id, kind)
	_end_live()


func _write(frames: PackedVector2Array) -> void:
	if frames.is_empty():
		return
	if sink != null and sink.has_method("push"):
		sink.call("push", frames)
		return
	if _playback != null:
		_playback.push_buffer(frames)


func _reset_audio() -> void:
	_started_line = false
	_download_done = false
	_device_capacity = 0
	_pcm_carry = PackedByteArray()
	_pending = PackedVector2Array()
	_capture = PackedByteArray()


func _open_playback() -> void:
	if sink != null:
		if sink.has_method("start"):
			sink.call("start")
		return
	if _player == null:
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = SAMPLE_RATE
		generator.buffer_length = BUFFER_SECONDS
		_player = AudioStreamPlayer.new()
		_player.stream = generator
		add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback != null:
		_device_capacity = _playback.get_frames_available()


func _close_playback() -> void:
	_playback = null
	_device_capacity = 0
	if _player != null and is_instance_valid(_player):
		_player.stop()


func suspend_playback() -> void:
	if _player != null and is_instance_valid(_player) and _player.playing:
		_player.stream_paused = true


func resume_playback() -> void:
	if _player != null and is_instance_valid(_player) and _player.stream_paused:
		_player.stream_paused = false


func _note_usage(model: String, usage: Variant) -> void:
	if usage is not Dictionary:
		return
	var counts := usage as Dictionary
	var prompt := int(counts.get("promptTokenCount", counts.get("prompt", 0)))
	var output := int(counts.get("candidatesTokenCount", counts.get("output", 0)))
	SpendMeter.note(model, prompt, 0, output)


static func limit_kind(status: int, body: String) -> String:
	if status != 429:
		return ""
	if _daily_quota(body):
		return "quota_daily"
	return "rate_limited"


## Сутки — только явная квота в QuotaFailure.violations (quotaId / quotaMetric).
## Длинный retryDelay сам по себе остаётся минутным лимитом.
static func _daily_quota(body: String) -> bool:
	var parsed: Variant = JSON.parse_string(body)
	if parsed is not Dictionary:
		return false
	var err: Variant = (parsed as Dictionary).get("error", {})
	if err is not Dictionary:
		return false
	var details: Variant = (err as Dictionary).get("details", [])
	if details is not Array:
		return false
	for item in details:
		if item is not Dictionary:
			continue
		var info := item as Dictionary
		if not str(info.get("@type", "")).contains("QuotaFailure"):
			continue
		var violations: Variant = info.get("violations", [])
		if violations is not Array:
			continue
		for violation in violations:
			if violation is not Dictionary:
				continue
			var row := violation as Dictionary
			var label := "%s %s" % [str(row.get("quotaId", "")), str(row.get("quotaMetric", ""))]
			var lower := label.to_lower()
			if lower.contains("per_day") or lower.contains("perday"):
				return true
	return false


static func retry_seconds(body: String) -> float:
	var parsed: Variant = JSON.parse_string(body)
	if parsed is not Dictionary:
		return 1.0
	var err: Variant = (parsed as Dictionary).get("error", {})
	if err is not Dictionary:
		return 1.0
	var details: Variant = (err as Dictionary).get("details", [])
	if details is not Array:
		return 1.0
	for item in details:
		if item is not Dictionary:
			continue
		var info := item as Dictionary
		if not str(info.get("@type", "")).contains("RetryInfo"):
			continue
		var raw := str(info.get("retryDelay", "")).strip_edges()
		if raw.ends_with("ms"):
			return float(raw.trim_suffix("ms")) / 1000.0
		if raw.ends_with("s"):
			return float(raw.trim_suffix("s"))
	return 1.0


func _retries(kind: String) -> bool:
	return kind == "rate_limited" or kind == "overloaded"


func _now() -> float:
	if _instant:
		return _clock_s
	return Time.get_ticks_msec() / 1000.0


signal _sleep_done


func _sleep(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if _instant:
		_clock_s += seconds
		return
	var timer := Timer.new()
	timer.one_shot = true
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.wait_time = maxf(seconds, 0.05)
	add_child(timer)
	_wait_timer = timer
	timer.timeout.connect(_sleep_done.emit)
	timer.start()
	await _sleep_done
	if _wait_timer == timer:
		_wait_timer = null
	if is_instance_valid(timer):
		timer.queue_free()


func _cancel_wait() -> void:
	var timer := _wait_timer
	if timer == null:
		return
	_wait_timer = null
	if is_instance_valid(timer):
		timer.stop()
	_sleep_done.emit()


class GeminiTtsTransport:
	extends Node

	signal settled(outcome: Dictionary)

	var cancelled: bool = false
	## Вызывается в том же тике, что закрыл поток, даже если await сигнала не продолжился.
	var on_settled: Callable = Callable()
	## Тесты подставляют часы и клиент. В игре оба пустые: системные время и HTTPClient.
	var clock_ms: Callable = Callable()
	var http_factory: Callable = Callable()
	var _phase: String = ""
	var _done: bool = false
	var _saw_audio: bool = false
	var _status: int = 0
	var _bytes: int = 0
	var _content_type: String = ""
	var _exit: String = ""
	var _http: Object = null
	var _decoder: GeminiSseDecoder = null
	var _error_body: PackedByteArray = PackedByteArray()
	var _on_chunk: Variant = null
	var _path: String = ""
	var _body: String = ""
	var _api_key: String = ""
	var _result: Dictionary = {}
	var _timer: Timer = null
	var _parked: Object = null
	var _parked_ms: int = 0
	var _reused: bool = false
	var _stale_tried: bool = false
	var _saw_code: bool = false
	var _timeout_s: float = 30.0
	var _started_ms: int = 0
	var _threaded: bool = false
	var _from_thread: bool = false
	var _io_thread: Thread = null
	var _pcm_mutex: Mutex = Mutex.new()
	var _pcm_queue: Array = []
	## Тест подменяет клиент и всё равно гоняет опрос вне главного потока.
	var background: bool = false

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_timer = Timer.new()
		_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_timer.process_callback = Timer.TIMER_PROCESS_IDLE
		_timer.wait_time = 0.05
		_timer.one_shot = false
		_timer.timeout.connect(_tick)
		add_child(_timer)

	func _exit_tree() -> void:
		cancelled = true
		if _threaded and _http != null and _http.has_method("close"):
			_http.close()
		_join_thread()

	func _process(_delta: float) -> void:
		if _threaded:
			_drain_audio()
			return
		if _phase != "":
			_tick()

	func cancel() -> void:
		cancelled = true
		if _threaded:
			if _http != null and _http.has_method("close"):
				_http.close()
			return
		if _phase != "":
			_tick()
		elif _parked != null:
			_parked.close()
			_parked = null

	func stream(request: Dictionary) -> Dictionary:
		cancelled = false
		_done = false
		_saw_audio = false
		_status = 0
		_bytes = 0
		_content_type = ""
		_exit = ""
		_error_body = PackedByteArray()
		_decoder = null
		_on_chunk = request.get("on_chunk", Callable())
		_path = str(request.get("path", ""))
		_body = JSON.stringify(request.get("body", {}))
		_api_key = str(request.get("api_key", ""))
		_stale_tried = false
		_saw_code = false
		_timeout_s = float(request.get("timeout_s", 30.0))
		if _timeout_s <= 0.0:
			_timeout_s = 30.0
		_started_ms = _now_ms()
		_pcm_mutex.lock()
		_pcm_queue.clear()
		_pcm_mutex.unlock()
		_threaded = background or not http_factory.is_valid()
		if _threaded:
			_reused = false
			TurnTiming.note_tts_reused(false)
			_phase = "connect"
			if _timer != null:
				_timer.stop()
			_io_thread = Thread.new()
			_io_thread.start(_io_main)
			var background_outcome: Dictionary = await settled
			return background_outcome
		_http = _take_client()
		TurnTiming.note_tts_reused(_reused)
		if not _reused:
			var err: int = _http.connect_to_host(HttpSession.HOST, 443, TLSOptions.client())
			if err != OK:
				return _close_with(_outcome(false, 0, "offline", 0.0, {}))
		_phase = "connect"
		if _timer != null:
			_timer.start()
		_tick()
		if _done:
			return _result
		var outcome: Dictionary = await settled
		return outcome

	func _io_main() -> void:
		_from_thread = true
		_http = _make_http()
		if _http != null and _http.has_method("set_blocking_mode_enabled"):
			_http.call("set_blocking_mode_enabled", false)
		var err: int = FAILED
		if _http != null:
			err = _http.connect_to_host(HttpSession.HOST, 443, TLSOptions.client())
		if err != OK:
			_exit = "connect"
			_complete(_outcome(false, 0, "offline", 0.0, {}))
			_from_thread = false
			return
		_phase = "connect"
		while not _done:
			if cancelled:
				_exit = "cancelled"
				_complete(_outcome(false, _status, "stopped", 0.0, {}))
				break
			if _past_deadline():
				_exit = "timeout"
				_complete(_outcome(false, _status, "timeout", 0.0, {}))
				break
			_tick()
			if _done:
				break
			OS.delay_msec(5)
		_from_thread = false

	func _past_deadline() -> bool:
		if _saw_audio:
			return false
		return _now_ms() - _started_ms >= int(_timeout_s * 1000.0)

	func _join_thread() -> void:
		var thread := _io_thread
		_io_thread = null
		_threaded = false
		if thread != null and thread.is_started():
			thread.wait_to_finish()

	func _drain_audio() -> void:
		_pcm_mutex.lock()
		var batch: Array = _pcm_queue.duplicate()
		_pcm_queue.clear()
		_pcm_mutex.unlock()
		var callback: Variant = _on_chunk
		for pcm in batch:
			if pcm is PackedByteArray and callback is Callable:
				(callback as Callable).call(pcm)

	func _emit_settled(outcome: Dictionary) -> void:
		_drain_audio()
		_join_thread()
		if _timer != null:
			_timer.stop()
		_result = outcome
		settled.emit(outcome)
		if on_settled.is_valid():
			var callback := on_settled
			on_settled = Callable()
			callback.call(outcome)

	func _tick() -> void:
		if _phase == "" or _done or _http == null:
			return
		if cancelled:
			_exit = "cancelled"
			_complete(_outcome(false, _status, "stopped", 0.0, {}))
			return
		if _past_deadline():
			_exit = "timeout"
			_complete(_outcome(false, _status, "timeout", 0.0, {}))
			return
		_http.poll()
		var state: int = _http.get_status()
		if _phase == "connect":
			if state == HTTPClient.STATUS_CONNECTING or state == HTTPClient.STATUS_RESOLVING:
				return
			if state != HTTPClient.STATUS_CONNECTED:
				if _retry_stale():
					return
				_exit = "connect_%d" % state
				_complete(_outcome(false, 0, "offline", 0.0, {}))
				return
			var headers := PackedStringArray([
				"Content-Type: application/json",
				"x-goog-api-key: %s" % _api_key,
			])
			var err: int = _http.request(HTTPClient.METHOD_POST, _path, headers, _body)
			if err != OK or _link_dropped():
				if _retry_stale():
					return
				_exit = "request_%d" % err
				_complete(_outcome(false, 0, "offline", 0.0, {}))
				return
			_phase = "request"
			return
		if _phase == "request":
			if state == HTTPClient.STATUS_REQUESTING:
				return
			_status = int(_http.get_response_code())
			_saw_code = true
			_content_type = _header_value("content-type")
			if _status == 200:
				_decoder = GeminiSseDecoder.new()
			_phase = "body"
			return
		if state == HTTPClient.STATUS_BODY:
			var chunk := _take_chunk(_http)
			while not chunk.is_empty():
				_note_bytes(chunk)
				if _decoder == null:
					_error_body.append_array(chunk)
				else:
					for pcm in _decoder.push(chunk):
						_emit_pcm(_on_chunk, pcm)
				chunk = _take_chunk(_http)
			return
		_exit = "eof"
		if _decoder == null:
			var raw := _redact(_error_body.get_string_from_utf8())
			var kind := "eof"
			if _status == 429:
				kind = GeminiTtsBackend.limit_kind(_status, raw)
			elif _status != 200 and _status != 0:
				kind = _kind(_status)
			elif _status != 0:
				kind = "http_%d" % _status
			if _status != 0 and _status != 200:
				_exit = kind
			_complete(_outcome(false, _status, kind, GeminiTtsBackend.retry_seconds(raw), {}))
			return
		for pcm in _decoder.finish():
			_emit_pcm(_on_chunk, pcm)
		var events := _decoder.event_count
		var audio := _decoder.audio_parts
		if _bytes > 0 and events == 0:
			_exit = "parse_failure"
			_complete(_outcome(false, _status, "parse_failure", 0.0, _decoder.usage))
		elif audio == 0 or _status != 200:
			_exit = "no_audio" if _status == 200 else "http_%d" % _status
			var fail := "no_audio" if _status == 200 else _kind(_status)
			_complete(_outcome(false, _status, fail, 0.0, _decoder.usage))
		else:
			_complete(_outcome(true, _status, "", 0.0, _decoder.usage))

	func _complete(outcome: Dictionary) -> void:
		if _done:
			return
		if _from_thread:
			_done = true
			_phase = ""
			if _http != null:
				_http.close()
				_http = null
			outcome["diag"] = _diag()
			_result = outcome
			call_deferred("_emit_settled", outcome)
			return
		_done = true
		_phase = ""
		if _timer != null:
			_timer.stop()
		var keep := bool(outcome.get("ok", false)) and not cancelled and _http != null and int(_http.get_status()) == HTTPClient.STATUS_CONNECTED
		if keep:
			_parked = _http
			_parked_ms = _now_ms()
			_http = null
		elif _http != null:
			_http.close()
			_http = null
		_result = outcome
		outcome["diag"] = _diag()
		_result = outcome
		settled.emit(outcome)
		if on_settled.is_valid():
			var callback := on_settled
			on_settled = Callable()
			callback.call(outcome)

	func _close_with(outcome: Dictionary) -> Dictionary:
		_complete(outcome)
		return outcome

	func _now_ms() -> int:
		if clock_ms.is_valid():
			return int(clock_ms.call())
		return Time.get_ticks_msec()

	func _take_client() -> Object:
		if _parked != null:
			var age := _now_ms() - _parked_ms
			var alive := int(_parked.get_status()) == HTTPClient.STATUS_CONNECTED and age <= int(HttpSession.IDLE_REUSE_S * 1000.0)
			if alive:
				var kept: Object = _parked
				_parked = null
				_reused = true
				return kept
			_parked.close()
			_parked = null
		_reused = false
		return _make_http()


	func _retry_stale() -> bool:
		if not _reused or _stale_tried or _saw_code:
			return false
		_stale_tried = true
		_reused = false
		if _http != null:
			_http.close()
		_http = _make_http()
		var err: int = _http.connect_to_host(HttpSession.HOST, 443, TLSOptions.client())
		TurnTiming.note_tts_reused(false)
		if err != OK:
			return false
		_phase = "connect"
		return true


	func _link_dropped() -> bool:
		var state := int(_http.get_status())
		return state == HTTPClient.STATUS_DISCONNECTED or state == HTTPClient.STATUS_CONNECTION_ERROR


	func _make_http() -> Object:
		if http_factory.is_valid():
			var made: Variant = http_factory.call()
			if made != null:
				return made
		return HTTPClient.new()

	func _note_bytes(chunk: PackedByteArray) -> void:
		_bytes += chunk.size()

	func _header_value(name: String) -> String:
		if _http == null or not _http.has_method("get_response_headers"):
			return ""
		var wanted := name.to_lower()
		var headers: PackedStringArray = _http.call("get_response_headers")
		for header in headers:
			var line := str(header)
			var split := line.split(":", true, 1)
			if split.size() == 2 and split[0].strip_edges().to_lower() == wanted:
				return split[1].strip_edges()
		return ""

	func _redact(text: String) -> String:
		var clean := text
		if _api_key.length() >= 6:
			clean = clean.replace(_api_key, "[redacted]")
		return clean

	func _diag() -> Dictionary:
		var events := 0
		var audio := 0
		if _decoder != null:
			events = _decoder.event_count
			audio = _decoder.audio_parts
		return {
			"status": _status,
			"content_type": _content_type,
			"bytes": _bytes,
			"events": events,
			"audio": audio,
			"exit": _exit,
		}

	func _outcome(ok: bool, status: int, error_kind: String, retry_after: float, usage: Dictionary) -> Dictionary:
		return {"ok": ok, "status": status, "error": error_kind, "retry_after": retry_after, "usage": usage}

	func _take_chunk(http: Object) -> PackedByteArray:
		return GeminiTtsBackend.body_chunk(http.get_status(), Callable(http, "read_response_body_chunk"))

	func _emit_pcm(on_chunk: Variant, pcm: PackedByteArray) -> void:
		if pcm.is_empty() or on_chunk is not Callable:
			return
		_saw_audio = true
		if _from_thread:
			_pcm_mutex.lock()
			_pcm_queue.append(pcm)
			_pcm_mutex.unlock()
			return
		(on_chunk as Callable).call(pcm)

	func _kind(status: int) -> String:
		if status == 429:
			return "rate_limited"
		if status == 503 or status == 502 or status == 504:
			return "overloaded"
		if status == 401 or status == 403:
			return "auth"
		return "bad_response"

	func _retry_after(body: String) -> float:
		var parsed: Variant = JSON.parse_string(body)
		if parsed is not Dictionary:
			return 1.0
		var err: Variant = (parsed as Dictionary).get("error", {})
		if err is not Dictionary:
			return 1.0
		var details: Variant = (err as Dictionary).get("details", [])
		if details is not Array:
			return 1.0
		for item in details:
			if item is not Dictionary:
				continue
			var info := item as Dictionary
			if not str(info.get("@type", "")).contains("RetryInfo"):
				continue
			var raw := str(info.get("retryDelay", "")).strip_edges()
			if raw.ends_with("ms"):
				return float(raw.trim_suffix("ms")) / 1000.0
			if raw.ends_with("s"):
				return float(raw.trim_suffix("s"))
		return 1.0
