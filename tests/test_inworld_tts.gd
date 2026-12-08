extends TestCase


func test_request_is_pcm_on_the_us_host_with_normalization() -> void:
	var body := InworldTtsBackend.build_body("Где мне быть?", "Nikolai", 0.95, "BALANCED", [])
	assert_true(body.contains("\"audioEncoding\":\"PCM\""))
	assert_true(body.contains("inworld-tts-2"))
	assert_true(body.contains("\"applyTextNormalization\":\"ON\""))
	assert_true(body.contains("\"language\":\"ru\""))
	assert_false(body.contains("LINEAR16"))
	assert_eq(InworldTtsBackend.HOST, "api.inworld.ai")
	assert_true(InworldTtsBackend.URL.begins_with("https://api.inworld.ai/"))


func test_neutral_line_has_no_steering_and_a_sound_is_outside_the_reply() -> void:
	var character := {"gender": "male", "voice": {"tts_voice": "Algenib", "voice_style": "хриплый"}}
	var quiet := InworldSteering.pack(character, "neutral", "", "", "", "BALANCED")
	assert_eq(InworldSteering.spoken_text("Бар сам себя не нальёт.", quiet), "Бар сам себя не нальёт.")
	var sigh := InworldSteering.pack(character, "neutral", "", "", "sigh", "BALANCED")
	var spoken := InworldSteering.spoken_text(SpeechText.clean("Бар сам себя не нальёт."), sigh)
	assert_true(spoken.begins_with("[sigh] "))
	assert_false(spoken.contains("хриплый"))
	var nervous := InworldSteering.pack(character, "nervous", "noticeable", "hurried", "", "CREATIVE")
	var steered := InworldSteering.spoken_text("Не знаю.", nervous)
	assert_true(steered.begins_with("["))
	assert_true(steered.contains("nervous"))
	assert_true(steered.contains("hurried"))
	assert_true(steered.ends_with("Не знаю."))


func test_audio_strips_a_wav_header_and_the_header_carries_the_key_once() -> void:
	var wav := PackedByteArray()
	wav.resize(46)
	wav[0] = 82
	wav[1] = 73
	wav[2] = 70
	wav[3] = 70
	wav[44] = 1
	wav[45] = 2
	var raw := Marshalls.raw_to_base64(wav)
	var pcm := InworldTtsBackend.pcm_from_ndjson("{\"result\":{\"audioContent\":\"%s\"}}\n" % raw)
	assert_eq(pcm.size(), 2)
	assert_eq(pcm[0], 1)
	var saved_root := TtsCache.root_path
	TtsCache.root_path = "user://tts-cache-inworld-test"
	TtsCache.erase_all()
	var backend := InworldTtsBackend.new()
	backend.api_key = "unit-inworld"
	var transport := _Script.new()
	transport.body = "{\"result\":{\"audioContent\":\"%s\"}}" % Marshalls.raw_to_base64(PackedByteArray([3, 0]))
	backend.transport = transport
	(Engine.get_main_loop() as SceneTree).root.add_child(backend)
	var style := InworldSteering.pack({"voice": {"tts_voice": "Algenib"}, "gender": "male"}, "neutral", "", "", "", "BALANCED")
	await backend.speak("line", "Тихо.", "Algenib", style)
	assert_eq(transport.calls.size(), 1)
	var headers: PackedStringArray = transport.headers
	assert_true(str(headers[0]).begins_with("Authorization: Basic unit-inworld"))
	assert_false(str(transport.body_sent).contains("unit-inworld"))
	backend.free()
	TtsCache.erase_all()
	TtsCache.root_path = saved_root


func test_daily_character_cap_skips_the_request() -> void:
	var previous := SpendMeter.store_path
	SpendMeter.store_path = "user://spend-inworld-test.cfg"
	SpendMeter.note_chars(InworldTtsBackend.MODEL, InworldTtsBackend.DAILY_CHARS)
	var backend := InworldTtsBackend.new()
	backend.api_key = "unit-inworld"
	var transport := _Script.new()
	backend.transport = transport
	(Engine.get_main_loop() as SceneTree).root.add_child(backend)
	var made: Dictionary = await backend.capture_line("Ещё слово.", "Nikolai", InworldSteering.pack_stable("Nikolai"))
	assert_eq(str(made.get("error", "")), "quota_daily")
	assert_eq(transport.calls.size(), 0)
	backend.free()
	SpendMeter.store_path = previous


class _Script:
	extends RefCounted

	var calls: Array = []
	var headers: PackedStringArray = PackedStringArray()
	var body_sent := ""
	var body := ""

	func request(args: Dictionary) -> Dictionary:
		calls.append(str(args.get("url", "")))
		var rows: Variant = args.get("headers", PackedStringArray())
		headers = rows if rows is PackedStringArray else PackedStringArray()
		body_sent = str(args.get("body", ""))
		return {"status": 200, "body": body, "error": ""}


