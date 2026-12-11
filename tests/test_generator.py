import contextlib
import io
import json
import os
from pathlib import Path
import random
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools import generate_dungeonNewObjects as generator


class DeterministicGenerationTests(unittest.TestCase):
    def test_rng_matches_javascript_reference(self):
        vectors = {
            'hello': [2144214865, 3344720446, 3348544212],
            '0': [3123057306, 3710554908, 115196514],
            'dungeon-\u00e9-\U0001f3f0': [1842921623, 3667179514, 3647425286],
        }
        for value, expected in vectors.items():
            with self.subTest(seed=value):
                rng = generator.Rng(value)
                self.assertEqual([int(rng.random() * 4294967296) for _ in expected], expected)
        self.assertEqual(generator.Rng(0).random(), generator.Rng('0').random())

    def test_generation_is_isolated_and_repeats_quality_retries(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')):
                original_state = random.getstate()
                log = io.StringIO()
                with contextlib.redirect_stdout(log):
                    # '2' needs a quality retry, so repeating it also checks retried generations reproduce.
                    generator.generate(seed='2', num_objects_to_place=150)
                    first = (root / 'bin' / 'level1.map').read_bytes()
                    generator.generate(seed=None, num_objects_to_place=150)
                    generator.generate(seed='', num_objects_to_place=150)
                    generator.generate(seed='unrelated', num_objects_to_place=150)
                self.assertIn('Dungeon quality check failed', log.getvalue())
                self.assertEqual(random.getstate(), original_state)
                with contextlib.redirect_stdout(io.StringIO()):
                    generator.generate(seed='2', num_objects_to_place=150)
                self.assertEqual(first, (root / 'bin' / 'level1.map').read_bytes())

    def test_python_matches_godot(self):
        godot = os.environ.get('GODOT_BIN') or shutil.which('godot')
        if not godot:
            self.skipTest('Set GODOT_BIN or put godot on PATH to compare generators')
        cases = [
            {'seed': 'test-seed', 'numObjectsToPlace': 150},
            {'seed': 0, 'numObjectsToPlace': 225},
            {'seed': '00042', 'numObjectsToPlace': 150},
            {'seed': 'dungeon-\u00e9-\U0001f3f0', 'numObjectsToPlace': 150},
            {'seed': 'progression', 'numObjectsToPlace': 150, 'weaponProgression': True, 'dungeonDepth': 1},
            {'seed': 'progression', 'numObjectsToPlace': 600, 'weaponProgression': True, 'dungeonDepth': 8},
            {'seed': '1', 'numObjectsToPlace': 600},
            {'seed': '-123', 'numObjectsToPlace': 150, 'startX': -5200.5, 'startZ': 2600.5},
            {'seed': '0', 'numObjectsToPlace': 150},
            {'seed': 'test-seed', 'numObjectsToPlace': 150},
        ]
        cases.extend({'seed': str(i), 'numObjectsToPlace': 150,
                      'weaponProgression': True, 'dungeonDepth': 3 if i % 2 else 6}
                     for i in range(20))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            case_file = root / 'cases.json'
            case_file.write_text(json.dumps(cases), encoding='utf-8')
            result = subprocess.run(
                [godot, '--headless', '--xr-mode', 'off', '--path', str(Path(__file__).resolve().parents[1]),
                 '-s', 'res://tests/generator_snapshots.gd', '--', str(case_file), str(root)],
                capture_output=True, text=True, timeout=120,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertNotIn('SCRIPT ERROR', result.stderr)
            with patch.object(generator, '__file__', str(root / 'tools' / 'generator.py')), \
                    contextlib.redirect_stdout(io.StringIO()):
                for i, options in enumerate(cases):
                    with self.subTest(options=options):
                        generator.generate(
                            seed=options['seed'], num_objects_to_place=options['numObjectsToPlace'],
                            start_x=options.get('startX', 5200), start_z=options.get('startZ', 2600),
                            weapon_progression=options.get('weaponProgression', False),
                            dungeon_depth=options.get('dungeonDepth', 1),
                        )
                        generated = (root / 'bin' / 'level1.map').read_bytes()
                        self.assertEqual(generated, (root / f'{i}.map').read_bytes())
                        if options['seed'] == '1' and options['numObjectsToPlace'] == 600:
                            self.assertIn(b' XENOID xenoid ', generated)
                            self.assertIn(b' SLITH slith ', generated)
                            self.assertIn(b' CHICKENMAN chickenman ', generated)


class WeaponProgressionTests(unittest.TestCase):
    def test_generation_tracks_previous_weapon_and_resets_each_dungeon(self):
        choose_weapon = generator.choose_progression_weapon
        history = []

        def record_choice(level, depth, previous, rng):
            if previous:
                self.assertEqual(previous, history[-1][1])
            weapon = choose_weapon(level, depth, previous, rng)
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
                                       dungeon_depth=8, weapon_progression=True)
                    self.assertGreater(len(history), 1)
                    self.assertEqual(history[0][0], '')
                    self.assertTrue(any(previous for previous, _ in history))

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
                expected_repeats = 2000 if tier == len(generator.WEAPON_TIERS) - 1 else 1800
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
                                       dungeon_depth=8, weapon_progression=False)
                    self.assertEqual(default_map, (root / 'bin' / 'level1.map').read_text())


if __name__ == '__main__':
    unittest.main()
