# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Seeded dungeon generation: the same seed always gives the same dungeon, and weapons unlock with depth.
# tests/test_generator.py checks that the Python generator produces identical maps.
extends "res://tests/support/suite.gd"

const UNLOCK_ORDER := ["FLAMESWORD", "BASTARDSWORD", "BATTLEAXE", "ICESWORD", "LIGHTNINGSWORD",
	"MORNINGSTAR", "SPIKEDFLAIL", "SPLITSWORD", "SUPERFLAMESWORD"]


func _generate(options: Dictionary) -> String:
	return DungeonGenerator.generate({"numObjectsToPlace": 150, "seed": "test-seed"}.merged(options, true))


func _weapons(map: String) -> Array:
	var level := Parsers.LevelMapParser.new()
	level.parse_text(map)
	return level.instances.filter(func(inst: Parsers.MapInstance) -> bool: return inst.model_name in UNLOCK_ORDER)


# Reference values from the browser edition: seeds must keep giving the dungeons players already know.
func test_random_numbers_match_the_browser_edition() -> void:
	for reference: Array in [["hello", [2144214865, 3344720446, 3348544212]], ["0", [3123057306, 3710554908, 115196514]],
			["dungeon-é-🏰", [1842921623, 3667179514, 3647425286]]]:
		var rng := DungeonGenerator.Rng.new(reference[0])
		check_eq(reference[1].map(func(_n: int) -> int: return int(rng.next() * 4294967296.0)), reference[1], "seed '%s'" % reference[0])
	check_eq(DungeonGenerator.Rng.new(0).next(), DungeonGenerator.Rng.new("0").next(), "the number 0 is a seed, not 'random'")
	check(DungeonGenerator.imul(0xFFFFFFFF, 5) == 0xFFFFFFFB and DungeonGenerator.imul(0x80000000, 2) == 0, "multiplication wraps like JavaScript's")
	check_eq([0.5, -0.5, 1.4, 1.6].map(DungeonGenerator.js_round), [1, 0, 1, 2], "halves round up like JavaScript's")


func test_random_helpers() -> void:
	var rng := DungeonGenerator.Rng.new("range")
	var rolled := {}
	for i in 200:
		rolled[rng.randint(3, 7)] = true
	var values := rolled.keys()
	values.sort()
	check_eq(values, [3, 4, 5, 6, 7], "randint covers its whole range and nothing else")
	var shuffled := rng.shuffle(range(20))
	check(shuffled != range(20), "shuffle changes the order")
	shuffled.sort()
	check_eq(shuffled, range(20), "shuffle keeps every element")
	seed(314159)
	var expected := randf()
	seed(314159)
	DungeonGenerator.Rng.new(null).next()
	DungeonGenerator.Rng.new("").next()
	check_eq(randf(), expected, "picking a random seed leaves the game's own dice alone")


func test_pieces_rotate_in_quarter_turns() -> void:
	for turn: Array in [[0, 1.0, 2.0], [90, -2.0, 1.0], [180, -1.0, -2.0], [270, 2.0, -1.0]]:
		var turned := DungeonGenerator.rotate(1.0, 2.0, turn[0])
		check(is_equal_approx(turned[0], turn[1]) and is_equal_approx(turned[1], turn[2]), "%d degrees" % turn[0])
	var flat := DungeonGenerator.get_world_bounds_full("CORRIDOR01", 0.0, 0.0, 0)
	var turned := DungeonGenerator.get_world_bounds_full("CORRIDOR01", 0.0, 0.0, 90)
	check(absf((turned[2] - turned[0]) - (flat[3] - flat[1])) < 2.0 and absf((turned[3] - turned[1]) - (flat[2] - flat[0])) < 2.0,
		"a quarter turn swaps a piece's width and length")


func test_seeds_repeat_and_differ() -> void:
	var map := _generate({})
	check(map != "" and map == _generate({}), "the same seed gives the same dungeon")
	check(map != _generate({"seed": "other"}), "another seed gives another dungeon")
	check(map.begins_with("OBJECT startpos") and map.contains("END_FILE"), "the map file is complete")
	check_eq(map, _generate({"dungeonDepth": 8}), "without weapon progression, depth doesn't change a seed's dungeon")


