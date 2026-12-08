extends TestCase


func test_turn_log_survives_other_voice_notes() -> void:
	TurnTiming.reset()
	for _index in 12:
		TurnTiming.begin("gemini")
		TurnTiming.mark("release")
		TurnTiming.publish()
	assert_eq(TurnTiming.lines().size(), 10)
	assert_eq(Speaker.turn_log.size(), 10)
	for index in 25:
		Speaker.note_line("mic noise %d" % index)
	assert_eq(TurnTiming.lines().size(), 10)
	assert_eq(Speaker.turn_log.size(), 10)
	assert_true(Speaker.voice_log.size() <= 20)
	TurnTiming.reset()


func test_connection_is_reused_until_it_drops() -> void:
	HttpSession.reset()
	var made: Array = []
	HttpSession.maker = func(_host: String) -> FakeLink:
		var link := FakeLink.new()
		made.append(link)
		return link
	var first := HttpSession.checkout("api.deepseek.com")
	assert_false(bool(first.get("reused", true)))
	HttpSession.checkin("api.deepseek.com", first.get("client"), true)
	var second := HttpSession.checkout("api.deepseek.com")
	assert_true(bool(second.get("reused", false)))
	assert_eq(second.get("client"), first.get("client"))
	var link: FakeLink = second.get("client")
	link.status = HTTPClient.STATUS_DISCONNECTED
	HttpSession.checkin("api.deepseek.com", link, false)
	assert_true(link.closed)
	var third := HttpSession.checkout("api.deepseek.com")
	assert_false(bool(third.get("reused", true)))
	assert_eq(made.size(), 2)
	var parts := HttpSession.split_url("https://api.deepseek.com/v1beta/models/x:generateContent")
	assert_eq(str(parts.get("host", "")), "api.deepseek.com")
	assert_eq(int(parts.get("port", 0)), 443)
	assert_true(bool(parts.get("tls", false)))
	assert_true(str(parts.get("path", "")).begins_with("/v1beta"))
	HttpSession.reset()
	HttpSession.maker = Callable()


func test_turn_log_keeps_ten_and_names_the_span() -> void:
	TurnTiming.reset()
	TurnTiming.begin("gemini")
	TurnTiming.mark("release")
	TurnTiming.note_reused(true)
	TurnTiming.mark("first_audio")
	var line := TurnTiming.format_row(TurnTiming.turns.back())
	assert_true(line.contains("backend=gemini"))
	assert_true(line.contains("reused=yes"))
	assert_true(line.contains("total="))
	TurnTiming.mark("dialogue_first_byte")
	TurnTiming.note_tts_reused(true)
	var marked := TurnTiming.format_row(TurnTiming.turns.back())
	assert_true(marked.contains("dialogue_first_byte="))
	assert_true(marked.contains("tts_reused=yes"))
	TurnTiming.reset()
	for _index in 12:
		TurnTiming.begin("gemini")
	assert_eq(TurnTiming.turns.size(), TurnTiming.LIMIT)


func test_stale_reused_connection_is_replaced_once() -> void:
	HttpSession.reset()
	var made: Array = []
	HttpSession.maker = func(_host: String) -> DropLink:
		var link := DropLink.new()
		made.append(link)
		return link
	var host := Node.new()
	_attach(host)
	var first: Dictionary = await HttpSession.exchange(host, "https://api.deepseek.com/chat/completions", PackedStringArray(), "{}", 5.0)
	assert_eq(int(first.get("status", 0)), 200)
	(made[0] as DropLink).fail_request = true
	var attempts: Array = []
	var second: Dictionary = await HttpSession.exchange(host, "https://api.deepseek.com/chat/completions", PackedStringArray(), "{}", 5.0, "", Callable(), {}, attempts)
	assert_eq(int(second.get("status", 0)), 200)
	assert_false(bool(second.get("reused", true)))
	assert_eq(made.size(), 2)
	assert_eq(attempts.size(), 2)
	assert_true(attempts[0].sent)
	assert_eq(attempts[0].error, "offline")
	assert_true(attempts[1].sent)
	assert_eq(attempts[1].http, 200)
	HttpSession.reset()
	HttpSession.maker = Callable()
	host.free()


