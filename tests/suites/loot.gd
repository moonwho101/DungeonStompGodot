# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Treasure: items, scrolls, weapons, chests, doors, the loot pull and the exit portal.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


func _collect(game: Game, name: String, def: Dictionary) -> void:
	game._collect_pickup({"name": name, "def": def, "position": Vector3.ZERO})


func test_every_treasure_drop_can_be_collected() -> void:
	var game := Fakes.dungeon_game(root)
	var broken: Array = []
	for treasure: String in Game.TREASURE_DROPS:
		game.player_stats.health = 50.0
		game.player_stats.xp = 0
		var before := [game.player_stats.health, game.player_stats.xp, game.spell_counts.duplicate()]
		game.drop_treasure(game.camera.position, true, treasure)
		if game.active_pickups.size() != 1:
			broken.append(treasure + " doesn't drop")
			continue
		game._update_pickups(0.01, game.camera.position)
		if before == [game.player_stats.health, game.player_stats.xp, game.spell_counts]:
			broken.append(treasure + " does nothing")
		for i in 10:
			game._update_pickups(0.1, game.camera.position)
		if not game.active_pickups.is_empty():
			broken.append(treasure + " isn't removed")
			game.active_pickups.clear()
	check_none(broken, "every treasure drops as an item, rewards the player once and disappears")
	game.free()


func test_scrolls_add_charges_to_their_own_spell() -> void:
	var game := Fakes.dungeon_game(root)
	for scroll: Array in [["SCROLL-MAGICMISSLE-", "MAGIC MISSILE"], ["SCROLL-FIREBALL-", "FIREBALL"],
			["SCROLL-LIGHTNING-", "LIGHTNING"], ["SCROLL-HEALING-", "HEALING"]]:
		var expected := game.spell_counts.duplicate()
		expected[scroll[1]] += 5
		_collect(game, scroll[0], game.get_pickup_definition(scroll[0]))
		check_eq(game.spell_counts, expected, "%s adds 5 charges to %s only" % scroll)
	_collect(game, "SPELLBOOK", game.get_pickup_definition("SPELLBOOK"))
	check_eq(game.spell_counts.values(), [15, 15, 15, 15], "a spellbook adds 5 charges to every spell")
	game.free()


func test_weapons_unlock_equip_and_pay_for_duplicates() -> void:
	var game := Fakes.dungeon_game(root)
	var weapon := {"type": "weapon", "amount": 50}
	_collect(game, "FLAMESWORD", weapon)
	check(game.unlocked_weapons.count("FLAMESWORD") == 1 and game.current_gun_name() == "FLAMESWORD" and game.player_stats.xp == 0,
		"a new weapon is unlocked and equipped, without experience")
	game.current_gun_index = 0
	_collect(game, "FLAMESWORD", weapon)
	check(game.player_stats.xp == Game.DUPLICATE_WEAPON_XP and game.current_gun_name() == "AXE"
		and game.unlocked_weapons.count("FLAMESWORD") == 1, "a duplicate pays experience and leaves the held weapon alone")
	check_eq(game.fx.texts.back(), "DUPLICATE FLAMESWORD: +15 XP", "the message says it was a duplicate")
	game.player_stats.xp = game.player_stats.nextXp - 10
	_collect(game, "FLAMESWORD", weapon)
	check(game.player_stats.level == 2 and game.player_stats.xp == 5, "duplicate experience can level up")
	_collect(game, "SUPERFLAMESWORD", weapon)
	check_eq(game.current_gun_name(), "SUPERFLAMESWORD", "a weapon whose name contains another's unlocks itself")
	var charges := game.spell_counts.duplicate()
	_collect(game, "LIGHTNINGSWORD", weapon)
	check(game.current_gun_name() == "LIGHTNINGSWORD" and game.spell_counts == charges,
		"the Lightning Sword is a weapon, not a Lightning scroll")
	game.free()


func test_items_need_touching() -> void:
	var game := Fakes.dungeon_game(root)
	Fakes.place(game, "COIN", Vector3(200, 40, 0))
	game._update_pickups(0.01, game.camera.position)
	check(game.active_pickups.size() == 1 and game.player_stats.xp == 0, "loot across the room stays where it is")
	game._update_pickups(0.01, Vector3(200, 100, 0))
	check_eq(game.player_stats.xp, 10, "walking over loot collects it")
	game._update_pickups(0.01, Vector3(200, 100, 0))
	check_eq(game.player_stats.xp, 10, "loot pays once while it floats away")
	game.free()


func test_containers_open_once_and_drop_loot() -> void:
	for container: String in Game.OPENABLE_CONTAINERS:
		var game := Fakes.dungeon_game(root)
		Fakes.place(game, container, Vector3(0, 0, -100))
		var chest: Dictionary = game.chests[0]
		var closed: Node3D = chest.model
		check(game.open_nearby_door() and chest.is_open and chest.model != closed, "%s swaps to its open model" % container)
		check_eq(game.active_pickups.size(), 1, "%s always holds one treasure" % container)
		check(not game.open_nearby_door() and game.active_pickups.size() == 1, "%s can't be looted twice" % container)
		game.free()


