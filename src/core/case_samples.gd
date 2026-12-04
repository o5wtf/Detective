class_name CaseSamples
extends RefCounted
## Сломанные копии «Синей сирены» в памяти: по одной ошибке на правило §6.1.
## На планшете их показывает «Служебное», в репозиторий отдельные файлы не кладутся.

const SOURCE := "res://cases/blue_siren.json"

static var _raw: Variant = null


static func base() -> Dictionary:
	if _raw == null:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
		_raw = parsed if parsed is Dictionary else {}
	return (_raw as Dictionary).duplicate(true)


static func without_schema() -> Dictionary:
	var data := base()
	data.erase("schema_version")
	return data


static func broken() -> Array:
	var rows: Array = []
	for code in [
		"schema", "language", "missing", "bad_type", "empty", "bad_id", "dup_id", "file_id",
		"gender", "emotion", "profanity", "tts_voice", "bad_time", "window", "time_outside",
		"time_order", "overlap", "activity_outside", "event_time", "event_order",
		"target_type", "target_owner", "target_kind", "target_count", "target_place",
		"target_order", "target_span", "legend_form", "inner_wrong", "inner_outside",
		"inner_dup", "inner_form", "events_default", "coverage", "layer_overlap",
		"null_sublayers", "empty_lock", "empty_way", "lock_shape", "lock_evidence",
		"lock_missing", "lock_own", "lock_hidden", "require_show", "require_show_kind",
		"holder_fact", "shared_holder", "no_starting", "evidence_type", "open_condition",
		"mark_label", "mark_shape", "mark_outside", "mark_order", "mark_midnight",
		"investigator", "investigator_gender", "investigator_description", "investigator_name",
		"break_note", "reveal_note", "composure", "temperament_start", "exposure", "sore_text", "sore_strength", "openness",
		"signs", "signs_empty", "quiet_breakdown", "world", "story", "story_type", "name_form",
		"short_names", "relationships", "relationships_dup", "relationships_missing",
		"conflict_side", "conflict_statement", "conflict_same", "dup_conflict", "killer",
		"finale_count", "finale_correct", "start_character",
	]:
		var data := base()
		_touch(str(code), data)
		rows.append({"code": code, "data": data})
	rows.append({"code": "unreadable", "text": "{"})
	return rows


static func load_sample(sample: Dictionary) -> Dictionary:
	if sample.has("text"):
		return CaseLoader.load_text(str(sample.get("text")), "blue_siren")
	return CaseLoader.load_data(sample.get("data", {}), "blue_siren")


