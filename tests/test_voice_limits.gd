extends TestCase
## Дневные лимиты озвучки, кэш без модели и реплика без ремарки. Сети нет.

var _saved_cache_root := ""
var _saved_cache_max := 0
var _saved_budget_path := ""
var _saved_budget_now := 0
var _saved_quota_path := ""
var _saved_quota_now := 0
var _saved_quota_model = null
var _saved_quota_fallback = null


func test_limit_walks_to_the_second_model_then_text_only() -> void:
	_begin()
	var models := VoiceBudget.chain()
	var pair := await _voice([_quota(), _audio(), _quota()])
	var voice: VoiceOut = pair[0]
	var transport: _Script = pair[1]
	var errors: Array = []
	voice.speech_error.connect(func(_id: String, kind: String) -> void: errors.append(kind))
	await voice.speak("line", "Я был внизу.", "Algenib", "")
	assert_eq(transport.calls.size(), 2)
	assert_true(_path(transport, 0).contains(models[0]))
	assert_true(_path(transport, 1).contains(models[1]))
	assert_false(_path(transport, 1).contains(models[0]))
	assert_true(VoiceBudget.is_exhausted(models[0]))
	assert_eq(VoiceBudget.count_of(models[1]), 1)
	assert_false(VoiceBudget.is_exhausted(models[1]))
	VoiceBudget.mark_exhausted(models[1])
	var before := transport.calls.size()
	await voice.speak("next", "Другая фраза.", "Algenib", "")
	assert_eq(transport.calls.size(), before)
	assert_eq(errors.size(), 1)
	assert_true(str(errors[0]) == "quota_daily" or str(errors[0]).begins_with("Озвучка на сегодня"))
	assert_true(VoiceBudget.blocked())
	_release(voice)


func test_both_models_exhausted_on_one_line_then_text_only() -> void:
	_begin()
	var models := VoiceBudget.chain()
	var pair := await _voice([_quota(), _quota()])
	var voice: VoiceOut = pair[0]
	var transport: _Script = pair[1]
	var errors: Array = []
	voice.speech_error.connect(func(_id: String, kind: String) -> void: errors.append(kind))
	await voice.speak("line", "Обе квоты.", "Kore", "")
	assert_eq(transport.calls.size(), 2)
	assert_true(VoiceBudget.is_exhausted(models[0]))
	assert_true(VoiceBudget.is_exhausted(models[1]))
	assert_true(str(errors[0]) == "quota_daily" or str(errors[0]).begins_with("Озвучка на сегодня"))
	var before := transport.calls.size()
	await voice.speak("later", "Уже без звука.", "Kore", "")
	assert_eq(transport.calls.size(), before)
	assert_eq(errors.size(), 2)
	_release(voice)


func test_cache_plays_when_both_quotas_are_exhausted() -> void:
	_begin()
	var models := VoiceBudget.chain()
	VoiceBudget.mark_exhausted(models[0])
	VoiceBudget.mark_exhausted(models[1])
	assert_true(VoiceBudget.blocked())
	var text := "Привет из кэша."
	var key := TtsCache.key_for("другая-модель", "Kore", "", text)
	TtsCache.write(key, PackedByteArray([0, 64, 0, 64]))
	var pair := await _voice([])
	var voice: VoiceOut = pair[0]
	var transport: _Script = pair[1]
	var started: Array = []
	voice.started.connect(func(id: String) -> void: started.append(id))
	await voice.speak("cached", text, "Kore", "")
	assert_eq(transport.calls.size(), 0)
	assert_eq(started, ["cached"])
	assert_true(VoiceBudget.is_exhausted(models[0]))
	assert_eq(VoiceBudget.count_of(models[0]), 0)
	_release(voice)


