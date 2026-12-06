extends TestCase


class Transport:
	extends RefCounted
	var calls := 0
	var url := ""
	var headers := PackedStringArray()
	var payload := ""
	var before_response: Callable
	var response := {"status": 200, "body": '{"transcription":{"transcript":"  Кто там? "},"usage":{"transcribedAudioMs":2350}}'}

	func request(target: String, fields: PackedStringArray, body: String, _timeout: float) -> Dictionary:
		calls += 1
		url = target
		headers = fields
		payload = body
		if before_response.is_valid():
			before_response.call()
		return response


func test_sync_request_and_duration_pricing() -> void:
	var meter_path := SpendMeter.store_path
	var old_total := SpendMeter.session_usd
	var old_stt := SpendMeter.session_stt_usd
	SpendMeter.store_path = "user://test-stt-meter.cfg"
	var heard := InworldStt.new()
	heard.api_key = str(Time.get_ticks_usec()).sha256_text()
	var http := Transport.new()
	heard.transport = http
	var silence := VoiceAudio.tone(3200, 0)
	var speech := VoiceAudio.tone(9600, 5000)
	var wav := VoiceAudio.wav_bytes(silence + speech + silence, 16000)
	var result := await heard.transcribe(wav)
	assert_true(result.ok)
	assert_eq(result.text, "Кто там?")
	assert_eq(http.url, "https://api.inworld.ai/stt/v1/transcribe")
	assert_true(http.headers == PackedStringArray(["Authorization: Basic " + heard.api_key, "Content-Type: application/json"]))
	assert_false(http.payload.contains(heard.api_key))
	var body: Dictionary = JSON.parse_string(http.payload)
	assert_eq(body.size(), 2)
	var config: Dictionary = body.transcribeConfig
	assert_eq(config.modelId, "inworld/inworld-stt-1")
	assert_eq(config.audioEncoding, "LINEAR16")
	assert_eq(config.sampleRateHertz, 16000)
	assert_eq(config.numberOfChannels, 1)
	assert_false(config.has("voiceProfileConfig"))
	assert_eq(Marshalls.base64_to_raw(body.audioData.content), VoiceAudio.wav_bytes(speech, 16000))
	var rate := 0.15 / 3600.0
	assert_true(is_equal_approx(SpendMeter.session_stt_usd - old_stt, 3 * rate))
	http.response.body = '{"transcription":{"transcript":""}}'
	result = await heard.transcribe(wav)
	assert_eq(result.error, "empty")
	assert_true(is_equal_approx(SpendMeter.session_stt_usd - old_stt, 4 * rate))
	http.response.body = '{"transcription":{"transcript":"Кто?"},"usage":{"transcribedAudioMs":0}}'
	await heard.transcribe(wav)
	assert_true(is_equal_approx(SpendMeter.session_stt_usd - old_stt, 4 * rate))
	heard.free()
	DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.store_path = meter_path
	SpendMeter.session_usd = old_total
	SpendMeter.session_stt_usd = old_stt


func test_silence_auth_timeout_and_invalid_responses() -> void:
	var heard := InworldStt.new()
	var http := Transport.new()
	heard.transport = http
	var wav := VoiceAudio.wav_bytes(VoiceAudio.tone(8000, 5000), 16000)
	assert_eq((await heard.transcribe(wav)).error, "auth")
	heard.api_key = str(Time.get_ticks_usec())
	for pcm in [VoiceAudio.tone(8000, 0), VoiceAudio.tone(1000, 5000)]:
		assert_eq((await heard.transcribe(VoiceAudio.wav_bytes(pcm, 16000))).error, "empty")
	assert_eq(http.calls, 0)
	for row in [[401, "", "auth"], [403, "", "auth"], [0, "timeout", "timeout"], [0, "offline", "offline"], [500, "", "bad_response"]]:
		http.response = {"status": row[0], "error": row[1], "body": heard.api_key}
		var result := await heard.transcribe(wav)
		assert_false(result.ok)
		assert_eq(result.error, row[2])
		assert_eq(result.text, "")
		assert_false(str(result).contains(heard.api_key))
	for body in ["{broken", "[]", "{}", '{"text":"не тот формат"}', '{"transcription":{"transcript":42}}']:
		http.response = {"status": 200, "body": body}
		assert_eq((await heard.transcribe(wav)).error, "bad_response")
	heard.free()


func test_vocabulary_normalizes_names_deduplicates_and_caps_terms() -> void:
	var people := [{"name": "  О’Нил  "}, {"name": "о'нил"}, {"name": "林#7"}, {"name": "«»"}]
	var evidence := [{"title": "Ключ—метка_№4"}, {"title": "зал  «А»   Б"}]
	var words := InworldStt.vocabulary(people, evidence)
	assert_eq(words, PackedStringArray(["О'Нил", "林 7", "Ключ-метка 4", "зал А Б"]))
	for i in 120:
		evidence.append({"title": "Зал %d" % i})
	assert_eq(InworldStt.vocabulary(people, evidence).size(), InworldStt.PROMPT_LIMIT)
