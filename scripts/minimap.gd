# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Circular minimap (port of minimap.js). The static level is baked once per level into a 2D mesh of
# floors and wall strokes, then drawn with a moving transform; doors, items, monsters and portals
# are drawn on top every refresh.
class_name Minimap
extends Control

const VIEW_RADIUS := 1600.0
const VIEW_RADIUS_SQ := (VIEW_RADIUS * 1.2) * (VIEW_RADIUS * 1.2)
const ENTITY_CELL_SIZE := VIEW_RADIUS * 1.2
const REDRAW_INTERVAL := 1.0 / 30.0
const FLOOR_COLOR := Color("#1f3050")
const WALL_COLOR := Color("#9fb3cf")
const WALL_WIDTH := 7.5 # 1.5 px on the browser's 200 px / 1000 unit tiles
const PORTAL_BLUE := Color("#38bdf8")
const PORTAL_BACK := Color("#071426")
const PORTAL_RING := Color("#d5f5ff")

var game # Game
var _level_mesh: ArrayMesh = null
var _baked_revision := -1
var _timer := 0.0
var _player_pos := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _font: SystemFont
var _entity_index_ready := false
var _door_cells: Dictionary = {}
var _chest_cells: Dictionary = {}
var _pickup_cells: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Segoe UI", "Arial", "sans-serif"])
	_font.font_weight = 700


func level_changed() -> void:
	_baked_revision = -1
	_entity_index_ready = false
	_door_cells.clear()
	_chest_cells.clear()
	_pickup_cells.clear()


func _entity_cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / ENTITY_CELL_SIZE), floori(pos.z / ENTITY_CELL_SIZE))


func _index_entity(cells: Dictionary, entity: Dictionary) -> void:
	var key := _entity_cell(entity.position)
	if not cells.has(key):
		cells[key] = []
	cells[key].append(entity)


func pickup_added(pickup: Dictionary) -> void:
	if _entity_index_ready:
		_index_entity(_pickup_cells, pickup)


func pickup_removed(pickup: Dictionary) -> void:
	if not _entity_index_ready:
		return
	var key := _entity_cell(pickup.position)
	var cell: Array = _pickup_cells[key]
	cell.erase(pickup)
	if cell.is_empty():
		_pickup_cells.erase(key)


func pickup_moved(pickup: Dictionary, position: Vector3) -> void:
	var changed := _entity_cell(pickup.position) != _entity_cell(position)
	if changed:
		pickup_removed(pickup)
	pickup.position = position
	if changed:
		pickup_added(pickup)


func _index_entities() -> void:
	for door: Dictionary in game.doors:
		_index_entity(_door_cells, door)
	for chest: Dictionary in game.chests:
		_index_entity(_chest_cells, chest)
	for pickup: Dictionary in game.active_pickups:
		_index_entity(_pickup_cells, pickup)
	_entity_index_ready = true


func _nearby_entities(cells: Dictionary, x: float, z: float) -> Array:
	var radius := VIEW_RADIUS * 1.2
	var min_cell := _entity_cell(Vector3(x - radius, 0, z - radius))
	var max_cell := _entity_cell(Vector3(x + radius, 0, z + radius))
	var nearby: Array = []
	for cx in range(min_cell.x, max_cell.x + 1):
		for cz in range(min_cell.y, max_cell.y + 1):
			var cell: Array = cells.get(Vector2i(cx, cz), [])
			nearby.append_array(cell)
	return nearby


