class_name HttpSession
extends RefCounted
## Отдельные пулы для игрового хода, фоновых запросов и Inworld US.
## После обрыва следующее обращение соединяется заново.


const HOST := "api.deepseek.com"
const IDLE_REUSE_S := 45.0
const WARM_POOL := 2
const INWORLD_IDLE := 2
const BACKGROUND := "background"
const FOREGROUND := "foreground"


static var last_reused: bool = false
static var maker: Callable = Callable()
static var clock_ms: Callable = Callable()
static var _idle: Dictionary = {}
static var _warming := {}
static var _background_busy := false
static var _pool_epoch := 0
static var _idle_ticket := 0


static func reset() -> void:
	for host in _idle.keys():
		var pool: Array = _idle[host]
		for item in pool:
			var client: Object = null
			if item is Dictionary:
				client = (item as Dictionary).get("client")
			else:
				client = item
			_close(client)
	_idle.clear()
	_pool_epoch += 1
	_warming.clear()
	last_reused = false
	clock_ms = Callable()


static func checkout(host: String, lane: String = FOREGROUND) -> Dictionary:
	var key := _pool_key(host, lane)
	var pool: Array = _idle.get(key, [])
	var now := _now_ms()
	while not pool.is_empty():
		var item: Variant = pool.pop_back()
		_idle[key] = pool
		var existing: Object = null
		var since := now
		if item is Dictionary:
			existing = (item as Dictionary).get("client")
			since = int((item as Dictionary).get("since", now))
		else:
			existing = item
		if now - since >= int(IDLE_REUSE_S * 1000.0):
			_close(existing)
			continue
		if _status(existing) == HTTPClient.STATUS_CONNECTED:
			last_reused = true
			TurnTiming.note_reused(true)
			return {"client": existing, "reused": true, "host": host}
		_close(existing)
	var fresh: Object = _create(host)
	last_reused = false
	TurnTiming.note_reused(false)
	return {"client": fresh, "reused": false, "host": host}


static func checkin(host: String, client: Object, alive: bool, lane: String = FOREGROUND) -> void:
	if client == null:
		return
	if not alive or _status(client) != HTTPClient.STATUS_CONNECTED:
		_close(client)
		return
	var key := _pool_key(host, lane)
	var pool: Array = _idle.get(key, [])
	var limit := 1 if lane == BACKGROUND else (WARM_POOL if host == HOST else INWORLD_IDLE)
	if pool.size() >= limit:
		_close(pool.pop_front().client)
	_idle_ticket += 1
	var entry := {"client": client, "since": _now_ms(), "ticket": _idle_ticket}
	pool.append(entry)
	_idle[key] = pool
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.create_timer(IDLE_REUSE_S).timeout.connect(_expire.bind(key, _idle_ticket))


static func _expire(key: String, ticket: int) -> void:
	var pool: Array = _idle.get(key, [])
	var index := pool.find_custom(func(candidate: Dictionary) -> bool: return int(candidate.ticket) == ticket)
	if index >= 0:
		_close(pool.pop_at(index).client)


static func _pool_key(host: String, lane: String) -> String:
	return host if lane == FOREGROUND else host + "/" + lane


static func prewarm(node: Node) -> void:
	await warm_pool(node, 1)


static func warm_pool(node: Node, count: int = WARM_POOL, host: String = HOST) -> void:
	if DisplayServer.get_name() == "headless" and not maker.is_valid():
		return
	if _warming.has(host):
		return
	var sockets: Array = []
	var remaining: Array = []
	for index in clampi(count, 0, WARM_POOL if host == HOST else INWORLD_IDLE):
		var slot := checkout(host)
		sockets.append(slot.client)
		if _status(slot.client) != HTTPClient.STATUS_CONNECTED:
			remaining.append(slot.client)
	_warming[host] = true
	var epoch := _pool_epoch
	var deadline := _now_ms() + 4000
	var tree := node.get_tree() if is_instance_valid(node) and node.is_inside_tree() else null
	var owner: WeakRef = weakref(node)
	for http in remaining:
		http.call("connect_to_host", host, 443, TLSOptions.client())
	while not remaining.is_empty() and _now_ms() < deadline:
		for index in range(remaining.size() - 1, -1, -1):
			var http: Object = remaining[index]
			var status := _status(http)
			if status == HTTPClient.STATUS_CONNECTING or status == HTTPClient.STATUS_RESOLVING:
				http.call("poll")
			else:
				remaining.remove_at(index)
		if remaining.is_empty() or tree == null or owner.get_ref() == null or epoch != _pool_epoch:
			break
		await tree.process_frame
	var available := owner.get_ref() != null and epoch == _pool_epoch
	for http in sockets:
		checkin(host, http, available)
	if epoch == _pool_epoch:
		_warming.erase(host)


static func exchange(node: Node, url: String, headers: PackedStringArray, body: String, timeout_s: float, byte_mark: String = "", on_chunk: Callable = Callable(), stop: Dictionary = {}, attempts: Array = []) -> Dictionary:
	var first := await _exchange_json(node, url, headers, body, timeout_s, byte_mark, on_chunk, stop, FOREGROUND, attempts)
	if bool(first.get("reused", false)) and str(first.get("error", "")) == "offline" and int(first.get("status", 0)) == 0:
		return await _exchange_json(node, url, headers, body, timeout_s, byte_mark, on_chunk, stop, FOREGROUND, attempts)
	return first


