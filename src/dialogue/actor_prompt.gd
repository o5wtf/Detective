class_name ActorPrompt
extends RefCounted
## Промпт актёра. Порядок блоков — AI_PROTOCOL §2.1. Постоянное начало не меняется от хода к ходу.

## Полный список одиннадцати. В схеме хода — только эмоции текущей ступени.
const ALL_EMOTIONS := ["calm", "neutral", "nervous", "scared", "sad", "angry", "controlled", "contemptuous", "confused", "guilty", "pleased"]
const EMOTIONS := {
	"relaxed": ["calm", "neutral", "controlled", "contemptuous", "sad", "guilty", "pleased"],
	"wary": ["neutral", "controlled", "nervous", "calm", "contemptuous", "sad", "angry", "confused", "guilty", "pleased"],
	"wound_up": ["nervous", "controlled", "angry", "neutral", "contemptuous", "sad", "scared", "confused", "guilty", "pleased"],
	"on_edge": ["nervous", "angry", "scared", "controlled", "contemptuous", "sad", "confused", "guilty"],
	"breakdown": ["angry", "scared", "sad", "nervous", "controlled", "contemptuous", "confused", "guilty"],
}
const TACTICS := ["question", "accusation", "threat", "rudeness", "sympathy", "flattery"]


static func step_of(tension: int) -> String:
	return Tension.step_of(tension)


static func allowed_emotions(step: String) -> Array:
	var rows = EMOTIONS.get(step, EMOTIONS["relaxed"])
	return (rows as Array).duplicate()


static func every_emotion() -> Array:
	return ALL_EMOTIONS.duplicate()


static func label_map(rules: RulesEngine, state: Dictionary, character_id: String) -> Dictionary:
	var picture := _picture(rules, state, character_id)
	var labels = picture.get("labels", {})
	return (labels as Dictionary).duplicate() if labels is Dictionary else {}


static func build(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character_id: String, player_text: String, turn_lines: Array, extra_lines: Array = [], hearing_hint: String = "") -> Dictionary:
	var character := _character(case_data, character_id)
	var stable := _stable(case_data, rules, character)
	var contract := PromptCopy.text("contract")
	var picture := _picture(rules, state, character_id)
	var prefix_blocks: PackedStringArray = [stable, contract, picture["text"], _memory(case_data, rules, state, character_id, false)]
	var prefix := "\n\n".join(prefix_blocks)
	var blocks: PackedStringArray = [stable, contract, picture["text"], _memory(case_data, rules, state, character_id, true)]
	var hint := hearing_hint.strip_edges()
	# dormant: audio-in is off for DeepSeek. Подсказка слышимости остаётся для запасного Gemini.
	if hint != "":
		blocks.append(hint)
	var turn := _turn(case_data, rules, state, character, player_text, turn_lines, extra_lines)
	blocks.append(turn)
	var history := _history(state, character_id)
	var last := turn if hint == "" else "%s\n\n%s" % [hint, turn]
	var messages: Array = [{"role": "system", "content": prefix}]
	for row in history:
		messages.append(row)
	messages.append({"role": "user", "content": last})
	return {
		"stable": stable,
		"prefix": prefix,
		"system": "\n\n".join(blocks),
		"user": PromptCopy.text("user"),
		"messages": messages,
		"labels": picture["labels"],
		"judge_seen": _judge_seen(case_data, rules, character, picture["text"]),
		"schema": _schema(character, state, picture["labels"], picture["unremovable"]),
	}


static func _stable(case_data: Dictionary, rules: RulesEngine, character: Dictionary) -> String:
	var blocks: PackedStringArray = [PromptCopy.text("rules"), _case_block(case_data, rules), _card(case_data, character)]
	return "\n\n".join(blocks)


