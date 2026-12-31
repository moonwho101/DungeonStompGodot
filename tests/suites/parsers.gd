# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# The classic text formats: level maps, texture aliases and the model list.
extends "res://tests/support/suite.gd"


func _level(text: String) -> Parsers.LevelMapParser:
	var level := Parsers.LevelMapParser.new()
	level.parse_text(text)
	return level


func test_level_map() -> void:
	var level := _level("""// a comment

OBJECT startpos
CO_ORDINATES 100.0 0.0 200.0
ROT_ANGLE 90
OBJECT !monster1
CO_ORDINATES	500.0   0.0 300.0
ROT_ANGLE 45 GOBLIN goblin 2 0
""")
	check(level.instances.size() == 2 and level.instances[0].is_start_pos, "comments and blank lines are skipped")
	check(level.start_pos == Vector3(100, 128, 200) and level.start_rot == 90.0, "the start is at eye height above its coordinates")
	var goblin: Parsers.MapInstance = level.instances[1]
	check(goblin.model_name == "GOBLIN" and goblin.texture_alias == "goblin" and goblin.monster_id == 2 and goblin.rot == 45.0
		and Vector3(goblin.x, goblin.y, goblin.z) == Vector3(500, 28, 300), "tabs and repeated spaces separate fields")


func test_level_lights() -> void:
	var level := _level("""OBJECT LIGHT_SOURCE
CO_ORDINATES 1 2 3
LIGHT_SOURCE Spotlight POS 10 20 30 DIR 0.5 -1 0 COLOUR 11.5 0.5 0.0
OBJECT LIGHT_SOURCE
CO_ORDINATES 1 2 3
LIGHT_SOURCE flicker
""")
	check_eq(level.lights.size(), 2, "both lights are found")
	var spot: Parsers.LightSource = level.lights[0]
	check(spot.type == "spotlight" and spot.pos == Vector3(10, 48, 30) and spot.dir == Vector3(0.5, -1, 0) and spot.color == Vector3(11.5, 0.5, 0),
		"position, direction and brighter-than-white colours are read")
	var flicker: Parsers.LightSource = level.lights[1]
	check(flicker.type == "flicker" and flicker.pos == Vector3(1, 30, 3), "a light without a position uses its object's")


func test_malformed_maps_dont_crash() -> void:
	var level := _level("CO_ORDINATES 1 2 3\nOBJECT\nCO_ORDINATES 5\nROT_ANGLE\nOBJECT thing\nCO_ORDINATES a b c\nROT_ANGLE x\nLIGHT_SOURCE\nSHADOW\n")
	check(level.instances.size() == 2 and level.instances[0].x == 5.0 and level.instances[1].x == 0.0, "missing and garbled numbers become zero")
	check(_level("").instances.is_empty(), "an empty file has no instances")


func test_texture_aliases() -> void:
	var textures := Parsers.TextureManager.new()
	textures.load_textures_dat("bin/textures.dat")
	check(textures.aliases.size() > 100 and textures.get_texture_path(" WALL1 ") == textures.aliases["wall1"], "aliases are found whatever the case")
	check_eq(textures.get_texture_path("unknown_tex"), "unknown_tex.bmp", "an unknown alias is treated as a file name")
	check_eq(textures.get_texture_path(""), "", "no alias means no texture")


func test_model_list() -> void:
	var goblin := models().get_model_by_name("goblin")
	check(goblin != null and goblin == models().get_model_by_name("GOBLIN") and goblin == models().models_by_id[goblin.id],
		"models are found by name, whatever the case, and by id")
	check(goblin.is_md2() and goblin.scale == 2.0 and goblin.texture_alias == "goblin" and goblin.monster_weapon == "GOBLINAXE"
		and goblin.filepath == "Assets/goblin.md2", "a monster's file, scale, skin and weapon are read")
	check(models().get_model_by_name("pillar").is_3ds() and models().get_model_by_name("") == null, "3DS props are recognised; no name finds nothing")


func test_objects_file() -> void:
	var objects := Parsers.ObjectsDatParser.new()
	objects.parse("bin/Objects.dat")
	var names := {}
	for def: Parsers.ObjectDef in objects.objects.values():
		var triangles := 0
		for poly: Parsers.ObjectPoly in def.polys:
			triangles += poly.verts.size() / 15
		names[def.name] = triangles
	check_none(DungeonGenerator.OBJECT_ORDER.filter(func(name: String) -> bool: return names.get(name, 0) == 0),
		"every piece the generator places has geometry")
	check_eq(names["CORRIDOR01"], 96, "quads and triangles are both read")
