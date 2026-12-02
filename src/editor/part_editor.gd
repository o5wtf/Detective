class_name PartEditor
extends RefCounted
## Части показаний для автора дела. Черновик пишется в user://, готовое дело не затирается.


const DRAFT_DIR := "user://editor_drafts"


static func statements_of(data: Dictionary) -> Array:
	var found: Array = []
	for character in _rows(data.get("characters")):
		if not (character is Dictionary):
			continue
		_walk_character(character, found)
	return found


static func add_part(data: Dictionary, statement_id: String, part_id: String, name: String, part_type: String, value: String) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	var pid := part_id.strip_edges()
	if pid == "":
		return "нужен идентификатор части"
	var parts := _parts_of(host)
	for row in parts:
		if row is Dictionary and str((row as Dictionary).get("id", "")) == pid:
			return "такая часть уже есть"
	parts.append({
		"id": pid,
		"name": name.strip_edges() if name.strip_edges() != "" else pid,
		"type": part_type.strip_edges() if part_type.strip_edges() != "" else "text",
		"value": value.strip_edges(),
	})
	host["parts"] = parts
	return ""


static func rename_part(data: Dictionary, statement_id: String, part_id: String, name: String) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	for row in _parts_of(host):
		if row is Dictionary and str((row as Dictionary).get("id", "")) == part_id:
			(row as Dictionary)["name"] = name.strip_edges()
			return ""
	return "нет такой части"


static func remove_part(data: Dictionary, statement_id: String, part_id: String) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	var parts := _parts_of(host)
	var kept: Array = []
	var found := false
	for row in parts:
		if row is Dictionary and str((row as Dictionary).get("id", "")) == part_id:
			found = true
			continue
		kept.append(row)
	if not found:
		return "нет такой части"
	host["parts"] = kept
	_drop_needed(data, statement_id, part_id)
	return ""


static func set_lock_parts(data: Dictionary, layer_id: String, statement_id: String, parts: Array, exact_time: bool) -> String:
	var layer = _layer(data, layer_id)
	if layer == null:
		return "нет такого слоя"
	var lock = layer.get("lock")
	if lock is not Array:
		return "у слоя нет замка"
	var touched := false
	for way in lock:
		if way is not Array:
			continue
		for cond in way:
			if cond is Dictionary and str((cond as Dictionary).get("statement", "")) == statement_id:
				(cond as Dictionary)["parts"] = parts.duplicate()
				(cond as Dictionary)["exact_time"] = exact_time
				touched = true
	if not touched:
		return "в замке нет этого показания"
	return ""


static func set_reveal_note(data: Dictionary, layer_id: String, text: String) -> String:
	var layer = _layer(data, layer_id)
	if layer == null:
		return "нет такого слоя"
	var note := text.strip_edges()
	if note == "":
		return "пустая пометка"
	layer["reveal_note"] = note
	return ""


static func set_conflict_parts(data: Dictionary, conflict_id: String, letter: String, parts: Array, exact_time: bool) -> String:
	if letter != "a" and letter != "b":
		return "сторона должна быть a или b"
	for row in _rows(data.get("conflicts")):
		if row is Dictionary and str((row as Dictionary).get("id", "")) == conflict_id:
			(row as Dictionary)["%s_parts" % letter] = parts.duplicate()
			(row as Dictionary)["%s_exact_time" % letter] = exact_time
			return ""
	return "нет такого конфликта"


