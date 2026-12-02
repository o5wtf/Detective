class_name RulesEngine
extends RefCounted
## Ядро правил v2: слои, засчитывание, каскад, картина мира, улики,
## блокнот, несостыковки и обвинение. Сети и экранов нет.

const CASE_PATH := "res://cases/blue_siren.json"
const MARK_REFUTED := "опровергнуто"
const ALREADY_FOUND := "Эта несостыковка уже собрана"
const NOT_FOUND := "Противоречия не найдено"

var ok := false
var _rules: CaseRules
var _truth := {}
var _order := {}
var _holders := {}
var _conflicts: Array = []
var _by_pair := {}
var _cited := {}
var _killer := ""
var _motives: Array = []
var _methods: Array = []
var _starting := ""

const LOG_LIMIT := 300


static func load_path(path: String = CASE_PATH) -> RulesEngine:
	var loaded := CaseLoader.load_path(path)
	return RulesEngine.new(loaded.get("data", {}))


func _init(data: Dictionary) -> void:
	_rules = CaseRules.new()
	_starting = str(data.get("starting_character_id", ""))
	var file_id := str(data.get("id", ""))
	var issues: Array = _rules.check(data, file_id)
	ok = issues.is_empty() and not _rules.skipped
	_index_conflicts()
	_index_finale()
	_cite_statements()
	if not (data.get("characters") is Array):
		return
	for character in data.get("characters"):
		if character is Dictionary:
			_index_character(character)
	for evidence in _as_array(data.get("evidence")):
		if not (evidence is Dictionary):
			continue
		var holder = (evidence as Dictionary).get("holder_fact")
		if holder == null or str(holder) == "":
			continue
		_holders[holder] = {
			"id": str((evidence as Dictionary).get("id", "")),
			"title": str((evidence as Dictionary).get("title", "")),
		}


func fresh_state() -> Dictionary:
	var characters := {}
	for character_id in _order.keys():
		characters[character_id] = _fresh_character(str(character_id))
	return {
		"current_character_id": _default_character(),
		"opened_evidence": _starter_evidence(),
		"heard_statements": [],
		"inconsistencies": [],
		"characters": characters,
		"accusation": _fresh_accusation(),
		"badges": {"evidence": [], "notebook": []},
		"board_order": [],
	}


## Старое сохранение: нет новых полей — берутся значения по умолчанию,
## лишние поля (например intensity) не переносятся. board_order без своих id чистится.
func normalize(raw: Dictionary) -> Dictionary:
	var fresh := fresh_state()
	var characters: Dictionary = fresh.get("characters")
	var incoming: Dictionary = raw.get("characters", {}) if raw.get("characters") is Dictionary else {}
	for character_id in characters.keys():
		var got: Dictionary = incoming.get(character_id, {}) if incoming.get(character_id) is Dictionary else {}
		characters[character_id] = _merge_character(characters[character_id], got)
	var current := str(raw.get("current_character_id", fresh.get("current_character_id")))
	if not characters.has(current):
		current = str(fresh.get("current_character_id"))
	return {
		"current_character_id": current,
		"opened_evidence": _strings(raw.get("opened_evidence", fresh.get("opened_evidence"))),
		"heard_statements": _strings(raw.get("heard_statements", fresh.get("heard_statements"))),
		"inconsistencies": _strings(raw.get("inconsistencies", fresh.get("inconsistencies"))),
		"characters": characters,
		"accusation": _merge_accusation(raw.get("accusation")),
		"badges": _merge_badges(raw.get("badges")),
		"board_order": _board_ids(_strings(raw.get("board_order", []))),
	}


## «Загрузить всё равно»: чужие id выбрасываются, замки пересчитываются каскадом
## без ударов и без записей в ленту. Напряжение и щит не трогаются.
func reconcile(raw: Dictionary) -> Dictionary:
	var state := normalize(raw)
	state["opened_evidence"] = _known(state.get("opened_evidence"), _rules.evidence)
	state["heard_statements"] = _known(state.get("heard_statements"), _rules.statements)
	state["inconsistencies"] = _known(state.get("inconsistencies"), _conflict_ids())
	var badges: Dictionary = state.get("badges")
	badges["evidence"] = _known(badges.get("evidence"), _rules.evidence)
	badges["notebook"] = _known(badges.get("notebook"), _rules.statements)
	state["badges"] = badges
	state["board_order"] = _board_ids(state.get("board_order"))
	var characters: Dictionary = state.get("characters")
	for character_id in characters.keys():
		var card: Dictionary = characters[character_id]
		card["removed_layers"] = _own_layers(str(character_id), card.get("removed_layers"))
		card["lock_progress"] = _own_progress(str(character_id), card.get("lock_progress"))
		card["pending_gives"] = _known(card.get("pending_gives"), _rules.evidence)
		card["memory"] = _own_memory(card.get("memory"))
		characters[character_id] = card
	state["characters"] = characters
	var current := str(state.get("current_character_id", ""))
	if not characters.has(current):
		state["current_character_id"] = _default_character()
	for character_id in _order.keys():
		_cascade(state, str(character_id))
	return state


func append_log(state: Dictionary, character_id: String, entry: Dictionary) -> void:
	var characters = state.get("characters")
	if characters is not Dictionary or not (characters as Dictionary).has(character_id):
		return
	var card: Dictionary = (characters as Dictionary)[character_id]
	var log := _trim_log(card.get("log"))
	log.append(entry.duplicate(true))
	while log.size() > LOG_LIMIT:
		log.pop_front()
	card["log"] = log


func _fresh_character(character_id: String) -> Dictionary:
	var character: Dictionary = _rules.chars.get(character_id, {})
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	var step := str(temper.get("start", "relaxed"))
	if not Tension.START.has(step):
		step = "relaxed"
	var shield := str(temper.get("composure", "medium"))
	var emotion := str(character.get("starting_emotion", "neutral"))
	if not CaseRules.EMOTIONS.has(emotion):
		emotion = "neutral"
	return {
		"greeted": false,
		"emotion": emotion,
		"tension": int(Tension.START[step]),
		"composure": int(Tension.SHIELD.get(shield, 55)),
		"recent_tags": [],
		"shown_step": step,
		"returned": false,
		"removed_layers": [],
		"lock_progress": {},
		"pending_gives": [],
		"memory": _fresh_memory(),
		"log": [],
	}


func _fresh_memory() -> Dictionary:
	return {
		"refuted_legends": [],
		"shown_evidence": [],
		"retold_statements": [],
		"presented_conflicts": [],
		"summary": "",
		"recent": [],
		"unsummarized": [],
	}


func _fresh_accusation() -> Dictionary:
	return {"killer_found": false, "motive_found": false, "method_found": false}


func _starter_evidence() -> Array:
	var opened: Array = []
	for evidence_id in _rules.evidence.keys():
		var body: Dictionary = _rules.evidence[evidence_id]
		var holder = body.get("holder_fact")
		if holder == null or str(holder) == "":
			opened.append(str(evidence_id))
	return opened


func _default_character() -> String:
	if _order.has(_starting):
		return _starting
	var keys := _order.keys()
	if keys.is_empty():
		return ""
	return str(keys[0])


