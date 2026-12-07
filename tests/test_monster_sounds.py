import re
import unittest
from pathlib import Path, PureWindowsPath


ROOT = Path(__file__).resolve().parents[1]


class MonsterSoundTests(unittest.TestCase):
    def test_every_monster_config_has_barks(self):
        monster_text = (ROOT / "scripts" / "monster.gd").read_text(encoding="utf-8")
        configs_match = re.search(
            r"static var CONFIGS\s*:=\s*\{(?P<body>.*?)^\}",
            monster_text,
            re.DOTALL | re.MULTILINE,
        )
        self.assertIsNotNone(configs_match, "Could not find static var CONFIGS")

        names = re.findall(r'^\s*"([^"]+)":\s*\{', configs_match.group("body"), re.MULTILINE)
        missing = []
        for index, name in enumerate(names):
            start = configs_match.group("body").find(f'"{name}": {{')
            next_start = (
                configs_match.group("body").find(f'"{names[index + 1]}": {{', start + 1)
                if index + 1 < len(names)
                else len(configs_match.group("body"))
            )
            segment = configs_match.group("body")[start:next_start]
            if '"barks":' not in segment:
                missing.append(name)
        self.assertEqual([], missing, f"Monster configs missing barks: {missing}")

    def test_config_sounds_exist_in_sounds_dat_and_on_disk(self):
        monster_text = (ROOT / "scripts" / "monster.gd").read_text(encoding="utf-8")
        configs_match = re.search(
            r"static var CONFIGS\s*:=\s*\{(?P<body>.*?)^\}",
            monster_text,
            re.DOTALL | re.MULTILINE,
        )
        self.assertIsNotNone(configs_match, "Could not find static var CONFIGS")

        configured = set(re.findall(
            r'"(?:painSound|deathSound|weaponSound|yellSound|sound)"\s*:\s*"([^"]+\.wav)"',
            configs_match.group("body"),
            re.IGNORECASE,
        ))
        self.assertTrue(configured, "CONFIGS contains no WAV sound entries")

        dat_files = set()
        sounds_dat = (ROOT / "bin" / "sounds.dat").read_text(encoding="utf-8")
        for line in sounds_dat.splitlines():
            match = re.match(r"^\s*(?:WAV|MID|LOP)\s+\S+\s+(.+?)\s*$", line, re.IGNORECASE)
            if not match:
                continue
            path = match.group(1).replace("/", "\\")
            filename = PureWindowsPath(path).name
            if filename.lower().endswith(".wav"):
                dat_files.add(filename.lower())

        disk_files = {path.name.lower() for path in (ROOT / "Sounds").iterdir() if path.is_file()}

        missing_from_dat = sorted(
            (filename for filename in configured if filename.lower() not in dat_files),
            key=str.lower,
        )
        missing_from_disk = sorted(
            (filename for filename in configured if filename.lower() not in disk_files),
            key=str.lower,
        )

        self.assertEqual([], missing_from_dat,
                         f"CONFIGS sounds missing from bin/sounds.dat: {missing_from_dat}")
        self.assertEqual([], missing_from_disk,
                         f"CONFIGS sounds missing from Sounds/: {missing_from_disk}")


if __name__ == "__main__":
    unittest.main()
