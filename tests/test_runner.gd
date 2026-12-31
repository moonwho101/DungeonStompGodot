# Headless test suite: godot --headless --path . -s res://tests/test_runner.gd
extends SceneTree

var _failures := 0
var _passes := 0


class FakeRefreshXR:
	var rates: Array = []
	var display_refresh_rate := 72.0
	var render_target_size_multiplier := 0.85
	func get_available_display_refresh_rates() -> Array:
		return rates
	func get_render_target_size() -> Vector2:
		return Vector2(100, 100)


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  ok   ", msg)
	else:
		_failures += 1
		printerr("  FAIL ", msg)


func _init() -> void:
	_run_tests.call_deferred()


func _run_tests() -> void:
	print("=== Dungeon Stomp Godot tests ===")

	_parsers_unit_tests()
	_collision_unit_tests()
	_generator_unit_tests()
	await _generator_settings_tests()
	_current_seed_tests()
	_weapon_pickup_tests()
	_weapon_hud_tests()
	_teleporter_proximity_tests()
	_monster_config_tests()
	_asset_load_tests()
	_static_3ds_batch_tests()
	await _fall_and_attack_tests()
	await _monster_movement_tests()
	await _spell_cadence_test()
	await _monster_gesture_tests()
	await _monster_personality_tests()
	_monster_fixture_cleanup_tests()
	_effect_pool_tests()
	_performance_comparison_tests()
	_xr_graphics_option_tests()
	_spotlight_option_tests()
	_minimap_index_tests()
	await _xr_swing_tests()
	_xr_swing_open_tests()
	await _webxr_ui_transition_test()
	_webxr_input_test()
	await _xr_locomotion_tests()
	_hand_gesture_tests()
	_hand_rig_tests()
	_hand_action_map_test()
	_loot_pull_and_sign_spell_tests()
	_sky_option_test()

	TDSModel.clear_cache()
	MD2Model.clear_cache()
	Materials.clear_caches()
	HandVisual.clear_shared()

	print("")
	print("=== %d passed, %d failed ===" % [_passes, _failures])
	print("FAILED: %d" % _failures if _failures > 0 else "ALL TESTS PASSED")
	quit(1 if _failures > 0 else 0)


func _performance_comparison_tests() -> void:
	print("\n--- Performance comparisons ---")
	for args in [
		["--perf-disable=glare"], ["--perf-scale=1.0"],
		["--perf-test", "--perf-disable=all"], ["--perf-test", "--perf-scale=nan"],
		["--perf-test", "--perf-scale=0"], ["--perf-test", "--perf-scale=1.2"],
		["--perf-test", "--perf-unknown"], ["--perf-test", "--perf-scale=1.0", "--perf-scale=1.1"],
		["--perf-test", "--perf-disable=glare", "--perf-disable=lamp-lights"],
	]:
		check(Game.parse_performance_options(PackedStringArray(args)).error != "",
			"rejects invalid diagnostic arguments: %s" % str(args))
	var options := Game.parse_performance_options(PackedStringArray(["--autostart", "--perf-scale=1.1", "--perf-test"]))
	check(options.error == "" and options.enabled and is_equal_approx(options.render_scale, 1.1),
		"performance opt-in is order-independent and accepts a supported render scale")

	for disabled in ["", "lamp-lights", "dynamic-lights", "glare"]:
		var fx := Effects.new()
		fx.render_lamp_lights = disabled != "lamp-lights"
		fx.render_dynamic_lights = disabled != "dynamic-lights"
		fx.render_lamp_glares = disabled != "glare"
		root.add_child(fx)
		var src := Parsers.LightSource.new()
		src.pos = Vector3(0, 160, 0)
		src.color = Vector3(14, 7, 0)
		fx.register_lamp(src)
		fx.update_lighting(0.0, 0.1, Vector3.ZERO)
		var lamp: Effects.Lamp = fx.lamps[0]
		check(lamp.slot != null and lamp.slot.light.visible == (disabled != "lamp-lights")
			and lamp.slot.light.light_energy > 0.0,
			"%s: lamp render comparison retains selection/flicker/fade simulation" % disabled)
		check((fx._halo_mm.visible_instance_count > 0) == (disabled != "glare")
			and fx._core_mm.visible_instance_count == fx._halo_mm.visible_instance_count,
			"%s: glare submission is independent of lamp lighting" % disabled)
		var slot := fx.acquire_dynamic_light(0xff6600, 1000, 200)
		check(slot != null and slot.busy and slot.light.visible == (disabled != "dynamic-lights"),
			"%s: dynamic comparison retains pool acquisition" % disabled)
		fx.set_dynamic_intensity(slot, 500)
		fx.release_dynamic_light(slot)
		check(not slot.busy and not slot.light.visible and slot.light.light_energy == 0.0,
			"%s: dynamic pool updates and release still work" % disabled)
		fx.clear_lamps()
		fx.free()

	var game := Game.new()
	game.performance_options = Game.parse_performance_options(PackedStringArray(["--perf-test", "--perf-disable=normal-maps"]))
	game.ui = GameUI.new()
	root.add_child(game.ui)
	game.set_normal_maps_enabled(true)
	check(not game.normal_maps_enabled, "normal-map comparison survives attempts to re-enable the option")
	var key := "quest_perf_test_%d" % Time.get_ticks_usec()
	var path := Game._storage_path(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "create a temporary diagnostic storage isolation sentinel")
	if file != null:
		file.store_string("123")
		file.close()
		game.storage_set(key, 456)
		check(game.storage_get(key) == null and FileAccess.get_file_as_string(path) == "123",
			"diagnostics neither read existing storage nor overwrite it")
		check(DirAccess.remove_absolute(path) == OK, "remove diagnostic storage isolation sentinel")
	game.world_ready = true
	game.save_current_run(true)
	check(game._save_task == -1, "diagnostics never launch a background run save")
	game.ui.free()
	game.free()
	Materials.set_normal_maps_enabled(true)


func _xr_graphics_option_tests() -> void:
	print("\n--- XR graphics options ---")
	for model in ["Quest 2", "Quest Pro", "Meta Quest 2", "Meta Quest Pro", "  META QUEST 2  ", "unknown"]:
		check(is_equal_approx(Game.default_xr_resolution(model), 0.85) and Game.default_xr_msaa(model) == Viewport.MSAA_2X
			and Game.default_xr_refresh_rate(model) == 72, "%s defaults to 0.85x, 2x MSAA and 72 Hz" % model)
		check(not Game.default_xr_spotlights(model), "%s defaults spotlights and glow off" % model)
	for model in ["Quest 3", "Quest 3S", "Meta Quest 3", "Meta Quest 3S", "  META QUEST 3S  "]:
		check(is_equal_approx(Game.default_xr_resolution(model), 1.0) and Game.default_xr_msaa(model) == Viewport.MSAA_2X
			and Game.default_xr_refresh_rate(model) == 90, "%s defaults to 1.0x, 2x MSAA and 90 Hz" % model)
		check(not Game.default_xr_spotlights(model), "%s defaults spotlights and glow off" % model)
	var game := Game.new()
	check(game.selected_xr_spotlights() == Game.default_xr_spotlights(OS.get_model_name()),
		"auto selects the device's spotlights default")
	game.load_xr_graphics_options({"xrGraphicsAuto": false, "xrSpotlights": false})
	check(not game.selected_xr_spotlights(), "manual spotlights off preference loads")
	game.load_xr_graphics_options({"xrGraphicsAuto": false, "xrSpotlights": true})
	check(game.selected_xr_spotlights(), "manual spotlights preference loads")
	game.load_xr_graphics_options({"xrSpotlights": 1})
	check(game.xr_spotlights, "invalid saved spotlights preference is rejected")
	game.load_xr_graphics_options({"xrResolutionAuto": false, "xrResolutionScale": 1.15, "xrMsaa": 2, "xrRefreshRate": 80})
	check(not game.xr_graphics_auto and is_equal_approx(game.selected_xr_resolution(), 1.15)
		and game.selected_xr_msaa() == Viewport.MSAA_4X and game.selected_xr_refresh_rate() == 80,
		"manual resolution, MSAA and refresh rate are restored")
	game.load_xr_graphics_options({"xrGraphicsAuto": true, "xrResolutionAuto": false})
	check(game.xr_graphics_auto and is_equal_approx(game.selected_xr_resolution(), Game.default_xr_resolution(OS.get_model_name()))
		and game.selected_xr_msaa() == Game.default_xr_msaa(OS.get_model_name())
		and game.selected_xr_refresh_rate() == Game.default_xr_refresh_rate(OS.get_model_name())
		and is_equal_approx(game.xr_resolution_scale, 1.15) and game.xr_msaa == Viewport.MSAA_4X and game.xr_refresh_rate == 80,
		"auto selects all defaults while preserving manual settings")
	var rig := XRRig.new()
	var xr := FakeRefreshXR.new()
	rig.refresh_rate = 96.0
	xr.rates = [72.0, 90.0, 120.0]
	rig._apply_refresh_rate(xr)
	check(xr.display_refresh_rate == 90.0, "unsupported refresh selects highest supported rate below requested")
	rig.refresh_rate = 72.0
	xr.rates = [80.0, 90.0]
	rig._apply_refresh_rate(xr)
	check(xr.display_refresh_rate == 90.0, "no lower rate keeps runtime refresh")
	rig.free()
	game.load_xr_graphics_options({"xrResolutionScale": 3.0, "xrMsaa": 9, "xrRefreshRate": 73})
	check(is_equal_approx(game.xr_resolution_scale, 1.15) and game.xr_msaa == Viewport.MSAA_4X and game.xr_refresh_rate == 80,
		"invalid saved graphics values are rejected")
	game.audio = AudioManager.new()
	game.gamepad = GamepadInput.new()
	game.ui = GameUI.new()
	game.ui.game = game
	root.add_child(game.ui)
	game.performance_options.enabled = true
	game.ui.sync_options()
	check(game.ui._xr_spotlights.disabled
		and game.ui._xr_spotlights.button_pressed == Game.default_xr_spotlights(OS.get_model_name())
		and game.xr_spotlights, "auto locks the spotlights default while preserving manual choice")
	check(not game.ui._xr_scale.editable and not game.ui._xr_msaa.editable and not game.ui._xr_refresh.editable
		and is_equal_approx(game.ui._xr_scale.value, Game.default_xr_resolution(OS.get_model_name()))
		and int(game.ui._xr_msaa.value) == Game.default_xr_msaa(OS.get_model_name())
		and Game.XR_REFRESH_RATES[int(game.ui._xr_refresh.value)] == Game.default_xr_refresh_rate(OS.get_model_name()),
		"auto displays and locks all defaults")
	game.ui._xr_auto.button_pressed = false
	check(not game.ui._xr_spotlights.disabled and game.ui._xr_spotlights.button_pressed,
		"manual mode restores spotlights toggle")
	game.ui._xr_spotlights.button_pressed = false
	check(not game.xr_spotlights, "spotlights toggle saves manual off")
	game.ui._xr_spotlights.button_pressed = true
	check(game.ui._xr_scale.editable and game.ui._xr_msaa.editable and game.ui._xr_refresh.editable
		and is_equal_approx(game.ui._xr_scale.value, 1.15) and int(game.ui._xr_msaa.value) == Viewport.MSAA_4X
		and Game.XR_REFRESH_RATES[int(game.ui._xr_refresh.value)] == 80,
		"switching to manual restores and unlocks all settings")
	game.ui._xr_refresh.value = Game.XR_REFRESH_RATES.find(96)
	check(game.xr_refresh_rate == 96, "manual refresh slider updates saved setting")
	game.ui._xr_auto.button_pressed = true
	game.hand_gestures = false
	game.ui.sync_options()
	check(not game.ui._opt_show_hands.disabled and game.ui._opt_show_hands.button_pressed,
		"Always Show Hands is available, and on by default, without gestures")
	game.ui._opt_show_hands.button_pressed = false
	check(not game.always_show_hands and not game.saved_game_options().alwaysShowHands, "turning Always Show Hands off is saved")
	var saved := game.saved_game_options()
	var restored := Game.new()
	restored.load_xr_graphics_options(saved)
	check(restored.xr_spotlights and restored.selected_xr_spotlights() == Game.default_xr_spotlights(OS.get_model_name()),
		"auto and manual spotlights preference survive serialization")
	check(restored.xr_graphics_auto and is_equal_approx(restored.xr_resolution_scale, 1.15)
		and restored.xr_msaa == Viewport.MSAA_4X and restored.selected_xr_msaa() == Game.default_xr_msaa(OS.get_model_name())
		and restored.xr_refresh_rate == 96,
		"auto and retained manual settings survive an options serialization round trip")
	restored.free()
	game.ui.free()
	game.audio.free()
	game.gamepad.free()
	game.free()


func _spotlight_option_tests() -> void:
	for enabled in [false, true]:
		var fx := Effects.new()
		fx.render_spotlights = enabled
		root.add_child(fx)
		for type in ["flicker", "spotlight"]:
			var src := Parsers.LightSource.new()
			src.type = type
			src.pos = Vector3(0, 160, 0)
			src.color = Vector3(14, 7, 0)
			fx.register_lamp(src)
		fx.update_lighting(0.0, 0.1, Vector3.ZERO)
		var point: Effects.Lamp = fx.lamps[0]
		var spot: Effects.Lamp = fx.lamps[1]
		check(point.slot != null and point.slot.light.visible, "spotlights option preserves point lights")
		check((spot.slot != null) == enabled, "spotlights option controls spotlight selection")
		check(fx._halo_mm.visible_instance_count == (2 if enabled else 1)
			and fx._core_mm.visible_instance_count == fx._halo_mm.visible_instance_count,
			"spotlights option controls both spotlight glow batches")
		var dynamic := fx.acquire_dynamic_light(0xffffff, 1000, 200)
		check(dynamic != null and dynamic.light.visible, "spotlights option preserves dynamic lights")
		fx.free()


func _sky_option_test() -> void:
	print("\n--- Sky option ---")
	var game := Game.new()
	game.environment = Environment.new()
	game.environment.background_mode = Environment.BG_COLOR
	check(game.sky_enabled, "sky is on by default")
	game.set_sky_enabled(game.sky_enabled)
	check(game.environment.background_mode == Environment.BG_SKY and game.environment.sky != null,
		"turning the sky on shows the SpaceSky backdrop")
	game.set_sky_enabled(false)
	check(game.environment.background_mode == Environment.BG_COLOR and game.environment.sky == null
		and game.environment.fog_aerial_perspective == 0.0, "turning the sky off restores the flat background and fog")
	game.free()


func _weapon_hud_tests() -> void:
	print("\n--- Weapon HUD ---")
	var ui := GameUI.new()
	root.add_child(ui)
	var game := Game.new()
	game.ui = ui
	game.current_gun_index = Game.PLAYER_GUNS.find("AXE")
	game.update_player_hud()
	check(ui._gun_text.text == "AXE" and ui._gun_text.get_theme_color("font_color") == GameUI.WEAPON_READY,
		"melee weapon is shown as ready")
	game.current_gun_index = Game.PLAYER_GUNS.find("FIREBALL")
	game.spell_counts["FIREBALL"] = 1
	game.update_player_hud()
	check(ui._gun_text.text == "FIREBALL (1)" and ui._gun_text.get_theme_color("font_color") == GameUI.WEAPON_READY,
		"spell with charges is shown as ready")
	game.spell_counts["FIREBALL"] = 0
	game.update_player_hud()
	check(ui._gun_text.text == "FIREBALL (0)" and ui._gun_text.get_theme_color("font_color") == GameUI.SPELL_EMPTY,
		"depleted spell is shown as empty")
	game.current_gun_index = Game.PLAYER_GUNS.find("AXE")
	game.update_player_hud()
	check(ui._gun_text.text == "AXE" and ui._gun_text.get_theme_color("font_color") == GameUI.WEAPON_READY,
		"switching back to melee clears the empty state")
	game.current_gun_index = Game.PLAYER_GUNS.find("FIREBALL")
	game.update_player_hud()
	check(ui._gun_text.text == "FIREBALL (0)" and ui._gun_text.get_theme_color("font_color") == GameUI.SPELL_EMPTY,
		"switching back to a depleted spell restores the empty state")
	game.spell_counts["FIREBALL"] = 5
	game.update_player_hud()
	check(ui._gun_text.text == "FIREBALL (5)" and ui._gun_text.get_theme_color("font_color") == GameUI.WEAPON_READY,
		"replenished spell is shown as ready again")
	game.free()
	ui.free()


# ---------------------------------------------------------------------------
# Pure unit tests (no game data files required)
# ---------------------------------------------------------------------------

func _parsers_unit_tests() -> void:
	print("\n--- Parsers unit tests ---")

	# _split_ws: splits on any run of whitespace, skips empties
	var parts := Parsers._split_ws("  hello   world\t  foo  ")
	check(parts.size() == 3 and parts[0] == "hello" and parts[1] == "world" and parts[2] == "foo",
		"_split_ws trims and splits on mixed whitespace")
	check(Parsers._split_ws("").is_empty(), "_split_ws returns empty on blank string")
	check(Parsers._split_ws("single").size() == 1, "_split_ws handles a single token")

	# LevelMapParser.parse_text: basic inline parsing
	var lp := Parsers.LevelMapParser.new()
	var text := (
		"OBJECT startpos\n"
		+ "CO_ORDINATES 100.0 0.0 200.0\n"
		+ "ROT_ANGLE 90\n"
		+ "OBJECT CORRIDOR01\n"
		+ "CO_ORDINATES 500.0 0.0 300.0\n"
		+ "ROT_ANGLE 45 CORRIDOR01 wall1 2 0\n"
	)
	lp.parse_text(text)
	check(lp.instances.size() == 2, "parse_text: two OBJECT entries")
	check(lp.instances[0].is_start_pos, "parse_text: first entry is startpos")
	check(is_equal_approx(lp.start_pos.x, 100.0) and is_equal_approx(lp.start_pos.z, 200.0),
		"parse_text: start_pos.x/z from CO_ORDINATES (%s)" % lp.start_pos)
	check(is_equal_approx(lp.start_pos.y, 128.0),
		"parse_text: start_pos.y = CO_ORDINATES.y + 28 + 100 (%.2f)" % lp.start_pos.y)
	check(is_equal_approx(lp.start_rot, 90.0), "parse_text: start_rot from ROT_ANGLE")
	check(lp.instances[1].model_name == "CORRIDOR01", "parse_text: model_name from ROT_ANGLE")
	check(lp.instances[1].monster_id == 2, "parse_text: monster_id from ROT_ANGLE field")

	# parse_text: comments and blank lines are ignored
	var lp2 := Parsers.LevelMapParser.new()
	lp2.parse_text("// this is a comment\n\nOBJECT foo\nCO_ORDINATES 1 2 3\n")
	check(lp2.instances.size() == 1, "parse_text: comments and blank lines skipped")

	# LevelMapParser: LIGHT_SOURCE parsing
	var lp3 := Parsers.LevelMapParser.new()
	lp3.parse_text(
		"OBJECT lightspot\n"
		+ "CO_ORDINATES 0 0 0\n"
		+ "LIGHT_SOURCE spotlight POS 10 20 30 DIR 0 -1 0 COLOUR 1.5 0.5 0.0\n"
	)
	check(lp3.lights.size() == 1, "parse_text: LIGHT_SOURCE appended to lights")
	var ls: Parsers.LightSource = lp3.lights[0]
	check(ls.type == "spotlight", "parse_text: LIGHT_SOURCE type=spotlight")
	check(is_equal_approx(ls.pos.x, 10.0) and is_equal_approx(ls.pos.z, 30.0),
		"parse_text: LIGHT_SOURCE POS parsed")
	check(is_equal_approx(ls.color.x, 1.5), "parse_text: LIGHT_SOURCE COLOUR.x > 1 (HDR) accepted")

	# TextureManager: get_texture_path fallback
	var tm := Parsers.TextureManager.new()
	check(tm.get_texture_path("") == "", "TextureManager: empty alias → empty path")
	check(tm.get_texture_path("unknown_tex") == "unknown_tex.bmp",
		"TextureManager: unknown alias returns name + .bmp")


