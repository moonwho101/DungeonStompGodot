# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Checks on rendered pixels, so these need a GPU: run the tests without --headless.
extends "res://tests/support/suite.gd"


func needs_renderer() -> bool:
	return true


func test_lamp_light_falls_off_as_designed() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(64, 64)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.position = Vector3(5200, 128, 2600)
	camera.near = 1.0
	camera.far = 2000.0
	viewport.add_child(camera)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera.environment = environment
	var light := OmniLight3D.new()
	light.omni_range = Effects.LIGHT_RANGE
	light.omni_attenuation = Effects.LIGHT_DECAY
	light.light_energy = Effects.POINT_LIGHT_INTENSITY / PI
	light.light_specular = 0.0
	light.position = camera.position
	viewport.add_child(light)
	var surface := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2000, 2000)
	surface.mesh = quad
	viewport.add_child(surface)
	for kind in ["world", "phong"]:
		var material := ShaderMaterial.new()
		material.shader = Materials.get_shader(kind)
		material.set_shader_parameter("specular_color", Color.BLACK)
		surface.material_override = material
		for distance in [200.0, 400.0, 600.0, 800.0, 1050.0]:
			surface.position = camera.position + Vector3(0, 0, -distance)
			await tree.process_frame
			await RenderingServer.frame_post_draw
			var image := viewport.get_texture().get_image()
			var measured := image.get_pixel(32, 32).srgb_to_linear().r
			var cutoff := pow(maxf(1.0 - pow(distance / Effects.LIGHT_RANGE, 4.0), 0.0), 2.0)
			var expected := Effects.POINT_LIGHT_INTENSITY / PI * cutoff * pow(distance, -Effects.LIGHT_DECAY)
			check(absf(measured - expected) < maxf(0.008, expected * 0.06),
				"%s falloff at %.0f units: measured %.4f, expected %.4f" % [kind, distance, measured, expected])
	viewport.free()


func test_minimap_draws_portals_chests_and_items() -> void:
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

	# The portal marker is drawn on the player, or on the rim in the portal's direction.
	var cases: Array = [
		[Vector3.ZERO,       Vector2i(80, 80),   "portal at player position (centre)"],
		[Vector3.FORWARD,    Vector2i(80, 7),    "portal ahead (top of compass ring)"],
		[Vector3.RIGHT,      Vector2i(152, 80),  "portal to the right (east of ring)"],
		[Vector3(-1, 0, 1),  Vector2i(29, 131),  "portal south-west (SW of ring)"],
	]
	for c: Array in cases:
		portal.position = (c[0] as Vector3) * 4000.0
		map.queue_redraw()
		await tree.process_frame
		await RenderingServer.frame_post_draw
		var pixel := vp.get_texture().get_image().get_pixelv(c[1])
		check(pixel.b > 0.8 and pixel.g > 0.6 and pixel.r < 0.4,
			"%s: pixel at %s is blue (r=%.2f g=%.2f b=%.2f)" % [c[2], c[1], pixel.r, pixel.g, pixel.b])

	map.game.active_teleporters.clear()
	var chest := {"position": Vector3(600, 0, 0), "is_open": false}
	map.game.chests.append(chest)
	map.level_changed()
	map.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var pixel := vp.get_texture().get_image().get_pixel(110, 80)
	check(pixel.r > 0.8 and pixel.g > 0.6 and pixel.b < 0.3, "indexed closed chest is drawn")
	chest.is_open = true
	var pickup := {"position": Vector3(-600, 0, 0), "state": "ACTIVE", "def": {"type": "health"}}
	map.game.active_pickups.append(pickup)
	map.pickup_added(pickup)
	map.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var image := vp.get_texture().get_image()
	pixel = image.get_pixel(110, 80)
	check(pixel.r < 0.3 and pixel.g < 0.3, "opening an indexed chest removes its dot")
	pixel = image.get_pixel(50, 80)
	check(pixel.g > 0.7 and pixel.g > pixel.r * 1.5, "runtime health pickup is drawn")
	map.pickup_removed(pickup)
	map.game.active_pickups.clear()
	map.queue_redraw()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	pixel = vp.get_texture().get_image().get_pixel(50, 80)
	check(pixel.g < 0.3, "removing a pickup removes its dot")

	vp.free()
