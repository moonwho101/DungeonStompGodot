# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Fighting: melee hits, spells in flight, explosions, kill rewards and monsters hitting back.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")


# Steps projectiles until none are left (or two seconds have passed).
func _fly(game: Game) -> void:
	for i in 240:
		if game.active_projectiles.is_empty():
			return
		game._update_projectiles(1.0 / 120)


func test_melee_swing_hits_at_its_midpoint() -> void:
	var game := Fakes.dungeon_game(root)
	game.is_grounded = true
	var knight := Fakes.spawn(game, "KNIGHT", Vector3(0, 0, -90))
	game.update_weapon_mesh()
	var health := knight.health
	game.trigger_weapon_attack()
	game._update_player_weapon_animation(0.3, false, false, false, false)
	check_eq(knight.health, health, "the blade doesn't hit during the windup")
	game.trigger_weapon_attack()
	check_eq(game.weapon_anim_timer, 0.3, "attacking again mid-swing doesn't restart the swing")
	for i in 60:
		game._update_player_weapon_animation(1.0 / 60, false, false, false, false)
	check_eq(knight.health, health - Game.WEAPON_DAMAGE.AXE, "a swing hits exactly once for the weapon's damage")
	check(not game.is_weapon_attacking and knight.state == Monster.State.HURT, "the swing ends and the monster flinches")
	game.free()


func test_melee_picks_the_nearest_reachable_target() -> void:
	var game := Fakes.dungeon_game(root)
	var near := Fakes.spawn(game, "KNIGHT", Vector3(0, 0, -100))
	var farther := Fakes.spawn(game, "KNIGHT", Vector3(70, 0, -100))
	var behind := Fakes.spawn(game, "KNIGHT", Vector3(0, 0, 60))
	var full := near.health
	var wounded := func() -> Array:
		var out: Array = [near.health < full, farther.health < full, behind.health < full]
		for m: Monster in game.monsters:
			m.health = full
		return out
	game.check_player_attack_hit()
	check_eq(wounded.call(), [true, false, false], "a swing hits only the nearest monster in front")
	add_quad(game.collision, Vector3(-5, -200, -50), Vector3(10, 0, 0), Vector3(0, 600, 0))
	game.collision.build_grid()
	game.check_player_attack_hit()
	check_eq(wounded.call(), [false, true, false], "a monster behind a pillar is skipped for a visible one")
	farther.position.x = 400.0
	game.check_player_attack_hit()
	check_eq(wounded.call(), [false, false, false], "a swing can't hit through a wall or out of reach")
	game.free()


func test_kills_reward_experience_once() -> void:
	var game := Fakes.dungeon_game(root)
	var goblin := Fakes.spawn(game, "GOBLIN", Vector3(0, 0, -90))
	var reward := roundi(goblin.config.maxHealth * 2 * goblin.config.xpMult)
	goblin.take_damage(goblin.health - 1.0)
	check(not goblin.dead and game.player_stats.kills == 0, "a monster on its last point of health fights on")
	goblin.take_damage(50.0)
	check(goblin.dead and goblin.health == 0.0 and goblin.bbox.is_empty(), "the killing blow leaves a corpse that can't be hit")
	check(game.player_stats.kills == 1 and game.player_stats.xp == reward, "a kill is counted and pays experience for toughness")
	goblin.take_damage(50.0)
	game.check_player_attack_hit()
	check(game.player_stats.kills == 1 and game.player_stats.xp == reward, "hitting the corpse pays nothing more")
	game.free()


func test_deeper_monsters_are_tougher_and_worth_more() -> void:
	var game := Fakes.dungeon_game(root)
	var shallow := Fakes.spawn(game, "OGRO", Vector3(0, 0, -300))
	game.set_dungeon_depth(5)
	var deep := Fakes.spawn(game, "OGRO", Vector3(0, 0, -600))
	check(deep.config.maxHealth > shallow.config.maxHealth and deep.config.damage > shallow.config.damage
		and deep.health == deep.config.maxHealth, "depth raises health and damage (%d/%d -> %d/%d)" %
		[shallow.config.maxHealth, shallow.config.damage, deep.config.maxHealth, deep.config.damage])
	shallow.take_damage(1000.0)
	var shallow_xp: float = game.player_stats.xp
	deep.take_damage(1000.0)
	check(game.player_stats.xp - shallow_xp > shallow_xp, "a deeper kill pays more experience")
	game.free()


func test_attack_spells_fly_hit_and_use_a_charge() -> void:
	for spell: String in Game.PROJECTILE_TYPES:
		var game := Fakes.dungeon_game(root)
		game.current_gun_index = Game.PLAYER_GUNS.find(spell)
		var target := Fakes.spawn(game, "KNIGHT", Vector3(0, 40, -400))
		var health := target.health
		game.trigger_weapon_attack()
		check(game.active_projectiles.size() == 1 and game.spell_counts[spell] == 4, "%s launches and uses one charge" % spell)
		_fly(game)
		var dealt := health - target.health
		check(game.active_projectiles.is_empty() and dealt > 0.0 and dealt <= Game.WEAPON_DAMAGE[spell],
			"%s flies to the monster and explodes for at most its damage (%.0f)" % [spell, dealt])
		game.free()


