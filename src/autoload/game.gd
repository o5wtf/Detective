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
var _notebook_seen: Array = []
var _saved := ""
var _playing := false
var _turn_token := 0
var _session: TurnSession
var _fold_epoch := 0
var _fold_busy := false
var _fold_pending: Dictionary = {}
var _summary_client: LLMClient
var _check_mock: MockLLMClient
var _check_epoch := 0
var _check_wait: Dictionary = {}
var _check_client: LLMClient
var _judge_node: LLMClient
var _check_verdicts: Array = []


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
	_notebook_seen = []
	_check_verdicts = []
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
	if reason == "version":
		return {"status": "playing", "reason": "version", "from_backup": false, "restart": true}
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
	_notebook_seen = []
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
	if reason == "version":
		return _restart_old_save(path)
	if reason != "":
		clear_party()
		return {"ok": false, "reason": reason}
	_retire_fold()
	_notebook_seen = []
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
	_notebook_seen = []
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
	_notebook_seen = []
	_party = _rules.normalize(loaded.get("state"))
	_playing = true
	state = _party
	if not save_now():
		return {"ok": false, "reason": "corrupt"}
	SettingsStore.set_last_case_id(case_id)
	return {"ok": true, "reason": ""}


## Заглушка только пока живой актёр не включён. Режим разработчика её не включает:
## в нём те же ответы, плюс числа напряжения.
const ACTOR_READY := true


func uses_stub() -> bool:
	return not ACTOR_READY


func last_turn_line() -> String:
	return TurnLog.last_ready_line()


func developer_timing_line() -> String:
	return TurnLog.developer_line()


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
	clear_notebook_badges()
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


func submit_voice(wav: PackedByteArray) -> bool:
	return apply_turn({}, "", wav)


## Отдельное распознавание: текст уже готов, ход как для текста, в ленте остаётся голосовая строка.
func submit_spoken(text: String) -> bool:
	return apply_turn({}, text, PackedByteArray(), true)


func present_evidence(evidence_id: String, player_text: String = "") -> bool:
	return apply_turn({"show": [evidence_id]}, player_text)


func present_statement(statement_id: String, player_text: String = "") -> bool:
	return apply_turn({"retell": [statement_id]}, player_text)


func present_inconsistency(conflict_id: String, player_text: String = "") -> bool:
	return apply_turn({"inconsistency": [conflict_id]}, player_text)


func accusation_view() -> Dictionary:
	var view := {
		"title": case_title,
		"killers": [],
		"motives": [],
		"methods": [],
		"locked_killer": "",
		"locked_motive": "",
		"locked_method": "",
	}
	if _rules == null or not _playing:
		return view
	var card := _rules.finale()
	var killers: Array = []
	for person in people():
		killers.append({
			"id": str(person.get("id", "")),
			"name": str(person.get("name", "")),
		})
	view["killers"] = killers
	view["motives"] = _option_texts(card.get("motive_options"))
	view["methods"] = _option_texts(card.get("method_options"))
	var flags := _accusation_flags()
	if flags.get("killer_found") == true:
		view["locked_killer"] = str(card.get("killer_id", ""))
	if flags.get("motive_found") == true:
		view["locked_motive"] = _correct_option(card.get("motive_options"))
	if flags.get("method_found") == true:
		view["locked_method"] = _correct_option(card.get("method_options"))
	return view


func accuse(killer_id: String, motive: String, method: String) -> Dictionary:
	if not _playing or _rules == null:
		return {"ok": false, "saved": false, "solved": false, "killer_ok": false, "motive_ok": false, "method_ok": false}
	var result := _rules.accuse(_party, killer_id, motive, method)
	_party = result.get("state", _party)
	state = _party
	var saved := save_now()
	return {
		"ok": true,
		"saved": saved,
		"killer_ok": result.get("killer_ok") == true,
		"motive_ok": result.get("motive_ok") == true,
		"method_ok": result.get("method_ok") == true,
		"solved": result.get("solved") == true,
	}


