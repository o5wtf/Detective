class_name ReplyStream
extends RefCounted
## Поток ответа актёра: SSE Gemini и пошаговое чтение JSON.
## Поле закрыто, когда его значение дописано, даже если объект ещё нет.
## Обрыв хвоста после reply — не ошибка разбора: reply остаётся.


var finish_reason := ""
var blocked := false
var usage: Dictionary = {}
## gemini — candidates[].content.parts[].text. openai — choices[0].delta.content.
var wire := "gemini"

var _pending := PackedByteArray()
var _sse := ""
var _text := ""
var _fields: Dictionary = {}
var _broken := false
var _complete := false


func reset() -> void:
	_pending = PackedByteArray()
	_sse = ""
	_text = ""
	_fields = {}
	_broken = false
	_complete = false
	finish_reason = ""
	blocked = false
	usage = {}
	wire = "gemini"


func push_bytes(chunk: PackedByteArray) -> String:
	if chunk.is_empty():
		return ""
	_pending.append_array(chunk)
	var decoded := _take_utf8()
	if decoded == "":
		return ""
	_sse += decoded
	return _take_sse(false)


func finish() -> String:
	var tail := ""
	if not _pending.is_empty():
		_sse += _pending.get_string_from_utf8()
		_pending = PackedByteArray()
	tail = _take_sse(true)
	_rescan()
	return tail


func push_text(fragment: String) -> void:
	if fragment == "":
		return
	_text += fragment
	_rescan()


func model_text() -> String:
	return _text


func fields() -> Dictionary:
	return _fields.duplicate(true)


func closed(field: String) -> bool:
	return _fields.has(field)


func broken() -> bool:
	return _broken


func complete() -> bool:
	return _complete


func _take_sse(flush: bool) -> String:
	if wire == "openai":
		return _take_openai(flush)
	var added := ""
	for event in _events(flush):
		added += _event_text(event)
	if added != "":
		push_text(added)
	return added


func _take_openai(flush: bool) -> String:
	var normalized := _sse.replace("\r\n", "\n").replace("\r", "\n")
	var lines := normalized.split("\n", true)
	var keep := ""
	if not flush and not lines.is_empty():
		keep = str(lines[lines.size() - 1])
		lines = lines.slice(0, lines.size() - 1)
	var added := ""
	for line in lines:
		added += _openai_line(str(line))
	_sse = keep
	if added != "":
		push_text(added)
	return added


func _openai_line(line: String) -> String:
	var text := line.strip_edges()
	if text == "" or text.begins_with(":"):
		return ""
	if not text.begins_with("data:"):
		return ""
	var data := text.substr(5).strip_edges()
	if data == "" or data == "[DONE]":
		return ""
	var parsed: Variant = JSON.parse_string(data)
	if parsed is not Dictionary:
		return ""
	var root := parsed as Dictionary
	if root.get("usage") is Dictionary:
		usage = (root.get("usage") as Dictionary).duplicate(true)
	var choices: Array = root.get("choices", []) if root.get("choices") is Array else []
	if choices.is_empty() or not (choices[0] is Dictionary):
		return ""
	var choice := choices[0] as Dictionary
	var finish := str(choice.get("finish_reason", ""))
	if finish != "" and finish != "null":
		finish_reason = finish
		if finish == "content_filter":
			blocked = true
	var delta: Dictionary = choice.get("delta", {}) if choice.get("delta") is Dictionary else {}
	if str(delta.get("reasoning_content", "")) != "":
		return ""
	return str(delta.get("content", ""))


func _events(flush: bool) -> PackedStringArray:
	var held := ""
	var body := _sse
	if not flush and body.ends_with("\r"):
		held = "\r"
		body = body.substr(0, body.length() - 1)
	var normalized := body.replace("\r\n", "\n").replace("\r", "\n")
	var events := PackedStringArray()
	var start := 0
	while true:
		var idx := normalized.find("\n\n", start)
		if idx < 0:
			break
		events.append(normalized.substr(start, idx - start))
		start = idx + 2
	var tail := normalized.substr(start)
	if flush:
		if tail.strip_edges() != "":
			events.append(tail)
		_sse = ""
	else:
		_sse = tail + held
	return events


func _event_text(event: String) -> String:
	var data := ""
	for line in event.split("\n", false):
		if line.begins_with("data:"):
			var piece := line.substr(5).strip_edges()
			data += piece
	if data == "" or data == "[DONE]":
		return ""
	var parsed: Variant = JSON.parse_string(data)
	if parsed is not Dictionary:
		return ""
	var root := parsed as Dictionary
	if root.get("usageMetadata") is Dictionary:
		usage = (root.get("usageMetadata") as Dictionary).duplicate(true)
	var feedback: Dictionary = root.get("promptFeedback", {}) if root.get("promptFeedback") is Dictionary else {}
	if str(feedback.get("blockReason", "")) != "":
		blocked = true
	var found := ""
	var candidates: Variant = root.get("candidates", [])
	if candidates is Array:
		for candidate in candidates:
			if candidate is not Dictionary:
				continue
			var finish := str((candidate as Dictionary).get("finishReason", ""))
			if finish != "":
				finish_reason = finish
			if finish == "SAFETY" or finish == "PROHIBITED_CONTENT" or finish == "BLOCKLIST":
				blocked = true
			var content: Variant = (candidate as Dictionary).get("content", {})
			if content is not Dictionary:
				continue
			var parts: Variant = (content as Dictionary).get("parts", [])
			if parts is not Array:
				continue
			for part in parts:
				if part is not Dictionary:
					continue
				if (part as Dictionary).get("thought", false) == true:
					continue
				found += str((part as Dictionary).get("text", ""))
	return found


