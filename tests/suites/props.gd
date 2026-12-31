# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Static 3DS props share draw calls; items, containers and transparent props stay separate.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


func _prop(name: String, x: float, rot: float) -> Parsers.MapInstance:
	var inst := Parsers.MapInstance.new()
	inst.model_name = name
	inst.x = x
	inst.y = 25.0
	inst.z = 100.0
	inst.rot = rot
	return inst


func test_nearby_props_share_a_batch() -> void:
	var game := Fakes.dungeon_game(root)
	var def := models().get_model_by_name("pillar")
	var tds := TDSModel.load_for_def(def)
	var batches := {}
	var placed: Array[Transform3D] = []
	for where: Array in [[100.0, 0.0], [400.0, 75.0], [1500.0, 180.0]]:
		game._place_3ds_instance(_prop("pillar", where[0], where[1]), def, "pillar", batches)
		placed.append(Transform3D(Basis(Vector3.UP, deg_to_rad(where[1])).scaled(Vector3.ONE * def.scale), Vector3(where[0], 75, 100)))
	var moved: Array = []
	for i in 3:
		var expected := tds.world_box(placed[i])
		var box: CollisionWorld.Box = game.collision.boxes[i]
		if not box.min.is_equal_approx(expected.min) or not box.max.is_equal_approx(expected.max):
			moved.append(i)
	check_none(moved, "every prop keeps its own collision box")

	game._build_static_3ds_batches(batches)
	check(game.world_root.get_child_count() == 2 and game.level_objects.size() == 2, "nearby props share a batch, a far one stays separate")
	check((game.world_root.get_child(1) as Node3D).transform.is_equal_approx(placed[2]), "a lone prop stands where the map put it")
	var batch := game.world_root.get_child(0) as Node3D
	check_eq(batch.get_child_count(), tds.template.get_child_count(), "the batch has every mesh of the model")
	for i in batch.get_child_count():
		var part := batch.get_child(i) as MultiMeshInstance3D
		var source := tds.template.get_child(i) as MeshInstance3D
		check(part.multimesh.mesh == source.mesh and part.multimesh.instance_count == 2, "the batch draws the original mesh twice")
		if DisplayServer.get_name() != "headless": # the dummy renderer can't read transforms back
			for k in 2:
				check(part.multimesh.get_instance_transform(k).is_equal_approx(placed[k] * source.transform), "batched prop %d stands where the map put it" % k)
	game._update_distance_culling(placed[1].origin + Vector3(Game.RENDER_DISTANCE, 0, 0))
	check(batch.visible, "the batch is drawn while any of its props is in range")
	game._update_distance_culling(Vector3(10000, 0, 10000))
	check(not batch.visible, "a distant batch is hidden")
	game.free()


func test_interactive_and_transparent_props_stay_separate() -> void:
	var game := Fakes.dungeon_game(root)
	var batches := {}
	for name: String in ["POTION", "cdoorclosedchest"]:
		game._place_3ds_instance(_prop(name, 0.0, 0.0), models().get_model_by_name(name), name.to_lower(), batches)
	check(batches.is_empty() and game.active_pickups.size() == 1 and game.chests.size() == 1, "items and chests are never batched")
	var def := models().get_model_by_name("pillar")
	var tds := TDSModel.load_for_def(def)
	tds.has_transparency = true
	game._place_3ds_instance(_prop("pillar", 0.0, 0.0), def, "pillar", batches)
	tds.has_transparency = false
	check(batches.is_empty() and game.world_root.get_child_count() == 3, "transparent props stay separate so they can be sorted")
	game.free()


func test_wall_torches_face_out_of_the_wall() -> void:
	var game := Fakes.dungeon_game(root)
	var def := models().get_model_by_name("torch2")
	var batches := {}
	game._place_3ds_instance(_prop("torch2", 0.0, 60.0), def, "torch2", batches)
	game._build_static_3ds_batches(batches)
	var torch := game.world_root.get_child(0) as Node3D
	check(torch.transform.basis.is_equal_approx(Basis(Vector3.UP, PI - deg_to_rad(60.0)).scaled(Vector3.ONE * def.scale)),
		"torches turn with the walls, opposite to other props")
	game.free()


func test_transparent_materials_are_recognised() -> void:
	for mode in ["opaque", "alpha", "additive"]:
		var tds := TDSModel.new()
		var mesh := TDSModel.MeshData.new()
		mesh.points = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		mesh.indices = PackedInt32Array([0, 1, 2])
		var material := TDSModel.MatInfo.new()
		material.opacity = 0.5 if mode == "alpha" else 1.0
		material.additive = mode == "additive"
		mesh.has_groups = true
		mesh.materials.append(material)
		tds._meshes.append(mesh)
		tds._build()
		check_eq(tds.has_transparency, mode != "opaque", "%s material" % mode)
		tds.template.free()