func test_idle_connection_older_than_the_limit_is_not_reused() -> void:
	HttpSession.reset()
	var now := {"ms": 1000}
	HttpSession.clock_ms = func() -> int: return int(now.ms)
	var made: Array = []
	HttpSession.maker = func(_host: String) -> FakeLink:
		var link := FakeLink.new()
		made.append(link)
		return link
	var first := HttpSession.checkout("api.deepseek.com")
	HttpSession.checkin("api.deepseek.com", first.get("client"), true)
	now.ms = 1000 + int(HttpSession.IDLE_REUSE_S * 1000.0) + 1
	var second := HttpSession.checkout("api.deepseek.com")
	assert_false(bool(second.get("reused", true)))
	assert_eq(made.size(), 2)
	HttpSession.reset()
	HttpSession.maker = Callable()


func test_warm_pool_opens_two_connections() -> void:
	HttpSession.reset()
	var made: Array = []
	HttpSession.maker = func(_host: String) -> FakeLink:
		var link := FakeLink.new()
		made.append(link)
		return link
	var host := Node.new()
	_attach(host)
	await HttpSession.warm_pool(host, HttpSession.WARM_POOL)
	assert_eq(HttpSession.WARM_POOL, 2)
	assert_eq(made.size(), 2)
	var again := HttpSession.checkout("api.deepseek.com")
	assert_true(bool(again.get("reused", false)))
	assert_eq(made.size(), 2)
	HttpSession.reset()
	HttpSession.maker = Callable()
	host.free()


func test_investigation_warms_only_deepseek_and_inworld_us() -> void:
	HttpSession.reset()
	var hosts: Array[String] = []
	HttpSession.maker = func(target: String) -> FakeLink:
		hosts.append(target)
		return FakeLink.new()
	var screen: Node = preload("res://ui/screens/investigation.tscn").instantiate()
	await screen._warm_links()
	assert_eq(hosts.count("api.deepseek.com"), HttpSession.WARM_POOL)
	assert_eq(hosts.count("api.inworld.ai"), HttpSession.INWORLD_IDLE)
	assert_eq(hosts.size(), HttpSession.WARM_POOL + HttpSession.INWORLD_IDLE)
	screen.free()
	HttpSession.reset()
	HttpSession.maker = Callable()


func _attach(node: Node) -> void:
	(Engine.get_main_loop() as SceneTree).root.add_child(node)


class ScriptedLink:
	extends RefCounted

	var status: int = HTTPClient.STATUS_DISCONNECTED
	var read_once: bool = false

	func get_status() -> int:
		return status

	func connect_to_host(_host: String, _port: int, _tls: TLSOptions = null) -> int:
		status = HTTPClient.STATUS_CONNECTED
		return OK

	func poll() -> void:
		pass

	func request(_method: int, _path: String, _headers: PackedStringArray, _body: String) -> int:
		read_once = false
		status = HTTPClient.STATUS_BODY
		return OK

	func get_response_code() -> int:
		return 200

	func read_response_body_chunk() -> PackedByteArray:
		if read_once:
			status = HTTPClient.STATUS_CONNECTED
			return PackedByteArray()
		read_once = true
		return PackedByteArray([123, 125])

	func close() -> void:
		status = HTTPClient.STATUS_DISCONNECTED


class FakeLink:
	extends RefCounted

	var status: int = HTTPClient.STATUS_CONNECTED
	var closed: bool = false

	func get_status() -> int:
		return status

	func close() -> void:
		closed = true
		status = HTTPClient.STATUS_DISCONNECTED