func _collision_unit_tests() -> void:
	print("\n--- CollisionWorld unit tests ---")

	# Box helpers
	var box := CollisionWorld.Box.new()
	check(box.is_empty(), "Box starts empty")
	box.expand(Vector3(1, 2, 3))
	check(not box.is_empty(), "Box non-empty after first expand")
	box.expand(Vector3(-1, -2, -3))
	check(box.contains_point(Vector3.ZERO), "Box contains origin after expanding to both sides")
	check(not box.contains_point(Vector3(5, 0, 0)), "Box excludes point outside")
	check(is_zero_approx(box.distance_to_point(Vector3.ZERO)), "Box distance to interior point is 0")
	check(box.distance_to_point(Vector3(3, 0, 0)) > 0.0, "Box distance to exterior point > 0")

	# closest_point_segment_point
	var cp := CollisionWorld.closest_point_segment_point(
		Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(5, 5, 0))
	check(cp.is_equal_approx(Vector3(5, 0, 0)), "closest_point_segment_point: perp from midpoint")
	var cp2 := CollisionWorld.closest_point_segment_point(
		Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(-3, 0, 0))
	check(cp2.is_equal_approx(Vector3(0, 0, 0)), "closest_point_segment_point: clamps to start")
	var cp3 := CollisionWorld.closest_point_segment_point(
		Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(20, 0, 0))
	check(cp3.is_equal_approx(Vector3(10, 0, 0)), "closest_point_segment_point: clamps to end")

	# closest_point_triangle_point
	var t0 := Vector3(0, 0, 0)
	var t1 := Vector3(10, 0, 0)
	var t2 := Vector3(0, 0, 10)
	var cpt := CollisionWorld.closest_point_triangle_point(t0, t1, t2, Vector3(2, 5, 2))
	check(is_zero_approx(cpt.y) and cpt.x >= 0.0 and cpt.z >= 0.0,
		"closest_point_triangle_point: projects onto triangle plane")
	# Point above a vertex → returns that vertex
	var cpt2 := CollisionWorld.closest_point_triangle_point(t0, t1, t2, Vector3(-5, 0, -5))
	check(cpt2.is_equal_approx(t0), "closest_point_triangle_point: outside corner → vertex")

	# A simple flat floor: two triangles at y=0
	var cw := CollisionWorld.new()
	cw.add_triangle(Vector3(0, 0, 0), Vector3(0, 0, 500), Vector3(500, 0, 500))
	cw.add_triangle(Vector3(0, 0, 0), Vector3(500, 0, 500), Vector3(500, 0, 0))
	check(cw.triangle_count() == 2, "add_triangle / triangle_count")
	cw.build_grid()

	# Capsule lands on floor
	var grounded := cw.resolve_capsule_world(
		Vector3(250, 80, 250), CollisionWorld.EYE_HEIGHT, CollisionWorld.CAPSULE_RADIUS,
		CollisionWorld.CAPSULE_HEIGHT, Vector3(0, -100, 0), true, null, [], false, Vector3.ZERO)
	check(grounded, "capsule lands on floor → grounded=true")
	check(absf(cw.out_pos.y - 100.0) < 1.0,
		"capsule rests at eye-height above floor (y=%.2f)" % cw.out_pos.y)
	check(cw.out_vel.y >= 0.0, "downward velocity removed on landing")

	# Line-of-sight
	check(cw.has_line_of_sight(Vector3(100, 100, 100), Vector3(400, 100, 400)),
		"line of sight in open air")
	check(not cw.has_line_of_sight(Vector3(250, 50, 250), Vector3(250, -50, 250)),
		"floor blocks line of sight through it")

	var attack_world := CollisionWorld.new()
	attack_world.add_triangle(Vector3(1, -10, -10), Vector3(1, 10, -10), Vector3(1, 10, 10))
	attack_world.add_triangle(Vector3(1, -10, -10), Vector3(1, 10, 10), Vector3(1, -10, 10))
	attack_world.build_grid()
	check(not attack_world.has_clear_attack_path(Vector3.ZERO, Vector3(100, 0, 0))
		and not attack_world.has_clear_attack_path(Vector3(100, 0, 0), Vector3.ZERO),
		"attack path detects a thin wall near either endpoint")
	var attack_box := CollisionWorld.Box.new()
	attack_box.expand(Vector3(49, -10, -10))
	attack_box.expand(Vector3(51, 10, 10))
	attack_world.boxes.append(attack_box)
	check(not attack_world.has_clear_attack_path(Vector3(10, 0, 0), Vector3(100, 0, 0)),
		"attack path detects solid model boxes")
	check(attack_world.has_clear_attack_path(Vector3(10, 20, 0), Vector3(100, 20, 0)),
		"attack path remains clear above obstacles")

	# offset_triangles_y: shifts triangle verts
	var cw2 := CollisionWorld.new()
	cw2.add_triangle(Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(5, 0, 10))
	cw2.offset_triangles_y(0, 1, 50.0)
	check(is_equal_approx(cw2.ta[0].y, 50.0), "offset_triangles_y shifts vertex A")
	check(is_equal_approx(cw2.tb[0].y, 50.0), "offset_triangles_y shifts vertex B")

	# Box spatial index: lazy append and in-place mutation via boxes_changed()
	var cw3 := CollisionWorld.new()
	var b1 := CollisionWorld.Box.new()
	b1.expand(Vector3(0, 0, 0))
	b1.expand(Vector3(40, 40, 40))
	cw3.boxes.append(b1)
	var b2 := CollisionWorld.Box.new()
	b2.expand(Vector3(1000, 0, 1000))
	b2.expand(Vector3(1040, 40, 1040))
	cw3.boxes.append(b2)
	check(cw3.gather_nearby_boxes(Vector3(-10, -10, -10), Vector3(50, 50, 50)).size() == 1,
		"box spatial index returns only overlapping box")
	b2.min = Vector3(10, 0, 10)
	b2.max = Vector3(30, 30, 30)
	cw3.boxes_changed()
	check(cw3.gather_nearby_boxes(Vector3(-10, -10, -10), Vector3(50, 50, 50)).size() == 2,
		"boxes_changed() reindexes mutated box")

	# Actor spatial index: negative coordinates and cell moves
	var cw4 := CollisionWorld.new()
	var mock_script := GDScript.new()
	mock_script.source_code = "extends RefCounted\nvar position := Vector3.ZERO\nvar actor_cell := 0\n"
	mock_script.reload()
	var ma = mock_script.new()
	ma.position = Vector3(-200, 0, -200)
	var mb = mock_script.new()
	mb.position = Vector3(800, 0, 800)
	var actors := [ma, mb]
	cw4.index_actors(actors)
	check(cw4.gather_nearby_actors(actors, -200.0, -200.0, 60.0).size() == 1,
		"actor spatial index finds only nearby actor at negative coords")
	var old_cell: int = mb.actor_cell
	var new_cell := CollisionWorld.actor_cell(-190.0, -190.0)
	mb.position = Vector3(-190, 0, -190)
	mb.actor_cell = new_cell
	cw4.actor_moved(mb, old_cell, new_cell)
	check(cw4.gather_nearby_actors(actors, -200.0, -200.0, 60.0).size() == 2,
		"actor_moved() updates actor cell index")


func _generator_unit_tests() -> void:
	print("\n--- DungeonGenerator unit tests ---")

	# imul: matches JS Math.imul semantics
	check(DungeonGenerator.imul(0xFFFFFFFF, 5) == 0xFFFFFFFB, "imul(0xFFFFFFFF, 5) == 0xFFFFFFFB")
	check(DungeonGenerator.imul(3, 7) == 21, "imul(3, 7) == 21")
	check(DungeonGenerator.imul(0, 12345) == 0, "imul(0, x) == 0")
	check(DungeonGenerator.imul(0x80000000, 2) == 0, "imul overflow wraps to 0 (u32)")

	# js_round: halves round toward +infinity (like JS Math.round)
	check(DungeonGenerator.js_round(0.5) == 1, "js_round(0.5) rounds up")
	check(DungeonGenerator.js_round(-0.5) == 0, "js_round(-0.5) rounds up (toward +inf)")
	check(DungeonGenerator.js_round(1.4) == 1, "js_round(1.4) rounds down")
	check(DungeonGenerator.js_round(1.6) == 2, "js_round(1.6) rounds up")

	# rotate: 2D rotation in 90° increments
	var r0 := DungeonGenerator.rotate(1.0, 0.0, 0)
	check(is_equal_approx(r0[0], 1.0) and is_equal_approx(r0[1], 0.0), "rotate 0°")
	var r90 := DungeonGenerator.rotate(1.0, 0.0, 90)
	check(is_equal_approx(r90[0], 0.0) and is_equal_approx(r90[1], 1.0), "rotate 90°")
	var r180 := DungeonGenerator.rotate(1.0, 0.0, 180)
	check(is_equal_approx(r180[0], -1.0) and is_equal_approx(r180[1], 0.0), "rotate 180°")
	var r270 := DungeonGenerator.rotate(1.0, 0.0, 270)
	check(is_equal_approx(r270[0], 0.0) and is_equal_approx(r270[1], -1.0), "rotate 270°")
	# Non-unit axes
	var rz := DungeonGenerator.rotate(0.0, 1.0, 90)
	check(is_equal_approx(rz[0], -1.0) and is_equal_approx(rz[1], 0.0), "rotate z-axis 90°")

	# Rng: seeded → deterministic sequences
	var rng_a := DungeonGenerator.Rng.new("hello")
	var rng_b := DungeonGenerator.Rng.new("hello")
	check(rng_a.next() == rng_b.next(), "Rng: same seed produces same first value")
	check(rng_a.next() == rng_b.next(), "Rng: same seed produces same second value")
	var unicode_rng := DungeonGenerator.Rng.new("dungeon-é-🏰")
	var unicode_matches := true
	for expected in [1842921623, 3667179514, 3647425286]:
		unicode_matches = unicode_matches and int(unicode_rng.next() * 4294967296.0) == expected
	check(unicode_matches, "Rng: Unicode seed matches JavaScript UTF-16 reference")
	check(DungeonGenerator.Rng.new(0).next() == DungeonGenerator.Rng.new("0").next(),
		"Rng: numeric zero is a deterministic seed")
	seed(314159)
	var expected_global := randf()
	seed(314159)
	DungeonGenerator.Rng.new(null).next()
	DungeonGenerator.Rng.new("").next()
	check(randf() == expected_global, "Rng: random generation does not consume global randomness")
	# Different seeds → different sequences
	var rng_c := DungeonGenerator.Rng.new("world")
	var val_a := DungeonGenerator.Rng.new("hello").next()
	var val_c := rng_c.next()
	check(val_a != val_c, "Rng: different seeds produce different values")
	# randint range
	var rng_r := DungeonGenerator.Rng.new("range_test")
	var all_in_range := true
	for _i in 100:
		var v := rng_r.randint(3, 7)
		if v < 3 or v > 7:
			all_in_range = false
			break
	check(all_in_range, "Rng.randint stays within [3, 7]")
	# uniform range
	var rng_u := DungeonGenerator.Rng.new("uniform_test")
	var all_uniform := true
	for _i in 100:
		var v := rng_u.uniform(0.0, 1.0)
		if v < 0.0 or v >= 1.0:
			all_uniform = false
			break
	check(all_uniform, "Rng.uniform stays within [0, 1)")
	# shuffle returns all original elements (no loss)
	var arr := [1, 2, 3, 4, 5]
	var rng_s := DungeonGenerator.Rng.new("shuffle_test")
	var shuffled := rng_s.shuffle(arr.duplicate())
	shuffled.sort()
	check(shuffled == arr, "Rng.shuffle is a permutation of the input")

	# get_world_bounds_full: rotated bounding box grows correctly
	var bb0 := DungeonGenerator.get_world_bounds_full("CORRIDOR01", 0.0, 0.0, 0)
	check(bb0[0] < 0 and bb0[2] > 0 and bb0[1] < 0 and bb0[3] > 0,
		"get_world_bounds_full: unrotated CORRIDOR01 spans all quadrants")
	var bb90 := DungeonGenerator.get_world_bounds_full("CORRIDOR01", 0.0, 0.0, 90)
	# After 90° the x and z extents swap
	check(absf((bb90[2] - bb90[0]) - (bb0[3] - bb0[1])) < 2.0 and
		absf((bb90[3] - bb90[1]) - (bb0[2] - bb0[0])) < 2.0,
		"get_world_bounds_full: 90° rotation swaps x/z extents")

	# generate: seeded output is deterministic and well-formed
	var a := DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed"})
	var b := DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed"})
	check(a != "" and a == b, "seeded generator is deterministic")
	check(a.begins_with("OBJECT startpos"), "generated map starts with OBJECT startpos")
	check(a.contains("spiral"), "generated map contains exit spiral")
	check(a.contains("END_FILE"), "generated map ends with END_FILE marker")

	# generate: a parsed generated map has a valid start position
	var lp := Parsers.LevelMapParser.new()
	lp.parse_text(a)
	check(lp.start_pos != Vector3.ZERO, "generated map has a non-zero start position")
	check(lp.instances.size() > 100,
		"generated map has many instances (%d)" % lp.instances.size())

	var ordered := ["FLAMESWORD", "BASTARDSWORD", "BATTLEAXE", "ICESWORD", "LIGHTNINGSWORD",
		"MORNINGSTAR", "SPIKEDFLAIL", "SPLITSWORD", "SUPERFLAMESWORD"]
	for depth in range(1, 11):
		var unlocked: Array = []
		for level in 3:
			for weapon in DungeonGenerator.weapon_types_for_level(level, depth, true):
				if weapon not in unlocked:
					unlocked.append(weapon)
		unlocked.sort()
		var expected := ordered.slice(0, mini(depth + 1, ordered.size()))
		expected.sort()
		check(unlocked == expected, "weapon progression starts with two weapons and adds one per depth (%d)" % depth)
	check(DungeonGenerator.weapon_types_for_level(2, 1, true) == ["BASTARDSWORD", "FLAMESWORD"],
		"locked deeper tiers fall back to an unlocked tier")
	check(DungeonGenerator.weapon_types_for_level(2, 3, true) == ["ICESWORD"],
		"deeper areas use the highest available quality tier")
	check(DungeonGenerator.weapon_types_for_level(2, 6, true) == ["SPIKEDFLAIL"],
		"depth 6 unlocks the spiked flail before the split sword")
	check(DungeonGenerator.weapon_types_for_level(2, 20, false) == ["SPLITSWORD", "SPIKEDFLAIL", "SUPERFLAMESWORD"],
		"disabled progression preserves the original weapon tier")
	var unchanged := DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed",
		"dungeonDepth": 8, "weaponProgression": false})
	check(a == unchanged, "disabled progression preserves seeded map output")

	for dungeon_depth in [1, 3, 6, 8]:
		var map := DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed",
			"dungeonDepth": dungeon_depth, "weaponProgression": true})
		var parsed := Parsers.LevelMapParser.new()
		parsed.parse_text(map)
		var weapon_count := 0
		var valid_weapons := true
		for inst: Parsers.MapInstance in parsed.instances:
			if inst.model_name in ordered:
				weapon_count += 1
				var level := mini(3, int(floor(maxf(0.0, 108.0 - inst.y) / 280.0)))
				var eligible := DungeonGenerator.weapon_types_for_level(level, dungeon_depth, true).duplicate()
				eligible.append_array(DungeonGenerator.weapon_types_for_level(mini(level + 1, 2), dungeon_depth, true))
				if inst.model_name not in eligible:
					valid_weapons = false
		check(weapon_count > 0 and valid_weapons, "generated depth %d respects unlocks and height tiers" % dungeon_depth)

	for tier in 3:
		var weapon_rng := DungeonGenerator.Rng.new("weapon-selection-%d" % tier)
		var previous: String = DungeonGenerator.WEAPON_TIERS[tier][0]
		var repeats := 0
		var upgrades := 0
		var valid_tiers := true
		for _sample in 10000:
			var weapon := DungeonGenerator.choose_progression_weapon(tier, 8, previous, weapon_rng)
			if weapon == previous:
				repeats += 1
			if tier < 2 and weapon in DungeonGenerator.WEAPON_TIERS[tier + 1]:
				upgrades += 1
			elif weapon not in DungeonGenerator.WEAPON_TIERS[tier]:
				valid_tiers = false
		check(valid_tiers and (upgrades > 850 and upgrades < 1150 if tier < 2 else upgrades == 0),
			"tier %d upgrades exactly one tier about 10%% of the time (top tier stays put)" % (tier + 1))
		var expected_repeats := 2000 if tier == 2 else 1800
		check(absi(repeats - expected_repeats) < 200,
			"tier %d halves the previous weapon's weight without excluding it" % (tier + 1))
	var fallback_rng := DungeonGenerator.Rng.new("weapon-fallback")
	var fallback_valid := true
	for _sample in 100:
		if DungeonGenerator.choose_progression_weapon(1, 3, "ICESWORD", fallback_rng) != "ICESWORD":
			fallback_valid = false
	check(fallback_valid, "excitement cannot bypass locks and single-candidate pools may repeat")

	var drop_totals := {1: 0, 3: 0, 8: 0}
	for depth: int in drop_totals:
		for seed_index in 40:
			var parsed := Parsers.LevelMapParser.new()
			parsed.parse_text(DungeonGenerator.generate({"numObjectsToPlace": 150,
				"seed": "weapon-rate-%d" % seed_index, "dungeonDepth": depth, "weaponProgression": true}))
			for inst: Parsers.MapInstance in parsed.instances:
				if inst.model_name in ordered:
					drop_totals[depth] += 1
	var depth_one_ratio := float(drop_totals[1]) / float(drop_totals[8])
	var depth_three_ratio := float(drop_totals[3]) / float(drop_totals[8])
	check(depth_one_ratio > 0.14 and depth_one_ratio < 0.31,
		"depth 1 weapon frequency is about 2/9 of normal (%d vs %d)" % [drop_totals[1], drop_totals[8]])
	check(depth_three_ratio > 0.33 and depth_three_ratio < 0.56,
		"depth 3 weapon frequency is about 4/9 of normal (%d vs %d)" % [drop_totals[3], drop_totals[8]])
	check(DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed",
		"dungeonDepth": 8, "weaponProgression": true}) == DungeonGenerator.generate({
		"numObjectsToPlace": 150, "seed": "test-seed", "dungeonDepth": 9, "weaponProgression": true}),
		"progression is deterministic and plateaus at depth 8")

	var game := Game.new()
	check(not game.gen_options.weaponProgression, "weapon progression is off by default")
	game.set_generation_options({"weaponProgression": true})
	game.set_generation_options({"seed": "saved"})
	check(game.gen_options.weaponProgression, "weapon progression survives partial option updates")
	game.set_generation_options({"weaponProgression": false})
	check(not game.gen_options.weaponProgression, "weapon progression can be switched off")
	game.free()


class GeneratorSettingsTestGame:
	extends Game
	var saved_options: Dictionary = {}

	func storage_set(key: String, value: Variant) -> void:
		if key == GEN_OPTS_KEY:
			saved_options = value.duplicate()


