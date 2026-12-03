class_name TimeBoard
extends RefCounted
## Расклад доски времени без экрана: время записей, дорожки, наложения,
## кружки событий, полоса «Без времени» и порядок строк.
## Время легенды берётся из охвата, время подмены — у исходного события.

const PIN_GAP_PX := 12.0
const MIN_SPAN_PX := 16.0
const HIT_PX := 48.0
const MAX_MINUTES_PER_100PX := 15.0
const TICK_STEPS := [15, 60, 120, 180, 360, 720, 1440]


static func build(rules: RulesEngine, state: Dictionary) -> Dictionary:
	var window := rules.board_window()
	var start := int(window.get("start", 0))
	var finish := int(window.get("end", start))
	var heard: Array = state.get("heard_statements", []) if state.get("heard_statements") is Array else []
	var opened: Array = state.get("opened_evidence", []) if state.get("opened_evidence") is Array else []
	var by_character := {}
	var born_character := {}
	var spoken := _spoken_characters(state)
	var untimed: Array = []
	for index in heard.size():
		var statement_id := str(heard[index])
		var card := rules.board_statement(state, statement_id)
		if card.is_empty():
			continue
		var owner := str(card.get("character_id", ""))
		if card.get("timed") == true:
			if not by_character.has(owner):
				by_character[owner] = {"place": [], "activity": [], "event": []}
				born_character[owner] = index
			var kind := str(card.get("kind", ""))
			if kind != "place" and kind != "activity" and kind != "event":
				kind = "event"
			var marks: Array = card.get("marks", []) if card.get("marks") is Array else []
			if marks.is_empty():
				((by_character[owner] as Dictionary)[kind] as Array).append(card)
			else:
				for mark in marks:
					if mark is Dictionary:
						((by_character[owner] as Dictionary)[kind] as Array).append(_mark_card(card, mark))
		else:
			untimed.append({
				"id": statement_id,
				"character_id": owner,
				"character": str(card.get("owner", owner)),
				"text": str(card.get("body", card.get("label", ""))),
				"refuted": card.get("refuted") == true,
			})
	var rows: Array = []
	var case_index := 0
	for character_id in rules.board_character_ids():
		var id := str(character_id)
		if by_character.has(id) or spoken.has(id):
			var buckets: Dictionary = by_character.get(id, {"place": [], "activity": [], "event": []})
			rows.append({
				"id": id,
				"kind": "character",
				"label": rules.board_short_name(id),
				"born": int(born_character.get(id, heard.size() + case_index)),
				"case_index": case_index,
				"tracks": {
					"place": lanes(buckets.get("place", [])),
					"activity": lanes(buckets.get("activity", [])),
					"event": lanes(buckets.get("event", [])),
				},
			})
		case_index += 1
	var opened_at := {}
	for index in opened.size():
		var evidence_id := str(opened[index])
		if not opened_at.has(evidence_id):
			opened_at[evidence_id] = index
	var evidence_index := 0
	for evidence_id in rules.board_evidence_ids():
		var id := str(evidence_id)
		if opened_at.has(id):
			var marks := rules.board_marks(id)
			if not marks.is_empty():
				var cards: Array = []
				for mark in marks:
					if not (mark is Dictionary):
						continue
					var card := mark as Dictionary
					var point: bool = card.get("point") == true
					cards.append({
						"id": "%s#%d" % [id, cards.size()],
						"kind": "mark",
						"from": int(card.get("from", 0)),
						"to": int(card.get("to", card.get("from", 0))),
						"point": point,
						"label": str(card.get("label", "")),
						"body": str(card.get("label", "")),
						"time_label": rules.board_span_label(card.get("from"), card.get("to"), point),
						"refuted": false,
						"timed": true,
						"owner": rules.board_evidence_title(id),
						"owner_id": id,
					})
				rows.append({
					"id": id,
					"kind": "evidence",
					"label": rules.board_evidence_title(id),
					"born": int(opened_at[id]),
					"case_index": evidence_index,
					"tracks": {"mark": lanes(cards)},
				})
		evidence_index += 1
	var saved: Array = state.get("board_order", []) if state.get("board_order") is Array else []
	rows = apply_order(rows, saved)
	untimed = _order_untimed(untimed, rules.board_character_ids())
	return {
		"start": start,
		"end": finish,
		"long": finish - start > 1440,
		"midnights": midnights(start, finish),
		"rows": rows,
		"untimed": untimed,
		"empty": rows.is_empty() and untimed.is_empty(),
	}


