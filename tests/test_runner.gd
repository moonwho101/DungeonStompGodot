# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Runs every test_* method of every suite in tests/suites:
#   godot --headless --xr-mode off --path . -s res://tests/test_runner.gd
# Options go after "--":
#   --suite=combat,loot   only these suites (file names in tests/suites)
#   --test=portal         only tests whose name contains this text
#   --verbose             list every check, and show what the game itself prints
# Drop --headless to include the suites that read pixels back from the GPU.
#
# A test fails when a check fails, when it logs an engine or script error, when it makes no checks at all
# (a script error silently ends a GDScript function, so its remaining checks would never run), when it leaves
# nodes behind in the scene tree, or when it is still waiting after TIMEOUT_MS.
# Exit code: 0 = everything passed, 1 = failures, 2 = nothing could be run.
extends SceneTree

const Suite := preload("res://tests/support/suite.gd")
const Fakes := preload("res://tests/support/fakes.gd")
const SUITE_DIR := "res://tests/suites"
const TIMEOUT_MS := 60000
# user:// points here while testing, so tests can save and load without touching the player's own run.
const USER_DIR := "Godot/app_userdata/Dungeon Stomp Tests"


class ErrorWatch:
	extends Logger
	var _errors := PackedStringArray()
	var _mutex := Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		_errors.append("%s (%s:%d)" % [rationale if rationale != "" else code, file, line])
		_mutex.unlock()

	func take() -> PackedStringArray:
		_mutex.lock()
		var out := _errors.duplicate()
		_errors.clear()
		_mutex.unlock()
		return out


var _watch := ErrorWatch.new()
var _suites := PackedStringArray()
var _filter := ""
var _verbose := false
var _current := ""
var _started := 0
var _tests := 0
var _checks := 0
var _failed := PackedStringArray()
var _skipped := PackedStringArray()


func _init() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if _current != "" and Time.get_ticks_msec() - _started > TIMEOUT_MS:
		Engine.print_to_stdout = true
		printerr("  FAIL %s: still waiting after %d s" % [_current, TIMEOUT_MS / 1000])
		_current = ""
		_remove_user_dir()
		quit(1)
	return false


func _run() -> void:
	OS.add_logger(_watch)
	if not _parse_args() or not _isolate_user_dir():
		quit(2)
		return
	var began := Time.get_ticks_msec()
	print("=== Dungeon Stomp tests ===")
	for suite_name in _suites:
		await _run_suite(suite_name)
	TDSModel.clear_cache()
	MD2Model.clear_cache()
	Materials.clear_caches()
	Monster.clear_shared()
	HandVisual.clear_shared()
	Suite.clear_shared()
	Fakes.clear_shared()
	_remove_user_dir()

	print("")
	if not _skipped.is_empty():
		print("Skipped (run without --headless): ", ", ".join(_skipped))
	print("=== %d tests, %d checks, %d failed, %.1f s ===" %
		[_tests, _checks, _failed.size(), (Time.get_ticks_msec() - began) / 1000.0])
	for name in _failed:
		printerr("FAILED: ", name)
	if _tests == 0 and _failed.is_empty():
		printerr("No tests were run")
		quit(2)
		return
	if _failed.is_empty():
		print("ALL TESTS PASSED")
	quit(0 if _failed.is_empty() else 1)


func _parse_args() -> bool:
	var available := PackedStringArray()
	for file in DirAccess.get_files_at(SUITE_DIR):
		if file.ends_with(".gd"):
			available.append(file.get_basename())
	available.sort()
	_suites = available
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--suite="):
			_suites = arg.trim_prefix("--suite=").split(",", false)
			for name in _suites:
				if name not in available:
					printerr("Unknown suite '%s'. Available: %s" % [name, ", ".join(available)])
					return false
		elif arg.begins_with("--test="):
			_filter = arg.trim_prefix("--test=")
		elif arg == "--verbose":
			_verbose = true
		else:
			printerr("Unknown option: ", arg)
			return false
	return true


func _isolate_user_dir() -> bool:
	var player_dir := OS.get_user_data_dir()
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name", USER_DIR)
	if not OS.get_user_data_dir().ends_with(USER_DIR):
		printerr("Could not move user:// away from the player's saves: ", OS.get_user_data_dir())
		return false
	_remove_user_dir()
	# The renderer keeps its shader cache in user:// too, and expects the folders it made there at startup.
	_mirror_folders(player_dir.path_join("shader_cache"), OS.get_user_data_dir().path_join("shader_cache"))
	return DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir()) == OK


func _mirror_folders(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for folder in DirAccess.get_directories_at(from):
		_mirror_folders(from.path_join(folder), to.path_join(folder))


func _remove_user_dir() -> void:
	var dir := OS.get_user_data_dir()
	if not dir.ends_with(USER_DIR) or not DirAccess.dir_exists_absolute(dir):
		return
	_remove_folder(dir)


func _remove_folder(dir: String) -> void:
	for folder in DirAccess.get_directories_at(dir):
		_remove_folder(dir.path_join(folder))
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)


func _run_suite(suite_name: String) -> void:
	var script := load("%s/%s.gd" % [SUITE_DIR, suite_name]) as GDScript
	if script == null or not script.can_instantiate():
		_watch.take()
		_failed.append(suite_name + " (does not compile)")
		return
	var suite: Suite = script.new()
	suite.tree = self
	suite.root = root
	suite.verbose = _verbose
	if suite.needs_renderer() and DisplayServer.get_name() == "headless":
		_skipped.append(suite_name)
		return
	print("\n", suite_name)
	for method in script.get_script_method_list():
		var name: String = method.name
		if name.begins_with("test_") and (_filter == "" or name.contains(_filter)):
			await _run_test(suite, suite_name, name)


func _run_test(suite: Suite, suite_name: String, name: String) -> void:
	_current = "%s.%s" % [suite_name, name]
	_started = Time.get_ticks_msec()
	suite.checks = 0
	suite.failures.clear()
	_watch.take()
	seed(hash(_current)) # The game rolls dice through the global RNG; the same test always gets the same rolls.
	if _verbose:
		print("  ", name)
	var nodes := root.get_child_count()
	# Only print() is silenced: Engine.print_error_messages would also hide errors from ErrorWatch.
	Engine.print_to_stdout = _verbose
	await suite.call(name)
	await process_frame # lets queue_free() finish
	Engine.print_to_stdout = true

	var failures := suite.failures.duplicate()
	for error in _watch.take():
		failures.append("logged an error: " + error)
	if suite.checks == 0:
		failures.append("made no checks")
	while root.get_child_count() > nodes:
		var leaked := root.get_child(root.get_child_count() - 1)
		failures.append("left a %s in the scene tree" % leaked.get_class())
		root.remove_child(leaked)
		leaked.free()
	_tests += 1
	_checks += suite.checks
	print("  %s %s (%d checks, %d ms)" % ["ok  " if failures.is_empty() else "FAIL",
		name.trim_prefix("test_").replace("_", " "), suite.checks, Time.get_ticks_msec() - _started])
	for failure in failures:
		printerr("         ", failure)
	if not failures.is_empty():
		_failed.append(_current)
	_current = ""