func test_containers_out_of_reach_stay_closed() -> void:
	var game := Fakes.dungeon_game(root)
	Fakes.place(game, "cdoorclosedchest", Vector3(0, 0, -400))
	check(not game.open_nearby_door() and not game.chests[0].is_open, "a chest across the room can't be opened")
	game.camera.position.z = -250.0
	game.playing = false
	check(not game.open_nearby_door(), "nothing opens while paused")
	game.free()


func test_doors_block_the_way_until_opened() -> void:
	var game := Fakes.dungeon_game(root)
	game.load_game_world("OBJECT startpos\nCO_ORDINATES 0 0 150\nROT_ANGLE 0\nOBJECT door55\nCO_ORDINATES 0 10 0\nROT_ANGLE 0\n")
	check_eq(game.doors.size(), 1, "the map has one door")
	var near := Vector3(0, 80, 100)
	var far := Vector3(0, 80, -100)
	var walk_through := func() -> float: # how far the hero gets, walking at the door from z = 100
		var pos := Vector3(0, 138, 100)
		for i in 50:
			game.collision.resolve_capsule_world(pos + Vector3(0, 0, -4), CollisionWorld.EYE_HEIGHT, CollisionWorld.CAPSULE_RADIUS,
				CollisionWorld.CAPSULE_HEIGHT, Vector3.ZERO, false, null, [], false, Vector3.ZERO)
			pos = game.collision.out_pos
		return pos.z
	check(not game.collision.has_line_of_sight(near, far) and walk_through.call() > 0.0, "a closed door blocks sight and movement")
	game.camera.position = Vector3(0, 128, 150)
	check(game.open_nearby_door() and not game.open_nearby_door(), "a door opens once")
	game._update_doors(0.1)
	check(not game.doors[0].is_open and not game.collision.has_line_of_sight(near, far), "a door that has just started moving still blocks")
	for i in 10:
		game._update_doors(0.1)
	check(game.doors[0].is_open and game.collision.has_line_of_sight(near, far) and walk_through.call() < -90.0, "an open door lets both through")
	game.free()


func test_hand_pull_brings_loot_in() -> void:
	var game := Fakes.dungeon_game(root)
	Fakes.place(game, "COIN", Vector3(0, 40, -400))
	game.ui.minimap._index_entities()
	check(not game.pull_loot(game.camera.position, Vector3.RIGHT), "reaching the wrong way pulls nothing")
	check(game.pull_loot(game.camera.position, Vector3(0, -0.15, -1).normalized()), "reaching towards loot pulls it")
	for i in 20:
		game._update_pickups(1.0 / 72, game.camera.position)
	check(game.active_pickups.size() == 1 and game.active_pickups[0].position.z > -400.0 and game.player_stats.xp == 0
		and game.capture_world_state().dr.size() == 1, "loot in flight isn't collected yet and is still saved")
	for i in 200:
		game._update_pickups(1.0 / 72, game.camera.position)
	check(game.active_pickups.is_empty() and game.player_stats.xp == 10 and game.ui.minimap._pickup_cells.is_empty(),
		"pulled loot is collected once and leaves the minimap")
	game.free()


func test_hand_signs_cast_without_switching_weapons() -> void:
	var game := Fakes.dungeon_game(root)
	var ray := [Vector3(1, 2, 3), Vector3.LEFT]
	game.cast_sign_spell("FIREBALL", ray)
	check(game.launched == [["FIREBALL", ray]] and game.spell_counts.FIREBALL == 4 and game.current_gun_name() == "AXE",
		"a sign casts along the hand and keeps the weapon equipped")
	game.fx.texts.clear()
	game.cast_sign_spell("HEALING", ray)
	check(game.spell_counts.HEALING == 5 and game.fx.texts == ["HEALTH ALREADY FULL"],
		"healing isn't wasted at full health, and says why")
	game.free()


class PortalGame:
	extends Fakes.DungeonGame
	var descents := 0

	func generate_and_load_new_level(descend: bool = false, _override_options: Dictionary = {}) -> void:
		descents += int(descend)


func test_exit_portal_range_and_cooldown() -> void:
	var game := Fakes.dungeon_game(root, PortalGame.new())
	game.create_exit_teleporter(Vector3(0, 50, 0))
	for outside in [Vector3(0, -251, 0), Vector3(0, 551, 0), Vector3(76, 128, 0)]:
		game._update_teleporters(0.0, outside)
	check_eq(game.descents, 0, "the portal ignores players above, below or beside it")
	game._update_teleporters(0.0, Vector3(75, 128, 0))
	check_eq(game.descents, 1, "stepping into the portal descends")
	game._update_teleporters(1.0, Vector3(0, 128, 0))
	check_eq(game.descents, 1, "the cooldown prevents falling through several levels at once")
	for edge in [Vector3(0, 550, 0), Vector3(0, -250, 0)]:
		game.teleporter_cooldown = 0.0
		game._update_teleporters(0.0, edge)
	check_eq(game.descents, 3, "the portal reaches players at both vertical limits")
	game.free()
