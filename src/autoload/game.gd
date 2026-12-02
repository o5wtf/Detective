extends Node
## Партия v2: состояние, сохранение, последнее дело. Ход — следующие шаги.
## Сигналы реплики оставлены: озвучка на них подписана и заговорит, когда вернётся ход.

signal agent_replied(agent_id: String, text: String, remark: String)
signal case_opened
signal llm_error(kind: String, message: String)

var case_data = null
var state = null
var speech_style: String = ""
var speech_line: String = ""
var is_busy: bool = false

var case_id := ""
var case_path := ""
var case_title := ""
var case_hash := ""

var _rules: RulesEngine
var _party: Dictionary = {}
var _saved := ""
var _playing := false


func _ready() -> void:
	ErrorLog.install()
	LLMConfig.load_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_if_dirty()


func party_state() -> Dictionary:
	return _party.duplicate(true)


func clear_party() -> void:
	_playing = false
	_party = {}
	_saved = ""
	_rules = null
	case_id = ""
	case_path = ""
	case_title = ""
	case_hash = ""
	state = null


func primary_case() -> Dictionary:
	for item in CaseLoader.list_builtin():
		if item.get("ok"):
			return item
	return {}


func builtin(id: String) -> Dictionary:
	for item in CaseLoader.list_builtin():
		if str(item.get("id", "")) == id:
			return item
	return {}


func inspect(id: String, expected_hash: String) -> Dictionary:
	var loaded := SaveState.read(id)
	var reason := SaveState.problem(loaded, id, expected_hash)
	if reason == "missing":
		return {"status": "new", "reason": "", "from_backup": false}
	if reason != "":
		return {"status": "blocked", "reason": reason, "from_backup": loaded.get("from_backup", false)}
	var solved := _solved(loaded.get("state"))
	return {
		"status": "solved" if solved else "playing",
		"reason": "",
		"from_backup": loaded.get("from_backup", false),
	}


func continue_available() -> bool:
	var id := SettingsStore.last_case_id()
	if id == "":
		return false
	var item := builtin(id)
	if item.is_empty() or not item.get("ok"):
		return false
	var info := inspect(id, str(item.get("case_hash", "")))
	var status := str(info.get("status"))
	return status == "playing" or status == "blocked"


func start_case(path: String) -> bool:
	if not _bind_path(path):
		return false
	_party = _rules.fresh_state()
	if not save_now():
		clear_party()
		return false
	SettingsStore.set_last_case_id(case_id)
	case_opened.emit()
	return true


func open_case(path: String) -> Dictionary:
	if not _bind_path(path):
		return {"ok": false, "reason": "missing"}
	var loaded := SaveState.read(case_id)
	var reason := SaveState.problem(loaded, case_id, case_hash)
	if reason != "":
		clear_party()
		return {"ok": false, "reason": reason}
	_party = _rules.normalize(loaded.get("state"))
	_playing = true
	state = _party
	if loaded.get("from_backup"):
		_rules.append_log(_party, str(_party.get("current_character_id", "")), {
			"kind": "save_backup",
			"text": UiStrings.SAVE_BACKUP_NOTE,
		})
		if not save_now():
			_saved = ""
	else:
		_saved = JSON.stringify(_party)
	SettingsStore.set_last_case_id(case_id)
	case_opened.emit()
	return {"ok": true, "reason": "", "from_backup": loaded.get("from_backup", false)}


func force_load(path: String, snapshot_slot: int = 0) -> bool:
	if not _bind_path(path):
		return false
	var loaded: Dictionary = SaveState.read_snapshot(case_id, snapshot_slot) if snapshot_slot > 0 else SaveState.read(case_id)
	if SaveState.problem(loaded, case_id, case_hash) != "hash":
		clear_party()
		return false
	_party = _rules.reconcile(loaded.get("state"))
	_playing = true
	state = _party
	if not save_now():
		return false
	SettingsStore.set_last_case_id(case_id)
	case_opened.emit()
	return true