func _merge_character(base: Dictionary, got: Dictionary) -> Dictionary:
	var card: Dictionary = base.duplicate(true)
	if got.has("greeted"):
		card["greeted"] = got.get("greeted") == true
	if got.has("emotion") and CaseRules.EMOTIONS.has(str(got.get("emotion"))):
		card["emotion"] = str(got.get("emotion"))
	if got.has("tension"):
		card["tension"] = clampi(int(got.get("tension")), 0, 100)
	if got.has("composure"):
		card["composure"] = clampi(int(got.get("composure")), 10, 100)
	if got.has("recent_tags"):
		card["recent_tags"] = _strings(got.get("recent_tags"))
	if got.has("shown_step") and CaseRules.STEPS.has(str(got.get("shown_step"))):
		card["shown_step"] = str(got.get("shown_step"))
	if got.has("returned"):
		card["returned"] = got.get("returned") == true
	if got.has("removed_layers"):
		card["removed_layers"] = _strings(got.get("removed_layers"))
	if got.has("lock_progress"):
		card["lock_progress"] = _copy_progress(got.get("lock_progress"))
	if got.has("pending_gives"):
		card["pending_gives"] = _strings(got.get("pending_gives"))
	if got.has("memory"):
		card["memory"] = _merge_memory(card.get("memory"), got.get("memory"))
	if got.has("log"):
		card["log"] = _trim_log(got.get("log"))
	return card


func _merge_accusation(value) -> Dictionary:
	var flags := _fresh_accusation()
	if value is Dictionary:
		for key in flags.keys():
			flags[key] = (value as Dictionary).get(key) == true
	return flags


func _merge_badges(value) -> Dictionary:
	var badges := {"evidence": [], "notebook": []}
	if value is Dictionary:
		badges["evidence"] = _strings((value as Dictionary).get("evidence"))
		badges["notebook"] = _strings((value as Dictionary).get("notebook"))
	return badges


func _merge_memory(base, got) -> Dictionary:
	var memory: Dictionary = base.duplicate(true) if base is Dictionary else _fresh_memory()
	if got is not Dictionary:
		return memory
	var body := got as Dictionary
	if body.has("refuted_legends"):
		memory["refuted_legends"] = _legends(body.get("refuted_legends"))
	if body.has("shown_evidence"):
		memory["shown_evidence"] = _strings(body.get("shown_evidence"))
	if body.has("retold_statements"):
		memory["retold_statements"] = _strings(body.get("retold_statements"))
	if body.has("presented_conflicts"):
		memory["presented_conflicts"] = _strings(body.get("presented_conflicts"))
	if body.has("summary"):
		memory["summary"] = str(body.get("summary", ""))
	if body.has("recent"):
		memory["recent"] = _speech(body.get("recent"))
	if body.has("unsummarized"):
		memory["unsummarized"] = _speech(body.get("unsummarized"))
	return memory


func _copy_progress(value) -> Dictionary:
	var progress := {}
	if value is not Dictionary:
		return progress
	for layer_id in value:
		progress[str(layer_id)] = _strings(value[layer_id])
	return progress


func _legends(value) -> Array:
	var rows: Array = []
	if value is not Array:
		return rows
	for item in value:
		if item is not Dictionary:
			continue
		var body := item as Dictionary
		rows.append({
			"layer_id": str(body.get("layer_id", "")),
			"caught_by": _strings(body.get("caught_by")),
		})
	return rows


func _speech(value) -> Array:
	var rows: Array = []
	if value is not Array:
		return rows
	for item in value:
		if item is not Dictionary:
			continue
		var body := item as Dictionary
		var speaker := str(body.get("speaker", ""))
		if speaker != "player":
			speaker = "character"
		rows.append({"speaker": speaker, "text": str(body.get("text", ""))})
	return rows


func _trim_log(value) -> Array:
	var rows: Array = []
	if value is Array:
		for item in value:
			if item is Dictionary:
				rows.append((item as Dictionary).duplicate(true))
	if rows.size() > LOG_LIMIT:
		return rows.slice(rows.size() - LOG_LIMIT, rows.size())
	return rows


func _strings(value) -> Array:
	var rows: Array = []
	if value is not Array:
		return rows
	for item in value:
		var text := str(item)
		if text != "":
			rows.append(text)
	return rows


func _known(value, allowed: Dictionary) -> Array:
	var rows: Array = []
	for item in _strings(value):
		if allowed.has(item) and not rows.has(item):
			rows.append(item)
	return rows


func _board_ids(value) -> Array:
	var allowed := {}
	for character_id in _order.keys():
		allowed[str(character_id)] = true
	for evidence_id in _rules.evidence.keys():
		allowed[str(evidence_id)] = true
	return _known(value, allowed)


func _conflict_ids() -> Dictionary:
	var ids := {}
	for row in _conflicts:
		ids[str(row.get("id", ""))] = true
	return ids


func _own_layers(character_id: String, value) -> Array:
	var rows: Array = []
	for layer_id in _strings(value):
		if _layer_owner(layer_id) == character_id and not rows.has(layer_id):
			rows.append(layer_id)
	return rows


func _own_progress(character_id: String, value) -> Dictionary:
	var progress := {}
	if value is not Dictionary:
		return progress
	for layer_id in value:
		var id := str(layer_id)
		if _layer_owner(id) != character_id:
			continue
		var keys: Array = []
		for key in _strings((value as Dictionary).get(layer_id)):
			if _key_known(key) and not keys.has(key):
				keys.append(key)
		progress[id] = keys
	return progress


func _key_known(key: String) -> bool:
	if key.begins_with("evidence:"):
		return _rules.evidence.has(key.trim_prefix("evidence:"))
	if key.begins_with("statement:"):
		return _rules.statements.has(key.trim_prefix("statement:"))
	return false


func _layer_owner(layer_id: String) -> String:
	if not _rules.layers.has(layer_id):
		return ""
	return str((_rules.layers[layer_id] as Dictionary).get("char", ""))


func _own_memory(value) -> Dictionary:
	var memory: Dictionary = value if value is Dictionary else _fresh_memory()
	memory["refuted_legends"] = _known_legends(memory.get("refuted_legends"))
	memory["shown_evidence"] = _known(memory.get("shown_evidence"), _rules.evidence)
	memory["retold_statements"] = _known(memory.get("retold_statements"), _rules.statements)
	memory["presented_conflicts"] = _known(memory.get("presented_conflicts"), _conflict_ids())
	return memory


func _known_legends(value) -> Array:
	var rows: Array = []
	for item in _legends(value):
		var layer_id := str(item.get("layer_id", ""))
		if not _rules.layers.has(layer_id):
			continue
		var keys: Array = []
		for key in item.get("caught_by", []):
			if _key_known(str(key)):
				keys.append(str(key))
		rows.append({"layer_id": layer_id, "caught_by": keys})
	return rows


