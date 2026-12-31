# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# The hero: health, death, levelling, weapon selection and movement.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


func test_damage_kills_once_and_respawns_at_the_entrance() -> void:
	var game := Fakes.dungeon_game(root)
	game.player_start_pos = Vector3(500, 128, 500)
	game.damage_player(30.0)
	check_eq(game.player_stats.health, 70.0, "damage comes off health")
	game.damage_player(500.0)
	check(game.player_stats.health == 0.0 and game.player_dead and game.ui._death.visible,
		"an overkill hit leaves the hero dead at zero health on the death screen")
	game.player_death_timer = 1.0
	game.damage_player(10.0)
	check_eq(game.player_death_timer, 1.0, "hitting a dead hero doesn't restart the respawn delay")
	game.heal_player("full")
	check_eq(game.player_stats.health, 0.0, "healing doesn't revive a dead hero")
	game.trigger_weapon_attack()
	game.cast_sign_spell("FIREBALL", [Vector3.ZERO, Vector3.FORWARD])
	check(not game.is_weapon_attacking and game.launched.is_empty(), "a dead hero can't attack or cast")

	game.player_stats.xp = 120
	game.velocity = Vector3(300, -900, 0)
	game.respawn_player()
	check(not game.player_dead and not game.ui._death.visible and game.player_stats.health == 100.0,
		"respawning restores full health and hides the death screen")
	check(game.camera.position == game.player_start_pos and game.velocity == Vector3.ZERO,
		"respawning returns to the dungeon entrance at rest")
	check_eq(game.player_stats.xp, 120, "respawning keeps experience")
	game.free()


func test_god_mode_blocks_damage() -> void:
	var game := Fakes.dungeon_game(root)
	game.toggle_god_mode()
	game.damage_player(1000.0)
	check(game.player_stats.health == 100.0 and not game.player_dead, "god mode ignores damage")
	game.toggle_god_mode()
	game.damage_player(10.0)
	check_eq(game.player_stats.health, 90.0, "switching god mode off makes the hero mortal again")
	game.free()


func test_healing_stops_at_max_health() -> void:
	var game := Fakes.dungeon_game(root)
	game.player_stats.health = 50.0
	game.heal_player(20)
	check_eq(game.player_stats.health, 70.0, "healing adds health")
	game.heal_player(500)
	check_eq(game.player_stats.health, 100.0, "healing never exceeds max health")
	game.player_stats.health = 1.0
	game.heal_player("full")
	check_eq(game.player_stats.health, 100.0, "a full heal restores everything")
	game.free()


func test_levelling_up() -> void:
	var game := Fakes.dungeon_game(root)
	game.add_player_xp(499)
	check_eq(game.player_stats.level, 1, "one point short doesn't level up")
	game.player_stats.health = 5.0
	game.add_player_xp(11)
	check(game.player_stats.level == 2 and game.player_stats.xp == 10, "leftover experience carries into the next level")
	check(game.player_stats.maxHealth == 110 and game.player_stats.health == 110.0, "a level grants 10 max health and a full heal")
	check_eq(game.player_stats.nextXp, 675, "the next level costs 35% more")
	check("LEVEL UP! LVL 2" in game.fx.texts, "levelling up is announced")
	game.add_player_xp(675 + 911)
	check(game.player_stats.level == 4 and game.player_stats.xp == 10 and game.player_stats.maxHealth == 130,
		"one large reward can grant several levels")
	game.free()


func test_cycling_weapons_skips_locked_ones() -> void:
	var game := Fakes.dungeon_game(root)
	game.unlocked_weapons = ["AXE", "ICESWORD", "FIREBALL"]
	var order: Array = []
	for i in 3:
		game.cycle_weapon(1)
		order.append(game.current_gun_name())
	check_eq(order, ["ICESWORD", "FIREBALL", "AXE"], "cycling forward visits only unlocked weapons and wraps")
	game.cycle_weapon(-1)
	check_eq(game.current_gun_name(), "FIREBALL", "cycling backward wraps the other way")
	check(game.gun_mesh != null, "spells are held as a staff")
	game.unlocked_weapons = ["AXE"]
	game.current_gun_index = 0
	game.cycle_weapon(1)
	check_eq(game.current_gun_name(), "AXE", "cycling with a single weapon keeps it")
	game.free()