class DropLink:
	extends RefCounted

	var status: int = HTTPClient.STATUS_DISCONNECTED
	var requests: int = 0
	var fail_request: bool = false

	func get_status() -> int:
		return status

	func connect_to_host(_host: String, _port: int, _tls: TLSOptions = null) -> int:
		status = HTTPClient.STATUS_CONNECTED
		return OK

	func poll() -> void:
		pass

	func request(_method: int, _path: String, _headers: PackedStringArray, _body: String) -> int:
		requests += 1
		if fail_request:
			fail_request = false
			status = HTTPClient.STATUS_CONNECTION_ERROR
			return OK
		status = HTTPClient.STATUS_BODY
		return OK

	func get_response_code() -> int:
		return 200

	func read_response_body_chunk() -> PackedByteArray:
		status = HTTPClient.STATUS_CONNECTED
		return PackedByteArray([123, 125])

	func close() -> void:
		status = HTTPClient.STATUS_DISCONNECTED


class SyncLink extends ScriptedLink:
	var method := -1
	var path := ""

	func request(verb: int, target: String, headers: PackedStringArray, body: String) -> int:
		method = verb
		path = target
		return super.request(verb, target, headers, body)

	func get_response_code() -> int:
		return 403


func test_inworld_transport_posts_to_the_standard_stt_endpoint() -> void:
	var made := PackedStringArray()
	var link := SyncLink.new()
	HttpSession.reset()
	HttpSession.maker = func(host: String) -> SyncLink:
		made.append(host)
		return link
	var heard := InworldStt.new()
	heard.api_key = str(Time.get_ticks_usec())
	var result := await heard.transcribe(VoiceAudio.wav_bytes(VoiceAudio.tone(8000, 5000), 16000))
	assert_eq(made, PackedStringArray(["api.inworld.ai"]))
	assert_eq(link.method, HTTPClient.METHOD_POST)
	assert_eq(link.path, "/stt/v1/transcribe")
	assert_eq(result.error, "auth")
	heard.free()
	HttpSession.reset()
	HttpSession.maker = Callable()


func test_idle_limits_isolate_background_and_expire_at_45_seconds() -> void:
	HttpSession.reset()
	var now := [1000]
	HttpSession.clock_ms = func() -> int: return now[0]
	var a := FakeLink.new()
	var b := FakeLink.new()
	var c := FakeLink.new()
	var bg := FakeLink.new()
	var host := HttpSession.HOST
	HttpSession.checkin(host, a, true)
	HttpSession.checkin(host, b, true)
	HttpSession.checkin(host, c, true)
	HttpSession.checkin(host, bg, true, HttpSession.BACKGROUND)
	assert_true(a.closed)
	assert_eq(HttpSession.checkout(host).client, c)
	assert_eq(HttpSession.checkout(host, HttpSession.BACKGROUND).client, bg)
	now[0] += 45000
	var fresh := HttpSession.checkout(host)
	assert_true(b.closed)
	assert_false(fresh.reused)
	fresh.client.close()
	HttpSession.reset()


func test_warmups_connect_both_hosts_on_the_first_frame() -> void:
	HttpSession.reset()
	var links: Array[ConnectingLink] = []
	HttpSession.maker = func(_target: String) -> ConnectingLink:
		var link := ConnectingLink.new()
		links.append(link)
		return link
	var screen: Node = preload("res://ui/screens/investigation.tscn").instantiate()
	_attach(screen)
	screen._warm_links()
	assert_eq(links.size(), HttpSession.WARM_POOL + HttpSession.INWORLD_IDLE)
	for link in links:
		assert_true(link.connected_to in [HttpSession.HOST, InworldStt.HOST])
	screen.queue_free()
	for frame in 4:
		await (Engine.get_main_loop() as SceneTree).process_frame
	for link in links:
		assert_true(link.closed)
	HttpSession.reset()
	HttpSession.maker = Callable()


class ConnectingLink extends FakeLink:
	var connected_to := ""

	func _init() -> void:
		status = HTTPClient.STATUS_DISCONNECTED

	func connect_to_host(host: String, _port: int, _options: TLSOptions) -> int:
		connected_to = host
		status = HTTPClient.STATUS_CONNECTING
		return OK

	func poll() -> void:
		pass