func test_pacific_day_resets_the_counters() -> void:
	_begin()
	var models := VoiceBudget.chain()
	var morning := PacificTime._utc(2026, 3, 8, 18, 0, 0)
	VoiceBudget.now_override = morning
	VoiceBudget.mark_success(models[0])
	VoiceBudget.mark_exhausted(models[1])
	assert_eq(VoiceBudget.count_of(models[0]), 1)
	assert_true(VoiceBudget.is_exhausted(models[1]))
	assert_eq(VoiceBudget.plan()[0], models[0])
	VoiceBudget.now_override = morning + 3000
	assert_false(VoiceBudget.probe_due(models[1]))
	VoiceBudget.now_override = morning + VoiceBudget.PROBE_S
	var planned := VoiceBudget.plan()
	assert_eq(planned[0], models[1])
	assert_true(planned.has(models[0]))
	VoiceBudget.now_override = PacificTime.next_midnight_utc(morning)
	assert_eq(VoiceBudget.count_of(models[0]), 0)
	assert_false(VoiceBudget.is_exhausted(models[0]))
	assert_false(VoiceBudget.is_exhausted(models[1]))
	assert_eq(VoiceBudget.plan()[0], models[0])
	_end()


func test_cache_key_ignores_the_model() -> void:
	var left := TtsCache.key_for("gemini-3.8-flash-lite-tts", "Algenib", "нервно, заметно", "Я был внизу.")
	var right := TtsCache.key_for("gemini-3.8-flash-tts", "Algenib", "нервно, заметно", "Я был внизу.")
	assert_eq(left, right)
	assert_false(left == TtsCache.key_for("gemini-3.8-flash-tts", "Kore", "нервно, заметно", "Я был внизу."))
	assert_false(left == TtsCache.key_for("gemini-3.8-flash-tts", "Algenib", "нервно, заметно", "Я был наверху."))


func test_lru_keeps_current_case_greetings_and_fillers() -> void:
	_begin()
	var previous_max := TtsCache.max_bytes
	TtsCache.max_bytes = 300
	var greeting := TtsCache.key_for("", "Algenib", "сухо", "Добрый вечер.")
	var filler := TtsCache.key_for("", "Algenib", "", "Хм…")
	TtsCache.set_pins(PackedStringArray([greeting, filler]))
	var blob := PackedByteArray()
	blob.resize(100)
	TtsCache.write(greeting, blob)
	TtsCache.write(filler, blob)
	var old := TtsCache.key_for("", "Kore", "", "старая реплика")
	TtsCache.write(old, blob)
	var fresh := PackedByteArray()
	fresh.resize(150)
	var newer := TtsCache.key_for("", "Kore", "", "новая реплика")
	TtsCache.write(newer, fresh)
	assert_eq(TtsCache.read(greeting).size(), 100)
	assert_eq(TtsCache.read(filler).size(), 100)
	assert_eq(TtsCache.read(old).size(), 0)
	assert_eq(TtsCache.read(newer).size(), 150)
	assert_eq(TtsCache.MAX_BYTES_DEFAULT, 50 * 1024 * 1024)
	TtsCache.max_bytes = previous_max
	_end()


func test_reply_is_voiced_without_the_remark() -> void:
	_begin()
	var reply := "Я был внизу."
	var remark := "Трёт затылок."
	var spoken := SpeechText.clean(reply)
	assert_eq(spoken, reply)
	assert_false(spoken.contains(remark))
	var style := SpeechStyle.compose("сдержанно", "nervous", "noticeable")
	assert_true(style.contains("сдержанно"))
	assert_true(style.contains("nervous"))
	assert_true(style.contains("заметно"))
	assert_false(style.contains(remark))
	var pair := await _voice([_audio()])
	var voice: VoiceOut = pair[0]
	var transport: _Script = pair[1]
	await voice.speak("line", spoken, "Algenib", style)
	assert_eq(transport.calls.size(), 1)
	var body: Dictionary = transport.calls[0].get("body", {})
	var contents: Array = body.get("contents", [])
	var part: Dictionary = contents[0]["parts"][0]
	assert_eq(str(part.get("text", "")), reply)
	assert_false(str(body).contains(remark))
	assert_eq(str(part.get("speechMetadata", {}).get("style", "")), style)
	_release(voice)


