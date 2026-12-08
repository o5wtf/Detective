extends TestCase

const Probe := preload("res://tests/manual/tts_websocket_probe.gd")
const LINE := "Я видел её около полуночи. Потом закрылась дверь."
const HISTORY := [{"text": "Говорите потише. Нас могут услышать."}]
const VOICE := "Nikolai"

var _saved := {}


class HttpFixture:
	extends RefCounted

	var backend: InworldTtsBackend
	var requests: Array[Dictionary] = []
	var on_chunk: Callable
	var outcome: Dictionary = {}

	func request(args: Dictionary) -> Dictionary:
		requests.append(JSON.parse_string(args.body))
		on_chunk = args.on_chunk
		var until := Time.get_ticks_msec() + 2000
		while outcome.is_empty() and not args.stop.get("stop", false) and Time.get_ticks_msec() < until:
			await backend.get_tree().process_frame
		return outcome if not outcome.is_empty() else {"status": 0, "error": "timeout"}


func test_http_and_warm_socket_fixture_share_body_player_cache_and_timing() -> void:
	begin_async()
	_setup()
	var http := _backend(InworldTtsBackend.new()) as InworldTtsBackend
	var ws := _backend(Probe.new()) as Probe
	var wire := HttpFixture.new()
	wire.backend = http
	http.transport = wire
	var style := InworldSteering.pack({"gender": "male"}, "nervous", "noticeable", "hurried", "", "CREATIVE")
	var key := InworldTtsBackend._cache_key(LINE, VOICE, style)
	var pcm := VoiceAudio.tone(2400, 2800)
	var first := Marshalls.raw_to_base64(pcm)
	for arm in [http, ws]:
		InworldTtsBackend.previous_lines[VOICE] = ["Говорите потише. Нас могут услышать."]
		var label := "http" if arm == http else "ws"
		var done: Array[String] = []
		var on_finished := func(id: String) -> void: done.append(id)
		arm.finished.connect(on_finished)
		arm.speak(label, LINE, VOICE, style)
		await _wait_ms(25)
		if arm == http:
			var row := Probe.ndjson(first)
			wire.on_chunk.call(row.slice(0, 19))
			wire.on_chunk.call(row.slice(19))
		else:
			_audio(ws, "reply-1", pcm)
		await _wait_ms(160)
		assert_true(arm._audio_started, "mixer consumed PCM before EOF")
		var skips: int = arm._playback.get_skips() if arm._playback != null else -1
		if arm == http:
			wire.on_chunk.call(Probe.ndjson(first))
			wire.outcome = {"status": 200, "reused": true}
		else:
			_audio(ws, "reply-1", pcm)
			_event(ws, "reply-1", "contextClosed")
		await _wait_for_end(arm)
		assert_eq(done, [label])
		assert_eq(TtsCache.read(key), pcm + pcm)
		var marks := _timings(label)
		assert_true(marks.has_all(["tts_sent", "first_pcm", "playback_start", "tts_eof"]))
		if marks.has_all(["tts_sent", "first_pcm", "playback_start", "tts_eof"]):
			assert_true(marks.first_pcm <= marks.playback_start and marks.playback_start < marks.tts_eof)
			print("TTS offline %s: send→PCM=%dms send→mixer=%dms send→EOF=%dms generator_skips_before_EOF=%d"
				% [label, marks.first_pcm - marks.tts_sent, marks.playback_start - marks.tts_sent, marks.tts_eof - marks.tts_sent, skips])
		await arm.speak(label + "-replay", LINE, VOICE, style)
		arm.stop()
		assert_false(_timings(label + "-replay").has("tts_sent"))
		arm.finished.disconnect(on_finished)
		TtsCache.erase_all()

	assert_eq(wire.requests.size(), 1)
	assert_eq(ws.sent.size(), 3)
	var expected: Dictionary = wire.requests.front().duplicate(true)
	assert_eq(expected.synthesisContext.previousRequests, HISTORY)
	assert_eq(expected.voiceId, VOICE)
	assert_eq(expected.language, "ru")
	assert_eq(expected.applyTextNormalization, "ON")
	assert_eq(expected.deliveryMode, "CREATIVE")
	assert_true(str(expected.text).begins_with("["))
	assert_true(str(expected.text).ends_with(LINE))
	assert_eq(ws.sent[1], {"contextId": "reply-1", "sendText": {"text": expected.text}})
	assert_eq(ws.sent[2], {"contextId": "reply-1", "closeContext": {}})
	expected.erase("text")
	expected["autoMode"] = false
	assert_eq(ws.sent[0], {"contextId": "reply-1", "create": expected})
	_teardown([http, ws])
	end_async()


func test_interrupt_after_close_starts_other_voice_without_waiting_or_caching_partial_audio() -> void:
	begin_async()
	_setup()
	var ws := _backend(Probe.new()) as Probe
	var done: Array[String] = []
	ws.finished.connect(func(id: String) -> void: done.append(id))
	var pcm_a := VoiceAudio.tone(2400, 1000)
	var pcm_b := VoiceAudio.tone(2400, 4000)
	ws.speak("a", LINE, VOICE)
	assert_eq(ws.sent.back(), {"contextId": "reply-1", "closeContext": {}})
	_audio(ws, "reply-1", pcm_a)
	assert_true(ws.speaking())
	ws.stop()
	assert_false(ws.speaking())
	assert_false(ws._player.playing)
	assert_eq(ws.sent.back(), {"contextId": "reply-1", "cancelContext": {}})
	ws.speak("b", LINE, "Svetlana")
	assert_eq(ws.sent[4].create.voiceId, "Svetlana")
	_audio(ws, "reply-2", pcm_b)
	assert_true(ws.speaking())
	assert_eq(ws._line_id, "b")
	_audio(ws, "reply-1", pcm_a)
	_event(ws, "reply-1", "contextClosed")
	_audio(ws, "reply-2", pcm_b)
	_event(ws, "reply-2", "contextClosed")
	await _wait_for_end(ws)
	assert_eq(done, ["b"])
	assert_eq(ws.sent.size(), 7)
	assert_eq(SpendMeter.chars_today(), LINE.length())
	assert_true(TtsCache.read(InworldTtsBackend._cache_key(LINE, VOICE, "")).is_empty())
	assert_eq(TtsCache.read(InworldTtsBackend._cache_key(LINE, "Svetlana", "")), pcm_b + pcm_b)
	await ws.speak("replay-b", LINE, "Svetlana")
	assert_eq(ws.sent.size(), 7)
	ws.stop()
	_teardown([ws])
	end_async()


