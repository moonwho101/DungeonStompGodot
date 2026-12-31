# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# The game data on disk: every monster, sound, texture and song the game refers to exists and loads.
extends "res://tests/support/suite.gd"

const LAST_FRAME := 197 # the end of the last death animation


func _decodes(sound: String) -> bool:
	var wav := AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path(AudioManager._rel(sound))))
	return wav != null and wav.get_length() > 0.0 and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED


func test_every_monster_has_a_model_skin_and_weapon() -> void:
	var textures := Parsers.TextureManager.new()
	textures.load_textures_dat("bin/textures.dat")
	var broken: Array = []
	for family: String in Monster.CONFIGS:
		var def := models().get_model_by_name(family)
		if def == null:
			broken.append(family + ": not in modellist.dat")
			continue
		var md2 := MD2Model.load_for_def(def)
		if md2 == null or md2.frame_count <= LAST_FRAME:
			broken.append(family + ": model doesn't load with all its animations")
		elif absf(md2.frame_aabb(0).position.y * def.scale + CollisionWorld.MONSTER_FOOT_OFFSET) > 30.0: # a few hover or sink a little by design
			broken.append("%s: feet %.0f units off the floor" % [family, md2.frame_aabb(0).position.y * def.scale + CollisionWorld.MONSTER_FOOT_OFFSET])
		if DataPaths.texture_candidates(textures.get_texture_path(def.texture_alias)).is_empty():
			broken.append("%s: no texture for %s" % [family, def.texture_alias])
		if def.monster_weapon.to_upper() != "NONE" and models().get_model_by_name(def.monster_weapon) == null:
			broken.append("%s: weapon %s isn't in modellist.dat" % [family, def.monster_weapon])
	check_none(broken, "every monster family can be drawn")


func test_every_sound_decodes() -> void:
	var sounds := {}
	for family: String in Monster.CONFIGS:
		for key in ["painSound", "deathSound", "weaponSound", "yellSound", "sound"]:
			sounds[Monster.CONFIGS[family][key]] = true
	for list: Array in [Game.SWISH_SOUNDS, Game.IMPACT_SOUNDS, Game.PLAYER_IMPACT_SOUNDS, Game.DOOR_OPEN_SOUNDS, ["spell1.wav", "spell2.wav",
			"spell3.wav", "fireball.wav", "explod1.wav", "explod2.wav", "walk.wav", "die.wav", "win.wav", "treasure.wav", "creak1.wav", "buttonselect111.wav"]]:
		for sound: String in list:
			sounds[sound] = true
	check_none(sounds.keys().filter(func(sound: String) -> bool: return not _decodes(sound)), "all %d sounds decode as one-shots" % sounds.size())


func test_music_loads() -> void:
	var audio := AudioManager.new()
	check_none(AudioManager.MUSIC_TRACKS.filter(func(track: String) -> bool:
		var music := audio._load_stream(track)
		return not music is AudioStreamMP3 or music.get_length() < 60.0), "every music track is an MP3 of at least a minute")
	audio.free()


func test_everything_the_generator_places_exists() -> void:
	var textures := Parsers.TextureManager.new()
	textures.load_textures_dat("bin/textures.dat")
	var objects := Parsers.ObjectsDatParser.new()
	objects.parse("bin/Objects.dat")
	var known := {"spiral": true}
	var missing := {}
	for def: Parsers.ObjectDef in objects.objects.values():
		known[def.name.to_lower()] = true
		if def.name in DungeonGenerator.OBJECT_ORDER:
			for poly: Parsers.ObjectPoly in def.polys:
				if DataPaths.texture_candidates(textures.get_texture_path(poly.texture)).is_empty():
					missing["%s texture %s" % [def.name, poly.texture]] = true
	var monsters := {}
	for i in 12:
		var level := Parsers.LevelMapParser.new()
		level.parse_text(DungeonGenerator.generate({"numObjectsToPlace": 400, "seed": "assets-%d" % i, "weaponProgression": i % 2 == 0, "dungeonDepth": 9}))
		for inst: Parsers.MapInstance in level.instances:
			if inst.is_start_pos or inst.is_light or inst.light != null or inst.name == "lamp_post":
				continue
			var name := inst.model_name if inst.model_name != "" else inst.name
			if Monster.CONFIGS.has(name):
				monsters[name] = true
			var def := models().get_model_by_name(name)
			if def == null:
				if not known.has(inst.name.to_lower()) and not known.has(name.to_lower()):
					missing[name] = true
			elif not (TDSModel.load_for_def(def) != null if def.is_3ds() else MD2Model.load_for_def(def) != null):
				missing[name + " (model doesn't load)"] = true
	check_none(missing.keys(), "every room, texture, prop, item, weapon and monster in generated dungeons exists")
	check_none(Monster.CONFIGS.keys().filter(func(family: String) -> bool: return not monsters.has(family)), "every monster family turns up somewhere")


# The cathedral (ROOM14) with a corridor on each exit: there is room to walk the nave, both transepts and an
# aisle arch without touching anything.
func test_cathedral_is_walkable() -> void:
	var objects := Parsers.ObjectsDatParser.new()
	objects.parse("bin/Objects.dat")
	var defs := {}
	for def: Parsers.ObjectDef in objects.objects.values():
		defs[def.name] = def
	var world := CollisionWorld.new()
	for piece: Array in [["ROOM14", Vector3.ZERO, 0.0], ["CORRIDOR01", Vector3(-1278, 0, 0), 0.0],
			["CORRIDOR01", Vector3(500, 0, 1011), 90.0], ["CORRIDOR01", Vector3(500, 0, -998), 90.0]]:
		var xf := Transform3D(Basis(Vector3.UP, -deg_to_rad(piece[2])), piece[1])
		for poly: Parsers.ObjectPoly in defs[piece[0]].polys:
			var corners: Array[Vector3] = []
			for i in range(0, poly.verts.size(), 5):
				corners.append(xf * Vector3(poly.verts[i], poly.verts[i + 1], poly.verts[i + 2]))
			for i in range(0, corners.size(), 3):
				world.add_triangle(corners[i], corners[i + 1], corners[i + 2])
	world.build_grid()
	var path: Array[Vector3] = []
	for x in range(-1000, 801, 25):
		path.append(Vector3(x, 136.34178, 0))
	for z in range(-720, 721, 25):
		path.append(Vector3(500, 136.34178, z))
	for z in range(0, 301, 25):
		path.append(Vector3(-20, 136.34178, z))
	var blocked: Array = path.filter(func(pos: Vector3) -> bool:
		return not world.resolve_capsule_world(pos, CollisionWorld.EYE_HEIGHT, CollisionWorld.CAPSULE_RADIUS, CollisionWorld.CAPSULE_HEIGHT,
				Vector3.ZERO, false, null, [], false, Vector3.ZERO) \
			or Vector2(world.out_pos.x - pos.x, world.out_pos.z - pos.z).length() > 1.0)
	check_none(blocked, "the floor holds and nothing is in the way")