func apply(state: Dictionary, character_id: String, action: Dictionary) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	if not _order.has(character_id) or not (draft.get("characters") is Dictionary):
		return _result(draft, character_id, [], [], {}, [], [], [], [])
	var card: Dictionary = (draft.get("characters") as Dictionary).get(character_id, {})
	if card.is_empty():
		return _result(draft, character_id, [], [], {}, [], [], [], [])
	var active_at_start: Array = active_layers(draft, character_id).duplicate()
	var shown: Array = []
	var retold: Array = []
	var oral_statements: Array = []
	var oral_evidence: Array = []
	for evidence_id in _as_array(action.get("show")):
		var id := str(evidence_id)
		if not _can_use_evidence(draft, id) or shown.has(id):
			continue
		shown.append(id)
		_grant_evidence(draft, character_id, id, false)
	for statement_id in _as_array(action.get("retell")):
		var id := str(statement_id)
		if not _can_use_statement(draft, id) or retold.has(id):
			continue
		retold.append(id)
		_grant_statement(draft, character_id, id)
	for evidence_id in _as_array(action.get("oral_evidence")):
		var id := str(evidence_id)
		if not _can_use_evidence(draft, id) or shown.has(id) or oral_evidence.has(id):
			continue
		oral_evidence.append(id)
		_grant_evidence(draft, character_id, id, true)
	for statement_id in _as_array(action.get("oral_statements")):
		var id := str(statement_id)
		if not _can_use_statement(draft, id) or retold.has(id) or oral_statements.has(id):
			continue
		oral_statements.append(id)
		_grant_statement(draft, character_id, id)
	var fell := _cascade(draft, character_id)
	var caught: Dictionary = fell.get("caught", {})
	var removed_now: Array = fell.get("removed", [])
	var demand: Array = []
	for evidence_id in oral_evidence:
		if _needs_show(draft, character_id, str(evidence_id)):
			demand.append(str(evidence_id))
	return _result(draft, character_id, active_at_start, removed_now, caught, shown, retold, oral_statements, demand)


## Сколько слоёв снято и сколько предъявлений бьют по ещё живой лжи (DATA_MODEL §4.4, шаг 1).
func pressure_counts(state: Dictionary, character_id: String, turn: Dictionary, action: Dictionary) -> Dictionary:
	var removed := _as_array(turn.get("removed"))
	var active := active_before(state, character_id, removed)
	var broke := {}
	var caught: Dictionary = turn.get("caught", {}) if turn.get("caught") is Dictionary else {}
	for layer_id in caught.keys():
		for key in _as_array(caught[layer_id]):
			broke[str(key)] = true
	var demand := {}
	for evidence_id in _as_array(turn.get("demand_show")):
		demand[str(evidence_id)] = true
	var presentations := 0
	for evidence_id in _as_array(action.get("show")):
		presentations += _presentation_hit(active, "evidence", str(evidence_id), broke)
	for evidence_id in _as_array(action.get("oral_evidence")):
		if demand.has(str(evidence_id)):
			continue
		presentations += _presentation_hit(active, "evidence", str(evidence_id), broke)
	for statement_id in _as_array(action.get("retell")):
		presentations += _presentation_hit(active, "statement", str(statement_id), broke)
	for statement_id in _as_array(action.get("oral_statements")):
		presentations += _presentation_hit(active, "statement", str(statement_id), broke)
	return {"layers": removed.size(), "presentations": presentations}


func active_before(state: Dictionary, character_id: String, removed_now: Array) -> Array:
	var dropped := {}
	for layer_id in removed_now:
		dropped[str(layer_id)] = true
	var before: Array = []
	for layer_id in _removed(state, character_id):
		if not dropped.has(str(layer_id)):
			before.append(layer_id)
	var found: Array = []
	for layer_id in _as_array(_order.get(character_id)):
		if before.has(layer_id):
			continue
		if _ancestors_clear(str(layer_id), before):
			found.append(layer_id)
	return found


func unremovable_layer_ids(character_id: String) -> Array:
	var found: Array = []
	for layer_id in layer_ids(character_id):
		var body := _layer(str(layer_id))
		if not body.is_empty() and body.get("lock") == null:
			found.append(str(layer_id))
	return found


func _presentation_hit(active: Array, field: String, id: String, broke: Dictionary) -> int:
	if id == "":
		return 0
	var key := "%s:%s" % [field, id]
	if broke.has(key):
		return 0
	for layer_id in active:
		if _mentions(_layer(str(layer_id)), field, id):
			return 1
	return 0


func active_layers(state: Dictionary, character_id: String) -> Array:
	var removed := _removed(state, character_id)
	var found: Array = []
	for layer_id in _as_array(_order.get(character_id)):
		if removed.has(layer_id):
			continue
		if _ancestors_clear(str(layer_id), removed):
			found.append(layer_id)
	return found


func world(state: Dictionary, character_id: String) -> Array:
	var items: Array = []
	var hidden: Array = []
	var emitted := {}
	var character: Dictionary = _rules.chars.get(character_id, {})
	for place in _as_array(character.get("timeline")):
		if place is Dictionary:
			_walk_place(items, hidden, emitted, place, state, character_id)
	for fact in _as_array(character.get("facts")):
		if not (fact is Dictionary):
			continue
		var fact_id := str((fact as Dictionary).get("id", ""))
		var cover := _cover(state, character_id, fact_id)
		if cover == "":
			items.append(_truth_item(fact_id, state))
		else:
			_emit_legend(items, hidden, emitted, cover)
	items.append_array(hidden)
	return items


func candidates(state: Dictionary, character_id: String) -> Array:
	var removed := _removed(state, character_id)
	var opened := _id_list(state, "opened_evidence")
	var heard := _id_list(state, "heard_statements")
	var found: Array = []
	var index := {}
	for layer_id in _as_array(_order.get(character_id)):
		if removed.has(layer_id):
			continue
		var body := _layer(str(layer_id))
		var progress := _keys_of(state, character_id, str(layer_id))
		for way in _ways(body):
			for cond in way:
				if not (cond is Dictionary):
					continue
				var card := cond as Dictionary
				if card.has("evidence"):
					var evidence_id := str(card.get("evidence"))
					if not opened.has(evidence_id):
						continue
					if progress.has("evidence:%s" % evidence_id):
						continue
					_push_candidate(found, index, "evidence", evidence_id, card.get("require_show") == true)
				elif card.has("statement"):
					var statement_id := str(card.get("statement"))
					if not heard.has(statement_id):
						continue
					if progress.has("statement:%s" % statement_id):
						continue
					_push_candidate(found, index, "statement", statement_id, false)
	return found


func give(state: Dictionary, character_id: String, evidence_ids: Array) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	var opened: Array = []
	var rejected: Array = []
	var seen := {}
	for evidence_id in evidence_ids:
		var id := str(evidence_id)
		if seen.has(id):
			continue
		seen[id] = true
		if _open_holder(draft, character_id, id):
			opened.append(id)
		else:
			rejected.append(id)
	var feed: Array = []
	for id in opened:
		feed.append({
			"kind": "new_evidence",
			"text": "Новая улика от %s: %s" % [_form(character_id, "short"), _evidence_title(str(id))],
			"evidence_id": str(id),
		})
	return {"state": draft, "opened": opened, "rejected": rejected, "feed": feed}


func hear(state: Dictionary, character_id: String, statement_ids: Array) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	var visible := {}
	for statement_id in _visible_ids(draft, character_id):
		visible[str(statement_id)] = true
	var added: Array = []
	var rejected: Array = []
	var seen := {}
	for statement_id in statement_ids:
		var id := str(statement_id)
		if seen.has(id):
			continue
		seen[id] = true
		if not _can_hear(character_id, id, visible):
			rejected.append(id)
		elif _append_id(draft, "heard_statements", id):
			added.append(id)
	return {"state": draft, "added": added, "rejected": rejected}


func notebook(state: Dictionary) -> Array:
	var rows: Array = []
	for statement_id in _id_list(state, "heard_statements"):
		var id := str(statement_id)
		var refuted := _refuted(state, id)
		rows.append({
			"id": id,
			"character_id": _statement_owner(id),
			"text": statement_quote(id),
			"refuted": refuted,
			"mark": MARK_REFUTED if refuted else "",
		})
	return rows


