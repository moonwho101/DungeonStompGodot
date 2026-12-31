# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Draws one tracked hand as an armoured gauntlet, plus the spell orb gathering in its palm.
#
# All bones share one static mesh of unit capsules whose vertices carry the two joints they stretch between; the
# vertex shader poses them from a joint array, so a hand costs one draw call and one uniform update per frame.
class_name HandVisual
extends Node3D

const JOINTS := XRHandTracker.HAND_JOINT_MAX + 1 # plus a synthetic forearm joint for the cuff
const FOREARM := XRHandTracker.HAND_JOINT_MAX
const SEGMENTS := 10
const RINGS := 3 # per capsule end
const PULSE_FADE := 4.0 # per second
const CUFF_LENGTH := 0.085 # metres
const ORB_RADIUS := 0.022

const SHADER := """
shader_type spatial;
render_mode cull_back;

uniform vec4 joints[27]; // xyz, radius; in this node's space
uniform vec3 glow : source_color = vec3(0.4, 0.8, 1.0);
uniform float glow_strength = 0.0;
varying float along;
varying float kind;

void vertex() {
	vec4 a = joints[int(UV.x + 0.5)];
	vec4 b = joints[int(UV.y + 0.5)];
	vec3 y = b.xyz - a.xyz;
	float len = max(length(y), 0.0001);
	y /= len;
	vec3 x = normalize(abs(y.y) < 0.9 ? cross(y, vec3(0.0, 1.0, 0.0)) : cross(y, vec3(1.0, 0.0, 0.0)));
	mat3 frame = mat3(x, y, cross(x, y));
	vec3 dir = frame * VERTEX;
	VERTEX = mix(a.xyz, b.xyz, UV2.x) + dir * mix(a.w, b.w, UV2.x);
	NORMAL = dir;
	along = UV2.x;
	kind = UV2.y;
}

void fragment() {
	float plate = smoothstep(0.12, 0.2, along) * (1.0 - smoothstep(0.8, 0.88, along)) * kind;
	ALBEDO = mix(vec3(0.105, 0.062, 0.038), vec3(0.34, 0.35, 0.39), plate);
	METALLIC = plate * 0.55;
	ROUGHNESS = mix(0.85, 0.38, plate);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	EMISSION = glow * glow_strength * (0.03 + rim * 0.9);
}
"""

static var _mesh: ArrayMesh
static var _shader: Shader

var _hand: MeshInstance3D
var _material: ShaderMaterial
var _orb: MeshInstance3D
var _orb_material: StandardMaterial3D
var _halo: MeshInstance3D
var _halo_material: StandardMaterial3D
var _points := PackedVector4Array()
var _pulse := 0.0
var _time := 0.0


func _init() -> void:
	_points.resize(JOINTS)
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_mesh = _build_mesh()
	_material = ShaderMaterial.new()
	_material.shader = _shader
	_hand = MeshInstance3D.new()
	_hand.name = "Gauntlet"
	_hand.mesh = _mesh
	_hand.material_override = _material
	_hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hand)

	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 8
	_orb_material = _glow_material()
	_halo_material = _glow_material()
	_orb = _glow_sphere("Orb", sphere, _orb_material)
	_halo = _glow_sphere("OrbHalo", sphere, _halo_material)
	visible = false


static func clear_shared() -> void:
	_mesh = null
	_shader = null


func _glow_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.disable_fog = true
	return mat


func _glow_sphere(node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = node_name
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	add_child(m)
	return m


# [from, to, is an armour plate]
static func _bones() -> Array:
	var bones := [[FOREARM, XRHandTracker.HAND_JOINT_WRIST, 1.0], [XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_THUMB_METACARPAL, 0.0]]
	for j in range(XRHandTracker.HAND_JOINT_THUMB_METACARPAL, XRHandTracker.HAND_JOINT_THUMB_TIP):
		bones.append([j, j + 1, 1.0 if j == XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL else 0.0])
	for f in 4:
		var base := XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL + f * 5
		bones.append([XRHandTracker.HAND_JOINT_WRIST, base, 0.0])
		for b in 4:
			bones.append([base + b, base + b + 1, 1.0 if b < 3 else 0.0])
	return bones


static func _build_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var indices := PackedInt32Array()
	for bone: Array in _bones():
		var start := verts.size()
		for end in 2:
			for r in RINGS + 1:
				# Hemisphere at each end: pole -> equator for the first, equator -> pole for the second.
				var lat := (float(r) / RINGS - (1.0 if end == 0 else 0.0)) * PI / 2.0
				for s in SEGMENTS:
					var lon := TAU * s / SEGMENTS
					verts.append(Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon)))
					uv.append(Vector2(bone[0], bone[1]))
					uv2.append(Vector2(end, bone[2]))
		for row in RINGS * 2 + 1:
			for s in SEGMENTS:
				var a := start + row * SEGMENTS + s
				var b := start + row * SEGMENTS + (s + 1) % SEGMENTS
				indices.append_array([a, b, a + SEGMENTS, b, b + SEGMENTS, a + SEGMENTS])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Brief glow standing in for the controller rumble hands can't feel.
func pulse(strength: float) -> void:
	_pulse = maxf(_pulse, clampf(strength, 0.0, 1.0))


# units: world units per metre. spell_color / charge: the spell gathering in the palm (charge 0 hides it).
func update_pose(hand: HandGestures.Hand, radii: PackedFloat32Array, units: float, spell_color: Color, charge: float, delta: float) -> void:
	for j in XRHandTracker.HAND_JOINT_MAX:
		var p := hand.joints[j] * units
		_points[j] = Vector4(p.x, p.y, p.z, radii[j] * units)
	var wrist := hand.joints[HandGestures.WRIST]
	var cuff := (wrist - hand.fingers * CUFF_LENGTH * hand.size) * units
	_points[FOREARM] = Vector4(cuff.x, cuff.y, cuff.z, 0.036 * hand.size * units)
	_points[HandGestures.WRIST].w = 0.027 * hand.size * units
	_material.set_shader_parameter("joints", _points)
	# The posed vertices live far from the mesh's own unit capsules, so culling needs the real bounds.
	var reach := Vector3.ONE * 0.3 * units
	_hand.custom_aabb = AABB(hand.palm * units - reach, reach * 2.0)

	_time += delta
	_pulse = maxf(0.0, _pulse - PULSE_FADE * delta)
	_material.set_shader_parameter("glow", spell_color)
	_material.set_shader_parameter("glow_strength", maxf(charge * 0.7, _pulse * 1.5))
	var lit := charge > 0.0
	_orb.visible = lit
	_halo.visible = lit
	if lit:
		var flicker := 1.0 + sin(_time * 17.0) * 0.06 + sin(_time * 29.0) * 0.04
		var at := (hand.palm + (hand.normal * 0.07 + hand.fingers * 0.02) * hand.size) * units
		_orb.position = at
		_halo.position = at
		_orb.scale = Vector3.ONE * ORB_RADIUS * units * charge * flicker
		_halo.scale = _orb.scale * 1.9
		_orb_material.albedo_color = Color(spell_color.lerp(Color.WHITE, 0.45), 0.9)
		_halo_material.albedo_color = Color(spell_color, 0.3)