class GeneratorSettingsTestUI:
	extends GameUI

	func _click_sound() -> void:
		pass


func _generator_settings_tests() -> void:
	print("\n--- Generator settings ---")
	var game := GeneratorSettingsTestGame.new()
	var ui := GeneratorSettingsTestUI.new()
	ui.game = game
	root.add_child(ui)
	ui._on_open_generator()
	await process_frame
	await process_frame
	var seed_font := ui._gen_seed.get_theme_font("font")
	var seed_font_size := ui._gen_seed.get_theme_font_size("font_size")
	var seed_style := ui._gen_seed.get_theme_stylebox("normal")
	var seed_text_width := ui._gen_seed.size.x - seed_style.get_margin(SIDE_LEFT) - seed_style.get_margin(SIDE_RIGHT)
	check(seed_text_width >= seed_font.get_string_size(ui._gen_seed.placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		seed_font_size).x, "generator seed field fits the entire random-generation placeholder")
	ui._gen_size.value = 150
	ui._gen_seed.text = "settings test"
	ui._gen_seed.text_changed.emit(ui._gen_seed.text)
	ui._gen_weapon_progression.button_pressed = true
	ui._on_back()
	var saved := game.saved_options.duplicate()
	check(saved == {"numObjectsToPlace": 150, "seed": "settings test", "weaponProgression": true}
		and game.gen_options == saved, "editing and backing out saves all generator settings")
	ui._on_open_generator()
	check(ui._gen_size.value == 150 and ui._gen_seed.text == "settings test"
		and ui._gen_weapon_progression.button_pressed and game.saved_options == saved,
		"reopening the generator restores settings without overwriting them")
	var restored := Game.new()
	var old_run := {"dungeonGenerationOptions": {"numObjectsToPlace": 225, "seed": "old",
		"weaponProgression": false}}
	restored.restore_generation_options(saved, old_run)
	check(restored.gen_options == saved, "saved settings take precedence over an older run")
	var legacy := Game.new()
	legacy.restore_generation_options(null, old_run)
	check(legacy.gen_options == old_run.dungeonGenerationOptions, "older runs restore settings when no preferences exist")
	if Game.custom_map_text() == "":
		var expected := saved.duplicate()
		expected["dungeonDepth"] = restored.dungeon_depth
		check(restored._new_level_map_text(restored.gen_options) == DungeonGenerator.generate(expected),
			"new levels use the restored size, seed and weapon progression")
	var generator: Control = ui._views["generator"]
	var seed_clear := generator.find_child("SeedClear", true, false) as Button
	seed_clear.pressed.emit()
	check(ui._gen_seed.text == "" and game.gen_options.seed == null and game.saved_options.seed == null,
		"generator clear button removes and saves the seed for random generation")
	seed_clear.pressed.emit()
	ui._on_back()
	ui._on_open_generator()
	check(ui._gen_seed.text == "" and game.saved_options.seed == null,
		"cleared seed remains empty after reopening the generator")
	ui._on_open_seed_keypad()
	var keypad: Control = ui._views["seed_keypad"]
	(keypad.find_child("SeedKey1", true, false) as Button).pressed.emit()
	(keypad.find_child("SeedKey0", true, false) as Button).pressed.emit()
	check(ui._gen_seed.text == "10" and ui._gen_seed_display.text == "10"
		and game.saved_options.seed == "10", "number pad enters and saves a seed")
	(keypad.find_child("SeedKeyBackspace", true, false) as Button).pressed.emit()
	check(ui._gen_seed.text == "1" and game.saved_options.seed == "1", "number pad backspace removes the last character")
	ui._on_back()
	check(ui._current_view == "generator" and ui._gen_seed.text == "1", "closing number pad returns to generator with seed")
	ui._gen_seed.text = "a".repeat(32)
	ui._on_open_seed_keypad()
	(keypad.find_child("SeedKey2", true, false) as Button).pressed.emit()
	check(ui._gen_seed.text == "a".repeat(32), "number pad respects the seed length limit")
	(keypad.find_child("SeedKeyClear", true, false) as Button).pressed.emit()
	(keypad.find_child("SeedKeyBackspace", true, false) as Button).pressed.emit()
	check(ui._gen_seed.text == "" and game.saved_options.seed == null, "number pad clears seed for random generation")
	ui._on_back()
	ui.set_current_seed("00042")
	check(ui._gen_current_seed.text == "00042" and not ui._btn_use_seed.disabled and ui._gen_seed.text == "",
		"generator shows the current dungeon's seed without choosing it")
	ui._btn_use_seed.pressed.emit()
	check(ui._gen_seed.text == "00042" and game.gen_options.seed == "00042" and game.saved_options.seed == "00042",
		"use current seed fills in and saves the exact seed")
	check(ui._gen_summary.text == "Generate builds the dungeon from seed 00042.", "generator says it will build from the chosen seed")
	ui.set_current_seed("")
	check(ui._gen_current_seed.text == "Unavailable" and ui._btn_use_seed.disabled and ui._gen_seed.text == "00042",
		"an unknown current seed can't be used and leaves the chosen seed alone")
	ui._gen_size.value = 400
	ui._gen_weapon_progression.button_pressed = true
	ui._btn_gen_reset.pressed.emit()
	check(ui._gen_size.value == 225 and ui._gen_size_val.text == "225" and ui._gen_seed.text == ""
		and not ui._gen_weapon_progression.button_pressed and game.gen_options == Game.DEFAULT_GEN_OPTIONS
		and game.saved_options == Game.DEFAULT_GEN_OPTIONS, "reset restores and saves the default generator settings")
	check(ui._gen_summary.text == "Generate builds a new random dungeon.", "generator says it will build a random dungeon without a seed")
	ui.free()
	game.free()
	restored.free()
	legacy.free()


func _current_seed_tests() -> void:
	print("\n--- Current dungeon seed ---")
	var game := Game.new()
	var options := {"numObjectsToPlace": 150, "seed": null}
	var map_text := game._generate_map_text(options)
	var random_seed := game.current_map_seed
	check(random_seed != "" and options.seed == null and game.gen_options.seed == null,
		"random generation records a seed without changing generator preferences")
	check(map_text == DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": random_seed,
		"dungeonDepth": game.dungeon_depth}), "the displayed random seed recreates the dungeon")
	var saved := {"currentMapSeed": random_seed, "world": {"k": Game.hash_string(map_text)}}
	game.set_generation_options({"seed": "future seed"})
	check(Game.saved_map_seed(saved, map_text) == random_seed,
		"saved dungeon seed is independent of later generator settings")
	check(Game.saved_map_seed(saved, map_text + "different") == ""
		and Game.saved_map_seed({"world": saved.world}, map_text) == "",
		"mismatched and older saved maps have no known seed")
	game._generate_map_text({"numObjectsToPlace": 150, "seed": "00042"})
	check(game.current_map_seed == "00042", "explicit seed retains its exact text")
	var ui := GameUI.new()
	root.add_child(ui)
	ui.set_current_seed(random_seed)
	check(ui._current_seed.text == "Seed: " + random_seed, "main menu displays the current seed")
	ui.set_current_seed("")
	check(ui._current_seed.text == "Seed: Unavailable", "main menu marks unknown seeds unavailable")
	ui.free()
	game.free()


class PickupTestGame:
	extends Game
	var mesh_updates := 0

	func update_player_hud() -> void:
		pass

	func update_weapon_mesh() -> void:
		mesh_updates += 1

	func vibrate(_duration_ms: float, _weak: float, _strong: float) -> void:
		pass


class PickupTestAudio:
	extends AudioManager
	var sounds: Array[String] = []

	func play_pickup_sound(_is_health: bool = true) -> void:
		pass

	func play_sound(filename: String, _volume: float = 1.0) -> void:
		sounds.append(filename)

	func play_world_sound(_filename: String, _origin: Vector3, _volume: float, _attack_warning := false) -> void:
		pass


class PickupTestEffects:
	extends Effects
	var texts: Array[String] = []

	func create_floating_text(text: String, _pos: Vector3, _css: String = "#38bdf8") -> void:
		texts.append(text)

	func create_pickup_particle_burst(_pos: Vector3, _color_hex: int = 0x38bdf8) -> void:
		pass


class PickupTestUI:
	extends GameUI

	func flash_screen(_kind: String, _opacity: float, _hold_ms: float) -> void:
		pass


class TeleporterTestGame:
	extends Game
	var descents := 0

	func generate_and_load_new_level(descend: bool = false, _override_options: Dictionary = {}) -> void:
		if descend:
			descents += 1


class TeleporterTestEffects:
	extends PickupTestEffects

	func emit_particle(_x: float, _y: float, _z: float, _vx: float, _vy: float, _vz: float,
			_color_hex: int, _size: float, _life: float) -> void:
		pass


func _teleporter_proximity_tests() -> void:
	print("\n--- Teleporter proximity ---")
	var game := TeleporterTestGame.new()
	game.fx = TeleporterTestEffects.new()
	game.audio = PickupTestAudio.new()
	game.ui = PickupTestUI.new()
	var beam := MeshInstance3D.new()
	var core := MeshInstance3D.new()
	beam.material_override = StandardMaterial3D.new()
	core.material_override = StandardMaterial3D.new()
	for child in [game.fx, game.audio, game.ui, beam, core]:
		game.add_child(child)
	game.active_teleporters.append({
		"position": Vector3(0, 50, 0), "timer": 0.0, "beam": beam, "core": core, "rings": []
	})
	for y in [-251.0, 551.0]:
		game._update_teleporters(0.0, Vector3(0, y, 0))
	check(game.descents == 0 and game.teleporter_cooldown <= 0.0,
		"portal does not trigger beyond its vertical range above or below")
	game._update_teleporters(0.0, Vector3(76, 128, 0))
	check(game.descents == 0, "portal does not trigger outside its horizontal radius")
	game._update_teleporters(0.0, Vector3(75, 128, 0))
	check(game.descents == 1, "portal triggers at the horizontal boundary at normal standing height")
	game._update_teleporters(0.0, Vector3(0, 128, 0))
	check(game.descents == 1, "portal cooldown still prevents repeated transitions")
	game.teleporter_cooldown = 0.0
	game._update_teleporters(0.0, Vector3(0, 550, 0))
	check(game.descents == 2, "portal triggers at the vertical boundary")
	game.teleporter_cooldown = 0.0
	game._update_teleporters(0.0, Vector3(0, 551, 0))
	check(game.descents == 2, "portal does not trigger beyond the vertical boundary")
	game._update_teleporters(0.0, Vector3(0, -250, 0))
	check(game.descents == 3, "portal triggers at the lower vertical boundary")
	game.free()


func _weapon_pickup_tests() -> void:
	print("\n--- Weapon pickup rewards ---")
	var game := PickupTestGame.new()
	var effects := PickupTestEffects.new()
	game.fx = effects
	game.audio = PickupTestAudio.new()
	game.ui = PickupTestUI.new()
	game.camera = Camera3D.new()
	for child in [game.fx, game.audio, game.ui, game.camera]:
		game.add_child(child)
	var pickup := {"name": "FLAMESWORD", "def": {"type": "weapon", "amount": 50}, "position": Vector3.ZERO}
	game._collect_pickup(pickup)
	check("FLAMESWORD" in game.unlocked_weapons and game.current_gun_name() == "FLAMESWORD"
		and game.player_stats.xp == 0 and game.mesh_updates == 1,
		"first weapon pickup unlocks and equips without duplicate XP")
	game.current_gun_index = 0
	for progression in [false, true]:
		game.gen_options.weaponProgression = progression
		var before_xp := float(game.player_stats.xp)
		game._collect_pickup(pickup)
		check(game.player_stats.xp == before_xp + 15 and game.current_gun_name() == "AXE"
			and game.mesh_updates == 1 and game.unlocked_weapons.count("FLAMESWORD") == 1,
			"duplicate awards 15 XP without switching or re-unlocking (progression: %s)" % progression)
		check(effects.texts.back() == "DUPLICATE FLAMESWORD: +15 XP",
			"duplicate message identifies weapon and XP reward")
	game.player_stats.xp = game.player_stats.nextXp - 10
	game._collect_pickup(pickup)
	check(game.player_stats.level == 2 and game.player_stats.xp == 5,
		"duplicate XP uses the normal level-up path")
	game.unlocked_weapons.append("LIGHTNINGSWORD")
	var lightning_charges: int = game.spell_counts.LIGHTNING
	var before_xp := float(game.player_stats.xp)
	game._collect_pickup({"name": "LIGHTNINGSWORD", "def": {"type": "weapon", "amount": 50}, "position": Vector3.ZERO})
	check(game.player_stats.xp == before_xp + 15 and game.spell_counts.LIGHTNING == lightning_charges,
		"duplicate Lightning Sword grants XP rather than spell charges")
	game.free()


func _monster_config_tests() -> void:
	print("\n--- Monster config unit tests ---")

	# get_config: name lookup and isolation of returned configs
	var goblin_cfg := Monster.get_config("GOBLIN")
	check(goblin_cfg.maxHealth == Monster.CONFIGS.GOBLIN.maxHealth
		and goblin_cfg.maxHealth != Monster.DEFAULT_CONFIG.maxHealth,
		"get_config applies the family override on top of defaults")
	check(Monster.get_config(" goblin ").maxHealth == goblin_cfg.maxHealth,
		"get_config ignores case and surrounding whitespace")
	check(Monster.get_config("CAVEGOBLIN3").maxHealth == goblin_cfg.maxHealth,
		"get_config falls back to a family contained in the model name")
	check(Monster.get_config("NOT_A_MONSTER") == Monster.DEFAULT_CONFIG,
		"get_config returns defaults for an unknown model")
	goblin_cfg.maxHealth = -1
	check(Monster.get_config("GOBLIN").maxHealth == Monster.CONFIGS.GOBLIN.maxHealth,
		"get_config returns an independent copy")

	# Spellcasters: canCastSpells, spells, attackRange, stopDistance, spellCooldown all set
	for m_name in ["FULIMO", "OKTA", "SORB", "SORCERER", "WRAITH", "NECROMANCER"]:
		var cfg := Monster.get_config(m_name)
		check(cfg.canCastSpells == true and cfg.spells.size() > 0
			and cfg.attackRange > 100.0 and cfg.stopDistance > 100.0
			and cfg.spellCooldown > 0.0,
			"%s spellcaster config is valid" % m_name)

	# Non-casters do not cast spells
	for m_name in ["GOBLIN", "SKELETON2", "WOLF"]:
		var cfg := Monster.get_config(m_name)
		check(cfg.canCastSpells == false, "%s is not a spellcaster" % m_name)

	# Personalities: every config with a personality key uses a valid personality id
	var valid_personalities := Monster.PERSONALITIES.keys()
	for m_name in Monster.CONFIGS:
		var cfg: Dictionary = Monster.CONFIGS[m_name]
		if cfg.has("personality"):
			check(cfg["personality"] in valid_personalities,
				"%s has a valid personality id (%s)" % [m_name, cfg["personality"]])


# ---------------------------------------------------------------------------
# Asset-load tests (read game data files from disk)
# ---------------------------------------------------------------------------

# ROOM14 with a corridor on each exit: the player capsule must stand and move freely along the nave
# out of the west door, across the transepts out of both side doors, and through an aisle arch.
func _cathedral_collision_test(objs: Parsers.ObjectsDatParser, corridor: Parsers.ObjectDef) -> void:
	var room: Parsers.ObjectDef = null
	for obj: Parsers.ObjectDef in objs.objects.values():
		if obj.name == "ROOM14":
			room = obj
			break
	check(room != null and corridor != null, "Cathedral and corridor definitions exist")
	if room == null or corridor == null:
		return
	var world := CollisionWorld.new()
	# [definition, x, z, rotation degrees], placed like the generator places them.
	for piece in [[room, 0.0, 0.0, 0.0], [corridor, -1278.0, 0.0, 0.0],
			[corridor, 500.0, 1011.0, 90.0], [corridor, 500.0, -998.0, 90.0]]:
		var definition: Parsers.ObjectDef = piece[0]
		var basis := Basis(Vector3.UP, -deg_to_rad(piece[3]))
		var offset := Vector3(piece[1], 0.0, piece[2])
		for poly: Parsers.ObjectPoly in definition.polys:
			var v := poly.verts
			for i in range(0, v.size(), 15):
				var corners: Array[Vector3] = []
				for k in 3:
					corners.append(basis * Vector3(v[i + k * 5], v[i + k * 5 + 1], v[i + k * 5 + 2]) + offset)
				world.add_triangle(corners[0], corners[1], corners[2])
	world.build_grid()
	var path: Array[Vector3] = []
	for x in range(-1000, 801, 25):
		path.append(Vector3(x, 0, 0))
	for z in range(-720, 721, 25):
		path.append(Vector3(500, 0, z))
	for z in range(0, 301, 25):
		path.append(Vector3(-20, 0, z))
	var supported := true
	var clear := true
	for p in path:
		var pos := Vector3(p.x, 136.34178, p.z)
		var grounded := world.resolve_capsule_world(pos, CollisionWorld.EYE_HEIGHT,
			CollisionWorld.CAPSULE_RADIUS, CollisionWorld.CAPSULE_HEIGHT,
			Vector3.ZERO, false, null, [], false, Vector3.ZERO)
		supported = supported and grounded
		clear = clear and absf(world.out_pos.x - pos.x) < 1.0 and absf(world.out_pos.z - pos.z) < 1.0
	check(supported, "Cathedral floor and all three thresholds support the player capsule")
	check(clear, "Cathedral nave, transepts, aisle arch and all three doors clear the player capsule")


