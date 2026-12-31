# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Monster AI in a bare arena: senses, movement, personalities, gestures and attacks.
extends "res://tests/support/suite.gd"

const Fakes := preload("res://tests/support/fakes.gd")
const State := Monster.State


func _arena(with_floor: bool = true) -> Fakes.ArenaGame:
	var game := Fakes.ArenaGame.new()
	game.fall_recovery_y = -100000.0
	if with_floor:
		add_quad(game.collision, Vector3(-3000, 0, -3000), Vector3(6000, 0, 0), Vector3(0, 0, 6000))
		game.collision.build_grid()
	return game


func _run(game: Fakes.ArenaGame, monster: Monster, seconds: float, step: float = 0.05) -> void:
	for i in ceili(seconds / step):
		monster.update(step, game.target)


# Puts a monster at the moment its attack lands.
func _wind_up(monster: Monster) -> void:
	monster.set_state(State.CHASE)
	monster.set_state(State.ATTACK)
	monster.set_animation(Monster.ANIMS.ATTACK, true)
	monster.anim_timer = 0.4


func test_every_family_has_a_complete_config() -> void:
	var broken: Array = []
	for family: String in Monster.CONFIGS:
		var cfg := Monster.get_config(family)
		if cfg.maxHealth <= 0 or cfg.damage <= 0 or cfg.moveSpeed <= 0.0 or cfg.aggroRadius >= cfg.deaggroRadius:
			broken.append(family + " stats")
		if not Monster.PERSONALITIES.has(cfg.get("personality", "")):
			broken.append(family + " personality")
		if not cfg.get("barks") is Array or cfg.barks.is_empty():
			broken.append(family + " barks")
		if cfg.canCastSpells and (cfg.spells.is_empty() or cfg.spellCooldown <= 0.0 or cfg.stopDistance >= cfg.attackRange
				or not Monster.SPELL_RECOVERY_SCALE.has(cfg.spellLevel)
				or not cfg.spells.all(func(spell: String) -> bool: return Game.PROJECTILE_TYPES.has(spell))):
			broken.append(family + " spells")
		if family not in Monster.CONFIG_ORDER:
			broken.append(family + " isn't in CONFIG_ORDER")
	check_none(broken, "every family has usable stats, a personality, barks and spells it can cast")


func test_config_lookup() -> void:
	var goblin := Monster.get_config("GOBLIN")
	check_eq(goblin.maxHealth, Monster.CONFIGS.GOBLIN.maxHealth, "a family overrides the defaults")
	check_eq(Monster.get_config(" cavegoblin3 "), goblin, "model names match the family they contain, whatever the case")
	check_eq(Monster.get_config("NOT_A_MONSTER"), Monster.DEFAULT_CONFIG, "an unknown model gets the defaults")
	goblin.maxHealth = -1
	check(Monster.get_config("GOBLIN").maxHealth > 0, "changing one monster's config doesn't affect the next")


func test_monsters_notice_chase_and_give_up() -> void:
	var game := _arena()
	var knight := game.spawn(load_model("GOBLIN"), "KNIGHT")
	knight.config.gestureChance = 0.0 # a gesture would hold up the chase
	game.target = Vector3(0, 100, knight.config.aggroRadius + 100.0)
	_run(game, knight, 1.0)
	check_eq(knight.state, State.IDLE, "a player outside its aggro radius goes unnoticed")
	game.target.z = knight.config.aggroRadius - 100.0
	_run(game, knight, 0.1)
	check_eq(knight.state, State.ALERT, "coming closer alerts it")
	_run(game, knight, 1.5)
	check(knight.state == State.CHASE and knight.position.z > 50.0, "after a moment it gives chase")
	game.target.z = knight.position.z + knight.config.deaggroRadius + 200.0
	_run(game, knight, 0.1)
	check_eq(knight.state, State.IDLE, "it gives up when the player gets away")
	game.cleanup()


func test_pursuit_never_crosses_a_thin_wall() -> void:
	var game := _arena()
	add_quad(game.collision, Vector3(0, 0, -200), Vector3(0, 0, 400), Vector3(0, 300, 0))
	game.collision.build_grid()
	game.target = Vector3(500, 100, 0)
	var monster := game.spawn(load_model("GOBLIN"), "GOBLIN")
	for fps in [60, 30, 15, 10]:
		monster.position = Vector3(-24.01, 50.01, 0)
		monster.velocity = Vector3.ZERO
		monster.rotation_y = PI / 2.0
		monster.state = State.CHASE
		monster.is_grounded = true
		var max_x := monster.position.x
		var min_y := monster.position.y
		for frame in fps + 1:
			monster.update(1.0 / fps if frame < fps else 0.1, game.target) # ends on a 100 ms hitch
			max_x = maxf(max_x, monster.position.x)
			min_y = minf(min_y, monster.position.y)
		check(max_x <= -24.0 and min_y >= 50.0,
			"it stays behind the wall and on the floor at %d FPS (max x %.2f, min y %.2f)" % [fps, max_x, min_y])
	game.cleanup()


