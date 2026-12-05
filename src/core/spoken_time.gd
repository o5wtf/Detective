class_name SpokenTime
extends RefCounted
## Сравнение названного времени с часом дела. Слова в цифры переводит проверка,
## здесь только числа: допуск, 12-часовой круг и размытая полоса.


const EXACT_MINUTES := 5
const FUZZY_MINUTES := 40


static func parse_clock(text: String) -> int:
	var raw := text.strip_edges()
	var pattern := RegEx.new()
	if pattern.compile("^(\\d{1,2}):(\\d{2})$") != OK:
		return -1
	var hit := pattern.search(raw)
	if hit == null:
		return -1
	var hour := int(hit.get_string(1))
	var minute := int(hit.get_string(2))
	if hour > 23 or minute > 59:
		return -1
	return hour * 60 + minute


static func clock_distance(left: int, right: int) -> int:
	var diff := absi(left - right) % 1440
	return mini(diff, 1440 - diff)


## Без пометки дня или ночи подходит и другой полукруг: 01:30 и 13:30.
static func matches(said: int, case_clock: int, day_marked: bool, tolerance: int) -> bool:
	if said < 0 or case_clock < 0:
		return false
	var wanted := case_clock % 1440
	var named := said % 1440
	if clock_distance(named, wanted) <= tolerance:
		return true
	if day_marked:
		return false
	return clock_distance(named, (wanted + 720) % 1440) <= tolerance


## «ночи», «утра», цифры от 13 и «00:» фиксируют половину суток.
static func day_marked(phrase: String) -> bool:
	var folded := normalize(phrase)
	for word in ["ночи", "ночью", "ночь", "утра", "утром", "утро", "дня", "днем", "вечера", "вечером", "вечер", "пополудни", "пополуночи", "полуноч", "полден"]:
		if folded.contains(word):
			return true
	var pattern := RegEx.new()
	if pattern.compile("(\\d{1,2})[:.](\\d{2})") != OK:
		return false
	var from := 0
	while true:
		var hit := pattern.search(phrase, from)
		if hit == null:
			return false
		var hour := int(hit.get_string(1))
		var token := hit.get_string(1)
		if hour >= 13 or (hour == 0 and token.length() >= 2):
			return true
		from = hit.get_end()
	return false


## Кладёт «ЧЧ:ММ» на те сутки окна, где метка ближе к часу дела.
## Час до 12:00 мог быть сказан по 12-часовому кругу: «одиннадцать двадцать» — и 11:20, и 23:20.
static func place(clock_min: int, case_absolute: int, window_start: int, window_end: int) -> int:
	var clock := posmod(clock_min, 1440)
	var clocks: Array = [clock]
	if clock < 720:
		clocks.append(clock + 720)
	var best := -1
	var best_dist := 1 << 30
	for day in range(0, 4):
		for option in clocks:
			var absolute := day * 1440 + int(option)
			if absolute < window_start - FUZZY_MINUTES or absolute > window_end + FUZZY_MINUTES:
				continue
			var dist := absi(absolute - case_absolute)
			if dist < best_dist:
				best = absolute
				best_dist = dist
	if best < 0:
		var day := int(floor(float(case_absolute) / 1440.0))
		for option in clocks:
			var absolute := day * 1440 + int(option)
			var dist := absi(absolute - case_absolute)
			if dist < best_dist:
				best = absolute
				best_dist = dist
	return best


static func contains_quote(quote: String, reply: String) -> bool:
	var needle := normalize(quote)
	if needle == "":
		return false
	return normalize(reply).contains(needle)


static func normalize(text: String) -> String:
	var lower := text.to_lower().replace("ё", "е")
	var out := ""
	var spaced := false
	for index in lower.length():
		var ch := lower.substr(index, 1)
		var gap := ch == " " or ch == "\n" or ch == "\t" or ch == "\r" or ch == "\u00a0"
		if gap:
			if not spaced and out != "":
				out += " "
			spaced = true
		else:
			spaced = false
			out += ch
	return out.strip_edges()