static func _case_block(case_data: Dictionary, rules: RulesEngine) -> String:
	var investigator: Dictionary = case_data.get("investigator", {}) if case_data.get("investigator") is Dictionary else {}
	var gender := _gender(str(investigator.get("gender", "male")))
	var lines: PackedStringArray = [
		PromptCopy.text("case_title"),
		PromptCopy.format("briefing", [str(case_data.get("briefing", ""))]),
		PromptCopy.format("atmosphere", [str(case_data.get("atmosphere", ""))]),
		PromptCopy.format("world", [str(case_data.get("world", ""))]),
		PromptCopy.format("investigator", [gender, str(investigator.get("description", ""))]),
		PromptCopy.format("window", [rules.window_label()]),
	]
	return "\n".join(lines)


static func _card(case_data: Dictionary, character: Dictionary) -> String:
	var lines: PackedStringArray = [PromptCopy.text("card_title")]
	lines.append(PromptCopy.format("name", [str(character.get("name", ""))]))
	lines.append(PromptCopy.format("gender", [_gender(str(character.get("gender", "male")))]))
	lines.append(PromptCopy.format("role", [str(character.get("role", ""))]))
	lines.append(PromptCopy.format("biography", [str(character.get("biography", ""))]))
	lines.append(PromptCopy.format("appearance", [str(character.get("appearance", ""))]))
	lines.append(PromptCopy.format("behavior", [str(character.get("behavior", ""))]))
	lines.append(PromptCopy.format("goal", [str(character.get("dialogue_goal", ""))]))
	var speech: Dictionary = character.get("speech_style", {}) if character.get("speech_style") is Dictionary else {}
	lines.append(PromptCopy.format("speech", [str(speech.get("description", ""))]))
	for sample in _as_array(speech.get("sample_lines")):
		lines.append(PromptCopy.format("sample", [str(sample)]))
	lines.append(PromptCopy.format("attitude", [str(character.get("attitude_to_investigator", ""))]))
	lines.append(PromptCopy.format("profanity", [_profanity(str(character.get("profanity", "")))]))
	lines.append(PromptCopy.text("relations"))
	for row in _as_array(character.get("relationships")):
		if not (row is Dictionary):
			continue
		var other := _character(case_data, str((row as Dictionary).get("character_id", "")))
		lines.append(PromptCopy.format("relation", [str(other.get("name", "")), str((row as Dictionary).get("text", ""))]))
	lines.append(PromptCopy.text("stories"))
	for story in _as_array(character.get("stories")):
		if story is Dictionary:
			lines.append(PromptCopy.format("story", [str((story as Dictionary).get("topic", "")), str((story as Dictionary).get("text", ""))]))
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	lines.append(PromptCopy.text("sore"))
	var index := 1
	for topic in _as_array(temper.get("sore_topics")):
		if not (topic is Dictionary):
			continue
		lines.append(PromptCopy.format("sore_line", ["b%d" % index, str((topic as Dictionary).get("text", ""))]))
		index += 1
	var signs: Dictionary = temper.get("signs", {}) if temper.get("signs") is Dictionary else {}
	lines.append(PromptCopy.text("signs"))
	for step in ["relaxed", "wary", "wound_up", "on_edge", "breakdown"]:
		var sign := str(signs.get(step, "")).strip_edges()
		if sign != "":
			lines.append(PromptCopy.format("sign_line", [_step_name(step), sign]))
	lines.append(PromptCopy.text("openness_title"))
	lines.append(Openness.phrase(Openness.grade_of(character)))
	var closed := Openness.topics(character)
	if not closed.is_empty():
		lines.append(PromptCopy.format("closed_topics", [", ".join(closed)]))
	return "\n".join(lines)


static func _picture(rules: RulesEngine, state: Dictionary, character_id: String) -> Dictionary:
	var lines: PackedStringArray = [PromptCopy.text("world_title")]
	var labels := {}
	var unremovable: Array = []
	var index := 1
	for raw in rules.world(state, character_id):
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		var hiding := str(item.get("role", "")) == "hidden"
		var locked: bool = bool(item.get("unremovable", false))
		var label := ""
		if not hiding or locked:
			label = "s%d" % index
			index += 1
			labels[label] = str(item.get("id", ""))
			if locked:
				unremovable.append(label)
		lines.append(_picture_line(rules, item, label))
	return {"text": "\n".join(lines), "labels": labels, "unremovable": unremovable}


