extends Node
## Партия v2: состояние, сохранение, последнее дело. Ход — следующие шаги.
## Сигналы реплики оставлены: озвучка на них подписана и заговорит, когда вернётся ход.

signal agent_replied(agent_id: String, text: String, remark: String)
signal case_opened
signal llm_error(kind: String, message: String)
signal turn_settled

var case_data = null
var state = null
var speech_style: String = ""
var speech_line: String = ""
var is_busy: bool = false
var pending: Dictionary = {}

var case_id := ""
var case_path := ""
var case_title := ""
var case_hash := ""

var _rules: RulesEngine
var _party: Dictionary = {}
var _saved := ""
var _playing := false
var _turn_token := 0
var _session: TurnSession
var _fold_epoch := 0
var _fold_busy := false
var _fold_pending: Dictionary = {}
var _summary_client: GeminiClient


func _ready() -> void:
	ErrorLog.install()
	LLMConfig.load_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_if_dirty()


func party_state() -> Dictionary:
	return _party.duplicate(true)


func clear_party() -> void:
	_retire_fold()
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
	_retire_fold()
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
	_retire_fold()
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
	_retire_fold()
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
	_retire_fold()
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
	_retire_fold()
	_party = _rules.normalize(loaded.get("state"))
	_playing = true
	state = _party
	if not save_now():
		return {"ok": false, "reason": "corrupt"}
	SettingsStore.set_last_case_id(case_id)
	return {"ok": true, "reason": ""}


## Заглушка остаётся только в режиме разработчика.
const ACTOR_READY := true


func uses_stub() -> bool:
	return not ACTOR_READY or SettingsStore.load_current().developer


func last_turn_line() -> String:
	return TurnLog.last_ready_line()


func tension_line() -> String:
	if not _playing or _rules == null:
		return ""
	var id := current_character_id()
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(id, {}) if characters.get(id) is Dictionary else {}
	if card.is_empty():
		return ""
	return Tension.developer_line(card, id)


func cancel_turn() -> void:
	if not is_busy:
		return
	_turn_token += 1
	var published := _session != null and _session.published
	if _session != null:
		_session.halt()
	if published:
		pending = {}
	else:
		var restore := str(pending.get("restore", ""))
		pending = {"restore": restore} if restore != "" else {}
	is_busy = false
	_session = null
	_flush_fold()
	if published:
		_fold_memory(current_character_id())
	turn_settled.emit()


func current_character_id() -> String:
	return str(_party.get("current_character_id", ""))


func people() -> Array:
	var rows: Array = []
	if not (case_data is Dictionary):
		return rows
	var current := current_character_id()
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	for raw in (case_data as Dictionary).get("characters", []):
		if not (raw is Dictionary):
			continue
		var body: Dictionary = raw
		var id := str(body.get("id", ""))
		var card: Dictionary = characters.get(id, {}) if characters.get(id) is Dictionary else {}
		var emotion := str(card.get("emotion", body.get("starting_emotion", "neutral")))
		rows.append({
			"id": id,
			"name": str(body.get("name", id)),
			"role": str(body.get("role", "")),
			"gender": str(body.get("gender", "male")),
			"appearance": str(body.get("appearance", "")),
			"behavior": str(body.get("behavior", "")),
			"emotion": emotion,
			"current": id == current,
		})
	return rows


func log_lines(character_id: String = "") -> Array:
	var id := character_id if character_id != "" else current_character_id()
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(id, {}) if characters.get(id) is Dictionary else {}
	var log = card.get("log", [])
	return (log as Array).duplicate(true) if log is Array else []


func ensure_greeting() -> void:
	if not _playing or _rules == null:
		return
	var id := current_character_id()
	if _greeted(id):
		return
	_greet(id)
	save_now()


func select_character(character_id: String) -> bool:
	if not _playing or is_busy or _rules == null:
		return false
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	if not characters.has(character_id):
		return false
	if current_character_id() == character_id:
		return true
	_clear_notebook_badges()
	if _greeted(character_id):
		var card: Dictionary = characters[character_id]
		card["returned"] = true
		characters[character_id] = card
		_party["characters"] = characters
	else:
		_greet(character_id)
	_party["current_character_id"] = character_id
	return save_now()


