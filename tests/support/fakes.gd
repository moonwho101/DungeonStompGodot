# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Test doubles shared by the suites.
#
# DungeonGame is the real Game with real effects, UI and minimap, but no frame loop, XR or sound; use it for
# anything about the player, items, saving or whole levels. ArenaGame is the few members a Monster needs, for
# AI tests that simulate thousands of frames.
extends RefCounted

static var _data: DungeonGame # parsed game data, shared by every DungeonGame because loading it takes most of a second


static func clear_shared() -> void:
	FastUI._fonts.clear()
	if _data != null:
		_data.free()
		_data = null


class SilentAudio:
	extends AudioManager
	var sounds: Array[String] = [] # non-positional sounds, in order

	func _ready() -> void:
		pass

	func play_sound(filename: String, _volume: float = 1.0) -> void:
		sounds.append(filename)

	func play_world_sound(_filename: String, _origin: Vector3, _volume: float, _attack_warning := false) -> void:
		pass

	func play_pickup_sound(_is_health: bool = true) -> void:
		pass

	func stop_world_sounds() -> void:
		pass

	func set_paused(_paused: bool) -> void:
		pass

	func start_next_music_track() -> void:
		pass

	func stop_music() -> void:
		pass


class RecordingEffects:
	extends Effects
	var texts: Array[String] = []

	func create_floating_text(text: String, pos: Vector3, css: String = "#38bdf8") -> void:
		texts.append(text)
		super(text, pos, css)


class FastUI:
	extends GameUI
	static var _fonts := {} # loading the system fonts is most of the cost of building the UI

	func _sys_font(names: Array, weight: int) -> SystemFont:
		var key := [names, weight]
		if not _fonts.has(key):
			_fonts[key] = super(names, weight)
		return _fonts[key]


class DungeonGame:
	extends Game
	var launched: Array = [] # [spell, ray] of every projectile the player launched

	func _ready() -> void:
		pass

	func _process(_delta: float) -> void:
		pass

	# Keeps the model and texture caches for the next test; the runner clears them at the end.
	func _exit_tree() -> void:
		_finish_background_save()
		clear_current_world()

	# Ignores a developer's own bin/level99.map, which would replace every generated level.
	func _new_level_map_text(opts: Dictionary) -> String:
		return _generate_map_text(opts)

	func launch_projectile(type: String, ray: Array = []) -> void:
		launched.append([type, ray])
		super(type, ray)


# A DungeonGame in the tree, standing at (0, 100, 0) in an empty world and looking along -Z. Free it when done.
# Pass an instance of a subclass to override more of the game.
static func dungeon_game(root: Node, game: DungeonGame = null) -> DungeonGame:
	if game == null:
		game = DungeonGame.new()
	game.world_root = Node3D.new()
	game.camera = Camera3D.new()
	game.camera.rotation_order = EULER_ORDER_YXZ
	game.fx = RecordingEffects.new()
	game.audio = SilentAudio.new()
	game.ui = FastUI.new()
	game.ui.game = game
	game.gamepad = GamepadInput.new()
	game.gamepad.game = game
	root.add_child(game)
	for child: Node in [game.world_root, game.camera, game.fx, game.audio, game.ui, game.gamepad]:
		game.add_child(child)
	if _data == null:
		_data = DungeonGame.new()
		_data._ensure_data_loaded()
	game.texture_manager = _data.texture_manager
	game.objects_parser = _data.objects_parser
	game.model_list = _data.model_list
	game._data_loaded = true
	Materials.texture_manager = game.texture_manager
	game.camera.position = Vector3(0, CollisionWorld.EYE_HEIGHT, 0)
	game.playing = true
	game.game_started = true
	game.world_ready = true
	game.ui.show_menu(false)
	game.ui.show_loading(false)
	return game


# Adds a monster the way a level does, with its feet on `floor_position`.
static func spawn(game: Game, family: String, floor_position: Vector3) -> Monster:
	var inst := Parsers.MapInstance.new()
	inst.model_name = family
	inst.x = floor_position.x
	inst.y = floor_position.y
	inst.z = floor_position.z
	game._place_md2_instance(inst, game.model_list.get_model_by_name(family))
	game.collision.index_actors(game.monsters)
	return game.monsters.back()


# Places a 3DS prop (chest, barrel, item, ...) the way a level does.
static func place(game: Game, model_name: String, position: Vector3) -> void:
	var inst := Parsers.MapInstance.new()
	inst.model_name = model_name
	inst.x = position.x
	inst.y = position.y - 50.0
	inst.z = position.z
	game._place_3ds_instance(inst, game.model_list.get_model_by_name(model_name), model_name, {})


class QuietAudio:
	extends RefCounted

	func play_world_sound(_file: String, _position: Vector3, _volume: float, _warning := false) -> void:
		pass


class QuietEffects:
	extends RefCounted
	var texts: Array[String] = []
	var particles := 0
	var last_text_position := Vector3.ZERO

	func emit_particle(_x: float, _y: float, _z: float, _vx: float, _vy: float, _vz: float,
			_color: int, _size: float, _life: float) -> void:
		particles += 1

	func create_floating_text(text: String, pos: Vector3, _css: String = "") -> void:
		texts.append(text)
		last_text_position = pos


class ArenaGame:
	extends RefCounted
	var dungeon_depth := 1
	var world_root := Node3D.new()
	var collision := CollisionWorld.new()
	var monsters: Array = []
	var fall_recovery_y := -1000.0
	var player_start_pos := Vector3(500, 128, 500)
	var target := Vector3(0, 100, 0)
	var audio := QuietAudio.new()
	var fx := QuietEffects.new()
	var damage := 0.0
	var shots := 0
	var drops := 0
	var xp := 0.0

	func player_position() -> Vector3:
		return target

	func damage_player(amount: float) -> void:
		damage += amount

	func vibrate(_ms: int, _weak: float, _strong: float) -> void:
		pass

	func launch_monster_projectile(_monster: Monster, _spell: String, _target: Vector3) -> void:
		shots += 1

	func drop_treasure(_position: Vector3) -> void:
		drops += 1

	func award_player_xp(amount: float) -> void:
		xp += amount

	# The AI doesn't depend on the mesh, so every family can borrow one model.
	func spawn(model: MD2Model, family: String) -> Monster:
		var mesh := model.create_instance("")
		world_root.add_child(mesh)
		return Monster.new(self, model, mesh, null, null, Monster.get_config(family), Vector3(0, 50, 0), 0.0, 1.0)

	func cleanup() -> void:
		collision.clear()
		monsters.clear()
		world_root.free()
		Monster.clear_shared()