func assemble(state: Dictionary, left: String, right: String) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	var id := str(_by_pair.get(_pair_key(left, right), ""))
	var description := _conflict_text(id)
	if id == "" or not _side_ready(draft, left) or not _side_ready(draft, right):
		return _assembly(draft, "none", "", NOT_FOUND, "")
	if _id_list(draft, "inconsistencies").has(id):
		return _assembly(draft, "already", id, ALREADY_FOUND, description)
	_append_id(draft, "inconsistencies", id)
	return _assembly(draft, "assembled", id, "", description)


func accuse(state: Dictionary, killer_id: String, motive: String, method: String) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	var flags := _accusation(draft)
	var killer_ok := _killer != "" and killer_id == _killer
	var motive_ok := _option_hit(_motives, motive)
	var method_ok := _option_hit(_methods, method)
	if killer_ok:
		flags["killer_found"] = true
	if motive_ok:
		flags["motive_found"] = true
	if method_ok:
		flags["method_found"] = true
	var solved := bool(flags.get("killer_found")) and bool(flags.get("motive_found")) and bool(flags.get("method_found"))
	return {
		"state": draft,
		"killer_ok": killer_ok,
		"motive_ok": motive_ok,
		"method_ok": method_ok,
		"solved": solved,
	}


## Проходимость, DATA_MODEL §6.2. Все показания текущих картин мира — ключи,
## улика хранителя считается открытой, когда открыт её факт. Это модель редактора,
## не ход игрока: снятие слоя само улику не открывает, её отдаёт give().
func playable() -> Dictionary:
	var state := fresh_state()
	var step := 0
	var stable := false
	while step < 100:
		step += 1
		var changed := false
		for character_id in _order.keys():
			for statement_id in _visible_ids(state, str(character_id)):
				if _append_id(state, "heard_statements", str(statement_id)):
					changed = true
		for evidence_id in _rules.evidence.keys():
			var holder := _holder_fact(str(evidence_id))
			if holder == "" or _id_list(state, "opened_evidence").has(evidence_id):
				continue
			if _fact_open(state, holder) and _append_id(state, "opened_evidence", str(evidence_id)):
				changed = true
		for character_id in _order.keys():
			if _credit_known(state, str(character_id)):
				changed = true
			var fell := _cascade(state, str(character_id))
			if not (fell.get("removed") as Array).is_empty():
				changed = true
		if not changed:
			stable = true
			break
	var stuck_layers: Array = []
	if not stable:
		stuck_layers.append("не сошлось")
	for layer_id in _rules.layers.keys():
		if _layer(str(layer_id)).get("lock") == null:
			continue
		var owner := str((_rules.layers[str(layer_id)] as Dictionary).get("char", ""))
		if not _removed(state, owner).has(layer_id):
			stuck_layers.append(str(layer_id))
	var stuck_evidence: Array = []
	for evidence_id in _rules.evidence.keys():
		if not _id_list(state, "opened_evidence").has(evidence_id):
			stuck_evidence.append(str(evidence_id))
	var stuck_statements: Array = []
	var heard := _id_list(state, "heard_statements")
	for row in _conflicts:
		for side in [str(row.get("a", "")), str(row.get("b", ""))]:
			if _rules.statements.has(side) and not heard.has(side) and not stuck_statements.has(side):
				stuck_statements.append(side)
	var ok_play := stuck_layers.is_empty() and stuck_evidence.is_empty() and stuck_statements.is_empty()
	return {
		"ok": ok_play,
		"stuck_layers": stuck_layers,
		"stuck_evidence": stuck_evidence,
		"stuck_statements": stuck_statements,
	}


func conflicts() -> Array:
	return _conflicts.duplicate(true)


func conflict_text(id: String) -> String:
	return _conflict_text(id)


func finale() -> Dictionary:
	return {
		"killer_id": _killer,
		"motive_options": _motives.duplicate(true),
		"method_options": _methods.duplicate(true),
	}


func side_kind(id: String) -> String:
	if _rules.statements.has(id):
		return "statement"
	if _rules.evidence.has(id):
		return "evidence"
	return ""


func layer_ids(character_id: String) -> Array:
	return _as_array(_order.get(character_id)).duplicate()


func layer_body(layer_id: String) -> Dictionary:
	return _layer(layer_id)


func covers(layer_id: String, element_id: String) -> bool:
	if not _rules.layers.has(layer_id):
		return false
	var cov = (_rules.layers[layer_id] as Dictionary).get("cov", {})
	return cov is Dictionary and (cov as Dictionary).has(element_id)


func element_ids(character_id: String) -> Array:
	var found: Array = []
	for element_id in _truth.keys():
		if str((_truth[element_id] as Dictionary).get("char", "")) == character_id:
			found.append(element_id)
	return found


func element_kind(element_id: String) -> String:
	return str((_truth.get(element_id, {}) as Dictionary).get("kind", ""))


func element_text(element_id: String) -> String:
	return str((_truth.get(element_id, {}) as Dictionary).get("text", ""))


func element_details(element_id: String) -> String:
	return str((_truth.get(element_id, {}) as Dictionary).get("details", ""))


func statement_quote(statement_id: String) -> String:
	if not _rules.statements.has(statement_id):
		return ""
	var row: Dictionary = _rules.statements[statement_id]
	if row.get("substitution", false):
		return "%s: %s" % [_clock(int(row.get("from", 0))), str(row.get("text", ""))]
	if row.get("layer", false):
		return _legend_quote(statement_id)
	var kind := str(row.get("kind", ""))
	if kind == "fact":
		return str(row.get("text", ""))
	if kind == "event":
		return "%s: %s" % [_clock(int(row.get("from", 0))), str(row.get("text", ""))]
	return "%s: %s" % [_span(int(row.get("from", 0)), int(row.get("to", 0))), str(row.get("text", ""))]


func _cascade(state: Dictionary, character_id: String) -> Dictionary:
	var caught := {}
	var removed_now: Array = []
	var guard := 0
	while guard < 64:
		guard += 1
		var pick := ""
		var keys: Array = []
		for layer_id in active_layers(state, character_id):
			var matched = _matched_way(_layer(layer_id), _keys_of(state, character_id, layer_id))
			if matched == null:
				continue
			pick = layer_id
			keys = matched
			break
		if pick == "":
			break
		_remove_layer(state, character_id, pick)
		removed_now.append(pick)
		caught[pick] = keys
	return {"removed": removed_now, "caught": caught}


func _credit_known(state: Dictionary, character_id: String) -> bool:
	var added := false
	for evidence_id in _id_list(state, "opened_evidence"):
		if _grant_evidence(state, character_id, str(evidence_id), false):
			added = true
	for statement_id in _id_list(state, "heard_statements"):
		if _grant_statement(state, character_id, str(statement_id)):
			added = true
	return added


func _open_holder(state: Dictionary, character_id: String, evidence_id: String) -> bool:
	if not _rules.evidence.has(evidence_id):
		return false
	var fact := _holder_fact(evidence_id)
	if fact == "" or _fact_owner(fact) != character_id:
		return false
	if not _fact_open(state, fact):
		return false
	return _append_id(state, "opened_evidence", evidence_id)


func _can_hear(character_id: String, statement_id: String, visible: Dictionary) -> bool:
	if not _rules.statements.has(statement_id):
		return false
	if _statement_owner(statement_id) != character_id:
		return false
	if not visible.has(statement_id):
		return false
	return _important(statement_id)


