"""The offline Python generator must match the game's generator (scripts/generator.gd) byte for byte.

What the generator should do is tested once, in tests/suites/generator.gd; comparing the maps covers the rest.
"""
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
                      'weaponProgression': True, 'dungeonDepth': i % 10 + 1}
                     for i in range(20))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'tools').mkdir()
            (root / 'bin').mkdir()
            case_file = root / 'cases.json'
            case_file.write_text(json.dumps(cases), encoding='utf-8')
            result = subprocess.run(
                [godot, '--headless', '--xr-mode', 'off', '--path', str(Path(__file__).resolve().parents[1]),
                 '-s', 'res://tests/support/generator_snapshots.gd', '--', str(case_file), str(root)],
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


if __name__ == '__main__':
    unittest.main()
