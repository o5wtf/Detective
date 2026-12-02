class_name CaseLoader
extends RefCounted
## Чтение дел v2 из res://cases. Файл без schema_version — дело первой версии, его пропускаем.

const CASE_DIR := "res://cases"
const UNREADABLE := {"code": "unreadable", "where": "Дело", "what": "Файл не читается"}


static func load_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail([UNREADABLE])
	return load_text(FileAccess.get_file_as_string(path), path.get_file().get_basename())


static func load_text(text: String, file_id: String = "") -> Dictionary:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return _fail([UNREADABLE])
	return load_data(parsed, file_id)


static func load_data(data: Dictionary, file_id: String = "") -> Dictionary:
	var rules := CaseRules.new()
	var issues := rules.check(data, file_id)
	if rules.skipped:
		return {"ok": false, "skipped": true, "errors": [], "statements": {}, "case_hash": "", "data": data}
	if not issues.is_empty():
		return {"ok": false, "skipped": false, "errors": issues, "statements": {}, "case_hash": "", "data": data}
	return {
		"ok": true,
		"skipped": false,
		"errors": [],
		"statements": _statements(rules, data),
		"case_hash": CaseHash.of(data),
		"data": data,
	}


static func list_builtin() -> Array:
	var names := DirAccess.get_files_at(CASE_DIR)
	names.sort()
	var found: Array = []
	for name in names:
		if not str(name).ends_with(".json"):
			continue
		var path := "%s/%s" % [CASE_DIR, name]
		var loaded := load_path(path)
		if loaded.get("skipped", false):
			continue
		var body: Dictionary = loaded.get("data", {})
		var title := str(name)
		if typeof(body.get("title")) == TYPE_STRING and str(body.get("title")).strip_edges() != "":
			title = str(body.get("title")).strip_edges()
		found.append({
			"path": path,
			"id": str(body.get("id", path.get_file().get_basename())),
			"title": title,
			"ok": bool(loaded.get("ok", false)),
			"errors": loaded.get("errors", []),
			"case_hash": str(loaded.get("case_hash", "")),
		})
	return found


static func _fail(errors: Array) -> Dictionary:
	return {"ok": false, "skipped": false, "errors": errors, "statements": {}, "case_hash": "", "data": {}}


static func _statements(rules: CaseRules, data: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.statements.keys():
		var raw: Dictionary = rules.statements[id]
		var row := {
			"character_id": str(raw.get("char", "")),
			"kind": str(raw.get("kind", "")),
			"from_min": raw.get("from"),
			"to_min": raw.get("to"),
			"text": str(raw.get("text", "")),
			"notebook": raw.get("notebook", true) == true,
			"layer_id": "",
			"source": "truth",
			"place": "",
		}
		if raw.get("substitution", false):
			row["source"] = "substitution"
			row["kind"] = "event"
			row["layer_id"] = str(id).split("/")[0]
			row["notebook"] = true
		elif raw.get("layer", false):
			row["source"] = "legend"
			row["layer_id"] = str(id)
			row["notebook"] = true
			var stored: Dictionary = rules.layers.get(id, {})
			var body: Dictionary = stored.get("L", {})
			var target: Dictionary = body.get("target", {}) if body.get("target") is Dictionary else {}
			var kind := str(target.get("type", ""))
			var ids: Array = target.get("ids", []) if target.get("ids") is Array else []
			row["kind"] = kind
			if kind == "fact" or ids.is_empty() or not rules.elem.has(ids[0]):
				row["from_min"] = null
				row["to_min"] = null
			else:
				var first: Dictionary = rules.elem[ids[0]]
				var last: Dictionary = rules.elem[ids[ids.size() - 1]]
				row["from_min"] = first.get("f")
				row["to_min"] = first.get("f") if kind == "event" else last.get("t")
			if kind == "place" and body.get("legend") is Dictionary:
				row["place"] = str((body.get("legend") as Dictionary).get("place", ""))
		out[id] = row
	var forced := _referenced(data)
	for id in out.keys():
		var row: Dictionary = out[id]
		if row.get("source") != "truth" or forced.has(id):
			row["notebook"] = true
	return out


static func _referenced(data: Dictionary) -> Dictionary:
	var refs := {}
	for ch in data.get("characters", []):
		if ch is Dictionary:
			_refs_in_layers((ch as Dictionary).get("layers", []), refs)
	for row in data.get("conflicts", []):
		if row is Dictionary:
			refs[(row as Dictionary).get("a")] = true
			refs[(row as Dictionary).get("b")] = true
	return refs


static func _refs_in_layers(rows, refs: Dictionary) -> void:
	if not (rows is Array):
		return
	for layer in rows:
		if not (layer is Dictionary):
			continue
		var body := layer as Dictionary
		var lock = body.get("lock")
		if lock is Array:
			for way in lock:
				if not (way is Array):
					continue
				for cond in way:
					if cond is Dictionary and (cond as Dictionary).has("statement"):
						refs[(cond as Dictionary).get("statement")] = true
		_refs_in_layers(body.get("sub_layers", []), refs)
