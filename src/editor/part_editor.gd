class_name PartEditor
extends RefCounted
## Фраза и время показания для автора дела. Черновик пишется в user://, готовое дело не затирается.


const DRAFT_DIR := "user://editor_drafts"


static func statements_of(data: Dictionary) -> Array:
	var found: Array = []
	for character in _rows(data.get("characters")):
		if not (character is Dictionary):
			continue
		_walk_character(character, found)
	return found


static func set_phrase(data: Dictionary, statement_id: String, text: String) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	var phrase := text.strip_edges()
	if phrase == "":
		return "пустая фраза"
	var legend = host.get("legend")
	if legend is Dictionary and str(host.get("id", "")) == statement_id:
		(legend as Dictionary)["text"] = phrase
		return ""
	if host.has("text") or host.has("events") or host.has("activities") or host.has("time"):
		host["text"] = phrase
		return ""
	if host.has("place"):
		host["text"] = phrase
		return ""
	return "некуда записать фразу"


static func set_time(data: Dictionary, statement_id: String, start: String, finish: String) -> String:
	var host = _host(data, statement_id)
	if host == null:
		return "нет такого показания"
	var left := start.strip_edges()
	var right := finish.strip_edges()
	var legend = host.get("legend")
	if legend is Dictionary and str(host.get("id", "")) == statement_id:
		if left == "" and right == "":
			(legend as Dictionary).erase("from")
			(legend as Dictionary).erase("to")
			return ""
		if left == "" or right == "":
			return "у легенды нужны и начало, и конец"
		(legend as Dictionary)["from"] = left
		(legend as Dictionary)["to"] = right
		return ""
	if host.has("time") and not host.has("from"):
		if left == "":
			return "у события нужен момент"
		host["time"] = left
		return ""
	if host.has("from") and host.has("to"):
		if left == "" or right == "":
			return "нужны начало и конец"
		host["from"] = left
		host["to"] = right
		return ""
	host.erase("time")
	host.erase("from")
	host.erase("to")
	if left == "" and right == "":
		return ""
	if right == "" or left == right:
		host["time"] = left if left != "" else right
		return ""
	if left == "":
		return "у промежутка нужны и начало, и конец"
	host["from"] = left
	host["to"] = right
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
		if place is not Dictionary:
			continue
		_add_row(found, place, "text")
		for event in _rows(place.get("events")):
			if event is Dictionary:
				_add_row(found, event, "text")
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
				"from": str((legend as Dictionary).get("from", "")),
				"to": str((legend as Dictionary).get("to", "")),
			})
		_walk_layers(layer.get("sub_layers"), found)


static func _add_row(found: Array, body: Dictionary, field: String) -> void:
	var text := str(body.get(field, "")).strip_edges()
	if text == "" and field == "text":
		text = str(body.get("place", "")).strip_edges()
	if text == "" or str(body.get("id", "")) == "":
		return
	found.append({
		"id": str(body.get("id", "")),
		"text": text,
		"from": str(body.get("from", body.get("time", ""))),
		"to": str(body.get("to", "")),
	})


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
		for event in _rows(place.get("events")):
			if event is Dictionary and str(event.get("id", "")) == statement_id:
				return event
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


static func _rows(value) -> Array:
	return value if value is Array else []