func assemble_inconsistency(left: String, right: String) -> Dictionary:
	if not _playing or _rules == null:
		return {"status": "none", "message": "", "description": "", "id": ""}
	var result := _rules.assemble(_party, left, right)
	if str(result.get("status", "")) == "assembled":
		_party = result.get("state", _party)
		state = _party
		save_now()
	return result


func pair_allowed(left: String, right: String) -> bool:
	if _rules == null:
		return false
	return _rules.pair_allowed(left, right)


func side_kind(item_id: String) -> String:
	if _rules == null:
		return ""
	return _rules.side_kind(item_id)


func character_form(character_id: String, form: String) -> String:
	if _rules == null:
		return ""
	return _rules.character_form(character_id, form)


func apply_turn(action: Dictionary, player_text: String = "", wav: PackedByteArray = PackedByteArray(), from_mic: bool = false) -> bool:
	var trimmed := player_text.strip_edges()
	var voice := wav.size() > 44
	var spoken := from_mic and not voice and trimmed != ""
	var empty_action := action.is_empty()
	if not _playing or is_busy or _rules == null:
		return false
	if empty_action and trimmed == "" and not voice:
		return false
	clear_notebook_badges()
	if uses_stub():
		return _apply_stub(action, trimmed)
	if not _has_actor_key():
		pending = {
			"notice": UiStrings.NEED_KEY_SETTINGS,
			"retry": false,
			"settings": true,
			"restore": "" if voice else trimmed,
			"action": action.duplicate(true),
			"typing": false,
		}
		turn_settled.emit()
		return true
	_turn_token += 1
	var token := _turn_token
	_session = TurnSession.new()
	is_busy = true
	if FillerBank.allowed() and DisplayServer.get_name() != "headless":
		Speaker.arm_filler(current_character_id())
	var shown := trimmed
	if voice:
		shown = UiStrings.mic_line("")
	elif spoken:
		shown = UiStrings.mic_line(trimmed)
	pending = {
		"player": shown,
		"typing": true,
		"action": action.duplicate(true),
		"restore": "" if voice else trimmed,
		"notice": "",
		"retry": false,
		"settings": false,
		"spoken": spoken,
		"wav": wav if voice else PackedByteArray(),
	}
	_live(token, action.duplicate(true), trimmed, wav if voice else PackedByteArray(), spoken)
	return true


func _has_actor_key() -> bool:
	return SettingsStore.has_playable_key()


func _apply_stub(action: Dictionary, trimmed: String) -> bool:
	var id := current_character_id()
	is_busy = true
	pending = {}
	if trimmed != "":
		_rules.append_log(_party, id, {"kind": "player", "text": trimmed})
		_touch_character(id)
		TurnSession.remember(_party, id, "player", trimmed)
	var turn := _rules.apply(_party, id, action)
	_party = turn.get("state")
	TurnSession.note_memory(_party, id, action, turn, _rules)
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
	is_busy = false
	state = _party
	return save_now()