static func _picture_line(rules: RulesEngine, item: Dictionary, label: String) -> String:
	var hiding := str(item.get("role", "")) == "hidden"
	var legend := str(item.get("role", "")) == "legend" or hiding
	var bits: PackedStringArray = []
	if label != "":
		bits.append(label)
	var digits := _clock_digits(rules, item)
	if digits != "":
		bits.append(digits)
	var holder = item.get("holder")
	if holder is Dictionary:
		if (holder as Dictionary).get("opened") == true:
			bits.append(PromptCopy.text("hold_open"))
		else:
			bits.append("%s, %s" % [PromptCopy.text("hold"), PromptCopy.text("hold_long")])
	if item.get("unremovable") == true:
		bits.append(PromptCopy.text("shut"))
	var extra: PackedStringArray = []
	var head := " ".join(bits)
	if head != "":
		extra.append(head)
	var spoken := _spoken_clock(rules, item)
	if spoken != "":
		extra.append("время словами: «%s»" % spoken)
	if hiding:
		extra.append(PromptCopy.text("hide"))
	elif legend:
		extra.append("%s: %s" % [PromptCopy.text("version"), str(item.get("text", ""))])
	else:
		var kind := _kind_name(str(item.get("kind", "")))
		var body := str(item.get("text", ""))
		var place := str(item.get("place", "")).strip_edges()
		if place != "":
			body = "%s, %s" % [place, body]
		extra.append("суть (%s): %s" % [kind, body])
	var details := str(item.get("details", "")).strip_edges()
	if details != "" and not hiding:
		extra.append(PromptCopy.format("details", [details]))
	var motive := str(item.get("lie_motive", "")).strip_edges()
	var weak := str(item.get("weak_spots", "")).strip_edges()
	if hiding:
		if motive != "":
			extra.append(PromptCopy.format("why", [motive]))
		if weak != "":
			extra.append(PromptCopy.format("weak", [weak]))
	elif legend:
		if motive != "":
			extra.append(PromptCopy.format("motive", [motive]))
		if weak != "":
			extra.append(PromptCopy.format("weak", [weak]))
	return "\n".join(extra)


static func world_brief(rules: RulesEngine, state: Dictionary, character_id: String) -> PackedStringArray:
	var lines: PackedStringArray = []
	for raw in rules.world(state, character_id):
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		if str(item.get("role", "")) == "hidden":
			continue
		var line := _short_fact(rules, item)
		if line != "":
			lines.append(line)
	return lines


static func character_name(case_data: Dictionary, character_id: String) -> String:
	var name := str(_character(case_data, character_id).get("name", "")).strip_edges()
	return name if name != "" else character_id


static func _clock_digits(rules: RulesEngine, item: Dictionary) -> String:
	var start = item.get("from_min")
	if start == null:
		return ""
	var finish = item.get("to_min", start)
	var same := finish == null or int(start) == int(finish)
	return rules.format_minute(start) if same else rules.format_span(start, finish)


## Готовая фраза, которую можно сказать дословно. В подсказке она стоит отдельно от сути.
static func _spoken_clock(rules: RulesEngine, item: Dictionary) -> String:
	var start = item.get("from_min")
	if start == null:
		return ""
	var finish = item.get("to_min", start)
	return rules.spoken_hint(start, finish)