## Пустой список — порядок дела: персонажи, потом улики.
## Иначе сначала сохранённые строки, остальные в конец: кто появился раньше,
## а при несравнимом появлении — персонажи, потом улики.
static func apply_order(rows: Array, board_order: Array) -> Array:
	var by_id := {}
	for row in rows:
		if row is Dictionary:
			by_id[str((row as Dictionary).get("id", ""))] = row
	var saved: Array = []
	var seen := {}
	for item in board_order:
		var id := str(item)
		if by_id.has(id) and not seen.has(id):
			saved.append(by_id[id])
			seen[id] = true
	var rest: Array = []
	for row in rows:
		if row is Dictionary and not seen.has(str((row as Dictionary).get("id", ""))):
			rest.append(row)
	if saved.is_empty():
		rest.sort_custom(func(a, b): return _default_before(a, b))
		return rest
	rest.sort_custom(func(a, b): return _appeared_before(a, b))
	saved.append_array(rest)
	return saved


static func _spoken_characters(state: Dictionary) -> Dictionary:
	var found := {}
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	for character_id in characters.keys():
		var card: Dictionary = characters[character_id] if characters[character_id] is Dictionary else {}
		var log: Array = card.get("log", []) if card.get("log") is Array else []
		for entry in log:
			if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "reply" and str((entry as Dictionary).get("text", "")).strip_edges() != "":
				found[str(character_id)] = true
				break
	return found


static func _mark_card(card: Dictionary, mark: Dictionary) -> Dictionary:
	var copy := card.duplicate(true)
	copy["id"] = str(mark.get("id", card.get("id", "")))
	copy["from"] = mark.get("from")
	copy["to"] = mark.get("to")
	copy["point"] = mark.get("point", false)
	copy["vague"] = mark.get("vague", false)
	copy["fuzzy"] = mark.get("fuzzy", false)
	copy["time_label"] = str(mark.get("time_label", ""))
	copy["timed"] = true
	return copy


static func row_ids(layout: Dictionary) -> Array:
	var ids: Array = []
	for row in layout.get("rows", []):
		if row is Dictionary:
			ids.append(str((row as Dictionary).get("id", "")))
	return ids


## Новая версия сверху, опровергнутая под ней, если отрезки накладываются.
## Касание концами не считается наложением.
static func lanes(cards: Array) -> Array:
	var fresh: Array = []
	var old: Array = []
	for card in cards:
		if not (card is Dictionary):
			continue
		if (card as Dictionary).get("refuted") == true:
			old.append(card)
		else:
			fresh.append(card)
	fresh.sort_custom(func(a, b): return _starts_before(a, b))
	old.sort_custom(func(a, b): return _starts_before(a, b))
	var rows: Array = []
	for card in fresh:
		_place(rows, card, 0)
	for card in old:
		var floor := 0
		for index in rows.size():
			for other in rows[index]:
				if (other as Dictionary).get("refuted") != true and overlaps(card, other):
					floor = maxi(floor, index + 1)
		_place(rows, card, floor)
	for row in rows:
		(row as Array).sort_custom(func(a, b): return _starts_before(a, b))
	return rows


static func overlaps(a: Dictionary, b: Dictionary) -> bool:
	var a0 := int(a.get("from", 0))
	var a1 := int(a.get("to", a0))
	var b0 := int(b.get("from", 0))
	var b1 := int(b.get("to", b0))
	var a_point := a0 == a1
	var b_point := b0 == b1
	if a_point and b_point:
		return a0 == b0
	if a_point:
		return b0 <= a0 and a0 < b1
	if b_point:
		return a0 <= b0 and b0 < a1
	return a0 < b1 and b0 < a1


## Булавки ближе gap_minutes (на экране это ~12 точек) собираются в кружок с числом.
static func clusters(cards: Array, gap_minutes: float) -> Array:
	var ordered: Array = []
	for card in cards:
		if card is Dictionary:
			ordered.append(card)
	ordered.sort_custom(func(a, b): return _starts_before(a, b))
	var groups: Array = []
	var current: Array = []
	var last := 0
	for card in ordered:
		var at := int((card as Dictionary).get("from", 0))
		if current.is_empty() or float(at - last) <= gap_minutes:
			current.append(card)
		else:
			groups.append(_group(current))
			current = [card]
		last = at
	if not current.is_empty():
		groups.append(_group(current))
	return groups


static func cards_of(packed: Array) -> Array:
	var found: Array = []
	for lane in packed:
		if lane is Array:
			for card in lane:
				found.append(card)
	return found


