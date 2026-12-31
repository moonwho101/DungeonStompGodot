# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# The minimap's spatial index of doors, chests, items and monsters.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


class MinimapTestActor:
	var position := Vector3.ZERO
	var actor_cell := CollisionWorld.ACTOR_NOT_INDEXED


func test_nearby_entities_are_found_across_cells() -> void:
	var map := Minimap.new()
	var near := {"position": Vector3(-1919, 0, 0), "is_open": false}
	var far := {"position": Vector3(10000, 0, 0), "is_open": false}
	var pickup := {"position": Vector3(1919, 0, 0), "state": "ACTIVE"}
	map.game = {"doors": [near, far], "chests": [near, far], "active_pickups": [pickup]}
	map._index_entities()
	check(map._nearby_entities(map._door_cells, 0, 0) == [near]
		and map._nearby_entities(map._chest_cells, 0, 0) == [near]
		and map._nearby_entities(map._pickup_cells, 0, 0) == [pickup],
		"entity cells include nearby objects across negative and positive boundaries")
	near.is_open = true
	check(map._nearby_entities(map._door_cells, 0, 0)[0].is_open,
		"indexed entities retain their changing state")
	var drop := {"position": Vector3(-10, 0, 0), "state": "ACTIVE"}
	map.pickup_added(drop)
	map.pickup_removed(pickup)
	check(map._nearby_entities(map._pickup_cells, 0, 0) == [drop],
		"pickup additions and removals update the index")
	map.level_changed()
	map.game = {"doors": [far], "chests": [], "active_pickups": []}
	map._index_entities()
	check(map._nearby_entities(map._door_cells, 0, 0).is_empty()
		and map._nearby_entities(map._pickup_cells, 0, 0).is_empty(),
		"level changes discard old entity cells")
	map.free()


func test_items_dropped_during_play_are_indexed() -> void:
	var game := Fakes.dungeon_game(root)
	var map := game.ui.minimap
	map._index_entities()
	Fakes.place(game, "COIN", Vector3.ZERO)
	check_eq(map._nearby_entities(map._pickup_cells, 0, 0).size(), 1, "a new item appears")
	game._remove_pickup(0)
	check(map._nearby_entities(map._pickup_cells, 0, 0).is_empty(), "a collected item disappears")
	game.free()


func test_moving_monsters_enter_range() -> void:
	var cw := CollisionWorld.new()
	var monster := MinimapTestActor.new()
	monster.position = Vector3(10000, 0, 0)
	var monsters: Array = [monster]
	cw.index_actors(monsters)
	check(cw.gather_nearby_actors(monsters, 0, 0, Minimap.ENTITY_CELL_SIZE).is_empty(),
		"minimap monster query excludes distant indexed actors")
	monster.position = Vector3(-1919, 0, 0)
	cw.actor_moved(monster, monster.actor_cell, CollisionWorld.actor_cell(monster.position.x, monster.position.z))
	check(cw.gather_nearby_actors(monsters, 0, 0, Minimap.ENTITY_CELL_SIZE).has(monster),
		"moving monsters enter the minimap query without rebuilding the index")