static func _short_fact(rules: RulesEngine, item: Dictionary) -> String:
	var legend := str(item.get("role", "")) == "legend"
	var lines: PackedStringArray = []
	var digits := _clock_digits(rules, item)
	if digits != "":
		lines.append(digits)
	var spoken := _spoken_clock(rules, item)
	if spoken != "":
		lines.append("время словами: «%s»" % spoken)
	if legend:
		lines.append(str(item.get("text", "")))
	else:
		var body := str(item.get("text", ""))
		var place := str(item.get("place", "")).strip_edges()
		if place != "":
			body = "%s, %s" % [place, body]
		lines.append("суть (%s): %s" % [_kind_name(str(item.get("kind", ""))), body])
	return "\n".join(lines)


static func _memory(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character_id: String, include_speech: bool = true) -> String:
	var lines: PackedStringArray = [PromptCopy.text("memory_title")]
	var card := _card_state(state, character_id)
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	for row in _as_array(memory.get("refuted_legends")):
		if not (row is Dictionary):
			continue
		var layer_id := str((row as Dictionary).get("layer_id", ""))
		var legend := _legend(case_data, character_id, layer_id)
		var caught := _caught(rules, _as_array((row as Dictionary).get("caught_by")))
		if legend.get("hide") == true:
			lines.append(PromptCopy.format("refuted_hidden", [caught]))
		else:
			lines.append(PromptCopy.format("refuted", [str(legend.get("text", "")), caught]))
	for evidence_id in _as_array(memory.get("shown_evidence")):
		var info := rules.evidence_info(str(evidence_id))
		if info.is_empty():
			continue
		lines.append(PromptCopy.format("shown", [str(info.get("title", "")), str(info.get("full_text", ""))]))
	for statement_id in _as_array(memory.get("retold_statements")):
		var owner := _statement_owner(case_data, str(statement_id))
		lines.append(PromptCopy.format("retold", [str(_character(case_data, owner).get("name", owner)), rules.statement_quote_timed(str(statement_id))]))
	for conflict_id in _as_array(memory.get("presented_conflicts")):
		var description := rules.conflict_text(str(conflict_id))
		if description != "":
			lines.append(PromptCopy.format("presented", [description]))
	var summary := str(memory.get("summary", "")).strip_edges()
	if summary != "":
		lines.append(PromptCopy.format("summary", [summary]))
	if include_speech:
		for row in _as_array(memory.get("unsummarized")):
			lines.append(_speech(row))
		for row in _as_array(memory.get("recent")):
			lines.append(_speech(row))
	return "\n".join(lines)


static func _history(state: Dictionary, character_id: String) -> Array:
	var card := _card_state(state, character_id)
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var rows: Array = []
	for key in ["unsummarized", "recent"]:
		for row in _as_array(memory.get(key)):
			if row is Dictionary:
				rows.append(row)
	var messages: Array = []
	for row in rows:
		var text := str((row as Dictionary).get("text", "")).strip_edges()
		if text == "":
			continue
		if str((row as Dictionary).get("speaker", "")) == "character":
			var raw := str((row as Dictionary).get("raw", "")).strip_edges()
			if raw == "":
				raw = JSON.stringify({
					"tactic": "question",
					"impact": 0,
					"emotion": "neutral",
					"nuance": "",
					"sound": "",
					"reply": text,
					"remark": "",
				})
			messages.append({"role": "assistant", "content": raw})
		else:
			messages.append({"role": "user", "content": "Следователь: %s" % text})
	return messages


static func _speech(row: Variant) -> String:
	if not (row is Dictionary):
		return ""
	var who := "Ты" if str((row as Dictionary).get("speaker", "")) == "character" else "Следователь"
	return "%s: %s" % [who, str((row as Dictionary).get("text", ""))]


static func recent_remarks(state: Dictionary, character_id: String, limit: int = 4) -> PackedStringArray:
	var found: PackedStringArray = []
	var card := _card_state(state, character_id)
	for entry in _as_array(card.get("log")):
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "reply":
			var remark := str((entry as Dictionary).get("remark", "")).strip_edges()
			if remark != "":
				found.append(remark)
	if found.size() > limit:
		return found.slice(found.size() - limit)
	return found


