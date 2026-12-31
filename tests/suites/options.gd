# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Options that are saved between sessions.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


class FakeRefreshXR:
	var rates: Array = []
	var display_refresh_rate := 72.0
	var render_target_size_multiplier := 0.85
	func get_available_display_refresh_rates() -> Array:
		return rates
	func get_render_target_size() -> Vector2:
		return Vector2(100, 100)


func test_performance_arguments() -> void:
	var accepted: Array = []
	for args in [
		["--perf-disable=glare"], ["--perf-scale=1.0"],
		["--perf-test", "--perf-disable=all"], ["--perf-test", "--perf-scale=nan"],
		["--perf-test", "--perf-scale=0"], ["--perf-test", "--perf-scale=1.2"],
		["--perf-test", "--perf-unknown"], ["--perf-test", "--perf-scale=1.0", "--perf-scale=1.1"],
		["--perf-test", "--perf-disable=glare", "--perf-disable=lamp-lights"],
	]:
		if Game.parse_performance_options(PackedStringArray(args)).error == "":
			accepted.append(args)
	check_none(accepted, "invalid, duplicate and stray performance arguments are rejected")
	var options := Game.parse_performance_options(PackedStringArray(["--autostart", "--perf-scale=1.1", "--perf-test"]))
	check(options.error == "" and options.enabled and is_equal_approx(options.render_scale, 1.1), "valid ones work in any order")


func test_disabling_normal_maps_for_a_performance_run_sticks() -> void:
	var game := Fakes.dungeon_game(root)
	game.performance_options = Game.parse_performance_options(PackedStringArray(["--perf-test", "--perf-disable=normal-maps"]))
	game.set_normal_maps_enabled(true)
	check(not game.normal_maps_enabled, "the option can't switch them back on")
	Materials.set_normal_maps_enabled(true)
	game.free()


func test_headset_defaults() -> void:
	var wrong: Array = []
	for expected: Array in [[0.85, 72, ["Quest 2", "Meta Quest Pro", "  META QUEST 2  ", "unknown"]],
			[1.0, 90, ["Quest 3", "Meta Quest 3S", "  META QUEST 3S  "]]]:
		for device: String in expected[2]:
			if not is_equal_approx(Game.default_xr_resolution(device), expected[0]) or Game.default_xr_refresh_rate(device) != expected[1]:
				wrong.append(device)
	check_none(wrong, "Quest 3 models default to full resolution at 90 Hz, everything else to 0.85x at 72 Hz")


func test_xr_graphics_load_and_reject_bad_values() -> void:
	var game := Game.new()
	var device := OS.get_model_name()
	var manual := func() -> Array: return [game.xr_resolution_scale, game.xr_msaa, game.xr_refresh_rate, game.xr_spotlights]
	game.load_xr_graphics_options({"xrResolutionAuto": false, "xrResolutionScale": 1.15, "xrMsaa": 2, "xrRefreshRate": 80, "xrSpotlights": true})
	check(not game.xr_graphics_auto and is_equal_approx(game.selected_xr_resolution(), 1.15) and game.selected_xr_msaa() == Viewport.MSAA_4X
		and game.selected_xr_refresh_rate() == 80 and game.selected_xr_spotlights(), "manual settings are restored and used")
	var chosen: Array = manual.call()
	game.load_xr_graphics_options({"xrResolutionScale": 3.0, "xrMsaa": 9, "xrRefreshRate": 73, "xrSpotlights": 1})
	check_eq(manual.call(), chosen, "impossible saved values are ignored")
	game.load_xr_graphics_options({"xrGraphicsAuto": true, "xrResolutionAuto": false})
	check(game.selected_xr_resolution() == Game.default_xr_resolution(device) and game.selected_xr_msaa() == Game.default_xr_msaa(device)
		and game.selected_xr_refresh_rate() == Game.default_xr_refresh_rate(device) and game.selected_xr_spotlights() == Game.default_xr_spotlights(device),
		"Auto uses the headset's defaults")
	check_eq(manual.call(), chosen, "Auto remembers the manual settings")
	game.free()


func test_refresh_rate_falls_back_to_a_supported_one() -> void:
	var rig := XRRig.new()
	var xr := FakeRefreshXR.new()
	rig.refresh_rate = 96.0
	xr.rates = [72.0, 90.0, 120.0]
	rig._apply_refresh_rate(xr)
	check_eq(xr.display_refresh_rate, 90.0, "an unsupported rate picks the highest supported one below it")
	rig.refresh_rate = 72.0
	xr.rates = [80.0, 90.0]
	rig._apply_refresh_rate(xr)
	check_eq(xr.display_refresh_rate, 90.0, "with none below it, the runtime's rate is kept")
	rig.free()


func test_vr_graphics_menu() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := game.ui
	var device := OS.get_model_name()
	game.load_xr_graphics_options({"xrGraphicsAuto": true, "xrResolutionScale": 1.15, "xrMsaa": 2, "xrRefreshRate": 80, "xrSpotlights": true})
	ui.sync_options()
	check(ui._xr_spotlights.disabled and not ui._xr_scale.editable and not ui._xr_msaa.editable and not ui._xr_refresh.editable
		and is_equal_approx(ui._xr_scale.value, Game.default_xr_resolution(device)) and int(ui._xr_msaa.value) == Game.default_xr_msaa(device)
		and Game.XR_REFRESH_RATES[int(ui._xr_refresh.value)] == Game.default_xr_refresh_rate(device)
		and ui._xr_spotlights.button_pressed == Game.default_xr_spotlights(device), "Auto shows the headset's defaults and locks them")
	ui._xr_auto.button_pressed = false
	check(not ui._xr_spotlights.disabled and ui._xr_scale.editable and ui._xr_msaa.editable and ui._xr_refresh.editable
		and is_equal_approx(ui._xr_scale.value, 1.15) and int(ui._xr_msaa.value) == Viewport.MSAA_4X
		and Game.XR_REFRESH_RATES[int(ui._xr_refresh.value)] == 80 and ui._xr_spotlights.button_pressed, "switching Auto off brings the manual settings back")
	ui._xr_refresh.value = Game.XR_REFRESH_RATES.find(96)
	ui._xr_spotlights.button_pressed = false
	ui._opt_show_hands.button_pressed = false

	var restored := Game.new()
	var saved: Dictionary = game.storage_get(Game.GAME_OPTS_KEY)
	restored.load_xr_graphics_options(saved)
	check(not restored.xr_graphics_auto and restored.xr_refresh_rate == 96 and is_equal_approx(restored.xr_resolution_scale, 1.15)
		and not restored.xr_spotlights and saved.alwaysShowHands == false, "changes made in the menu survive the options file")
	restored.free()
	game.free()


func test_sky_can_be_switched_off() -> void:
	var game := Game.new()
	game.environment = Environment.new()
	game.environment.background_mode = Environment.BG_COLOR
	game.set_sky_enabled(game.sky_enabled)
	check(game.environment.background_mode == Environment.BG_SKY and game.environment.sky != null,
		"turning the sky on shows the SpaceSky backdrop")
	game.set_sky_enabled(false)
	check(game.environment.background_mode == Environment.BG_COLOR and game.environment.sky == null
		and game.environment.fog_aerial_perspective == 0.0, "turning the sky off restores the flat background and fog")
	game.free()
