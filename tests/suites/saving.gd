# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Saving, resuming and moving between dungeons. The runner points user:// at a scratch folder.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


# A small room with one of everything a run can change.
const ROOM := """OBJECT startpos
CO_ORDINATES 0 0 0
ROT_ANGLE 90
OBJECT CORRIDOR01
CO_ORDINATES 0 0 0
ROT_ANGLE 0
OBJECT door55
CO_ORDINATES 280 75 0
ROT_ANGLE 90
OBJECT !monster1
CO_ORDINATES 100 50 50
ROT_ANGLE 0 GOBLIN goblin 1 0
OBJECT !monster1
CO_ORDINATES -100 50 50
ROT_ANGLE 0 KNIGHT knight 2 0
OBJECT !monster1
CO_ORDINATES 200 10 0
ROT_ANGLE 0 cdoorclosedchest 0 3 0
OBJECT !monster1
CO_ORDINATES 0 60 -60
ROT_ANGLE 0 COIN -1 4 0
OBJECT !monster1
CO_ORDINATES 60 60 -60
ROT_ANGLE 0 GOBLET -1 5 0
"""


func _start(map_text: String) -> Fakes.DungeonGame:
	var game := Fakes.dungeon_game(root)
	game.storage_set(Game.MAP_KEY, map_text)
	game.load_game_world(map_text)
	return game


# What launching the game again does with whatever is in the save file.
func _relaunch() -> Fakes.DungeonGame:
	var game := Fakes.dungeon_game(root)
	game.world_ready = false
	game.game_started = false
	var saved = game.storage_get(Game.SAVE_KEY)
	game.set_dungeon_depth(int(saved.get("depth", 1)))
	game.load_game_world()
	game._restore_saved_run(saved)
	game.world_ready = true
	return game


func test_resuming_restores_the_hero_and_the_dungeon() -> void:
	var game := _start(ROOM)
	check(game.monsters.size() == 2 and game.doors.size() == 1 and game.chests.size() == 1 and game.active_pickups.size() == 2,
		"the room is complete")
	game.set_dungeon_depth(3)
	game.player_stats = {"health": 42.0, "maxHealth": 120, "level": 3, "xp": 77, "nextXp": 911, "kills": 9}
	game.unlocked_weapons.append("ICESWORD")
	game.current_gun_index = Game.PLAYER_GUNS.find("ICESWORD")
	game.spell_counts.LIGHTNING = 0
	game.camera.position = Vector3(12, 128, 34)
	game.camera.rotation = Vector3(0.2, 1.5, 0)
	game.monsters[0].take_damage(1000.0)
	game.monsters[1].take_damage(5.0)
	var knight_health: float = game.monsters[1].health
	game._start_opening_door(game.doors[0])
	game.open_chest(game.chests[0])
	for i in range(game.active_pickups.size() - 1, -1, -1):
		if game.active_pickups[i].name == "COIN" and game.active_pickups[i].level_index >= 0:
			game._remove_pickup(i)
	var loot := game.active_pickups.map(func(pk: Dictionary) -> String: return pk.name)
	loot.sort()
	var hero := game.player_stats.duplicate()
	game.save_current_run()
	game.free()

	var resumed := _relaunch()
	check(resumed.dungeon_depth == 3 and resumed.current_map_text == ROOM, "the same dungeon loads at the same depth")
	var changed := hero.keys().filter(func(key: String) -> bool: return not is_equal_approx(resumed.player_stats[key], hero[key]))
	check_none(changed, "health, level, experience and kills are restored")
	check(resumed.ui._level_text.text == "LVL 3" and resumed.ui._hp_text.text == "42 / 120", "the HUD shows the restored hero")
	check(resumed.current_gun_name() == "ICESWORD" and "ICESWORD" in resumed.unlocked_weapons and resumed.spell_counts.LIGHTNING == 0,
		"weapons, the held weapon and spell charges are restored")
	check(resumed.camera.position.is_equal_approx(Vector3(12, 128, 34)) and is_equal_approx(resumed.camera.rotation.y, 1.5),
		"the hero stands where the run was saved, facing the same way")
	check(resumed.monsters[0].dead and resumed.monsters[0].bbox.is_empty(), "dead monsters stay dead")
	check(not resumed.monsters[1].dead and is_equal_approx(resumed.monsters[1].health, knight_health), "wounded monsters stay wounded")
	check(resumed.doors[0].is_open and resumed.chests[0].is_open, "open doors and looted chests stay open, even if a door was still moving")
	var restored := resumed.active_pickups.map(func(pk: Dictionary) -> String: return pk.name)
	restored.sort()
	check_eq(restored, loot, "collected items stay gone and dropped treasure is still on the floor")
	resumed.free()


func test_a_save_for_another_dungeon_keeps_the_hero_only() -> void:
	var game := _start(ROOM)
	game.player_stats.level = 4
	game.monsters[0].take_damage(1000.0)
	game.camera.position = Vector3(12, 128, 34)
	game.save_current_run()
	game.storage_set(Game.MAP_KEY, ROOM.replace("GOBLIN goblin", "WOLF wolf"))
	game.free()
	var resumed := _relaunch()
	check_eq(resumed.player_stats.level, 4, "the hero is kept")
	check(resumed.monsters.all(func(m: Monster) -> bool: return not m.dead) and resumed.camera.position == resumed.player_start_pos,
		"a different dungeon starts fresh at its entrance")
	resumed.free()


