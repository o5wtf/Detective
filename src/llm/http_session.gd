class_name HttpSession
extends RefCounted
## Одно живое соединение на хост. Повторный запрос не делает новый TLS.
## После обрыва следующее обращение соединяется заново.


const HOST := "api.deepseek.com"
const IDLE_REUSE_S := 45.0
## Актёр, судья, озвучка и одно запасное (ARCHITECTURE §5.2).
const WARM_POOL := 4

static var last_reused: bool = false
static var maker: Callable = Callable()
static var clock_ms: Callable = Callable()
static var _idle: Dictionary = {}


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
	last_reused = false
	clock_ms = Callable()


static func checkout(host: String) -> Dictionary:
	var pool: Array = _idle.get(host, [])
	var now := _now_ms()
	while not pool.is_empty():
		var item: Variant = pool.pop_back()
		_idle[host] = pool
		var existing: Object = null
		var since := now
		if item is Dictionary:
			existing = (item as Dictionary).get("client")
			since = int((item as Dictionary).get("since", now))
		else:
			existing = item
		if now - since > int(IDLE_REUSE_S * 1000.0):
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


static func checkin(host: String, client: Object, alive: bool) -> void:
	if client == null:
		return
	if not alive or _status(client) != HTTPClient.STATUS_CONNECTED:
		_close(client)
		return
	var pool: Array = _idle.get(host, [])
	pool.append({"client": client, "since": _now_ms()})
	_idle[host] = pool


static func prewarm(node: Node) -> void:
	await warm_pool(node, 1)


static func warm_pool(node: Node, count: int = WARM_POOL, host: String = HOST) -> void:
	if DisplayServer.get_name() == "headless" and not maker.is_valid():
		return
	var held: Array = []
	for _index in maxi(count, 0):
		var slot := checkout(host)
		var http: Object = slot.client
		var alive := _status(http) == HTTPClient.STATUS_CONNECTED
		if not alive:
			alive = await _connect(node, http, _now_ms() + 4000, host)
		held.append({"client": http, "ok": alive})
	for item in held:
		if item is Dictionary:
			checkin(host, (item as Dictionary).get("client"), bool((item as Dictionary).get("ok", false)))


static func exchange(node: Node, url: String, headers: PackedStringArray, body: String, timeout_s: float, byte_mark: String = "", on_chunk: Callable = Callable(), stop: Dictionary = {}) -> Dictionary:
	var first := await _exchange_once(node, url, headers, body, PackedByteArray(), false, timeout_s, byte_mark, on_chunk, stop)
	if bool(first.get("reused", false)) and str(first.get("error", "")) == "offline" and int(first.get("status", 0)) == 0:
		return await _exchange_once(node, url, headers, body, PackedByteArray(), false, timeout_s, byte_mark, on_chunk, stop)
	return first


static func exchange_raw(node: Node, url: String, headers: PackedStringArray, body: PackedByteArray, timeout_s: float, byte_mark: String = "", on_chunk: Callable = Callable(), stop: Dictionary = {}) -> Dictionary:
	var first := await _exchange_once(node, url, headers, "", body, true, timeout_s, byte_mark, on_chunk, stop)
	if bool(first.get("reused", false)) and str(first.get("error", "")) == "offline" and int(first.get("status", 0)) == 0:
		return await _exchange_once(node, url, headers, "", body, true, timeout_s, byte_mark, on_chunk, stop)
	return first


static func _exchange_once(node: Node, url: String, headers: PackedStringArray, body: String, raw_body: PackedByteArray, use_raw: bool, timeout_s: float, byte_mark: String, on_chunk: Callable = Callable(), stop: Dictionary = {}) -> Dictionary:
	var parts := split_url(url)
	var host := str(parts.get("host", ""))
	var slot := checkout(host)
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
			checkin(host, http, false)
			return _fail("offline", reused)
	while _status(http) == HTTPClient.STATUS_CONNECTING or _status(http) == HTTPClient.STATUS_RESOLVING:
		if _halted(stop):
			checkin(host, http, false)
			return _fail("cancelled", reused)
		if _now_ms() >= deadline:
			checkin(host, http, false)
			return _fail("timeout", reused)
		http.call("poll")
		if node != null and node.is_inside_tree():
			await node.get_tree().process_frame
		else:
			break
	if _status(http) != HTTPClient.STATUS_CONNECTED:
		checkin(host, http, false)
		return _fail("offline", reused)
	if _halted(stop):
		checkin(host, http, false)
		return _fail("cancelled", reused)
	var request_err := FAILED
	if use_raw:
		request_err = int(http.call("request_raw", HTTPClient.METHOD_POST, str(parts.get("path", "/")), headers, raw_body))
	else:
		request_err = int(http.call("request", HTTPClient.METHOD_POST, str(parts.get("path", "/")), headers, body))
	if request_err != OK or _dropped(http):
		checkin(host, http, false)
		return _fail("offline", reused)
	while _status(http) == HTTPClient.STATUS_REQUESTING:
		if _halted(stop):
			checkin(host, http, false)
			return _fail("cancelled", reused)
		if _now_ms() >= deadline:
			checkin(host, http, false)
			return _fail("timeout", reused)
		http.call("poll")
		if _dropped(http):
			checkin(host, http, false)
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
	while _status(http) == HTTPClient.STATUS_BODY:
		if _halted(stop):
			checkin(host, http, false)
			return _stopped(buf, reused)
		if _now_ms() >= deadline:
			checkin(host, http, false)
			return _fail("timeout", reused)
		http.call("poll")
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
	var alive := _status(http) == HTTPClient.STATUS_CONNECTED
	var complete := alive
	if http.has_method("get_response_body_length"):
		complete = complete and (expected < 0 or buf.size() == expected)
		if _status(http) == HTTPClient.STATUS_DISCONNECTED and not chunked:
			complete = expected < 0 or buf.size() == expected
	if not complete:
		checkin(host, http, false)
		return _fail("incomplete", reused)
	checkin(host, http, alive)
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
