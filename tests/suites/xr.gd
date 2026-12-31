# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# VR controllers: swinging weapons, locomotion and the WebXR session.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


func test_weapon_points_out_of_the_fist() -> void:
	var axe_def := models().get_model_by_name("AXE")
	var axe := MD2Model.load_for_def(axe_def)
	var fit := XRRig.weapon_fit(axe, axe_def.name, axe_def.scale)
	var tip: Vector3 = fit.tip
	var pommel: Vector3 = fit.pommel
	check(tip.z < -20.0 and Vector2(tip.x, tip.y).length() < 0.5,
		"XR weapon tip points along grip -Z (%s)" % tip)
	check(pommel.z > 0.0 and Vector2(pommel.x, pommel.y).length() < 0.5,
		"XR weapon pommel sits behind the hand (%s)" % pommel)


func test_held_weapon_is_still_and_independent() -> void:
	var axe_def := models().get_model_by_name("AXE")
	var axe := MD2Model.load_for_def(axe_def)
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


func test_only_real_swings_count() -> void:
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


func test_blade_hits_what_it_sweeps_through() -> void:
	var bmin := Vector3(-20, 0, -20)
	var bmax := Vector3(20, 80, 20)
	check(XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-60, 40, 0), Vector3(-10, 40, 0), Vector3(-10, 40, 0)),
		"blade inside monster box hits")
	check(XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-60, 40, 0), Vector3(-10, 40, 40), Vector3(-10, 40, -40)),
		"tip sweep through box hits")
	check(not XRRig.blade_hits_box(bmin, bmax, 0.0, Vector3(-90, 40, 0), Vector3(-40, 40, 0), Vector3(-40, 50, 0)),
		"blade outside box misses")
	check(XRRig.blade_hits_box(bmin, bmax, 10.0, Vector3(-90, 40, 0), Vector3(-25, 40, 0), Vector3(-25, 40, 0)),
		"blade near (but not inside) box hits when padded")


func test_gamepad_and_vr_input_merge() -> void:
	var merged := XRRig.merge_input({"move_x": 0.5, "jump": false, "look_x": 0.4}, {"move_x": 0.8, "jump": true, "turn": 0.3})
	check_eq(merged, {"move_x": 1.0, "jump": true, "look_x": 0.4, "turn": 0.3}, "axes add up to at most 1, and either device's buttons work")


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


func test_swings_open_doors_and_containers() -> void:
	var game := Fakes.dungeon_game(root)
	var rig := XRRig.new()
	rig.simulated = true
	rig.game = game
	root.add_child(rig)
	rig.weapon_anchor.add_child(Node3D.new())
	game.xr_rig = rig

	# Chest ahead (-Z), barrel to the right (+X); a door55-sized door behind (+Z).
	Fakes.place(game, "cdoorclosedchest", Vector3(0, 0, -100))
	Fakes.place(game, "cdoorclosedbarrel", Vector3(100, 0, 0))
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

	game.xr_rig = null
	rig.free()
	game.free()


class _XRTestMenu:
	func is_menu_visible() -> bool:
		return false


func test_webxr_session_swaps_the_ui_and_restores_it() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var ui := GameUI.new()
	host.add_child(ui)
	check(ui._btn_webxr == null, "VR menu button only exists in the web build")
	ui.set_webxr_state("Enter VR", true)
	var original_font: Font = ui._menu_original_fonts[ui._btn_new]
	ui._prepare_web_menu_font()
	await tree.process_frame
	await tree.process_frame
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
		await tree.process_frame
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
		await tree.process_frame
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


func test_webxr_controllers_use_their_own_input_names() -> void:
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


func test_stick_movement_coasts_to_a_complete_stop() -> void:
	var tracker := XRControllerTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.name = &"test_locomotion_left_hand"
	XRServer.add_tracker(tracker)
	var rig := XRRig.new()
	rig.simulated = true
	rig.game = {"ui": _XRTestMenu.new(), "world_ready": true, "fly_mode": false}
	root.add_child(rig)
	rig.left_hand.tracker = tracker.name
	var player := Fakes.dungeon_game(root)
	player.xr_rig = rig
	player.fall_recovery_y = -100000.0
	var resting := [Vector2.ZERO, Vector2(0.1, 0), Vector2(0, -0.12), Vector2(0.1, 0.1), Vector2(0.15, 0)] # worn stick
	for web in [false, true]:
		rig.webxr = web
		var stick := "thumbstick" if web else "primary"
		for flying in [false, true]:
			player.fly_mode = flying
			rig.game.fly_mode = flying
			for fps: int in [36, 72, 120]:
				var where := "(web %s, fly %s, %d Hz)" % [web, flying, fps]
				var dt := 1.0 / fps
				player.camera.position = Vector3(0, 1000, 0)
				player.velocity = Vector3.ZERO
				tracker.set_input(stick, Vector2(0.6, 0))
				player._update_player_movement(dt, rig.poll(dt, false))
				check(player.velocity.x > 0.0, "a pushed stick moves " + where)
				player.velocity = Vector3(180, 120, -80)
				var stopped_at := Vector3.INF
				var drifted := false
				for frame in fps * 3:
					tracker.set_input(stick, resting[frame % resting.size()])
					player._update_player_movement(dt, rig.poll(dt, false))
					if frame == 0:
						var damp := pow(0.01 if flying else 0.001, dt)
						check(is_equal_approx(player.velocity.x, 180.0 * damp) and is_equal_approx(player.velocity.z, -80.0 * damp)
							and player.velocity.y > 0.0, "letting go coasts instead of stopping dead " + where)
					elif frame == fps * 2:
						stopped_at = player.camera.position
					elif frame > fps * 2:
						drifted = drifted or player.camera.position.x != stopped_at.x or player.camera.position.z != stopped_at.z
				check(player.velocity.x == 0.0 and player.velocity.z == 0.0 and not drifted,
					"within two seconds it is completely still, despite stick drift " + where)
		tracker.set_input(stick, Vector2(0.16, 0))
		var slow: float = rig.poll(0.016, false).move_x
		tracker.set_input(stick, Vector2(1, 0))
		check(slow > 0.0 and slow < 0.02 and is_equal_approx(rig.poll(0.016, false).move_x, 1.0),
			"the stick ramps from nothing at the dead zone to full speed")
	player.xr_rig = null
	for flying in [false, true]:
		player.fly_mode = flying
		player.velocity = Vector3(180, 0, 0)
		player._update_player_movement(0.016, {})
		check(player.velocity.x > 0.0 and player.velocity.x < 180.0, "desktop movement coasts too (fly %s)" % flying)
	player.free()
	rig.free()
	XRServer.remove_tracker(tracker)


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