static func _remarks_block(state: Dictionary, character_id: String) -> String:
	var lines := recent_remarks(state, character_id)
	if lines.is_empty():
		return ""
	var block: PackedStringArray = [PromptCopy.text("remarks_title")]
	for line in lines:
		block.append(PromptCopy.format("remark_line", [line]))
	return "\n".join(block)


static func _own_block(state: Dictionary, character_id: String) -> String:
	var lines := own_lines(state, character_id, 4)
	if lines.is_empty():
		return ""
	var block: PackedStringArray = [PromptCopy.text("own_title")]
	for line in lines:
		block.append(PromptCopy.format("own_line", [line]))
	return "\n".join(block)


static func own_lines(state: Dictionary, character_id: String, limit: int = 4) -> PackedStringArray:
	var found: PackedStringArray = []
	var card := _card_state(state, character_id)
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	for key in ["unsummarized", "recent"]:
		for row in _as_array(memory.get(key)):
			if row is Dictionary and str((row as Dictionary).get("speaker", "")) == "character":
				var text := str((row as Dictionary).get("text", "")).strip_edges()
				if text != "":
					found.append(text)
	if found.is_empty():
		for entry in _as_array(card.get("log")):
			if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "reply":
				var text := str((entry as Dictionary).get("text", "")).strip_edges()
				if text != "":
					found.append(text)
	if found.size() > limit:
		return found.slice(found.size() - limit)
	return found


static func _turn(_case_data: Dictionary, rules: RulesEngine, state: Dictionary, character: Dictionary, player_text: String, turn_lines: Array, extra_lines: Array) -> String:
	var lines: PackedStringArray = [PromptCopy.text("turn_title")]
	for row in turn_lines:
		var text := str(row).strip_edges()
		if text != "":
			lines.append(text)
	for row in extra_lines:
		var text := str(row).strip_edges()
		if text != "":
			lines.append(text)
	var card := _card_state(state, str(character.get("id", "")))
	var step := step_of(int(card.get("tension", 10)))
	var previous := str(card.get("emotion", "neutral"))
	var allowed := PackedStringArray()
	for emotion in allowed_emotions(step):
		allowed.append("%s (%s)" % [str(emotion), _emotion_name(str(emotion))])
	lines.append(PromptCopy.format("state", [_step_name(step), _emotion_name(previous), ", ".join(allowed)]))
	var shown := str(card.get("shown_step", ""))
	if shown != "" and shown != step:
		var direction := "step_up" if _step_rank(step) > _step_rank(shown) else "step_down"
		lines.append(PromptCopy.format(direction, [_step_name(shown), _step_name(step)]))
	if card.get("returned") == true and step != "relaxed":
		lines.append("Тебя снова позвали в допросную. Ты всё ещё %s: покажи это первой ремаркой." % _step_name(step))
	var base := Openness.grade_of(character)
	var shifted := Openness.effective(base, step, previous)
	if shifted != base:
		lines.append(PromptCopy.format("openness_now", [Openness.phrase(shifted)]))
	var said := player_text.strip_edges()
	if said == "":
		lines.append(PromptCopy.text("no_player"))
	else:
		lines.append(PromptCopy.format("player", [said]))
	return "\n".join(lines)


static func _schema(character: Dictionary, _state: Dictionary, _labels: Dictionary, unremovable: Array) -> Dictionary:
	var tactics: Array = TACTICS.duplicate()
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	var index := 1
	for topic in _as_array(temper.get("sore_topics")):
		if topic is Dictionary:
			tactics.append("topic:b%d" % index)
			index += 1
	for label in unremovable:
		tactics.append("topic:%s" % str(label))
	return {
		"type": "object",
		"properties": {
			"tactic": {"type": "string", "enum": tactics},
			"impact": {"type": "integer", "minimum": -3, "maximum": 5},
			"emotion": {"type": "string", "enum": allowed_emotions(step_of(int(_card_state(_state, str(character.get("id", ""))).get("tension", 10))))},
			"nuance": {"type": "string", "enum": ReplyCheck.NUANCES},
			"sound": {"type": "string", "enum": ReplyCheck.SOUNDS},
			"reply": {"type": "string"},
			"remark": {"type": "string"},
		},
		"required": ["tactic", "impact", "emotion", "nuance", "sound", "reply", "remark"],
		"propertyOrdering": ["tactic", "impact", "emotion", "nuance", "sound", "reply", "remark"],
	}


