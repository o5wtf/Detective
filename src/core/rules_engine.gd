class_name RulesEngine
extends RefCounted
## Ядро правил v2: активные слои, засчитывание, каскад, картина мира,
## строки «ложь сломана» и кандидаты судьи. Сети и экранов нет.
## Улики у хранителя, блокнот, несостыковки и обвинение — шаг 3б.

const CASE_PATH := "res://cases/blue_siren.json"

var ok := false
var _rules: CaseRules
var _truth := {}
var _order := {}
var _holders := {}


static func load_path(path: String = CASE_PATH) -> RulesEngine:
	var loaded := CaseLoader.load_path(path)
	return RulesEngine.new(loaded.get("data", {}))


func _init(data: Dictionary) -> void:
	_rules = CaseRules.new()
	var file_id := str(data.get("id", ""))
	var issues: Array = _rules.check(data, file_id)
	ok = issues.is_empty() and not _rules.skipped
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
		characters[character_id] = {"removed_layers": [], "lock_progress": {}}
	var opened: Array = []
	for evidence_id in _rules.evidence.keys():
		var body: Dictionary = _rules.evidence[evidence_id]
		var holder = body.get("holder_fact")
		if holder == null or str(holder) == "":
			opened.append(evidence_id)
	return {
		"opened_evidence": opened,
		"heard_statements": [],
		"characters": characters,
	}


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
	var caught := {}
	var removed_now: Array = []
	var guard := 0
	while guard < 64:
		guard += 1
		var pick := ""
		var keys: Array = []
		for layer_id in active_layers(draft, character_id):
			var matched = _matched_way(_layer(layer_id), _keys_of(draft, character_id, layer_id))
			if matched == null:
				continue
			pick = layer_id
			keys = matched
			break
		if pick == "":
			break
		_remove_layer(draft, character_id, pick)
		removed_now.append(pick)
		caught[pick] = keys
	var demand: Array = []
	for evidence_id in oral_evidence:
		if _needs_show(draft, character_id, str(evidence_id)):
			demand.append(str(evidence_id))
	return _result(draft, character_id, active_at_start, removed_now, caught, shown, retold, oral_statements, demand)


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


func _grant_evidence(state: Dictionary, character_id: String, evidence_id: String, oral: bool) -> void:
	for layer_id in _as_array(_order.get(character_id)):
		if _removed(state, character_id).has(layer_id):
			continue
		var body := _layer(str(layer_id))
		if not _mentions(body, "evidence", evidence_id):
			continue
		if oral and _require_show(body, evidence_id):
			continue
		_add_key(state, character_id, str(layer_id), "evidence:%s" % evidence_id)


func _grant_statement(state: Dictionary, character_id: String, statement_id: String) -> void:
	for layer_id in _as_array(_order.get(character_id)):
		if _removed(state, character_id).has(layer_id):
			continue
		if _mentions(_layer(str(layer_id)), "statement", statement_id):
			_add_key(state, character_id, str(layer_id), "statement:%s" % statement_id)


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


func _add_key(state: Dictionary, character_id: String, layer_id: String, key: String) -> void:
	var card: Dictionary = (state.get("characters") as Dictionary)[character_id]
	var progress: Dictionary = card.get("lock_progress", {})
	var keys: Array = progress.get(layer_id, []) if progress.get(layer_id) is Array else []
	if not keys.has(key):
		keys.append(key)
	progress[layer_id] = keys
	card["lock_progress"] = progress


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