func _live(token: int, action: Dictionary, trimmed: String, wav: PackedByteArray = PackedByteArray(), spoken: bool = false) -> void:
	var id := current_character_id()
	var voice := wav.size() > 44
	var turn := _rules.apply(_party, id, action)
	var draft: Dictionary = turn.get("state")
	TurnSession.note_memory(draft, id, action, turn, _rules)
	var data: Dictionary = case_data if case_data is Dictionary else {}
	_resume_check(id)
	for line in StatementCheck.denial_lines(draft, id, trimmed):
		var events: Array = turn.get("turn_event", []) if turn.get("turn_event") is Array else []
		events.append(line)
		turn["turn_event"] = events
	var box := {
		"logged": false,
		"voice": voice or spoken,
		"words": "" if voice else trimmed,
		"shown": UiStrings.mic_line(trimmed if spoken else "") if (voice or spoken) else trimmed,
	}
	_session.wav = wav if voice else PackedByteArray()
	_session.wav_seconds = _wav_seconds(_session.wav)
	_session.judge_client = _judge_client()
	_session.prepare = func(oral: Dictionary) -> Dictionary:
		var merged := action.duplicate(true)
		_merge_oral(merged, oral)
		var next := _rules.apply(_party.duplicate(true), id, merged)
		var next_state: Dictionary = next.get("state", {})
		TurnSession.note_memory(next_state, id, merged, next, _rules)
		var said := str(box.get("words", "")).strip_edges()
		if said == "":
			said = trimmed
		for denial in StatementCheck.denial_lines(next_state, id, said):
			var events: Array = next.get("turn_event", []) if next.get("turn_event") is Array else []
			events.append(denial)
			next["turn_event"] = events
		return {"draft": next_state, "turn": next, "action": merged}
	_session.on_transcript = func(words: String) -> void:
		if token != _turn_token or _session == null:
			return
		var clean := words.strip_edges()
		if clean == "":
			return
		box["words"] = clean
		box["shown"] = UiStrings.mic_line(clean)
		if box["logged"]:
			_patch_player(_session.draft, id, str(box["shown"]), clean)
			_party = _session.draft
			state = _party
		else:
			pending["player"] = str(box["shown"])
		turn_settled.emit()
	_session.on_reply = func(partial: Dictionary) -> void:
		if box["logged"] or token != _turn_token or _session == null:
			return
		var live_draft: Dictionary = _session.draft
		var live_turn: Dictionary = _session.turn
		var texts := _player_texts(trimmed, partial, box)
		_write_turn(live_draft, id, str(texts.get("shown", "")), str(texts.get("spoken", "")), live_turn, partial)
		box["logged"] = true
		pending["typing"] = false
		pending["restore"] = ""
		_carry_accusation(live_draft)
		_party = live_draft
		state = _party
		turn_settled.emit()
		_start_check(id, str(partial.get("reply", "")), str(partial.get("remark", "")), str(texts.get("spoken", "")))
	var result: Dictionary = await _session.play(LLM.client, _rules, data, draft, id, action, trimmed, turn)
	if _session != null:
		draft = _session.draft
		turn = _session.turn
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
			_flush_check()
			_fold_memory(id)
			turn_settled.emit()
			return
		if result.get("cancelled", false):
			is_busy = false
			pending = {}
			return
		var retry: bool = result.get("retry", false) == true
		pending = {
			"notice": str(result.get("notice", UiStrings.NO_ANSWER)),
			"retry": retry,
			"settings": result.get("settings", false) == true,
			"restore": "" if voice else trimmed,
			"action": action,
			"typing": false,
			"wav": wav if voice and retry else PackedByteArray(),
		}
		is_busy = false
		_flush_fold()
		_flush_check()
		turn_settled.emit()
		return
	if box["logged"]:
		_patch_reply(draft, id, result)
	else:
		var texts := _player_texts(trimmed, result, box)
		_write_turn(draft, id, str(texts.get("shown", "")), str(texts.get("spoken", "")), turn, result)
		if bool(result.get("tail_lost", false)):
			_rules.append_log(draft, id, {"kind": "tail", "text": UiStrings.TAIL_LOST})
		_start_check(id, str(result.get("reply", "")), str(result.get("remark", "")), str(texts.get("spoken", "")))
	_apply_actor_marks(draft, id, result)
	_carry_accusation(draft)
	_party = draft
	is_busy = false
	pending = {}
	state = _party
	save_now()
	_flush_fold()
	_flush_check()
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
	_check_epoch += 1
	_check_wait = {}


## Отдельный клиент, чтобы сжатие не занимало очередь хода.
func _separate_llm() -> bool:
	var provider := LLMConfig.load_settings().provider
	return provider == "deepseek" or provider == "gemini"


