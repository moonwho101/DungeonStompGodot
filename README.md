<div align="center">

# ⚔️ DUNGEON STOMP ⚔️

[![Play WebXR](https://img.shields.io/badge/%E2%96%B6%20PLAY-WebXR%20in%20Browser-ff3b30?style=for-the-badge)](https://moonwho101.github.io/DungeonStompGodot/)
[![Meta Horizon Store](https://img.shields.io/badge/Meta%20Horizon%20Store-Get%20Dungeon%20Stomp-0866ff?style=for-the-badge&logo=meta&logoColor=white)](https://www.meta.com/experiences/dungeon-stomp/1509871762208034/)
[![SideQuest](https://img.shields.io/badge/SideQuest-Get%20it%20on%20Quest-ff6f00?style=for-the-badge&logo=meta&logoColor=white)](https://sidequestvr.com/app/64231/dungeon-stomp)
[![Meta Quest 3](https://img.shields.io/badge/Meta%20Quest%203-Native%20APK-1c1e20?style=for-the-badge&logo=meta&logoColor=white)](#-meta-quest-3--native-apk)
[![Windows](https://img.shields.io/badge/Windows-Desktop%20%2B%20PCVR-0078d4?style=for-the-badge&logo=windows&logoColor=white)](#-windows-desktop--pcvr)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org)
[![MIT License](https://img.shields.io/badge/License-MIT-22c55e?style=for-the-badge)](LICENSE)

![Dungeon Stomp key art: a skeleton warrior advancing down a torch-lit stone corridor](verification/screenshots/s12.png)

### Swing a sword. Hurl a fireball. Hear the monster before you see it.
**The Godot 4 edition of the first-person VR dungeon crawler for your browser, Meta Quest, and PC.**


## 🔥 [▶ PLAY NOW IN WEBXR — FREE, IN YOUR BROWSER](https://moonwho101.github.io/DungeonStompGodot/) 🔥

**No download. No sideloading. No account.** Open the link in **Meta Quest Browser**, press **Enter VR**, and descend.

### 🥽 [**GET DUNGEON STOMP IN THE META HORIZON STORE**](https://www.meta.com/experiences/dungeon-stomp/1509871762208034/)

### 🥽 [Now available on SideQuest for Meta Quest](https://sidequestvr.com/app/64231/dungeon-stomp)

### 🎮 [Play Dungeon Stomp VR on itch.io](https://moonwho101.itch.io/dungeon-stomp-vr)

<p><a href="https://www.nxtwebxr.com/games/dungeon-stomp-vr/"><img src="https://www.nxtwebxr.com/badge.svg" width="232" height="52" alt="Featured on NXT/WebXR" style="border: 0px; cursor: pointer; max-width: 100%; height: auto !important; vertical-align: middle;"></a></p>

**[Features](#%EF%B8%8F-why-youll-want-to-play-it)** · **[WebXR](#-webxr--play-in-the-browser)** · **[Quest 3](#-meta-quest-3--native-apk)** · **[Windows](#%EF%B8%8F-windows-desktop--pcvr)** · **[Project tour](#-project-tour)** · **[History](#-from-directx-7-to-a-tracked-sword)**

</div>

> *You hear a sorcerer muttering around the corner. A goblin's cackle echoes from the left, exactly where it's standing. You raise your hand and ready a Fireball for the far end of the hall... or close the distance and swing.*

**Dungeon Stomp** is [Mark Longo](https://github.com/moonwho101)'s first-person dungeon crawler, first written in C++ and DirectX 7 in 2001 and rebuilt from the ground up in **Godot 4**. The classic monsters, maps, and sounds now share the dungeon with procedurally generated levels, monsters with personalities, 3D positional audio, and **a sword that follows your hand**. Current version: **1.0.5**.

---

## 🗡️ Why you'll want to play it

| | |
|---|---|
| 🥽 **Real VR melee** | Your sword strikes only when its blade crosses a monster mid-swing. It reads the motion of your hand, not a button press. |
| 🖐️ **Bare-hand sorcery** | Put the controllers down: grip the sword in your fist, throw a Fireball with an open palm, and pull loot across the room. [All gestures](#%EF%B8%8F-hand-tracking-gestures). |
| 🌐 **Plays in the browser** | WebXR runs on Quest straight from a URL. Share the link and your friends are in, with nothing to install. |
| 👹 **33 monster types** | Goblins, skeletons, wraiths, hydras, necromancers, and dragons, with Slith, Xenoid, and Chickenman lurking in the deepest rooms. |
| 🧠 **Monsters with personalities** | Eight temperaments: **Brute, Berserker, Coward, Cunning, Show-off, Pack Leader, Drowsy, and Vigilant**. A wounded coward runs. A pack leader brings friends. Spellcasters keep their distance and fire back. |
| 🔮 **Steel and sorcery** | Ten melee weapons, from the starting Axe to the **Super Flame Sword**, plus four spells: **Magic Missile, Fireball, Lightning, and Healing**. |
| 🎲 **Endless dungeons** | Pick a seed and size, or let it roll. The same seed and settings always rebuild the same dungeon. |
| 🔊 **Hear them first** | Positional audio tells you where every growl, spell, and sliding door is coming from. |
| 📈 **RPG progression** | Loot chests and barrels, drink potions, collect scrolls and spellbooks, earn XP, and level up for more max HP. |
| 💾 **Pick up where you left off** | The game autosaves. **Resume** restores your stats, gear, opened doors, looted chests, and slain monsters. |

---

## 🏰 Your first descent

1. **Explore.** Start a new game, or open the **Dungeon Generator** and choose your own. Check side rooms for chests and listen before you open the next door.
2. **Fight and loot.** Swing up close and cast at range. Walls block melee, and casters need a clear shot when their spell releases, so duck behind cover during the windup. Potions and cheese heal you; the mushroom heals you fully.
3. **Find the portal.** The blue arrow on the radar minimap points to the exit and becomes a pulsing target when you're close. Step through to descend. Every level down, monsters gain health and damage.

If you die, you return to the entrance with your XP and gear.

**Dungeon Generator:** set the size, a seed, and **Weapon Progression**; choices are saved and apply to new games and later levels. **Generate Dungeon** replaces the current dungeon and keeps your hero. Leave the seed empty for a random dungeon each time, or press **Use This Seed** to keep the one you're in. Seeds are text, so `00042` and `42` differ.

**Weapon Progression** (off by default) starts with the Flame and Bastard swords and unlocks one more per depth: Battle Axe, Ice Sword, Lightning Sword, Morning Star, Spiked Flail, Split Sword, and the Super Flame Sword at depth 8. Finding a weapon you already own grants 15 XP.

<details>
<summary><strong>🔧 Under the hood: maps and seeds</strong></summary>

- [The game](scripts/generator.gd) and [the Python tool](tools/generate_dungeonNewObjects.py) build byte-identical maps from the same seed and settings. Changing the generator or its rooms can change what a seed produces.
- `python tools\generate_dungeonNewObjects.py --seed "my-seed" --count 225` writes a map offline, **overwriting** the bundled `bin/level1.map`. Add `--weapon-progression --dungeon-depth 3` to match those settings.
- If `bin/level99.map` exists, it replaces random generation for new games and later levels; **Generate Dungeon** still generates.
- Custom, bundled, and older saved maps have no recorded seed, so the main menu shows **Unavailable**.

</details>

---

## 🌐 WebXR — play in the browser

### **👉 [moonwho101.github.io/DungeonStompGodot](https://moonwho101.github.io/DungeonStompGodot/) 👈**

1. On your Quest, open **Meta Quest Browser** and go to the link above.
2. Wait for the dungeon to load, then press **Enter VR** on the main menu.
3. Allow the immersive session when asked. You're in.

Without a headset, the same page plays as a flat-screen game with keyboard and mouse. The **Enter VR** button tells you if your browser doesn't support immersive VR.

**Prefer a pure browser game?** Try [Dungeon Stomp Three.js on itch.io](https://moonwho101.itch.io/dungeon-stomp-threejs), a separate JavaScript/WebGL edition.

<details>
<summary><strong>🔧 Under the hood: the Web export</strong></summary>

- The **`DungeonStomp`** preset (capital D and S) targets **Web** and exports to [docs/](docs/), which GitHub Pages serves directly. Rebuild the live site with:

  ```powershell
  godot --headless --xr-mode off --path . --export-release "DungeonStomp" docs/index.html
  ```

- The build is single-threaded and uses Godot's Compatibility renderer, with spotlights off. Immersive WebXR needs HTTPS and a user gesture; GitHub Pages provides the HTTPS.
- The [XR rig](scripts/xr_rig.gd) exists only while a WebXR session runs. Buttons match the native Quest controls, and leaving the session returns you to the paused desktop menu.
- The [data export plugin](addons/data_export/plugin.gd) packs only the file types the game reads, keeping `index.pck` under GitHub's 100 MB file limit.

</details>

---

## 🥽 Meta Quest 3 — native APK

For the full standalone experience, **[get Dungeon Stomp from the Meta Horizon Store](https://www.meta.com/experiences/dungeon-stomp/1509871762208034/)** or **[install it from SideQuest](https://sidequestvr.com/app/64231/dungeon-stomp)**. It supports Quest 2, Quest 3, Quest 3S, and Quest Pro, though only Quest 3 performance has been [measured](#quest-performance-comparisons). **Your right controller is your weapon.** Equip a spell, and the same hand becomes your aim.

| Quest control | Action |
|---|---|
| **Swing the right controller** | Strike with a melee weapon; with any weapon or staff, open the door, chest, or barrel you are near and facing |
| Right trigger | Cast the equipped spell / select on the floating menu |
| Left stick / click | Move toward where you're looking / toggle sprint |
| Right stick ← → | Smooth turn |
| A / B | Jump / open a door or chest (back in menus) |
| X / Y | Previous / next weapon or spell |
| Left trigger or left menu button | Pause / resume |

### 🖐️ Hand tracking gestures

Put the controllers down and the game switches to your hands; pick them up and it switches back. It works in the Quest build and in browsers with WebXR hand tracking, once hand tracking is enabled in the headset's settings. The left hand moves you; the right hand fights and casts.

| Gesture | Action |
|---|---|
| **Swing your right fist** | Strike, or open the door, chest, or barrel you are near and facing |
| **Close your left hand (fist or pinch) and push** | Grab a joystick: forward/back walks, further forward sprints, sideways turns. Let go to stop |
| Right index pinch | Cast the equipped spell / select in menus |
| Right index pinch + drag sideways | Turn (with a weapon equipped) |
| Right middle-finger pinch | Next weapon or spell; drag sideways to scroll |
| Close an open hand | Open a nearby door or chest; otherwise pull the loot you're reaching for |
| Flick both hands up | Jump |
| Hold your open left palm up to your face until it lights up gold | Menu / back / resume |

**Right-hand spell signs** cast even with a weapon equipped. Hold the sign until your palm lights up and clicks, then push it at the target:

| Sign | Spell |
|---|---|
| Open palm, facing forward | Fireball, or the equipped spell |
| Index and middle finger | Magic Missile |
| Index and little finger ("horns") | Lightning |
| Open palm held over your heart (no push) | Healing, if you are hurt |

Hand-aimed spells bend slightly towards a monster near your aim. **Options → Hand Tracking** turns gestures or spell signs off. **Left Hand Strafes** gives a twin-stick layout: the left hand strafes and a right pinch + drag turns. **Always Show Hands** also draws your gauntlets while you hold controllers. In WebXR, only **Always Show Hands** is offered; gestures and spell signs stay on.

**Build and install:** Open [project.godot](project.godot) in Godot **4.7.2**, install the export templates, and set the Android and Java SDK paths. Export a debug APK with the **`dungeonstomp`** preset (lowercase). With Developer Mode on and USB debugging authorized, run:

```sh
adb install -r "Dungeon Stomp.apk"
```

Then launch **Dungeon Stomp** from **Unknown Sources**.

<details>
<summary><strong>🔧 Under the hood: the Quest build</strong></summary>

- **Package:** A Gradle-built `arm64-v8a` APK using Godot's Mobile renderer (Vulkan) with dynamic foveation. The [data export plugin](addons/data_export/plugin.gd) packs all game data inside it.
- **VR Graphics:** **Automatic Graphics** uses 2× MSAA with spotlights off, at 1.0× resolution and 90 Hz on Quest 3/3S, or 0.85× and 72 Hz on other headsets. Turn it off to choose 0.70×–1.25× resolution, Off/2×/4× MSAA, 72–120 Hz, and spotlights yourself. An unsupported rate falls back to the next one below. Restart to apply. Native OpenXR only.
- **Melee:** One tracked meter is 60 dungeon units. Swing speed is measured relative to your head, so walking with a still sword isn't a swing, and each swing hits a monster only once. Swings open things within 2 m, but not through walls.
- **Hand tracking:** [HandGestures](scripts/hand_gestures.gd) works from joint positions alone, so Quest, WebXR, and PCVR share it; its tuning constants are at the top. Good lighting helps with fast swings.
- **Tuning gestures:** Debug builds log each hand's gesture, finger curls, and palm: `adb logcat -s godot | findstr HAND`. `HandPoseSim.measured()` turns logged curls into test hands.

</details>

---

## 🖥️ Windows desktop & PCVR

Open [project.godot](project.godot) in Godot **4.7.2** and press **F5**. Click the window to capture the mouse.

| Keyboard & mouse | Gamepad | Action |
|---|---|---|
| **WASD** / arrows | Left stick | Move |
| Mouse | Right stick | Look |
| **Left-click** | Right trigger | Attack / cast |
| **Shift** | Left trigger / left stick click | Sprint |
| **Space** | A | Jump |
| **E** | X | Open a door or chest |
| **Q / Z** | Bumpers / D-pad ← → / Y | Cycle weapons and spells |
| **Esc** | Start | Pause / resume |
| **G** | — | Generate a brand-new dungeon |
| **F** | — | Toggle fly mode (Space / C to rise and sink) |
| **M** · **H** · **N** | D-pad ↑ · — · D-pad ↓ | Toggle music · HUD · normal maps |
| **I** · **K** | Back · — | Cheats: god mode · unlock every weapon and add spells |

**Options** also covers the sky, fullscreen, look sensitivity, and vibration.

**Distribute a Windows build** with the **`Windows Desktop`** preset, and ship the `Assets/`, `bin/`, `Sounds/`, and `Midi/` folders next to `DungeonStomp.exe`; the game reads them from disk.

If an OpenXR runtime and headset are active, Windows starts in **PCVR**. To force the flat-screen view, launch `DungeonStomp.exe -- --no-xr`.

---

## 🧱 Project tour

| Path | What lives there |
|---|---|
| [scripts/game.gd](scripts/game.gd) | Main controller: world building, player, combat, items, saving, and the frame loop |
| [scripts/monster.gd](scripts/monster.gd) | Monster AI states, personalities, spellcasting, and stats |
| [scripts/generator.gd](scripts/generator.gd) | Seeded procedural dungeon generator using the same RNG as the browser edition |
| [scripts/xr_rig.gd](scripts/xr_rig.gd) | OpenXR/WebXR rig, tracked melee, and VR controls |
| [scripts/hand_gestures.gd](scripts/hand_gestures.gd) · [scripts/hand_visual.gd](scripts/hand_visual.gd) · [scripts/hand_pose_sim.gd](scripts/hand_pose_sim.gd) | Hand gestures, gauntlet rendering, and simulated hands |
| [scripts/md2.gd](scripts/md2.gd) · [scripts/tds.gd](scripts/tds.gd) · [scripts/parsers.gd](scripts/parsers.gd) · [scripts/data_paths.gd](scripts/data_paths.gd) | Runtime loaders for Quake II MD2 models, 3D Studio props, and classic level data |
| [scripts/effects.gd](scripts/effects.gd) · [scripts/materials.gd](scripts/materials.gd) · [scripts/space_sky.gd](scripts/space_sky.gd) | Lights, particles, blood, floating text, materials, and the sky |
| [scripts/audio.gd](scripts/audio.gd) | Positional sound effects and MP3 music |
| [scripts/ui.gd](scripts/ui.gd) · [scripts/minimap.gd](scripts/minimap.gd) | Menus, HUD, and radar minimap |
| [scripts/gamepad.gd](scripts/gamepad.gd) · [scripts/collision.gd](scripts/collision.gd) | Gamepad input and world collision |
| [addons/data_export/](addons/data_export/) | Packs game data into Android and Web builds, and adds the Quest manifest entries |
| [docs/](docs/) | Live WebXR build served by GitHub Pages |
| [tests/](tests/) | Automated tests, test levels, and recorded Quest performance captures |
| [tools/](tools/) | Python tools that build rooms, models, textures, and maps, plus Quest performance scripts |

### Run the tests

```powershell
godot --headless --xr-mode off --path . -s res://tests/test_runner.gd
```

Add options after `--`: `--suite=combat,loot` runs only those suites, `--test=portal` only tests with that in their name, and `--verbose` lists every check. The `rendering` suite reads pixels, so it needs a GPU: drop `--headless` to include it.

| Suites | What they cover |
|---|---|
| `player` · `combat` · `loot` · `monsters` | Health, levelling, weapons, spells, chests, doors, the exit portal, and monster AI |
| `saving` · `dungeons` · `generator` · `generator_menu` | Resuming, descending, walking generated dungeons from start to exit, and seeds |
| `assets` · `parsers` · `collision` · `props` | Every model, texture, sound, and song loads; file formats; physics; batching |
| `effects` · `minimap` · `options` · `rendering` | Particles and lights, the radar, saved options, and rendered pixels |
| `xr` · `hands` | VR swings, locomotion, WebXR sessions, and hand gestures |

To add a test, write a `test_*` method in [tests/suites/](tests/suites/); [Fakes.dungeon_game()](tests/support/fakes.gd) gives you a playable game. Tests also fail on logged errors or leaked nodes, and never touch your saved run.

`python -m unittest discover -s tests -p "test_*.py"` checks that the Python generator matches the game and that the cathedral matches its builder. Set `$env:GODOT_BIN` to the Godot console executable (or put `godot` on `PATH`), or the map comparison is skipped.

### Quest performance comparisons

The latest [Quest 3 session](tests/performance/quest3-20261223-114252-summary.md) ran the default graphics settings (1.0×, 90 Hz) for 18 minutes and averaged **88.8 FPS**, with 4 one-second samples below 60. Quest 2, Quest 3S, and Quest Pro haven't been measured. [Meta requires](https://developers.meta.com/horizon/resources/vrc-quest-performance-1/) a sustained 60 FPS, which an average doesn't prove.

Record with **OVR Metrics Tool on the headset**; desktop and simulated-XR FPS don't count. Then pull the newest capture into `tests/performance/` with a summary compared to the previous one:

```powershell
python tools/quest_perf_capture.py   # --list, --capture, --csv, --serial and more: see --help
```

<details>
<summary><strong>🔧 Under the hood: controlled comparisons</strong></summary>

`--perf-test` loads the cathedral (or any `--test-level`) and neither reads nor writes saves or options. Add `--autostart` to skip the menu, and at most one change to compare against that baseline:

| Additional flag | What it isolates |
|---|---|
| `--perf-disable=lamp-lights` | Lamp lights; their glow stays |
| `--perf-disable=dynamic-lights` | Spell, portal, and explosion lights |
| `--perf-disable=glare` | Lamp glow; the lights stay |
| `--perf-disable=normal-maps` | Normal-map shading |
| `--perf-scale=1.0`, `1.1` or `1.25` | Eye-buffer resolution, against the 0.85× baseline (native OpenXR only) |

- **On the headset:** export a separate APK with **Command Line > Extra Args** set to `-- --perf-test --autostart` plus the flag; the leading `--` is required. Clear Extra Args before a store build.
- **Compare fairly:** keep the map, route, and warm-up identical. Look at p95/p99 and dropped frames as well as the average, and don't add CPU and GPU times together; they overlap.
- **Approximate a slower headset:** `.\tools\quest_throttle.ps1` asks a connected Quest 3 for lower CPU/GPU levels, and `-c` resets them to defaults. Check the real levels in OVR Metrics. This is not Quest 2 emulation.

</details>

### Test levels

For repeatable visual checks, load a hand-built map instead of the random dungeon:

```powershell
godot --xr-mode off --path . -- --no-xr --test-level=long_corridor --autostart --pos=0,128,0 --rot=180,0 --screenshot=out.png --screenshot-delay=4
```

`--test-level=<name>` loads `tests/levels/<name>.map` (without a name, `bin/level99.map`) and never touches your saved run. `--rot=yaw,pitch` needs `--pos`. Add `--calm` to keep monsters from noticing you, or `--menu=options` to open a menu view.

Use `--xr-simulate` instead of `--no-xr` for the VR view, and add `--xr-simulate-hands=horns@push,fist@side` to show left and right hands as `pose@facing`. Poses are `relaxed`, `open`, `fist`, `two`, `horns`, `pinch` and `middle_pinch`; facings are `flat`, `side`, `push`, `face` and `heart`.

| Map | Use |
|---|---|
| [long_corridor](tests/levels/long_corridor.map) | ~14,000 units of straight corridor: distant geometry, fog, and sky |
| [cathedral](tests/levels/cathedral.map) | ROOM14, built by [room_cathedral.py](tools/room_cathedral.py) |
| [rotunda](tests/levels/rotunda.map) | ROOM08, built by [room_rotunda.py](tools/room_rotunda.py) |
| [slith_lair](tests/levels/slith_lair.map) · [xenoid_lair](tests/levels/xenoid_lair.map) · [chickenman_lair](tests/levels/chickenman_lair.map) | One monster each: model, weapon, and health bar |

---

## 📜 From DirectX 7 to a tracked sword

**[Mark Longo](https://github.com/moonwho101)** (**moonwho101** on GitHub and [itch.io](https://moonwho101.itch.io/)) began the [original Dungeon Stomp](https://github.com/moonwho101/DungeonStomp) in **2001**, writing it in C++ with Direct3D 7, DirectInput, and DirectSound. The first public beta shipped in **August 2002**, and the source was released under the MIT license in **2021**.

| Era | Edition |
|---|---|
| 2001–2002 | [Dungeon Stomp](https://github.com/moonwho101/DungeonStomp): C++ / DirectX 7 |
| Remaster | [Dungeon Stomp DirectX 12](https://github.com/moonwho101/DungeonStompDirectX12): physically based materials |
| Browser | [Dungeon Stomp Three.js](https://github.com/moonwho101/DungeonStompThreejs): JavaScript / WebGL |
| **Now** | **Dungeon Stomp Godot: Quest 3, WebXR, and Windows** ⬅ you are here |

This edition keeps that lineage in the files themselves. GDScript reads the [classic level data](scripts/parsers.gd), [Quake II–format MD2 characters and weapons](scripts/md2.gd), and [3D Studio props](scripts/tds.gd) at runtime. The sword you swing in VR is the same MD2 model from two decades ago; your hand now supplies the motion.

### MD2 model creators

| Model | Creator |
| --- | --- |
| 🐺 ALPHA Werewolf | **Andrew "ALPHAwolf" Gilmour** |
| 🧚 Bauul, Hueteotl, Winter's Faerie | **Evil Bastard** |
| 🐎 Centaur | **Scarecrow** |
| 🪲 Bug (Q2) | **Tatey** |
| 💀 Corpse | **Neuralstasis** |
| 😈 Demoness (Succubus) | **Pascal "Firebrandt" Jurock** |
| 🐉 Dragon Knight, Ogro | **Michael "Magarnigal" Mellor** |
| Fulimo | **Tim** |
| 👺 Goblin | **Conrad** |
| 🐲 Hydralisk | **warlord** |
| Ichabod | **Adam Ward (Gixter)** |
| 👹 Imp | **Paul Interrante & Brad Grace** |
| Insect | **Joe "Ebola" Woodrell** |
| 🧙 Necromancer | **Raven Software** |
| Necromicus | **Jade Moffatt Jones** |
| 🧌 Ogre | **Didier "The Doctor" Savanah** |
| Perelith Knight | **James Green** |
| 👻 Phantom, Wraith | **Burnt Kona** |
| Rider | **Blake** |
| Sorcerer | **E. Villiers** |
| 🐙 Tentacle | **Marcus Lutz** |
| Werewolf | **Brian Yee** |
| 🐔 Chickenman | **Frankie Hobbins** |
| 👽 Xenoid | **Dan Bickell** |
| 🦎 Slith | **Ryan Butts & Jeramy Cooke** |

---

<div align="center">

### ⚔️ [ENTER THE DUNGEON](https://moonwho101.github.io/DungeonStompGodot/) ⚔️

⭐ **If you enjoyed the descent, star the repo. It helps more adventurers find the dungeon.** ⭐

[MIT License](LICENSE) · [Model artists & credits](https://github.com/moonwho101/DungeonStomp#-model-credits) · [Privacy policy](https://moonwho101.github.io/DungeonStompGodot/policy.html) · [More games on itch.io](https://moonwho101.itch.io/)

</div>