static func midnights(start: int, finish: int) -> Array:
	var found: Array = []
	var night := 1440
	while night < finish:
		if night > start:
			found.append(night)
		night += 1440
		if night > finish + 1440 * 40:
			break
	return found


## Деления шкалы: самое мелкое, у которого подписи ещё не слипаются.
static func ticks(start: int, finish: int, pixels_per_minute: float, label_px: float) -> Dictionary:
	var scale := maxf(pixels_per_minute, 0.0001)
	var need := maxf(label_px, 8.0)
	var step := 1440
	for candidate in TICK_STEPS:
		if float(candidate) * scale >= need:
			step = candidate
			break
	var marks: Array = []
	var cursor := int(floor(float(start) / float(step))) * step
	if cursor < start:
		cursor += step
	var guard := 0
	while cursor <= finish and guard < 400:
		marks.append(cursor)
		cursor += step
		guard += 1
	var days: Array = []
	if finish - start > 1440:
		var day_start := int(floor(float(start) / 1440.0)) * 1440
		guard = 0
		while day_start < finish and guard < 80:
			var day_end := mini(day_start + 1440, finish)
			var shown := maxi(day_start, start)
			if day_end > shown:
				days.append({"day": int(day_start / 1440.0) + 1, "from": shown, "to": day_end})
			day_start += 1440
			guard += 1
	return {
		"step": step,
		"marks": marks,
		"midnights": midnights(start, finish),
		"days": days,
	}


static func clock(minute: int, long_window: bool) -> String:
	if long_window:
		return "день %d, %s" % [_day(minute), hm(minute)]
	return hm(minute)


static func hm(minute: int) -> String:
	var clock_minute := posmod(minute, 1440)
	return "%02d:%02d" % [int(clock_minute / 60.0), clock_minute % 60]


static func pixels_per_minute(track_px: float, window_minutes: int, zoom: float, fitted: bool) -> float:
	var span := maxf(float(window_minutes), 1.0)
	var fit := maxf(track_px, 1.0) / span
	var cap := 100.0 / MAX_MINUTES_PER_100PX
	var limit := maxf(fit, cap)
	if fitted:
		return fit
	return clampf(zoom, fit, limit)


static func _day(minute: int) -> int:
	return int(floor(float(minute) / 1440.0)) + 1


static func _group(cards: Array) -> Dictionary:
	var first: Dictionary = cards[0]
	var last: Dictionary = cards[cards.size() - 1]
	return {
		"cards": cards.duplicate(),
		"count": cards.size(),
		"from": int(first.get("from", 0)),
		"to": int(last.get("to", last.get("from", 0))),
		"circle": cards.size() >= 2,
	}


static func _place(rows: Array, card: Dictionary, floor: int) -> void:
	var index := floor
	while index < rows.size():
		var blocked := false
		for other in rows[index]:
			if overlaps(card, other):
				blocked = true
				break
		if not blocked:
			(rows[index] as Array).append(card)
			return
		index += 1
	rows.append([card])


static func _starts_before(a: Dictionary, b: Dictionary) -> bool:
	var a0 := int(a.get("from", 0))
	var b0 := int(b.get("from", 0))
	if a0 != b0:
		return a0 < b0
	return str(a.get("id", "")) < str(b.get("id", ""))


static func _default_before(a: Dictionary, b: Dictionary) -> bool:
	var a_character := str(a.get("kind", "")) == "character"
	var b_character := str(b.get("kind", "")) == "character"
	if a_character != b_character:
		return a_character
	return int(a.get("case_index", 0)) < int(b.get("case_index", 0))


static func _appeared_before(a: Dictionary, b: Dictionary) -> bool:
	var a_character := str(a.get("kind", "")) == "character"
	var b_character := str(b.get("kind", "")) == "character"
	if a_character != b_character:
		return a_character
	var a_born := int(a.get("born", 0))
	var b_born := int(b.get("born", 0))
	if a_born != b_born:
		return a_born < b_born
	return int(a.get("case_index", 0)) < int(b.get("case_index", 0))


static func _order_untimed(items: Array, characters: Array) -> Array:
	var groups := {}
	for item in items:
		if not (item is Dictionary):
			continue
		var id := str((item as Dictionary).get("character_id", ""))
		if not groups.has(id):
			groups[id] = []
		(groups[id] as Array).append(item)
	var ordered: Array = []
	for character_id in characters:
		var id := str(character_id)
		if groups.has(id):
			ordered.append_array(groups[id])
	return ordered