func test_attempt_gate_stops_at_five_streams() -> void:
	var gate := VoiceOut.AttemptGate.new()
	var inner := _Script.new()
	inner.scripted = [_quota(), _quota(), _quota(), _quota(), _quota(), _quota()]
	gate.inner = inner
	gate.left = VoiceOut.MAX_TRIES
	for _index in VoiceOut.MAX_TRIES:
		var outcome: Dictionary = await gate.stream({"path": "/v1beta/models/m:streamGenerateContent", "body": {}})
		assert_eq(str(outcome.get("error", "")), "quota_daily")
	var blocked: Dictionary = await gate.stream({"path": "/v1beta/models/m:streamGenerateContent", "body": {}})
	assert_eq(str(blocked.get("error", "")), "rate_limited")
	assert_eq(inner.calls.size(), VoiceOut.MAX_TRIES)


func _begin() -> void:
	_saved_cache_root = TtsCache.root_path
	_saved_cache_max = TtsCache.max_bytes
	_saved_budget_path = VoiceBudget.store_path
	_saved_budget_now = VoiceBudget.now_override
	_saved_quota_path = TtsQuota.store_path
	_saved_quota_now = TtsQuota.now_override
	_saved_quota_model = TtsQuota.selected_override
	_saved_quota_fallback = TtsQuota.fallback_override
	TtsCache.root_path = "user://voice-limits-cache"
	TtsCache.max_bytes = TtsCache.MAX_BYTES_DEFAULT
	TtsCache.erase_all()
	VoiceBudget.store_path = "user://voice-limits.cfg"
	VoiceBudget.now_override = 1_800_000_000
	if FileAccess.file_exists(VoiceBudget.store_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(VoiceBudget.store_path))
	TtsQuota.store_path = VoiceBudget.store_path
	TtsQuota.now_override = VoiceBudget.now_override
	TtsQuota.selected_override = null
	TtsQuota.fallback_override = null
	TtsQuota.reset()


func _end() -> void:
	TtsCache.erase_all()
	TtsCache.set_pins(PackedStringArray())
	TtsCache.root_path = _saved_cache_root
	TtsCache.max_bytes = _saved_cache_max
	if FileAccess.file_exists(VoiceBudget.store_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(VoiceBudget.store_path))
	VoiceBudget.store_path = _saved_budget_path
	VoiceBudget.now_override = _saved_budget_now
	TtsQuota.reset()
	TtsQuota.store_path = _saved_quota_path
	TtsQuota.now_override = _saved_quota_now
	TtsQuota.selected_override = _saved_quota_model
	TtsQuota.fallback_override = _saved_quota_fallback


func _release(node: Node) -> void:
	node.free()
	_end()


func _voice(scripted: Array) -> Array:
	var transport := _Script.new()
	transport.scripted = scripted
	var voice := VoiceOut.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(voice)
	await (Engine.get_main_loop() as SceneTree).process_frame
	voice.gemini.api_key = "unit-test-key"
	voice.gemini.use_cache = true
	voice.gemini._instant = true
	voice.gemini.sink = _OpenSink.new()
	voice.use_transport(transport)
	return [voice, transport]


func _path(transport: _Script, index: int) -> String:
	return str(transport.calls[index].get("path", ""))


func _quota() -> Dictionary:
	return {"ok": false, "status": 429, "error": "quota_daily", "retry_after": 0.0, "usage": {}}


func _audio() -> Dictionary:
	return {
		"ok": true,
		"status": 200,
		"error": "",
		"retry_after": 0.0,
		"usage": {},
		"chunks": [PackedByteArray([0, 64, 0, 64])],
	}


class _Script:
	extends RefCounted

	var scripted: Array = []
	var calls: Array = []

	func stream(request: Dictionary) -> Dictionary:
		calls.append({"path": request.get("path", ""), "body": request.get("body", {})})
		if scripted.is_empty():
			return {"ok": false, "error": "offline", "status": 0, "usage": {}}
		var outcome: Dictionary = scripted.pop_front()
		var on_chunk: Variant = request.get("on_chunk")
		if outcome.get("ok", false) and on_chunk is Callable:
			for chunk in outcome.get("chunks", []):
				if chunk is PackedByteArray:
					(on_chunk as Callable).call(chunk)
		return outcome

	func cancel() -> void:
		pass


class _OpenSink:
	extends RefCounted

	func start() -> void:
		pass

	func push(_frames: PackedVector2Array) -> void:
		pass
