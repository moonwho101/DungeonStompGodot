# Dungeon Stomp

**Dungeon Stomp** is a first-person VR dungeon crawler originally written in C++ and DirectX 7 in 2001. This edition rebuilds the classic game in **Godot 4.7.2** for Quest, WebXR, and Windows.

[Play in the browser](https://moonwho101.github.io/DungeonStompGodot/)
· [Install from SideQuest](https://sidequestvr.com/app/64231/dungeon-stomp)
· [Three.js edition](https://github.com/moonwho101/DungeonStompThreejs)

<p align="center">
  <img src="verification/screenshots/s12.png" alt="Dungeon Stomp screenshot" width="720">
</p>

## Overview

- Hand-tracked sword combat in VR
- 33 monster types, including Slith, Xenoid, and Chickenman
- Eight monster personalities that affect behavior
- 10 melee weapons and four spells
- Procedural dungeons with repeatable seeded generation
- Positional audio, loot, potions, XP, and character progression
- Persistent saves for gear, doors, loot, monster deaths, and stats
- Desktop, PCVR, native Quest, and browser/WebXR builds

## Play

### WebXR

Open [the live WebXR build](https://moonwho101.github.io/DungeonStompGodot/) in Meta Quest Browser:

1. Wait for the game to load.
2. Press **Enter VR**.
3. Approve the immersive-session prompt.

The same page is also playable as a flat-screen keyboard-and-mouse game.

The Web export uses Godot's Compatibility renderer and the `DungeonStomp` export preset. Rebuild it with:

```powershell
godot --headless --path . --xr-mode off --export-release "DungeonStomp" docs/index.html
```

Web builds include sound effects but not MIDI music. The web PCK is kept below GitHub Pages' 100 MB limit, and the GitHub Pages deployment uses HTTPS.

### Meta Quest 3

Install [the SideQuest release](https://sidequestvr.com/app/64231/dungeon-stomp), or export and sideload the Android build yourself.

| Control | Action |
|---|---|
| Right controller swing | Attack with an equipped melee weapon |
| Right trigger | Cast the equipped spell or select a menu item |
| Left stick | Move |
| Right stick left/right | Smooth turn |
| Left stick click | Sprint |
| A | Jump |
| B | Open a door or chest |
| X / Y | Previous / next weapon or spell |
| Left trigger or left menu button | Pause / resume |

To build:

1. Open `project.godot` in Godot 4.7.2.
2. Install the matching export templates.
3. Configure Android SDK/Java SDK paths.
4. Export the lowercase `dungeonstomp` Android preset.

For a sideloaded APK:

```powershell
adb install -r "Dungeon Stomp.apk"
```

The Android build is an `arm64-v8a` OpenXR application. It uses the Mobile renderer and stores game data in the APK PCK.

### Windows

Open `project.godot` and press **F5** to run in Godot. Windows starts in PCVR when an OpenXR runtime and headset are active; use `--no-xr` for the flat-screen view:

```powershell
DungeonStomp.exe -- --no-xr
```

| Keyboard / mouse | Gamepad | Action |
|---|---|---|
| WASD / arrows | Left stick | Move |
| Mouse | Right stick | Look |
| Left-click | Right trigger | Attack / cast |
| Shift | Left stick click | Sprint |
| Space | A | Jump |
| E | X | Open door or chest |
| Q / Z | Bumpers or D-pad left/right | Cycle weapons / spells |
| Escape | Start | Pause / resume |
| G | - | Generate a new dungeon |
| F | - | Toggle fly mode |
| M / H / N | D-pad up / - / down | Music / HUD / normal maps |

The `Windows Desktop` export preset produces an x86-64 executable with an embedded PCK. Distribute the executable with the classic data folders if using disk-backed data:

```text
DungeonStomp.exe
Assets/
bin/
Sounds/
Midi/
```

## Gameplay

- Start a new run or enter the dungeon generator.
- Loot chests and barrels, collect potions and spell scrolls, and earn XP.
- Use melee weapons at close range or cast Magic Missile, Fireball, Lightning, or Healing.
- Monster personalities control behavior: Brute, Berserker, Coward, Cunning, Show-off, Pack Leader, Drowsy, and Vigilant.
- Follow the radar arrow to the exit. Deeper levels contain stronger monsters and higher-tier loot.
- Resume restores stats, equipment, opened doors, looted containers, and defeated monsters.

### Weapon progression

Weapon progression is disabled by default. It can be enabled in the dungeon generator or with the Python generator's `--weapon-progression` option.

| Dungeon depth | New unlock |
|---|---|
| 1 | Flame Sword, Bastard Sword |
| 2 | Battle Axe |
| 3 | Ice Sword |
| 4 | Lightning Sword |
| 5 | Morning Star |
| 6 | Spiked Flail |
| 7 | Split Sword |
| 8+ | Super Flame Sword |

The Axe, Magic Missile, Fireball, Lightning, and Healing are available initially. Unlocking and equipping a weapon is separate from collecting a duplicate: duplicates grant 15 XP and leave the equipped weapon unchanged.

The HUD shows the equipped weapon or spell in green when usable, and a spell in red when its charges reach zero.

## Dungeons and seeds

The Python and Godot generators share the UTF-16 FNV-1a hash, mulberry32 RNG, shuffle/sampling rules, rounding, and seeded quality checks.

Generate a map with the Python tool:

```powershell
python tools\generate_dungeonNewObjects.py --seed "my-seed" --count 225
```

This writes the bundled `bin/level1.map`. To enable weapon progression:

```powershell
python tools\generate_dungeonNewObjects.py --seed "my-seed" --count 225 --weapon-progression --dungeon-depth 3
```

Use a text or numeric seed for repeatable generation. Empty seeds are random. Generator settings persist in the menu. They apply to new games and subsequent generated levels.

If `bin/level99.map` exists, it overrides normal generation for new games, descents, startup, and the `G` desktop shortcut. The menu's **Generate Dungeon** action remains an explicit in-game generation override.

## Project layout

| Path | Purpose |
|---|---|
| `scripts/game.gd` | Main game loop, state, combat, inventory, saving, and map setup |
| `scripts/monster.gd` | Monster AI, personalities, combat, spells, and stats |
| `scripts/generator.gd` | Seeded procedural dungeon generator |
| `scripts/xr_rig.gd` | OpenXR/WebXR rig, controller input, and hand-tracked melee |
| `scripts/parsers.gd` | Classic level-data and material parsing |
| `scripts/md2.gd` | MD2 model loading |
| `scripts/tds.gd` | 3D Studio prop loading |
| `scripts/effects.gd` | Particles, blood, lights, and floating text |
| `scripts/audio.gd` | Sound effects and MIDI playback |
| `scripts/ui.gd` | Menus and HUD |
| `scripts/minimap.gd` | Radar minimap |
| `addons/data_export/` | Packs runtime data into Android and Web PCKs |
| `tests/` | Headless and visual-test support |
| `tools/` | Python generators and asset tools |
| `docs/` | Live WebXR export |

Opaque 3DS props are batched when practical; interactive, openable, and transparent props remain independent.

## Tests

Run the GDScript headless suite:

```powershell
godot --headless --xr-mode off --path . -s res://tests/test_runner.gd
```

The `--xr-mode off` argument prevents the headless run from waiting for XR runtime initialization.

Run the Python generator tests:

```powershell
python -m unittest discover -s tests -p test_generator.py
```

For byte-for-byte Python/Godot parity checks, set `GODOT_BIN` to the Godot console executable or put `godot` on `PATH`:

```powershell
$env:GODOT_BIN = "C:\godot\Godot_v4.7.2-stable_win64_console.exe"
python -m unittest discover -s tests -p test_generator.py
```

Generator tests write temporary maps; they do not replace `bin/level1.map`.

### Visual test levels

Load a named map in `tests/levels/`:

```powershell
godot --xr-mode off --path . -- --no-xr --test-level=long_corridor --autostart --pos=0,128,0 --rot=180,0 --screenshot=out.png --screenshot-delay=4
```

Use `--xr-simulate` instead of `--no-xr` to check the VR rig without a headset. `--test-level` by itself loads `bin/level99.map`. Named test levels ignore saved-run state and never modify the user's save.

| Level | Purpose |
|---|---|
| `long_corridor` | Distance, fog, sky, and corridor rendering |
| `slith_lair` | Slith model, weapon, and health bar |
| `xenoid_lair` | Xenoid model and health bar |
| `chickenman_lair` | Chickenman model and health bar |

Additional visual options include `--pos=x,y,z`, `--rot=yaw,pitch`, `--calm`, `--menu=<view>`, `--autostart`, `--screenshot=<path>`, and `--screenshot-delay=<seconds>`.

## Credits and history

Mark Longo (moonwho101) began [the original Dungeon Stomp](https://github.com/moonwho101/DungeonStomp) in C++ with Direct3D 7 in 2001. The original 2002 beta and later [DirectX 12 remaster](https://github.com/moonwho101/DungeonStompDirectX12) established the classic models and dungeon assets now used here.

This Godot edition keeps the original data formats where practical:

- GDScript reads classic map and object data.
- Quake II-era MD2 models provide characters and weapons.
- 3DS data provides props and scenery.
- MIDI and WAV data provide music and sound effects.

### MD2 model credits

- ALPHA Werewolf — Andrew "ALPHAwolf" Gilmour
- Bauul, Hueteotl, Winter's Faerie — Evil Bastard
- Centaur — Scarecrow
- Bug (Q2) — Tatey
- Corpse — Neuralstasis
- Demoness (Succubus) — Pascal "Firebrandt" Jurock
- Dragon Knight, Ogro — Michael "Magarnigal" Mellor
- Fulimo — Tim
- Goblin — Conrad
- Grey — RichB
- Hellspawn — Alcor
- Hydralisk — warlord
- Ichabod — Adam Ward (Gixter)
- Imp — Paul Interrante & Brad Grace
- Insect — Joe "Ebola" Woodrell
- Morbo/Brawn — Rowan Crawford (Sumaleth)
- Necromancer — Raven Software
- Necromicus — Jade Moffatt Jones
- Ogre — Didier "The Doctor" Savanah
- Orc — Boogieman
- Perelith Knight — James Green
- Phantom, Wraith — Burnt Kona
- Purgatori — Tom Colby
- Rider — Blake
- Sorcerer — E. Villiers
- Tentacle — Marcus Lutz
- Troll — Thargar
- Werewolf — Brian Yee
- Chickenman — Frankie Hobbins
- Xenoid — Dan Bickell
- Slith — Ryan Butts & Jeramy Cooke

The license is MIT. See [LICENSE](LICENSE) and the original project's [model credits](https://github.com/moonwho101/DungeonStomp#-model-credits).