func _asset_load_tests() -> void:
	print("\n--- Asset load tests ---")

	var tm := Parsers.TextureManager.new()
	tm.load_textures_dat("bin/textures.dat")
	check(tm.aliases.size() > 100,
		"textures.dat aliases loaded (%d)" % tm.aliases.size())
	check(tm.has_alias("wall1"), "textures.dat contains 'wall1' alias")

	var objs := Parsers.ObjectsDatParser.new()
	objs.parse("bin/Objects.dat")
	check(objs.objects.size() > 100,
		"Objects.dat definitions parsed (%d)" % objs.objects.size())
	# CORRIDOR01 is the main dungeon corridor: 96 triangles
	var corridor: Parsers.ObjectDef = null
	for id in objs.objects:
		if objs.objects[id].name.to_lower() == "corridor01":
			corridor = objs.objects[id]
			break
	var tri_count := 0
	if corridor != null:
		for p: Parsers.ObjectPoly in corridor.polys:
			tri_count += p.verts.size() / 15
	check(tri_count == 96, "CORRIDOR01 has 96 triangles (%d)" % tri_count)
	_cathedral_collision_test(objs, corridor)

	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var goblin := models.get_model_by_name("GOBLIN")
	check(goblin != null and goblin.is_md2() and goblin.monster_weapon == "GOBLINAXE",
		"modellist GOBLIN entry: md2 format, correct weapon")
	check(models.get_model_by_name("GOBLIN") == models.get_model_by_name("goblin"),
		"ModelListParser: name lookup is case-insensitive")
	check(models.get_model_by_name("") == null,
		"ModelListParser: empty name returns null")
	var slith_def := models.get_model_by_name("SLITH")
	var slith_weapon := models.get_model_by_name(slith_def.monster_weapon) if slith_def != null else null
	check(slith_def != null and slith_def.is_md2() and slith_weapon != null and slith_weapon.is_md2()
		and models.models_by_id.get(slith_weapon.id) == slith_weapon and tm.has_alias("slith_nm"),
		"modellist SLITH entry: md2 with its own weapon id and normal map")
	for key in ["painSound", "deathSound", "weaponSound", "yellSound"]:
		var wav_rel := AudioManager._rel(Monster.CONFIGS.SLITH[key])
		check(AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path(wav_rel))) != null,
			"SLITH %s decodes (%s)" % [key, wav_rel])
	var xenoid_def := models.get_model_by_name("XENOID")
	var xenoid_model := MD2Model.load_for_def(xenoid_def) if xenoid_def != null else null
	var xenoid_textures := DataPaths.texture_candidates(tm.get_texture_path("xenoid"))
	check(xenoid_def != null and xenoid_def.is_md2() and xenoid_def.monster_weapon.to_upper() == "NONE"
		and tm.has_alias("xenoid") and not xenoid_textures.is_empty() and DataPaths.load_image(xenoid_textures[0]) != null,
		"XENOID has its own loadable skin and no external weapon")
	check(xenoid_model != null and xenoid_model.frame_aabbs.size() >= 198
		and absf(xenoid_model.frame_aabb(0).position.y * xenoid_def.scale + CollisionWorld.MONSTER_FOOT_OFFSET) < 3.0,
		"XENOID model has full animations and feet near the floor")
	for key in ["painSound", "deathSound", "weaponSound", "yellSound"]:
		var wav_rel := AudioManager._rel(Monster.CONFIGS.XENOID[key])
		check(AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path(wav_rel))) != null,
			"XENOID %s decodes (%s)" % [key, wav_rel])
	var xenoid_level := Parsers.LevelMapParser.new()
	xenoid_level.parse_file("tests/levels/xenoid_lair.map")
	check(xenoid_level.instances.any(func(inst): return inst.model_name == "XENOID" and inst.light == null),
		"XENOID test level keeps monster separate from light")
	var chicken_def := models.get_model_by_name("CHICKENMAN")
	var chicken_model := MD2Model.load_for_def(chicken_def) if chicken_def != null else null
	var chicken_textures := DataPaths.texture_candidates(tm.get_texture_path("chickenman"))
	check(chicken_def != null and chicken_def.is_md2() and chicken_def.monster_weapon.to_upper() == "NONE"
		and tm.has_alias("chickenman") and not chicken_textures.is_empty() and DataPaths.load_image(chicken_textures[0]) != null,
		"CHICKENMAN has a loadable skin and no external weapon")
	check(chicken_model != null and chicken_model.frame_aabbs.size() >= 198
		and absf(chicken_model.frame_aabb(0).position.y * chicken_def.scale + CollisionWorld.MONSTER_FOOT_OFFSET) < 3.0,
		"CHICKENMAN model has full animations and feet near the floor")
	for key in ["painSound", "deathSound", "weaponSound", "yellSound"]:
		var wav_rel := AudioManager._rel(Monster.CONFIGS.CHICKENMAN[key])
		check(AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path(wav_rel))) != null,
			"CHICKENMAN %s decodes (%s)" % [key, wav_rel])
	var chicken_level := Parsers.LevelMapParser.new()
	chicken_level.parse_file("tests/levels/chickenman_lair.map")
	check(chicken_level.instances.any(func(inst): return inst.model_name == "CHICKENMAN" and inst.light == null),
		"CHICKENMAN test level keeps monster separate from light")

	var level := Parsers.LevelMapParser.new()
	level.parse_file("bin/level1.map")
	check(level.instances.size() > 1000, "level1.map instances (%d)" % level.instances.size())
	check(level.start_pos == Vector3(5200, 128, 2600), "level1.map start position")

	# bin/level99.map custom-map override
	var custom_path := DataPaths.path(Game.CUSTOM_MAP_PATH)
	var had_custom := FileAccess.file_exists(custom_path)
	if not had_custom:
		check(Game.custom_map_text() == "", "no custom map without bin/level99.map")
		var f := FileAccess.open(custom_path, FileAccess.WRITE)
		f.store_string("OBJECT startpos 1 2 3 0 0\n")
		f.close()
		check(Game.custom_map_text() == "OBJECT startpos 1 2 3 0 0\n",
			"bin/level99.map text is used when present")
		DirAccess.remove_absolute(custom_path)
	else:
		check(Game.custom_map_text() == FileAccess.get_file_as_string(custom_path),
			"bin/level99.map text is used when present")

	var md2 := MD2Model.load_for_def(goblin)
	check(md2 != null and md2.frame_count >= 198,
		"goblin.md2 loads with all frames (%d)" % (md2.frame_count if md2 else 0))
	var chest := TDSModel.load_for_def(models.get_model_by_name("cdoorclosedchest"))
	check(chest != null and chest.has_geometry, "chest .3ds loads")

	var wav := AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path("Sounds/swish8.wav")))
	check(wav != null and wav.data.size() > 0, "IMA-ADPCM wav decodes")
	for file: String in Game.DOOR_OPEN_SOUNDS:
		var slide := AudioManager.load_wav(FileAccess.get_file_as_bytes(DataPaths.path("Sounds/" + file)))
		check(slide != null and slide.get_length() > 0 and slide.loop_mode == AudioStreamWAV.LOOP_DISABLED,
			"door slide decodes for one-shot playback: " + file)
	var audio := AudioManager.new()
	for track: String in AudioManager.MUSIC_TRACKS:
		var music := audio._load_stream(track)
		check(music is AudioStreamMP3 and music.get_length() > 60.0,
			"music track loads as MP3 (>60 s): " + track)
	audio.free()