func _ensure_role(current: LLMClient) -> LLMClient:
	if current != null and is_instance_valid(current) and current.has_method("busy") and bool(current.call("busy")):
		var old := current
		if old.has_signal("finished"):
			old.finished.connect(func(_result: Dictionary) -> void:
				if is_instance_valid(old):
					old.queue_free()
			, CONNECT_ONE_SHOT)
		current = null
	var config := LLMConfig.load_settings()
	if current == null or not is_instance_valid(current):
		current = LLMConfig.create_client(config)
		add_child(current)
	elif current.has_method("apply_config"):
		current.call("apply_config", config)
	return current


func _fold_client() -> LLMClient:
	var main := LLM.client
	if main == null:
		return null
	if _separate_llm():
		_summary_client = _ensure_role(_summary_client)
		return _summary_client
	return main


func _restart_old_save(path: String) -> Dictionary:
	SaveState.discard(case_id)
	if not start_case(path):
		return {"ok": false, "reason": "version"}
	var who := str(_party.get("current_character_id", ""))
	_rules.append_log(_party, who, {"kind": "notice", "text": UiStrings.SAVE_RESTARTED})
	if not save_now():
		return {"ok": false, "reason": "corrupt"}
	return {"ok": true, "reason": "", "restarted": true, "warning": UiStrings.SAVE_RESTARTED}


func _check_job(character_id: String, reply: String, remark: String, player: String, only_ids: Array, note: bool) -> Dictionary:
	return {
		"epoch": _check_epoch,
		"case_id": case_id,
		"character_id": character_id,
		"reply": reply,
		"remark": remark,
		"player": player,
		"only_ids": only_ids,
		"note": note,
	}


func _start_check(character_id: String, reply: String, remark: String, player: String) -> void:
	if uses_stub() or not _playing or _rules == null or reply.strip_edges() == "":
		return
	_run_check(_check_job(character_id, reply, remark, player, [], false))


func _resume_check(character_id: String) -> void:
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	var pending_check = card.get("pending_check", {})
	if pending_check is not Dictionary or (pending_check as Dictionary).is_empty():
		return
	card["pending_check"] = {}
	characters[character_id] = card
	_party["characters"] = characters
	var job := _check_job(
		character_id,
		str((pending_check as Dictionary).get("reply", "")),
		str((pending_check as Dictionary).get("remark", "")),
		str((pending_check as Dictionary).get("player", "")),
		(pending_check as Dictionary).get("only_ids", []) if (pending_check as Dictionary).get("only_ids") is Array else [],
		(pending_check as Dictionary).get("note") == true
	)
	_run_check(job)


func _run_check(job: Dictionary) -> void:
	var client := _checker_client()
	if client == null or _rules == null:
		_store_pending_check(job)
		return
	var settings := LLMConfig.load_settings()
	var request := StatementCheck.request(
		_rules,
		case_data if case_data is Dictionary else {},
		_party,
		str(job.get("character_id", "")),
		str(job.get("reply", "")),
		str(job.get("remark", "")),
		str(job.get("player", "")),
		settings.actor_model,
		job.get("only_ids", []) if job.get("only_ids") is Array else []
	)
	var attempt := 0
	var result: Dictionary = {}
	while true:
		result = await client.generate(request)
		var error := str(result.get("error", ""))
		if result.get("ok", false) or not StatementCheck.retryable(error) or attempt >= 2:
			break
		attempt += 1
		if not (client is MockLLMClient):
			var tree := get_tree()
			if tree != null:
				await tree.create_timer(1.0 if attempt == 1 else 3.0).timeout
		if int(job.get("epoch", -1)) != _check_epoch:
			return
	if int(job.get("epoch", -1)) != _check_epoch or str(job.get("case_id", "")) != case_id or not _playing:
		return
	var payload := StatementCheck.read(result)
	if payload.is_empty():
		_store_pending_check(job)
		return
	if is_busy:
		job["payload"] = payload
		_check_wait = job
		return
	_land_check(job, payload)