func test_speed_doesnt_depend_on_frame_rate() -> void:
	var game := _arena(false)
	game.target = Vector3(1000, 100, 0)
	var monster := game.spawn(load_model("GOBLIN"), "GOBLIN")
	for fps in [60, 10]:
		monster.position = Vector3(0, 50, 0)
		monster.rotation_y = PI / 2.0
		for frame in fps:
			monster._move_forward(1.0 / fps, game.target)
		check(absf(monster.position.x - monster.config.moveSpeed) < 0.01, "a second of pursuit covers its speed at %d FPS" % fps)
		monster.position = Vector3(0, 50, 0)
		monster.strafe_dir = 1.0
		monster.strafe_timer = 2.0
		monster._tactical_movement(1.0 / fps, 1000.0, game.target)
		check(absf(monster.position.z - monster.config.moveSpeed * 0.65 / fps) < 0.01, "strafing covers its speed at %d FPS" % fps)
	game.cleanup()


func test_falling_out_of_the_map_returns_to_the_start() -> void:
	var game := _arena(false)
	game.fall_recovery_y = -1000.0
	var monster := game.spawn(load_model("GOBLIN"), "GOBLIN")
	monster.position.y = game.fall_recovery_y
	check(not monster._recover_if_fallen(), "standing exactly at the threshold is fine")
	monster.position.y -= 1.0
	monster.velocity = Vector3(10, -2000, 20)
	monster.is_grounded = true
	monster.health = 7.0
	monster.set_state(State.ATTACK)
	monster.pending_spell = "FIREBALL"
	monster.has_los = true
	monster.update(0.1, game.target)
	check(monster.position == game.player_start_pos and monster.velocity == Vector3.ZERO and not monster.is_grounded,
		"a fallen monster returns to the start at rest")
	check(monster.health == 7.0 and monster.state == State.IDLE and monster.pending_spell == "" and not monster.has_los,
		"it keeps its wounds but forgets the fight")
	check(monster.mesh.position == monster.position and monster.bbox.contains_point(monster.position)
		and monster.hp_bar.position == monster.position + Vector3(0, monster.health_bar_height, 0),
		"its mesh, hitbox and health bar follow")
	monster.position = Vector3(0, game.fall_recovery_y + 1.0, 0)
	monster.velocity.y = -500.0
	monster.update(0.1, game.target)
	check_eq(monster.position, game.player_start_pos, "crossing the threshold recovers in the same frame")
	monster.take_damage(1000.0)
	monster.position.y = game.fall_recovery_y - 1.0
	monster.update(0.1, game.target)
	check(monster.position == game.player_start_pos and monster.dead and monster.bbox.is_empty(), "a fallen corpse stays dead")
	game.cleanup()


func test_melee_needs_reach_height_and_a_clear_path() -> void:
	var game := _arena(false)
	var goblin := game.spawn(load_model("GOBLIN"), "GOBLIN")
	for height in [300.0, -300.0, 70.0, 0.0]:
		game.target = Vector3(0 if height == 70.0 else 80, 100 + height, 0)
		goblin.set_state(State.CHASE)
		goblin.update(0.0, game.target)
		check((goblin.state == State.ATTACK) == (height == 0.0), "it only attacks a player on its level (%.0f above)" % height)
	for height in [65.0, -65.0, 64.0, -64.0, 0.0]:
		game.target = Vector3(0, 100 + height, 0)
		_wind_up(goblin)
		game.damage = 0.0
		goblin.update(0.0, game.target)
		check((game.damage > 0.0) == (absf(height) <= Monster.MELEE_VERTICAL_REACH), "jumping %.0f units dodges the blow or doesn't" % height)
	game.target = Vector3(Monster.MELEE_REACH + 5.0, 100, 0)
	_wind_up(goblin)
	game.damage = 0.0
	goblin.update(0.0, game.target)
	check_eq(game.damage, 0.0, "stepping back during the windup dodges the blow")
	game.target.x = 100.0
	add_quad(game.collision, Vector3(50, -200, -200), Vector3(0, 0, 400), Vector3(0, 600, 0))
	game.collision.build_grid()
	_wind_up(goblin)
	goblin.update(0.0, game.target)
	check_eq(game.damage, 0.0, "a wall stops the blow")
	game.cleanup()


