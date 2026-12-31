# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

@tool
extends EditorPlugin

var _exporter: DataExportPlugin
var _quest_manifest: QuestManifestPlugin


func _enter_tree() -> void:
	_exporter = DataExportPlugin.new()
	add_export_plugin(_exporter)
	_quest_manifest = QuestManifestPlugin.new()
	add_export_plugin(_quest_manifest)


func _exit_tree() -> void:
	remove_export_plugin(_exporter)
	remove_export_plugin(_quest_manifest)
	_exporter = null
	_quest_manifest = null


# Without com.oculus.supportedDevices, Horizon OS runs the APK in legacy compatibility mode, where
# xrEnumerateDisplayRefreshRatesFB offers only 72 Hz and the runtime drops back to it right after startup.
# com.oculus.vr.focusaware=true is required by the store (VRC.Quest.Input.4); XRRig handles the focus changes.
# Hand tracking is optional (controllers keep working). HIGH frequency is Meta's Fast Motion Mode: sword swings
# are fast enough to lose tracking at the default rate.
class QuestManifestPlugin extends EditorExportPlugin:
	const SUPPORTED_DEVICES := "quest2|quest3|quest3s|questpro"

	func _get_name() -> String:
		return "DungeonStompQuestManifest"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _is_openxr() -> bool:
		return get_option("xr_features/xr_mode") == 1

	func _get_android_manifest_application_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		if not _is_openxr():
			return ""
		var contents := '\n        <meta-data android:name="com.oculus.supportedDevices" android:value="%s" />\n' % SUPPORTED_DEVICES
		if _uses_hand_tracking():
			contents += '        <meta-data android:name="com.oculus.handtracking.version" android:value="V2.0" />\n'
			contents += '        <meta-data android:name="com.oculus.handtracking.frequency" android:value="HIGH" />\n'
		return contents

	func _uses_hand_tracking() -> bool:
		return _is_openxr() and ProjectSettings.get_setting("xr/openxr/extensions/hand_tracking", false)

	func _get_android_manifest_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		if not _uses_hand_tracking():
			return ""
		return """
    <uses-permission android:name="com.oculus.permission.HAND_TRACKING" />
    <uses-feature android:name="oculus.software.handtracking" android:required="false" />
"""

	func _get_android_manifest_activity_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		if not _is_openxr():
			return ""
		return """
			<meta-data android:name="com.oculus.vr.focusaware" android:value="true" />
            <intent-filter>
				<action android:name="android.intent.action.MAIN" />
				<category android:name="android.intent.category.DEFAULT" />
				<category android:name="com.oculus.intent.category.VR" />
				<category android:name="org.khronos.openxr.intent.category.IMMERSIVE_HMD" />
            </intent-filter>
"""


# The data folders carry .gdignore (so the importer leaves the raw files alone), which also hides them
# from the exporter. Desktop builds read them next to the executable; Android and Web have no such folder,
# so the raw files are added straight into the .pck where DataPaths finds them under res://.
class DataExportPlugin extends EditorExportPlugin:
	const FOLDERS := ["Assets", "bin", "Sounds", "Midi"]
	const SKIP_EXTENSIONS := ["gdignore", "max", "import", "uid"]
	# Source art for res://icons/ (see tools/generate_icons.py); the game never loads it.
	const SKIP_FILES := ["res://Assets/icon.png"]
	# The web build only packs the file types the game reads, to keep the browser download small
	# (and the .pck under GitHub's 100 MB per-file limit).
	const WEB_FOLDERS := {
		"Assets": ["jpg", "png", "md2", "3ds"],
		"bin": ["dat", "map", "mod", "cmp", "snd", "txt"],
		"Sounds": ["wav"],
		"Midi": ["mp3"],
	}

	func _get_name() -> String:
		return "DungeonStompDataExport"

	func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		var count := 0
		if features.has("android"):
			for folder: String in FOLDERS:
				count += _add_dir("res://" + folder)
		elif features.has("web"):
			for folder: String in WEB_FOLDERS:
				count += _add_dir("res://" + folder, WEB_FOLDERS[folder])
		else:
			return
		print("DungeonStompDataExport: packed %d data files" % count)

	# allowed: when non-empty, only files with these (lower-case) extensions are packed.
	func _add_dir(dir_path: String, allowed: Array = []) -> int:
		if not DirAccess.dir_exists_absolute(dir_path):
			push_error("DungeonStompDataExport: missing data directory " + dir_path)
			return 0
		var count := 0
		for f in DirAccess.get_files_at(dir_path):
			var ext := f.get_extension().to_lower()
			var file_path := dir_path.path_join(f)
			if f.begins_with(".") or SKIP_EXTENSIONS.has(ext) or SKIP_FILES.has(file_path):
				continue
			if not allowed.is_empty() and not allowed.has(ext):
				continue
			add_file(file_path, FileAccess.get_file_as_bytes(file_path), false)
			count += 1
		for d in DirAccess.get_directories_at(dir_path):
			if not d.begins_with("."):
				count += _add_dir(dir_path.path_join(d), allowed)
		return count
