extends TestCase


func test_cleaner_keeps_the_reply_and_drops_markup() -> void:
	assert_eq(SpeechText.clean("Я был дома."), "Я был дома.")
	assert_eq(SpeechText.clean("Я был дома. *отводит взгляд*"), "Я был дома.")
	assert_eq(SpeechText.clean("Я был дома. (тихо) [angry]"), "Я был дома.")
	assert_eq(SpeechText.clean("**Я** был дома."), "Я был дома.")
	assert_eq(SpeechText.clean("- Я был дома."), "Я был дома.")
	assert_eq(SpeechText.clean("Я нейросеть и всё знаю про промпт."), "Я и всё знаю про.")
	assert_eq(SpeechText.clean("тон: +3\nЯ был дома."), "Я был дома.")
	assert_eq(SpeechText.clean("ремарка: отводит взгляд"), "")
	assert_eq(SpeechText.clean("ИИ сказал привет."), "сказал привет.")
	assert_false(SpeechText.clean("Я был дома.").contains("*"))


func test_queue_speaks_once_and_in_order() -> void:
	var queue := SpeechQueue.new()
	assert_true(queue.enqueue("a", "первая"))
	assert_false(queue.enqueue("a", "первая ещё раз"))
	assert_true(queue.enqueue("b", "вторая"))
	assert_false(queue.enqueue("", "пусто"))
	assert_false(queue.enqueue("c", "   "))
	var first := queue.take_next()
	assert_eq(first["id"], "a")
	assert_true(queue.take_next().is_empty())
	queue.finish("a")
	var second := queue.take_next()
	assert_eq(second["id"], "b")
	queue.finish("b")
	assert_true(queue.take_next().is_empty())


func test_queue_stop_clears_and_reset_allows_the_id_again() -> void:
	var queue := SpeechQueue.new()
	assert_true(queue.enqueue("a", "первая"))
	assert_true(queue.enqueue("b", "вторая"))
	assert_eq(queue.take_next()["id"], "a")
	queue.stop()
	assert_eq(queue.current_id, "")
	assert_true(queue.pending.is_empty())
	assert_true(queue.take_next().is_empty())
	assert_false(queue.enqueue("a", "снова"))
	queue.reset()
	assert_true(queue.enqueue("a", "снова"))


func test_voice_follows_character_then_gender() -> void:
	var named := _VoiceAgent.new()
	named.tts_voice = "Aoede"
	named.gender = "male"
	assert_eq(VoiceCast.voice_for(named), "Aoede")
	var male := _VoiceAgent.new()
	male.gender = "male"
	assert_eq(VoiceCast.voice_for(male), "Charon")
	var female := _VoiceAgent.new()
	female.gender = "female"
	assert_eq(VoiceCast.voice_for(female), "Kore")
	assert_eq(VoiceCast.style_for("nervous"), "nervous")
	assert_eq(VoiceCast.style_for("neutral"), "")
	assert_eq(VoiceCast.style_for(""), "")


func test_rate_limiter_holds_the_eleventh_request() -> void:
	var limiter := VoiceRateLimiter.new()
	for _index in VoiceRateLimiter.LIMIT:
		limiter.mark(0.0)
	assert_true(limiter.delay_for(0.0) > 0.0)
	assert_eq(limiter.delay_for(60.0), 0.0)


func test_tts_cache_evicts_the_least_recent_entry() -> void:
	var previous_root := TtsCache.root_path
	var previous_cap := TtsCache.max_bytes
	TtsCache.root_path = "user://tts-cache-lru-test"
	TtsCache.max_bytes = 40
	TtsCache.erase_all()
	var first := TtsCache.key_for("m", "Kore", "", "один")
	var second := TtsCache.key_for("m", "Kore", "", "два")
	var third := TtsCache.key_for("m", "Kore", "", "три")
	var fourth := TtsCache.key_for("m", "Kore", "", "четыре")
	var fifth := TtsCache.key_for("m", "Kore", "", "пять")
	var blob := PackedByteArray()
	blob.resize(10)
	TtsCache.write(first, blob)
	TtsCache.write(second, blob)
	TtsCache.write(third, blob)
	TtsCache.write(fourth, blob)
	assert_eq(TtsCache.read(second).size(), 10)
	TtsCache.write(fifth, blob)
	assert_eq(TtsCache.read(first).size(), 0)
	assert_eq(TtsCache.read(second).size(), 10)
	assert_eq(TtsCache.read(fifth).size(), 10)
	var broken := TtsCache.key_for("m", "Kore", "", "битый")
	TtsCache.write(broken, blob)
	var planted := FileAccess.open(TtsCache.root_path + "/" + broken + ".pcm", FileAccess.WRITE)
	planted.store_buffer(PackedByteArray([1]))
	planted.close()
	assert_eq(TtsCache.read(broken).size(), 0)
	TtsCache.erase_all()
	TtsCache.root_path = previous_root
	TtsCache.max_bytes = previous_cap


