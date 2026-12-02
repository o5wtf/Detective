class_name Tension
extends RefCounted
## Напряжение и щит. Все числа — одна таблица из диздока §4, пункт 8.


const START := {"relaxed": 10, "wary": 30, "wound_up": 50, "on_edge": 70}
const SHIELD := {"iron": 85, "firm": 70, "medium": 55, "fragile": 40}
const SHIELD_FLOOR := 10
const LAYER_HIT := 25
const LAYER_SHIELD := 15
const PRESENT_HIT := 12
const MARK_HIT := [0, 4, 8, 12, 16, 20]
const CALM_HIT := [0, 2, 4, 6]
const PRESS: PackedStringArray = ["accusation", "threat", "rudeness"]
const MARK_CAP := 80
const LOCKED_CAP := 40
const GROWTH_CAP := 40
const COOL := 2
const ROLLBACK := 10
const ROLLBACK_FLOOR := 80
const RELIEF := 30
const PLAIN: PackedStringArray = ["question", "accusation", "threat", "rudeness", "sympathy", "flattery"]

static var _impact := {}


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


static func strength_of(tension: int) -> String:
	var bounds := {"relaxed": [0, 20], "wary": [21, 40], "wound_up": [41, 60], "on_edge": [61, 80], "breakdown": [81, 100]}
	var step := step_of(tension)
	var pair: Array = bounds[step]
	var span := int(pair[1]) - int(pair[0]) + 1
	var third := (span + 2) / 3
	var at := tension - int(pair[0])
	if at < third:
		return "slight"
	if at < third * 2:
		return "noticeable"
	return "extreme"


static func opening(rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, action: Dictionary, turn: Dictionary) -> Dictionary:
	var counts := rules.pressure_counts(state, character_id, turn, action)
	var phase := code_phase(state, character_id, int(counts.get("layers", 0)), int(counts.get("presentations", 0)))
	phase["exposure"] = _exposure(case_data, character_id)
	return phase


static func code_phase(state: Dictionary, character_id: String, layers: int, presentations: int) -> Dictionary:
	var card := _card(state, character_id)
	var before_t := int(card.get("tension", 0))
	var before_s := int(card.get("composure", SHIELD_FLOOR))
	var caps: Array = []
	var applied := 0
	for _i in maxi(layers, 0):
		_lose_shield(card, LAYER_SHIELD)
		var hit := _add_tension(card, before_t, LAYER_HIT, 100)
		applied += int(hit.get("applied", 0))
		caps.append_array(hit.get("caps", []))
	for _j in maxi(presentations, 0):
		var blow := _through(float(PRESENT_HIT), int(card.get("composure", SHIELD_FLOOR)))
		_lose_shield(card, int(blow.get("wear", 0)))
		var hit := _add_tension(card, before_t, int(blow.get("passed", 0)), 100)
		applied += int(hit.get("applied", 0))
		caps.append_array(hit.get("caps", []))
	_put(state, character_id, card)
	var prompt_t := int(card.get("tension", before_t))
	return {
		"start": before_t,
		"shield_before": before_s,
		"step_before": step_of(before_t),
		"layers": maxi(layers, 0),
		"presentations": maxi(presentations, 0),
		"code_hit": applied,
		"code_caps": caps,
		"prompt_tension": prompt_t,
		"prompt_step": step_of(prompt_t),
		"strength": strength_of(prompt_t),
		"exposure": "breaks",
	}


static func closing(case_data: Dictionary, state: Dictionary, character_id: String, data: Dictionary, player_text: String, phase: Dictionary, labels: Dictionary, unremovable: Array) -> Dictionary:
	if not phase.has("exposure"):
		phase["exposure"] = _exposure(case_data, character_id)
	return mark_phase(case_data, state, character_id, data, player_text, phase, labels, unremovable)