func _take_utf8() -> String:
	var data := _pending
	var end := data.size()
	if end == 0:
		return ""
	var index := end - 1
	var cont := 0
	while index >= 0 and cont < 3 and (data[index] & 0xC0) == 0x80:
		cont += 1
		index -= 1
	if index >= 0 and (data[index] & 0x80) != 0:
		var need := 1
		var lead := data[index]
		if (lead & 0xE0) == 0xC0:
			need = 2
		elif (lead & 0xF0) == 0xE0:
			need = 3
		elif (lead & 0xF8) == 0xF0:
			need = 4
		if end - index < need:
			var head := data.slice(0, index)
			_pending = data.slice(index, end)
			return head.get_string_from_utf8()
	_pending = PackedByteArray()
	return data.get_string_from_utf8()


func _rescan() -> void:
	_fields = {}
	_broken = false
	_complete = false
	var source := _text
	var count := source.length()
	var index := _skip(source, 0, count)
	if index >= count:
		return
	var brace := source.find("{")
	if brace < 0:
		var prefix := source.strip_edges()
		if prefix.begins_with("```") or prefix == "":
			return
		_broken = true
		return
	var before := source.substr(0, brace).strip_edges()
	if before != "" and before != "```" and before != "```json":
		_broken = true
		return
	index = brace + 1
	var expect_key := true
	while true:
		index = _skip(source, index, count)
		if index >= count:
			return
		var ch := source.substr(index, 1)
		if expect_key:
			if ch == "}":
				_complete = true
				index = _skip(source, index + 1, count)
				if index < count:
					_broken = true
				return
			if ch != "\"":
				_broken = true
				return
			var key: Dictionary = _string_at(source, index, count)
			if str(key.get("state", "")) == "wait":
				return
			if str(key.get("state", "")) != "ok":
				_broken = true
				return
			index = _skip(source, int(key.get("end", index)), count)
			if index >= count:
				return
			if source.substr(index, 1) != ":":
				_broken = true
				return
			index = _skip(source, index + 1, count)
			if index >= count:
				return
			var value: Dictionary = _value_at(source, index, count)
			if str(value.get("state", "")) == "wait":
				return
			if str(value.get("state", "")) != "ok":
				_broken = true
				return
			_fields[str(key.get("value", ""))] = value.get("value")
			index = int(value.get("end", index))
			expect_key = false
		else:
			if ch == ",":
				index += 1
				expect_key = true
				continue
			if ch == "}":
				_complete = true
				index = _skip(source, index + 1, count)
				if index < count:
					_broken = true
				return
			_broken = true
			return


func _value_at(source: String, index: int, count: int) -> Dictionary:
	var ch := source.substr(index, 1)
	if ch == "\"":
		return _string_at(source, index, count)
	if ch == "{":
		return _block_at(source, index, count, "{", "}")
	if ch == "[":
		return _array_at(source, index, count)
	if ch == "t" or ch == "f" or ch == "n":
		return _literal_at(source, index, count)
	if ch == "-" or _digit(ch):
		return _number_at(source, index, count)
	return {"state": "bad"}


func _array_at(source: String, index: int, count: int) -> Dictionary:
	var cursor := index + 1
	var items: Array = []
	var want_value := true
	while true:
		cursor = _skip(source, cursor, count)
		if cursor >= count:
			return {"state": "wait"}
		var ch := source.substr(cursor, 1)
		if want_value:
			if ch == "]":
				return {"state": "ok", "value": items, "end": cursor + 1}
			var value := _value_at(source, cursor, count)
			if str(value.get("state", "")) != "ok":
				return value
			items.append(value.get("value"))
			cursor = int(value.get("end", cursor))
			want_value = false
		else:
			if ch == ",":
				cursor += 1
				want_value = true
				continue
			if ch == "]":
				return {"state": "ok", "value": items, "end": cursor + 1}
			return {"state": "bad"}
	return {"state": "bad"}


