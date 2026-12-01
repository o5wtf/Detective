extends TestCase


func test_empty_hint_leaves_the_request_body_unchanged() -> void:
	var wav := VoiceAudio.wav_bytes(VoiceAudio.tone(160, 1000), 16000)
	var plain := JSON.stringify(GeminiStt.build_body(wav, "MINIMAL"))
	var hinted := JSON.stringify(GeminiStt.build_body(wav, "MINIMAL", "Аня, Борис"))
	assert_false(plain.contains("Аня"))
	assert_true(hinted.contains("Аня, Борис"))
	assert_true(hinted.contains(GameLanguage.text("stt_prompt")))
	var secret := "СекретнаяПодсказка"
	var line := GeminiStt.log_line("gemini-3.5-flash-lite", 200, "{\"usageMetadata\":{\"promptTokenCount\":3,\"candidatesTokenCount\":1}}")
	assert_false(line.contains(secret))
	assert_true(line.contains("prompt_tokens=3"))