static func mark_phase(case_data: Dictionary, state: Dictionary, character_id: String, data: Dictionary, player_text: String, phase: Dictionary, labels: Dictionary, unremovable: Array) -> Dictionary:
	var card := _card(state, character_id)
	var wordless := player_text.strip_edges() == ""
	var tactic := ""
	var impact := 0
	var repeat := ""
	var mark_hit := 0
	var caps: Array = phase.get("code_caps", []) if phase.get("code_caps") is Array else []
	var recorded := false
	var had_blow := false
	if not wordless and data.get("marks_ok", false) == true:
		var resolved := _resolve(case_data, character_id, str(data.get("tactic", "")), labels, unremovable)
		if resolved.get("ok", false) == true:
			tactic = str(resolved.get("tag", ""))
			impact = int(data.get("impact", 0))
			var clamped := false
			if PRESS.has(tactic) and impact < 0:
				impact = 0
				clamped = true
			var factor := _repeat_factor(tactic, card.get("recent_tags"))
			repeat = _repeat_label(factor)
			var mult := float(resolved.get("mult", 1.0)) if impact > 0 else 1.0
			var raw := _magnitude(impact) * mult * factor
			if impact > 0:
				var ceiling := LOCKED_CAP if resolved.get("locked", false) == true else MARK_CAP
				var blow := _through(raw, int(card.get("composure", SHIELD_FLOOR)))
				_lose_shield(card, int(blow.get("wear", 0)))
				var hit := _add_tension(card, int(phase.get("start", 0)), int(blow.get("passed", 0)), ceiling)
				mark_hit = int(hit.get("applied", 0))
				caps.append_array(hit.get("caps", []))
				had_blow = true
			elif impact < 0:
				mark_hit = _sub_tension(card, roundi(raw))
				had_blow = true
			elif clamped:
				had_blow = true
			_push_tag(card, tactic)
			_impact[character_id] = impact
			recorded = true
	var decay := _settle(card, phase, had_blow)
	_put(state, character_id, card)
	var after := int(card.get("tension", 0))
	return {
		"character": character_id,
		"tension_before": int(phase.get("start", 0)),
		"tension_after": after,
		"step_before": str(phase.get("step_before", step_of(int(phase.get("start", 0))))),
		"step_after": step_of(after),
		"shield_before": int(phase.get("shield_before", 0)),
		"shield_after": int(card.get("composure", SHIELD_FLOOR)),
		"tactic": tactic if recorded else "",
		"impact": impact if recorded else 0,
		"code_hit": int(phase.get("code_hit", 0)),
		"mark_hit": mark_hit,
		"repeat": repeat,
		"cap": _cap_text(caps),
		"decay": decay,
		"strength": str(phase.get("strength", strength_of(int(phase.get("prompt_tension", after))))),
		"prompt_step": str(phase.get("prompt_step", "")),
		"layers": int(phase.get("layers", 0)),
	}


static func developer_line(card: Dictionary, character_id: String) -> String:
	var tension := int(card.get("tension", 0))
	var shield := int(card.get("composure", 0))
	var tags: Array = card.get("recent_tags", []) if card.get("recent_tags") is Array else []
	var tactic := ""
	if not tags.is_empty():
		tactic = _tactic_name(str(tags[tags.size() - 1]))
	var tail := "—"
	if tactic != "":
		tail = tactic
		if _impact.has(character_id):
			var number := int(_impact[character_id])
			tail += " +%d" % number if number >= 0 else " %d" % number
	return "напряжение %d (%s), щит %d%%, приём: %s" % [tension, _step_name(step_of(tension)), shield, tail]


static func _settle(card: Dictionary, phase: Dictionary, had_blow: bool) -> int:
	var had_code := int(phase.get("layers", 0)) > 0 or int(phase.get("presentations", 0)) > 0
	var decay := 0
	var tension := int(card.get("tension", 0))
	if not had_code and tension > ROLLBACK_FLOOR:
		var drop := mini(ROLLBACK, tension - ROLLBACK_FLOOR)
		card["tension"] = tension - drop
		decay = -drop
	elif not had_code and not had_blow:
		var cool := mini(COOL, tension)
		card["tension"] = tension - cool
		decay = -cool
	if int(phase.get("layers", 0)) > 0 and str(phase.get("exposure", "")) == "relieved":
		var now := int(card.get("tension", 0))
		var drop := mini(RELIEF, now)
		card["tension"] = now - drop
		decay -= drop
	card["tension"] = clampi(int(card.get("tension", 0)), 0, 100)
	return decay


static func _add_tension(card: Dictionary, start: int, amount: int, ceiling: int) -> Dictionary:
	var tension := int(card.get("tension", 0))
	var room_ceiling := 100
	if tension >= ceiling:
		room_ceiling = 0
	else:
		room_ceiling = ceiling - tension
	var room_growth := maxi(start + GROWTH_CAP - tension, 0)
	var room_top := maxi(100 - tension, 0)
	var applied := mini(maxi(amount, 0), mini(room_ceiling, mini(room_growth, room_top)))
	card["tension"] = tension + applied
	var caps: Array = []
	if amount > applied:
		if tension + amount > ceiling:
			caps.append(str(ceiling))
		if tension + amount > start + GROWTH_CAP:
			caps.append("growth")
		if tension + amount > 100 and ceiling == 100:
			caps.append("100")
	return {"applied": applied, "caps": caps}


static func _sub_tension(card: Dictionary, amount: int) -> int:
	var tension := int(card.get("tension", 0))
	var drop := mini(maxi(amount, 0), tension)
	card["tension"] = tension - drop
	return -drop


