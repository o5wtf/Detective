class_name BuildInfo
extends RefCounted
## Номер сборки пишет CI в res://build_info.cfg перед экспортом. В git файла нет.

const STEP := "10а"
const PATH := "res://build_info.cfg"


static func version_line() -> String:
	var number := "—"
	var commit := "локально"
	var file := ConfigFile.new()
	if file.load(PATH) == OK:
		var raw_number := str(file.get_value("build", "number", "")).strip_edges()
		var raw_commit := str(file.get_value("build", "commit", "")).strip_edges()
		if raw_number != "":
			number = raw_number
		if raw_commit != "":
			commit = raw_commit
	return "v2 · шаг %s · сборка %s · %s" % [STEP, number, commit]