static func exchange_background(node: Node, url: String, headers: PackedStringArray, body: String, timeout_s: float, stop: Dictionary, attempts: Array = []) -> Dictionary:
	var deadline := _now_ms() + int(timeout_s * 1000)
	while _background_busy:
		if _halted(stop) or not is_instance_valid(node) or not node.is_inside_tree():
			return _fail("cancelled", false)
		if _now_ms() >= deadline:
			return _fail("timeout", false)
		await node.get_tree().process_frame
	_background_busy = true
	var budget := maxf(float(deadline - _now_ms()) / 1000.0, 0.0)
	var first := await _exchange_json(node, url, headers, body, budget, "", Callable(), stop, BACKGROUND, attempts)
	if bool(first.get("reused", false)) and str(first.get("error", "")) == "offline" and int(first.get("status", 0)) == 0:
		budget = maxf(float(deadline - _now_ms()) / 1000.0, 0.0)
		if budget > 0.0:
			first = await _exchange_json(node, url, headers, body, budget, "", Callable(), stop, BACKGROUND, attempts)
	_background_busy = false
	return first


static func _exchange_json(node: Node, url: String, headers: PackedStringArray, body: String, timeout_s: float, byte_mark: String, on_chunk: Callable, stop: Dictionary, lane: String, attempts: Array) -> Dictionary:
	var stamp := {"sent": false, "started_ms": Time.get_ticks_msec()}
	var result := await _exchange_once(node, url, headers, body, PackedByteArray(), false, timeout_s, byte_mark, on_chunk, stop, lane, stamp)
	stamp["http"] = int(result.get("status", 0))
	stamp["error"] = str(result.get("error", ""))
	stamp["reused"] = bool(result.get("reused", false))
	stamp["elapsed_ms"] = Time.get_ticks_msec() - int(stamp.started_ms)
	attempts.append(stamp)
	return result


static func exchange_raw(node: Node, url: String, headers: PackedStringArray, body: PackedByteArray, timeout_s: float, byte_mark: String = "", on_chunk: Callable = Callable(), stop: Dictionary = {}) -> Dictionary:
	var first := await _exchange_once(node, url, headers, "", body, true, timeout_s, byte_mark, on_chunk, stop)
	if bool(first.get("reused", false)) and str(first.get("error", "")) == "offline" and int(first.get("status", 0)) == 0:
		return await _exchange_once(node, url, headers, "", body, true, timeout_s, byte_mark, on_chunk, stop)
	return first


static func _exchange_once(node: Node, url: String, headers: PackedStringArray, body: String, raw_body: PackedByteArray, use_raw: bool, timeout_s: float, byte_mark: String, on_chunk: Callable = Callable(), stop: Dictionary = {}, lane: String = FOREGROUND, stamp: Dictionary = {}) -> Dictionary:
	var parts := split_url(url)
	var host := str(parts.get("host", ""))
	var slot := checkout(host, lane)
	var http: Object = slot.client
	var reused: bool = bool(slot.get("reused", false))
	var deadline := _now_ms() + int(maxf(timeout_s, 1.0) * 1000.0)
	if _status(http) != HTTPClient.STATUS_CONNECTED:
		var err := FAILED
		if bool(parts.get("tls", false)):
			err = int(http.call("connect_to_host", host, int(parts.get("port", 443)), TLSOptions.client()))
		else:
			err = int(http.call("connect_to_host", host, int(parts.get("port", 80))))
		if err != OK:
			checkin(host, http, false, lane)
			return _fail("offline", reused)
	while _status(http) == HTTPClient.STATUS_CONNECTING or _status(http) == HTTPClient.STATUS_RESOLVING:
		if _halted(stop):
			checkin(host, http, false, lane)
			return _fail("cancelled", reused)
		if _now_ms() >= deadline:
			checkin(host, http, false, lane)
			return _fail("timeout", reused)
		http.call("poll")
		if node != null and node.is_inside_tree():
			await node.get_tree().process_frame
		else:
			break
	if _status(http) != HTTPClient.STATUS_CONNECTED:
		checkin(host, http, false, lane)
		return _fail("offline", reused)
	if _halted(stop):
		checkin(host, http, false, lane)
		return _fail("cancelled", reused)
	stamp["sent_ms"] = Time.get_ticks_msec()
	var request_err := FAILED
	if use_raw:
		request_err = int(http.call("request_raw", HTTPClient.METHOD_POST, str(parts.get("path", "/")), headers, raw_body))
	else:
		request_err = int(http.call("request", HTTPClient.METHOD_POST, str(parts.get("path", "/")), headers, body))
	stamp["sent"] = request_err == OK
	if request_err != OK or _dropped(http):
		checkin(host, http, false, lane)
		return _fail("offline", reused)
	while _status(http) == HTTPClient.STATUS_REQUESTING:
		if _halted(stop):
			checkin(host, http, false, lane)
			return _fail("cancelled", reused)
		if _now_ms() >= deadline:
			checkin(host, http, false, lane)
			return _fail("timeout", reused)
		http.call("poll")
		if _dropped(http):
			checkin(host, http, false, lane)
			return _fail("offline", reused)
		if node != null and node.is_inside_tree():
			await node.get_tree().process_frame
		else:
			break
	var status := int(http.call("get_response_code"))
	var expected := int(http.call("get_response_body_length")) if http.has_method("get_response_body_length") else -1
	var chunked := bool(http.call("is_response_chunked")) if http.has_method("is_response_chunked") else false
	var buf := PackedByteArray()
	var marked := false
	var burst := 0
	while _status(http) == HTTPClient.STATUS_BODY:
		if _halted(stop):
			checkin(host, http, false, lane)
			return _stopped(buf, reused)
		if _now_ms() >= deadline:
			checkin(host, http, false, lane)
			return _fail("timeout", reused)
		http.call("poll")
		if _status(http) != HTTPClient.STATUS_BODY:
			break
		var chunk: PackedByteArray = http.call("read_response_body_chunk")
		if chunk.is_empty():
			if _status(http) != HTTPClient.STATUS_BODY:
				break
			if node != null and node.is_inside_tree():
				await node.get_tree().process_frame
			else:
				break
			continue
		if not marked and byte_mark != "":
			TurnTiming.mark(byte_mark)
			marked = true
		buf.append_array(chunk)
		if on_chunk.is_valid() and status >= 200 and status < 300:
			on_chunk.call(chunk)
		burst += 1
		if burst == 8 and is_instance_valid(node) and node.is_inside_tree():
			burst = 0
			await node.get_tree().process_frame
	var alive := _status(http) == HTTPClient.STATUS_CONNECTED
	var complete := alive
	if http.has_method("get_response_body_length"):
		complete = complete and (expected < 0 or buf.size() == expected)
		if _status(http) == HTTPClient.STATUS_DISCONNECTED and not chunked:
			complete = expected < 0 or buf.size() == expected
	if not complete:
		checkin(host, http, false, lane)
		return _fail("incomplete", reused)
	checkin(host, http, alive, lane)
	return {
		"ok": true,
		"status": status,
		"body": buf.get_string_from_utf8(),
		"headers": _response_headers(http),
		"error": "",
		"reused": reused,
	}