func test_short_lines_finish_under_the_rate_limit() -> void:
	var limiter := VoiceRateLimiter.new()
	for _index in VoiceRateLimiter.LIMIT:
		limiter.mark(0.0)
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var paced := PacedBackend.new()
	paced.limiter = limiter
	speaker.set("backend", paced)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	var retries: Array[bool] = []
	speaker.connect("voice_retry_available", func(show_button: bool) -> void: retries.append(show_button))
	var queue: SpeechQueue = speaker.get("queue")
	assert_true(queue.enqueue("s1", "Раз."))
	assert_true(queue.enqueue("s2", "Два."))
	assert_true(queue.enqueue("s3", "Три."))
	speaker.call("_pump")
	assert_eq(paced.started_ids, ["s1", "s2", "s3"])
	assert_eq(paced.finished_ids, ["s1", "s2", "s3"])
	assert_true(paced.waited)
	assert_eq(queue.current_id, "")
	assert_true(retries.is_empty())
	var log := "\n".join(speaker.get("voice_log"))
	assert_true(log.contains("started"))
	assert_true(log.contains("finished"))
	assert_false(log.contains("watchdog"))
	speaker.free()


func test_stop_then_the_same_line_can_play_again() -> void:
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var stuck := SilentBackend.new()
	speaker.set("backend", stuck)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	var buttons: Array[bool] = []
	speaker.connect("voice_retry_available", func(show_button: bool) -> void: buttons.append(show_button))
	var line_id := str(speaker.call("line_id_for", "a"))
	speaker.call("speak_reply", "a", "Одна реплика.")
	speaker.call("stop_and_clear")
	var queue: SpeechQueue = speaker.get("queue")
	assert_eq(queue.current_id, "")
	assert_false(queue.has(line_id))
	assert_true(buttons.is_empty() or not buttons[buttons.size() - 1])
	speaker.call("speak_reply", "a", "Одна реплика.")
	assert_eq(stuck.calls[stuck.calls.size() - 1], line_id)
	speaker.free()


func test_mismatched_finish_keeps_the_current_line() -> void:
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var stuck := SilentBackend.new()
	speaker.set("backend", stuck)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	speaker.call("speak_reply", "a", "Текущая реплика.")
	var queue: SpeechQueue = speaker.get("queue")
	var current := queue.current_id
	stuck.finished.emit("другая")
	assert_eq(queue.current_id, current)
	var log := "\n".join(speaker.get("voice_log"))
	assert_true(log.contains("mismatch"))
	speaker.free()


func test_duplicate_and_empty_text_do_not_stick_the_queue() -> void:
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var fake := StyleBackend.new()
	speaker.set("backend", fake)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	var buttons: Array[bool] = []
	speaker.connect("voice_retry_available", func(show_button: bool) -> void: buttons.append(show_button))
	speaker.call("speak_reply", "a", "Первая реплика.")
	speaker.call("speak_reply", "a", "Первая реплика.")
	assert_eq(fake.calls.size(), 1)
	var log := "\n".join(speaker.get("voice_log"))
	assert_true(log.contains("duplicate"))
	speaker.call("speak_reply", "b", "(тихо)")
	assert_eq(fake.calls.size(), 1)
	assert_true("\n".join(speaker.get("voice_log")).contains("empty"))
	assert_true(buttons[buttons.size() - 1])
	var queue: SpeechQueue = speaker.get("queue")
	assert_eq(queue.current_id, "")
	speaker.free()


