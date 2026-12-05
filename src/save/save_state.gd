class_name SaveState
extends RefCounted
## Одна партия на дело: user://saves/<case_id>.json и запасная копия .bak.
## Снимки разработчика: user://saves/snapshots/<case_id>_<N>.json.
## В файле нет ключа API. Конверт — DATA_MODEL §5.

const SAVE_VERSION := 6
const DIR := "user://saves"
const SNAP_DIR := "user://saves/snapshots"


static func file_hash(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


static func case_id_from_path(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return str((parsed as Dictionary).get("id", "")).strip_edges()
	return ""


static func exists(case_id: String) -> bool:
	return case_id != "" and FileAccess.file_exists(slot_path(case_id))


static func has_save(case_id: String) -> bool:
	return exists(case_id) or (case_id != "" and FileAccess.file_exists(bak_path(case_id)))


static func slot_path(case_id: String) -> String:
	return "%s/%s.json" % [DIR, _safe(case_id)]


static func bak_path(case_id: String) -> String:
	return slot_path(case_id) + ".bak"


static func snapshot_path(case_id: String, slot: int) -> String:
	return "%s/%s_%d.json" % [SNAP_DIR, _safe(case_id), slot]


static func snapshot_exists(case_id: String, slot: int) -> bool:
	return _slot_ok(slot) and FileAccess.file_exists(snapshot_path(case_id, slot))


static var fail_before_rename: bool = false


static func write_state(case_id: String, case_hash: String, state: Dictionary) -> bool:
	var id := case_id.strip_edges()
	if id == "":
		return false
	var clean: Variant = _without_secrets(state)
	var body: Dictionary = clean if clean is Dictionary else {}
	var envelope := {
		"save_version": SAVE_VERSION,
		"case_id": id,
		"case_hash": case_hash,
		"state": body,
	}
	return _commit(slot_path(id), JSON.stringify(envelope, "\t"))


static func read(case_id: String) -> Dictionary:
	var main := _read_at(slot_path(case_id))
	if main.get("ok") or str(main.get("reason")) == "version":
		main["from_backup"] = false
		return main
	if str(main.get("reason")) != "missing" and str(main.get("reason")) != "corrupt":
		main["from_backup"] = false
		return main
	var backup := _read_at(bak_path(case_id))
	if backup.get("ok") or str(backup.get("reason")) == "version":
		backup["from_backup"] = true
		return backup
	if str(main.get("reason")) == "missing" and str(backup.get("reason")) == "missing":
		return {"ok": false, "reason": "missing", "from_backup": false, "case_id": "", "case_hash": "", "state": {}}
	return {"ok": false, "reason": "corrupt", "from_backup": false, "case_id": "", "case_hash": "", "state": {}}


## Пустая строка — файл подходит к этому делу. Иначе причина для экрана.
static func problem(loaded: Dictionary, case_id: String, case_hash: String) -> String:
	if not loaded.get("ok"):
		var reason := str(loaded.get("reason", "corrupt"))
		if reason == "missing":
			return "missing"
		if reason == "version":
			return "version"
		return "corrupt"
	if str(loaded.get("case_id", "")) != case_id:
		return "case"
	if str(loaded.get("case_hash", "")) != case_hash:
		return "hash"
	return ""


static func save_snapshot(case_id: String, slot: int) -> bool:
	if not _slot_ok(slot) or not exists(case_id):
		return false
	DirAccess.make_dir_recursive_absolute(SNAP_DIR)
	var bytes := FileAccess.get_file_as_bytes(slot_path(case_id))
	var file := FileAccess.open(snapshot_path(case_id, slot), FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return true


static func read_snapshot(case_id: String, slot: int) -> Dictionary:
	if not _slot_ok(slot):
		return {"ok": false, "reason": "missing", "from_backup": false, "case_id": "", "case_hash": "", "state": {}}
	var loaded := _read_at(snapshot_path(case_id, slot))
	loaded["from_backup"] = false
	return loaded


static func spoil(case_id: String, both: bool) -> void:
	_truncate(slot_path(case_id))
	if both:
		_truncate(bak_path(case_id))


static func discard(case_id: String) -> void:
	for path in [slot_path(case_id), bak_path(case_id), slot_path(case_id) + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func _slot_ok(slot: int) -> bool:
	return slot >= 1 and slot <= 3


static func _truncate(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string("обрезано")
	file.close()


static func _commit(dest: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
	var temp := dest + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	var temp_abs := ProjectSettings.globalize_path(temp)
	var dest_abs := ProjectSettings.globalize_path(dest)
	if fail_before_rename:
		DirAccess.remove_absolute(temp_abs)
		return false
	if FileAccess.file_exists(dest):
		var parsed := _read_at(dest)
		if str(parsed.get("reason")) == "corrupt":
			DirAccess.remove_absolute(dest_abs)
		else:
			var bak_abs := dest_abs + ".bak"
			if FileAccess.file_exists(dest + ".bak"):
				DirAccess.remove_absolute(bak_abs)
			if DirAccess.rename_absolute(dest_abs, bak_abs) != OK:
				DirAccess.remove_absolute(temp_abs)
				return false
			if DirAccess.rename_absolute(temp_abs, dest_abs) != OK:
				DirAccess.rename_absolute(bak_abs, dest_abs)
				DirAccess.remove_absolute(temp_abs)
				return false
			return true
	return DirAccess.rename_absolute(temp_abs, dest_abs) == OK


static func _read_at(path: String) -> Dictionary:
	var empty := {"ok": false, "reason": "missing", "from_backup": false, "case_id": "", "case_hash": "", "state": {}}
	if not FileAccess.file_exists(path):
		return empty
	var text := FileAccess.get_file_as_string(path).strip_edges()
	if not text.begins_with("{"):
		empty["reason"] = "corrupt"
		return empty
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or parsed is not Dictionary:
		empty["reason"] = "corrupt"
		return empty
	var body := parsed as Dictionary
	if body.has("format") and not body.has("save_version"):
		empty["reason"] = "version"
		return empty
	if int(body.get("save_version", -1)) != SAVE_VERSION:
		empty["reason"] = "version"
		return empty
	if body.get("state") is not Dictionary:
		empty["reason"] = "corrupt"
		return empty
	return {
		"ok": true,
		"reason": "",
		"from_backup": false,
		"case_id": str(body.get("case_id", "")),
		"case_hash": str(body.get("case_hash", "")),
		"state": body.get("state"),
	}


static func _safe(case_id: String) -> String:
	var out := ""
	for index in case_id.length():
		var ch := case_id[index]
		var ok := (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"
		out += ch if ok else "_"
	if out == "":
		return "case"
	return out


static func without_secrets(value: Variant) -> Variant:
	return _without_secrets(value)


static func _secret_key(name: String) -> bool:
	return name == "api_key" or name == "gemini_api_key" or name == "deepseek_api_key" or name == "groq_api_key" or name == "inworld_api_key" or name == "chirp_key" or name == "private_key" or name == "key" or name == "token" or name == "secret"


static func _without_secrets(value: Variant) -> Variant:
	if value is Dictionary:
		var copy := {}
		for key in value:
			var name := str(key)
			if _secret_key(name):
				continue
			copy[key] = _without_secrets(value[key])
		return copy
	if value is Array:
		var items: Array = []
		for item in value:
			items.append(_without_secrets(item))
		return items
	if value is String:
		return _scrub_secret_text(value)
	return value


static func _scrub_secret_text(text: String) -> String:
	var store := SettingsStore.load_current()
	var cleaned := text
	var secrets := PackedStringArray([store.api_key, store.deepseek_key, store.groq_key, store.inworld_key])
	for secret in secrets:
		var value := str(secret).strip_edges()
		if value.length() >= 8 and cleaned.contains(value):
			cleaned = cleaned.replace(value, "")
	return cleaned