func _static_3ds_batch_tests() -> void:
	print("\n--- Static 3DS batching ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var def := models.get_model_by_name("pillar")
	var tds := TDSModel.load_for_def(def)
	check(tds != null and tds.has_geometry and not tds.has_transparency, "pillar is an opaque 3DS model")
	if tds == null or not tds.has_geometry or tds.has_transparency:
		return
	var game := Game.new()
	game.world_root = Node3D.new()
	game.add_child(game.world_root)
	var batches := {}
	var transforms: Array[Transform3D] = []
	for i in 3:
		var inst := Parsers.MapInstance.new()
		inst.model_name = "pillar"
		inst.x = [100.0, 400.0, 1500.0][i]
		inst.y = 25.0
		inst.z = 100.0
		inst.rot = [0.0, 75.0, 180.0][i]
		game._place_3ds_instance(inst, def, "pillar", batches)
		var expected := Node3D.new()
		expected.scale = Vector3.ONE * def.scale
		expected.position = Vector3(inst.x, inst.y + 50.0, inst.z)
		expected.rotation.y = deg_to_rad(inst.rot)
		transforms.append(expected.transform)
		expected.free()
	var queued: Array = batches[tds][Vector3i(0, 0, 0)]
	check(queued[0].is_equal_approx(transforms[0]) and queued[1].is_equal_approx(transforms[1]),
		"batch queue preserves placement transforms")
	check(game.collision.boxes.size() == 3, "batched placements retain individual collision boxes")
	for i in 3:
		var expected_box := tds.world_box(transforms[i])
		var box: CollisionWorld.Box = game.collision.boxes[i]
		check(box.min.is_equal_approx(expected_box.min) and box.max.is_equal_approx(expected_box.max),
			"batched placement %d preserves its collision bounds" % i)

	game._build_static_3ds_batches(batches)
	check(game.world_root.get_child_count() == 2 and game.level_objects.size() == 2,
		"nearby props share a batch while a different cell remains separate")
	var group := game.world_root.get_child(0) as Node3D
	check(group.get_child_count() == tds.template.get_child_count(), "batch retains all model meshes")
	check((game.world_root.get_child(1) as Node3D).transform.is_equal_approx(transforms[2]),
		"single placement keeps its original transform")
	for child_index in group.get_child_count():
		var part := group.get_child(child_index) as MultiMeshInstance3D
		var source := tds.template.get_child(child_index) as MeshInstance3D
		check(part != null and part.multimesh.mesh == source.mesh and part.multimesh.instance_count == 2,
			"batch shares the original mesh and has two placements")
		# The headless dummy renderer does not retain MultiMesh transform data for readback.
		if part != null and DisplayServer.get_name() != "headless":
			for i in 2:
				check(part.multimesh.get_instance_transform(i).is_equal_approx(transforms[i] * source.transform),
					"batch retains placement %d transform" % i)
	var entry: Game.LevelObject = game.level_objects[0]
	for i in 2:
		check(entry.position.distance_to(transforms[i].origin) <= entry.radius + 0.001,
			"batch culling radius includes placement %d" % i)
	game._update_distance_culling(transforms[0].origin)
	check(group.visible, "nearby batch is visible")
	game._update_distance_culling(Vector3(10000, 0, 10000))
	check(not group.visible, "distant batch is culled")

	var dynamic_batches := {}
	for name: String in ["POTION", "cdoorclosedchest"]:
		var inst := Parsers.MapInstance.new()
		inst.model_name = name
		var dynamic_def := models.get_model_by_name(name)
		game._place_3ds_instance(inst, dynamic_def, name.to_lower(), dynamic_batches)
	check(dynamic_batches.is_empty() and game.active_pickups.size() == 1 and game.chests.size() == 1,
		"pickups and openable chests remain independent")
	tds.has_transparency = true
	var transparent_inst := Parsers.MapInstance.new()
	transparent_inst.model_name = "pillar"
	var before := game.world_root.get_child_count()
	game._place_3ds_instance(transparent_inst, def, "pillar", dynamic_batches)
	tds.has_transparency = false
	check(dynamic_batches.is_empty() and game.world_root.get_child_count() == before + 1,
		"transparent props remain independent for sorting")
	var torch_def := models.get_model_by_name("torch2")
	var torch_inst := Parsers.MapInstance.new()
	torch_inst.model_name = "torch2"
	torch_inst.rot = 60.0
	game._place_3ds_instance(torch_inst, torch_def, "torch2", dynamic_batches)
	var torch := TDSModel.load_for_def(torch_def)
	var torch_model: Node3D
	if dynamic_batches.has(torch):
		var torch_xf: Transform3D = dynamic_batches[torch][Vector3i(0, 0, 0)][0]
		torch_model = Node3D.new()
		torch_model.transform = torch_xf
	else:
		torch_model = (game.world_root.get_child(game.world_root.get_child_count() - 1) as Node3D).duplicate()
	var expected_torch_basis := Basis(Vector3.UP, PI - deg_to_rad(torch_inst.rot)).scaled(Vector3.ONE * torch_def.scale)
	check(torch_model.transform.basis.is_equal_approx(expected_torch_basis),
		"wall torches retain their special rotation")
	torch_model.free()
	game.free()

	var map := Parsers.LevelMapParser.new()
	map.parse_file("bin/level1.map")
	var level_game := Game.new()
	level_game.world_root = Node3D.new()
	level_game.add_child(level_game.world_root)
	var level_batches := {}
	for inst: Parsers.MapInstance in map.instances:
		if inst.is_start_pos or inst.is_light or inst.light != null or inst.model_name.to_lower().strip_edges() == "spiral":
			continue
		var model_def := models.get_model_by_name(inst.model_name)
		if model_def != null and model_def.is_3ds():
			level_game._place_3ds_instance(inst, model_def, inst.model_name.to_lower().strip_edges(), level_batches)
	var placements := 0
	var groups := 0
	var surfaces_before := 0
	var surfaces_after := 0
	for model: TDSModel in level_batches:
		var surface_count := 0
		for child: MeshInstance3D in model.template.get_children():
			surface_count += child.mesh.get_surface_count()
		for cell: Vector3i in level_batches[model]:
			var count: int = level_batches[model][cell].size()
			placements += count
			groups += 1
			surfaces_before += count * surface_count
			surfaces_after += surface_count
	print("  bundled map: %d static 3DS placements in %d spatial groups; surface instances %d -> %d" %
		[placements, groups, surfaces_before, surfaces_after])
	check(placements > groups, "bundled map contains repeated 3DS props to batch")
	level_game._build_static_3ds_batches(level_batches)
	level_game.free()

	for mode in ["opaque", "alpha", "additive"]:
		var test_model := TDSModel.new()
		var md := TDSModel.MeshData.new()
		md.points = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		md.indices = PackedInt32Array([0, 1, 2])
		var mat := TDSModel.MatInfo.new()
		mat.opacity = 0.5 if mode == "alpha" else 1.0
		mat.additive = mode == "additive"
		md.has_groups = true
		md.materials.append(mat)
		test_model._meshes.append(md)
		test_model._build()
		check(test_model.has_transparency == (mode != "opaque"),
			"%s material is classified correctly for batching" % mode)
		test_model.template.free()


# ---------------------------------------------------------------------------
# Fall and attack tests
# ---------------------------------------------------------------------------

class QuietAudio:
	extends RefCounted

	func play_world_sound(_file: String, _position: Vector3, _volume: float, _warning := false) -> void:
		pass

	func play_sound(_file: String, _volume: float) -> void:
		pass


class QuietEffects:
	extends RefCounted
	var texts: Array[String] = []
	var particles := 0
	var last_text_position := Vector3.ZERO

	func emit_particle(_x: float, _y: float, _z: float, _vx: float, _vy: float, _vz: float,
			_color: int, _size: float, _life: float) -> void:
		particles += 1

	func create_floating_text(text: String, pos: Vector3, _css: String = "") -> void:
		texts.append(text)
		last_text_position = pos


class MonsterTestGame:
	extends RefCounted
	var dungeon_depth := 1
	var world_root := Node3D.new()
	var collision := CollisionWorld.new()
	var monsters: Array = []
	var fall_recovery_y := -1000.0
	var player_start_pos := Vector3(500, 128, 500)
	var target := Vector3(0, 100, 0)
	var audio := QuietAudio.new()
	var fx := QuietEffects.new()
	var damage := 0.0
	var shots := 0

	func player_position() -> Vector3:
		return target

	func damage_player(amount: float) -> void:
		damage += amount

	func vibrate(_ms: int, _weak: float, _strong: float) -> void:
		pass

	func launch_monster_projectile(_monster: Monster, _spell: String, _target: Vector3) -> void:
		shots += 1

	func cleanup() -> void:
		collision.clear()
		monsters.clear()
		world_root.free()


class MeleeTestGame:
	extends Game
	var hit: Monster = null

	func apply_melee_hit(target: Monster, _direction: Vector3) -> void:
		hit = target

	func vibrate(_duration_ms: float, _weak: float, _strong: float) -> void:
		pass


func _test_monster(game: MonsterTestGame, model: MD2Model, family: String) -> Monster:
	var mesh := model.create_instance("")
	game.world_root.add_child(mesh)
	return Monster.new(game, model, mesh, null, null, Monster.get_config(family), Vector3(0, 50, 0), 0.0, 1.0)


func _cleaned_monster_fixture_refs(model: MD2Model) -> Array[WeakRef]:
	var game := MonsterTestGame.new()
	var monster := _test_monster(game, model, "GOBLIN")
	game.monsters.append(monster)
	game.collision.index_actors(game.monsters)
	game.collision._gather_triangles_for(monster, Vector3.ZERO, Vector3.ONE)
	var refs: Array[WeakRef] = [weakref(game), weakref(monster), weakref(game.collision)]
	game.cleanup()
	return refs


func _monster_fixture_cleanup_tests() -> void:
	print("\n--- Monster fixture cleanup ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var model := MD2Model.load_for_def(models.get_model_by_name("GOBLIN"))
	var refs := _cleaned_monster_fixture_refs(model)
	check(refs[0].get_ref() == null and refs[1].get_ref() == null and refs[2].get_ref() == null,
		"fixture teardown releases the game, monster and collision cache")
	Monster.clear_shared()


func _fall_and_attack_tests() -> void:
	print("\n--- Fall and attack tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var goblin := models.get_model_by_name("GOBLIN")
	var model := MD2Model.load_for_def(goblin)

	# Player fall recovery
	var player := Game.new()
	player.camera = Camera3D.new()
	root.add_child(player.camera)
	player.player_start_pos = Vector3(500, 128, 500)
	player.collision.add_triangle(Vector3(0, -2000, 0), Vector3(0, -2000, 100), Vector3(100, -2000, 0))
	player._update_fall_recovery_y()
	check(player.fall_recovery_y == -3000.0,
		"fall threshold follows lowest triangle, including negative-Y maps")
	var box := CollisionWorld.Box.new()
	box.expand(Vector3(0, -2500, 0))
	box.expand(Vector3(100, -2400, 100))
	player.collision.boxes.append(box)
	player._update_fall_recovery_y()
	check(player.fall_recovery_y == -3500.0,
		"fall threshold also includes model collision boxes")
	player.camera.position = Vector3(0, player.fall_recovery_y, 0)
	check(not player._recover_player_if_fallen(), "player at threshold is not teleported")
	# NOTE: the next three _update_player_movement() calls intentionally push the player below
	# the map to exercise recovery — the "Player fell below the map" warnings are expected.
	player.camera.position.y -= 1.0
	player.velocity = Vector3(10, -2000, 20)
	player.is_grounded = true
	player.jump_requested = true
	player.player_stats.health = 37.0
	print("  [expected warning] Player fell below the map")
	player._update_player_movement(0.1, {})
	check(player.camera.position == player.player_start_pos and player.velocity == Vector3.ZERO,
		"fallen player returns to map start with velocity cleared before movement")
	check(not player.is_grounded and not player.jump_requested and player.player_stats.health == 37.0,
		"player recovery clears movement state without healing")
	for flying in [false, true]:
		player.fly_mode = flying
		player.camera.position = Vector3(0, player.fall_recovery_y + 1.0, 0)
		player.velocity = Vector3(0, -500, 0)
		print("  [expected warning] Player fell below the map")
		player._update_player_movement(0.1, {})
		check(player.camera.position == player.player_start_pos and player.velocity == Vector3.ZERO,
			"player crossing threshold recovers in the same update (fly mode %s)" % flying)
	player.collision.clear()
	player.player_start_pos = Vector3(0, 500, 0)
	player._update_fall_recovery_y()
	check(player.fall_recovery_y == -600.0, "empty collision world uses startpos feet for threshold")
	player.camera.free()
	player.free()

	# Monster fall recovery
	# NOTE: the next three update() calls intentionally push monsters below the map to test
	# the recovery logic — the "MONSTER fell below the map" warnings that follow are expected.
	var game := MonsterTestGame.new()
	var monster := _test_monster(game, model, "GOBLIN")
	monster.position.y = game.fall_recovery_y
	check(not monster._recover_if_fallen(), "monster at threshold is not teleported")
	monster.position.y -= 1.0
	monster.velocity = Vector3(10, -2000, 20)
	monster.is_grounded = true
	monster.health = 7.0
	monster.set_state(Monster.State.ATTACK)
	monster.pending_spell = "FIREBALL"
	monster.has_los = true
	print("  [expected warning] MONSTER fell below the map")
	monster.update(0.1, game.target)
	check(monster.position == game.player_start_pos and monster.velocity == Vector3.ZERO and not monster.is_grounded,
		"fallen monster recovers even if marked grounded")
	check(monster.health == 7.0 and monster.state == Monster.State.IDLE
		and monster.pending_spell == "" and not monster.has_los,
		"monster recovery preserves health and cancels stale combat state")
	check(monster.mesh.position == monster.position and monster.bbox.contains_point(monster.position)
		and monster.hp_bar.position == monster.position + Vector3(0, monster.health_bar_height, 0),
		"monster mesh, hitbox and health bar follow recovery")
	monster.position = Vector3(0, game.fall_recovery_y + 1.0, 0)
	monster.velocity.y = -500.0
	print("  [expected warning] MONSTER fell below the map")
	monster.update(0.1, game.target)
	check(monster.position == game.player_start_pos and monster.velocity == Vector3.ZERO,
		"monster crossing threshold during gravity recovers in the same update")
	monster.state = Monster.State.DEATH
	monster.dead = true
	monster.health = 0.0
	monster.position.y = game.fall_recovery_y - 1.0
	print("  [expected warning] MONSTER fell below the map")
	monster.update(0.1, game.target)
	check(monster.position == game.player_start_pos and monster.dead and monster.health == 0.0
		and monster.bbox.is_empty(), "fallen corpse is recovered without resurrection")

	# Melee attack vertical reach
	var melee := _test_monster(game, model, "GOBLIN")
	for height in [300.0, -300.0, 70.0, 0.0]:
		game.target = Vector3(0 if height == 70.0 else 80, 100 + height, 0)
		melee.set_state(Monster.State.CHASE)
		melee.update(0.0, game.target)
		check((melee.state == Monster.State.ATTACK) == (height == 0.0),
			"melee attack entry respects vertical range (height %.0f)" % height)
	for height in [65.0, -65.0, 64.0, -64.0, 0.0]:
		game.target = Vector3(0, 100 + height, 0)
		melee.set_state(Monster.State.CHASE)
		melee.set_state(Monster.State.ATTACK)
		melee.set_animation(Monster.ANIMS.ATTACK, true)
		melee.anim_timer = 0.4
		game.damage = 0.0
		melee.update(0.0, game.target)
		check((game.damage > 0.0) == (absf(height) <= Monster.MELEE_VERTICAL_REACH),
			"melee impact rechecks height after windup (height %.0f)" % height)

	# Melee needs line-of-sight
	var walled := MonsterTestGame.new()
	walled.collision.add_triangle(Vector3(50, -200, -200), Vector3(50, 400, -200), Vector3(50, 400, 200))
	walled.collision.add_triangle(Vector3(50, -200, -200), Vector3(50, 400, 200), Vector3(50, -200, 200))
	walled.collision.build_grid()
	walled.target = Vector3(100, 100, 0)
	var blocked := _test_monster(walled, model, "GOBLIN")
	blocked.set_state(Monster.State.ATTACK)
	blocked.set_animation(Monster.ANIMS.ATTACK, true)
	blocked.anim_timer = 0.4
	blocked.update(0.0, walled.target)
	check(walled.damage == 0.0, "melee impact needs line of sight to the player")

	# A caster must recheck cover at release, even while the periodic LOS cache is fresh.
	walled.target = Vector3(200, 100, 0)
	var walled_caster := _test_monster(walled, model, "SORCERER")
	walled_caster.set_state(Monster.State.ATTACK)
	walled_caster.set_animation(Monster.ANIMS.ATTACK, true)
	walled_caster.anim_timer = 0.4
	walled_caster.has_los = true
	walled_caster.los_timer = 1.0
	walled_caster.update(0.0, walled.target)
	check(walled.shots == 0 and not walled_caster.has_los,
		"caster does not release a spell through newly acquired cover")
	walled.collision.clear()
	walled_caster.set_state(Monster.State.CHASE)
	walled_caster.set_state(Monster.State.ATTACK)
	walled_caster.set_animation(Monster.ANIMS.ATTACK, true)
	walled_caster.anim_timer = 0.4
	walled_caster.has_los = false
	walled_caster.los_timer = 1.0
	walled_caster.update(0.0, walled.target)
	check(walled.shots == 1 and walled_caster.has_los,
		"caster releases a spell when cover clears during windup")
	walled.cleanup()

	# Desktop melee selects the nearest visible target, not one behind a wall.
	var fighter := MeleeTestGame.new()
	fighter.camera = Camera3D.new()
	root.add_child(fighter.camera)
	fighter.camera.position = Vector3(0, 100, 0)
	var near := _test_monster(game, model, "GOBLIN")
	var farther := _test_monster(game, model, "GOBLIN")
	near.position = Vector3(0, 50, -100)
	farther.position = Vector3(70, 50, -100)
	fighter.monsters = [near, farther]
	fighter.check_player_attack_hit()
	check(fighter.hit == near, "desktop melee hits the nearest target in an open room")
	fighter.collision.add_triangle(Vector3(-5, -200, -50), Vector3(5, 400, -50), Vector3(-5, 400, -50))
	fighter.collision.add_triangle(Vector3(-5, -200, -50), Vector3(5, -200, -50), Vector3(5, 400, -50))
	fighter.collision.build_grid()
	fighter.hit = null
	fighter.check_player_attack_hit()
	check(fighter.hit == farther, "desktop melee skips an obstructed target for a visible one")
	fighter.monsters = [near]
	fighter.hit = null
	fighter.check_player_attack_hit()
	check(fighter.hit == null, "desktop melee cannot hit through a wall")

	fighter.audio = AudioManager.new()
	fighter.trigger_weapon_attack()
	fighter.weapon_anim_timer = 0.3
	fighter.trigger_weapon_attack()
	check(fighter.is_weapon_attacking and is_equal_approx(fighter.weapon_anim_timer, 0.3),
		"repeated melee input does not restart a swing before impact")
	fighter.audio.free()
	fighter.camera.free()
	fighter.free()

	# Spell caster range check (3D distance)
	var caster := _test_monster(game, model, "SORCERER")
	for height in [651.0, -651.0, 0.0]:
		game.target = Vector3(200, 100 + height, 0)
		caster.set_state(Monster.State.CHASE)
		caster.los_timer = 0.0
		caster.update(0.0, game.target)
		check((caster.state == Monster.State.ATTACK) == (height == 0.0),
			"spell attack entry respects 3D range (height %.0f)" % height)
		caster.set_state(Monster.State.CHASE)
		caster.set_state(Monster.State.ATTACK)
		caster.set_animation(Monster.ANIMS.ATTACK, true)
		caster.anim_timer = 0.4
		game.shots = 0
		caster.update(0.0, game.target)
		check((game.shots == 1) == (height == 0.0),
			"spell release rechecks height after windup (height %.0f)" % height)
	game.cleanup()
	Monster.clear_shared()


func _monster_gesture_tests() -> void:
	print("\n--- Monster gesture tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var model := MD2Model.load_for_def(models.get_model_by_name("GOBLIN"))

	var game := MonsterTestGame.new()
	var m := _test_monster(game, model, "GOBLIN")
	var seen := {}
	seed(8123)
	m.gesture_timer = 1.0
	for i in 2000 * 30:
		m._active_animation(Monster.ANIMS.RUN, 1.0 / 30, 300.0)
		if not m.current_anim.loop:
			seen[m.current_anim.name] = true
			m.set_animation(Monster.ANIMS.RUN, true)
	check(seen.size() == 5, "all five monster gestures are reachable (%d seen)" % seen.size())
	game.collision.add_triangle(Vector3(-500, 0, -500), Vector3(0, 0, 500), Vector3(500, 0, -500))
	game.collision.build_grid()
	game.target = Vector3(0, 100, 400)
	m.set_state(Monster.State.CHASE)
	for gesture: String in Monster.GESTURES:
		m.gesture_timer = 1.0
		m.set_animation(Monster.ANIMS[gesture], true)
		var start := Vector2(m.position.x, m.position.z)
		var held := true
		for i in 45:
			if m.anim_complete:
				break
			m.update(0.05, game.target)
			held = held and Vector2(m.position.x, m.position.z).is_equal_approx(start)
		check(held and m.anim_complete, "monster stays in place for the whole " + gesture)
		m.update(0.05, game.target)
		check(m.current_anim.name == "RUN" and m.position.z > start.y,
			"pursuit resumes after " + gesture)
	m.set_animation(Monster.ANIMS.WAVE, true)
	game.target = m.position + Vector3(0, 50, 60)
	m.update(0.0, game.target)
	m.update(0.0, game.target)
	check(m.state == Monster.State.ATTACK and m.current_anim.name == "ATTACK",
		"attacking interrupts an unfinished wave")
	game.cleanup()
	Monster.clear_shared()


func _monster_personality_tests() -> void:
	print("\n--- Monster personality tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var model := MD2Model.load_for_def(models.get_model_by_name("GOBLIN"))

	var game := MonsterTestGame.new()
	game.fall_recovery_y = -100000.0
	game.collision.add_triangle(Vector3(-3000, 0, -3000), Vector3(-3000, 0, 3000), Vector3(3000, 0, 3000))
	game.collision.add_triangle(Vector3(-3000, 0, -3000), Vector3(3000, 0, 3000), Vector3(3000, 0, -3000))
	game.collision.build_grid()
	game.target = Vector3(0, 100, 300)

	var m := _test_monster(game, model, "BAUUL")
	var base_hp: int = m._base_config.maxHealth
	var base_speed: float = m._base_config.moveSpeed
	check(m.personality == "BRUTE" and m.config.maxHealth > base_hp and m.config.moveSpeed < base_speed
		and m.health == m.config.maxHealth and m._hp_trait.visible and m._hp_trait.text == "BRUTE",
		"family config gives BAUUL the tougher, slower, labelled brute personality")
	m.set_personality("")
	check(m.config.maxHealth == base_hp and m.config.moveSpeed == base_speed and not m._hp_trait.visible,
		"clearing personality restores family stats")

	# Coward flees then returns to fight
	var coward := _test_monster(game, model, "GOBLIN")
	coward.set_state(Monster.State.CHASE)
	coward.take_damage(coward.config.maxHealth * 0.7)
	for i in 120:
		coward.update(0.05, game.target)
	check(coward.state == Monster.State.CHASE or coward.state == Monster.State.ATTACK,
		"coward returns to the fight after fleeing")
	coward.take_damage(0.5)
	for i in 20:
		coward.update(0.05, game.target)
	check(coward.state != Monster.State.FLEE, "coward only flees once")

	# Berserker enrages below half health
	var berserker := _test_monster(game, model, "DEMON")
	var calm_speed: float = berserker.config.moveSpeed
	berserker.take_damage(berserker.config.maxHealth * 0.3)
	check(not berserker.enraged, "berserker stays calm above half health")
	berserker.take_damage(berserker.config.maxHealth * 0.3)
	check(berserker.enraged and berserker.config.moveSpeed > calm_speed
		and game.fx.texts.has("ENRAGED!"), "berserker enrages below half health")

	# Pack leader rallies nearby idle monsters
	var leader := _test_monster(game, model, "WOLF")
	var near := _test_monster(game, model, "GOBLIN")
	near.position = leader.position + Vector3(300, 0, 0)
	var far := _test_monster(game, model, "GOBLIN")
	far.position = leader.position + Vector3(2000, 0, 0)
	game.monsters = [leader, near, far]
	leader.set_state(Monster.State.ALERT)
	check(near.state == Monster.State.ALERT and far.state == Monster.State.IDLE,
		"pack leader rallies only nearby idle monsters")

	# Wounded berserker restored from snapshot stays enraged
	var restored := _test_monster(game, model, "DEMON")
	restored.restore_snapshot({"x": 0, "y": 50, "z": 0, "r": 0.0, "hp": 1.0, "d": 0})
	check(restored.personality == "BERSERKER" and restored.enraged and restored.health == 1.0,
		"restored wounded berserker is still enraged")

	# Slith regenerates only after going regenDelay seconds without a hit, and hisses its own barks
	var slith := _test_monster(game, model, "SLITH")
	slith.set_state(Monster.State.CHASE)
	slith.take_damage(20.0)
	var wounded := slith.health
	for i in 20:
		slith.update(0.1, game.target)
	check(slith.health == wounded, "slith does not regenerate right after being hit")
	for i in 40:
		slith.update(0.1, game.target)
	check(slith.health > wounded and slith.health <= slith.config.maxHealth,
		"slith regenerates once left alone (%.1f -> %.1f)" % [wounded, slith.health])
	slith.set_state(Monster.State.IDLE, true)
	game.fx.texts.clear()
	for i in 20:
		slith._bark("barks", 1.0)
	check(game.fx.texts.size() == 20 and game.fx.texts.all(func(t): return t in Monster.CONFIGS.SLITH.barks),
		"slith barks use its family lines instead of the generic brute ones")
	check(game.fx.last_text_position.is_equal_approx(slith.position + Vector3(0, slith.health_bar_height, 0)),
		"personality barks start lower at the monster's health bar height")

	game.monsters.clear()
	var xenoid := _test_monster(game, model, "XENOID")
	check(xenoid.personality == "CUNNING" and xenoid.config.canCastSpells
		and xenoid.config.spellLevel == "savage" and xenoid.config.spells == Monster.SPELLS,
		"xenoid is a cunning major spellcaster with the full spell selection")
	game.target = Vector3(0, 100, 50)
	xenoid.set_state(Monster.State.ATTACK, true)
	check(xenoid.is_melee_attack and xenoid.pending_spell == "",
		"xenoid uses melee instead of spells at close range")
	game.target = Vector3(0, 100, 300)
	game.fx.texts.clear()
	xenoid._bark("barks", 1.0)
	check(game.fx.texts.size() == 1 and game.fx.texts[0] in Monster.CONFIGS.XENOID.barks,
		"xenoid uses its own alien barks")

	var chicken := _test_monster(game, model, "CHICKENMAN")
	check(chicken.personality == "CUNNING" and not chicken.config.canCastSpells
		and chicken.config.moveSpeed < xenoid.config.moveSpeed and chicken.config.damage > xenoid.config.damage,
		"chickenman is a slow, hard-hitting cunning melee monster")
	game.fx.particles = 0
	chicken.update(0.1, Vector3(0, 100, 300))
	check(game.fx.particles == 1, "nearby live chickenman emits stench")
	chicken.stench_timer = 0.0
	chicken._tick_stench(0.1, 1201.0 * 1201.0)
	chicken.state = Monster.State.DEATH
	chicken._tick_stench(0.1, 0.0)
	check(game.fx.particles == 1, "chickenman emits no stench when distant or dead")

	game.cleanup()
	Monster.clear_shared()


func _spell_cadence_test() -> void:
	print("\n--- Spell cadence tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var model := MD2Model.load_for_def(models.get_model_by_name("GOBLIN"))

	var game := MonsterTestGame.new()
	game.target = Vector3(0, 100, 400)
	game.collision.add_triangle(Vector3(-500, 0, -500), Vector3(0, 0, 500), Vector3(500, 0, -500))
	game.collision.build_grid()
	var shots: Array[int] = []
	# Count ranged casts at a fixed range for 30 simulated seconds
	for family in ["OKTA", "WRAITH", "NECROMANCER", "XENOID"]:
		var monster := _test_monster(game, model, family)
		monster.config.moveSpeed = 0.0
		monster.set_state(Monster.State.CHASE)
		game.shots = 0
		for i in 60 * 30:
			monster.update(1.0 / 60.0, game.target)
		shots.append(game.shots)
	check(shots[0] == 12 and shots[1] >= shots[0] * 1.4 and shots[2] >= shots[0] * 2.0,
		"30-second ranged casts: basic %d, heavy %d, savage %d" % [shots[0], shots[1], shots[2]])
	check(shots[3] >= shots[0] * 2.0,
		"xenoid casts as a major spellcaster at range (%d casts in 30 seconds)" % shots[3])
	game.cleanup()
	Monster.clear_shared()


func _monster_movement_tests() -> void:
	print("\n--- Monster movement tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")
	var model := MD2Model.load_for_def(models.get_model_by_name("GOBLIN"))

	var game := MonsterTestGame.new()
	game.collision.add_triangle(Vector3(-500, 0, -500), Vector3(-500, 0, 500), Vector3(0, 0, 500))
	game.collision.add_triangle(Vector3(-500, 0, -500), Vector3(0, 0, 500), Vector3(0, 0, -500))
	game.collision.add_triangle(Vector3(0, 0, -200), Vector3(0, 300, -200), Vector3(0, 300, 200))
	game.collision.add_triangle(Vector3(0, 0, -200), Vector3(0, 300, 200), Vector3(0, 0, 200))
	game.collision.build_grid()
	game.target = Vector3(500, 100, 0)
	game.fall_recovery_y = -100000.0
	var monster := _test_monster(game, model, "GOBLIN")
	for fps in [60, 30, 15, 10]:
		monster.position = Vector3(-24.01, 50.01, 0)
		monster.velocity = Vector3.ZERO
		monster.rotation_y = PI / 2.0
		monster.state = Monster.State.CHASE
		monster.is_grounded = true
		var max_x := monster.position.x
		var min_y := monster.position.y
		for frame in fps:
			monster.update(1.0 / fps, game.target)
			max_x = maxf(max_x, monster.position.x)
			min_y = minf(min_y, monster.position.y)
		check(max_x <= -24.0 and min_y >= 50.0,
			"monster stays behind thin wall and on floor at %d FPS (max x=%.2f, min y=%.2f)" % [fps, max_x, min_y])
		if fps == 60:
			monster.update(0.1, game.target)
			check(monster.position.x <= -24.0 and monster.position.y >= 50.0,
				"one 100 ms hitch during 60 FPS pursuit cannot cross a thin wall")

	# Speed preservation: subdivided movement preserves speed at different frame rates
	game.collision.clear()
	game.target = Vector3(1000, 100, 0)
	for fps in [60, 10]:
		monster.position = Vector3(0, 50, 0)
		monster.rotation_y = PI / 2.0
		for frame in fps:
			monster._move_forward(1.0 / fps, game.target)
		check(absf(monster.position.x - monster.config.moveSpeed) < 0.01,
			"subdivided pursuit preserves movement speed at %d FPS" % fps)
		monster.position = Vector3(0, 50, 0)
		monster.strafe_dir = 1.0
		monster.strafe_timer = 2.0
		monster._tactical_movement(1.0 / fps, 1000.0, game.target)
		check(absf(monster.position.z - monster.config.moveSpeed * 0.65 / fps) < 0.01,
			"subdivided strafing preserves movement speed at %d FPS" % fps)
	game.cleanup()
	Monster.clear_shared()


# ---------------------------------------------------------------------------
# Effect pool tests
# ---------------------------------------------------------------------------

func _effect_pool_tests() -> void:
	print("\n--- Effect pool tests ---")
	var fx := Effects.new()
	root.add_child(fx)
	for i in 2:
		var life := 0.01 if i == 0 else 1.0
		fx.emit_particle(i, 10, 0, 0, 0, 0, 0xff0000, 2, life)
		fx._emit_blood(i, 10, 0, 0, 0, 0, 1, 0, 0, 1, 2, life, 0, 0, 0, 1, 0, false)
	fx.update_pickup_effects(0.02)
	check(fx._p_mm.visible_instance_count == 1 and fx._p_buf[3] == 1.0,
		"only surviving spark is submitted, with its own transform")
	check(fx._b_mm.visible_instance_count == 1 and fx._b_buf[3] == 1.0 and fx._b_buf[16] == 1.0,
		"only surviving blood instance is submitted, with its own transform and softness")
	fx.clear_world_effects()
	for i in Effects.MAX_PARTICLES:
		fx.emit_particle(i, 10, 0, 0, 0, 0, 0xffffff, 1, 10.0 if i == Effects.MAX_PARTICLES - 1 else 0.01)
	for i in Effects.MAX_BLOOD:
		fx._emit_blood(i, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1,
			10.0 if i == Effects.MAX_BLOOD - 1 else 0.01, 0, 0, 0, 1, 0, false)
	fx.emit_particle(0, 10, 0, 0, 0, 0, 0xffffff, 1, 0.01)
	fx._emit_blood(0, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 0.01, 0, 0, 0, 1, 0, false)
	check(fx._p_alive == Effects.MAX_PARTICLES and fx._b_alive == Effects.MAX_BLOOD
		and fx._p_blocks[0] == Effects.EFFECT_BLOCK_SIZE and fx._b_blocks[0] == Effects.EFFECT_BLOCK_SIZE,
		"overwriting full pools preserves live slot counts")
	fx._update_particles(0.02)
	fx._update_blood(0.02)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_alive == 1 and fx._p_mm.visible_instance_count == 1
		and fx._p_buf.size() == Effects.MIN_EFFECT_CAPACITY * 16
		and fx._p_buf[3] == Effects.MAX_PARTICLES - 1,
		"sparse high-slot particle survives with a reduced upload buffer")
	check(fx._b_alive == 1 and fx._b_mm.visible_instance_count == 1
		and fx._b_buf.size() == Effects.MIN_EFFECT_CAPACITY * 20
		and fx._b_buf[3] == Effects.MAX_BLOOD - 1,
		"sparse high-slot blood survives with a reduced upload buffer")
	fx.emit_particle(7, 10, 0, 0, 0, 0, 0xffffff, 1, 10)
	fx._emit_blood(8, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 10, 0, 0, 0, 1, 0, false)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_alive == 2 and fx._p_buf[3] == 7.0 and fx._p_buf[19] == Effects.MAX_PARTICLES - 1
		and fx._b_alive == 2 and fx._b_buf[3] == 8.0 and fx._b_buf[23] == Effects.MAX_BLOOD - 1,
		"reused ring slots and high-slot survivors are submitted in slot order")
	fx.clear_world_effects()
	fx.emit_particle(9, 10, 0, 0, 0, 0, 0xffffff, 1, 10)
	fx._emit_blood(9, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 10, 0, 0, 0, 1, 0, false)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_mm.visible_instance_count == 1 and fx._b_mm.visible_instance_count == 1,
		"cleared effect block indexes accept new emissions")
	fx.clear_world_effects()
	seed(12345)
	for i in 64:
		fx._emit_blood(i, 100, 0, 0, 0, 0, 1, 0, 0, 1, 2, 10, 0, 0, 0, 0, 0, true)
	fx._update_blood(0.01)
	var blood_slots := 0
	for count in fx._b_blocks:
		blood_slots += count
	check(fx._b_alive > 64 and fx._b_alive == blood_slots
		and fx._b_mm.visible_instance_count == fx._b_alive
		and fx._b_buf.size() == fx._b_mm.instance_count * 20,
		"blood trails emitted during simulation are counted and submitted")
	fx.create_floating_text("pickup", Vector3.ZERO, "#ffffff")
	var label: Label3D = fx.floating_texts[0].label
	fx.update_pickup_effects(2.0)
	check(fx.floating_texts.size() == 1 and is_equal_approx(label.modulate.a, 1.0)
		and is_equal_approx(label.position.y, 54.0),
		"floating messages remain opaque for two seconds and rise slowly")
	fx.update_pickup_effects(0.5)
	check(is_equal_approx(label.modulate.a, 0.5) and is_equal_approx(label.outline_modulate.a, 0.5),
		"floating messages and outlines fade together")
	fx.update_pickup_effects(0.5)
	check(fx.floating_texts.is_empty() and label.is_queued_for_deletion(),
		"floating messages are removed after fading")
	fx.add_explosion_flash(Vector3.ZERO, 0xffffff, 100)
	var flash: Effects.LightSlot = fx.explosion_flashes[0].slot
	fx.create_floating_text("pickup", Vector3.ZERO, "#ffffff")
	fx.clear_world_effects()
	fx.update_pickup_effects(0.01)
	check(not flash.busy and fx.floating_texts.is_empty() and fx.explosion_flashes.is_empty()
		and fx._p_mm.visible_instance_count == 0 and fx._b_mm.visible_instance_count == 0,
		"changing worlds releases transient effects immediately")
	fx.free()


class MinimapTestActor:
	var position := Vector3.ZERO
	var actor_cell := CollisionWorld.ACTOR_NOT_INDEXED


func _minimap_index_tests() -> void:
	print("\n--- Minimap entity index tests ---")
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
	var game := Game.new()
	var ui := GameUI.new()
	ui.minimap = map
	game.ui = ui
	map.level_changed()
	map.game = game
	map._index_entities()
	var node := Node3D.new()
	root.add_child(node)
	game.add_pickup(node, Vector3.ZERO, "test", {})
	check(map._nearby_entities(map._pickup_cells, 0, 0).size() == 1,
		"game pickup creation indexes runtime drops")
	game._remove_pickup(0)
	check(map._nearby_entities(map._pickup_cells, 0, 0).is_empty(),
		"game pickup removal clears the minimap index")
	game.free()
	ui.free()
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
	map.free()


# ---------------------------------------------------------------------------
# XR swing / weapon tests
# ---------------------------------------------------------------------------

func _xr_swing_tests() -> void:
	print("\n--- XR swing and weapon tests ---")
	var models := Parsers.ModelListParser.new()
	models.parse("bin/modellist.dat")

	# Weapon fit: tip should point along grip -Z, pommel behind the hand
	var axe_def := models.get_model_by_name("AXE")
	var axe := MD2Model.load_for_def(axe_def)
	var fit := XRRig.weapon_fit(axe, axe_def.name, axe_def.scale)
	var tip: Vector3 = fit.tip
	var pommel: Vector3 = fit.pommel
	check(tip.z < -20.0 and Vector2(tip.x, tip.y).length() < 0.5,
		"XR weapon tip points along grip -Z (%s)" % tip)
	check(pommel.z > 0.0 and Vector2(pommel.x, pommel.y).length() < 0.5,
		"XR weapon pommel sits behind the hand (%s)" % pommel)

	# attach_weapon fixes the MD2 to frame 0
	var rig := XRRig.new()
	rig.weapon_anchor = Node3D.new()
	var mesh := axe.create_instance(axe_def.texture_alias)
	Materials.set_instance_parameter(mesh, "frames", Vector4(7, 8, 0, 0))
	Materials.set_instance_parameter(mesh, "weights", Vector4(0.5, 0.5, 0, 0))
	rig.attach_weapon(mesh, axe, axe_def.name, axe_def.scale)
	check(_instance_parameter(mesh, "frames") == Vector4.ZERO
		and _instance_parameter(mesh, "weights") == Vector4(1, 0, 0, 0),
		"XR weapon is held in fixed frame-0 pose")
	var other := axe.create_instance(axe_def.texture_alias)
	axe.set_pose(other, [7], [1.0])
	check(_instance_parameter(other, "frames") == Vector4(7, 0, 0, 0)
		and _instance_parameter(mesh, "frames") == Vector4.ZERO,
		"MD2 instances keep independent poses")
	other.free()
	check(mesh.get_parent() == rig.weapon_anchor, "XR weapon parented to the controller anchor")
	rig.weapon_anchor.free()
	rig.free()

	# Swing detection
	var dt := 1.0 / 90.0
	var m := XRRig.UNITS_PER_METER
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var jitter := PackedVector3Array()
	for i in 270:
		jitter.append(Vector3(rng.randf_range(-0.002, 0.002),
			rng.randf_range(-0.002, 0.002),
			rng.randf_range(-0.002, 0.002)) * m)
	check(_count_swings(jitter, dt) == 0, "tracking jitter at rest makes no swing sound")
	var twitch := PackedVector3Array()
	for i in 90:
		var off := 0.04 if i % 30 in [10, 11] else 0.0
		twitch.append(Vector3(off, 0, 0) * m)
	check(_count_swings(twitch, dt) == 0, "small quick twitches make no swing sound")
	check(_count_swings(_swing_path(0.5, 1.0, dt), dt) == 0,
		"slowly repositioning the weapon makes no swing sound")
	check(_count_swings(_swing_path(0.15, 0.12, dt), dt) == 0,
		"short flick (15 cm) makes no swing sound")
	check(_count_swings(_swing_path(0.6, 0.22, dt), dt) == 1,
		"a real swing (60 cm in 0.22 s) plays exactly one swing")
	var two := _swing_path(0.6, 0.22, dt)
	for i in 45:
		two.append(two[two.size() - 1])
	for p in _swing_path(0.6, 0.22, dt):
		two.append(Vector3(0.6 * m, 0, 0) - p)
	check(_count_swings(two, dt) == 2, "two real swings half a second apart play two swings")

	# blade_hits_box
	var bmin := Vector3(-20, 0, -20)
	var bmax := Vector3(20, 80, 20)
	check(XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-60, 40, 0), Vector3(-10, 40, 0), Vector3(-10, 40, 0)),
		"blade inside monster box hits")
	check(XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-60, 40, 0), Vector3(-10, 40, 40), Vector3(-10, 40, -40)),
		"tip sweep through box hits")
	check(not XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-90, 40, 0), Vector3(-40, 40, 0), Vector3(-40, 50, 0)),
		"blade outside box misses")
	# blade_hits_box with padding: padded box catches a near miss
	check(XRRig.blade_hits_box(bmin, bmax, 10.0, Vector3(-90, 40, 0), Vector3(-25, 40, 0), Vector3(-25, 40, 0)),
		"blade near (but not inside) box hits when padded")

	# merge_input
	var merged := XRRig.merge_input({"move_x": 0.5, "jump": false}, {"move_x": 0.8, "jump": true, "turn": 0.3})
	check(is_equal_approx(merged.move_x, 1.0) and merged.jump and is_equal_approx(merged.turn, 0.3),
		"gamepad and XR input merge")
	# merge: left side key absent
	var merged2 := XRRig.merge_input({}, {"move_y": 0.7})
	check(is_equal_approx(merged2.move_y, 0.7), "merge_input: missing left key taken from right")
	# merge: right side key absent uses left value unchanged
	var merged3 := XRRig.merge_input({"move_x": 0.4}, {})
	check(is_equal_approx(merged3.move_x, 0.4), "merge_input: missing right key kept from left")