func _block_at(source: String, index: int, count: int, open: String, close: String) -> Dictionary:
	var depth := 0
	var cursor := index
	var in_string := false
	var escape := false
	var unicode := 0
	while cursor < count:
		var ch := source.substr(cursor, 1)
		cursor += 1
		if in_string:
			if unicode > 0:
				if not _hex(ch):
					return {"state": "bad"}
				unicode -= 1
				continue
			if escape:
				escape = false
				if ch == "u":
					unicode = 4
				continue
			if ch == "\\":
				escape = true
				continue
			if ch == "\"":
				in_string = false
			continue
		if ch == "\"":
			in_string = true
			continue
		if ch == open:
			depth += 1
		elif ch == close:
			depth -= 1
			if depth == 0:
				var raw := source.substr(index, cursor - index)
				var parsed: Variant = JSON.parse_string(raw)
				if parsed == null:
					return {"state": "bad"}
				return {"state": "ok", "value": parsed, "end": cursor}
	return {"state": "wait"}


func _literal_at(source: String, index: int, count: int) -> Dictionary:
	var word := ""
	if source.substr(index).begins_with("true"):
		word = "true"
	elif source.substr(index).begins_with("false"):
		word = "false"
	elif source.substr(index).begins_with("null"):
		word = "null"
	else:
		var rest := count - index
		if rest < 5 and ("true".begins_with(source.substr(index)) or "false".begins_with(source.substr(index)) or "null".begins_with(source.substr(index))):
			return {"state": "wait"}
		return {"state": "bad"}
	if index + word.length() > count:
		return {"state": "wait"}
	var value: Variant = null
	if word == "true":
		value = true
	elif word == "false":
		value = false
	return {"state": "ok", "value": value, "end": index + word.length()}


func _number_at(source: String, index: int, count: int) -> Dictionary:
	var cursor := index
	if source.substr(cursor, 1) == "-":
		cursor += 1
	var digits := false
	while cursor < count and _digit(source.substr(cursor, 1)):
		digits = true
		cursor += 1
	if cursor < count and source.substr(cursor, 1) == ".":
		cursor += 1
		while cursor < count and _digit(source.substr(cursor, 1)):
			cursor += 1
	if cursor < count and (source.substr(cursor, 1) == "e" or source.substr(cursor, 1) == "E"):
		cursor += 1
		if cursor < count and (source.substr(cursor, 1) == "+" or source.substr(cursor, 1) == "-"):
			cursor += 1
		while cursor < count and _digit(source.substr(cursor, 1)):
			cursor += 1
	if not digits:
		if cursor >= count:
			return {"state": "wait"}
		return {"state": "bad"}
	if cursor >= count:
		return {"state": "wait"}
	var raw := source.substr(index, cursor - index)
	if not raw.is_valid_float() and not raw.is_valid_int():
		return {"state": "bad"}
	var value: Variant = int(raw) if raw.is_valid_int() else float(raw)
	return {"state": "ok", "value": value, "end": cursor}


func _string_at(source: String, index: int, count: int) -> Dictionary:
	var cursor := index + 1
	var out := ""
	while cursor < count:
		var ch := source.substr(cursor, 1)
		if ch == "\"":
			return {"state": "ok", "value": out, "end": cursor + 1}
		if ch == "\\":
			if cursor + 1 >= count:
				return {"state": "wait"}
			var esc := source.substr(cursor + 1, 1)
			if esc == "u":
				if cursor + 6 > count:
					return {"state": "wait"}
				var hex := source.substr(cursor + 2, 4)
				if not _hex4(hex):
					return {"state": "bad"}
				var code := hex.hex_to_int()
				if code >= 0xD800 and code <= 0xDBFF:
					if cursor + 12 > count:
						if cursor + 12 > count and _maybe_pair(source, cursor + 6, count):
							return {"state": "wait"}
					elif source.substr(cursor + 6, 2) == "\\u":
						var low := source.substr(cursor + 8, 4)
						if not _hex4(low):
							return {"state": "bad"}
						var low_code := low.hex_to_int()
						if low_code < 0xDC00 or low_code > 0xDFFF:
							return {"state": "bad"}
						code = 0x10000 + ((code - 0xD800) << 10) + (low_code - 0xDC00)
						cursor += 6
				out += String.chr(code)
				cursor += 6
				continue
			out += _escape(esc)
			cursor += 2
			continue
		out += ch
		cursor += 1
	return {"state": "wait"}


func _maybe_pair(source: String, index: int, count: int) -> bool:
	if index >= count:
		return true
	var rest := source.substr(index, mini(2, count - index))
	return "\\u".begins_with(rest)


func _escape(ch: String) -> String:
	match ch:
		"n":
			return "\n"
		"r":
			return "\r"
		"t":
			return "\t"
		"b":
			return "\b"
		"f":
			return "\f"
		"\"", "\\", "/":
			return ch
		_:
			return ch


func _hex4(text: String) -> bool:
	if text.length() != 4:
		return false
	for index in text.length():
		if not _hex(text.substr(index, 1)):
			return false
	return true


func _hex(ch: String) -> bool:
	return _digit(ch) or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")


func _digit(ch: String) -> bool:
	return ch >= "0" and ch <= "9"


func _skip(source: String, index: int, count: int) -> int:
	var cursor := index
	while cursor < count:
		var ch := source.substr(cursor, 1)
		if ch != " " and ch != "\n" and ch != "\r" and ch != "\t":
			return cursor
		cursor += 1
	return cursor