static func split_url(url: String) -> Dictionary:
	var tls := url.begins_with("https://")
	var rest := url.trim_prefix("https://").trim_prefix("http://")
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var host := hostport
	var port := 443 if tls else 80
	var colon := hostport.rfind(":")
	if colon > 0:
		host = hostport.substr(0, colon)
		port = int(hostport.substr(colon + 1))
	return {"host": host, "port": port, "tls": tls, "path": path}


static func _connect(node: Node, http: Object, deadline: int, host: String = HOST) -> bool:
	if http == null or not http.has_method("connect_to_host"):
		return false
	var err := int(http.call("connect_to_host", host, 443, TLSOptions.client()))
	if err != OK:
		return false
	while _status(http) == HTTPClient.STATUS_CONNECTING or _status(http) == HTTPClient.STATUS_RESOLVING:
		if _now_ms() >= deadline:
			return false
		http.call("poll")
		if node != null and node.is_inside_tree():
			await node.get_tree().process_frame
		else:
			break
	return _status(http) == HTTPClient.STATUS_CONNECTED


static func _response_headers(http: Object) -> Dictionary:
	var found := {}
	if http == null or not http.has_method("get_response_headers"):
		return found
	var lines: PackedStringArray = http.call("get_response_headers")
	for line in lines:
		var text := str(line)
		var colon := text.find(":")
		if colon <= 0:
			continue
		found[text.substr(0, colon).strip_edges()] = text.substr(colon + 1).strip_edges()
	return found


static func _halted(stop: Dictionary) -> bool:
	return bool(stop.get("stop", false))


static func _stopped(buf: PackedByteArray, reused: bool) -> Dictionary:
	return {
		"ok": false,
		"status": 0,
		"body": buf.get_string_from_utf8(),
		"headers": {},
		"error": "cancelled",
		"reused": reused,
	}


static func _now_ms() -> int:
	if clock_ms.is_valid():
		return int(clock_ms.call())
	return Time.get_ticks_msec()


static func _dropped(client: Object) -> bool:
	var state := _status(client)
	return state == HTTPClient.STATUS_DISCONNECTED or state == HTTPClient.STATUS_CONNECTION_ERROR


static func _create(host: String) -> Object:
	if maker.is_valid():
		return maker.call(host)
	var http := HTTPClient.new()
	return http


static func _status(client: Object) -> int:
	if client == null or not client.has_method("get_status"):
		return HTTPClient.STATUS_DISCONNECTED
	return int(client.call("get_status"))


static func _close(client: Object) -> void:
	if client != null and client.has_method("close"):
		client.call("close")


static func _fail(kind: String, reused: bool) -> Dictionary:
	return {"ok": false, "status": 0, "body": "", "headers": {}, "error": kind, "reused": reused}
