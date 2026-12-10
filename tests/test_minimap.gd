# Run with a GPU: godot --xr-mode off --path . -s res://tests/test_minimap.gd
# Exit code 0 = all pass, 1 = one or more failures.
extends SceneTree

var _failures := 0
var _passes := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  ok   ", msg)
	else:
		_failures += 1
		printerr("  FAIL ", msg)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== Minimap portal tests ===")
	var vp := SubViewport.new()
	vp.size = Vector2i(160, 160)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var map := Minimap.new()
	map.size = Vector2(vp.size)
	var portal := {"position": Vector3.ZERO}
	map.game = {
		"collision": CollisionWorld.new(), "doors": [], "chests": [], "active_pickups": [],
		"monsters": [], "active_teleporters": [portal],
	}
	vp.add_child(map)

	# Check the actual composited pixels over the player and at the tip of three rim bearings.
	# Each portal direction should produce a blue-tinted pixel (b > 0.8, g > 0.6, r < 0.4)
	# at the expected screen coordinate.
	var cases: Array = [
		[Vector3.ZERO,       Vector2i(80, 80),   "portal at player position (centre)"],
		[Vector3.FORWARD,    Vector2i(80, 7),    "portal ahead (top of compass ring)"],
		[Vector3.RIGHT,      Vector2i(152, 80),  "portal to the right (east of ring)"],
		[Vector3(-1, 0, 1),  Vector2i(29, 131),  "portal south-west (SW of ring)"],
	]
	for c: Array in cases:
		portal.position = (c[0] as Vector3) * 4000.0
		map.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		var pixel := vp.get_texture().get_image().get_pixelv(c[1])
		_check(pixel.b > 0.8 and pixel.g > 0.6 and pixel.r < 0.4,
			"%s: pixel at %s is blue (r=%.2f g=%.2f b=%.2f)" % [c[2], c[1], pixel.r, pixel.g, pixel.b])

	map.game.active_teleporters.clear()
	var chest := {"position": Vector3(600, 0, 0), "is_open": false}
	map.game.chests.append(chest)
	map.level_changed()
	map.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var pixel := vp.get_texture().get_image().get_pixel(110, 80)
	_check(pixel.r > 0.8 and pixel.g > 0.6 and pixel.b < 0.3, "indexed closed chest is drawn")
	chest.is_open = true
	var pickup := {"position": Vector3(-600, 0, 0), "state": "ACTIVE", "def": {"type": "health"}}
	map.game.active_pickups.append(pickup)
	map.pickup_added(pickup)
	map.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := vp.get_texture().get_image()
	pixel = image.get_pixel(110, 80)
	_check(pixel.r < 0.3 and pixel.g < 0.3, "opening an indexed chest removes its dot")
	pixel = image.get_pixel(50, 80)
	_check(pixel.g > 0.7 and pixel.g > pixel.r * 1.5, "runtime health pickup is drawn")
	map.pickup_removed(pickup)
	map.game.active_pickups.clear()
	map.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	pixel = vp.get_texture().get_image().get_pixel(50, 80)
	_check(pixel.g < 0.3, "removing a pickup removes its dot")

	vp.free()
	print("")
	print("=== %d passed, %d failed ===" % [_passes, _failures])
	print("MINIMAP PORTAL TESTS PASSED" if _failures == 0 else "MINIMAP FAILURES: %d" % _failures)
	quit(1 if _failures > 0 else 0)