static func split_local(text: String) -> Dictionary:
	var source := text.strip_edges()
	var parts: Array = []
	var core := source
	var clock := RegEx.new()
	clock.compile("\\d{1,2}:\\d{2}")
	var hit := clock.search(source)
	if hit != null:
		parts.append({"id": "time", "name": "время", "type": "time", "value": hit.get_string()})
		core = core.replace(hit.get_string(), "")
	for pair in [["гроссбух", "item", "предмет"], ["пальто", "item", "предмет"], ["катушк", "item", "предмет"], ["лестниц", "place", "место"], ["причал", "place", "место"]]:
		if source.to_lower().contains(str(pair[0])):
			parts.append({"id": str(pair[1]), "name": str(pair[2]), "type": str(pair[1]), "value": str(pair[0])})
	if source.to_lower().contains("видел") or source.to_lower().contains("видела"):
		parts.append({"id": "source", "name": "источник", "type": "source", "value": "видел сам"})
	elif source.to_lower().contains("слышал") or source.to_lower().contains("слышала"):
		parts.append({"id": "source", "name": "источник", "type": "source", "value": "слышал"})
	elif source.to_lower().contains("чуж"):
		parts.append({"id": "source", "name": "источник", "type": "source", "value": "с чужих слов"})
	core = _spaces(core)
	if core == "":
		core = source
	return {"core": core, "parts": parts}


static func assistant_request(text: String, model: String) -> Dictionary:
	return {
		"system": "Разбей показание на ядро и части. Ядро — кто что сделал, одна мысль. Части — время, место, предмет, источник или другое, что автор сможет поправить. Ответ — один JSON.",
		"user": text.strip_edges(),
		"schema": {
			"type": "object",
			"properties": {
				"core": {"type": "string"},
				"parts": {
					"type": "array",
					"items": {
						"type": "object",
						"properties": {
							"id": {"type": "string"},
							"name": {"type": "string"},
							"type": {"type": "string"},
							"value": {"type": "string"},
						},
						"required": ["id", "name", "type", "value"],
					},
				},
			},
			"required": ["core", "parts"],
		},
		"model": model,
		"model_role": "check",
		"timeout_s": 20.0,
		"no_transport_retry": true,
		"temperature": 0.2,
		"max_output_tokens": 1024,
	}


static func apply_split(data: Dictionary, statement_id: String, draft: Dictionary) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	var core := str(draft.get("core", "")).strip_edges()
	if core == "":
		return "пустое ядро"
	if host.has("text"):
		host["text"] = core
	elif host.has("place") and not host.has("activities"):
		host["place"] = core
	else:
		var legend = host.get("legend")
		if legend is Dictionary:
			(legend as Dictionary)["text"] = core
		else:
			return "некуда записать ядро"
	var parts: Array = []
	for row in _rows(draft.get("parts")):
		if not (row is Dictionary):
			continue
		var part := row as Dictionary
		var pid := str(part.get("id", "")).strip_edges()
		if pid == "":
			continue
		parts.append({
			"id": pid,
			"name": str(part.get("name", pid)).strip_edges(),
			"type": str(part.get("type", "text")).strip_edges(),
			"value": str(part.get("value", "")).strip_edges(),
		})
	var target: Dictionary = host
	var legend_body = host.get("legend")
	if legend_body is Dictionary and str(host.get("id", "")) == statement_id:
		target = legend_body
	target["parts"] = parts
	return ""