static func _judge_seen(case_data: Dictionary, rules: RulesEngine, character: Dictionary, picture: String) -> String:
	return "\n".join(PackedStringArray([
		_case_block(case_data, rules),
		_card(case_data, character),
		picture,
	]))


static func _caught(rules: RulesEngine, keys: Array) -> String:
	var parts: PackedStringArray = []
	for key in keys:
		var text := str(key)
		if text.begins_with("evidence:"):
			var info := rules.evidence_info(text.trim_prefix("evidence:"))
			parts.append(str(info.get("title", "")))
		elif text.begins_with("statement:"):
			parts.append(rules.statement_quote_timed(text.trim_prefix("statement:")))
	return ", ".join(parts)


static func _legend(case_data: Dictionary, character_id: String, layer_id: String) -> Dictionary:
	var character := _character(case_data, character_id)
	return _find_layer(_as_array(character.get("layers")), layer_id)


static func _find_layer(layers: Array, layer_id: String) -> Dictionary:
	for layer in layers:
		if not (layer is Dictionary):
			continue
		if str((layer as Dictionary).get("id", "")) == layer_id:
			var legend = (layer as Dictionary).get("legend", {})
			return legend if legend is Dictionary else {}
		var nested := _find_layer(_as_array((layer as Dictionary).get("sub_layers")), layer_id)
		if not nested.is_empty():
			return nested
	return {}


static func _statement_owner(case_data: Dictionary, statement_id: String) -> String:
	for raw in _as_array(case_data.get("characters")):
		if not (raw is Dictionary):
			continue
		var id := str((raw as Dictionary).get("id", ""))
		if _contains_id(raw, statement_id):
			return id
	return ""


static func _contains_id(node: Variant, wanted: String) -> bool:
	if node is Dictionary:
		if str((node as Dictionary).get("id", "")) == wanted:
			return true
		for key in (node as Dictionary).keys():
			if _contains_id((node as Dictionary)[key], wanted):
				return true
	elif node is Array:
		for item in node:
			if _contains_id(item, wanted):
				return true
	return false


static func _character(case_data: Dictionary, character_id: String) -> Dictionary:
	for raw in _as_array(case_data.get("characters")):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == character_id:
			return raw
	return {}


static func _card_state(state: Dictionary, character_id: String) -> Dictionary:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card = characters.get(character_id, {})
	return card if card is Dictionary else {}


static func _gender(value: String) -> String:
	return PromptCopy.text("female") if value == "female" else PromptCopy.text("male")


static func _profanity(value: String) -> String:
	match value:
		"often":
			return PromptCopy.text("profanity_often")
		"never":
			return PromptCopy.text("profanity_never")
		_:
			return PromptCopy.text("profanity_sometimes")


static func _kind_name(kind: String) -> String:
	match kind:
		"place":
			return PromptCopy.text("where")
		"activity":
			return PromptCopy.text("did")
		"fact":
			return PromptCopy.text("fact")
		_:
			return PromptCopy.text("event")


static func _step_name(step: String) -> String:
	var key := "step_%s" % step
	var named := PromptCopy.text(key)
	return named if named != "" else step


static func _emotion_name(emotion: String) -> String:
	var named := PromptCopy.text("emotion_%s" % emotion)
	return named if named != "" else emotion


static func _step_rank(step: String) -> int:
	match step:
		"wary":
			return 1
		"wound_up":
			return 2
		"on_edge":
			return 3
		"breakdown":
			return 4
		_:
			return 0


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []
