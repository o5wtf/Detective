extends TestCase


func test_multipart_asks_for_russian_and_keeps_the_key_out_of_the_body() -> void:
	var wav := _tone(800)
	var body := GroqStt.build_multipart(wav, "Мэлоун, Вивиан", "ru")
	assert_true(_has(body, "name=\"model\""))
	assert_true(_has(body, "whisper-large-v3-turbo"))
	assert_true(_has(body, "name=\"language\""))
	assert_true(_has(body, "\r\nru\r\n"))
	assert_true(_has(body, "Мэлоун, Вивиан"))
	assert_true(_has(body, "verbose_json"))
	assert_false(_has(body, "Bearer"))
	assert_false(_has(body, "api_key"))


func test_missing_key_does_not_call_the_network() -> void:
	var heard := GroqStt.new()
	heard.api_key = ""
	var transport := _Script.new()
	heard.transport = transport
	(Engine.get_main_loop() as SceneTree).root.add_child(heard)
	var result: Dictionary = await heard.transcribe(_tone(16000))
	assert_eq(str(result.get("error", "")), "auth")
	assert_eq(transport.calls.size(), 0)
	heard.free()


func test_hallucination_and_no_speech_are_dropped() -> void:
	var junk := GroqStt.parse_verbose("{\"text\":\"Спасибо за просмотр\"}")
	assert_false(junk.get("ok", true))
	var quiet := GroqStt.parse_verbose("{\"segments\":[{\"text\":\"ага\",\"no_speech_prob\":0.9,\"avg_logprob\":-0.1}]}")
	assert_false(quiet.get("ok", true))
	var weak := GroqStt.parse_verbose("{\"segments\":[{\"text\":\"ага\",\"no_speech_prob\":0.1,\"avg_logprob\":-1.4}]}")
	assert_false(weak.get("ok", true))
	var kept := GroqStt.parse_verbose("{\"segments\":[{\"text\":\"Где Мэлоун\",\"no_speech_prob\":0.1,\"avg_logprob\":-0.2}]}")
	assert_true(kept.get("ok", false))
	assert_eq(str(kept.get("text", "")), "Где Мэлоун")


func test_short_or_silent_audio_is_not_uploaded() -> void:
	var heard := GroqStt.new()
	heard.api_key = "unit-groq"
	var transport := _Script.new()
	heard.transport = transport
	(Engine.get_main_loop() as SceneTree).root.add_child(heard)
	var silent := VoiceAudio.wav_bytes(PackedByteArray(), 16000)
	var result: Dictionary = await heard.transcribe(silent)
	assert_eq(str(result.get("error", "")), "empty")
	assert_eq(transport.calls.size(), 0)
	heard.free()


class _Script:
	extends RefCounted

	var calls: Array = []

	func request(url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float) -> Dictionary:
		calls.append(url)
		return {"status": 200, "body": "{}", "error": ""}


func _has(body: PackedByteArray, needle: String) -> bool:
	var raw := needle.to_utf8_buffer()
	if raw.is_empty() or body.size() < raw.size():
		return false
	for index in range(body.size() - raw.size() + 1):
		var same := true
		for offset in raw.size():
			if body[index + offset] != raw[offset]:
				same = false
				break
		if same:
			return true
	return false


func _tone(frames: int) -> PackedByteArray:
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for index in frames:
		var sample := 8000 if index % 20 < 10 else -8000
		pcm[index * 2] = sample & 255
		pcm[index * 2 + 1] = (sample >> 8) & 255
	return VoiceAudio.wav_bytes(pcm, 16000)