func restart_case(id: String) -> void:
	SaveState.discard(id)
	if case_id == id:
		clear_party()


func play_midpoint() -> String:
	var item := primary_case()
	if item.is_empty():
		return UiStrings.SPOIL_NONE
	var id := str(item.get("id", ""))
	var hash := str(item.get("case_hash", ""))
	var rules := RulesEngine.load_path(str(item.get("path", "")))
	if not rules.ok:
		return UiStrings.SPOIL_NONE
	if not SaveState.exists(id):
		if not SaveState.write_state(id, hash, rules.fresh_state()):
			return UiStrings.SAVE_FAILED
	if not _bind_path(str(item.get("path", ""))):
		return UiStrings.SAVE_FAILED
	_party = _rules.normalize(RulesCheck.play_midpoint())
	_playing = true
	state = _party
	if not save_now():
		return UiStrings.SAVE_FAILED
	SettingsStore.set_last_case_id(case_id)
	return UiStrings.MIDPOINT_DONE


func spoil_save(both: bool) -> String:
	var item := primary_case()
	var id := str(item.get("id", ""))
	if id == "" or not SaveState.has_save(id):
		return UiStrings.SPOIL_NONE
	var had_backup := FileAccess.file_exists(SaveState.bak_path(id))
	SaveState.spoil(id, both)
	if both:
		return UiStrings.SPOIL_BOTH_DONE
	if had_backup:
		return UiStrings.SPOIL_DONE
	return UiStrings.SPOIL_NO_BACKUP


func snapshot_ready(slot: int) -> bool:
	var item := primary_case()
	return SaveState.snapshot_exists(str(item.get("id", "")), slot)


func save_snapshot(slot: int) -> String:
	save_if_dirty()
	var item := primary_case()
	var id := str(item.get("id", ""))
	if id == "" or not SaveState.save_snapshot(id, slot):
		return UiStrings.SNAPSHOT_NONE
	return UiStrings.snapshot_saved(slot)


func load_snapshot(slot: int) -> Dictionary:
	var item := primary_case()
	if item.is_empty():
		return {"ok": false, "reason": "missing"}
	if not _bind_path(str(item.get("path", ""))):
		return {"ok": false, "reason": "missing"}
	var loaded := SaveState.read_snapshot(case_id, slot)
	var reason := SaveState.problem(loaded, case_id, case_hash)
	if reason != "":
		clear_party()
		return {"ok": false, "reason": reason}
	_party = _rules.normalize(loaded.get("state"))
	_playing = true
	state = _party
	if not save_now():
		return {"ok": false, "reason": "corrupt"}
	SettingsStore.set_last_case_id(case_id)
	return {"ok": true, "reason": ""}


func remember_line(text: String) -> void:
	if not _playing or _rules == null:
		return
	_rules.append_log(_party, str(_party.get("current_character_id", "")), {
		"kind": "notice",
		"text": text,
	})
	state = _party


func save_if_dirty() -> void:
	if _playing and JSON.stringify(_party) != _saved:
		save_now()


func save_now() -> bool:
	if case_id == "" or _party.is_empty():
		return false
	if not SaveState.write_state(case_id, case_hash, _party):
		return false
	_saved = JSON.stringify(_party)
	_playing = true
	state = _party
	return true


func _bind_path(path: String) -> bool:
	var loaded := CaseLoader.load_path(path)
	if not loaded.get("ok"):
		return false
	var data: Dictionary = loaded.get("data", {})
	case_path = path
	case_id = str(data.get("id", ""))
	case_title = str(data.get("title", case_id))
	case_hash = str(loaded.get("case_hash", ""))
	case_data = data
	_rules = RulesEngine.load_path(path)
	return _rules.ok and case_id != ""


func _solved(raw) -> bool:
	if raw is not Dictionary:
		return false
	var flags = (raw as Dictionary).get("accusation", {})
	if flags is not Dictionary:
		return false
	var body := flags as Dictionary
	return body.get("killer_found") == true and body.get("motive_found") == true and body.get("method_found") == true
