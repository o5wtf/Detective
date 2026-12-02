class_name CaseHash
extends RefCounted
## SHA-256 канонической записи дела, DATA_MODEL §2.1.
## Совпадает с case_hash в tools/check_case_v2.py.

const TIME_KEYS := ["from", "to", "time", "start", "end"]


static func of(data: Dictionary) -> String:
	var body: Dictionary = data.duplicate(true)
	_defaults(body)
	_normalize(body)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(_canonical(body).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _defaults(data: Dictionary) -> void:
	_fill(data, "language", "ru")
	_fill(data, "world", "")
	_fill(data, "conflicts", [])
	var inv = data.get("investigator")
	if inv is Dictionary:
		_fill(inv, "name", "")
	for ch in data.get("characters", []):
		if ch is Dictionary:
			_character(ch)
	for ev in data.get("evidence", []):
		if ev is Dictionary:
			_fill(ev, "holder_fact", null)
			_fill(ev, "time_marks", [])
	var finale = data.get("finale")
	if finale is Dictionary:
		for key in ["motive_options", "method_options"]:
			for option in (finale as Dictionary).get(key, []):
				if option is Dictionary:
					_fill(option, "correct", false)


static func _character(ch: Dictionary) -> void:
	_fill(ch, "name_forms", {})
	_fill(ch, "relationships", [])
	_fill(ch, "stories", [])
	_fill(ch, "timeline", [])
	_fill(ch, "facts", [])
	_fill(ch, "layers", [])
	_fill(ch, "openness", "ordinary")
	_fill(ch, "closed_topics", [])
	if not (ch.get("temperament") is Dictionary):
		ch["temperament"] = {}
	var temper: Dictionary = ch["temperament"]
	_fill(temper, "composure", "medium")
	_fill(temper, "start", "relaxed")
	_fill(temper, "sore_topics", [])
	_fill(temper, "exposure", "breaks")
	_fill(temper, "signs", {})
	var style = ch.get("speech_style")
	if style is Dictionary:
		_fill(style, "sample_lines", [])
	var voice = ch.get("voice")
	if voice is Dictionary:
		_fill(voice, "tts_voice", "")
		_fill(voice, "filler_lines", [])
	for place in ch.get("timeline", []):
		if not (place is Dictionary):
			continue
		_fill(place, "details", "")
		_fill(place, "notebook_important", true)
		_fill(place, "activities", [])
		for act in (place as Dictionary).get("activities", []):
			if not (act is Dictionary):
				continue
			_fill(act, "details", "")
			_fill(act, "notebook_important", true)
			_fill(act, "events", [])
			for event in (act as Dictionary).get("events", []):
				if event is Dictionary:
					_fill(event, "details", "")
					_fill(event, "notebook_important", true)
	for fact in ch.get("facts", []):
		if fact is Dictionary:
			_fill(fact, "details", "")
			_fill(fact, "notebook_important", true)
	for layer in ch.get("layers", []):
		_layer(layer)


static func _layer(layer) -> void:
	if not (layer is Dictionary):
		return
	var body := layer as Dictionary
	var target = body.get("target")
	if target is Dictionary and ((target as Dictionary).get("type") == "activity" or (target as Dictionary).get("type") == "place"):
		_fill(body, "events_default", "hide")
		_fill(body, "inner_events", [])
	_fill(body, "sub_layers", [])
	var legend = body.get("legend")
	if legend is Dictionary:
		_fill(legend, "details", "")
		_fill(legend, "weak_spots", "")
		for row in body.get("inner_events", []):
			if row is Dictionary and (row as Dictionary).has("text"):
				_fill(row, "details", "")
	for sub in body.get("sub_layers", []):
		_layer(sub)


static func _fill(obj: Dictionary, key: String, value) -> void:
	if not obj.has(key):
		obj[key] = value


static func _normalize(value) -> void:
	if value is Dictionary:
		for key in (value as Dictionary).keys():
			var item = (value as Dictionary)[key]
			if TIME_KEYS.has(str(key)) and typeof(item) == TYPE_STRING:
				(value as Dictionary)[key] = _norm_time(str(item))
			else:
				_normalize(item)
	elif value is Array:
		for item in value:
			_normalize(item)


static func _norm_time(value: String) -> String:
	var rx := RegEx.new()
	rx.compile("^(?:(\\d+) )?(\\d{2}):(\\d{2})$")
	var found := rx.search(value)
	if found == null:
		return value
	var day_text := found.get_string(1)
	var day := 1 if day_text == "" else int(day_text)
	var clock := "%s:%s" % [found.get_string(2), found.get_string(3)]
	if day == 1:
		return clock
	return "%d %s" % [day, clock]


static func _canonical(value) -> String:
	if value == null:
		return "null"
	if typeof(value) == TYPE_BOOL:
		return "true" if value else "false"
	if typeof(value) == TYPE_INT:
		return str(value)
	if typeof(value) == TYPE_FLOAT:
		if is_equal_approx(float(value), floor(float(value))):
			return str(int(value))
		return str(value)
	if typeof(value) == TYPE_STRING:
		return _json_string(str(value))
	if value is Array:
		var parts: PackedStringArray = []
		for item in value:
			parts.append(_canonical(item))
		return "[" + ",".join(parts) + "]"
	if value is Dictionary:
		var keys: Array = (value as Dictionary).keys()
		keys.sort()
		var parts: PackedStringArray = []
		for key in keys:
			parts.append(_json_string(str(key)) + ":" + _canonical((value as Dictionary)[key]))
		return "{" + ",".join(parts) + "}"
	return _json_string(str(value))


static func _json_string(text: String) -> String:
	var out := "\""
	for index in text.length():
		var ch := text[index]
		var code := ch.unicode_at(0)
		if ch == "\"":
			out += "\\\""
		elif ch == "\\":
			out += "\\\\"
		elif ch == "\b":
			out += "\\b"
		elif ch == "\f":
			out += "\\f"
		elif ch == "\n":
			out += "\\n"
		elif ch == "\r":
			out += "\\r"
		elif ch == "\t":
			out += "\\t"
		elif code < 32:
			out += "\\u%04x" % code
		else:
			out += ch
	return out + "\""