func submit_line(text: String) -> bool:
	return apply_turn({}, text)


func present_evidence(evidence_id: String, player_text: String = "") -> bool:
	return apply_turn({"show": [evidence_id]}, player_text)


func apply_turn(action: Dictionary, player_text: String = "") -> bool:
	var trimmed := player_text.strip_edges()
	var empty_action := action.is_empty()
	if not _playing or is_busy or _rules == null:
		return false
	if empty_action and trimmed == "":
		return false
	if uses_stub():
		return _apply_stub(action, trimmed)
	if not _has_actor_key():
		pending = {
			"notice": UiStrings.NEED_KEY_SETTINGS,
			"retry": false,
			"settings": true,
			"restore": trimmed,
			"action": action.duplicate(true),
			"typing": false,
		}
		turn_settled.emit()
		return true
	_turn_token += 1
	var token := _turn_token
	_session = TurnSession.new()
	is_busy = true
	pending = {
		"player": trimmed,
		"typing": true,
		"action": action.duplicate(true),
		"restore": trimmed,
		"notice": "",
		"retry": false,
		"settings": false,
	}
	_live(token, action.duplicate(true), trimmed)
	return true


func _has_actor_key() -> bool:
	var config := LLMConfig.load_settings()
	if config.provider == "mock":
		return true
	return config.api_key.strip_edges() != ""


func _apply_stub(action: Dictionary, trimmed: String) -> bool:
	_clear_notebook_badges()
	var id := current_character_id()
	is_busy = true
	pending = {}
	if trimmed != "":
		_rules.append_log(_party, id, {"kind": "player", "text": trimmed})
		_touch_character(id)
		TurnSession.remember(_party, id, "player", trimmed)
	var turn := _rules.apply(_party, id, action)
	_party = turn.get("state")
	TurnSession.note_memory(_party, id, action, turn)
	for row in turn.get("feed", []):
		if row is Dictionary:
			_rules.append_log(_party, id, row)
	var phase := Tension.opening(_rules, case_data if case_data is Dictionary else {}, _party, id, action, turn)
	var prompt := trimmed if trimmed != "" else _present_prompt(turn)
	var reply := _stub_line(prompt)
	if reply != "":
		_rules.append_log(_party, id, {"kind": "reply", "text": reply, "remark": ""})
		TurnSession.remember(_party, id, "character", reply)
	TurnSession.commit_shown(_party, id, _emotion_of(id), str(phase.get("prompt_step", "")))
	Tension.closing(case_data if case_data is Dictionary else {}, _party, id, {"marks_ok": false}, trimmed, phase, {}, [])
	_stub_record_voiced(id)
	is_busy = false
	state = _party
	return save_now()


func _live(token: int, action: Dictionary, trimmed: String) -> void:
	var id := current_character_id()
	var turn := _rules.apply(_party, id, action)
	var draft: Dictionary = turn.get("state")
	TurnSession.note_memory(draft, id, action, turn)
	var data: Dictionary = case_data if case_data is Dictionary else {}
	var box := {"logged": false}
	_session.on_reply = func(partial: Dictionary) -> void:
		if box["logged"] or token != _turn_token:
			return
		_write_turn(draft, id, trimmed, turn, partial)
		box["logged"] = true
		pending["typing"] = false
		_party = draft
		state = _party
		turn_settled.emit()
	var result: Dictionary = await _session.play(LLM.client, _rules, data, draft, id, action, trimmed, turn)
	if token != _turn_token:
		if box["logged"]:
			save_now()
		return
	_session = null
	if not result.get("ok", false):
		if box["logged"]:
			is_busy = false
			pending = {}
			state = _party
			save_now()
			_flush_fold()
			_fold_memory(id)
			turn_settled.emit()
			return
		if result.get("cancelled", false):
			is_busy = false
			pending = {}
			return
		pending = {
			"notice": str(result.get("notice", UiStrings.NO_ANSWER)),
			"retry": result.get("retry", false) == true,
			"settings": result.get("settings", false) == true,
			"restore": trimmed,
			"action": action,
			"typing": false,
		}
		is_busy = false
		_flush_fold()
		turn_settled.emit()
		return
	if box["logged"]:
		_patch_reply(draft, id, result)
	else:
		_write_turn(draft, id, trimmed, turn, result)
		if bool(result.get("tail_lost", false)):
			_rules.append_log(draft, id, {"kind": "tail", "text": UiStrings.TAIL_LOST})
	_apply_actor_marks(draft, id, result)
	_party = draft
	is_busy = false
	pending = {}
	state = _party
	save_now()
	_flush_fold()
	_fold_memory(id)
	turn_settled.emit()


