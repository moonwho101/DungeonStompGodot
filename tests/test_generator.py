import contextlib
import io
from pathlib import Path
import random
import tempfile
import unittest
from unittest.mock import patch

from tools import generate_dungeonNewObjects as generator


class WeaponProgressionTests(unittest.TestCase):
    def test_generation_tracks_previous_weapon_and_resets_each_dungeon(self):
        choose_weapon = generator.choose_progression_weapon
        history = []

        def record_choice(level, depth, previous, owned_weapons=()):
            if previous:
                self.assertEqual(previous, history[-1][1])
            self.assertEqual(owned_weapons, ('FLAMESWORD',))
            weapon = choose_weapon(level, depth, previous, owned_weapons)
            history.append((previous, weapon))
            return weapon

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')), \
                    patch.object(generator, 'choose_progression_weapon', side_effect=record_choice), \
                    contextlib.redirect_stdout(io.StringIO()):
                for _ in range(2):
                    history.clear()
                    generator.generate(seed=123, num_objects_to_place=150,
                                       dungeon_depth=8, weapon_progression=True, owned_weapons=('FLAMESWORD',))
                    self.assertGreater(len(history), 1)
                    self.assertEqual(history[0][0], '')
                    self.assertTrue(any(previous for previous, _ in history))

    def test_ownership_weight_combines_with_repeat_penalty(self):
        rng = random.Random(123)
        owned = ('SPIKEDFLAIL', 'SPLITSWORD')
        with patch.object(generator, 'random', rng):
            for previous in ('', 'SUPERFLAMESWORD'):
                with self.subTest(previous=previous):
                    counts = dict.fromkeys(generator.WEAPON_TIERS[2], 0)
                    for _ in range(12000):
                        counts[generator.choose_progression_weapon(2, 8, previous, owned)] += 1
                    expected_new = 6000 if not previous else 4000
                    expected_owned = 3000 if not previous else 4000
                    self.assertLess(abs(counts['SUPERFLAMESWORD'] - expected_new), 250)
                    self.assertLess(abs(counts['SPIKEDFLAIL'] - expected_owned), 250)
                    self.assertLess(abs(counts['SPLITSWORD'] - expected_owned), 250)
            self.assertEqual(generator.choose_progression_weapon(1, 3, 'ICESWORD', ('ICESWORD',)), 'ICESWORD')

    def test_excitement_boundaries_and_fallback(self):
        for roll, expected in ((0.099999, generator.WEAPON_TIERS[1]),
                               (0.10, generator.WEAPON_TIERS[0])):
            with self.subTest(roll=roll), patch.object(generator.random, 'random', return_value=roll), \
                    patch.object(generator.random, 'choice', side_effect=lambda pool: pool[0]):
                self.assertIn(generator.choose_progression_weapon(0, 8, ''), expected)
        with patch.object(generator.random, 'random', return_value=0.0):
            self.assertEqual(generator.choose_progression_weapon(1, 3, 'ICESWORD'), 'ICESWORD')
            self.assertIn(generator.choose_progression_weapon(0, 1, ''), ('FLAMESWORD', 'BASTARDSWORD'))
            self.assertIn(generator.choose_progression_weapon(2, 8, ''), generator.WEAPON_TIERS[2])

    def test_excitement_and_repeat_weight_distribution(self):
        rng = random.Random(123)
        with patch.object(generator, 'random', rng):
            for tier in range(3):
                counts = dict.fromkeys(generator.WEAPON_PROGRESSION, 0)
                previous = generator.WEAPON_TIERS[tier][0]
                for _ in range(10000):
                    counts[generator.choose_progression_weapon(tier, 8, previous)] += 1
                upgrades = sum(counts[weapon] for weapon in generator.WEAPON_TIERS[tier + 1]) if tier < 2 else 0
                if tier < 2:
                    self.assertGreater(upgrades, 850)
                    self.assertLess(upgrades, 1150)
                self.assertEqual(sum(counts[weapon] for weapon in generator.WEAPON_TIERS[tier]) + upgrades, 10000)
                expected_repeats = 2000 if tier == 2 else 1800
                self.assertLess(abs(counts[previous] - expected_repeats), 200)

    def test_weapon_frequency_scales_with_unlocks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')), \
                    contextlib.redirect_stdout(io.StringIO()):
                totals = {}
                for depth in (1, 3, 8):
                    totals[depth] = 0
                    for seed in range(40):
                        generator.generate(seed=seed, num_objects_to_place=150,
                                           dungeon_depth=depth, weapon_progression=True)
                        lines = (root / 'bin' / 'level1.map').read_text().splitlines()
                        for line in lines:
                            tokens = line.split()
                            if len(tokens) >= 3 and tokens[0] == 'ROT_ANGLE' and tokens[2] in generator.WEAPON_PROGRESSION:
                                totals[depth] += 1
                self.assertGreater(totals[1] / totals[8], 0.14, totals)
                self.assertLess(totals[1] / totals[8], 0.31, totals)
                self.assertGreater(totals[3] / totals[8], 0.33, totals)
                self.assertLess(totals[3] / totals[8], 0.56, totals)
                generator.generate(seed=123, num_objects_to_place=150,
                                   dungeon_depth=8, weapon_progression=True)
                unlocked_map = (root / 'bin' / 'level1.map').read_text()
                generator.generate(seed=123, num_objects_to_place=150,
                                   dungeon_depth=9, weapon_progression=True)
                self.assertEqual(unlocked_map, (root / 'bin' / 'level1.map').read_text())

    def test_unlocks_and_quality_tiers(self):
        order = (
            'FLAMESWORD', 'BASTARDSWORD', 'BATTLEAXE', 'ICESWORD', 'LIGHTNINGSWORD',
            'MORNINGSTAR', 'SPIKEDFLAIL', 'SPLITSWORD', 'SUPERFLAMESWORD',
        )
        for depth in range(1, 11):
            with self.subTest(depth=depth):
                unlocked = {
                    weapon
                    for level in range(3)
                    for weapon in generator.weapon_types_for_level(level, depth, True)
                }
                self.assertEqual(unlocked, set(order[:depth + 1]))
        self.assertEqual(generator.weapon_types_for_level(2, 1, True), ('BASTARDSWORD', 'FLAMESWORD'))
        self.assertEqual(generator.weapon_types_for_level(2, 3, True), ('ICESWORD',))
        self.assertEqual(generator.weapon_types_for_level(2, 6, True), ('SPIKEDFLAIL',))
        self.assertEqual(generator.weapon_types_for_level(2, 20, False),
                         ('SPLITSWORD', 'SPIKEDFLAIL', 'SUPERFLAMESWORD'))

    def test_generated_maps_respect_progression(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')):
                for depth in (1, 3, 6, 8):
                    with self.subTest(depth=depth), contextlib.redirect_stdout(io.StringIO()):
                        generator.generate(seed=123, num_objects_to_place=150,
                                           dungeon_depth=depth, weapon_progression=True)
                        lines = (root / 'bin' / 'level1.map').read_text().splitlines()
                        weapons = []
                        for index, line in enumerate(lines):
                            tokens = line.split()
                            if len(tokens) >= 3 and tokens[0] == 'ROT_ANGLE' and tokens[2] in generator.WEAPON_PROGRESSION:
                                y = float(lines[index - 1].split()[2])
                                level = min(3, int(max(0.0, 80.0 - y) // 280))
                                weapons.append(tokens[2])
                                eligible = (generator.weapon_types_for_level(level, depth, True)
                                            + generator.weapon_types_for_level(min(level + 1, 2), depth, True))
                                self.assertIn(tokens[2], eligible)
                        self.assertTrue(weapons)

                with contextlib.redirect_stdout(io.StringIO()):
                    generator.generate(seed=123, num_objects_to_place=150)
                    default_map = (root / 'bin' / 'level1.map').read_text()
                    generator.generate(seed=123, num_objects_to_place=150,
                                       dungeon_depth=8, weapon_progression=False,
                                       owned_weapons=generator.WEAPON_PROGRESSION)
                    self.assertEqual(default_map, (root / 'bin' / 'level1.map').read_text())


if __name__ == '__main__':
    unittest.main()
