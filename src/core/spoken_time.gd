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
static func place(clock_min: int, case_absolute: int, window_start: int, window_end: int) -> int:
	var clock := posmod(clock_min, 1440)
	var best := -1
	var best_dist := 1 << 30
	for day in range(0, 4):
		var absolute := day * 1440 + clock
		if absolute < window_start - FUZZY_MINUTES or absolute > window_end + FUZZY_MINUTES:
			continue
		var dist := absi(absolute - case_absolute)
		if dist < best_dist:
			best = absolute
			best_dist = dist
	if best < 0:
		var day := int(floor(float(case_absolute) / 1440.0))
		best = day * 1440 + clock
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