## Сжатие идёт само и не ждёт ход. Пока одно не закончилось, второе не стартует.
func _fold_memory(character_id: String) -> void:
	if _fold_busy or uses_stub() or not _playing or _rules == null or character_id == "":
		return
	if not MemoryFold.due(_party, character_id):
		return
	var model := LLMConfig.load_settings().summary_model
	var data: Dictionary = case_data if case_data is Dictionary else {}
	var snapshot := MemoryFold.waiting(_party, character_id)
	var request := MemoryFold.request(data, _rules, _party, character_id, model, snapshot)
	_fold_busy = true
	_run_fold(_fold_epoch, case_id, character_id, snapshot, request, model)


func _run_fold(epoch: int, case_now: String, character_id: String, snapshot: Array, request: Dictionary, model: String) -> void:
	var client := _fold_client()
	if client == null:
		_fold_busy = false
		return
	var result: Dictionary = await client.generate(request)
	if not _fold_same(epoch, case_now):
		_fold_busy = false
		return
	var summary := MemoryFold.read_summary(result)
	if summary == "":
		_fold_busy = false
		return
	if MemoryFold.too_long(summary):
		var shorter: Dictionary = await client.generate(MemoryFold.shorten_request(summary, model))
		if not _fold_same(epoch, case_now):
			_fold_busy = false
			return
		var compact := MemoryFold.read_summary(shorter)
		if compact != "":
			summary = compact
	_fold_pending = {
		"epoch": epoch,
		"case_id": case_now,
		"character_id": character_id,
		"snapshot": snapshot,
		"summary": summary,
	}
	_flush_fold()


func _flush_fold() -> void:
	if _fold_pending.is_empty() or is_busy:
		return
	var pending := _fold_pending.duplicate(true)
	_fold_pending = {}
	if not _fold_same(int(pending.get("epoch", -1)), str(pending.get("case_id", ""))) or not _playing:
		_fold_busy = false
		return
	var rows: Array = pending.get("snapshot", []) if pending.get("snapshot") is Array else []
	MemoryFold.land(_party, str(pending.get("character_id", "")), rows, str(pending.get("summary", "")))
	state = _party
	save_now()
	_fold_busy = false


func _fold_same(epoch: int, case_now: String) -> bool:
	return epoch == _fold_epoch and case_now == case_id


func _retire_fold() -> void:
	_fold_epoch += 1
	_fold_pending = {}


## Отдельный клиент, чтобы сжатие не занимало очередь хода.
func _fold_client() -> LLMClient:
	var main := LLM.client
	if main == null:
		return null
	if main is GeminiClient:
		return _summary_gemini()
	return main


func _summary_gemini() -> GeminiClient:
	if _summary_client == null or not is_instance_valid(_summary_client):
		_summary_client = GeminiClient.new()
		_summary_client.apply_config(LLMConfig.load_settings())
		add_child(_summary_client)
	else:
		_summary_client.apply_config(LLMConfig.load_settings())
	return _summary_client


func _write_turn(draft: Dictionary, id: String, trimmed: String, turn: Dictionary, result: Dictionary) -> void:
	_clear_badges_of(draft, "notebook")
	if trimmed != "":
		_rules.append_log(draft, id, {"kind": "player", "text": trimmed})
		TurnSession.remember(draft, id, "player", trimmed)
	for row in turn.get("feed", []):
		if row is Dictionary:
			_rules.append_log(draft, id, row)
	var reply := str(result.get("reply", "")).strip_edges()
	var remark := ReplyCheck.shown_remark(str(result.get("remark", "")))
	if reply != "":
		_rules.append_log(draft, id, {"kind": "reply", "text": reply, "remark": remark})
		TurnSession.remember(draft, id, "character", reply)
	var step := str(result.get("prompt_step", ""))
	if step == "" and _session != null:
		step = _session.prompt_step
	TurnSession.commit_shown(draft, id, str(result.get("emotion", "")), step)