func _important(statement_id: String) -> bool:
	if not _rules.statements.has(statement_id):
		return false
	var row: Dictionary = _rules.statements[statement_id]
	if row.get("substitution", false) == true or row.get("layer", false) == true:
		return true
	if _cited.has(statement_id):
		return true
	return row.get("notebook", false) == true


func _visible_ids(state: Dictionary, character_id: String) -> Array:
	var found: Array = []
	for item in world(state, character_id):
		if not (item is Dictionary):
			continue
		var body := item as Dictionary
		if str(body.get("role", "")) == "hidden":
			continue
		var id := str(body.get("id", ""))
		if id != "" and _rules.statements.has(id) and not found.has(id):
			found.append(id)
	return found


func _refuted(state: Dictionary, statement_id: String) -> bool:
	if not _rules.statements.has(statement_id):
		return false
	var row: Dictionary = _rules.statements[statement_id]
	var layer_id := ""
	if row.get("substitution", false) == true:
		layer_id = str(row.get("layer", ""))
	elif row.get("layer", false) == true:
		layer_id = statement_id
	else:
		return false
	return _removed(state, str(row.get("char", ""))).has(layer_id)


func _side_ready(state: Dictionary, id: String) -> bool:
	if _rules.statements.has(id):
		return _id_list(state, "heard_statements").has(id)
	if _rules.evidence.has(id):
		return _id_list(state, "opened_evidence").has(id)
	return false


func _assembly(state: Dictionary, status: String, id: String, message: String, description: String) -> Dictionary:
	return {
		"state": state,
		"status": status,
		"id": id,
		"message": message,
		"description": description,
	}


func _accusation(state: Dictionary) -> Dictionary:
	var value = state.get("accusation")
	if value is Dictionary:
		var flags := value as Dictionary
		for key in ["killer_found", "motive_found", "method_found"]:
			if not flags.has(key):
				flags[key] = false
		return flags
	var created := {"killer_found": false, "motive_found": false, "method_found": false}
	state["accusation"] = created
	return created


func _option_hit(options: Array, text: String) -> bool:
	var picked := text.strip_edges()
	if picked == "":
		return false
	for option in options:
		if not (option is Dictionary):
			continue
		var body := option as Dictionary
		if str(body.get("text", "")).strip_edges() != picked:
			continue
		if body.get("correct", false) == true:
			return true
	return false


func _fact_open(state: Dictionary, fact_id: String) -> bool:
	if str((_truth.get(fact_id, {}) as Dictionary).get("kind", "")) != "fact":
		return false
	return _cover(state, _fact_owner(fact_id), fact_id) == ""


func _fact_owner(fact_id: String) -> String:
	return str((_truth.get(fact_id, {}) as Dictionary).get("char", ""))


func _holder_fact(evidence_id: String) -> String:
	var holder = (_rules.evidence.get(evidence_id, {}) as Dictionary).get("holder_fact")
	if holder == null:
		return ""
	return str(holder)


func _append_id(state: Dictionary, key: String, id: String) -> bool:
	var list := _ensure_list(state, key)
	if list.has(id):
		return false
	list.append(id)
	return true


func _ensure_list(state: Dictionary, key: String) -> Array:
	var value = state.get(key)
	if value is Array:
		return value
	var created: Array = []
	state[key] = created
	return created


func _pair_key(left: String, right: String) -> String:
	if left <= right:
		return "%s\n%s" % [left, right]
	return "%s\n%s" % [right, left]


func _conflict_text(id: String) -> String:
	for row in _conflicts:
		if str((row as Dictionary).get("id", "")) == id:
			return str((row as Dictionary).get("description", ""))
	return ""


func _index_conflicts() -> void:
	_conflicts = []
	_by_pair = {}
	for row in _as_array(_rules.data.get("conflicts")):
		if not (row is Dictionary):
			continue
		var body := row as Dictionary
		var left := str(body.get("a", ""))
		var right := str(body.get("b", ""))
		var id := str(body.get("id", ""))
		var packed := {"id": id, "a": left, "b": right, "description": str(body.get("description", ""))}
		_conflicts.append(packed)
		_by_pair[_pair_key(left, right)] = id


func _index_finale() -> void:
	var finale = _rules.data.get("finale")
	if not (finale is Dictionary):
		return
	var body := finale as Dictionary
	_killer = str(body.get("killer_id", ""))
	_motives = _option_rows(body.get("motive_options"))
	_methods = _option_rows(body.get("method_options"))


func _option_rows(rows) -> Array:
	var found: Array = []
	for row in _as_array(rows):
		if not (row is Dictionary):
			continue
		var body := row as Dictionary
		found.append({
			"text": str(body.get("text", "")),
			"correct": body.get("correct", false) == true,
		})
	return found


func _cite_statements() -> void:
	_cited = {}
	for layer_id in _rules.layers.keys():
		for way in _ways(_layer(str(layer_id))):
			for cond in way:
				if cond is Dictionary and (cond as Dictionary).has("statement"):
					_cited[str((cond as Dictionary).get("statement"))] = true
	for row in _conflicts:
		if not (row is Dictionary):
			continue
		for side in [str((row as Dictionary).get("a", "")), str((row as Dictionary).get("b", ""))]:
			if _rules.statements.has(side):
				_cited[side] = true


func _index_character(character: Dictionary) -> void:
	var character_id := str(character.get("id", ""))
	if character_id == "":
		return
	var order: Array = []
	_walk_order(order, _as_array(character.get("layers")))
	_order[character_id] = order
	for place in _as_array(character.get("timeline")):
		if not (place is Dictionary):
			continue
		var place_body := place as Dictionary
		_remember(place_body, "place", str(place_body.get("place", "")), character_id)
		for activity in _as_array(place_body.get("activities")):
			if not (activity is Dictionary):
				continue
			var activity_body := activity as Dictionary
			_remember(activity_body, "activity", str(activity_body.get("text", "")), character_id)
			for event in _as_array(activity_body.get("events")):
				if event is Dictionary:
					_remember(event, "event", str((event as Dictionary).get("text", "")), character_id)
	for fact in _as_array(character.get("facts")):
		if fact is Dictionary:
			_remember(fact, "fact", str((fact as Dictionary).get("text", "")), character_id)


func _remember(body: Dictionary, kind: String, text: String, character_id: String) -> void:
	var element_id := str(body.get("id", ""))
	if element_id == "":
		return
	var details = body.get("details", "")
	_truth[element_id] = {
		"kind": kind,
		"text": text,
		"details": str(details) if typeof(details) == TYPE_STRING else "",
		"char": character_id,
	}


func _walk_order(order: Array, layers: Array) -> void:
	for layer in layers:
		if not (layer is Dictionary):
			continue
		var body := layer as Dictionary
		order.append(str(body.get("id", "")))
		_walk_order(order, _as_array(body.get("sub_layers")))