func test_every_weapon_can_be_held_and_later_ones_hit_harder() -> void:
	var game := Fakes.dungeon_game(root)
	var missing: Array = []
	for i in Game.PLAYER_GUNS.size():
		game.current_gun_index = i
		game.update_weapon_mesh()
		if game.gun_mesh == null or not Game.WEAPON_DAMAGE.has(Game.PLAYER_GUNS[i]):
			missing.append(Game.PLAYER_GUNS[i])
	check_none(missing, "every weapon and spell has a held model and a damage value")
	var melee: Array = ["AXE"] + DungeonGenerator.WEAPON_PROGRESSION
	var weaker: Array = []
	for i in range(1, melee.size()):
		if Game.WEAPON_DAMAGE[melee[i]] <= Game.WEAPON_DAMAGE[melee[i - 1]]:
			weaker.append(melee[i])
	check_none(weaker, "each weapon in the unlock order hits harder than the one before")
	game.free()


func test_hud_shows_when_a_spell_runs_out() -> void:
	var game := Fakes.dungeon_game(root)
	var ui := game.ui
	var shown := func() -> Array:
		game.update_player_hud()
		return [ui._gun_text.text, ui._gun_text.get_theme_color("font_color")]
	check_eq(shown.call(), ["AXE", GameUI.WEAPON_READY], "a melee weapon is always ready")
	game.current_gun_index = Game.PLAYER_GUNS.find("FIREBALL")
	check_eq(shown.call(), ["FIREBALL (5)", GameUI.WEAPON_READY], "a spell shows its charges")
	game.spell_counts["FIREBALL"] = 0
	check_eq(shown.call(), ["FIREBALL (0)", GameUI.SPELL_EMPTY], "a depleted spell is shown as empty")
	game.current_gun_index = 0
	check_eq(shown.call(), ["AXE", GameUI.WEAPON_READY], "switching to melee clears the empty state")
	game.free()


func test_walking_jumping_and_walls() -> void:
	var game := Fakes.dungeon_game(root)
	add_quad(game.collision, Vector3(-500, 0, -500), Vector3(1000, 0, 0), Vector3(0, 0, 1000))
	add_quad(game.collision, Vector3(-500, 0, -200), Vector3(1000, 0, 0), Vector3(0, 400, 0))
	game.collision.build_grid()
	game._update_fall_recovery_y()
	for i in 30:
		game._update_player_movement(1.0 / 60, {})
	check(game.is_grounded and absf(game.camera.position.y - 100.0) < 1.0, "the hero stands on the floor")
	game.jump_requested = true
	var peak := 0.0
	for i in 60:
		game._update_player_movement(1.0 / 60, {})
		peak = maxf(peak, game.camera.position.y)
	check(peak > 160.0 and game.is_grounded, "a jump clears 60 units and lands again (peak %.0f)" % peak)
	game.move_forward = true
	for i in 30:
		game._update_player_movement(1.0 / 60, {})
	var walked := -game.camera.position.z
	game.is_sprinting = true
	for i in 120:
		game._update_player_movement(1.0 / 60, {})
	check(walked > 50.0 and game.camera.position.z > -200.0 + CollisionWorld.CAPSULE_RADIUS - 1.0,
		"walking forward moves, and sprinting into a wall stops at it (z %.1f)" % game.camera.position.z)
	game.free()


func test_falling_out_of_the_map_returns_to_the_start() -> void:
	var game := Fakes.dungeon_game(root)
	var camera := game.camera
	game.player_start_pos = Vector3(500, 128, 500)
	game.collision.add_triangle(Vector3(0, -2000, 0), Vector3(0, -2000, 100), Vector3(100, -2000, 0))
	game._update_fall_recovery_y()
	check_eq(game.fall_recovery_y, -3000.0, "the threshold follows the lowest triangle")
	var box := CollisionWorld.Box.new()
	box.expand(Vector3(0, -2500, 0))
	box.expand(Vector3(100, -2400, 100))
	game.collision.boxes.append(box)
	game._update_fall_recovery_y()
	check_eq(game.fall_recovery_y, -3500.0, "the threshold includes model boxes")
	camera.position = Vector3(0, game.fall_recovery_y, 0)
	check(not game._recover_player_if_fallen(), "standing exactly at the threshold is fine")

	camera.position.y -= 1.0
	game.velocity = Vector3(10, -2000, 20)
	game.is_grounded = true
	game.jump_requested = true
	game.player_stats.health = 37.0
	game._update_player_movement(0.1, {})
	check(camera.position == game.player_start_pos and game.velocity == Vector3.ZERO and not game.is_grounded
		and not game.jump_requested, "a fallen hero returns to the start at rest")
	check_eq(game.player_stats.health, 37.0, "falling out neither hurts nor heals")
	for flying in [false, true]:
		game.fly_mode = flying
		camera.position = Vector3(0, game.fall_recovery_y + 1.0, 0)
		game.velocity = Vector3(0, -500, 0)
		game._update_player_movement(0.1, {})
		check(camera.position == game.player_start_pos, "crossing the threshold recovers in the same frame (fly %s)" % flying)
	game.free()
