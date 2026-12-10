class_name TestCaseImport
extends RefCounted

const ROOT := "user://imported_cases"
const PREFIX := "trial_"
const MAX_BYTES := 2 * 1024 * 1024


static func import_file(path: String) -> Dictionary:
	if path.is_empty():
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _error("Файл не открывается.")
	if file.get_length() > MAX_BYTES:
		return _error("Файл превышает 2 МБ.")
	var bytes := file.get_buffer(MAX_BYTES + 1)
	file.close()
	if bytes.size() > MAX_BYTES:
		return _error("Файл превышает 2 МБ.")
	var source := bytes.get_string_from_utf8()
	if source.to_utf8_buffer() != bytes:
		return _error("Нужен файл JSON в UTF-8.")
	var parsed := JSON.new()
	if parsed.parse(source) != OK or parsed.data is not Dictionary:
		return _error("Нужен законченный объект JSON.")
	var raw: Dictionary = parsed.data
	if raw.get("schema_version") != 2:
		return _error("Нужен игровой JSON версии 2.")
	var checked := CaseLoader.load_data(raw)
	if not checked.get("ok"):
		return {"ok": false, "errors": checked.errors}

	var id := _fresh_id()
	if id.is_empty():
		return _error("Не удалось выделить имя для тестовой копии.")
	raw["id"] = id
	var target := ROOT.path_join(id + ".json")
	var folder := ProjectSettings.globalize_path(ROOT)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return _error("Не удалось открыть папку тестовых дел.")
	var staging := target + ".tmp"
	var output := FileAccess.open(staging, FileAccess.WRITE)
	if output == null:
		return _error("Не удалось записать тестовую копию.")
	output.store_string(JSON.stringify(raw, "\t", false))
	output.flush()
	var saved := output.get_error() == OK
	output.close()
	if saved and not FileAccess.file_exists(target) and DirAccess.rename_absolute(staging, target) == OK:
		return {"ok": true, "id": id, "path": target}
	DirAccess.remove_absolute(staging)
	return _error("Не удалось сохранить тестовую копию.")


static func list_cases() -> Array:
	var rows: Array = []
	if not DirAccess.dir_exists_absolute(ROOT):
		return rows
	for name in DirAccess.get_files_at(ROOT):
		var id := name.get_basename()
		if name.get_extension() != "json" or not _local_id(id):
			continue
		var path := ROOT.path_join(name)
		var checked := CaseLoader.load_path(path)
		if not checked.get("ok"):
			continue
		var title := str(checked.data.title)
		rows.append({"id": id, "path": path, "title": "Черновик · %s [%s]" % [title, id.substr(PREFIX.length(), 6)],
			"ok": true, "case_hash": checked.case_hash})
	return rows


static func _local_id(id: String) -> bool:
	var suffix := id.trim_prefix(PREFIX)
	return id.begins_with(PREFIX) and suffix.length() == 32 and suffix.is_valid_hex_number()


static func _fresh_id() -> String:
	var crypto := Crypto.new()
	for _attempt in 8:
		var id := PREFIX + crypto.generate_random_bytes(16).hex_encode()
		if not _local_id(id):
			continue
		var path := ROOT.path_join(id + ".json")
		if not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".tmp") \
				and not FileAccess.file_exists(CaseLoader.CASE_DIR.path_join(id + ".json")) \
				and not SaveState.has_save(id):
			return id
	return ""


static func _error(message: String) -> Dictionary:
	return {"ok": false, "errors": [{"where": "Импорт черновика", "what": message}]}
