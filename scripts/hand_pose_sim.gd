# Synthetic hand joints for checking gestures without a headset: used by the tests and by
# --xr-simulate-hands=<left>,<right> (see XRRig). Positions are metres in tracking space.
class_name HandPoseSim
extends RefCounted

const FINGER_CURLS := { # index, middle, ring, little; 0 = straight, 1 = closed
	"relaxed": [0.35, 0.4, 0.42, 0.45],
	"open": [0.0, 0.0, 0.0, 0.0],
	"fist": [1.0, 1.0, 1.0, 1.0],
	"two": [0.0, 0.0, 1.0, 1.0],
	"horns": [0.0, 1.0, 1.0, 0.0],
	"pinch": [0.5, 0.25, 0.2, 0.15],
	"middle_pinch": [0.1, 0.5, 0.25, 0.2],
}
# Knuckle positions and bone lengths of a right hand lying palm down, fingers along -Z.
const KNUCKLES := [Vector3(-0.026, 0.0, -0.094), Vector3(-0.003, 0.002, -0.095), Vector3(0.018, 0.0, -0.090), Vector3(0.037, -0.004, -0.080)]
const BONES := [[0.040, 0.024, 0.021], [0.045, 0.028, 0.021], [0.041, 0.026, 0.021], [0.032, 0.019, 0.019]]
const BEND := [85.0, 100.0, 50.0] # degrees per joint in a closed fist
const RADII := [0.012, 0.018, 0.015, 0.013, 0.011, 0.009]


static func joints(is_right: bool, wrist: Transform3D, pose: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(XRHandTracker.HAND_JOINT_MAX)
	out[XRHandTracker.HAND_JOINT_PALM] = Vector3(-0.001, 0.0, -0.058)
	out[XRHandTracker.HAND_JOINT_WRIST] = Vector3.ZERO
	var curls: Array = FINGER_CURLS[pose]
	for f in 4:
		var base := XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL + f * 5
		var p: Vector3 = KNUCKLES[f]
		out[base] = Vector3(p.x * 0.6, 0.0, -0.022)
		out[base + 1] = p
		var angle := atan2(-(p.y - out[base].y), -(p.z - out[base].z))
		for b in 3:
			angle += deg_to_rad(BEND[b]) * float(curls[f])
			p += Vector3(0.0, -sin(angle), -cos(angle)) * float(BONES[f][b])
			out[base + 2 + b] = p
	var thumb := [Vector3(-0.018, -0.006, -0.026), Vector3(-0.042, -0.014, -0.052), Vector3(-0.060, -0.018, -0.078), Vector3(-0.068, -0.020, -0.103)]
	if pose in ["pinch", "middle_pinch"]:
		var tip := out[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP if pose == "pinch" else XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP]
		thumb[3] = tip + Vector3(-0.006, 0.004, 0.009)
		thumb[2] = (thumb[1] as Vector3).lerp(thumb[3], 0.52) + Vector3(-0.006, -0.004, 0.0)
	elif pose in ["fist", "two", "horns"]:
		thumb[2] = Vector3(-0.040, -0.042, -0.078)
		thumb[3] = Vector3(-0.014, -0.052, -0.088)
	for t in 4:
		out[XRHandTracker.HAND_JOINT_THUMB_METACARPAL + t] = thumb[t]
	for i in out.size():
		var p := out[i]
		out[i] = wrist * (p if is_right else Vector3(-p.x, p.y, p.z))
	return out


# Wrist orientations: "flat" palm down, "side" thumb up (holding a sword), "push" palm forward with the fingers
# up, "face" palm towards the player with the fingers up, "heart" palm towards the chest with the fingers inwards.
static func wrist(is_right: bool, position: Vector3, facing: String) -> Transform3D:
	var side := 1.0 if is_right else -1.0
	var b := Basis.IDENTITY
	match facing:
		"side":
			b = Basis(Vector3.BACK, -PI / 2.0 * side)
		"push":
			b = Basis(Vector3.RIGHT, PI / 2.0)
		"face":
			b = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, PI / 2.0)
		"heart":
			b = Basis(Vector3.UP, PI / 2.0 * side) * Basis(Vector3.BACK, -PI / 2.0 * side)
	return Transform3D(b, position)


static func make_tracker(is_right: bool) -> XRHandTracker:
	var tracker := XRHandTracker.new()
	tracker.name = &"/user/hand_tracker/right" if is_right else &"/user/hand_tracker/left"
	tracker.hand = XRPositionalTracker.TRACKER_HAND_RIGHT if is_right else XRPositionalTracker.TRACKER_HAND_LEFT
	return tracker


# An empty array marks the hand as not tracked.
static func apply(tracker: XRHandTracker, points: PackedVector3Array) -> void:
	tracker.has_tracking_data = not points.is_empty()
	tracker.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_NOT_TRACKED if points.is_empty() \
		else XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
	for j in points.size():
		tracker.set_hand_joint_transform(j, Transform3D(Basis.IDENTITY, points[j]))
		var along := (j - XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL) % 5
		tracker.set_hand_joint_radius(j, RADII[1] if j < 2 else (RADII[j] if j < 6 else RADII[along + 1]))