class SwingOpenTestGame:
	extends MeleeTestGame

	func drop_treasure(_position: Vector3, _force_drop: bool = false, _name: String = "", _silent: bool = false) -> void:
		pass


class SwingOpenTestAudio:
	extends PickupTestAudio

	func play_world_sound(_filename: String, _pos: Vector3, _volume: float, _flag: bool = false) -> void:
		pass


# Swings the simulated right hand 60 cm in 0.22 s through the rig's real per-frame update.
func _swing_rig(rig: XRRig) -> void:
	var dt := 1.0 / 90.0
	var rest := rig.right_grip.position
	for offset in _swing_path(0.6, 0.22, dt):
		rig.right_grip.position = rest + offset
		rig.sync_body(dt, true)
	rig.right_grip.position = rest
	rig._has_prev_tip = false
	rig.swing_state = XRRig.new_swing_state()


func _xr_swing_open_tests() -> void:
	print("\n--- XR swing opens doors and containers ---")
	var game := SwingOpenTestGame.new()
	game.audio = SwingOpenTestAudio.new()
	game.ui = GameUI.new()
	game.camera = Camera3D.new()
	game.world_root = Node3D.new()
	root.add_child(game.ui)
	root.add_child(game.camera)
	game.add_child(game.audio)
	game.add_child(game.world_root)
	game.model_list = Parsers.ModelListParser.new()
	game.model_list.parse("bin/modellist.dat")
	game.playing = true
	var rig := XRRig.new()
	rig.simulated = true
	rig.game = game
	root.add_child(rig)
	rig.weapon_anchor.add_child(Node3D.new())
	game.xr_rig = rig

	# Chest ahead (-Z), barrel to the right (+X); a door55-sized door behind (+Z).
	for placement in [["cdoorclosedchest", Vector3(0, 0, -100)], ["cdoorclosedbarrel", Vector3(100, 0, 0)]]:
		var inst := Parsers.MapInstance.new()
		inst.model_name = placement[0]
		inst.x = placement[1].x
		inst.y = placement[1].y - 50.0
		inst.z = placement[1].z
		game._place_3ds_instance(inst, game.model_list.get_model_by_name(inst.model_name), inst.model_name, {})
	var chest: Dictionary = game.chests[0]
	var barrel: Dictionary = game.chests[1]
	var door := {"position": Vector3(0, 38, 100), "is_open": false, "is_opening": false,
		"bounds_min": Vector3(-139, 0, 88), "bounds_max": Vector3(139, 240, 111)}
	game.doors.append(door)
	var opened := func() -> Array: return [chest.is_open, barrel.is_open, door.is_opening]

	game.current_gun_index = Game.PLAYER_GUNS.find("AXE")
	game.camera.position = Vector3(0, 100, 150)
	_swing_rig(rig)
	check(opened.call() == [false, false, true], "swing opens the door in front but not a chest beyond reach")
	door.is_opening = false
	game.camera.position = Vector3(0, 100, 0)
	game.camera.rotation.y = PI / 2.0
	_swing_rig(rig)
	check(opened.call() == [false, false, false], "swing opens nothing the player is not facing")
	game.camera.rotation.y = 0.0
	var wall := CollisionWorld.Box.new()
	wall.min = Vector3(-200, 0, -45)
	wall.max = Vector3(200, 240, -40)
	game.collision.boxes.append(wall)
	_swing_rig(rig)
	check(opened.call() == [false, false, false], "swing does not open a chest behind a wall")
	game.collision.boxes.erase(wall)
	game.collision.boxes_changed()
	_swing_rig(rig)
	check(opened.call() == [true, false, false], "swing opens only the faced chest")
	game.camera.rotation.y = -PI / 2.0
	game.current_gun_index = Game.PLAYER_GUNS.find("FIREBALL")
	var charges: int = game.spell_counts["FIREBALL"]
	_swing_rig(rig)
	check(opened.call() == [true, true, false] and game.spell_counts["FIREBALL"] == charges,
		"spell staff swing opens the faced barrel without casting")
	game.camera.rotation.y = PI
	game.camera.position.x = 100.0
	_swing_rig(rig)
	check(opened.call() == [true, true, true], "swing opens a wide door from off-centre")

	rig.free()
	game.ui.free()
	game.camera.free()
	game.free()


# ---------------------------------------------------------------------------
# WebXR UI transition test (needs process frames → coroutine)
# ---------------------------------------------------------------------------

class _XRTestMenu:
	func is_menu_visible() -> bool:
		return false


func _webxr_ui_transition_test() -> void:
	print("\n--- WebXR UI transition test ---")
	var host := Node3D.new()
	root.add_child(host)
	var ui := GameUI.new()
	host.add_child(ui)
	check(ui._btn_webxr == null, "VR menu button only exists in the web build")
	ui.set_webxr_state("Enter VR", true)
	var original_font: Font = ui._menu_original_fonts[ui._btn_new]
	ui._prepare_web_menu_font()
	await process_frame
	await process_frame
	var web_font := ui._btn_new.get_theme_font("font")
	var web_base := web_font
	while web_base is FontVariation:
		web_base = (web_base as FontVariation).base_font
	check(ui._web_menu_font != ThemeDB.fallback_font and ui._web_menu_font.multichannel_signed_distance_field
		and web_font == ui._scaled_font(original_font) and web_base == ui._web_menu_font
		and not ThemeDB.fallback_font.multichannel_signed_distance_field,
		"Web menu uses a private MSDF font and leaves the VR font unchanged")
	var vs := root.get_visible_rect().size
	var desktop_scale := ui._menu.scale.x
	check(desktop_scale > 1.0 and desktop_scale <= GameUI.WEB_MENU_SCALE
		and ui._menu.get_global_rect().size.x <= vs.x
		and ui._menu.get_global_rect().size.y <= vs.y,
		"Web desktop menu is enlarged but fits the window (scale %.2f)" % desktop_scale)
	check(ui._menu.get_global_rect().get_center().is_equal_approx(vs * 0.5),
		"Enlarged web menu stays centred")
	var minimap := ui._minimap_box
	var parent := minimap.get_parent()
	var offsets := [minimap.offset_left, minimap.offset_top, minimap.offset_right, minimap.offset_bottom]
	for iteration in 2:
		var rig := XRRig.new()
		rig.simulated = true
		rig.webxr = true
		host.add_child(rig)
		ui.move_to_viewport(rig.ui_viewport)
		rig.attach_hud_overlays(ui)
		await process_frame
		check(ui._menu.scale == Vector2.ONE and ui._btn_new.get_theme_font("font") == original_font,
			"WebXR session shows the menu at its VR size and font (%d)" % iteration)
		check(ui._controls_vr.visible and not ui._controls_flat.visible and not ui._opt_fullscreen.visible,
			"WebXR session shows VR controller bindings (%d)" % iteration)
		check(ui._hand_options.visible and ui._controller_options.get_parent() == ui._options_left,
			"VR options put the controller settings opposite hand tracking (%d)" % iteration)
		check(minimap.get_parent() != parent and rig.overlays.size() == 3,
			"WebXR session detaches HUD panels (%d)" % iteration)
		rig.detach_hud_overlays()
		ui.restore_hud_panels()
		ui.move_to_viewport(host)
		await process_frame
		check(is_equal_approx(ui._menu.scale.x, desktop_scale)
			and ui._btn_new.get_theme_font("font") == web_font,
			"Ending the WebXR session restores the web menu (%d)" % iteration)
		check(ui._controls_flat.visible and not ui._controls_vr.visible,
			"Ending the WebXR session restores keyboard/gamepad bindings (%d)" % iteration)
		check(not ui._hand_options.visible and ui._controller_options.get_parent() == ui._options_right
			and ui._controller_options.get_index() == 0,
			"Ending the WebXR session restores the flat-screen options layout (%d)" % iteration)
		check(minimap.get_parent() == parent and not ui._hud_detached and rig.overlays.is_empty()
			and [minimap.offset_left, minimap.offset_top, minimap.offset_right, minimap.offset_bottom] == offsets,
			"Ending the WebXR session restores the desktop HUD layout (%d)" % iteration)
		rig.free()
	host.free()


# WebXR controllers report standard gamepad names ("thumbstick") instead of OpenXR action map's ("primary").
func _webxr_input_test() -> void:
	print("\n--- WebXR input test ---")
	var tracker := XRControllerTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.name = &"test_webxr_left_hand"
	XRServer.add_tracker(tracker)
	var rig := XRRig.new()
	rig.simulated = true
	rig.game = {"ui": _XRTestMenu.new(), "world_ready": true, "fly_mode": false}
	root.add_child(rig)
	rig.left_hand.tracker = tracker.name
	tracker.set_input("thumbstick", Vector2(0, 1))
	tracker.set_input("primary", Vector2(1, 0))
	rig.webxr = true
	var web := rig.poll(0.016, false)
	check(is_zero_approx(web.move_x) and web.move_y < -0.9, "WebXR moves with the thumbstick input")
	rig.webxr = false
	var native := rig.poll(0.016, false)
	check(native.move_x > 0.9 and is_zero_approx(native.move_y), "OpenXR still moves with the primary action")
	rig.webxr = true
	rig._prev_buttons.clear()
	tracker.set_input("thumbstick_click", true)
	check(rig.poll(0.016, false).sprint, "WebXR thumbstick click toggles sprint")
	rig.free()
	XRServer.remove_tracker(tracker)