func test_empty_spells_only_click() -> void:
	var game := Fakes.dungeon_game(root)
	game.current_gun_index = Game.PLAYER_GUNS.find("FIREBALL")
	game.spell_counts.FIREBALL = 0
	game.trigger_weapon_attack()
	check(game.launched.is_empty() and game.spell_counts.FIREBALL == 0 and not game.is_weapon_attacking,
		"an empty spell launches nothing and never goes negative")
	check_eq(game.audio.sounds, ["buttonselect111.wav"], "an empty spell plays the dry click")
	game.free()


func test_healing_spell() -> void:
	var game := Fakes.dungeon_game(root)
	game.current_gun_index = Game.PLAYER_GUNS.find("HEALING")
	game.player_stats.health = 50.0
	game.trigger_weapon_attack()
	check(game.player_stats.health == 60.0 and game.spell_counts.HEALING == 4 and game.launched.is_empty(),
		"the healing spell restores 10 health for one charge")
	game.free()


func test_explosions_hurt_groups_and_fade_with_distance() -> void:
	var game := Fakes.dungeon_game(root)
	var hit: Array[Monster] = []
	for x in [0.0, 90.0, 170.0, 400.0]:
		hit.append(Fakes.spawn(game, "DEMONESS", Vector3(x, 0, -300)))
	var full := hit[0].health
	game.trigger_spell_explosion(hit[0].position, "FIREBALL", 20.0, 180.0, 0xff5500)
	var dealt := hit.map(func(m: Monster) -> float: return full - m.health)
	check(dealt[0] == 20.0 and dealt[1] < dealt[0] and dealt[2] < dealt[1] and dealt[2] >= 10.0,
		"a blast hurts everyone inside it, fading to half at the edge (%s)" % [dealt])
	check_eq(dealt[3], 0.0, "monsters outside the blast are untouched")
	game.free()


func test_projectiles_stop_at_walls_and_expire() -> void:
	var game := Fakes.dungeon_game(root)
	add_quad(game.collision, Vector3(-300, -200, -150), Vector3(600, 0, 0), Vector3(0, 600, 0))
	game.collision.build_grid()
	var sheltered := Fakes.spawn(game, "KNIGHT", Vector3(0, 40, -400))
	var health := sheltered.health
	game.launch_projectile("LIGHTNING")
	_fly(game)
	check(game.active_projectiles.is_empty() and sheltered.health == health, "a wall stops a spell before the monster behind it")
	game.launch_projectile("MAGIC MISSILE", [Vector3(0, 100, 0), Vector3.UP])
	game._update_projectiles(Game.PROJECTILE_TYPES["MAGIC MISSILE"].maxLife)
	check(game.active_projectiles.is_empty(), "a spell that hits nothing burns out")
	game.fx.update_explosion_flashes(5.0)
	check(game.fx.dynamic_slots.all(func(slot: Effects.LightSlot) -> bool: return not slot.busy),
		"spent spells and their flashes give their lights back")
	game.free()


func test_monster_spells_hurt_the_player_but_not_other_monsters() -> void:
	var game := Fakes.dungeon_game(root)
	var caster := Fakes.spawn(game, "SORCERER", Vector3(0, 0, -400))
	var bystander := Fakes.spawn(game, "KNIGHT", Vector3(0, 0, -200))
	var health := bystander.health
	game.launch_monster_projectile(caster, "MAGIC MISSILE", game.player_position())
	_fly(game)
	check(game.active_projectiles.is_empty() and game.player_stats.health < 100.0, "a monster's spell reaches and hurts the player")
	check_eq(bystander.health, health, "a monster's spell passes other monsters by")
	game.free()


# The whole chain in one room: the monster notices, closes in and kills a hero who doesn't fight back.
func test_a_monster_hunts_down_an_idle_hero() -> void:
	var game := Fakes.dungeon_game(root)
	add_quad(game.collision, Vector3(-1000, 0, -1000), Vector3(2000, 0, 0), Vector3(0, 0, 2000))
	game.collision.build_grid()
	var ogro := Fakes.spawn(game, "OGRO", Vector3(0, 0, -600))
	var seconds := 0.0
	while not game.player_dead and seconds < 60.0:
		ogro.update(1.0 / 60, game.player_position())
		seconds += 1.0 / 60
	check(game.player_dead, "the monster walks over and kills the hero (%.0f s)" % seconds)
	check(ogro.position.distance_to(game.camera.position) < Monster.MELEE_REACH, "it fights at melee range")
	game.free()