## Готовая фраза, которую персонаж может сказать дословно. Цифры он сам не переводит.
static func phrase_for(absolute: int) -> String:
	var clock := posmod(absolute, 1440)
	var hour := int(clock / 60)
	var minute := clock % 60
	if hour == 0 and minute > 0:
		return hour_minutes_phrase(minute, "первого")
	if minute == 0:
		if hour == 0:
			return "двенадцать ночи"
		if hour == 1 or hour == 13:
			return "час ночи" if hour == 1 else "час дня"
		return "ровно %s %s" % [_hour_nom(hour), _part_of(hour)]
	if minute < 10:
		return "%s ноль %s %s" % [_hour_nom(hour), _minute_nom(minute), _part_of(hour)]
	return "%s %s %s" % [_hour_nom(hour), _minute_nom(minute), _part_of(hour)]


## «сорок одну минуту первого», «пять минут второго». 11–14 всегда «минут».
static func hour_minutes_phrase(minute: int, ordinal: String) -> String:
	return "%s %s" % [_minute_with_noun(minute), ordinal]


static func span_phrase(start: int, finish: int) -> String:
	return "с %s до %s" % [_phrase_side(start), _phrase_side(finish)]


## Что сказано в куске реплики: момент, промежуток или ничего.
## «Полвторого», «в половине» и «около» — момент. «Без десяти» — момент. «Ближе» и «где-то» часом не считаются.
static func read_spoken(text: String) -> Dictionary:
	var words := _tokens(text)
	if words.is_empty():
		return _none()
	var interval := _read_interval(words)
	if str(interval.get("kind", "")) == "interval":
		return interval
	var exact := _read_exact(words)
	if str(exact.get("kind", "")) == "exact":
		return exact
	return _none()


static func _none() -> Dictionary:
	return {"kind": "none", "clock": "", "phrase": "", "center": "", "from": "", "to": ""}


static func _exact(hour: int, minute: int, phrase: String) -> Dictionary:
	return {
		"kind": "exact",
		"clock": _hhmm(hour, minute),
		"phrase": phrase,
		"center": "",
		"from": "",
		"to": "",
	}


static func _interval(start_h: int, start_m: int, end_h: int, end_m: int, phrase: String) -> Dictionary:
	return {
		"kind": "interval",
		"clock": "",
		"phrase": phrase,
		"center": "",
		"from": _hhmm(start_h, start_m),
		"to": _hhmm(end_h, end_m),
	}


static func _hhmm(hour: int, minute: int) -> String:
	var h := posmod(hour, 24)
	var m := posmod(minute, 60)
	return "%02d:%02d" % [h, m]


static func _part_of(hour: int) -> String:
	var h := posmod(hour, 24)
	if h >= 5 and h <= 11:
		return "утра"
	if h >= 12 and h <= 17:
		return "дня"
	if h >= 18 and h <= 23:
		return "вечера"
	return "ночи"


