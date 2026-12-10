extends RefCounted
## Отдельная временная копия игры. Ключи и обычный профиль в неё не копируются.

const BOOT := "res://author/player_boot.gd"
const PROFILE_ROOT := "DetectiveCasePreviews"
const PROJECT_FILES := ["project.godot", BOOT,
	".godot/global_script_class_cache.cfg", ".godot/uid_cache.bin"]
const RESOURCE_DIRS := ["src", "ui", "assets", "cases", ".godot/imported"]


static func start(work, headless: bool) -> Dictionary:
	if not work.check().get("ok"):
		return {"error": "Исправьте ошибки формата перед запуском."}
	var folder := DirAccess.create_temp("detective-player", true)
	if folder == null:
		return {"error": "Не удалось создать временную папку игры."}
	var root := folder.get_current_dir()
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var profile := PROFILE_ROOT.path_join(token)
	if not _prepare(root, profile, work.raw):
		_remove_tree(root)
		return {"error": "Не удалось подготовить игру. Проверьте импорт ресурсов Godot."}
	var args := PackedStringArray(["--path", root, "--log-file", root.path_join("preview.log"), "--script", BOOT])
	if headless:
		args.insert(0, "--headless")
	else:
		args.append_array(["--rendering-method", RenderingServer.get_current_rendering_method()])
	args.append_array(["--", profile])
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid < 0:
		_remove_tree(root)
		return {"error": "Не удалось запустить отдельное окно игры."}
	return {"pid": pid, "root": root, "profile": profile}


static func dispose(run: Dictionary) -> void:
	var root: String = run.root
	var receipt := ConfigFile.new()
	if receipt.load(root.path_join("preview.cfg")) == OK:
		var path := str(receipt.get_value("preview", "profile_path", ""))
		# Удаляем только собственный профиль с ожидаемым уникальным именем.
		if path.is_absolute_path() and path.simplify_path() == path and path.ends_with("/" + str(run.profile)):
			_remove_tree(path)
	_remove_tree(root)


static func _prepare(root: String, profile: String, raw: Dictionary) -> bool:
	for path in PROJECT_FILES:
		var relative: String = str(path).trim_prefix("res://")
		var destination := root.path_join(relative)
		if DirAccess.make_dir_recursive_absolute(destination.get_base_dir()) != OK:
			return false
		if DirAccess.copy_absolute("res://" + relative, destination) != OK:
			return false
	for path in RESOURCE_DIRS:
		if not _copy_tree("res://" + str(path), root.path_join(str(path))):
			return false
	var override := ConfigFile.new()
	override.set_value("application", "config/name", "Detective · Просмотр дела")
	override.set_value("application", "config/use_custom_user_dir", true)
	override.set_value("application", "config/custom_user_dir_name", profile)
	override.set_value("audio", "driver/enable_input", false)
	if override.save(root.path_join("override.cfg")) != OK:
		return false
	var trial := raw.duplicate(true)
	trial["id"] = "trial_" + profile.get_file()
	var file := FileAccess.open(root.path_join("player_preview.json"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(trial, "\t", false))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok


static func _copy_tree(source: String, dest: String) -> bool:
	var dir := DirAccess.open(source)
	if dir == null or DirAccess.make_dir_recursive_absolute(dest) != OK:
		return false
	for name in dir.get_files():
		if not dir.is_link(name) and DirAccess.copy_absolute(source.path_join(name), dest.path_join(name)) != OK:
			return false
	for name in dir.get_directories():
		if not dir.is_link(name) and not _copy_tree(source.path_join(name), dest.path_join(name)):
			return false
	return true


static func _remove_tree(path: String) -> void:
	var parent := DirAccess.open(path.get_base_dir())
	if parent == null or parent.is_link(path.get_file()):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		if dir.is_link(name):
			dir.remove(name)
		else:
			_remove_tree(path.path_join(name))
	DirAccess.remove_absolute(path)
