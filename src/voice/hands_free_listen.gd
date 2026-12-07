class_name HandsFreeListen
extends Node
## Постоянное прослушивание. Фраза кончается паузой и идёт в тот же облачный STT.


signal state_changed(state_name: String)
signal hint_changed(text: String)
signal level_changed(unit: float)
signal retry_visible(show_button: bool)

const STATE_LISTEN := "listening"
const STATE_RECOGNIZE := "recognizing"
const STATE_CHARACTER := "character"
const STATE_PAUSED := "paused"

var stt: SttBackend
var enabled: bool = false
var screen_active: bool = false
var paused: bool = false
var echo: bool = false
var output_lock: bool = false
var locked: bool = false
var state_name: String = STATE_LISTEN
var submit: Callable = Callable()
var pending_wav: PackedByteArray = PackedByteArray()
var timing_id := ""
var hint_source: Callable = Callable()
## Правка имён по открытым данным дела. Пустая — текст уходит как распознан.
var correct_names: Callable = Callable()
var vad: PhraseVad = PhraseVad.new()
var _retry_wav := PackedByteArray()
var _generation: int = 0


func _init() -> void:
	vad.phrase_started.connect(_begin_phrase)
	vad.phrase_audio.connect(_feed_phrase)
	vad.phrase_finished.connect(_recognize)
	vad.phrase_dropped.connect(_drop_phrase)


func _can_capture() -> bool:
	return enabled and screen_active and not (paused or locked or echo or output_lock)


func _begin_phrase(pcm: PackedByteArray) -> void:
	if not _can_capture():
		return
	timing_id = TurnTiming.new_id()
	TurnLog.timing(timing_id, "", "vad_start")
	if stt != null:
		stt.start_listen(timing_id)
		stt.push_audio(pcm)


func _feed_phrase(pcm: PackedByteArray) -> void:
	if _can_capture() and stt != null:
		stt.push_audio(pcm)


func _drop_phrase() -> void:
	if _can_capture() and stt != null:
		stt.cancel_listen()


func set_pause_ms(ms: int) -> void:
	vad.set_pause_ms(ms)


func set_output_lock(active: bool) -> void:
	if active == output_lock:
		return
	output_lock = active
	vad.set_blocked(active or echo)
	if active or echo:
		stop()
		_set_state(STATE_CHARACTER)
	elif not paused and not locked:
		_set_state(STATE_LISTEN)


func set_echo(active: bool) -> void:
	if active == echo:
		return
	var was := echo
	echo = active
	vad.set_blocked(active or output_lock)
	if active:
		stop()
		_set_state(STATE_CHARACTER)
	elif was and not output_lock:
		_set_state(STATE_PAUSED if paused else STATE_LISTEN)


func toggle_pause() -> void:
	paused = not paused
	if paused:
		stop()
		_log("vad pause")
		if not echo:
			_set_state(STATE_PAUSED)
		return
	_log("vad resume")
	if not echo and not locked:
		_set_state(STATE_LISTEN)


func stop() -> void:
	_generation += 1
	_retry_wav.clear()
	locked = false
	vad.reset_utterance()
	if stt != null:
		stt.cancel_listen()
	level_changed.emit(0.0)
	retry_visible.emit(false)
	_set_state(STATE_PAUSED if paused else STATE_LISTEN)


func push_pcm(pcm: PackedByteArray) -> void:
	if not _can_capture():
		return
	vad.push(pcm)
	level_changed.emit(clampf(float(VoiceAudio.peak(pcm)) / 8000.0, 0.0, 1.0))


func label() -> String:
	if echo or output_lock:
		return UiStrings.MIC_HF_CHARACTER
	if paused:
		return UiStrings.MIC_HF_PAUSE
	if state_name == STATE_RECOGNIZE:
		return UiStrings.MIC_HF_RECOGNIZE
	return UiStrings.MIC_HF_LISTEN


func retry() -> void:
	if locked or not enabled or not screen_active or output_lock or echo or _retry_wav.is_empty():
		return
	timing_id = TurnTiming.new_id()
	TurnLog.timing(timing_id, "", "vad_retry")
	await _recognize_wav(_retry_wav, false)


func _recognize(pcm: PackedByteArray) -> void:
	if not _can_capture():
		return
	TurnLog.timing(timing_id, "", "vad_end")
	await _recognize_wav(VoiceAudio.wav_bytes(VoiceAudio.normalize_speech(pcm), PhraseVad.RATE), true)


func _recognize_wav(wav: PackedByteArray, streamed: bool) -> void:
	_retry_wav = PackedByteArray()
	retry_visible.emit(false)
	var token := _generation
	locked = true
	_set_state(STATE_RECOGNIZE)
	TurnTiming.begin(_backend_name())
	var attempt := timing_id
	var result := {"ok": false, "text": "", "error": "offline"}
	if stt != null:
		TurnTiming.mark("stt_sent")
		TurnLog.timing(attempt, "", "stt_sent")
		result = await stt.finish_listen(wav) if streamed else await stt.transcribe(wav)
		TurnLog.timing(attempt, "", "stt_done", str(result.get("error", "")))
		if result.has("reused"):
			TurnLog.timing(attempt, "", "stt_reused", result.reused)
		TurnTiming.mark("stt_done")
	if token != _generation:
		return
	if not result.get("ok", false):
		var message := str(result.get("message", "")).strip_edges()
		if message == "":
			message = "Не удалось распознать."
		hint_changed.emit(message)
		locked = false
		_retry_wav = wav
		retry_visible.emit(true)
		_set_state(_idle_state())
		return
	var text := _polish(str(result.get("text", "")))
	var hint := ""
	if hint_source.is_valid():
		hint = str(hint_source.call())
	if SpeechJunk.reject_transcript(text, hint):
		locked = false
		_log("vad junk")
		hint_changed.emit(GameLanguage.text("stt_repeat"))
		_set_state(_idle_state())
		return
	retry_visible.emit(false)
	if submit.is_valid():
		await submit.call(text)
	if token != _generation:
		return
	locked = false
	_set_state(_idle_state())


func _polish(text: String) -> String:
	var clean := text.strip_edges()
	if not correct_names.is_valid():
		return clean
	return str(correct_names.call(clean)).strip_edges()


func _backend_name() -> String:
	return "inworld"


func _idle_state() -> String:
	if echo:
		return STATE_CHARACTER
	if paused:
		return STATE_PAUSED
	return STATE_LISTEN


func _set_state(next: String) -> void:
	state_name = next
	state_changed.emit(next)


func _log(line: String) -> void:
	vad.events.append(line)
	if is_instance_valid(Speaker):
		Speaker.note_line(line)