func test_casters_need_range_and_a_clear_shot() -> void:
	var game := _arena(false)
	var caster := game.spawn(load_model("GOBLIN"), "SORCERER")
	for height in [651.0, -651.0, 0.0]:
		game.target = Vector3(200, 100 + height, 0)
		caster.set_state(State.CHASE)
		caster.los_timer = 0.0
		caster.update(0.0, game.target)
		check((caster.state == State.ATTACK) == (height == 0.0), "it only starts casting within range (%.0f above)" % height)
		_wind_up(caster)
		game.shots = 0
		caster.update(0.0, game.target)
		check((game.shots == 1) == (height == 0.0), "it only releases a spell within range (%.0f above)" % height)

	# The periodic line-of-sight check may be out of date when the spell is released, so it must look again.
	add_quad(game.collision, Vector3(50, -200, -200), Vector3(0, 0, 400), Vector3(0, 600, 0))
	game.collision.build_grid()
	game.shots = 0
	_wind_up(caster)
	caster.has_los = true
	caster.los_timer = 1.0
	caster.update(0.0, game.target)
	check_eq(game.shots, 0, "stepping behind cover during the windup stops the spell")
	game.collision.clear()
	_wind_up(caster)
	caster.has_los = false
	caster.los_timer = 1.0
	caster.update(0.0, game.target)
	check_eq(game.shots, 1, "stepping out of cover during the windup gets you hit")
	game.target = Vector3(0, 100, 50)
	caster.set_state(State.CHASE)
	caster.set_state(State.ATTACK)
	check(caster.is_melee_attack and caster.pending_spell == "", "it uses melee instead of spells at close range")
	game.cleanup()


func test_higher_level_casters_cast_more_often() -> void:
	var game := _arena()
	game.target = Vector3(0, 100, 400)
	var shots := {}
	for family in ["OKTA", "WRAITH", "NECROMANCER"]:
		var caster := game.spawn(load_model("GOBLIN"), family)
		caster.config.moveSpeed = 0.0
		caster.set_state(State.CHASE)
		game.shots = 0
		_run(game, caster, 30.0, 1.0 / 60.0)
		shots[caster.config.spellLevel] = game.shots
	check(shots.basic >= 10 and shots.basic <= 14 and shots.heavy >= shots.basic * 1.4 and shots.savage >= shots.basic * 2.0,
		"casts in 30 seconds rise with spell level (%s)" % shots)
	game.cleanup()


func test_personality_changes_stats() -> void:
	var game := _arena()
	var brute := game.spawn(load_model("GOBLIN"), "BAUUL")
	var base := brute._base_config
	check(brute.personality == "BRUTE" and brute.config.maxHealth > base.maxHealth and brute.config.moveSpeed < base.moveSpeed
		and brute.health == brute.config.maxHealth and brute._hp_trait.visible and brute._hp_trait.text == "BRUTE",
		"a brute is tougher, slower and labelled")
	brute.set_personality("")
	check(brute.config.maxHealth == base.maxHealth and brute.config.moveSpeed == base.moveSpeed and not brute._hp_trait.visible,
		"clearing the personality restores the family's stats")
	game.cleanup()


func test_cowards_flee_once() -> void:
	var game := _arena()
	game.target = Vector3(0, 100, 300)
	var imp := game.spawn(load_model("GOBLIN"), "IMP")
	imp.set_state(State.CHASE)
	imp.take_damage(imp.config.maxHealth * 0.3)
	_run(game, imp, 1.0)
	check(imp.personality == "COWARD" and imp.state != State.FLEE, "a scratched coward keeps fighting")
	imp.take_damage(imp.config.maxHealth * 0.4)
	_run(game, imp, 1.0)
	var distance := imp.position.distance_to(game.target)
	_run(game, imp, 1.0)
	check(imp.state == State.FLEE and imp.position.distance_to(game.target) > distance + 50.0, "a badly hurt coward runs away")
	_run(game, imp, 3.0)
	check(imp.state in [State.CHASE, State.ATTACK], "it comes back to fight")
	imp.take_damage(0.5)
	_run(game, imp, 1.0)
	check(imp.state != State.FLEE and not imp.dead, "it only flees once")
	game.cleanup()


func test_berserkers_enrage_below_half_health() -> void:
	var game := _arena()
	var demon := game.spawn(load_model("GOBLIN"), "DEMON")
	var speed: float = demon.config.moveSpeed
	demon.take_damage(demon.config.maxHealth * 0.3)
	check(not demon.enraged, "it stays calm above half health")
	demon.take_damage(demon.config.maxHealth * 0.3)
	check(demon.enraged and demon.config.moveSpeed > speed and "ENRAGED!" in game.fx.texts, "it speeds up and says so below half health")
	var restored := game.spawn(load_model("GOBLIN"), "DEMON")
	restored.restore_snapshot({"x": 0, "y": 50, "z": 0, "r": 0.0, "hp": 1.0, "d": 0})
	check(restored.enraged and restored.health == 1.0, "a wounded berserker loaded from a save is still enraged")
	game.cleanup()