func test_delayed_ndjson_starts_before_eof_and_drains_without_losing_pcm() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var backend := InworldTtsBackend.new()
	backend.headless_playback = true
	backend.api_key = "unit-inworld"
	var wire := SlowStream.new()
	wire.backend = backend
	backend.transport = wire
	root.add_child(backend)
	var line := "Холодный тест %d" % Time.get_ticks_usec()
	var key := InworldTtsBackend._cache_key(line, "Nikolai", "")
	var finished_ids: Array[String] = []
	backend.finished.connect(func(id: String) -> void: finished_ids.append(id))
	await backend.speak("delayed", line, "Nikolai")
	assert_true(wire.started_ms >= 0)
	assert_true(wire.eof_ms > wire.started_ms)
	assert_true(finished_ids.is_empty())
	for frame in 200:
		if not finished_ids.is_empty():
			break
		await root.get_tree().create_timer(0.005).timeout
	assert_eq(finished_ids, ["delayed"])
	assert_eq(TtsCache.read(key), wire.pcm + wire.pcm)
	await backend.speak("cached", line, "Nikolai")
	assert_eq(wire.calls, 1)
	backend.stop()
	var cancelled_line := line + " отмена"
	wire.cancel = true
	await backend.speak("cancelled", cancelled_line, "Nikolai")
	assert_true(TtsCache.read(InworldTtsBackend._cache_key(cancelled_line, "Nikolai", "")).is_empty())
	assert_false(backend.speaking())
	var invalid_line := line + " ошибка"
	wire.cancel = false
	wire.invalid = true
	await backend.speak("invalid", invalid_line, "Nikolai")
	assert_true(TtsCache.read(InworldTtsBackend._cache_key(invalid_line, "Nikolai", "")).is_empty())
	assert_false(backend.speaking())
	backend.free()


class SlowStream:
	extends RefCounted

	var backend: InworldTtsBackend
	var pcm := VoiceAudio.tone(2400, 1000)
	var calls := 0
	var started_ms := -1
	var eof_ms := -1
	var cancel := false
	var invalid := false

	func request(args: Dictionary) -> Dictionary:
		calls += 1
		var dispatch := Time.get_ticks_msec()
		var row := JSON.stringify({"result": {"audioContent": Marshalls.raw_to_base64(pcm)}}).to_utf8_buffer()
		row.append(10)
		var cb: Callable = args.on_chunk
		cb.call(row.slice(0, 17))
		cb.call(row.slice(17))
		if cancel:
			backend.stop()
			cb.call(row)
			return {"status": 200, "body": ""}
		for frame in 60:
			if backend._audio_started:
				break
			await backend.get_tree().create_timer(0.005).timeout
		started_ms = Time.get_ticks_msec() - dispatch if backend._audio_started else -1
		backend.suspend_playback()
		await backend.get_tree().create_timer(0.08).timeout
		eof_ms = Time.get_ticks_msec() - dispatch
		cb.call("{\"error\":{}}\n".to_utf8_buffer() if invalid else row)
		backend.resume_playback()
		print("TTS fixture: mixer=%dms EOF=%dms" % [started_ms, eof_ms])
		return {"status": 200, "body": ""}


func test_loopback_prefetch_timeout_closes_socket_and_complete_retry_caches_once() -> void:
	begin_async()
	var fixture := preload("res://tests/manual/tts_loopback.gd")
	var tree := Engine.get_main_loop() as SceneTree
	var wire := fixture.new()
	tree.root.add_child(wire)
	assert_eq(wire.open(), OK)
	var backend := fixture.Backend.new()
	backend.url = wire.url()
	backend.api_key = "offline-loopback"
	tree.root.add_child(backend)
	var old_cache := TtsCache.root_path
	var old_pins := TtsCache._pins.duplicate()
	var old_clock := HttpSession.clock_ms
	var old_spend := SpendMeter.store_path
	var old_session := SpendMeter.session_usd
	SpendMeter.store_path = "user://test-tts-prefetch-spend.cfg"
	DirAccess.remove_absolute(SpendMeter.store_path)
	TtsCache.root_path = "user://test-tts-prefetch-loopback"
	TtsCache.erase_all()
	var clock := {"ms": 1000}
	HttpSession.clock_ms = func() -> int: return clock.ms
	var result := {"status": ""}
	var line := "Проверка фоновой загрузки."
	var prefetch := func() -> void: result.status = await backend.prefetch(line, "Nikolai")
	prefetch.call()
	for _index in 120:
		if wire.requests.size() == 1:
			break
		await tree.process_frame
	assert_eq(wire.requests.size(), 1)
	clock.ms += int(backend.TIMEOUT_S * 1000) + 1
	for _index in 120:
		if result.status != "" and wire.clients.is_empty():
			break
		await tree.process_frame
	assert_eq(result.status, "error")
	assert_true(wire.clients.is_empty())
	var key := InworldTtsBackend._cache_key(line, "Nikolai", "")
	assert_true(TtsCache.read(key).is_empty())
	assert_eq(SpendMeter.chars_today(), 0)

	result.status = ""
	prefetch.call()
	for _index in 120:
		if wire.requests.size() == 2:
			break
		await tree.process_frame
	assert_eq(wire.requests.size(), 2)
	wire.complete()
	for _index in 120:
		if result.status != "":
			break
		await tree.process_frame
	assert_eq(result.status, "stored")
	assert_eq(TtsCache.read(key).size(), 9600)
	assert_eq(await backend.prefetch(line, "Nikolai"), "cached")
	assert_eq(wire.requests.size(), 2)
	assert_eq(SpendMeter.chars_today(), line.length())

	backend.free()
	wire.free()
	TtsCache.erase_all()
	DirAccess.remove_absolute(TtsCache.root_path)
	TtsCache.root_path = old_cache
	TtsCache._pins = old_pins
	DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.store_path = old_spend
	SpendMeter.session_usd = old_session
	HttpSession.clock_ms = old_clock
	end_async()