func _flush_check() -> void:
	if _check_wait.is_empty() or is_busy:
		return
	var job := _check_wait.duplicate(true)
	_check_wait = {}
	if int(job.get("epoch", -1)) != _check_epoch or str(job.get("case_id", "")) != case_id:
		return
	_land_check(job, job.get("payload", {}) if job.get("payload") is Dictionary else {})


func _land_check(job: Dictionary, payload: Dictionary) -> void:
	if _rules == null or not _playing or payload.is_empty():
		return
	var character_id := str(job.get("character_id", ""))
	var spoken := str(job.get("reply", ""))
	if job.get("note") == true:
		spoken = "%s\n%s" % [spoken, str(job.get("player", ""))]
	var applied := StatementCheck.apply(_rules, _party, character_id, spoken, payload)
	_remember_verdicts(applied.get("verdicts", []))
	_party = applied.get("state", _party)
	for statement_id in applied.get("added", []):
		_badge_on(_party, "notebook", str(statement_id))
	for evidence_id in applied.get("opened", []):
		_badge_on(_party, "evidence", str(evidence_id))
	for row in applied.get("feed", []):
		if row is Dictionary:
			_rules.append_log(_party, character_id, row)
	if job.get("note") == true and (applied.get("added", []) as Array).is_empty():
		_party = _rules.add_player_note(_party, character_id, str(job.get("player", "")), str(job.get("reply", "")))
	_clear_pending_check(character_id)
	state = _party
	save_now()
	if not is_busy:
		turn_settled.emit()


func _store_pending_check(job: Dictionary) -> void:
	if int(job.get("epoch", -1)) != _check_epoch or not _playing:
		return
	var character_id := str(job.get("character_id", ""))
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	if card.is_empty():
		return
	card["pending_check"] = {
		"reply": str(job.get("reply", "")),
		"remark": str(job.get("remark", "")),
		"player": str(job.get("player", "")),
		"only_ids": job.get("only_ids", []),
		"note": job.get("note") == true,
	}
	characters[character_id] = card
	_party["characters"] = characters
	state = _party
	save_now()


func _clear_pending_check(character_id: String) -> void:
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	if card.is_empty():
		return
	card["pending_check"] = {}
	characters[character_id] = card
	_party["characters"] = characters


func _checker_client() -> LLMClient:
	var main := LLM.client
	if main == null:
		return null
	if _separate_llm():
		_check_client = _ensure_role(_check_client)
		return _check_client
	# Заглушка и тестовый клиент не делят очередь с актёром и сжатием.
	if _check_mock == null or not is_instance_valid(_check_mock):
		_check_mock = MockLLMClient.new()
		add_child(_check_mock)
	return _check_mock


func _judge_client() -> LLMClient:
	var main := LLM.client
	if _separate_llm():
		_judge_node = _ensure_role(_judge_node)
		return _judge_node
	return main


func _merge_oral(action: Dictionary, oral: Dictionary) -> void:
	for key in ["oral_evidence", "oral_statements"]:
		var rows: Array = action.get(key, []) if action.get(key) is Array else []
		var extra: Array = oral.get(key, []) if oral.get(key) is Array else []
		for item in extra:
			var id := str(item)
			if id != "" and not rows.has(id):
				rows.append(id)
		if not rows.is_empty():
			action[key] = rows


func _wav_seconds(wav: PackedByteArray) -> float:
	if wav.size() <= 44:
		return 0.0
	return float(wav.size() - 44) / 2.0 / float(VoiceAudio.UPLOAD_RATE)


func _player_texts(fallback: String, result: Dictionary, box: Dictionary) -> Dictionary:
	var voice: bool = bool(box.get("voice", false)) or result.get("voice") == true
	if not voice:
		return {"shown": fallback, "spoken": fallback}
	var words := str(box.get("words", "")).strip_edges()
	if words == "":
		words = str(result.get("transcript", "")).strip_edges()
	if words == "":
		return {"shown": "", "spoken": ""}
	box["words"] = words
	box["shown"] = UiStrings.mic_line(words)
	return {"shown": str(box["shown"]), "spoken": words}


