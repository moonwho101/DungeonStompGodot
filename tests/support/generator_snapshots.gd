# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	for i in cases.size():
		# JSON decodes numbers as floats; these cases exercise integer seeds.
		if cases[i].get("seed") is float:
			cases[i]["seed"] = int(cases[i]["seed"])
		seed(i + 123)
		var map := DungeonGenerator.generate(cases[i])
		var file := FileAccess.open(args[1].path_join("%d.map" % i), FileAccess.WRITE)
		if file == null or map == "":
			push_error("Could not generate snapshot %d" % i)
			quit(1)
			return
		file.store_string(map)
		file.close()
	quit()