static func _touch(code: String, data: Dictionary) -> void:
	var malone := _character(data, "malone")
	var vivian := _character(data, "vivian")
	var pratt := _character(data, "pratt")
	match code:
		"schema":
			data["schema_version"] = 3
		"language":
			data["language"] = "en"
		"missing":
			data.erase("title")
		"bad_type":
			data["title"] = 1
		"empty":
			data["briefing"] = ""
		"bad_id":
			_temper(malone)["sore_topics"][0]["id"] = "Bad"
		"dup_id":
			malone["stories"][0]["id"] = "malone"
		"file_id":
			data["id"] = "other_case"
		"gender":
			malone["gender"] = "other"
		"emotion":
			malone["starting_emotion"] = "furious"
		"profanity":
			malone["profanity"] = "always"
		"tts_voice":
			malone["voice"]["tts_voice"] = "X"
		"bad_time":
			_event(malone, "m_e_boat")["time"] = "noon"
		"window":
			data["time_window"]["end"] = "20:00"
		"time_outside":
			_place(malone, "m_p_guard")["to"] = "2 02:00"
		"time_order":
			_place(malone, "m_a_phone")["to"] = "2 00:42"
		"overlap":
			_place(malone, "m_p_alley")["from"] = "23:10"
		"activity_outside":
			data["time_window"]["end"] = "2 02:00"
			_activity(_character(data, "agnes"), "a_a_watch")["to"] = "2 01:31"
		"event_time":
			_event(malone, "m_e_quarrel")["time"] = "23:30"
		"event_order":
			_event(malone, "m_e_flap")["time"] = "2 00:39"
		"target_type":
			_layer(pratt, "pratt_l_ledger")["target"]["type"] = "dream"
		"target_owner":
			_layer(pratt, "pratt_l_ledger")["target"]["ids"] = ["no_such"]
		"target_kind":
			_layer(pratt, "pratt_l_ledger")["target"]["ids"] = ["p_p_upstairs"]
		"target_count":
			_layer(pratt, "pratt_l_ledger")["target"]["ids"] = ["p_f_ledger", "p_f_safe"]
		"target_place":
			var alley := _place(malone, "m_p_alley")
			var later := _place(malone, "m_p_bar2")
			alley["activities"] = [{"id": "m_a_left", "from": "23:20", "to": "23:50", "text": "проба слева"}]
			later["activities"] = [{"id": "m_a_right", "from": "23:50", "to": "2 00:35", "text": "проба справа"}]
			_layer(malone, "malone_l_smoke")["target"] = {"type": "activity", "ids": ["m_a_left", "m_a_right"]}
		"target_order":
			_layer(malone, "malone_l_smoke")["target"]["ids"] = ["m_p_bar2", "m_p_alley"]
		"target_span":
			_layer(malone, "malone_l_smoke")["target"]["ids"] = ["m_p_alley", "m_p_office"]
		"legend_form":
			(_layer(malone, "malone_l_smoke")["legend"] as Dictionary).erase("text")
		"inner_wrong":
			_layer(malone, "malone_l_quarrel")["inner_events"] = [{"event_id": "m_e_quarrel", "keep": true}]
		"inner_outside":
			_layer(malone, "malone_l_bar")["inner_events"][0]["event_id"] = "m_e_quarrel"
		"inner_dup":
			var rows: Array = _layer(malone, "malone_l_bar")["inner_events"]
			rows.append((rows[0] as Dictionary).duplicate(true))
		"inner_form":
			_layer(malone, "malone_l_bar")["inner_events"][0]["text"] = "лишнее"
		"events_default":
			_layer(malone, "malone_l_bar")["events_default"] = "drop"
		"coverage":
			_layer(malone, "malone_l_smoke")["target"]["ids"] = ["m_p_office"]
		"layer_overlap":
			_layer(malone, "malone_l_threat")["target"]["ids"] = ["m_f_no_shout"]
		"null_sublayers":
			_layer(malone, "malone_l_bar")["lock"] = null
		"empty_lock":
			_layer(malone, "malone_l_quarrel")["lock"] = []
		"empty_way":
			_layer(malone, "malone_l_quarrel")["lock"] = [[]]
		"lock_shape":
			_layer(malone, "malone_l_quarrel")["lock"] = [[{"note": "x"}]]
		"lock_evidence":
			_cond(malone, "malone_l_bar")["evidence"] = "no_such"
		"lock_missing":
			_cond(malone, "malone_l_quarrel")["statement"] = "no_such"
		"lock_own":
			_cond(malone, "malone_l_quarrel")["statement"] = "m_e_quarrel"
		"lock_hidden":
			_cond(malone, "malone_l_quarrel")["statement"] = "pratt_l_ledger"
		"require_show":
			var lock: Array = _layer(malone, "malone_l_bar")["lock"]
			lock.append([{"evidence": "ev_cloakbook", "require_show": false}])
		"require_show_kind":
			_cond(malone, "malone_l_quarrel")["require_show"] = true
		"holder_fact":
			_evidence(data, "ev_pistol")["holder_fact"] = "m_p_bar"
		"shared_holder":
			_evidence(data, "ev_reel")["holder_fact"] = "a_f_sand"
		"no_starting":
			_evidence(data, "ev_scene")["holder_fact"] = "m_f_debt"
			_evidence(data, "ev_autopsy")["holder_fact"] = "m_f_no_shout"
			_evidence(data, "ev_program")["holder_fact"] = "m_f_threat"
		"evidence_type":
			_evidence(data, "ev_scene")["type"] = "photo"
		"open_condition":
			_evidence(data, "ev_scene")["open_condition"] = "start"
		"mark_label":
			_evidence(data, "ev_scene")["time_marks"][0]["label"] = ""
		"mark_shape":
			(_evidence(data, "ev_scene")["time_marks"][0] as Dictionary).erase("time")
		"mark_outside":
			_evidence(data, "ev_scene")["time_marks"][0]["time"] = "20:00"
		"mark_order":
			_evidence(data, "ev_autopsy")["time_marks"][0]["from"] = "2 00:40"
		"mark_midnight":
			_evidence(data, "ev_scene")["time_marks"][0]["time"] = "00:30"
		"investigator":
			data.erase("investigator")
		"investigator_gender":
			data["investigator"]["gender"] = "x"
		"investigator_description":
			data["investigator"]["description"] = ""
		"investigator_name":
			data["investigator"]["name"] = 1
		"break_note":
			_layer(malone, "malone_l_quarrel")["break_note"] = ""
		"reveal_note":
			_layer(malone, "malone_l_quarrel")["reveal_note"] = ""
		"composure":
			_temper(malone)["composure"] = "steel"
		"temperament_start":
			_temper(malone)["start"] = "breakdown"
		"exposure":
			_temper(malone)["exposure"] = "melts"
		"openness":
			malone["openness"] = "loud"
		"sore_text":
			_temper(malone)["sore_topics"][0]["text"] = ""
		"sore_strength":
			_temper(malone)["sore_topics"][0]["strength"] = "weak"
		"signs":
			_temper(malone)["signs"]["panic"] = "дрожит"
		"signs_empty":
			_temper(malone)["signs"]["relaxed"] = ""
		"quiet_breakdown":
			_temper(malone)["quiet_breakdown"] = "молчит"
		"world":
			data["world"] = 1
		"story":
			malone["stories"][0]["topic"] = ""
		"story_type":
			malone["stories"][0] = "нет"
		"name_form":
			malone["name_forms"]["short"] = ""
		"short_names":
			vivian["name_forms"]["short"] = "Мэлоун"
		"relationships":
			malone["relationships"][0]["character_id"] = "malone"
		"relationships_dup":
			malone["relationships"][1]["character_id"] = "vivian"
		"relationships_missing":
			malone["relationships"][0]["character_id"] = "nobody"
		"conflict_side":
			_conflict(data, "c_dressing")["a"] = "no_such"
		"conflict_statement":
			_conflict(data, "c_voice_scene")["a"] = "ev_autopsy"
		"conflict_same":
			_conflict(data, "c_dressing")["b"] = "vivian_l_cigs"
		"dup_conflict":
			_conflict(data, "c_voice_reel")["b"] = "ev_scene"
		"killer":
			data["finale"]["killer_id"] = "nobody"
		"finale_count":
			data["finale"]["motive_options"] = [{"text": "Сохранить страховку", "correct": true}]
		"finale_correct":
			data["finale"]["motive_options"][0]["correct"] = false
		"start_character":
			data["starting_character_id"] = "nobody"
		_:
			push_error("нет поломки %s" % code)