func _patch_player(draft: Dictionary, id: String, shown: String, spoken: String) -> void:
	if shown == "" or spoken == "" or _rules == null:
		return
	var characters: Dictionary = draft.get("characters", {}) if draft.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(id, {}) if characters.get(id) is Dictionary else {}
	var log: Array = card.get("log", []) if card.get("log") is Array else []
	var found_log := false
	for index in range(log.size() - 1, -1, -1):
		var entry: Variant = log[index]
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "player":
			(entry as Dictionary)["text"] = shown
			found_log = true
			break
	if found_log:
		card["log"] = log
		characters[id] = card
		draft["characters"] = characters
	else:
		_rules.append_log(draft, id, {"kind": "player", "text": shown})
		characters = draft.get("characters", {}) if draft.get("characters") is Dictionary else {}
		card = characters.get(id, {}) if characters.get(id) is Dictionary else {}
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var recent: Array = memory.get("recent", []) if memory.get("recent") is Array else []
	var found_line := false
	for index in range(recent.size() - 1, -1, -1):
		var row: Variant = recent[index]
		if row is Dictionary and str((row as Dictionary).get("speaker", "")) == "player":
			(row as Dictionary)["text"] = spoken
			found_line = true
			break
	if found_line:
		memory["recent"] = recent
		card["memory"] = memory
		characters = draft.get("characters", {}) if draft.get("characters") is Dictionary else {}
		characters[id] = card
		draft["characters"] = characters
	else:
		TurnSession.remember(draft, id, "player", spoken)


func _write_turn(draft: Dictionary, id: String, shown: String, spoken: String, turn: Dictionary, result: Dictionary) -> void:
	if spoken != "":
		_rules.append_log(draft, id, {"kind": "player", "text": shown if shown != "" else spoken})
		TurnSession.remember(draft, id, "player", spoken)
	for row in turn.get("feed", []):
		if row is Dictionary:
			_rules.append_log(draft, id, row)
	var reply := str(result.get("reply", "")).strip_edges()
	var remark := ReplyCheck.shown_remark(str(result.get("remark", "")))
	var step := str(result.get("prompt_step", ""))
	if step == "" and _session != null:
		step = _session.prompt_step
	if reply != "":
		var style := _speech_style(id, str(result.get("emotion", "")), str(result.get("strength", "")), str(result.get("nuance", "")), str(result.get("sound", "")), InworldSteering.delivery_for_step(step))
		var vid := "line:%s:%d" % [id, Time.get_ticks_usec()]
		_rules.append_log(draft, id, {"kind": "reply", "text": reply, "remark": remark, "speech": style, "vid": vid})
		TurnSession.remember(draft, id, "character", reply, str(result.get("raw", "")))
		Speaker.stop_filler()
		_offer_voice(id, reply, style, vid, false, draft)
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


func inconsistency_rows() -> Array:
	if not _playing or _rules == null:
		return []
	var rows: Array = []
	var ids = _party.get("inconsistencies", [])
	if ids is not Array:
		return rows
	for conflict_id in ids:
		rows.append({
			"id": str(conflict_id),
			"description": _rules.conflict_text(str(conflict_id)),
		})
	return rows


func mark_notebook_visible() -> void:
	for statement_id in notebook_badges():
		var id := str(statement_id)
		if id != "" and not _notebook_seen.has(id):
			_notebook_seen.append(id)


func mark_evidence_seen(evidence_id: String) -> void:
	_badge_remove("evidence", evidence_id)
	state = _party


func dev_record_statements() -> String:
	return UiStrings.RECORD_DISABLED