func _xr_locomotion_tests() -> void:
	print("\n--- XR locomotion tests ---")
	var tracker := XRControllerTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.name = &"test_locomotion_left_hand"
	XRServer.add_tracker(tracker)
	var rig := XRRig.new()
	rig.simulated = true
	rig.game = {"ui": _XRTestMenu.new(), "world_ready": true, "fly_mode": false}
	root.add_child(rig)
	rig.left_hand.tracker = tracker.name
	var player := Game.new()
	player.camera = Camera3D.new()
	root.add_child(player.camera)
	player.xr_rig = rig
	player.fall_recovery_y = -100000.0
	for web in [false, true]:
		rig.webxr = web
		var stick := "thumbstick" if web else "primary"
		for flying in [false, true]:
			player.fly_mode = flying
			rig.game.fly_mode = flying
			for fps: int in [36, 72, 120]:
				var dt := 1.0 / fps
				player.camera.position = Vector3(0, 1000, 0)
				player.velocity = Vector3.ZERO
				tracker.set_input(stick, Vector2(0.6, 0))
				player._update_player_movement(dt, rig.poll(dt, false))
				check(player.velocity.x > 0.0,
					"XR deliberate movement works (web %s, fly %s, %d Hz)" % [web, flying, fps])
				player.velocity = Vector3(180, 120, -80)
				var resting := [Vector2.ZERO, Vector2(0.1, 0), Vector2(0, -0.12), Vector2(0.1, 0.1), Vector2(0.15, 0)]
				for frame in fps * 2:
					tracker.set_input(stick, resting[frame % resting.size()])
					player._update_player_movement(dt, rig.poll(dt, false))
					if frame == 0:
						var damp := pow(0.01 if flying else 0.001, dt)
						check(is_equal_approx(player.velocity.x, 180.0 * damp)
							and is_equal_approx(player.velocity.z, -80.0 * damp)
							and player.velocity.y > 0.0,
							"XR release retains original coasting and vertical motion (web %s, fly %s, %d Hz)" % [web, flying, fps])
				check(player.velocity.x == 0.0 and player.velocity.z == 0.0
					and (not flying or player.velocity.y == 0.0),
					"XR residual velocity reaches exact rest within two seconds (web %s, fly %s, %d Hz)" % [web, flying, fps])
				var stopped_at := player.camera.position
				var stationary := true
				for frame in fps:
					tracker.set_input(stick, resting[frame % resting.size()])
					player._update_player_movement(dt, rig.poll(dt, false))
					stationary = stationary and player.camera.position.x == stopped_at.x and player.camera.position.z == stopped_at.z
				check(stationary and player.velocity.x == 0.0 and player.velocity.z == 0.0,
					"XR stays stopped after coasting for one second (web %s, fly %s, %d Hz)" % [web, flying, fps])
		tracker.set_input(stick, Vector2(0.16, 0))
		var slow := rig.poll(0.016, false)
		check(slow.move_x > 0.0 and slow.move_x < 0.02,
			"XR movement ramps smoothly just outside the centre dead zone")
		tracker.set_input(stick, Vector2(0.5, 0))
		check(is_equal_approx(rig.poll(0.016, false).move_x, 0.35 / 0.85),
			"XR half-stick movement retains the original response")
		player.velocity = Vector3.ZERO
		player._update_player_movement(0.016, slow)
		var slow_speed := player.velocity.x
		tracker.set_input(stick, Vector2(1, 0))
		var full := rig.poll(0.016, false)
		check(is_equal_approx(full.move_x, 1.0), "XR full stick retains full speed")
		player.velocity = Vector3.ZERO
		player._update_player_movement(0.016, full)
		check(slow_speed > 0.0 and is_equal_approx(slow_speed, player.velocity.x),
			"XR flight retains the original full speed outside the dead zone")
	player.fly_mode = false
	player.camera.position = Vector3(0, 1000, 0)
	player.velocity = Vector3.ZERO
	player.move_forward = true
	player._update_player_movement(0.016, {})
	check(player.velocity.z < 0.0, "Keyboard movement still works in VR")
	player.move_forward = false
	player.xr_rig = null
	for flying in [false, true]:
		player.fly_mode = flying
		player.velocity = Vector3(180, 0, 0)
		player._update_player_movement(0.016, {})
		check(player.velocity.x > 0.0 and player.velocity.x < 180.0,
			"Desktop movement retains damping (fly %s)" % flying)
	player.camera.free()
	player.free()
	rig.free()
	XRServer.remove_tracker(tracker)


# ---------------------------------------------------------------------------
# Hand tracking gestures
# ---------------------------------------------------------------------------

const HAND_DT := 1.0 / 72.0
const HAND_HEAD := Vector3(0, 1.667, 0)
const LEFT_REST := Vector3(-0.2, 1.3, -0.4)
const RIGHT_REST := Vector3(0.2, 1.3, -0.4)


# Plays hand poses into a recogniser and adds up what comes out.
class GestureScript:
	var g := HandGestures.new()
	var head := Transform3D(Basis.IDENTITY, HAND_HEAD)
	var ctx := {"signs": true}
	var body := Transform3D.IDENTITY # moves head and hands together
	var left := ["relaxed", "flat", LEFT_REST]
	var right := ["fist", "side", RIGHT_REST]
	var signs: Array[String] = []
	var grabs: Array[String] = []
	var cycles: Array[int] = []
	var attacks := 0
	var menus := 0
	var jumps := 0
	var last := {}

	func points(is_right: bool) -> PackedVector3Array:
		var h: Array = right if is_right else left
		return HandPoseSim.joints(is_right, body * HandPoseSim.wrist(is_right, h[2], h[1]), h[0]) if h[0] is Array or h[0] != "" else PackedVector3Array()

	func frame() -> Dictionary:
		var h := body * head
		g.left.update(points(false), h.origin, -1.0, HAND_DT)
		g.right.update(points(true), h.origin, -1.0, HAND_DT)
		last = g.step(h, ctx, HAND_DT)
		if last.sign != "":
			signs.append(last.sign)
		if last.grab != "":
			grabs.append(last.grab)
		if last.cycle != 0:
			cycles.append(last.cycle)
		attacks += int(last.attack)
		menus += int(last.menu)
		jumps += int(last.jump)
		return last

	func hold(seconds: float) -> GestureScript:
		for i in roundi(seconds / HAND_DT):
			frame()
		return self

	# Moves a hand (or both) by offset over the given time.
	func move(hands: Array, offset: Vector3, seconds: float) -> GestureScript:
		var n := maxi(1, roundi(seconds / HAND_DT))
		for i in n:
			for h: Array in hands:
				h[2] += offset / n
			frame()
		return self


func _hand_gesture_tests() -> void:
	print("\n--- Hand gesture tests ---")
	for is_right in [false, true]:
		var side := "right" if is_right else "left"
		var hand := HandGestures.Hand.new(is_right)
		var at := HandPoseSim.wrist(is_right, RIGHT_REST if is_right else LEFT_REST, "flat")
		var read := {}
		for pose: String in HandPoseSim.FINGER_CURLS:
			hand.reset()
			for i in 8:
				hand.update(HandPoseSim.joints(is_right, at, pose), HAND_HEAD, -1.0, HAND_DT)
			read[pose] = [hand.pinch, hand.fist]
		check(hand.normal.dot(Vector3.DOWN) > 0.95, "%s palm direction is found from the joints" % side)
		check(read.fist == [HandGestures.Pinch.NONE, true] and read.pinch == [HandGestures.Pinch.INDEX, false]
			and read.middle_pinch == [HandGestures.Pinch.MIDDLE, false] and read.relaxed == [HandGestures.Pinch.NONE, false]
			and read.open == [HandGestures.Pinch.NONE, false], "%s fist, index and middle pinch are told apart (%s)" % [side, read])
		check(read.pinch_curled == read.pinch and read.pinch_three == read.pinch, "%s index pinch works with curled fingers or the middle finger joining in" % side)
		check(read.horns_loose == [HandGestures.Pinch.NONE, false] and read.two_loose == read.horns_loose and read.open_loose == read.horns_loose,
			"%s signs with the thumb pinning fingers down are neither pinch nor fist" % side)
		hand.reset()
		hand.update(HandPoseSim.joints(is_right, HandPoseSim.wrist(is_right, at.origin, "side"), "fist"), HAND_HEAD, 1.0, HAND_DT)
		check(hand.pinch == HandGestures.Pinch.NONE, "%s fist is never a pinch, even if the runtime reports one" % side)
		var grip := HandGestures.grip_transform(hand, 0.0)
		check((-grip.basis.z).dot(Vector3.UP) > 0.95 and is_equal_approx(grip.basis.determinant(), 1.0)
			and grip.basis.x.dot(Vector3.RIGHT) > 0.95, "%s fist holds a blade out of its thumb side" % side)

	var g: GestureScript
	for grip in ["pinch", "pinch_curled", "fist"]:
		for facing in ["flat", "side", "face"]:
			g = GestureScript.new()
			g.left[1] = facing
			g.hold(0.1)
			g.left[0] = grip
			g.hold(0.1)
			var idle: bool = g.last.move == Vector2.ZERO and g.last.turn == 0.0
			g.move([g.left], Vector3(0, 0, -0.04), 0.15)
			var walked: Vector2 = g.last.move
			var straight: bool = g.last.turn == 0.0
			g.move([g.left], Vector3(0.05, 0, 0), 0.15)
			check(idle and walked.y > 0.4 and walked.y < 0.9 and straight and g.last.move.y > 0.3 and g.last.turn > 0.2
				and g.menus == 0, "%s (%s) is one joystick: walk, then walk and turn together, never the menu" % [grip, facing])
	g = GestureScript.new()
	g.hold(0.1)
	g.left[0] = "pinch"
	g.hold(0.1).move([g.left], Vector3(0.012, 0, -0.11), 0.2)
	check(g.last.move.y == 1.0 and g.last.sprint and g.last.turn == 0.0, "a full push that drifts sideways sprints straight")
	g.left[0] = "fist"
	g.hold(0.1)
	check(g.last.move.y == 1.0 and g.grabs.is_empty(), "tightening a pinch into a fist keeps walking")
	g.head.basis = Basis(Vector3.UP, PI / 3.0)
	g.hold(0.2)
	check(g.last.move.y == 1.0 and g.last.turn == 0.0, "looking around while walking doesn't push the stick")
	g.head.basis = Basis.IDENTITY
	g.left[0] = ""
	check(g.hold(0.1).last.move.y > 0.9 and g.hold(0.3).last.move == Vector2.ZERO,
		"walking survives a brief tracking dropout and stops after a longer one")
	g.left[0] = "fist"
	check(g.hold(0.1).last.move.y == 1.0, "a hand that comes back still gripping resumes")
	g.ctx.micro_left = "swipe_left"
	g.left[0] = "relaxed"
	g.hold(0.3)
	check(g.last.move == Vector2.ZERO and g.last.snap_turn == 0.0, "letting go stops, and the thumb sliding off isn't a swipe")
	g.hold(0.3)
	check(g.last.snap_turn != 0.0, "thumb swipes work again shortly afterwards")

	g = GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(-0.09, 0, 0.008), 0.2)
	check(g.last.turn < -0.95 and g.last.move == Vector2.ZERO, "pushing sideways turns on the spot without creeping")
	g.head.basis = Basis(Vector3.UP, 0.7)
	g.hold(0.2)
	check(g.last.turn < -0.95, "looking into the turn doesn't cancel it")

	g = GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(0, 0, -0.05), 0.15)
	var speed: float = g.last.move.y
	for i in 72:
		g.body = Transform3D(Basis(Vector3.UP, PI * (i + 1) / 72.0), Vector3(0.4, 0, 0.2) * (i + 1) / 72.0)
		g.frame()
	check(absf(g.last.move.y - speed) < 0.15 and absf(g.last.turn) < 0.1,
		"stepping and physically turning round leaves the stick where it was (%s, turn %.2f)" % [g.last.move, g.last.turn])

	g = GestureScript.new()
	g.ctx.strafe = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.1)
	g.left[0] = "fist"
	g.right[0] = "pinch"
	g.hold(0.1).move([g.left, g.right], Vector3(0.05, 0, 0), 0.15)
	check(g.last.move.x > 0.6 and g.last.turn > 0.2, "with strafing on, the left hand strafes and a right pinch turns")

	g = GestureScript.new()
	g.left = ["open", "face", Vector3(-0.1, 1.5, -0.4)]
	g.hold(0.4)
	check(g.menus == 0 and g.g.menu_progress() > 0.4, "a glance at the palm doesn't open the menu yet")
	g.hold(1.5)
	check(g.menus == 1, "holding the open palm to the face opens the menu once")
	g.ctx.menu = true
	g.hold(1.0)
	check(g.menus == 1, "keeping it up doesn't close the menu again")
	g.left[0] = "relaxed"
	g.hold(0.1)
	g.left[0] = "open"
	g.hold(1.0)
	check(g.menus == 2, "showing the palm again goes back")
	g = GestureScript.new()
	g.left = ["open", "face", Vector3(-0.1, 1.5, -0.4)]
	g.hold(0.5)
	g.left[0] = ""
	g.hold(1.0)
	g.left[0] = "open"
	g.hold(0.5)
	check(g.menus == 0, "a palm that left view starts its hold over")
	g.hold(0.4)
	check(g.menus == 1, "and still opens the menu once held long enough")

	for sign: Array in [["open", "palm"], ["open_loose", "palm"], ["two", "two"], ["two_loose", "two"], ["horns", "horns"], ["horns_loose", "horns"]]:
		# [start, push distance, seconds]: arm out, drawn back near the body, and a gentle push
		for way: Array in [[Vector3(0.2, 1.3, -0.35), 0.2, 0.2], [Vector3(0.17, 1.38, -0.17), 0.22, 0.25], [Vector3(0.2, 1.35, -0.32), 0.13, 0.3]]:
			g = GestureScript.new()
			g.hold(0.2) # people make these signs out of a closed hand
			g.right = [sign[0], "push", way[0]]
			g.hold(1.0)
			var early := g.signs.size()
			g.move([g.right], Vector3(0.02, 0, -way[1]), way[2]).hold(0.6)
			check(early == 0 and g.signs == [sign[1]], "%s sign pushed %d cm in %.2f s casts once, not before (%d, %s)" % [sign[0], way[1] * 100, way[2], early, g.signs])
			g = GestureScript.new()
			g.left = [sign[0], "push", way[0] * Vector3(-1, 1, 1)]
			g.hold(1.0).move([g.left], Vector3(-0.02, 0, -way[1]), way[2]).hold(0.6)
			check(g.signs.is_empty(), "the left hand never casts (%s)" % sign[0])
	g = GestureScript.new()
	g.right = ["two", "push", RIGHT_REST]
	g.hold(0.5)
	g.right[0] = "relaxed"
	g.move([g.right], Vector3(0.02, 0, -0.2), 0.14)
	check(g.signs == ["two"], "a charged sign survives the push blurring the fingers")
	g = GestureScript.new()
	g.right = ["open_loose", "heart", Vector3(0.1, 1.33, -0.25)]
	g.hold(0.4)
	check(g.signs.is_empty(), "a hand briefly on the chest doesn't heal")
	g.hold(2.0)
	check(g.signs == ["heart"], "holding the palm to the chest heals once (%s)" % [g.signs])
	g = GestureScript.new()
	g.ctx.signs = false
	g.right = ["open", "push", RIGHT_REST]
	g.hold(0.5).move([g.right], Vector3(0.02, 0, -0.2), 0.14)
	check(g.signs.is_empty(), "spell signs can be switched off")

	g = GestureScript.new()
	g.left[0] = "open"
	g.hold(0.2)
	g.left[0] = "fist"
	g.hold(1.0)
	check(g.grabs == ["left"], "closing an open hand grabs once")
	g = GestureScript.new()
	g.hold(0.5)
	g.move([g.right], Vector3(-0.5, -0.2, 0), 0.2)
	check(g.grabs.is_empty() and g.attacks == 0 and g.cycles.is_empty() and g.jumps == 0,
		"swinging the weapon fist triggers nothing else")
	g.ctx.micro_right = "swipe_right"
	g.frame()
	check(g.cycles.is_empty(), "thumb movement on the weapon fist doesn't switch weapons")

	g = GestureScript.new()
	g.right = ["middle_pinch", "flat", RIGHT_REST]
	g.hold(0.1)
	g.right[0] = "relaxed"
	g.hold(0.1)
	check(g.cycles == [1], "a middle pinch tap picks the next weapon")
	g.cycles.clear()
	g.right[0] = "middle_pinch"
	g.frame()
	g.move([g.right], Vector3(-0.12, 0, 0), 0.4)
	g.right[0] = "relaxed"
	g.hold(0.1)
	check(g.cycles == [-1, -1], "dragging a middle pinch scrolls weapons without an extra step (%s)" % [g.cycles])

	g = GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.3)
	g.right[0] = "pinch"
	g.hold(0.6)
	check(g.attacks == 1, "with a spell equipped each pinch casts once")
	var rapid := GestureScript.new()
	rapid.ctx.spell_in_hand = true
	for i in 8:
		rapid.right = ["relaxed", "flat", RIGHT_REST]
		rapid.hold(0.07)
		rapid.right[0] = "pinch"
		rapid.hold(0.11)
	check(rapid.attacks >= 4, "pinching faster than the cooldown keeps casting (%d of 8)" % rapid.attacks)
	g.right = ["relaxed", "face", Vector3(0.1, 1.5, -0.4)]
	g.hold(0.3)
	g.right[0] = "pinch"
	g.hold(0.3)
	check(g.attacks == 1, "Quest's own palm-to-face system pinch never casts")
	g = GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.3)
	for pose in ["pinch_curled", "pinch_three"]:
		g.right[0] = pose
		g.hold(0.3)
		g.right[0] = "relaxed"
		g.hold(0.3)
	check(g.attacks == 2 and g.cycles.is_empty(), "sloppy pinches cast and never switch the spell")

	_recorded_hand_tests()

	# None of this may cast: everyday hand movement with loosened recognition
	g = GestureScript.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for pose in ["relaxed", "fist", "open_loose", "open", "pinch"]:
		for facing in ["flat", "side", "face"]:
			for i in 12:
				g.left = [pose, facing, LEFT_REST]
				g.right = [pose, facing, RIGHT_REST]
				g.move([g.left, g.right], Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.25, 0.1), rng.randf_range(-0.2, 0.1)), rng.randf_range(0.15, 0.5))
	check(g.signs.is_empty(), "walking, swinging, reaching and resting hands cast nothing (%s)" % [g.signs])
	g = GestureScript.new()
	g.right = ["two_loose", "push", RIGHT_REST]
	g.hold(0.5)
	g.move([g.right], Vector3(-0.1, 0.05, -0.1), 1.2)
	g.head.basis = Basis(Vector3.UP, 0.8)
	g.hold(0.5)
	check(g.signs.is_empty(), "slowly aiming a charged sign and looking around keeps it charged")
	g.move([g.right], Vector3(0, 0, -0.14), 0.25)
	check(g.signs == ["two"], "and the push then casts it")

	g = GestureScript.new()
	g.hold(0.2)
	g.move([g.left, g.right], Vector3(0, 0.25, 0), 0.14).hold(0.1)
	check(g.jumps == 1, "flicking both hands up jumps once")
	g.hold(1.0)
	g.move([g.right], Vector3(0, 0.25, 0), 0.14)
	check(g.jumps == 1, "raising one hand doesn't jump")

	g = GestureScript.new()
	g.hold(0.1)
	g.ctx.micro_left = "swipe_left"
	check(is_equal_approx(g.frame().snap_turn, -PI / 4.0), "a left thumb swipe snap-turns")