func _walk_place(items: Array, hidden: Array, emitted: Dictionary, place: Dictionary, state: Dictionary, character_id: String) -> void:
	var place_id := str(place.get("id", ""))
	var cover := _cover(state, character_id, place_id)
	if cover != "":
		_emit_legend(items, hidden, emitted, cover)
		for event_id in _event_ids(place):
			_emit_event(items, hidden, emitted, event_id, cover, state)
		return
	items.append(_truth_item(place_id, state))
	for activity in _as_array(place.get("activities")):
		if not (activity is Dictionary):
			continue
		var activity_body := activity as Dictionary
		var activity_id := str(activity_body.get("id", ""))
		var activity_cover := _cover(state, character_id, activity_id)
		if activity_cover != "":
			_emit_legend(items, hidden, emitted, activity_cover)
			for event in _as_array(activity_body.get("events")):
				if event is Dictionary:
					_emit_event(items, hidden, emitted, str((event as Dictionary).get("id", "")), activity_cover, state)
			continue
		items.append(_truth_item(activity_id, state))
		for event in _as_array(activity_body.get("events")):
			if not (event is Dictionary):
				continue
			var event_id := str((event as Dictionary).get("id", ""))
			var event_cover := _cover(state, character_id, event_id)
			if event_cover == "":
				items.append(_truth_item(event_id, state))
			else:
				_emit_event(items, hidden, emitted, event_id, event_cover, state)


func _event_ids(place: Dictionary) -> Array:
	var found: Array = []
	for activity in _as_array(place.get("activities")):
		if not (activity is Dictionary):
			continue
		for event in _as_array((activity as Dictionary).get("events")):
			if event is Dictionary:
				found.append(str((event as Dictionary).get("id", "")))
	return found


func _emit_event(items: Array, hidden: Array, emitted: Dictionary, event_id: String, layer_id: String, state: Dictionary) -> void:
	var body := _layer(layer_id)
	var kind := str((body.get("target", {}) as Dictionary).get("type", "")) if body.get("target") is Dictionary else ""
	if kind == "event" or kind == "fact":
		_emit_legend(items, hidden, emitted, layer_id)
		return
	var mode := _event_mode(body, event_id)
	if mode == "keep":
		items.append(_truth_item(event_id, state))
	elif mode == "replace":
		items.append(_substitution_item(layer_id, event_id, body))


func _emit_legend(items: Array, hidden: Array, emitted: Dictionary, layer_id: String) -> void:
	if emitted.has(layer_id):
		return
	emitted[layer_id] = true
	var body := _layer(layer_id)
	var legend = body.get("legend", {})
	var hiding: bool = legend is Dictionary and (legend as Dictionary).get("hide") == true
	var item := _legend_item(layer_id, body, hiding)
	if hiding:
		hidden.append(item)
	else:
		items.append(item)


func _truth_item(element_id: String, state: Dictionary) -> Dictionary:
	var info: Dictionary = _truth.get(element_id, {})
	var item := _blank_item()
	item["id"] = element_id
	item["role"] = "truth"
	item["kind"] = str(info.get("kind", ""))
	item["text"] = str(info.get("text", ""))
	item["details"] = str(info.get("details", ""))
	item["source_id"] = element_id
	var elem: Dictionary = _rules.elem.get(element_id, {})
	if elem.has("f"):
		item["from_min"] = elem.get("f")
		item["to_min"] = elem.get("t", elem.get("f"))
	if str(info.get("kind", "")) == "fact" and _holders.has(element_id):
		var holder: Dictionary = _holders[element_id]
		item["holder"] = {
			"id": str(holder.get("id", "")),
			"title": str(holder.get("title", "")),
			"opened": _id_list(state, "opened_evidence").has(holder.get("id")),
		}
	return item


func _legend_item(layer_id: String, body: Dictionary, hiding: bool) -> Dictionary:
	var legend: Dictionary = body.get("legend", {}) if body.get("legend") is Dictionary else {}
	var target: Dictionary = body.get("target", {}) if body.get("target") is Dictionary else {}
	var kind := str(target.get("type", ""))
	var span: Array = _legend_span(body)
	var item := _blank_item()
	item["id"] = layer_id
	item["role"] = "hidden" if hiding else "legend"
	item["kind"] = kind
	item["text"] = "" if hiding else str(legend.get("text", ""))
	item["place"] = "" if hiding or kind != "place" else str(legend.get("place", ""))
	item["details"] = "" if hiding else _text(legend.get("details", ""))
	item["lie_motive"] = _text(body.get("lie_motive", ""))
	item["weak_spots"] = _text(legend.get("weak_spots", ""))
	item["unremovable"] = body.get("lock") == null
	item["from_min"] = span[0]
	item["to_min"] = span[1]
	return item


func _substitution_item(layer_id: String, event_id: String, body: Dictionary) -> Dictionary:
	var text := ""
	var details := ""
	for row in _as_array(body.get("inner_events")):
		if not (row is Dictionary) or str((row as Dictionary).get("event_id", "")) != event_id:
			continue
		text = str((row as Dictionary).get("text", ""))
		details = _text((row as Dictionary).get("details", ""))
	var elem: Dictionary = _rules.elem.get(event_id, {})
	var item := _blank_item()
	item["id"] = "%s/%s" % [layer_id, event_id]
	item["role"] = "substitution"
	item["kind"] = "event"
	item["text"] = text
	item["details"] = details
	if elem.has("f"):
		item["from_min"] = elem.get("f")
		item["to_min"] = elem.get("f")
	return item


func _blank_item() -> Dictionary:
	return {
		"id": "",
		"role": "",
		"kind": "",
		"text": "",
		"place": "",
		"details": "",
		"lie_motive": "",
		"weak_spots": "",
		"unremovable": false,
		"from_min": null,
		"to_min": null,
		"holder": null,
		"source_id": "",
	}


func _result(state: Dictionary, character_id: String, active_at_start: Array, removed_now: Array, caught: Dictionary, shown: Array, button_retold: Array, oral_statements: Array, demand: Array) -> Dictionary:
	var removed_active: Array = []
	var cascade_only: Array = []
	var refuted: Array = []
	for layer_id in removed_now:
		if active_at_start.has(layer_id):
			removed_active.append(layer_id)
			refuted.append({
				"layer_id": layer_id,
				"caught_by": caught.get(layer_id, []),
			})
		else:
			cascade_only.append(layer_id)
	return {
		"state": state,
		"character_id": character_id,
		"removed": removed_now,
		"removed_active": removed_active,
		"cascade_only": cascade_only,
		"refuted_legends": refuted,
		"demand_show": demand,
		"turn_event": _turn_lines(shown, button_retold + oral_statements, demand, refuted),
		"feed": _feed_lines(character_id, shown, button_retold, removed_active),
		"world": world(state, character_id),
		"active_layers": active_layers(state, character_id),
		"needs_actor_repeat": not removed_active.is_empty() or not demand.is_empty(),
		"caught": caught,
	}


func _feed_lines(character_id: String, shown: Array, retold: Array, removed_active: Array) -> Array:
	var lines: Array = []
	for evidence_id in shown:
		lines.append({
			"kind": "shown",
			"text": "Вы показали: %s" % _evidence_title(str(evidence_id)),
			"layer_id": "",
		})
	for statement_id in retold:
		var owner := _statement_owner(str(statement_id))
		lines.append({
			"kind": "retold",
			"text": "Вы пересказали слова %s: „%s“" % [_form(owner, "gen"), statement_quote(str(statement_id))],
			"layer_id": "",
		})
	var plain := false
	for layer_id in removed_active:
		var note := _break_note(str(layer_id))
		if note == "":
			plain = true
			continue
		lines.append({"kind": "lie_broken", "text": note, "layer_id": str(layer_id)})
	if plain:
		lines.append({"kind": "lie_broken", "text": _changed_line(character_id), "layer_id": ""})
	return lines