func record_manual_note(character_id: String, note: String, reply: String) -> String:
	if not _playing or _rules == null:
		return UiStrings.SPOIL_NONE
	var text := note.strip_edges()
	if text == "":
		return UiStrings.NOTE_EMPTY
	var ids: Array = StatementCheck.similar(_rules, _party, character_id, text)
	if ids.is_empty():
		_party = _rules.add_player_note(_party, character_id, text, reply)
		state = _party
		save_now()
		turn_settled.emit()
		return UiStrings.NOTE_KEPT
	_run_check(_check_job(character_id, reply, "", text, ids, true))
	return UiStrings.NOTE_CHECKING


func check_verdict_text() -> String:
	if _check_verdicts.is_empty():
		return "Проверка ещё ничего не разобрала."
	var lines: PackedStringArray = []
	for row in _check_verdicts:
		if not (row is Dictionary):
			continue
		var card := row as Dictionary
		var quote := str(card.get("quote", "")).strip_edges()
		if quote.length() > 80:
			quote = quote.substr(0, 77) + "…"
		var said := "сказано" if card.get("spoken") == true else "не сказано"
		var outcome := "принято" if card.get("accepted") == true else "отклонено"
		var reason := str(card.get("reason", "")).strip_edges()
		var tail := ""
		if reason != "":
			tail = ": %s" % reason
		lines.append("%s | %s | цитата: «%s» | %s%s" % [str(card.get("id", "")), said, quote, outcome, tail])
	return "\n".join(lines)


func _remember_verdicts(rows) -> void:
	if rows is not Array:
		return
	_check_verdicts = (rows as Array).duplicate(true)


func apply_statement_check(character_id: String, reply: String, payload: Dictionary) -> Dictionary:
	if not _playing or _rules == null:
		return {}
	var applied := StatementCheck.apply(_rules, _party, character_id, reply, payload)
	_remember_verdicts(applied.get("verdicts", []))
	_party = applied.get("state", _party)
	for statement_id in applied.get("added", []):
		_badge_on(_party, "notebook", str(statement_id))
	for evidence_id in applied.get("opened", []):
		_badge_on(_party, "evidence", str(evidence_id))
	for row in applied.get("feed", []):
		if row is Dictionary:
			_rules.append_log(_party, character_id, row)
	state = _party
	save_now()
	return applied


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
	var pending: Array = _notebook_seen.duplicate()
	_notebook_seen = []
	for statement_id in pending:
		_badge_remove("notebook", str(statement_id))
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


func time_board() -> Dictionary:
	if _rules == null:
		return {"start": 0, "end": 0, "long": false, "midnights": [], "rows": [], "untimed": [], "empty": true}
	return TimeBoard.build(_rules, _party)


func set_board_order(ids: Array) -> bool:
	if not _playing or _rules == null:
		return false
	var clean: Array = []
	for item in ids:
		var id := str(item).strip_edges()
		if id != "" and not clean.has(id):
			clean.append(id)
	_party["board_order"] = clean
	state = _party
	return save_now()


func _greeted(character_id: String) -> bool:
	var characters: Dictionary = _party.get("characters", {}) if _party.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	return card.get("greeted") == true


func _greet(character_id: String) -> void:
	var text := _field(character_id, "greeting").strip_edges()
	if text != "":
		var body := _character_dict(character_id)
		var style := _speech_style(character_id, str(body.get("starting_emotion", "neutral")), "", "", "", "STABLE")
		var vid := "greet:%s:%s" % [case_id, character_id]
		_rules.append_log(_party, character_id, {"kind": "reply", "text": text, "remark": "", "speech": style, "vid": vid})
		TurnSession.remember(_party, character_id, "character", text)
		_offer_voice(character_id, text, style, vid, true, _party)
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


func note_voice_limit(character_id: String, host: Variant = null) -> void:
	if not _playing or _rules == null or character_id.strip_edges() == "":
		return
	var target: Dictionary = _party
	var inline := false
	if host is Dictionary:
		target = host
		inline = true
	if not _append_voice_limit(character_id, target):
		return
	if inline:
		return
	state = _party
	save_now()
	turn_settled.emit()