func _bake() -> void:
	var cw: CollisionWorld = game.collision
	_baked_revision = cw.revision
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	for i in cw.static_count:
		if cw.tplanar[i] == 0:
			continue
		var ny: float = cw.tn[i].y
		var is_floor := ny > 0.6
		if not is_floor and absf(ny) > 0.35:
			continue # ceilings and slanted decor would only add clutter
		var a: Vector3 = cw.ta[i]
		var b: Vector3 = cw.tb[i]
		var c: Vector3 = cw.tc[i]
		if is_floor:
			verts.append(Vector2(a.x, a.z))
			verts.append(Vector2(b.x, b.z))
			verts.append(Vector2(c.x, c.z))
			colors.append(FLOOR_COLOR)
			colors.append(FLOOR_COLOR)
			colors.append(FLOOR_COLOR)
	# Walls go after floors so they are drawn on top.
	for i in cw.static_count:
		if cw.tplanar[i] == 0:
			continue
		var ny: float = cw.tn[i].y
		if ny > 0.6 or absf(ny) > 0.35:
			continue
		# A vertical wall triangle collapses to a line in plan view: keep its longest edge.
		var a := Vector2(cw.ta[i].x, cw.ta[i].z)
		var b := Vector2(cw.tb[i].x, cw.tb[i].z)
		var c := Vector2(cw.tc[i].x, cw.tc[i].z)
		var ab := a.distance_squared_to(b)
		var bc := b.distance_squared_to(c)
		var ca := c.distance_squared_to(a)
		var p := a
		var q := b
		if bc >= ab and bc >= ca:
			p = b
			q = c
		elif ca >= ab and ca >= bc:
			p = c
			q = a
		var d := q - p
		if d.length_squared() < 1e-6:
			continue
		var n := Vector2(-d.y, d.x).normalized() * (WALL_WIDTH * 0.5)
		var ext := d.normalized() * (WALL_WIDTH * 0.5)
		var p0 := p - ext + n
		var p1 := q + ext + n
		var p2 := q + ext - n
		var p3 := p - ext - n
		verts.append_array([p0, p1, p2, p0, p2, p3])
		for k in 6:
			colors.append(WALL_COLOR)
	_level_mesh = ArrayMesh.new()
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	_level_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func update_minimap(player_pos: Vector3, camera: Camera3D, delta: float) -> void:
	_timer += delta
	if _timer < REDRAW_INTERVAL:
		return
	_timer = 0.0
	_player_pos = player_pos
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	queue_redraw()


func _dots(points: PackedVector2Array, radius: float, color: Color) -> void:
	for p in points:
		draw_circle(p, radius, color)


