extends RefCounted
## Рабочая копия JSON v2. Заметки живут только в авторской обёртке.

var raw: Dictionary = {}
var notes: Dictionary = {}


func load_file(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 4 * 1024 * 1024:
		return false
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK or parser.data is not Dictionary:
		return false
	var source: Dictionary = parser.data
	if source.get("author_version") == 1 and source.get("case") is Dictionary and source.get("notes") is Dictionary:
		raw = source.case
		notes = source.notes
	elif source.get("schema_version") == 2:
		raw = source
		notes = {}
	else:
		return false
	return true


func make_copy() -> void:
	raw["id"] = "pilot_" + Crypto.new().generate_random_bytes(8).hex_encode()
	raw["title"] = str(raw.get("title", "")) + " (копия)"


func check() -> Dictionary:
	var validation := CaseLoader.load_data(raw)
	if validation.get("ok"):
		validation["play"] = RulesEngine.new(raw).playable()
	return validation


func save_author(path: String) -> bool:
	return not raw.is_empty() and path.ends_with(".author.json") and _write(path,
		{"author_version": 1, "case": raw, "notes": notes})


func export_game(path: String) -> bool:
	var id := str(raw.get("id", ""))
	var name := id + ".json"
	if id.is_empty() or FileAccess.file_exists(CaseLoader.CASE_DIR.path_join(name)) or path.get_file() != name:
		return false
	if FileAccess.file_exists(path) or not check().get("ok"):
		return false
	var data := JSON.stringify(raw, "\t", false).to_utf8_buffer()
	return data.size() + 1 <= TestCaseImport.MAX_BYTES and _write_text(path, data.get_string_from_utf8())


func cards() -> Array:
	var result: Array = []
	for person in rows(raw.get("characters")):
		if person is Dictionary:
			var name := str(person.get("name", "?"))
			for fact in rows(person.get("facts")):
				_card(result, name, fact, false)
			_timeline(result, name, person.get("timeline"))
			_layers(result, name, person.get("layers"))
	return result


func _timeline(result: Array, name: String, entries: Variant) -> void:
	for entry in rows(entries):
		if entry is Dictionary:
			_card(result, name, entry, false)
			_timeline(result, name, entry.get("activities"))
			_timeline(result, name, entry.get("events"))


func _layers(result: Array, name: String, entries: Variant) -> void:
	for entry in rows(entries):
		if entry is Dictionary:
			_card(result, name, entry, true)
			_layers(result, name, entry.get("sub_layers"))


func _card(result: Array, name: String, row: Variant, layer: bool) -> void:
	if row is Dictionary:
		result.append({"person": name, "id": str(row.get("id", "?")), "layer": layer, "row": row})


func rows(value: Variant) -> Array:
	return value if value is Array else []


func _write(path: String, data: Dictionary) -> bool:
	return _write_text(path, JSON.stringify(data, "\t", false))


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text + "\n")
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok
