# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Collision: capsules against floors and walls, line of sight and the spatial indexes.
extends "res://tests/support/suite.gd"


func _box(from: Vector3, to: Vector3) -> CollisionWorld.Box:
	var box := CollisionWorld.Box.new()
	box.expand(from)
	box.expand(to)
	return box


func _resolve(world: CollisionWorld, pos: Vector3, velocity: Vector3) -> bool:
	return world.resolve_capsule_world(pos, CollisionWorld.EYE_HEIGHT, CollisionWorld.CAPSULE_RADIUS,
		CollisionWorld.CAPSULE_HEIGHT, velocity, true, null, [], false, Vector3.ZERO)


func test_boxes() -> void:
	var box := CollisionWorld.Box.new()
	check(box.is_empty(), "a new box is empty")
	box = _box(Vector3(1, 2, 3), Vector3(-1, -2, -3))
	check(box.contains_point(Vector3.ZERO) and not box.contains_point(Vector3(5, 0, 0)), "it contains what it was expanded over")
	check(box.distance_to_point(Vector3.ZERO) == 0.0 and box.distance_to_point(Vector3(3, 0, 0)) == 2.0, "distance is measured to its surface")


func test_closest_points() -> void:
	for expected: Array in [[Vector3(5, 5, 0), Vector3(5, 0, 0)], [Vector3(-3, 0, 0), Vector3.ZERO], [Vector3(20, 0, 0), Vector3(10, 0, 0)]]:
		check(CollisionWorld.closest_point_segment_point(Vector3.ZERO, Vector3(10, 0, 0), expected[0]).is_equal_approx(expected[1]),
			"on a segment, from %s" % expected[0])
	for expected: Array in [[Vector3(2, 5, 2), Vector3(2, 0, 2)], [Vector3(-5, 3, -5), Vector3.ZERO], [Vector3(5, 0, -4), Vector3(5, 0, 0)],
			[Vector3(10, 0, 10), Vector3(5, 0, 5)]]:
		check(CollisionWorld.closest_point_triangle_point(Vector3.ZERO, Vector3(10, 0, 0), Vector3(0, 0, 10), expected[0]).is_equal_approx(expected[1]),
			"on a triangle, from %s" % expected[0])


func test_capsule_stands_on_floors_and_slides_along_walls() -> void:
	var world := CollisionWorld.new()
	add_quad(world, Vector3.ZERO, Vector3(500, 0, 0), Vector3(0, 0, 500))
	add_quad(world, Vector3(400, 0, 0), Vector3(0, 0, 500), Vector3(0, 300, 0))
	world.build_grid()
	check(_resolve(world, Vector3(250, 80, 250), Vector3(0, -100, 0)), "falling onto a floor lands")
	check(absf(world.out_pos.y - CollisionWorld.EYE_HEIGHT) < 1.0 and world.out_vel.y >= 0.0, "at standing height, no longer falling")
	check(not _resolve(world, Vector3(250, 300, 250), Vector3(0, -100, 0)), "in mid-air nothing is touched")
	_resolve(world, Vector3(385, 100, 250), Vector3(200, 0, 150))
	check(absf(world.out_pos.x - (400.0 - CollisionWorld.CAPSULE_RADIUS)) < 1.0, "a wall pushes the capsule back out")
	check(is_zero_approx(world.out_vel.x) and is_equal_approx(world.out_vel.z, 150.0), "movement into the wall stops, movement along it continues")
	world.boxes.append(_box(Vector3(100, 0, 100), Vector3(140, 40, 140)))
	world.boxes_changed()
	_resolve(world, Vector3(150, 100, 120), Vector3(-100, 0, 0))
	check(world.out_pos.x >= 140.0 + CollisionWorld.CAPSULE_RADIUS - 1.0, "props push the capsule out too")


func test_sight_and_attack_paths() -> void:
	var world := CollisionWorld.new()
	add_quad(world, Vector3(1, -10, -10), Vector3(0, 0, 20), Vector3(0, 20, 0))
	world.build_grid()
	check(world.has_line_of_sight(Vector3(5, 0, 0), Vector3(100, 0, 0)), "open air is clear")
	check(not world.has_line_of_sight(Vector3(-50, 0, 0), Vector3(50, 0, 0)), "a wall blocks sight")
	check(not world.has_clear_attack_path(Vector3.ZERO, Vector3(100, 0, 0)) and not world.has_clear_attack_path(Vector3(100, 0, 0), Vector3.ZERO),
		"a thin wall right next to either end blocks an attack")
	world.boxes.append(_box(Vector3(49, -10, -10), Vector3(51, 10, 10)))
	check(not world.has_clear_attack_path(Vector3(10, 0, 0), Vector3(100, 0, 0)), "a prop blocks an attack")
	check(world.has_clear_attack_path(Vector3(10, 20, 0), Vector3(100, 20, 0)), "attacks pass over it")


func test_box_index_follows_changes() -> void:
	var world := CollisionWorld.new()
	var moving := _box(Vector3(1000, 0, 1000), Vector3(1040, 40, 1040))
	world.boxes.append(_box(Vector3.ZERO, Vector3(40, 40, 40)))
	world.boxes.append(moving)
	var near := func() -> int: return world.gather_nearby_boxes(Vector3(-10, -10, -10), Vector3(50, 50, 50)).size()
	check_eq(near.call(), 1, "only the nearby box is found")
	moving.min = Vector3(10, 0, 10)
	moving.max = Vector3(30, 30, 30)
	world.boxes_changed()
	check_eq(near.call(), 2, "a moved box is found in its new place")


class Actor:
	var position := Vector3.ZERO
	var actor_cell := CollisionWorld.ACTOR_NOT_INDEXED


func test_actor_index_follows_movement() -> void:
	var world := CollisionWorld.new()
	var actors: Array = [Actor.new(), Actor.new()]
	actors[0].position = Vector3(-200, 0, -200)
	actors[1].position = Vector3(800, 0, 800)
	world.index_actors(actors)
	check_eq(world.gather_nearby_actors(actors, -200.0, -200.0, 60.0), [actors[0]], "only the nearby actor is found, even at negative coordinates")
	actors[1].position = Vector3(-190, 0, -190)
	world.actor_moved(actors[1], actors[1].actor_cell, CollisionWorld.actor_cell(-190.0, -190.0))
	check_eq(world.gather_nearby_actors(actors, -200.0, -200.0, 60.0).size(), 2, "an actor that walks up is found")