static func _character(data: Dictionary, id: String) -> Dictionary:
	for ch in data.get("characters", []):
		if ch is Dictionary and str((ch as Dictionary).get("id")) == id:
			return ch
	return {}


static func _temper(ch: Dictionary) -> Dictionary:
	return ch.get("temperament", {})


static func _place(ch: Dictionary, id: String) -> Dictionary:
	for place in ch.get("timeline", []):
		if place is Dictionary and str((place as Dictionary).get("id")) == id:
			return place
	return {}


static func _activity(ch: Dictionary, id: String) -> Dictionary:
	for place in ch.get("timeline", []):
		if not (place is Dictionary):
			continue
		for act in (place as Dictionary).get("activities", []):
			if act is Dictionary and str((act as Dictionary).get("id")) == id:
				return act
	return {}


static func _event(ch: Dictionary, id: String) -> Dictionary:
	for place in ch.get("timeline", []):
		if not (place is Dictionary):
			continue
		for event in (place as Dictionary).get("events", []):
			if event is Dictionary and str((event as Dictionary).get("id")) == id:
				return event
		for act in (place as Dictionary).get("activities", []):
			if not (act is Dictionary):
				continue
			for event in (act as Dictionary).get("events", []):
				if event is Dictionary and str((event as Dictionary).get("id")) == id:
					return event
	return {}


static func _layer(ch: Dictionary, id: String) -> Dictionary:
	return _layer_in(ch.get("layers", []), id)


static func _layer_in(rows, id: String) -> Dictionary:
	if not (rows is Array):
		return {}
	for layer in rows:
		if not (layer is Dictionary):
			continue
		var body := layer as Dictionary
		if str(body.get("id")) == id:
			return body
		var found := _layer_in(body.get("sub_layers", []), id)
		if not found.is_empty():
			return found
	return {}


static func _cond(ch: Dictionary, layer_id: String) -> Dictionary:
	var lock: Array = _layer(ch, layer_id).get("lock", [])
	var way: Array = lock[0]
	return way[0]


static func _evidence(data: Dictionary, id: String) -> Dictionary:
	for ev in data.get("evidence", []):
		if ev is Dictionary and str((ev as Dictionary).get("id")) == id:
			return ev
	return {}


static func _conflict(data: Dictionary, id: String) -> Dictionary:
	for row in data.get("conflicts", []):
		if row is Dictionary and str((row as Dictionary).get("id")) == id:
			return row
	return {}