# Finger curls (index, middle, ring, little) as a Quest 3 reported them while playing.
func _recorded_hand_tests() -> void:
	var hand := HandGestures.Hand.new(true)
	var head := Transform3D(Basis.IDENTITY, HAND_HEAD)
	var seen := func(c: Array, facing := "push", at := RIGHT_REST) -> String:
		hand.reset()
		hand.update(HandPoseSim.joints(true, HandPoseSim.wrist(true, at, facing), HandPoseSim.measured(c[0], c[1], c[2], c[3], "rest")), HAND_HEAD, -1.0, HAND_DT)
		return "fist" if hand.fist else HandGestures.classify_sign(hand, head)
	var wrong := []
	for sample: Array in [["two", [0.0, 0.0, 0.61, 0.64]], ["two", [0.0, 0.01, 0.85, 0.84]], ["two", [0.0, 0.43, 0.91, 1.0]],
			["horns", [0.04, 1.0, 1.0, 0.0]], ["horns", [0.0, 0.82, 0.87, 0.0]], ["horns", [0.0, 0.81, 0.93, 0.0]],
			["palm", [0.4, 0.42, 0.32, 0.13]], ["palm", [0.24, 0.18, 0.28, 0.35]],
			# tapping thumb and middle finger to switch weapons
			["", [0.22, 0.59, 0.5, 0.2]], ["", [0.27, 0.66, 0.51, 0.06]], ["", [0.26, 0.61, 0.54, 0.25]], ["", [0.17, 0.55, 0.48, 0.22]],
			["", [0.22, 0.36, 0.6, 0.58]], ["", [0.3, 0.43, 0.7, 0.66]], ["", [0.36, 0.35, 0.61, 0.62]],
			# a loose index finger on a weapon or joystick
			["fist", [0.57, 0.86, 0.91, 0.91]], ["fist", [0.55, 0.91, 0.97, 0.96]], ["fist", [0.54, 0.74, 0.68, 0.72]]]:
		var got: String = seen.call(sample[1])
		if got != sample[0]:
			wrong.append([sample, got])
	check(wrong.is_empty(), "recorded hands are read correctly (%s)" % [wrong])

	# Joystick: the index finger loosens and tightens while walking
	var g := GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(0, 0, -0.06), 0.15)
	g.grabs.clear()
	var steady := true
	for c: Array in [[0.55, 0.91, 0.97, 0.96, "fold"], [0.46, 0.76, 0.84, 0.78, "index"], [0.52, 0.77, 0.83, 0.8, "rest"], [0.7, 0.95, 0.98, 0.96, "fold"], [0.54, 0.74, 0.68, 0.72, "rest"]]:
		g.left[0] = HandPoseSim.measured(c[0], c[1], c[2], c[3], c[4])
		for i in 20:
			steady = steady and g.frame().move.y > 0.9
	check(steady and g.grabs.is_empty(), "a loosening grip neither drops the joystick nor grabs again")
	g.left[0] = HandPoseSim.measured(0.0, 0.1, 0.35, 0.43, "rest")
	check(g.hold(0.15).last.move == Vector2.ZERO, "opening the hand still stops promptly")

	# Winding up a throw: palm, hand closes through a pinch and a fist while drawing back, opens while pushing
	for equipped in [false, true]:
		g = GestureScript.new()
		g.ctx.spell_in_hand = equipped
		g.right = ["open", "push", RIGHT_REST]
		g.hold(0.12)
		g.right[0] = HandPoseSim.measured(0.68, 0.58, 0.54, 0.42, "index")
		g.move([g.right], Vector3(0, 0, 0.05), 0.06)
		g.right[0] = "fist"
		g.move([g.right], Vector3(0, 0, 0.09), 0.1)
		g.right[0] = "open"
		g.move([g.right], Vector3(0, 0, -0.25), 0.2).hold(0.5)
		check(g.signs == ["palm"] and g.attacks == 0 and g.last.turn == 0.0, "a wound-up throw casts once, not as a pinch (%s, %d)" % [g.signs, g.attacks])
	# A second throw right after the first
	g.move([g.right], Vector3(0, 0, 0.2), 0.3).move([g.right], Vector3(0, 0, -0.2), 0.2)
	check(g.signs.size() == 2, "throws can follow each other quickly")

	g = GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = [HandPoseSim.measured(0.0, 0.01, 0.96, 0.94, "fold"), "push", RIGHT_REST]
	g.hold(0.5)
	g.right[0] = HandPoseSim.measured(0.43, 0.5, 0.88, 0.88, "index")
	g.hold(0.04)
	g.right[0] = "fist"
	g.hold(0.6)
	check(g.attacks == 0 and g.signs.is_empty() and g.cycles.is_empty(), "closing the hand after a sign doesn't cast or switch")

	# A hand resting on its weapon: thumb brushing a bent index finger
	g = GestureScript.new()
	for i in 6:
		g.right = [HandPoseSim.measured(0.41, 0.51, 0.57, 0.54, "index"), "side", RIGHT_REST]
		g.hold(0.2).move([g.right], Vector3(0.1, 0, 0), 0.2)
		if g.last.turn != 0.0:
			break
	check(g.last.turn == 0.0, "a relaxed weapon hand doesn't turn the player")
	g = GestureScript.new()
	g.right = [HandPoseSim.measured(0.02, 0.25, 0.21, 0.1, "rest"), "lap", Vector3(0.1, 1.22, -0.25)]
	g.hold(1.5)
	check(g.g.right.normal.y > 0.5 and g.g.right.normal.z > 0.5 and g.signs.is_empty(), "an upturned palm at the waist doesn't heal")


class HandTestUI:
	var menu := false
	var backs := 0
	func is_menu_visible() -> bool:
		return menu
	func toast(_message: String) -> void:
		pass
	func on_back_or_resume() -> void:
		backs += 1


class HandTestAudio:
	func play_sound(_filename: String, _volume: float = 1.0) -> void:
		pass


class HandTestMonster:
	var dead := false
	var health := 10.0
	var position := Vector3.ZERO
	var bbox := {"min": Vector3.ZERO, "max": Vector3.ZERO}


class HandTestGame:
	var ui := HandTestUI.new()
	var audio := HandTestAudio.new()
	var collision := CollisionWorld.new()
	var camera := Camera3D.new()
	var monsters: Array = []
	var world_ready := true
	var fly_mode := false
	var player_dead := false
	var gun := "AXE"
	var swings := 0
	var hits := 0
	func is_melee_weapon() -> bool:
		return gun == "AXE"
	func current_gun_name() -> String:
		return gun
	func on_xr_swing_started(_strength: float) -> void:
		swings += 1
	func apply_melee_hit(_m, _dir: Vector3) -> void:
		hits += 1


# The same path a headset uses: XRServer hand trackers -> XRRig.poll() / swing.
func _hand_rig_tests() -> void:
	print("\n--- Hand tracking in the XR rig ---")
	var trackers := [HandPoseSim.make_tracker(false), HandPoseSim.make_tracker(true)]
	for t: XRHandTracker in trackers:
		XRServer.add_tracker(t)
	var show := func(i: int, pose: String, facing: String, at: Vector3) -> void:
		HandPoseSim.apply(trackers[i], HandPoseSim.joints(i == 1, HandPoseSim.wrist(i == 1, at, facing), pose))
	var rig := XRRig.new()
	rig.simulated = true
	var game := HandTestGame.new()
	rig.game = game
	root.add_child(rig)
	var weapon := Node3D.new()
	rig.weapon_anchor.add_child(weapon)
	rig.weapon_tip_local = Vector3(0, 0, -45)

	show.call(0, "relaxed", "flat", LEFT_REST)
	show.call(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	check(rig.hand_mode and rig.hand_visuals[1].visible and rig.weapon_anchor.visible,
		"tracked hands take over from the controllers")
	check(rig.right_grip.position.distance_to(gestures_palm(rig)) < 0.08 * XRRig.UNITS_PER_METER,
		"the weapon sits in the fist")

	# A fast sideways swing that loses tracking in the middle, through a monster in front of the player.
	var monster := HandTestMonster.new()
	monster.bbox = {"min": Vector3(-12, 60, -90), "max": Vector3(12, 140, -40)}
	game.monsters = [monster]
	for i in 10:
		rig.poll(HAND_DT, false)
		rig._update_swing(HAND_DT, rig._can_swing(true), rig._can_swing(true))
	for i in 14:
		var at := RIGHT_REST + Vector3(-0.7 * i / 13.0, 0, -0.1)
		if i in [5, 6, 7, 8]:
			HandPoseSim.apply(trackers[1], PackedVector3Array())
		else:
			show.call(1, "fist", "side", at)
		rig.poll(HAND_DT, false)
		rig._update_swing(HAND_DT, rig._can_swing(true), rig._can_swing(true))
	check(game.swings == 1 and game.hits == 1, "a swing survives a tracking dropout and hits once (%d swings, %d hits)" % [game.swings, game.hits])

	game.monsters = []
	show.call(0, "pinch", "flat", LEFT_REST)
	rig.poll(HAND_DT, false)
	show.call(0, "pinch", "flat", LEFT_REST + Vector3(0, 0, -0.1))
	var walking := rig.poll(HAND_DT, false)
	check(walking.move_y < -0.9 and not walking.pause_toggle and rig._stick_ring.visible,
		"the hand joystick reaches the game as forward movement, not as the controller's menu trigger")

	# Aim assist
	var far := HandTestMonster.new()
	far.position = Vector3(60, 100, -600)
	game.monsters = [far]
	check(rig._assist_aim(Vector3(0, 100, 0), Vector3.FORWARD).is_equal_approx(Vector3(60, 0, -600).normalized()),
		"hand-aimed spells bend onto a nearby monster")
	far.position = Vector3(300, 100, -600)
	check(rig._assist_aim(Vector3(0, 100, 0), Vector3.FORWARD) == Vector3.FORWARD, "aim assist ignores monsters well off the line")

	# Signs made with the weapon hand
	game.monsters = []
	game.swings = 0
	show.call(0, "relaxed", "flat", LEFT_REST)
	var thrown := {}
	for equipped in ["AXE", "LIGHTNING"]:
		game.gun = equipped
		for i in 60:
			show.call(1, "open_loose", "push", RIGHT_REST + Vector3(0, 0, 0.12))
			rig.poll(HAND_DT, false)
			rig._update_swing(HAND_DT, rig._can_swing(true), rig._can_swing(true))
		if equipped == "AXE":
			check(not rig.weapon_anchor.visible, "the weapon makes way for a spell charging in its hand")
			check(not rig._can_swing(true), "pushing out a charged spell is not a swing that opens things")
		for i in 20:
			show.call(1, "open_loose", "push", RIGHT_REST + Vector3(0, 0, 0.12 - 0.01 * i))
			var polled := rig.poll(HAND_DT, false)
			if polled.has("cast_spell"):
				thrown[equipped] = polled.cast_spell
	check(thrown.size() == 2 and thrown.AXE.spell == "FIREBALL" and thrown.LIGHTNING.spell == "LIGHTNING" and thrown.AXE.ray[1].z < -0.8,
		"a right palm throws a Fireball, or the equipped spell, where it is pushed")
	rig.gestures.reset()
	for i in 60:
		show.call(1, "fist", "side", RIGHT_REST)
		rig.poll(HAND_DT, false)
	check(not rig._can_swing(true), "bare hands with a spell equipped have no staff to swing")
	game.gun = "AXE"
	check(rig._can_swing(true), "a fist holding a weapon can swing again after casting")

	# Menu
	game.ui.menu = true
	show.call(0, "relaxed", "flat", LEFT_REST)
	rig.poll(HAND_DT, true)
	show.call(0, "open", "face", Vector3(-0.1, 1.5, -0.4))
	for i in 70:
		rig.poll(HAND_DT, true)
	check(game.ui.backs == 1, "the open palm goes back / resumes from the menu")
	game.ui.menu = false

	# Handing over to controllers
	for t: XRHandTracker in trackers:
		HandPoseSim.apply(t, PackedVector3Array())
	for i in 60:
		rig.poll(HAND_DT, false)
	check(rig.hand_mode and not rig.hand_visuals[0].visible and not rig.weapon_anchor.visible,
		"hands out of view hide until they return")
	var controller := XRControllerTracker.new()
	controller.type = XRServer.TRACKER_CONTROLLER
	controller.name = &"right_hand"
	controller.profile = "/interaction_profiles/oculus/touch_controller"
	XRServer.add_tracker(controller)
	controller.set_pose("grip", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode and rig.weapon_anchor.visible, "picking a controller up switches back to it")
	game.gun = "LIGHTNING"
	check(rig._can_swing(true), "a controller can swing a spell staff")
	game.gun = "AXE"
	show.call(1, "fist", "side", RIGHT_REST)
	(trackers[1] as XRHandTracker).hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNKNOWN
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode, "finger data from a held controller isn't mistaken for a bare hand")
	XRServer.remove_tracker(controller)
	show.call(1, "fist", "side", RIGHT_REST)
	rig.gestures_enabled = false
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode, "the Hand Gestures option turns gestures off")

	# Always Show Hands, with the hands and then a controller while gestures are off
	rig.simulated = false
	for i in 30:
		rig.poll(HAND_DT, false)
	check(rig.hand_visuals[1].visible, "hands are shown without gestures by default")
	show.call(1, "pinch", "flat", RIGHT_REST)
	var idle := rig.poll(HAND_DT, false)
	check(rig.hand_visuals[1].visible and not rig.hand_visuals[0].visible and not rig.hand_mode
		and not idle.attack and rig.gestures.right.pinch == HandGestures.Pinch.NONE,
		"Always Show Hands draws tracked hands without acting on their gestures")
	HandPoseSim.apply(trackers[1], PackedVector3Array())
	for i in 30:
		rig.poll(HAND_DT, false)
	check(not rig.hand_visuals[1].visible, "a shown hand hides when tracking is lost")
	XRServer.add_tracker(controller)
	for gestures_on in [false, true]:
		rig.gestures_enabled = gestures_on
		var held := Transform3D(Basis.from_euler(Vector3(0.5, 0.3, -0.2)), Vector3(0.3, 1.1, -0.5) * XRRig.UNITS_PER_METER)
		rig.right_grip.transform = held
		rig.poll(HAND_DT, false)
		var fit := HandGestures.grip_transform(rig._shown_hands[1], XRRig.HAND_WEAPON_TILT)
		fit.origin *= XRRig.UNITS_PER_METER
		check(rig.hand_visuals[1].visible and rig._shown_hands[1].fist and not rig.hand_mode and fit.is_equal_approx(held),
			"a fist closes around a held controller (gestures %s)" % ("on" if gestures_on else "off"))
	rig.always_show_hands = false
	rig.poll(HAND_DT, false)
	check(not rig.hand_visuals[1].visible, "turning Always Show Hands off hides them again")
	XRServer.remove_tracker(controller)

	rig.free()
	game.camera.free()
	for t: XRHandTracker in trackers:
		XRServer.remove_tracker(t)


func gestures_palm(rig: XRRig) -> Vector3:
	return rig.gestures.right.palm * XRRig.UNITS_PER_METER


func _hand_action_map_test() -> void:
	var map: OpenXRActionMap = load("res://openxr_action_map.tres")
	var bound := {}
	for profile: OpenXRInteractionProfile in map.interaction_profiles:
		if profile.interaction_profile_path == XRRig.HAND_PROFILE:
			for b: OpenXRIPBinding in profile.bindings:
				bound[b.binding_path] = b.action.resource_name
	var complete := true
	for name: String in XRRig.MICROGESTURES:
		var input: String = "tap_thumb" if name == "thumb_tap" else name
		for side in ["left", "right"]:
			complete = complete and bound.get("/user/hand/%s/input/%s_meta/click" % [side, input]) == name
	check(complete, "Meta microgestures are bound for both hands")


func _loot_pull_and_sign_spell_tests() -> void:
	print("\n--- Loot pull and spell signs ---")
	var game := HandSpellTestGame.new()
	game.fx = PickupTestEffects.new()
	game.audio = PickupTestAudio.new()
	game.ui = PickupTestUI.new()
	game.camera = Camera3D.new()
	for child in [game.fx, game.audio, game.ui, game.camera]:
		game.add_child(child)
	game.ui.minimap = Minimap.new()
	game.ui.minimap.game = game
	game.camera.position = Vector3(0, 100, 0)
	var item := Node3D.new()
	game.add_child(item)
	item.position = Vector3(0, 40, -400)
	game.add_pickup(item, item.position, "COIN", Game.PICKUP_DEFINITIONS.COIN)
	game.ui.minimap._index_entities()
	check(not game.pull_loot(game.camera.position, Vector3.RIGHT), "reaching the wrong way pulls nothing")
	check(game.pull_loot(game.camera.position, Vector3(0, -0.15, -1).normalized()), "reaching towards loot pulls it")
	for i in 20:
		game._update_pickups(HAND_DT, game.camera.position)
	check(game.active_pickups.size() == 1 and item.position.z > -400.0 and game.player_stats.xp == 0
		and game.capture_world_state().dr.size() == 1, "loot in flight isn't collected yet and is still saved")
	for i in 200:
		game._update_pickups(HAND_DT, game.camera.position)
	check(game.active_pickups.is_empty() and game.player_stats.xp == 10
		and game.ui.minimap._pickup_cells.is_empty(), "pulled loot is collected once and leaves the minimap")

	game.current_gun_index = 0
	var ray := [Vector3(1, 2, 3), Vector3.LEFT]
	game.cast_sign_spell("FIREBALL", ray)
	check(game.launched == [["FIREBALL", ray]] and game.spell_counts.FIREBALL == 4 and game.current_gun_name() == "AXE",
		"a sign casts along the hand and keeps the weapon equipped")
	game.spell_counts.FIREBALL = 0
	var texts: Array[String] = (game.fx as PickupTestEffects).texts
	var sounds: Array[String] = (game.audio as PickupTestAudio).sounds
	texts.clear()
	sounds.clear()
	game.cast_sign_spell("FIREBALL", ray)
	check(texts.is_empty() and sounds == ["buttonselect111.wav"], "an empty spell only plays the dry click (%s, %s)" % [texts, sounds])
	game.cast_sign_spell("HEALING", ray)
	check(game.launched.size() == 1 and game.spell_counts.FIREBALL == 0 and game.spell_counts.HEALING == 5,
		"empty spells don't cast and healing isn't wasted at full health")
	check(texts == ["HEALTH ALREADY FULL"], "healing at full health says why (%s)" % [texts])
	game.ui.minimap.free()
	game.free()


class HandSpellTestGame:
	extends PickupTestGame
	var launched: Array = []

	func launch_projectile(type: String, ray: Array = []) -> void:
		launched.append([type, ray])


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _instance_parameter(instance: GeometryInstance3D, parameter: StringName) -> Variant:
	if Materials.uses_material_uniforms():
		return (instance.material_override as ShaderMaterial).get_shader_parameter(parameter)
	return instance.get_instance_shader_parameter(parameter)


# Hand path (relative to the head) moving `meters` along X over `seconds` with an eased (sine)
# speed profile, padded with a short rest before and after.
func _swing_path(meters: float, seconds: float, dt: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in 10:
		out.append(Vector3.ZERO)
	var n := maxi(1, roundi(seconds / dt))
	for i in n + 1:
		var k := 0.5 - 0.5 * cos(PI * float(i) / n)
		out.append(Vector3(meters * k * XRRig.UNITS_PER_METER, 0, 0))
	for i in 20:
		out.append(out[out.size() - 1])
	return out


# Runs a hand path through the same smoothing + state machine XRRig uses and counts swing sounds.
func _count_swings(path: PackedVector3Array, dt: float) -> int:
	var state := XRRig.new_swing_state()
	var speed := 0.0
	var starts := 0
	for i in range(1, path.size()):
		speed = XRRig.smooth_speed(speed, (path[i] - path[i - 1]).length() / dt, dt)
		if XRRig.swing_step(state, speed, dt) == "start":
			starts += 1
	return starts
