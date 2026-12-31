# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Whole dungeons, generated and hand-made: they load completely and can be finished.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")
const STEP := 48.0
const CELL := 40.0


# Walks the player's capsule out from the entrance, trying places nearest the portal first.
func _can_walk_to_exit(game: Game) -> bool:
	var world := game.collision
	var goal: Vector3 = game.active_teleporters[0].position
	var queues := {} # distance to the goal -> places still to explore from
	var visited := {}
	var nearest := int(game.player_start_pos.distance_to(goal) / STEP)
	queues[nearest] = [game.player_start_pos]
	while not queues.is_empty():
		while not queues.has(nearest):
			nearest += 1
		var from: Vector3 = queues[nearest].pop_back()
		if queues[nearest].is_empty():
			queues.erase(nearest)
		if Vector2(from.x - goal.x, from.z - goal.z).length() <= 75.0 \
				and absf(from.y - CollisionWorld.EYE_HEIGHT - goal.y) <= Game.TELEPORTER_VERTICAL_DISTANCE:
			return true
		for direction in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var pos := from
			var grounded := false
			for i in 3:
				pos += direction * STEP / 3.0
				for settle in 3: # ramps drop about 10 units per 16 walked
					pos.y -= 6.0
					grounded = world.resolve_capsule_world(pos, CollisionWorld.EYE_HEIGHT, CollisionWorld.CAPSULE_RADIUS,
						CollisionWorld.CAPSULE_HEIGHT, Vector3(0, -100, 0), true, null, [], false, Vector3.ZERO)
					pos = world.out_pos
					if grounded:
						break
				if not grounded:
					break
			var cell := Vector3i((pos / CELL).round())
			if not grounded or visited.has(cell):
				continue
			visited[cell] = true
			var distance := int(pos.distance_to(goal) / STEP)
			if not queues.has(distance):
				queues[distance] = []
			queues[distance].append(pos)
			nearest = mini(nearest, distance)
	return false


func test_generated_dungeons_can_be_finished() -> void:
	var game := Fakes.dungeon_game(root)
	var stuck: Array = []
	var behind_doors := 0
	for dungeon_seed in ["a", "b", "c", "e", "f", "stomp", "00042"]:
		game.load_game_world(DungeonGenerator.generate({"numObjectsToPlace": 100, "seed": dungeon_seed}))
		if dungeon_seed == "b" and not _can_walk_to_exit(game):
			behind_doors += 1
		for door in game.doors:
			game._open_door_instantly(door)
		if game.active_teleporters.size() != 1 or not _can_walk_to_exit(game):
			stuck.append(dungeon_seed)
	check_none(stuck, "every dungeon's portal can be reached on foot from the entrance")
	check_eq(behind_doors, 1, "the walk respects closed doors")
	game.free()


func test_generated_dungeons_are_stocked() -> void:
	var game := Fakes.dungeon_game(root)
	game.load_game_world(DungeonGenerator.generate({"numObjectsToPlace": 225, "seed": "stocked"}))
	check(game.monsters.size() > 50 and game.doors.size() > 5 and game.chests.size() > 2 and game.active_pickups.size() > 20
		and game.light_count > 50, "a default dungeon has monsters, doors, chests, items and lights (%d, %d, %d, %d, %d)" %
		[game.monsters.size(), game.doors.size(), game.chests.size(), game.active_pickups.size(), game.light_count])
	var buried: Array = []
	for m: Monster in game.monsters:
		var where := m.position
		for i in 60:
			m.update(1.0 / 30, Vector3(1e6, 0, 1e6)) # nobody nearby: they only settle onto the floor
		if not m.is_grounded or m.position.distance_to(where) > 150.0:
			buried.append("%s at %s" % [m.name, where])
	check_none(buried, "every monster settles on the floor where it was placed")
	game.free()


func test_bundled_and_fixture_levels_load() -> void:
	var game := Fakes.dungeon_game(root)
	var empty: Array = []
	var maps := ["bin/level1.map"]
	for file in DirAccess.get_files_at(DataPaths.path("tests/levels")):
		if file.ends_with(".map"):
			maps.append("tests/levels/" + file)
	for path: String in maps:
		game.load_game_world(DataPaths.read_text(path))
		game.camera.position = game.player_start_pos
		for i in 60:
			game._update_player_movement(1.0 / 60, {})
		if game.collision.triangle_count() == 0 or not game.is_grounded:
			empty.append(path)
		if path.contains("_lair") and not game.monsters.any(func(m: Monster) -> bool: return path.contains(m.name.to_lower())):
			empty.append(path + " has no " + path.get_file().trim_suffix("_lair.map"))
		if path == "bin/level1.map":
			check(game.monsters.size() > 50 and game.active_teleporters.size() == 1, "the bundled dungeon has monsters and an exit")
	check_none(empty, "every map loads with solid ground under its start")
	game.free()


# A minute of the real update order with a hero wandering through the dungeon.
func test_a_minute_of_play_stays_sane() -> void:
	var game := Fakes.dungeon_game(root)
	game.load_game_world(DungeonGenerator.generate({"numObjectsToPlace": 100, "seed": "minute"}))
	game.move_forward = true
	for frame in 60 * 30:
		var dt := 1.0 / 30
		if frame % 30 == 0:
			game.camera.rotation.y = randf() * TAU
			game.open_nearby_door()
			game.cycle_weapon(1)
			game.trigger_weapon_attack()
		game._update_player_movement(dt, {})
		var pos := game.camera.position
		for m: Monster in game.monsters:
			if not m.dormant:
				m.update(dt, pos)
		game._update_player_weapon_animation(dt, true, false, false, false)
		game._update_projectiles(dt)
		game._update_pickups(dt, pos)
		game._update_doors(dt)
		game.fx.update_lighting(frame * dt, dt, pos)
		game._step_distance_culling(pos, dt)
		if game.player_dead:
			game.respawn_player()
	var lost := game.monsters.filter(func(m: Monster) -> bool: return not m.position.is_finite() or m.position.y < game.fall_recovery_y)
	check(game.camera.position.is_finite() and lost.is_empty(), "the hero and every monster are still in the dungeon")
	check(game.player_stats.health > 0.0 and game.player_stats.health <= game.player_stats.maxHealth, "health stays in range")
	check(game.active_projectiles.size() < 100, "spells don't pile up")
	game.free()