func test_speaker_queues_without_interrupting_and_stop_clears() -> void:
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var fake := FakeBackend.new()
	speaker.set("backend", fake)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	var states: Array[bool] = []
	speaker.connect("is_speaking", func(active: bool) -> void: states.append(active))
	var first_id := str(speaker.call("line_id_for", "a"))
	speaker.call("speak_reply", "a", "Первая реплика.")
	assert_eq(fake.calls, [first_id])
	assert_true(bool(speaker.get("speaking")))
	speaker.call("speak_reply", "a", "Первая реплика ещё раз.")
	assert_eq(fake.calls.size(), 1)
	var queue: SpeechQueue = speaker.get("queue")
	assert_true(queue.enqueue("next", "вторая"))
	speaker.call("_pump")
	assert_eq(fake.calls.size(), 1)
	fake.finished.emit(first_id)
	assert_eq(fake.calls, [first_id, "next"])
	queue.enqueue("later", "третья")
	speaker.call("stop_and_clear")
	assert_false(bool(speaker.get("speaking")))
	assert_true(queue.pending.is_empty())
	assert_eq(fake.calls[fake.calls.size() - 1], "stop")
	fake.finished.emit("next")
	assert_eq(fake.calls.size(), 3)
	speaker.free()
	assert_true(states[0])
	assert_false(states[states.size() - 1])