func test_before_send_disconnect_error_and_long_utf16_markup() -> void:
	begin_async()
	_setup()
	var ws := _backend(Probe.new()) as Probe
	var wire := HttpFixture.new()
	wire.backend = ws
	ws.transport = wire
	var body := InworldTtsBackend.build_body(LINE, VOICE, 1.0, "BALANCED", [])
	var stopped := await ws._post(body, Callable(), {"stop": true})
	assert_eq(stopped.error, "stopped")
	assert_true(ws.sent.is_empty())

	var pcm := VoiceAudio.tone(2400, 3000)
	for index in 3:
		var text := "Сбой %d" % index
		var id := "reply-%d" % (index + 1)
		ws.speak("failure-" + id, text, VOICE)
		if index == 0:
			_event(ws, id, "contextCreated", 7)
		else:
			_audio(ws, id, pcm)
			if index == 1:
				ws.disconnect_fixture()
			else:
				ws.stop()
				_event(ws, id, "contextClosed")
		await _tree().process_frame
		await _tree().process_frame
		assert_false(ws.speaking())
		assert_true(TtsCache.read(InworldTtsBackend._cache_key(text, VOICE, "")).is_empty())
	assert_eq(wire.requests.size(), 0)
	assert_eq(SpendMeter.chars_today(), 0)
	assert_eq(ws.sent.size(), 10)

	var tag := '<break time="300ms"/>'
	var boundary := "я".repeat(1998 - tag.length()) + "😀" + tag
	assert_eq(Probe.utf16_units(boundary), 2000)
	ws.speak("boundary", boundary, VOICE)
	assert_eq(ws.sent[11].sendText.text, boundary)
	_audio(ws, "reply-4", pcm)
	_event(ws, "reply-4", "contextClosed")
	await _wait_for_end(ws)

	var oversized := boundary + "!"
	assert_eq(Probe.utf16_units(oversized), 2001)
	ws.speak("long", oversized, VOICE)
	assert_eq(ws.sent.size(), 13)
	assert_eq(wire.requests.size(), 1)
	assert_eq(wire.requests.back().text, oversized)
	wire.on_chunk.call(Probe.ndjson(Marshalls.raw_to_base64(pcm)))
	wire.outcome = {"status": 200}
	await _wait_for_end(ws)
	assert_eq(TtsCache.read(InworldTtsBackend._cache_key(oversized, VOICE, "")), pcm)
	_teardown([ws])
	end_async()


func _audio(backend: Probe, id: String, pcm: PackedByteArray) -> void:
	var message := {"result": {"contextId": id,
		"audioChunk": {"audioContent": Marshalls.raw_to_base64(pcm)}, "status": {"code": 0}}}
	backend.receive(JSON.stringify(message))


func _event(backend: Probe, id: String, event: String, status := 0) -> void:
	backend.receive(JSON.stringify({"result": {"contextId": id, event: {}, "status": {"code": status}}}))


func _wait_ms(delay: int) -> void:
	var until := Time.get_ticks_msec() + delay
	while Time.get_ticks_msec() < until:
		await _tree().process_frame


func _wait_for_end(backend: InworldTtsBackend) -> void:
	var until := Time.get_ticks_msec() + 2000
	while backend.speaking() and Time.get_ticks_msec() < until:
		await _tree().process_frame
	assert_false(backend.speaking())


func _timings(line_id: String) -> Dictionary:
	var result := {}
	for row in TurnLog._timing_rows():
		if row.line_id == line_id:
			result[row.event] = int(row.ms)
	return result


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _backend(backend: InworldTtsBackend) -> InworldTtsBackend:
	backend.headless_playback = true
	backend.api_key = "offline-fixture"
	_tree().root.add_child(backend)
	return backend


func _setup() -> void:
	_saved = {"cache": TtsCache.root_path, "pins": TtsCache._pins.duplicate(),
		"history": InworldTtsBackend.previous_lines, "spend": SpendMeter.store_path, "session": SpendMeter.session_usd,
		"log": TurnLog.path}
	var unique := "tts-probe-%d" % Time.get_ticks_usec()
	TtsCache.root_path = "user://" + unique
	TurnLog.path = "user://" + unique + ".log"
	SpendMeter.store_path = "user://" + unique + ".cfg"
	InworldTtsBackend.previous_lines = {}


func _teardown(backends: Array) -> void:
	for backend in backends:
		backend.stop()
		backend.free()
	TtsCache.erase_all()
	DirAccess.remove_absolute(TtsCache.root_path)
	DirAccess.remove_absolute(SpendMeter.store_path)
	DirAccess.remove_absolute(TurnLog._timing_path())
	TtsCache.root_path = _saved.cache
	TtsCache._pins = _saved.pins
	TurnLog.path = _saved.log
	SpendMeter.store_path = _saved.spend
	SpendMeter.session_usd = _saved.session
	InworldTtsBackend.previous_lines = _saved.history