func _patch_reply(draft: Dictionary, id: String, result: Dictionary) -> void:
	var remark := ReplyCheck.shown_remark(str(result.get("remark", "")))
	var characters: Dictionary = draft.get("characters", {}) if draft.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(id, {}) if characters.get(id) is Dictionary else {}
	var log: Array = card.get("log", []) if card.get("log") is Array else []
	for index in range(log.size() - 1, -1, -1):
		var entry: Variant = log[index]
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "reply":
			(entry as Dictionary)["remark"] = remark
			break
	card["log"] = log
	characters[id] = card
	draft["characters"] = characters
	var emotion := str(result.get("emotion", ""))
	if emotion != "":
		TurnSession.commit_shown(draft, id, emotion, "")
	if bool(result.get("tail_lost", false)):
		_rules.append_log(draft, id, {"kind": "tail", "text": UiStrings.TAIL_LOST})


func _apply_actor_marks(draft: Dictionary, character_id: String, result: Dictionary) -> void:
	if not result.get("ok", false) or bool(result.get("tail_lost", false)) or _rules == null:
		return
	var marks := ActorMarks.apply(_rules, draft, character_id, {
		"voiced": result.get("voiced", []),
		"gives_evidence": result.get("gives_evidence", []),
		"reply": str(result.get("reply", "")),
		"remark": str(result.get("remark", "")),
	})
	for statement_id in marks.get("added", []):
		_badge_on(draft, "notebook", str(statement_id))
	for evidence_id in marks.get("opened", []):
		_badge_on(draft, "evidence", str(evidence_id))
	for row in marks.get("feed", []):
		if row is Dictionary:
			_rules.append_log(draft, character_id, row)


func evidence_audience(evidence_id: String) -> Array:
	if not _playing or _rules == null:
		return []
	return _rules.evidence_audience(_party, evidence_id)


func present_label() -> String:
	return UiStrings.present_to(_rules.character_form(current_character_id(), "dat"))


func evidence_rows() -> Array:
	if not _playing or _rules == null:
		return []
	var rows: Array = []
	for evidence_id in _rules.opened_evidence_ids(_party):
		var info: Dictionary = _rules.evidence_info(str(evidence_id))
		if info.is_empty():
			continue
		rows.append(info)
	return rows


func notebook_rows() -> Array:
	if not _playing or _rules == null:
		return []
	return _rules.notebook(_party)


func evidence_badges() -> Array:
	return _badge_list("evidence")


func notebook_badges() -> Array:
	return _badge_list("notebook")


func mark_evidence_seen(evidence_id: String) -> void:
	_badge_remove("evidence", evidence_id)
	state = _party


func dev_record_statements() -> String:
	if not _playing or _rules == null:
		return UiStrings.SPOIL_NONE
	var count := 0
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	for character_id in characters.keys():
		var heard := _rules.hear(_party, str(character_id), _rules.visible_statement_ids(_party, str(character_id)))
		_party = heard.get("state", _party)
		for statement_id in heard.get("added", []):
			_badge_add("notebook", str(statement_id))
			count += 1
	state = _party
	if not save_now():
		return UiStrings.SAVE_FAILED
	return UiStrings.statements_recorded(count)


func dev_open_all_evidence() -> String:
	if not _playing or _rules == null:
		return UiStrings.SPOIL_NONE
	var opened: Dictionary = _rules.dev_open_all_evidence(_party)
	_party = opened.get("state")
	for evidence_id in opened.get("added", []):
		_badge_add("evidence", str(evidence_id))
	state = _party
	if not save_now():
		return UiStrings.SAVE_FAILED
	var count := (opened.get("added", []) as Array).size()
	if count == 0:
		return UiStrings.EVIDENCE_ALL_OPEN
	return UiStrings.evidence_opened_count(count)