func test_dungeon_quality() -> void:
	var poor: Array = []
	for i in 12:
		var level := Parsers.LevelMapParser.new()
		level.parse_text(_generate({"seed": "quality-%d" % i}))
		var pieces := level.instances.filter(func(inst: Parsers.MapInstance) -> bool: return inst.name in DungeonGenerator.OBJECT_ORDER)
		var exits := level.instances.filter(func(inst: Parsers.MapInstance) -> bool: return inst.model_name == "spiral")
		if pieces.size() < 75 or exits.size() != 1:
			poor.append("%d: %d pieces, %d exits" % [i, pieces.size(), exits.size()])
			continue
		var to_exit := Vector2(exits[0].x - level.start_pos.x, exits[0].z - level.start_pos.z).length()
		if to_exit < DungeonGenerator.MIN_SPIRAL_START_DISTANCE:
			poor.append("%d: exit %.0f from the start" % [i, to_exit])
	check_none(poor, "every dungeon has at least half its pieces and one exit, away from the start")


func test_weapons_unlock_one_per_depth() -> void:
	for depth in range(1, 11):
		var unlocked := {}
		for level in 3:
			for weapon in DungeonGenerator.weapon_types_for_level(level, depth, true):
				unlocked[weapon] = true
		var expected := UNLOCK_ORDER.slice(0, depth + 1)
		check(unlocked.size() == expected.size() and unlocked.has_all(expected), "depth %d offers the first %d weapons" % [depth, expected.size()])
	check_eq(DungeonGenerator.weapon_types_for_level(2, 1, true), ["BASTARDSWORD", "FLAMESWORD"], "a locked tier falls back to an unlocked one")
	check_eq(DungeonGenerator.weapon_types_for_level(2, 3, true), ["ICESWORD"], "deeper areas use the best tier available")
	check_eq(DungeonGenerator.weapon_types_for_level(2, 6, true), ["SPIKEDFLAIL"], "the spiked flail comes before the split sword")
	check_eq(DungeonGenerator.weapon_types_for_level(2, 1, false), ["SPLITSWORD", "SPIKEDFLAIL", "SUPERFLAMESWORD"], "without progression nothing is locked")


func test_generated_weapons_respect_unlocks_and_get_more_common() -> void:
	var found := {1: 0, 3: 0, 8: 0}
	var locked: Array = []
	for depth: int in found:
		for i in 20:
			for weapon: Parsers.MapInstance in _weapons(_generate({"seed": "weapon-rate-%d" % i, "dungeonDepth": depth, "weaponProgression": true})):
				found[depth] += 1
				var level := mini(3, int(floor(maxf(0.0, 108.0 - weapon.y) / 280.0)))
				if weapon.model_name not in DungeonGenerator.weapon_types_for_level(level, depth, true) \
						and weapon.model_name not in DungeonGenerator.weapon_types_for_level(mini(level + 1, 2), depth, true):
					locked.append([depth, weapon.model_name])
	check_none(locked, "generated weapons are unlocked and at most one tier above their area")
	var first: float = float(found[1]) / found[8]
	var third: float = float(found[3]) / found[8]
	check(first > 0.14 and first < 0.31 and third > 0.33 and third < 0.56, "about 2/9 as many weapons at depth 1 and 4/9 at depth 3 (%s)" % found)


func test_weapon_choice_odds() -> void:
	for tier in 3:
		var rng := DungeonGenerator.Rng.new("weapon-selection-%d" % tier)
		var previous: String = DungeonGenerator.WEAPON_TIERS[tier][0]
		var repeats := 0
		var upgrades := 0
		for i in 10000:
			var weapon := DungeonGenerator.choose_progression_weapon(tier, 8, previous, rng)
			repeats += int(weapon == previous)
			upgrades += int(weapon not in DungeonGenerator.WEAPON_TIERS[tier])
		check(absi(upgrades - (1000 if tier < 2 else 0)) < 150, "tier %d upgrades about 10%% of the time (%d)" % [tier + 1, upgrades])
		check(absi(repeats - (1800 if tier < 2 else 2000)) < 200, "tier %d repeats the last weapon half as often as the others (%d)" % [tier + 1, repeats])
	var rng := DungeonGenerator.Rng.new("weapon-fallback")
	check(range(100).all(func(_i: int) -> bool: return DungeonGenerator.choose_progression_weapon(1, 3, "ICESWORD", rng) == "ICESWORD"),
		"an upgrade can't bypass a lock, and a lone candidate may repeat")