func _append_voice_limit(character_id: String, target: Dictionary) -> bool:
	var day := PacificTime.local_day(VoiceBudget.now())
	var file := ConfigFile.new()
	var marked := ""
	if file.load(SettingsStore.PATH) == OK:
		marked = str(file.get_value("voice", "limit_note_day", ""))
	if marked == day:
		return false
	SettingsStore.save_value("voice", "limit_note_day", day)
	_rules.append_log(target, character_id, {"kind": "voice_limit", "text": UiStrings.VOICE_LIMIT})
	return true


func _offer_voice(character_id: String, text: String, style: String, line_id: String, pin: bool, host: Variant = null) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var store := SettingsStore.load_current()
	if not store.voice_enabled or store.on_tap:
		return
	var voice := _speech_voice(_character_dict(character_id))
	var spoken := SpeechText.clean(text)
	if spoken == "":
		return
	if pin:
		TtsCache.pin(TtsCache.key_for("", voice, style, spoken))
	if Speaker.has_cache(text, voice, style):
		Speaker.speak_line(line_id, text, voice, style)
		return
	if VoiceBudget.blocked():
		note_voice_limit(character_id, host if host is Dictionary else _party)
		return
	Speaker.speak_line(line_id, text, voice, style)


func _line_style(character_id: String, emotion: String, strength: String) -> String:
	return _speech_style(character_id, emotion, strength, "", "", "BALANCED")


func _speech_voice(character: Dictionary) -> String:
	if SettingsStore.load_current().voice_engine == "inworld":
		return str(InworldVoices.resolve(character).get("id", ""))
	return VoiceCast.voice_of(character)


func _speech_style(character_id: String, emotion: String, strength: String, nuance: String, sound: String, delivery: String) -> String:
	var character := _character_dict(character_id)
	if SettingsStore.load_current().voice_engine == "inworld":
		return InworldSteering.pack(character, emotion, strength, nuance, sound, delivery)
	return SpeechStyle.compose(VoiceCast.manner_of(character), emotion, strength)


func _character_dict(character_id: String) -> Dictionary:
	if not (case_data is Dictionary):
		return {}
	for raw in (case_data as Dictionary).get("characters", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == character_id:
			return raw
	return {}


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


func _badges() -> Dictionary:
	var badges = _party.get("badges")
	if badges is Dictionary:
		return badges
	return {"evidence": [], "notebook": []}


func _badge_list(key: String) -> Array:
	var list = _badges().get(key, [])
	return (list as Array).duplicate() if list is Array else []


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


func _option_texts(options) -> Array:
	var texts: Array = []
	if options is not Array:
		return texts
	for option in options:
		if option is Dictionary:
			texts.append(str((option as Dictionary).get("text", "")))
	return texts


func _correct_option(options) -> String:
	if options is not Array:
		return ""
	for option in options:
		if option is Dictionary and (option as Dictionary).get("correct") == true:
			return str((option as Dictionary).get("text", ""))
	return ""


func _accusation_flags() -> Dictionary:
	var flags = _party.get("accusation", {})
	if flags is Dictionary:
		return (flags as Dictionary).duplicate(true)
	return {}


## Флаги обвинения только включаются. Ход, который начался раньше попытки,
## не должен затереть их своим черновиком.
func _carry_accusation(draft: Dictionary) -> Dictionary:
	var current := _accusation_flags()
	var next := {"killer_found": false, "motive_found": false, "method_found": false}
	var incoming = draft.get("accusation", {})
	if incoming is Dictionary:
		for key in next.keys():
			next[key] = (incoming as Dictionary).get(key) == true
	for key in next.keys():
		if current.get(key) == true:
			next[key] = true
	draft["accusation"] = next
	return draft


func _solved(raw) -> bool:
	if raw is not Dictionary:
		return false
	var flags = (raw as Dictionary).get("accusation", {})
	if flags is not Dictionary:
		return false
	var body := flags as Dictionary
	return body.get("killer_found") == true and body.get("motive_found") == true and body.get("method_found") == true