func _turn_lines(shown: Array, retold: Array, demand: Array, refuted: Array) -> Array:
	var lines: Array = []
	for evidence_id in shown:
		lines.append("Следователь показывает тебе улику „%s“: %s" % [_evidence_title(str(evidence_id)), _evidence_full(str(evidence_id))])
	for statement_id in retold:
		var owner := _statement_owner(str(statement_id))
		lines.append("Следователь пересказывает слова %s: „%s“" % [_character_name(owner), statement_quote(str(statement_id))])
	for evidence_id in demand:
		lines.append("Следователь упомянул улику „%s“ только на словах. Ты не веришь на слово: потребуй показать" % _evidence_title(str(evidence_id)))
	for row in refuted:
		if not (row is Dictionary):
			continue
		lines.append(_refuted_line(str((row as Dictionary).get("layer_id", "")), _as_array((row as Dictionary).get("caught_by"))))
	return lines


func _refuted_line(layer_id: String, keys: Array) -> String:
	var body := _layer(layer_id)
	var legend: Dictionary = body.get("legend", {}) if body.get("legend") is Dictionary else {}
	var caught := _caught_phrase(keys)
	if legend.get("hide") == true:
		return "Ты скрывал то, что теперь известно: тебя поймали на %s. Теперь ты знаешь о себе то, что в картине мира. Перейди к новой версии естественно, помня, что раньше об этом молчал." % caught
	return "Твоя версия „%s“ опровергнута: тебя поймали на %s. Теперь ты знаешь о себе то, что в картине мира. Перейди к новой версии естественно, помня, что раньше говорил другое." % [str(legend.get("text", "")), caught]


func _caught_phrase(keys: Array) -> String:
	var parts: Array = []
	for key in keys:
		var text := str(key)
		if text.begins_with("evidence:"):
			parts.append("улике „%s“" % _evidence_title(text.trim_prefix("evidence:")))
		elif text.begins_with("statement:"):
			var statement_id := text.trim_prefix("statement:")
			var owner := _statement_owner(statement_id)
			parts.append("словах %s: „%s“" % [_character_name(owner), statement_quote(statement_id)])
	var packed := PackedStringArray()
	for part in parts:
		packed.append(str(part))
	return " и ".join(packed)


func _changed_line(character_id: String) -> String:
	var character: Dictionary = _rules.chars.get(character_id, {})
	var verb := "изменила" if str(character.get("gender", "")) == "female" else "изменил"
	return "%s %s показания" % [_form(character_id, "short"), verb]


func _break_note(layer_id: String) -> String:
	return _text(_layer(layer_id).get("break_note", "")).strip_edges()


func _grant_evidence(state: Dictionary, character_id: String, evidence_id: String, oral: bool) -> bool:
	var added := false
	for layer_id in _as_array(_order.get(character_id)):
		if _removed(state, character_id).has(layer_id):
			continue
		var body := _layer(str(layer_id))
		if not _mentions(body, "evidence", evidence_id):
			continue
		if oral and _require_show(body, evidence_id):
			continue
		if _add_key(state, character_id, str(layer_id), "evidence:%s" % evidence_id):
			added = true
	return added


func _grant_statement(state: Dictionary, character_id: String, statement_id: String) -> bool:
	var added := false
	for layer_id in _as_array(_order.get(character_id)):
		if _removed(state, character_id).has(layer_id):
			continue
		if _mentions(_layer(str(layer_id)), "statement", statement_id):
			if _add_key(state, character_id, str(layer_id), "statement:%s" % statement_id):
				added = true
	return added


func _needs_show(state: Dictionary, character_id: String, evidence_id: String) -> bool:
	for layer_id in _as_array(_order.get(character_id)):
		if _removed(state, character_id).has(layer_id):
			continue
		var body := _layer(str(layer_id))
		if not _mentions(body, "evidence", evidence_id) or not _require_show(body, evidence_id):
			continue
		if not _keys_of(state, character_id, str(layer_id)).has("evidence:%s" % evidence_id):
			return true
	return false


func _remove_layer(state: Dictionary, character_id: String, layer_id: String) -> void:
	var card: Dictionary = (state.get("characters") as Dictionary)[character_id]
	var removed: Array = card.get("removed_layers", [])
	if not removed.has(layer_id):
		removed.append(layer_id)
	card["removed_layers"] = removed
	var progress: Dictionary = card.get("lock_progress", {})
	progress.erase(layer_id)
	card["lock_progress"] = progress


func _add_key(state: Dictionary, character_id: String, layer_id: String, key: String) -> bool:
	var card: Dictionary = (state.get("characters") as Dictionary)[character_id]
	var progress: Dictionary = card.get("lock_progress", {})
	var keys: Array = progress.get(layer_id, []) if progress.get(layer_id) is Array else []
	if keys.has(key):
		return false
	keys.append(key)
	progress[layer_id] = keys
	card["lock_progress"] = progress
	return true


func _matched_way(body: Dictionary, progress: Array):
	var lock = body.get("lock")
	if lock == null or not (lock is Array):
		return null
	for way in lock:
		if not (way is Array) or (way as Array).is_empty():
			continue
		var keys: Array = []
		var complete := true
		for cond in way:
			if not (cond is Dictionary):
				complete = false
				break
			var key := _cond_key(cond)
			if key == "" or not progress.has(key):
				complete = false
				break
			keys.append(key)
		if complete:
			return keys
	return null


func _cond_key(cond: Dictionary) -> String:
	if cond.has("evidence"):
		return "evidence:%s" % str(cond.get("evidence"))
	if cond.has("statement"):
		return "statement:%s" % str(cond.get("statement"))
	return ""


func _mentions(body: Dictionary, field: String, id: String) -> bool:
	for way in _ways(body):
		for cond in way:
			if cond is Dictionary and str((cond as Dictionary).get(field, "")) == id and (cond as Dictionary).has(field):
				return true
	return false


func _require_show(body: Dictionary, evidence_id: String) -> bool:
	for way in _ways(body):
		for cond in way:
			if cond is Dictionary and str((cond as Dictionary).get("evidence", "")) == evidence_id and (cond as Dictionary).has("evidence"):
				return (cond as Dictionary).get("require_show", false) == true
	return false


func _ways(body: Dictionary) -> Array:
	var lock = body.get("lock")
	if lock is Array:
		return lock
	return []


func _event_mode(body: Dictionary, event_id: String) -> String:
	for row in _as_array(body.get("inner_events")):
		if not (row is Dictionary) or str((row as Dictionary).get("event_id", "")) != event_id:
			continue
		var card := row as Dictionary
		if card.get("keep") == true:
			return "keep"
		if card.has("text"):
			return "replace"
		return "hide"
	if str(body.get("events_default", "hide")) == "keep":
		return "keep"
	return "hide"


func _cover(state: Dictionary, character_id: String, element_id: String) -> String:
	for layer_id in active_layers(state, character_id):
		if covers(str(layer_id), element_id):
			return str(layer_id)
	return ""


func _ancestors_clear(layer_id: String, removed: Array) -> bool:
	if not _rules.layers.has(layer_id):
		return false
	var parent = (_rules.layers[layer_id] as Dictionary).get("parent")
	while parent != null and str(parent) != "":
		if not removed.has(parent):
			return false
		if not _rules.layers.has(parent):
			return false
		parent = (_rules.layers[parent] as Dictionary).get("parent")
	return true


