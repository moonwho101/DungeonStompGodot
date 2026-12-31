# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# The Generate Dungeon menu, its saved settings and the seed display.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


func _open_menu(game: Game) -> GameUI:
	game.ui.show_menu(true)
	game.ui._on_open_generator()
	return game.ui


func _type_seed(ui: GameUI, text: String) -> void:
	ui._gen_seed.text = text
	ui._gen_seed.text_changed.emit(text)


func _press_key(ui: GameUI, key: String) -> void:
	(ui._views["seed_keypad"].find_child("SeedKey" + key, true, false) as Button).pressed.emit()


func _saved(game: Game) -> Variant:
	return game.storage_get(Game.GEN_OPTS_KEY)


func test_seed_placeholder_fits() -> void:
	var game := Fakes.dungeon_game(root)
	var edit := _open_menu(game)._gen_seed
	await tree.process_frame
	await tree.process_frame
	var style := edit.get_theme_stylebox("normal")
	var width := edit.size.x - style.get_margin(SIDE_LEFT) - style.get_margin(SIDE_RIGHT)
	check(width >= edit.get_theme_font("font").get_string_size(edit.placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		edit.get_theme_font_size("font_size")).x, "the seed field fits its whole placeholder")
	game.free()


func test_settings_are_saved_and_restored() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := _open_menu(game)
	ui._gen_size.value = 150
	_type_seed(ui, "settings test")
	ui._gen_weapon_progression.button_pressed = true
	ui._on_back()
	var chosen := {"numObjectsToPlace": 150, "seed": "settings test", "weaponProgression": true}
	check_eq(game.gen_options, chosen, "editing and backing out applies every setting")
	ui._on_open_generator()
	check(ui._gen_size.value == 150 and ui._gen_seed.text == "settings test" and ui._gen_weapon_progression.button_pressed,
		"reopening the menu shows the chosen settings")

	var old_run := {"dungeonGenerationOptions": {"numObjectsToPlace": 225, "seed": "old", "weaponProgression": false}}
	var restored := Game.new()
	restored.restore_generation_options(_saved(game), old_run)
	check_eq(restored.gen_options, chosen, "settings survive the save file and take precedence over an older run's")
	restored.restore_generation_options(null, old_run)
	check_eq(restored.gen_options, old_run.dungeonGenerationOptions, "without saved settings an older run's are used")
	restored.set_generation_options({"seed": "partial"})
	restored.set_generation_options({"numObjectsToPlace": 9999, "weaponProgression": "yes"})
	check_eq(restored.gen_options, {"numObjectsToPlace": 600, "seed": "partial", "weaponProgression": false},
		"partial updates keep the rest; sizes are clamped and wrong types ignored")
	restored.free()
	game.free()


func test_clearing_the_seed() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := _open_menu(game)
	_type_seed(ui, "abc")
	check(not ui._btn_seed_clear.disabled, "a seed can be cleared")
	ui._btn_seed_clear.pressed.emit()
	check(ui._gen_seed.text == "" and game.gen_options.seed == null and _saved(game).seed == null,
		"clearing goes back to random generation and saves it")
	check(ui._btn_seed_clear.disabled, "there is nothing left to clear")
	ui._on_back()
	ui._on_open_generator()
	check_eq(ui._gen_seed.text, "", "the seed stays empty after reopening the menu")
	game.free()


func test_number_pad() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := _open_menu(game)
	ui._on_open_seed_keypad()
	_press_key(ui, "1")
	_press_key(ui, "0")
	check(ui._gen_seed.text == "10" and ui._gen_seed_display.text == "10" and _saved(game).seed == "10", "digits enter and save a seed")
	_press_key(ui, "Backspace")
	check(ui._gen_seed.text == "1" and _saved(game).seed == "1", "backspace removes the last digit")
	ui._on_back()
	check(ui._current_view == "generator" and ui._gen_seed.text == "1", "closing the pad returns to the menu with the seed")
	_type_seed(ui, "a".repeat(32))
	ui._on_open_seed_keypad()
	_press_key(ui, "2")
	check_eq(ui._gen_seed.text, "a".repeat(32), "the pad respects the seed length limit")
	_press_key(ui, "Clear")
	_press_key(ui, "Backspace")
	check(ui._gen_seed.text == "" and _saved(game).seed == null, "clearing the pad goes back to random generation")
	game.free()


func test_reusing_the_current_seed() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := _open_menu(game)
	ui.set_current_seed("00042")
	check(ui._gen_current_seed.text == "00042" and ui._gen_current_row.visible and ui._gen_seed.text == ""
		and ui._current_seed.text == "Seed: 00042", "both menus show this dungeon's seed without choosing it")
	ui._btn_use_seed.pressed.emit()
	check(ui._gen_seed.text == "00042" and _saved(game).seed == "00042", "using it fills in and saves the exact text")
	check(not ui._btn_seed_clear.disabled, "using the current seed makes it clearable")
	ui.set_current_seed("")
	check(not ui._gen_current_row.visible and ui._gen_seed.text == "00042" and ui._current_seed.text == "Seed: Unavailable",
		"an unknown current seed is hidden and leaves the chosen seed alone")
	game.free()


func test_reset_restores_defaults() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := _open_menu(game)
	ui._gen_size.value = 400
	_type_seed(ui, "abc")
	ui._gen_weapon_progression.button_pressed = true
	ui._btn_gen_reset.pressed.emit()
	check(ui._gen_size.value == 225 and ui._gen_size_val.text == "225" and ui._gen_seed.text == ""
		and not ui._gen_weapon_progression.button_pressed, "reset shows the defaults")
	check(game.gen_options == Game.DEFAULT_GEN_OPTIONS and _saved(game).seed == null, "reset saves the defaults")
	check(ui._btn_seed_clear.disabled, "reset leaves no seed to clear")
	game.free()


func test_random_dungeons_record_a_seed_that_recreates_them() -> void:
	var game := Fakes.dungeon_game(root)
	var map_text := game._generate_map_text({"numObjectsToPlace": 150, "seed": null})
	var random_seed := game.current_map_seed
	check(random_seed != "" and game.gen_options.seed == null, "a random dungeon records its seed but doesn't choose it for the next one")
	check(map_text == DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": random_seed, "dungeonDepth": 1}),
		"the recorded seed recreates the dungeon")
	var saved := {"currentMapSeed": random_seed, "world": {"k": Game.hash_string(map_text)}}
	check_eq(Game.saved_map_seed(saved, map_text), random_seed, "a saved run remembers its dungeon's seed")
	check(Game.saved_map_seed(saved, map_text + "different") == "" and Game.saved_map_seed({"world": saved.world}, map_text) == "",
		"mismatched and older saves have no known seed")
	game.free()