func test_pack_leaders_rally_nearby_monsters() -> void:
	var game := _arena()
	var goblin := load_model("GOBLIN")
	var leader := game.spawn(goblin, "WOLF")
	var near := game.spawn(goblin, "GOBLIN")
	near.position = leader.position + Vector3(300, 0, 0)
	var far := game.spawn(goblin, "GOBLIN")
	far.position = leader.position + Vector3(2000, 0, 0)
	var corpse := game.spawn(goblin, "GOBLIN")
	corpse.take_damage(1000.0)
	game.monsters = [leader, near, far, corpse]
	leader.set_state(State.ALERT)
	check(near.state == State.ALERT and far.state == State.IDLE and corpse.state == State.DEATH,
		"a pack leader wakes only the living monsters nearby")
	game.cleanup()


func test_slith_regenerates_when_left_alone() -> void:
	var game := _arena()
	game.target = Vector3(0, 100, 300)
	var slith := game.spawn(load_model("GOBLIN"), "SLITH")
	slith.set_state(State.CHASE)
	slith.take_damage(20.0)
	var wounded := slith.health
	_run(game, slith, slith.config.regenDelay - 1.0, 0.1)
	check_eq(slith.health, wounded, "it doesn't heal right after being hit")
	_run(game, slith, 4.0, 0.1)
	check(slith.health > wounded, "it heals once left alone")
	_run(game, slith, 30.0, 0.1)
	check_eq(slith.health, float(slith.config.maxHealth), "it heals no further than full health")
	game.cleanup()


func test_chickenman_stinks_until_dead() -> void:
	var game := _arena()
	var chicken := game.spawn(load_model("GOBLIN"), "CHICKENMAN")
	chicken._tick_stench(0.1, 300.0 * 300.0)
	check_eq(game.fx.particles, 1, "it stinks up close")
	chicken.stench_timer = 0.0
	chicken._tick_stench(0.1, 1201.0 * 1201.0)
	chicken.take_damage(1000.0)
	chicken._tick_stench(0.1, 0.0)
	check_eq(game.fx.particles, 1, "it doesn't when far away or dead")
	game.cleanup()


func test_barks_use_the_familys_own_lines() -> void:
	var game := _arena()
	var slith := game.spawn(load_model("GOBLIN"), "SLITH")
	for i in 20:
		slith._bark("barks", 1.0)
	check(game.fx.texts.size() == 20 and game.fx.texts.all(func(t: String) -> bool: return t in Monster.CONFIGS.SLITH.barks),
		"a family's barks replace its personality's")
	check(game.fx.last_text_position.is_equal_approx(slith.position + Vector3(0, slith.health_bar_height, 0)),
		"barks appear at the health bar")
	game.cleanup()


func test_gestures() -> void:
	var game := _arena()
	var goblin := game.spawn(load_model("GOBLIN"), "GOBLIN")
	var seen := {}
	goblin.gesture_timer = 1.0
	for i in 500 * 30:
		goblin._active_animation(Monster.ANIMS.RUN, 1.0 / 30, 300.0)
		if not goblin.current_anim.loop:
			seen[goblin.current_anim.name] = true
			goblin.set_animation(Monster.ANIMS.RUN, true)
	check_eq(seen.size(), Monster.GESTURES.size(), "every gesture turns up")
	game.target = Vector3(0, 100, 400)
	goblin.set_state(State.CHASE)
	for gesture: String in Monster.GESTURES:
		goblin.gesture_timer = 1.0
		goblin.set_animation(Monster.ANIMS[gesture], true)
		var start := Vector2(goblin.position.x, goblin.position.z)
		var held := true
		for i in 45:
			if goblin.anim_complete:
				break
			goblin.update(0.05, game.target)
			held = held and Vector2(goblin.position.x, goblin.position.z).is_equal_approx(start)
		var finished := goblin.anim_complete
		goblin.update(0.05, game.target)
		check(held and finished and goblin.current_anim.name == "RUN" and goblin.position.z > start.y,
			"it stands still for the whole %s, then resumes the chase" % gesture)
	goblin.set_animation(Monster.ANIMS.WAVE, true)
	game.target = goblin.position + Vector3(0, 50, 60)
	goblin.update(0.0, game.target)
	goblin.update(0.0, game.target)
	check(goblin.state == State.ATTACK and goblin.current_anim.name == "ATTACK", "attacking interrupts a wave")
	game.cleanup()
