class_name ActorPrompt
extends RefCounted
## Промпт актёра. Порядок блоков — AI_PROTOCOL §2.1. Постоянное начало не меняется от хода к ходу.

## До шага 7в эмоция выбирается из всех одиннадцати, без рамок ступени.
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
	if tension >= 81:
		return "breakdown"
	if tension >= 61:
		return "on_edge"
	if tension >= 41:
		return "wound_up"
	if tension >= 21:
		return "wary"
	return "relaxed"


static func allowed_emotions(step: String) -> Array:
	var rows = EMOTIONS.get(step, EMOTIONS["relaxed"])
	return (rows as Array).duplicate()


static func every_emotion() -> Array:
	return ALL_EMOTIONS.duplicate()


static func label_map(rules: RulesEngine, state: Dictionary, character_id: String) -> Dictionary:
	var picture := _picture(rules, state, character_id)
	var labels = picture.get("labels", {})
	return (labels as Dictionary).duplicate() if labels is Dictionary else {}


static func build(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character_id: String, player_text: String, turn_lines: Array, extra_lines: Array = []) -> Dictionary:
	var character := _character(case_data, character_id)
	var stable := _stable(case_data, rules, character)
	var picture := _picture(rules, state, character_id)
	var blocks: PackedStringArray = [stable, picture["text"]]
	blocks.append(_memory(case_data, rules, state, character_id))
	var own := _own_block(state, character_id)
	if own != "":
		blocks.append(own)
	var remarks := _remarks_block(state, character_id)
	if remarks != "":
		blocks.append(remarks)
	blocks.append(_turn(case_data, rules, state, character, player_text, turn_lines, extra_lines))
	return {
		"stable": stable,
		"system": "\n\n".join(blocks),
		"user": PromptCopy.text("user"),
		"labels": picture["labels"],
		"seen": _seen(case_data, rules, state, character, player_text, picture["text"]),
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
	var clock := rules.format_span(item.get("from_min"), item.get("to_min"))
	if clock != "":
		bits.append(clock)
	if hiding:
		bits.append(PromptCopy.text("hide"))
	elif legend:
		bits.append("%s: %s" % [PromptCopy.text("version"), str(item.get("text", ""))])
	else:
		var kind := _kind_name(str(item.get("kind", "")))
		var body := str(item.get("text", ""))
		var place := str(item.get("place", "")).strip_edges()
		if place != "":
			body = "%s, %s" % [place, body]
		bits.append("%s: %s" % [kind, body])
	var holder = item.get("holder")
	if holder is Dictionary:
		if (holder as Dictionary).get("opened") == true:
			bits.append(PromptCopy.text("hold_open"))
		else:
			bits.append("%s, %s" % [PromptCopy.text("hold"), PromptCopy.text("hold_long")])
	if item.get("unremovable") == true:
		bits.append(PromptCopy.text("shut"))
	var line := " ".join(bits)
	var extra: PackedStringArray = [line]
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


static func _short_fact(rules: RulesEngine, item: Dictionary) -> String:
	var legend := str(item.get("role", "")) == "legend"
	var bits: PackedStringArray = []
	var clock := rules.format_span(item.get("from_min"), item.get("to_min"))
	if clock != "":
		bits.append(clock)
	if legend:
		bits.append(str(item.get("text", "")))
	else:
		var body := str(item.get("text", ""))
		var place := str(item.get("place", "")).strip_edges()
		if place != "":
			body = "%s, %s" % [place, body]
		bits.append("%s: %s" % [_kind_name(str(item.get("kind", ""))), body])
	return " ".join(bits)


static func _memory(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character_id: String) -> String:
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
		lines.append(PromptCopy.format("retold", [str(_character(case_data, owner).get("name", owner)), rules.statement_quote(str(statement_id))]))
	for conflict_id in _as_array(memory.get("presented_conflicts")):
		var description := rules.conflict_text(str(conflict_id))
		if description != "":
			lines.append(PromptCopy.format("presented", [description]))
	var summary := str(memory.get("summary", "")).strip_edges()
	if summary != "":
		lines.append(PromptCopy.format("summary", [summary]))
	for row in _as_array(memory.get("unsummarized")):
		lines.append(_speech(row))
	for row in _as_array(memory.get("recent")):
		lines.append(_speech(row))
	return "\n".join(lines)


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


static func _turn(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character: Dictionary, player_text: String, turn_lines: Array, extra_lines: Array) -> String:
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
	for emotion in every_emotion():
		allowed.append("%s (%s)" % [str(emotion), _emotion_name(str(emotion))])
	lines.append(PromptCopy.format("state", [_step_name(step), _emotion_name(previous), ", ".join(allowed)]))
	if str(card.get("shown_step", "")) != step:
		lines.append("Ты стал(а) на другой ступени: был(а) %s, теперь %s. Покажи это ремаркой." % [_step_name(str(card.get("shown_step", "relaxed"))), _step_name(step)])
	if card.get("returned") == true and step != "relaxed":
		lines.append("Тебя снова позвали в допросную. Ты всё ещё %s: покажи это первой ремаркой." % _step_name(step))
	for evidence_id in _as_array(card.get("pending_gives")):
		var title := str(rules.evidence_info(str(evidence_id)).get("title", "")).strip_edges()
		if title == "":
			title = str(evidence_id)
		lines.append("В прошлой реплике ты, похоже, согласился(ась) показать или отдать „%s“. Если так — отметь это сейчас; если нет — не отмечай." % title)
	var life := _life_line(case_data, state, str(character.get("id", "")), player_text)
	if life != "":
		lines.append(life)
	var said := player_text.strip_edges()
	if said == "":
		lines.append(PromptCopy.text("no_player"))
	else:
		lines.append(PromptCopy.format("player", [said]))
	return "\n".join(lines)


static func _schema(character: Dictionary, _state: Dictionary, labels: Dictionary, unremovable: Array) -> Dictionary:
	var tactics: Array = TACTICS.duplicate()
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	var index := 1
	for topic in _as_array(temper.get("sore_topics")):
		if topic is Dictionary:
			tactics.append("topic:b%d" % index)
			index += 1
	for label in unremovable:
		tactics.append("topic:%s" % str(label))
	var label_names: Array = labels.keys()
	var mark := {"type": "string"}
	if not label_names.is_empty():
		mark["enum"] = label_names
	return {
		"type": "object",
		"properties": {
			"tactic": {"type": "string", "enum": tactics},
			"impact": {"type": "integer"},
			"emotion": {"type": "string", "enum": every_emotion()},
			"reply": {"type": "string"},
			"remark": {"type": "string"},
			"voiced": {"type": "array", "items": mark},
			"gives_evidence": {"type": "array", "items": mark},
		},
		"required": ["tactic", "impact", "emotion", "reply", "remark", "voiced", "gives_evidence"],
		"propertyOrdering": ["tactic", "impact", "emotion", "reply", "remark", "voiced", "gives_evidence"],
	}


static func _seen(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character: Dictionary, player_text: String, picture: String) -> String:
	return "\n".join(PackedStringArray([
		_judge_seen(case_data, rules, character, picture),
		_memory(case_data, rules, state, str(character.get("id", ""))),
		player_text,
	]))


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
			parts.append(rules.statement_quote(text.trim_prefix("statement:")))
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


static func _life_line(case_data: Dictionary, state: Dictionary, character_id: String, player_text: String) -> String:
	var streak := _life_streak(case_data, state, character_id, player_text)
	if streak <= 0:
		return ""
	if streak < 3:
		return PromptCopy.text("life_hold")
	return PromptCopy.text("life_return")


static func _life_streak(case_data: Dictionary, state: Dictionary, character_id: String, player_text: String) -> int:
	var lines := _player_lines(state, character_id)
	var said := player_text.strip_edges()
	if said != "":
		lines.append(said)
	var streak := 0
	for index in range(lines.size() - 1, -1, -1):
		if _about_case(case_data, lines[index]):
			break
		streak += 1
	return streak


static func _player_lines(state: Dictionary, character_id: String) -> PackedStringArray:
	var found: PackedStringArray = []
	var card := _card_state(state, character_id)
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	for key in ["unsummarized", "recent"]:
		for row in _as_array(memory.get(key)):
			if row is Dictionary and str((row as Dictionary).get("speaker", "")) == "player":
				var text := str((row as Dictionary).get("text", "")).strip_edges()
				if text != "":
					found.append(text)
	return found


static func _about_case(case_data: Dictionary, text: String) -> bool:
	var norm := text.to_lower()
	if norm.strip_edges() == "":
		return true
	if _clock().search(norm) != null:
		return true
	for anchor in _anchors(case_data):
		if anchor != "" and norm.contains(anchor):
			return true
	return false


static func _anchors(case_data: Dictionary) -> PackedStringArray:
	var found: PackedStringArray = _CASE_TALK.duplicate()
	for raw in _as_array(case_data.get("characters")):
		if raw is not Dictionary:
			continue
		_anchor_words(found, str((raw as Dictionary).get("name", "")))
		var forms: Dictionary = (raw as Dictionary).get("name_forms", {}) if (raw as Dictionary).get("name_forms") is Dictionary else {}
		for key in forms.keys():
			_anchor_words(found, str(forms[key]))
	for raw in _as_array(case_data.get("evidence")):
		if raw is Dictionary:
			_anchor_words(found, str((raw as Dictionary).get("title", "")))
	return found


static func _anchor_words(found: PackedStringArray, text: String) -> void:
	for word in text.to_lower().split(" ", false):
		var clean := ""
		for index in word.length():
			var ch := word.substr(index, 1)
			if ch.to_lower() != ch.to_upper() or ch.is_valid_int():
				clean += ch
		if clean.length() >= 4 and not found.has(clean):
			found.append(clean)


static func _clock() -> RegEx:
	if _CLOCK == null:
		_CLOCK = RegEx.new()
		_CLOCK.compile("\\d{1,2}[:.]\\d{2}")
	return _CLOCK


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []


static var _CLOCK: RegEx = null


const _CASE_TALK: PackedStringArray = [
	"вечером", "вечера", "вечер", "ночью", "ночи", "антракт",
	"убий", "выстрел", "пальто", "плащ", "кольт", "пистолет",
	"катуш", "гроссбух", "гардероб", "труп", "хозяин", "алиби",
	"лестниц", "гример", "гримёр", "контор", "сейф",
	"где ты", "где вы", "что ты делал", "что вы делал",
	"что случил", "кто убил", "кто стрелял", "наверху", "кабинет",
	"в баре", "вэйл", "артур",
]