static func save_draft(case_id: String, data: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(DRAFT_DIR)
	var path := "%s/%s.json" % [DRAFT_DIR, case_id if case_id != "" else "draft"]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	return path


static func _walk_character(character: Dictionary, found: Array) -> void:
	for place in _rows(character.get("timeline")):
		if place is Dictionary:
			_add_row(found, place, "place")
			for act in _rows(place.get("activities")):
				if act is not Dictionary:
					continue
				_add_row(found, act, "text")
				for event in _rows(act.get("events")):
					if event is Dictionary:
						_add_row(found, event, "text")
	for fact in _rows(character.get("facts")):
		if fact is Dictionary:
			_add_row(found, fact, "text")
	_walk_layers(character.get("layers"), found)


static func _walk_layers(rows, found: Array) -> void:
	for layer in _rows(rows):
		if layer is not Dictionary:
			continue
		var legend = layer.get("legend")
		if legend is Dictionary and str((legend as Dictionary).get("text", "")).strip_edges() != "":
			found.append({
				"id": str(layer.get("id", "")),
				"text": str((legend as Dictionary).get("text", "")),
				"parts": _parts_of(legend).duplicate(true),
			})
		_walk_layers(layer.get("sub_layers"), found)


static func _add_row(found: Array, body: Dictionary, field: String) -> void:
	var text := str(body.get(field, "")).strip_edges()
	if text == "" or str(body.get("id", "")) == "":
		return
	found.append({"id": str(body.get("id", "")), "text": text, "parts": _parts_of(body).duplicate(true)})


static func _host(data: Dictionary, statement_id: String):
	for character in _rows(data.get("characters")):
		if not (character is Dictionary):
			continue
		var found = _find(character, statement_id)
		if found != null:
			return found
	return null


static func _find(character: Dictionary, statement_id: String):
	for place in _rows(character.get("timeline")):
		if place is not Dictionary:
			continue
		if str(place.get("id", "")) == statement_id:
			return place
		for act in _rows(place.get("activities")):
			if act is not Dictionary:
				continue
			if str(act.get("id", "")) == statement_id:
				return act
			for event in _rows(act.get("events")):
				if event is Dictionary and str(event.get("id", "")) == statement_id:
					return event
	for fact in _rows(character.get("facts")):
		if fact is Dictionary and str(fact.get("id", "")) == statement_id:
			return fact
	return _find_layer(character.get("layers"), statement_id)


static func _find_layer(rows, statement_id: String):
	for layer in _rows(rows):
		if layer is not Dictionary:
			continue
		if str(layer.get("id", "")) == statement_id:
			return layer
		var nested = _find_layer(layer.get("sub_layers"), statement_id)
		if nested != null:
			return nested
	return null


static func _layer(data: Dictionary, layer_id: String):
	for character in _rows(data.get("characters")):
		if character is Dictionary:
			var found = _find_layer(character.get("layers"), layer_id)
			if found != null:
				return found
	return null


static func _drop_needed(data: Dictionary, statement_id: String, part_id: String) -> void:
	for character in _rows(data.get("characters")):
		if character is Dictionary:
			_drop_in_layers(character.get("layers"), statement_id, part_id)
	for row in _rows(data.get("conflicts")):
		if not (row is Dictionary):
			continue
		for letter in ["a", "b"]:
			if str((row as Dictionary).get(letter, "")) != statement_id:
				continue
			var key := "%s_parts" % letter
			var parts = (row as Dictionary).get(key, [])
			if parts is Array:
				(row as Dictionary)[key] = _without(parts, part_id)


static func _drop_in_layers(rows, statement_id: String, part_id: String) -> void:
	for layer in _rows(rows):
		if layer is not Dictionary:
			continue
		var lock = layer.get("lock")
		if lock is Array:
			for way in lock:
				if way is not Array:
					continue
				for cond in way:
					if cond is Dictionary and str((cond as Dictionary).get("statement", "")) == statement_id:
						var parts = (cond as Dictionary).get("parts", [])
						if parts is Array:
							(cond as Dictionary)["parts"] = _without(parts, part_id)
		_drop_in_layers(layer.get("sub_layers"), statement_id, part_id)


static func _without(parts: Array, part_id: String) -> Array:
	var kept: Array = []
	for item in parts:
		if str(item) != part_id:
			kept.append(item)
	return kept


static func _parts_of(body) -> Array:
	if body is Dictionary and (body as Dictionary).get("parts") is Array:
		return (body as Dictionary).get("parts")
	return []


static func _rows(value) -> Array:
	return value if value is Array else []


static func _spaces(text: String) -> String:
	var out := ""
	var spaced := false
	for index in text.length():
		var ch := text.substr(index, 1)
		if ch == " " or ch == "," or ch == "\n":
			if not spaced and out != "":
				out += " "
			spaced = true
		else:
			spaced = false
			out += ch
	return out.strip_edges()
