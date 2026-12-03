import contextlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools import generate_dungeonNewObjects as generator


class WeaponProgressionTests(unittest.TestCase):
    def test_weapon_frequency_scales_with_unlocks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')), \
                    contextlib.redirect_stdout(io.StringIO()):
                totals = {}
                for depth in (1, 3, 9):
                    totals[depth] = 0
                    for seed in range(40):
                        generator.generate(seed=seed, num_objects_to_place=150,
                                           dungeon_depth=depth, weapon_progression=True)
                        lines = (root / 'bin' / 'level1.map').read_text().splitlines()
                        for line in lines:
                            tokens = line.split()
                            if len(tokens) >= 3 and tokens[0] == 'ROT_ANGLE' and tokens[2] in generator.WEAPON_PROGRESSION:
                                totals[depth] += 1
                self.assertGreater(totals[1] / totals[9], 0.04, totals)
                self.assertLess(totals[1] / totals[9], 0.20, totals)
                self.assertGreater(totals[3] / totals[9], 0.22, totals)
                self.assertLess(totals[3] / totals[9], 0.45, totals)
                generator.generate(seed=123, num_objects_to_place=150,
                                   dungeon_depth=9, weapon_progression=True)
                unlocked_map = (root / 'bin' / 'level1.map').read_text()
                generator.generate(seed=123, num_objects_to_place=150)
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
                self.assertEqual(unlocked, set(order[:depth]))
        self.assertEqual(generator.weapon_types_for_level(2, 1, True), ('FLAMESWORD',))
        self.assertEqual(generator.weapon_types_for_level(2, 4, True), ('ICESWORD',))
        self.assertEqual(generator.weapon_types_for_level(2, 7, True), ('SPIKEDFLAIL',))
        self.assertEqual(generator.weapon_types_for_level(2, 20, False),
                         ('SPLITSWORD', 'SPIKEDFLAIL', 'SUPERFLAMESWORD'))

    def test_generated_maps_respect_progression(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')):
                for depth in (1, 4, 7, 9):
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
                                self.assertIn(tokens[2],
                                              generator.weapon_types_for_level(level, depth, True))
                        self.assertTrue(weapons)

                with contextlib.redirect_stdout(io.StringIO()):
                    generator.generate(seed=123, num_objects_to_place=150)
                    default_map = (root / 'bin' / 'level1.map').read_text()
                    generator.generate(seed=123, num_objects_to_place=150,
                                       dungeon_depth=8, weapon_progression=False)
                    self.assertEqual(default_map, (root / 'bin' / 'level1.map').read_text())


if __name__ == '__main__':
    unittest.main()