func _legend_quote(layer_id: String) -> String:
	if not _rules.layers.has(layer_id):
		return ""
	var body := _layer(layer_id)
	var legend: Dictionary = body.get("legend", {}) if body.get("legend") is Dictionary else {}
	var target: Dictionary = body.get("target", {}) if body.get("target") is Dictionary else {}
	var kind := str(target.get("type", ""))
	var ids := _as_array(target.get("ids"))
	var text := str(legend.get("text", ""))
	if kind == "fact" or ids.is_empty():
		return text
	var start := int((_rules.elem.get(ids[0], {}) as Dictionary).get("f", 0))
	if kind == "event":
		return "%s: %s" % [_clock(start), text]
	var finish := int((_rules.elem.get(ids[ids.size() - 1], {}) as Dictionary).get("t", start))
	if kind == "place":
		return "%s: %s — %s" % [_span(start, finish), str(legend.get("place", "")), text]
	return "%s: %s" % [_span(start, finish), text]


func _legend_span(body: Dictionary) -> Array:
	var target: Dictionary = body.get("target", {}) if body.get("target") is Dictionary else {}
	var kind := str(target.get("type", ""))
	var ids := _as_array(target.get("ids"))
	if kind == "fact" or ids.is_empty() or not _rules.elem.has(ids[0]):
		return [null, null]
	var first: Dictionary = _rules.elem[ids[0]]
	if kind == "event":
		return [first.get("f"), first.get("f")]
	var last: Dictionary = _rules.elem.get(ids[ids.size() - 1], first)
	return [first.get("f"), last.get("t", first.get("f"))]


func window_label() -> String:
	return "%s–%s" % [_clock(_rules.t1), _clock(_rules.t2)]


func format_minute(minute) -> String:
	if minute == null:
		return ""
	return _clock(int(minute))


func format_span(start, finish) -> String:
	if start == null:
		return ""
	if finish == null:
		return _clock(int(start))
	return _span(int(start), int(finish))


func _clock(minute: int) -> String:
	if _long_window():
		return "день %d, %s" % [_day(minute), _hm(minute)]
	return _hm(minute)


func _span(start: int, finish: int) -> String:
	if not _long_window():
		return "%s–%s" % [_hm(start), _hm(finish)]
	if _day(start) == _day(finish):
		return "день %d, %s–%s" % [_day(start), _hm(start), _hm(finish)]
	return "%s–%s" % [_clock(start), _clock(finish)]


func _long_window() -> bool:
	return _rules.t2 - _rules.t1 > 1440


func _day(minute: int) -> int:
	return int(minute / 1440.0) + 1


func _hm(minute: int) -> String:
	var clock := minute % 1440
	return "%02d:%02d" % [int(clock / 60.0), clock % 60]


func _layer(layer_id: String) -> Dictionary:
	if not _rules.layers.has(layer_id):
		return {}
	var stored: Dictionary = _rules.layers[layer_id]
	if stored.get("L") is Dictionary:
		return stored.get("L")
	return {}


func _keys_of(state: Dictionary, character_id: String, layer_id: String) -> Array:
	var card := _card(state, character_id)
	var progress = card.get("lock_progress", {})
	if not (progress is Dictionary):
		return []
	var keys = (progress as Dictionary).get(layer_id, [])
	if keys is Array:
		return keys
	return []


func _removed(state: Dictionary, character_id: String) -> Array:
	var removed = _card(state, character_id).get("removed_layers", [])
	if removed is Array:
		return removed
	return []


func _card(state: Dictionary, character_id: String) -> Dictionary:
	var characters = state.get("characters", {})
	if characters is Dictionary and (characters as Dictionary).get(character_id) is Dictionary:
		return (characters as Dictionary).get(character_id)
	return {}


func _can_use_evidence(state: Dictionary, evidence_id: String) -> bool:
	return _rules.evidence.has(evidence_id) and _id_list(state, "opened_evidence").has(evidence_id)


func _can_use_statement(state: Dictionary, statement_id: String) -> bool:
	return _rules.statements.has(statement_id) and _id_list(state, "heard_statements").has(statement_id)


func _id_list(state: Dictionary, key: String) -> Array:
	var value = state.get(key, [])
	if value is Array:
		return value
	return []


func _push_candidate(found: Array, index: Dictionary, kind: String, id: String, require_show: bool) -> void:
	if index.has(id):
		if require_show:
			(index[id] as Dictionary)["require_show"] = true
		return
	var item := {
		"kind": kind,
		"id": id,
		"require_show": require_show,
		"title": "",
		"text": "",
		"speaker": "",
	}
	if kind == "evidence":
		item["title"] = _evidence_title(id)
		item["text"] = _evidence_short(id)
	else:
		item["text"] = statement_quote(id)
		item["speaker"] = _character_name(_statement_owner(id))
	index[id] = item
	found.append(item)


func _statement_owner(statement_id: String) -> String:
	if not _rules.statements.has(statement_id):
		return ""
	return str((_rules.statements[statement_id] as Dictionary).get("char", ""))


func _evidence_title(evidence_id: String) -> String:
	return str((_rules.evidence.get(evidence_id, {}) as Dictionary).get("title", ""))


func _evidence_full(evidence_id: String) -> String:
	return str((_rules.evidence.get(evidence_id, {}) as Dictionary).get("full_text", ""))


func _evidence_short(evidence_id: String) -> String:
	return str((_rules.evidence.get(evidence_id, {}) as Dictionary).get("short_description", ""))


func _character_name(character_id: String) -> String:
	var character: Dictionary = _rules.chars.get(character_id, {})
	var name := str(character.get("name", "")).strip_edges()
	if name == "":
		return character_id
	return name


func _form(character_id: String, key: String) -> String:
	var character: Dictionary = _rules.chars.get(character_id, {})
	var forms = character.get("name_forms", {})
	if forms is Dictionary:
		var value := str((forms as Dictionary).get(key, "")).strip_edges()
		if value != "":
			return value
	return _character_name(character_id)


func _text(value) -> String:
	if typeof(value) == TYPE_STRING:
		return value
	return ""


func _as_array(value) -> Array:
	if value is Array:
		return value
	return []


func opened_evidence_ids(state: Dictionary) -> Array:
	return _id_list(state, "opened_evidence").duplicate()


func evidence_info(evidence_id: String) -> Dictionary:
	if not _rules.evidence.has(evidence_id):
		return {}
	var body: Dictionary = _rules.evidence[evidence_id]
	return {
		"id": evidence_id,
		"title": str(body.get("title", "")),
		"type": str(body.get("type", "")),
		"short_description": _evidence_short(evidence_id),
		"full_text": _evidence_full(evidence_id),
	}


func character_form(character_id: String, key: String) -> String:
	return _form(character_id, key)


func evidence_audience(state: Dictionary, evidence_id: String) -> Array:
	var names: Array = []
	var seen := {}
	for character_id in _order.keys():
		var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
		var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
		var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
		for item in _as_array(memory.get("shown_evidence")):
			if str(item) != evidence_id or seen.has(character_id):
				continue
			seen[character_id] = true
			names.append(_form(str(character_id), "dat"))
	return names


func visible_statement_ids(state: Dictionary, character_id: String) -> Array:
	var found: Array = []
	for statement_id in _visible_ids(state, character_id):
		if _important(str(statement_id)):
			found.append(str(statement_id))
	return found


func dev_open_all_evidence(state: Dictionary) -> Dictionary:
	var draft: Dictionary = state.duplicate(true)
	var added: Array = []
	for evidence_id in _rules.evidence.keys():
		if _append_id(draft, "opened_evidence", str(evidence_id)):
			added.append(str(evidence_id))
	return {"state": draft, "added": added}