func clear_notebook_badges() -> void:
	_clear_notebook_badges()
	state = _party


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


func _greeted(character_id: String) -> bool:
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	return card.get("greeted") == true


func _greet(character_id: String) -> void:
	var text := _field(character_id, "greeting").strip_edges()
	if text != "":
		_rules.append_log(_party, character_id, {"kind": "reply", "text": text, "remark": ""})
		TurnSession.remember(_party, character_id, "character", text)
	var characters: Dictionary = _party.get("characters", {})
	if not characters.has(character_id):
		return
	var card: Dictionary = characters[character_id]
	card["greeted"] = true
	characters[character_id] = card
	_party["characters"] = characters


func _emotion_of(character_id: String) -> String:
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	return str(card.get("emotion", ""))


func _field(character_id: String, key: String) -> String:
	if not (case_data is Dictionary):
		return ""
	for raw in (case_data as Dictionary).get("characters", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == character_id:
			return str((raw as Dictionary).get(key, ""))
	return ""


func _stub_line(player_text: String) -> String:
	var mock := MockLLMClient.new()
	mock.enqueue(MockLLMClient.stub_result(player_text))
	var result := mock.generate({"role": "actor", "player_text": player_text})
	mock.free()
	var body = result.get("json", {})
	if body is Dictionary:
		return str((body as Dictionary).get("reply", ""))
	return ""


func _present_prompt(turn: Dictionary) -> String:
	for row in turn.get("feed", []):
		if row is Dictionary and str((row as Dictionary).get("kind", "")) == "shown":
			return str((row as Dictionary).get("text", ""))
	return "…"


func _touch_character(character_id: String) -> void:
	var characters: Dictionary = _party.get("characters", {})
	if not characters.has(character_id):
		return
	var card: Dictionary = characters[character_id]
	card["returned"] = false
	characters[character_id] = card
	_party["characters"] = characters


func _stub_record_voiced(character_id: String) -> void:
	if not uses_stub():
		return
	var heard := _rules.hear(_party, character_id, _rules.visible_statement_ids(_party, character_id))
	_party = heard.get("state")
	for statement_id in heard.get("added", []):
		_badge_add("notebook", str(statement_id))


func _badges() -> Dictionary:
	var badges = _party.get("badges")
	if badges is Dictionary:
		return badges
	return {"evidence": [], "notebook": []}


func _badge_list(key: String) -> Array:
	var list = _badges().get(key, [])
	return (list as Array).duplicate() if list is Array else []


func _clear_badges_of(state: Dictionary, key: String) -> void:
	var badges: Dictionary = state.get("badges", {}) if state.get("badges") is Dictionary else {}
	var list: Array = badges.get(key, []) if badges.get(key) is Array else []
	if list.is_empty():
		return
	badges[key] = []
	state["badges"] = badges


func _badge_on(state: Dictionary, key: String, item_id: String) -> void:
	if item_id == "":
		return
	var badges: Dictionary = state.get("badges", {}) if state.get("badges") is Dictionary else {}
	var list: Array = badges.get(key, []) if badges.get(key) is Array else []
	if list.has(item_id):
		return
	list.append(item_id)
	badges[key] = list
	state["badges"] = badges


func _badge_add(key: String, item_id: String) -> void:
	if item_id == "":
		return
	var badges := _badges()
	var list: Array = badges.get(key, []) if badges.get(key) is Array else []
	if list.has(item_id):
		return
	list.append(item_id)
	badges[key] = list
	_party["badges"] = badges


func _badge_remove(key: String, item_id: String) -> void:
	var badges := _badges()
	var list: Array = badges.get(key, []) if badges.get(key) is Array else []
	if not list.has(item_id):
		return
	list.erase(item_id)
	badges[key] = list
	_party["badges"] = badges
	save_if_dirty()


func _clear_notebook_badges() -> void:
	var badges := _badges()
	if (badges.get("notebook", []) as Array).is_empty():
		return
	badges["notebook"] = []
	_party["badges"] = badges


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