static func _lose_shield(card: Dictionary, points: int) -> void:
	card["composure"] = maxi(SHIELD_FLOOR, int(card.get("composure", SHIELD_FLOOR)) - maxi(points, 0))


static func _through(raw: float, shield: int) -> Dictionary:
	var passed := roundi(raw * float(100 - shield) / 100.0)
	var wear := roundi((raw - float(passed)) / 10.0)
	return {"passed": maxi(passed, 0), "wear": maxi(wear, 0)}


static func _magnitude(impact: int) -> float:
	if impact > 0:
		return float(MARK_HIT[clampi(impact, 0, MARK_HIT.size() - 1)])
	if impact < 0:
		return float(CALM_HIT[clampi(absi(impact), 0, CALM_HIT.size() - 1)])
	return 0.0


static func _repeat_factor(tag: String, recent: Variant) -> float:
	if tag == "question":
		return 1.0
	var tags: Array = recent if recent is Array else []
	if tags.is_empty() or str(tags[tags.size() - 1]) != tag:
		return 1.0
	if tags.size() >= 2 and str(tags[tags.size() - 2]) == tag:
		return 0.25
	return 0.5


static func _repeat_label(factor: float) -> String:
	if factor <= 0.3:
		return "1/4"
	if factor <= 0.6:
		return "1/2"
	return "1"


static func _resolve(case_data: Dictionary, character_id: String, tactic: String, labels: Dictionary, unremovable: Array) -> Dictionary:
	if PLAIN.has(tactic):
		return {"ok": true, "tag": tactic, "mult": 1.0, "locked": false}
	if not tactic.begins_with("topic:"):
		return {"ok": false}
	var label := tactic.trim_prefix("topic:")
	if label.begins_with("b") and label.substr(1).is_valid_int():
		var topics := _topics(case_data, character_id)
		var index := int(label.substr(1)) - 1
		if index < 0 or index >= topics.size() or not (topics[index] is Dictionary):
			return {"ok": false}
		var topic: Dictionary = topics[index]
		var strength := str(topic.get("strength", ""))
		var mult := 1.0
		if strength == "very_strong":
			mult = 2.0
		elif strength == "strong":
			mult = 1.5
		return {"ok": true, "tag": "topic:%s" % str(topic.get("id", "")), "mult": mult, "locked": false}
	var element := str(labels.get(label, ""))
	if element != "" and unremovable.has(element):
		return {"ok": true, "tag": "topic:%s" % element, "mult": 1.0, "locked": true}
	return {"ok": false}


static func _push_tag(card: Dictionary, tag: String) -> void:
	var tags: Array = []
	if card.get("recent_tags") is Array:
		tags = (card.get("recent_tags") as Array).duplicate()
	tags.append(tag)
	while tags.size() > 2:
		tags.pop_front()
	card["recent_tags"] = tags


static func _cap_text(caps: Array) -> String:
	var found: PackedStringArray = []
	for item in caps:
		var text := str(item)
		if text != "" and not found.has(text):
			found.append(text)
	return ",".join(found)


static func _exposure(case_data: Dictionary, character_id: String) -> String:
	var temper: Dictionary = _character(case_data, character_id).get("temperament", {}) if _character(case_data, character_id).get("temperament") is Dictionary else {}
	return "relieved" if str(temper.get("exposure", "")) == "relieved" else "breaks"


static func _topics(case_data: Dictionary, character_id: String) -> Array:
	var temper: Dictionary = _character(case_data, character_id).get("temperament", {}) if _character(case_data, character_id).get("temperament") is Dictionary else {}
	var topics = temper.get("sore_topics", [])
	return topics if topics is Array else []


static func _character(case_data: Dictionary, character_id: String) -> Dictionary:
	for raw in case_data.get("characters", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == character_id:
			return raw
	return {}


static func _tactic_name(tag: String) -> String:
	match tag:
		"question":
			return "вопрос"
		"accusation":
			return "обвинение"
		"threat":
			return "угроза"
		"rudeness":
			return "грубость"
		"sympathy":
			return "сочувствие"
		"flattery":
			return "лесть"
		_:
			if tag.begins_with("topic:"):
				return "тема"
			return ""


static func _step_name(step: String) -> String:
	match step:
		"relaxed":
			return "расслаблен"
		"wary":
			return "насторожен"
		"wound_up":
			return "на взводе"
		"on_edge":
			return "на грани"
		"breakdown":
			return "срыв"
		_:
			return step


static func _card(state: Dictionary, character_id: String) -> Dictionary:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card = characters.get(character_id, {})
	if card is Dictionary:
		return card
	return {}


static func _put(state: Dictionary, character_id: String, card: Dictionary) -> void:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	characters[character_id] = card
	state["characters"] = characters