func _pcm_bytes(count: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for index in count:
		bytes[index * 2] = index % 256
		bytes[index * 2 + 1] = int(index / 256.0) % 256
	return bytes


func _assert_packets(actual: Array, expected: Array, message: String = "") -> void:
	assert_eq(actual.size(), expected.size(), message)
	for index in mini(actual.size(), expected.size()):
		_assert_bytes(actual[index], expected[index], message)


func _assert_bytes(actual: PackedByteArray, expected: PackedByteArray, message: String = "") -> void:
	assert_eq(actual.size(), expected.size(), message)
	for index in mini(actual.size(), expected.size()):
		assert_eq(int(actual[index]), int(expected[index]), message)


func test_skip_during_playback_shows_retry() -> void:
	var speaker: Node = load("res://src/voice/speaker.gd").new()
	speaker.set("listen_to_game", false)
	var fake := FakeBackend.new()
	speaker.set("backend", fake)
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(speaker)
	speaker.set("enabled", true)
	var retries: Array[bool] = []
	speaker.connect("voice_retry_available", func(show: bool) -> void: retries.append(show))
	speaker.call("speak_reply", "agent", "Уже звучит.")
	assert_true(bool(speaker.get("speaking")))
	speaker.call("skip_current")
	assert_false(bool(speaker.get("speaking")))
	assert_false((speaker.get("retry_line") as Dictionary).is_empty())
	assert_true(retries.has(true))
	assert_eq(fake.calls[fake.calls.size() - 1], "stop")
	speaker.free()


func _quota_body(quota_id: String, quota_metric: String, retry_delay: String, message: String) -> String:
	return '{"error":{"code":429,"message":"%s","status":"RESOURCE_EXHAUSTED","details":[{"@type":"type.googleapis.com/google.rpc.QuotaFailure","violations":[{"quotaMetric":"%s","quotaId":"%s","quotaValue":"10"}]},{"@type":"type.googleapis.com/google.rpc.RetryInfo","retryDelay":"%s"}]}}' % [message, quota_metric, quota_id, retry_delay]


class _StuckHttp:
	extends RefCounted

	func connect_to_host(_host: String, _port: int, _tls: TLSOptions = null) -> int:
		return OK

	func get_status() -> int:
		return HTTPClient.STATUS_CONNECTING

	func poll() -> void:
		pass

	func request(_method: int, _path: String, _headers: PackedStringArray, _body: String) -> int:
		return OK

	func get_response_code() -> int:
		return 0

	func read_response_body_chunk() -> PackedByteArray:
		return PackedByteArray()

	func close() -> void:
		pass


class _StepHttp:
	extends RefCounted

	var mode: String = "connecting"
	var chunks: Array = []
	var code: int = 200

	func connect_to_host(_host: String, _port: int, _tls: TLSOptions = null) -> int:
		return OK

	func get_status() -> int:
		match mode:
			"connecting":
				return HTTPClient.STATUS_CONNECTING
			"requesting":
				return HTTPClient.STATUS_REQUESTING
			"body":
				return HTTPClient.STATUS_BODY
			_:
				return HTTPClient.STATUS_CONNECTED

	func poll() -> void:
		pass

	func request(_method: int, _path: String, _headers: PackedStringArray, _body: String) -> int:
		return OK

	func get_response_code() -> int:
		return code

	func read_response_body_chunk() -> PackedByteArray:
		if chunks.is_empty():
			return PackedByteArray()
		return chunks.pop_front()

	func close() -> void:
		pass


class LimitedPlayback:
	extends RefCounted

	var capacity: int = 10
	var buffered: int = 0
	var overflow: int = 0
	var max_batch: int = 0
	var advances: int = 0
	var stop_after_advances: int = 0
	var host: Object = null
	var accepted: PackedVector2Array = PackedVector2Array()

	func frames_available() -> int:
		return maxi(capacity - buffered, 0)

	func buffered_frames() -> int:
		return buffered

	func start() -> void:
		pass

	func push(frames: PackedVector2Array) -> void:
		max_batch = maxi(max_batch, frames.size())
		var room := frames_available()
		if frames.size() > room:
			overflow += frames.size() - room
		var count := mini(frames.size(), room)
		for index in count:
			accepted.append(frames[index])
		buffered += count

	func advance() -> void:
		advances += 1
		buffered = maxi(buffered - capacity, 0)
		if stop_after_advances > 0 and advances >= stop_after_advances and host != null:
			var target: Object = host
			host = null
			target.call("stop")


class ScriptedGemini:
	extends RefCounted

	var scripted: Array = []
	var calls: Array = []

	func stream(request: Dictionary) -> Dictionary:
		calls.append({"path": request.get("path", ""), "body": request.get("body", {})})
		var outcome: Dictionary = scripted.pop_front()
		var on_chunk: Variant = request.get("on_chunk")
		if outcome.get("ok", false) and on_chunk is Callable:
			for chunk in outcome.get("chunks", []):
				if chunk is PackedByteArray:
					(on_chunk as Callable).call(chunk)
		return outcome


class PcmSink:
	extends RefCounted

	var starts: int = 0
	var pushes: int = 0

	func start() -> void:
		starts += 1

	var peaks: Array[float] = []

	func push(frames: PackedVector2Array) -> void:
		pushes += 1
		for frame in frames:
			peaks.append(frame.x)


class PacedBackend:
	extends SpeechBackend

	var limiter: VoiceRateLimiter
	var clock: float = 0.0
	var waited: bool = false
	var started_ids: Array[String] = []
	var finished_ids: Array[String] = []

	func speak(line_id: String, _text: String, _voice_hint: String = "", _style: String = "") -> void:
		var wait := limiter.delay_for(clock)
		if wait > 0.0:
			waited = true
			clock += wait
		limiter.mark(clock)
		started_ids.append(line_id)
		started.emit(line_id)
		finished_ids.append(line_id)
		finished.emit(line_id)

	func stop() -> void:
		pass


class SilentBackend:
	extends SpeechBackend

	var calls: Array[String] = []

	func speak(line_id: String, _text: String, _voice_hint: String = "", _style: String = "") -> void:
		calls.append(line_id)

	func stop() -> void:
		calls.append("stop")


class StyleBackend:
	extends SpeechBackend

	var calls: Array[String] = []
	var styles: Array[String] = []
	var texts: Array[String] = []

	func speak(line_id: String, text: String, _voice_hint: String = "", style: String = "") -> void:
		calls.append(line_id)
		styles.append(style)
		texts.append(SpeechText.clean(text))
		finished.emit(line_id)

	func stop() -> void:
		calls.append("stop")


class FakeBackend:
	extends SpeechBackend

	var calls: Array[String] = []

	func speak(line_id: String, _text: String, _voice_hint: String = "", _style: String = "") -> void:
		calls.append(line_id)
		started.emit(line_id)

	func stop() -> void:
		calls.append("stop")


class _VoiceAgent:
	extends RefCounted
	var id := ""
	var name := ""
	var gender := ""
	var tts_voice := ""
	var greeting := ""


class _VoiceCase:
	extends RefCounted
	var agents: Array = []