static func _hour_nom(hour: int) -> String:
	var names := ["двенадцать", "час", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять", "десять", "одиннадцать"]
	return names[posmod(hour, 12)]


static func _hour_gen(hour: int) -> String:
	var names := ["двенадцати", "часа", "двух", "трех", "четырех", "пяти", "шести", "семи", "восьми", "девяти", "десяти", "одиннадцати"]
	return names[posmod(hour, 12)]


static func _minute_nom(minute: int) -> String:
	return _number_words(minute, false)


static func _minute_with_noun(minute: int) -> String:
	var n := posmod(minute, 60)
	return "%s %s" % [_minute_cardinal(n), _minute_noun(n)]


static func _minute_noun(n: int) -> String:
	var tail := n % 10
	if n >= 11 and n <= 14:
		return "минут"
	if tail == 1:
		return "минуту"
	if tail >= 2 and tail <= 4:
		return "минуты"
	return "минут"


static func _minute_cardinal(value: int) -> String:
	var n := posmod(value, 60)
	if n < 10:
		return _minute_unit(n)
	if n < 20:
		return _teen(n, false)
	var ten := int(n / 10) * 10
	var rest := n % 10
	var head := _ten(ten, false)
	if rest == 0:
		return head
	return "%s %s" % [head, _minute_unit(rest)]


static func _minute_unit(n: int) -> String:
	if n == 1:
		return "одну"
	if n == 2:
		return "две"
	return _unit(n, false)


static func _is_minute_noun(word: String) -> bool:
	return word == "минут" or word == "минуту" or word == "минуты" or word == "минута"


static func _minute_gen(minute: int) -> String:
	return _number_words(minute, true)


static func _number_words(value: int, genitive: bool) -> String:
	var n := posmod(value, 60)
	if n < 10:
		return _unit(n, genitive)
	if n < 20:
		return _teen(n, genitive)
	var ten := int(n / 10) * 10
	var rest := n % 10
	var head := _ten(ten, genitive)
	if rest == 0:
		return head
	return "%s %s" % [head, _unit(rest, genitive)]


static func _unit(n: int, genitive: bool) -> String:
	var plain := ["ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять"]
	var bent := ["ноля", "одного", "двух", "трех", "четырех", "пяти", "шести", "семи", "восьми", "девяти"]
	return bent[n] if genitive else plain[n]


static func _teen(n: int, genitive: bool) -> String:
	var plain := ["десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать", "пятнадцать", "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать"]
	var bent := ["десяти", "одиннадцати", "двенадцати", "тринадцати", "четырнадцати", "пятнадцати", "шестнадцати", "семнадцати", "восемнадцати", "девятнадцати"]
	return bent[n - 10] if genitive else plain[n - 10]


static func _ten(n: int, genitive: bool) -> String:
	if n == 20:
		return "двадцати" if genitive else "двадцать"
	if n == 30:
		return "тридцати" if genitive else "тридцать"
	if n == 40:
		return "сорока" if genitive else "сорок"
	if n == 50:
		return "пятидесяти" if genitive else "пятьдесят"
	return _unit(int(n / 10), genitive)


static func _phrase_side(absolute: int) -> String:
	var clock := posmod(absolute, 1440)
	var hour := int(clock / 60)
	var minute := clock % 60
	var part := _part_of(hour)
	if hour == 1 and minute == 0:
		return "часу ночи"
	if minute == 0:
		return "%s %s" % [_hour_gen(hour), part]
	return "%s %s %s" % [_hour_gen(hour), _minute_gen(minute), part]


static func _tokens(text: String) -> PackedStringArray:
	var folded := normalize(text)
	var clean := ""
	for index in folded.length():
		var ch := folded.substr(index, 1)
		var keep := ch == ":" or (ch >= "0" and ch <= "9") or ch.to_lower() != ch.to_upper()
		clean += ch if keep else " "
	var parts := clean.split(" ", false)
	var words := PackedStringArray()
	for part in parts:
		words.append(str(part))
	return words


static func _read_interval(words: PackedStringArray) -> Dictionary:
	for index in words.size():
		var word := str(words[index])
		if word != "с" and word != "между":
			continue
		var opener := "до" if word == "с" else "и"
		var left := _take_clock(words, index + 1)
		if not left.get("ok"):
			continue
		var mid := int(left.get("next", index + 1))
		if mid >= words.size() or str(words[mid]) != opener:
			continue
		var right := _take_clock(words, mid + 1)
		if not right.get("ok"):
			continue
		var start_h := int(left.get("hour", 0))
		var start_m := int(left.get("minute", 0))
		var end_h := int(right.get("hour", 0))
		var end_m := int(right.get("minute", 0))
		if not bool(left.get("marked", false)) and start_h < 12 and (end_h > start_h + 12 or (end_h < start_h and end_h < 12)):
			start_h = (start_h + 12) % 24
		elif not bool(left.get("marked", false)) and start_h < 12 and end_h >= 13 and start_h + 12 <= end_h:
			start_h += 12
		var phrase := " ".join(_slice(words, index, int(right.get("next", mid + 1))))
		return _interval(start_h, start_m, end_h, end_m, phrase)
	return _none()


## Часы, названные вслух: цифры и точные слова.
## «Около» и «примерно» не прячут час за собой. «Ближе» и «где-то» часом не считаются.
static func named_clocks(text: String) -> Array:
	var words := _tokens(text)
	var found: Array = []
	var index := 0
	while index < words.size():
		var skipped := _skip_loose_time(words, index)
		if skipped > index:
			index = skipped
			continue
		var taken := _take_clock(words, index)
		if not taken.get("ok"):
			index += 1
			continue
		found.append(int(taken.get("hour", 0)) * 60 + int(taken.get("minute", 0)))
		index = maxi(int(taken.get("next", index + 1)), index + 1)
	return found


static func _skip_loose_time(words: PackedStringArray, index: int) -> int:
	if index < 0 or index >= words.size():
		return index
	var word := str(words[index])
	var loose := word == "ближе" or word == "где-то"
	if word == "где" and index + 1 < words.size() and str(words[index + 1]) == "то":
		loose = true
		index += 1
	if word == "часа" and index + 1 < words.size() and str(words[index + 1]) == "в":
		loose = true
		index += 1
	if not loose:
		return index
	var cursor := index + 1
	if cursor < words.size() and str(words[cursor]) == "к":
		cursor += 1
	var taken := _take_clock(words, cursor)
	if taken.get("ok"):
		return int(taken.get("next", cursor))
	return index + 1


static func _is_half_word(word: String) -> bool:
	if word == "половина" or word == "половине" or word == "половину":
		return true
	if word.begins_with("пол") and _ordinal_hour(word.substr(3)) > 0:
		return true
	return false


static func _read_exact(words: PackedStringArray) -> Dictionary:
	var best: Dictionary = _none()
	var best_at := 9999
	for index in words.size():
		var taken := _take_clock(words, index)
		if not taken.get("ok"):
			continue
		var bare := int(taken.get("minute", 0)) == 0 and not bool(taken.get("marked", false)) and int(taken.get("next", index + 1)) == index + 1
		if bare:
			var prev := "" if index == 0 else str(words[index - 1])
			if prev != "около" and prev != "примерно":
				continue
		if index < best_at:
			best_at = index
			var phrase := " ".join(_slice(words, index, int(taken.get("next", index + 1))))
			best = _exact(int(taken.get("hour", 0)), int(taken.get("minute", 0)), phrase)
			break
	return best


static func _take_clock(words: PackedStringArray, index: int) -> Dictionary:
	if index < 0 or index >= words.size():
		return {"ok": false}
	var cursor := index
	if str(words[cursor]) == "ровно":
		cursor += 1
	if cursor < words.size() and str(words[cursor]) == "в":
		cursor += 1
	if cursor >= words.size():
		return {"ok": false}
	var word := str(words[cursor])
	var digital := parse_clock(word)
	if digital >= 0:
		return _clock_hit(int(digital / 60), digital % 60, true, cursor + 1)
	if _is_half_word(word):
		return _half_clock(words, cursor)
	var without := _without_minutes(words, cursor)
	if without.get("ok"):
		return without
	var quarter := _quarter_past(words, cursor)
	if quarter.get("ok"):
		return quarter
	var ordinal_minutes := _minutes_of_hour(words, cursor)
	if ordinal_minutes.get("ok"):
		return ordinal_minutes
	return _cardinal_clock(words, cursor)


static func _half_clock(words: PackedStringArray, index: int) -> Dictionary:
	var word := str(words[index])
	if word.begins_with("пол") and word != "половина" and word != "половине" and word != "половину":
		var glued := _ordinal_hour(word.substr(3))
		if glued < 1:
			return {"ok": false}
		return _clock_hit(11 if glued == 12 else glued - 1, 30, glued == 12, index + 1)
	if index + 1 >= words.size():
		return {"ok": false}
	var hour := _ordinal_hour(str(words[index + 1]))
	if hour < 1:
		return {"ok": false}
	return _clock_hit(11 if hour == 12 else hour - 1, 30, hour == 12, index + 2)


static func _clock_hit(hour: int, minute: int, marked: bool, next: int) -> Dictionary:
	return {"ok": true, "hour": posmod(hour, 24), "minute": posmod(minute, 60), "marked": marked, "next": next}


static func _without_minutes(words: PackedStringArray, index: int) -> Dictionary:
	if str(words[index]) != "без" or index + 1 >= words.size():
		return {"ok": false}
	var minute := 0
	var cursor := index + 1
	if str(words[cursor]) == "четверти":
		minute = 15
		cursor += 1
	else:
		var amount := _minute_value(str(words[cursor]))
		if amount < 1 or amount > 59:
			return {"ok": false}
		minute = amount
		cursor += 1
		if cursor < words.size() and _is_minute_noun(str(words[cursor])):
			cursor += 1
	if cursor >= words.size():
		return {"ok": false}
	var hour := _hour_value(str(words[cursor]))
	if hour < 0:
		return {"ok": false}
	cursor += 1
	var marked := false
	if cursor < words.size() and _is_part(str(words[cursor])):
		marked = true
		hour = _apply_part(hour, str(words[cursor]))
		cursor += 1
	var total := hour * 60 - minute
	if total < 0:
		total += 1440
	return _clock_hit(int(total / 60), total % 60, marked, cursor)


static func _quarter_past(words: PackedStringArray, index: int) -> Dictionary:
	if str(words[index]) != "четверть" or index + 1 >= words.size():
		return {"ok": false}
	var hour := _ordinal_hour(str(words[index + 1]))
	if hour < 1:
		return {"ok": false}
	return _clock_hit(hour - 1, 15, false, index + 2)


static func _minutes_of_hour(words: PackedStringArray, index: int) -> Dictionary:
	var minute := _compound_minute(words, index)
	if int(minute.get("value", -1)) < 0:
		return {"ok": false}
	var cursor := int(minute.get("next", index))
	if cursor >= words.size() or not _is_minute_noun(str(words[cursor])):
		return {"ok": false}
	cursor += 1
	if cursor >= words.size():
		return {"ok": false}
	var ordinal := _ordinal_hour(str(words[cursor]))
	if ordinal < 1:
		return {"ok": false}
	cursor += 1
	var hour := ordinal - 1
	if ordinal == 12:
		hour = 23
	var marked := ordinal == 12
	if cursor < words.size() and _is_part(str(words[cursor])):
		var part := str(words[cursor])
		if part == "утра" or part == "утром":
			hour = 11 if ordinal == 12 else hour
			marked = true
		else:
			hour = _apply_part(hour if hour < 12 else hour, part)
			if ordinal == 12 and (part == "вечера" or part == "вечером" or part == "ночи" or part == "ночью"):
				hour = 23
			marked = true
		cursor += 1
	return _clock_hit(hour, int(minute.get("value", 0)), marked, cursor)


static func _cardinal_clock(words: PackedStringArray, index: int) -> Dictionary:
	var word := str(words[index])
	if word == "полночь" or word == "полуночи":
		return _finish_part(words, index + 1, 0, 0, true)
	if word == "полдень" or word == "полудня":
		return _finish_part(words, index + 1, 12, 0, true)
	var hour := _hour_value(word)
	if hour < 0:
		return {"ok": false}
	var cursor := index + 1
	if cursor < words.size() and (str(words[cursor]) == "час" or str(words[cursor]) == "часа" or str(words[cursor]) == "часов"):
		cursor += 1
	var minute := 0
	if cursor < words.size() and str(words[cursor]) == "ноль" and cursor + 1 < words.size():
		var ones := _minute_value(str(words[cursor + 1]))
		if ones >= 0 and ones < 10:
			minute = ones
			cursor += 2
	elif cursor < words.size():
		var compound := _compound_minute(words, cursor)
		if int(compound.get("value", -1)) >= 0 and not _is_minute_noun(str(words[cursor])):
			var next_word := "" if int(compound.get("next", cursor)) >= words.size() else str(words[int(compound.get("next", cursor))])
			if next_word != "первого" and _ordinal_hour(str(words[cursor])) < 0:
				minute = int(compound.get("value", 0))
				cursor = int(compound.get("next", cursor))
				if cursor < words.size() and _is_minute_noun(str(words[cursor])):
					cursor += 1
	return _finish_part(words, cursor, hour, minute, false)


static func _finish_part(words: PackedStringArray, cursor: int, hour: int, minute: int, marked: bool) -> Dictionary:
	if cursor < words.size() and _is_part(str(words[cursor])):
		hour = _apply_part(hour, str(words[cursor]))
		marked = true
		cursor += 1
	elif not marked and hour == 12 and minute > 0:
		hour = 0
	return _clock_hit(hour, minute, marked, cursor)


static func _compound_minute(words: PackedStringArray, index: int) -> Dictionary:
	if index >= words.size():
		return {"value": -1, "next": index}
	var first := _minute_value(str(words[index]))
	if first < 0:
		return {"value": -1, "next": index}
	if first >= 20 and first % 10 == 0 and index + 1 < words.size():
		var second := _minute_value(str(words[index + 1]))
		if second >= 1 and second <= 9:
			return {"value": first + second, "next": index + 2}
	if first > 59:
		return {"value": -1, "next": index}
	return {"value": first, "next": index + 1}


static func _apply_part(hour: int, part: String) -> int:
	var h := hour % 12
	if part == "ночи" or part == "ночью":
		return 0 if h == 0 else h
	if part == "утра" or part == "утром":
		return 0 if h == 0 else h
	if part == "дня" or part == "днем":
		if h == 0:
			return 12
		return h if h >= 5 else h + 12
	if part == "вечера" or part == "вечером" or part == "вечер":
		if h == 0:
			return 12
		return h + 12
	return hour


static func _is_part(word: String) -> bool:
	return word == "ночи" or word == "ночью" or word == "утра" or word == "утром" or word == "дня" or word == "днем" or word == "вечера" or word == "вечером" or word == "вечер"


static func _hour_value(word: String) -> int:
	var hours := {
		"час": 1, "часа": 1, "часу": 1, "часом": 1,
		"два": 2, "двух": 2, "двум": 2,
		"три": 3, "трех": 3, "трем": 3,
		"четыре": 4, "четырех": 4,
		"пять": 5, "пяти": 5,
		"шесть": 6, "шести": 6,
		"семь": 7, "семи": 7,
		"восемь": 8, "восьми": 8,
		"девять": 9, "девяти": 9, "девятью": 9,
		"десять": 10, "десяти": 10, "десятью": 10,
		"одиннадцать": 11, "одиннадцати": 11,
		"двенадцать": 12, "двенадцати": 12, "двенадцатью": 12,
	}
	if hours.has(word):
		return int(hours[word])
	return -1


static func _ordinal_hour(word: String) -> int:
	var hours := {
		"первого": 1, "первом": 1,
		"второго": 2, "втором": 2,
		"третьего": 3, "третьем": 3,
		"четвертого": 4,
		"пятого": 5,
		"шестого": 6,
		"седьмого": 7,
		"восьмого": 8,
		"девятого": 9,
		"десятого": 10,
		"одиннадцатого": 11,
		"двенадцатого": 12,
	}
	if hours.has(word):
		return int(hours[word])
	return -1


static func _minute_value(word: String) -> int:
	var values := {
		"ноль": 0, "ноля": 0,
		"один": 1, "одна": 1, "одну": 1, "одной": 1, "одного": 1,
		"два": 2, "две": 2, "двух": 2,
		"три": 3, "трех": 3,
		"четыре": 4, "четырех": 4,
		"пять": 5, "пяти": 5,
		"шесть": 6, "шести": 6,
		"семь": 7, "семи": 7,
		"восемь": 8, "восьми": 8,
		"девять": 9, "девяти": 9,
		"десять": 10, "десяти": 10,
		"одиннадцать": 11, "одиннадцати": 11,
		"двенадцать": 12, "двенадцати": 12,
		"тринадцать": 13, "тринадцати": 13,
		"четырнадцать": 14, "четырнадцати": 14,
		"пятнадцать": 15, "пятнадцати": 15,
		"шестнадцать": 16, "шестнадцати": 16,
		"семнадцать": 17, "семнадцати": 17,
		"восемнадцать": 18, "восемнадцати": 18,
		"девятнадцать": 19, "девятнадцати": 19,
		"двадцать": 20, "двадцати": 20,
		"тридцать": 30, "тридцати": 30,
		"сорок": 40, "сорока": 40,
		"пятьдесят": 50, "пятидесяти": 50,
	}
	if values.has(word):
		return int(values[word])
	return -1


static func _slice(words: PackedStringArray, start: int, finish: int) -> PackedStringArray:
	var out := PackedStringArray()
	var last := mini(finish, words.size())
	for index in range(maxi(start, 0), last):
		out.append(str(words[index]))
	return out