func test_damaged_saves_load_safely() -> void:
	var game := _start(ROOM)
	game.world_ready = true
	for saved: Dictionary in [
		{},
		{"playerStats": "gone", "unlockedWeapons": 3, "spellCounts": [], "currentGunIndex": "AXE", "world": 7},
		{"playerStats": {"health": -50.0, "level": "nine", "unknown": 1.0}, "unlockedWeapons": ["AXE", "AXE", "BANANA"],
			"spellCounts": {"FIREBALL": -8.0}, "currentGunIndex": 999.0},
	]:
		game._restore_saved_run(saved)
	check(game.player_stats.health == game.player_stats.maxHealth and not game.player_dead, "a hero saved dead comes back alive")
	check(game.player_stats.level is int and not game.player_stats.has("unknown"), "values of the wrong type or name are ignored")
	check_eq(game.unlocked_weapons, ["AXE"], "unknown and repeated weapons are dropped")
	check_eq(game.spell_counts.FIREBALL, 0, "negative charges become zero")
	check_eq(game.current_gun_index, Game.PLAYER_GUNS.size() - 1, "an impossible weapon index is clamped")
	game.free()


func test_nothing_is_saved_while_a_level_is_loading() -> void:
	var game := _start(ROOM)
	game.storage_set(Game.SAVE_KEY, "untouched")
	for flag in ["level_loading", "level_load_in_flight"]:
		game.set(flag, true)
		game.save_current_run()
		game.set(flag, false)
	game.world_ready = false
	game.save_current_run()
	game.world_ready = true
	game._test_level_path = "tests/levels/rotunda.map"
	game.save_current_run()
	check_eq(game.storage_get(Game.SAVE_KEY), "untouched", "a half-loaded level or a test level never overwrites the run")
	game._test_level_path = ""
	game.save_current_run(true)
	check(game.storage_get(Game.SAVE_KEY) is Dictionary, "the background autosave is on disk by the time it is read")
	game.free()


func test_descending() -> void:
	var game := _start(ROOM)
	game.set_generation_options({"numObjectsToPlace": 100, "seed": "descend"})
	game.player_stats.health = 10.0
	game.player_stats.kills = 6
	game.unlocked_weapons.append("BATTLEAXE")
	game.velocity = Vector3(0, -500, 0)
	game.launch_projectile("FIREBALL")
	game.generate_and_load_new_level(true)
	check(game.dungeon_depth == 2 and game.current_map_seed == "descend" and game.current_map_text != ROOM, "the portal leads to a new, deeper dungeon")
	check(game.player_stats.health == 100.0 and game.player_stats.kills == 6 and "BATTLEAXE" in game.unlocked_weapons,
		"the hero arrives healed, with kills and weapons")
	check(game.camera.position == game.player_start_pos and game.velocity == Vector3.ZERO and game.active_projectiles.is_empty(),
		"the hero arrives at the entrance at rest, leaving spells in flight behind")
	var saved: Dictionary = game.storage_get(Game.SAVE_KEY)
	check(saved.depth == 2 and saved.world.k == Game.hash_string(game.storage_get(Game.MAP_KEY)), "the new depth and its map are saved together")
	game.free()


func test_new_game_resets_the_hero() -> void:
	var game := _start(ROOM)
	game.set_generation_options({"numObjectsToPlace": 100, "seed": "new game"})
	game.set_dungeon_depth(7)
	game.player_stats = {"health": 1.0, "maxHealth": 300, "level": 20, "xp": 5, "nextXp": 9999, "kills": 400}
	game.unlock_all()
	game.toggle_god_mode()
	game.toggle_fly_mode(true)
	await game.new_game()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check(game.dungeon_depth == 1 and game.player_stats == {"health": 100.0, "maxHealth": 100, "level": 1, "xp": 0, "nextXp": 500, "kills": 0},
		"a new game starts a level 1 hero at depth 1")
	check(game.unlocked_weapons == Game.DEFAULT_WEAPONS and game.spell_counts.values() == [5, 5, 5, 5] and game.current_gun_name() == "AXE",
		"a new game starts with the axe and 5 of each spell")
	check(not game.is_invincible and not game.fly_mode, "cheats don't carry into a new game")
	game.free()


func test_performance_runs_never_touch_saves() -> void:
	var game := Fakes.dungeon_game(root)
	game.storage_set(Game.SAVE_KEY, "untouched")
	game.performance_options = Game.parse_performance_options(PackedStringArray(["--perf-test"]))
	game.storage_set(Game.SAVE_KEY, "overwritten")
	game.save_current_run(true)
	check(game.storage_get(Game.SAVE_KEY) == null and game._save_task == -1, "a performance run neither reads nor writes saves")
	game.performance_options.enabled = false
	check_eq(game.storage_get(Game.SAVE_KEY), "untouched", "the run on disk is unchanged")
	game.free()


func test_custom_map_file() -> void:
	check(Game.custom_map_text("tests/levels/rotunda.map").begins_with("OBJECT startpos"), "a custom map is used when its file exists")
	check_eq(Game.custom_map_text("tests/levels/missing.map"), "", "without the file, dungeons are generated")
