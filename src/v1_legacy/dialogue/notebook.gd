## Не подключено. Код первой версии: куски для шагов 2–7, удаление в шаге 16.
extends RefCounted
## Журнал услышанного для игрока. Данные лежат в GameState и уже сериализуются.

var case_data: CaseData
var state: GameState


func _init(case_data: CaseData, state: GameState) -> void:
	self.case_data = case_data
	self.state = state


func entries() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for heard in state.heard:
		var fact_id := str(heard.get("fact_id", ""))
		var form := str(heard.get("form", ""))
		var fact: CaseData.Fact = case_data.fact_by_id.get(fact_id) as CaseData.Fact
		var broken := fact != null and fact.is_lie and state.broken_lies.has(fact_id) and form == "lie"
		rows.append({
			"agent_id": str(heard.get("agent_id", "")),
			"turn": int(heard.get("turn", 0)),
			"fact_id": fact_id,
			"form": form,
			"statement_id": "%s|%s" % [fact_id, form],
			"text": text_for(fact, form),
			"broken": broken,
		})
	return rows


func confrontations(agent_id: String = "") -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if state == null:
		return rows
	for item in state.confrontations:
		if agent_id != "" and str(item.get("agent_id", "")) != agent_id:
			continue
		var verdict := str(item.get("verdict", ""))
		rows.append({
			"turn": int(item.get("turn", 0)),
			"agent_id": str(item.get("agent_id", "")),
			"statement_id": str(item.get("statement_id", "")),
			"evidence_id": str(item.get("evidence_id", "")),
			"verdict": verdict,
			"player_verdict": UiStrings.player_verdict(verdict),
			"also_broken": item.get("also_broken", []),
		})
	return rows


func found_contradictions(agent_id: String = "") -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if case_data == null or state == null:
		return rows
	for contradiction in case_data.contradictions:
		if not state.contradictions.has(contradiction.id):
			continue
		if agent_id != "" and not _involves(contradiction, agent_id):
			continue
		var turn := -1
		if state.contradiction_turns.has(contradiction.id):
			turn = int(state.contradiction_turns[contradiction.id])
		rows.append({
			"id": contradiction.id,
			"description": contradiction.description,
			"turn": turn,
		})
	return rows


func _involves(contradiction: CaseData.Contradiction, agent_id: String) -> bool:
	for fact_id in [contradiction.fact_a_id, contradiction.fact_b_id]:
		if str(case_data.fact_owner.get(fact_id, "")) == agent_id:
			return true
	return false


static func text_for(fact: CaseData.Fact, form: String) -> String:
	if fact == null:
		return ""
	if form == "lie":
		return fact.lie_text
	if form == "full":
		return fact.content_full
	return fact.content_basic


func to_dict() -> Dictionary:
	return {"heard": state.heard.duplicate(true)}
