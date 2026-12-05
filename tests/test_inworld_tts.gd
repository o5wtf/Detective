extends TestCase


func test_request_is_pcm_on_the_eu_host_with_normalization() -> void:
	var body := InworldTtsBackend.build_body("Где мне быть?", "Nikolai", 0.95, "BALANCED", [])
	assert_true(body.contains("\"audioEncoding\":\"PCM\""))
	assert_true(body.contains("inworld-tts-2"))
	assert_true(body.contains("\"applyTextNormalization\":\"ON\""))
	assert_true(body.contains("\"language\":\"ru\""))
	assert_false(body.contains("LINEAR16"))
	assert_eq(InworldTtsBackend.HOST, "api.eu.inworld.ai")
	assert_true(InworldTtsBackend.URL.begins_with("https://api.eu.inworld.ai/"))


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
