class_name FactFilter
extends RefCounted
## Фильтр новых фактов (AI_PROTOCOL §4.7). Ложное срабатывание только зовёт дешёвую проверку.

const _HOURS := [
	"час", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять", "десять", "одиннадцать", "двенадцать",
]
const _HALF := [
	"первого", "второго", "третьего", "четвертого", "четвёртого", "пятого", "шестого", "седьмого", "восьмого", "девятого", "десятого", "одиннадцатого", "двенадцатого",
]
const _ABOUT := [
	"часа", "двух", "трех", "трёх", "четырех", "четырёх", "пяти", "шести", "семи", "восьми", "девяти", "десяти", "одиннадцати", "двенадцати", "полуночи", "полудня",
]


static func scan(reply: String, remark: String, seen: String) -> PackedStringArray:
	var text := "%s %s" % [reply, remark]
	var known := _words(seen)
	var allowed := seen.to_lower()
	var found: PackedStringArray = []
	var seen_words := {}
	for word in _split(text):
		var token := str(word.get("word", ""))
		var key := token.to_lower()
		if word.get("sentence") == true or not _capital(token) or key.length() < 2 or known.has(key):
			continue
		if seen_words.has(key):
			continue
		seen_words[key] = true
		found.append(token)
	var lower := text.to_lower()
	var clock := RegEx.new()
	clock.compile("(^|[^0-9])([0-9]{1,2}:[0-9]{2})([^0-9]|$)")
	var from := 0
	while true:
		var hit := clock.search(lower, from)
		if hit == null:
			break
		var mark := hit.get_string(2)
		if not allowed.contains(mark) and not found.has(mark):
			found.append(mark)
		from = hit.get_end(2)
	for phrase in _time_phrases(lower):
		if not allowed.contains(phrase) and not found.has(phrase):
			found.append(phrase)
	return found


static func _time_phrases(lower: String) -> PackedStringArray:
	var found: PackedStringArray = []
	for hour in _HOURS:
		_take(found, lower, "в %s" % hour)
	for hour in _HALF:
		_take(found, lower, "в половине %s" % hour)
	for hour in _ABOUT:
		_take(found, lower, "около %s" % hour)
	for phrase in ["после полуночи", "до полуночи", "в полночь", "в полдень", "около полуночи", "около полудня"]:
		_take(found, lower, phrase)
	return found


static func _take(found: PackedStringArray, text: String, phrase: String) -> void:
	var from := 0
	while true:
		var at := text.find(phrase, from)
		if at < 0:
			return
		var before_ok := at == 0 or not _letter(text.substr(at - 1, 1))
		var after := at + phrase.length()
		var after_ok := after >= text.length() or not _letter(text.substr(after, 1))
		if before_ok and after_ok:
			found.append(phrase)
			return
		from = at + 1


static func _words(text: String) -> Dictionary:
	var known := {}
	for word in _split(text):
		known[str(word.get("word", "")).to_lower()] = true
	return known


static func _split(text: String) -> Array:
	var found: Array = []
	var current := ""
	var sentence := true
	var length := text.length()
	for index in length + 1:
		var ch := "" if index == length else text.substr(index, 1)
		var join := false
		if current != "" and _joiner(ch) and index + 1 < length and _letter(text.substr(index + 1, 1)):
			join = true
		if ch != "" and (_letter(ch) or join):
			current += ch
			continue
		if current != "":
			found.append({"word": current, "sentence": sentence})
			current = ""
			sentence = false
		if ch == "." or ch == "?" or ch == "!" or ch == "…" or ch == "\n":
			sentence = true
	return found


static func _capital(token: String) -> bool:
	if token == "":
		return false
	var ch := token.substr(0, 1)
	return ch.to_lower() != ch.to_upper() and ch == ch.to_upper()


static func _letter(ch: String) -> bool:
	return ch.length() == 1 and ch.to_lower() != ch.to_upper()


static func _joiner(ch: String) -> bool:
	return ch == "-" or ch == "—" or ch == "'" or ch == "’" or ch == "ʼ"