func _draw() -> void:
	if game == null:
		return
	var size_px := minf(size.x, size.y)
	var c := size_px / 2.0
	var center := Vector2(c, c)
	var sc := c / VIEW_RADIUS
	var px := _player_pos.x
	var pz := _player_pos.z
	draw_rect(Rect2(Vector2.ZERO, Vector2(size_px, size_px)), Color("#0a0e17"))

	if not _entity_index_ready:
		_index_entities()
	if _baked_revision != game.collision.revision:
		_bake()
	if _level_mesh != null and _level_mesh.get_surface_count() > 0:
		draw_set_transform(center - Vector2(px, pz) * sc, 0.0, Vector2(sc, sc))
		draw_mesh(_level_mesh, null)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var dot := size_px / 160.0

	# Closed doors
	var lines := PackedVector2Array()
	var cw: CollisionWorld = game.collision
	for door: Dictionary in _nearby_entities(_door_cells, px, pz):
		if door.is_open:
			continue
		var dp: Vector3 = door.position
		if (dp.x - px) * (dp.x - px) + (dp.z - pz) * (dp.z - pz) > VIEW_RADIUS_SQ:
			continue
		for t in range(door.tri_start, door.tri_start + door.tri_count):
			var a := center + Vector2(cw.ta[t].x - px, cw.ta[t].z - pz) * sc
			var b := center + Vector2(cw.tb[t].x - px, cw.tb[t].z - pz) * sc
			var cc := center + Vector2(cw.tc[t].x - px, cw.tc[t].z - pz) * sc
			lines.append_array([a, b, b, cc])
	if not lines.is_empty():
		draw_multiline(lines, Color("#f59e0b"), 3.0 * dot)

	var chest_dots := PackedVector2Array()
	var health_dots := PackedVector2Array()
	var item_dots := PackedVector2Array()
	var calm_dots := PackedVector2Array()
	var hostile_dots := PackedVector2Array()
	for chest in _nearby_entities(_chest_cells, px, pz):
		if chest.is_open:
			continue
		var p: Vector3 = chest.position
		var dx := p.x - px
		var dz := p.z - pz
		if dx * dx + dz * dz <= VIEW_RADIUS_SQ:
			chest_dots.append(center + Vector2(dx, dz) * sc)
	for pickup in _nearby_entities(_pickup_cells, px, pz):
		if pickup.state != "ACTIVE":
			continue
		var p: Vector3 = pickup.position
		var dx := p.x - px
		var dz := p.z - pz
		if dx * dx + dz * dz <= VIEW_RADIUS_SQ:
			if pickup.def.get("type", "") == "health":
				health_dots.append(center + Vector2(dx, dz) * sc)
			else:
				item_dots.append(center + Vector2(dx, dz) * sc)
	for m in cw.gather_nearby_actors(game.monsters, px, pz, VIEW_RADIUS * 1.2):
		var p: Vector3 = m.position
		var dx := p.x - px
		var dz := p.z - pz
		if dx * dx + dz * dz > VIEW_RADIUS_SQ:
			continue
		if m.state == Monster.State.CHASE or m.state == Monster.State.ATTACK or m.state == Monster.State.FLEE:
			hostile_dots.append(center + Vector2(dx, dz) * sc)
		elif not m.dead:
			calm_dots.append(center + Vector2(dx, dz) * sc)
	_dots(chest_dots, 3.5 * dot, Color("#facc15"))
	_dots(health_dots, 2.5 * dot, Color("#4ade80"))
	_dots(item_dots, 2.5 * dot, Color("#38bdf8"))
	_dots(calm_dots, 3.5 * dot, Color("#f87171"))
	_dots(hostile_dots, 4.0 * dot, Color("#ef4444"))

	# Player marker and view cone. Canvas angle: +X right (0 rad), +Z down (PI/2 rad).
	var cos_pitch := cos(_pitch)
	var angle := atan2(-cos(_yaw) * cos_pitch, -sin(_yaw) * cos_pitch)
	var cone := PackedVector2Array([center])
	for k in 13:
		var a := angle - 0.4 + 0.8 * k / 12.0
		cone.append(center + Vector2(cos(a), sin(a)) * 28.0 * dot)
	draw_colored_polygon(cone, Color(251 / 255.0, 191 / 255.0, 36 / 255.0, 0.22))
	var arrow_len := 8.0 * dot
	var arrow := PackedVector2Array([
		center + Vector2(cos(angle), sin(angle)) * arrow_len,
		center + Vector2(cos(angle + 2.5), sin(angle + 2.5)) * arrow_len * 0.7,
		center + Vector2(cos(angle - 2.5), sin(angle - 2.5)) * arrow_len * 0.7])
	draw_colored_polygon(arrow, Color("#f59e0b"))
	var outline := arrow.duplicate()
	outline.append(arrow[0])
	draw_polyline(outline, Color.WHITE, dot, true)
	var fs := roundi(9.0 * dot)
	var tw := _font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font, Vector2(c - tw / 2.0, 14.0 * dot), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#ef4444"))
	_draw_exit_portals(center, sc, dot)


func _draw_exit_portals(center: Vector2, sc: float, dot: float) -> void:
	# Keep the entire badge inside the circular clip, even on a diagonal bearing.
	var rim := center.x - 15.0 * dot
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 250.0)
	for tp: Dictionary in game.active_teleporters:
		var pos: Vector3 = tp.position
		var offset := Vector2(pos.x - _player_pos.x, pos.z - _player_pos.z) * sc
		if offset.length_squared() < rim * rim:
			var p := center + offset
			draw_circle(p, 10.0 * dot, PORTAL_BACK, true, -1, true)
			draw_arc(p, (7.0 + 1.5 * pulse) * dot, 0.0, TAU, 32, PORTAL_RING, 2.0 * dot, true)
			draw_circle(p, 4.5 * dot, PORTAL_BLUE, true, -1, true)
		else:
			var dir := offset.normalized()
			var p := center + dir * rim
			draw_circle(p, 12.0 * dot, PORTAL_BACK, true, -1, true)
			draw_arc(p, 11.5 * dot, 0.0, TAU, 32, PORTAL_RING, 1.5 * dot, true)
			draw_set_transform(p, dir.angle(), Vector2.ONE * dot)
			draw_colored_polygon(PackedVector2Array([
				Vector2(10, 0), Vector2(0, -8), Vector2(0, -3.5), Vector2(-8, -3.5),
				Vector2(-8, 3.5), Vector2(0, 3.5), Vector2(0, 8)]), PORTAL_BLUE)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
