# Turns tracked hand joints (Meta Quest hand tracking through OpenXR or WebXR) into dungeon actions.
#
# Works purely on joint positions in tracking space (metres, 26 joints in XRHandTracker order), so the same
# recognition runs on native Quest, Quest Browser and PCVR, and can be tested without a headset. XRRig feeds it
# once per frame and applies the result; Meta's native thumb microgestures arrive through step()'s context.
#
#   Left hand   pinch + drag           virtual thumbstick (drag further to sprint)
#               middle pinch + drag    turn
#               palm to face + pinch   menu
#               sign + push            off-hand spell: open palm = Fireball, two fingers = Magic Missile,
#                                      horns = Lightning; open palm held on the chest = Healing
#   Right hand  fist                   swings the melee weapon (XRRig), or
#               pinch / palm push      casts the equipped spell; pinch also clicks in menus
#               middle pinch           next weapon; drag sideways to scroll through them
#   Either      open hand -> fist      grab: open a door or chest, or pull loot closer
#   Both        flick up together      jump
class_name HandGestures
extends RefCounted

enum Pinch { NONE, INDEX, MIDDLE }
enum LeftMode { NONE, MOVE, TURN, MENU }

const PALM := XRHandTracker.HAND_JOINT_PALM
const WRIST := XRHandTracker.HAND_JOINT_WRIST
const THUMB_TIP := XRHandTracker.HAND_JOINT_THUMB_TIP
const INDEX_KNUCKLE := XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL
const INDEX_TIP := XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP
const MIDDLE_KNUCKLE := XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL
const MIDDLE_TIP := XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP
const PINKY_KNUCKLE := XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL

const TRACKING_GRACE := 0.25 # seconds a hand may drop out (common in fast swings) before its state resets
const VELOCITY_SMOOTHING := 0.035 # seconds

# Finger curl: 0 = straight, 1 = closed fist, from the summed bend of the three knuckles.
const CURL_STRAIGHT := deg_to_rad(35.0)
const CURL_CLOSED := deg_to_rad(210.0)
const EXTENDED := 0.25
const FOLDED := 0.5
const FIST_START := 0.68
const FIST_END := 0.5
const OPEN_HAND := 0.35

# Fingertip distances in metres for an average hand; scaled by the player's measured hand size.
const REFERENCE_HAND := 0.095 # wrist -> middle knuckle
const PINCH_START := 0.020
const PINCH_END := 0.036
const PINCH_FIST_CLEARANCE := 0.055 # in a fist the thumb also touches the fingers, but the tips sit on the palm
const NATIVE_PINCH_START := 0.85
const NATIVE_PINCH_END := 0.35

const PALM_FACING := 0.6 # cosine; the palm looks at the player's face (Quest's own menu gesture)
const MENU_HOLD := 0.15

const STICK_DEADZONE := 0.015
const STICK_FULL := 0.085
const SPRINT_START := 0.15
const SPRINT_END := 0.12
const STICK_LEASH := 0.18 # the stick's centre follows the hand beyond this, so reversing stays quick
const TURN_DEADZONE := 0.015
const TURN_FULL := 0.10
const SNAP_TURN := deg_to_rad(45.0)
const WEAPON_STEP := 0.05 # sideways drag per weapon
const WEAPON_TAP_TIME := 0.4

const GRAB_WINDOW := 0.6 # the hand must have been open this recently
const JUMP_SPEED := 1.1 # m/s, both hands
const JUMP_TRAVEL := 0.10
const JUMP_COOLDOWN := 0.7
const CAST_COOLDOWN := 0.25
const MICRO_MAX_SPEED := 0.6 # thumb swipes only count while the hand itself is calm

const SIGN_SPELLS := {"palm": "FIREBALL", "two": "MAGIC MISSILE", "horns": "LIGHTNING", "heart": "HEALING"}
const SIGN_CHARGE := 0.3
const HEAL_CHARGE := 0.8
const SIGN_PUSH_SPEED := 0.9 # m/s away from the shoulder
const SIGN_GRACE := 0.3 # a charged sign survives this long while a fast push smears the finger pose
const SIGN_FLICKER := 0.08
const SIGN_COOLDOWN := 0.5
const CHEST := Vector3(0.0, -0.32, 0.0) # from the head
const CHEST_RADIUS := 0.3
const SHOULDER := Vector3(0.17, -0.22, 0.0) # from the head; x mirrored for the left arm


class Hand:
	var is_right := false
	var tracked := false
	var lost_time := INF
	var joints := PackedVector3Array()
	var palm := Vector3.ZERO
	var normal := Vector3.DOWN # out of the palm
	var fingers := Vector3.FORWARD # wrist -> knuckles
	var across := Vector3.RIGHT # little finger -> index knuckle (the axis of a held handle)
	var size := 1.0
	var curl: Array[float] = [0.0, 0.0, 0.0, 0.0] # index, middle, ring, little
	var velocity := Vector3.ZERO # m/s, relative to the head
	var pinch := Pinch.NONE
	var pinch_started := false
	var fist := false
	var fist_started := false
	var open_age := INF # seconds since the hand was last open

	var _prev_palm := Vector3.ZERO
	var _gap := 0.0
	var _has_prev := false

	func _init(right := false) -> void:
		is_right = right

	func pinch_point() -> Vector3:
		return (joints[THUMB_TIP] + joints[MIDDLE_TIP if pinch == Pinch.MIDDLE else INDEX_TIP]) * 0.5

	func faces(point: Vector3) -> bool:
		return normal.dot((point - palm).normalized()) > PALM_FACING

	func reset() -> void:
		pinch = Pinch.NONE
		fist = false
		velocity = Vector3.ZERO
		open_age = INF
		_has_prev = false

	# p_joints: 26 positions, or empty while the hand isn't tracked. native_pinch: the runtime's own index
	# pinch strength (0..1), or -1 when it doesn't report one.
	func update(p_joints: PackedVector3Array, head_position: Vector3, native_pinch: float, delta: float) -> void:
		pinch_started = false
		fist_started = false
		open_age += delta
		_gap += delta
		tracked = p_joints.size() == XRHandTracker.HAND_JOINT_MAX and p_joints[PALM].is_finite()
		if not tracked:
			lost_time += delta
			if lost_time > TRACKING_GRACE:
				reset()
			return
		lost_time = 0.0
		joints = p_joints
		palm = joints[PALM]
		var to_middle := joints[MIDDLE_KNUCKLE] - joints[WRIST]
		size = clampf(to_middle.length() / REFERENCE_HAND, 0.7, 1.35)
		fingers = to_middle.normalized()
		across = (joints[INDEX_KNUCKLE] - joints[PINKY_KNUCKLE]).normalized()
		normal = fingers.cross(across).normalized() * (-1.0 if is_right else 1.0)
		for f in 4:
			curl[f] = _finger_curl(XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL + f * 5)

		var rel := palm - head_position
		if _has_prev and _gap > 0.0:
			# Averages over any frames without tracking, so a swing that briefly drops out keeps its speed.
			velocity = velocity.lerp((rel - _prev_palm) / _gap, 1.0 - exp(-_gap / VELOCITY_SMOOTHING))
		else:
			velocity = Vector3.ZERO
		_prev_palm = rel
		_has_prev = true
		_gap = 0.0

		var mean := (curl[0] + curl[1] + curl[2] + curl[3]) * 0.25
		if mean < OPEN_HAND:
			open_age = 0.0
		var was_fist := fist
		fist = mean > (FIST_END if fist else FIST_START)
		fist_started = fist and not was_fist
		_update_pinch(native_pinch)

	func _finger_curl(base: int) -> float:
		var a := joints[base + 1] - joints[base]
		var b := joints[base + 2] - joints[base + 1]
		var c := joints[base + 3] - joints[base + 2]
		var d := joints[base + 4] - joints[base + 3]
		return clampf((a.angle_to(b) + b.angle_to(c) + c.angle_to(d) - CURL_STRAIGHT) / (CURL_CLOSED - CURL_STRAIGHT), 0.0, 1.0)

	func _update_pinch(native_pinch: float) -> void:
		var thumb := joints[THUMB_TIP]
		var index := thumb.distance_to(joints[INDEX_TIP]) / size
		var middle := thumb.distance_to(joints[MIDDLE_TIP]) / size
		if pinch != Pinch.NONE:
			var d := index if pinch == Pinch.INDEX else middle
			var native_released := pinch == Pinch.INDEX and native_pinch >= 0.0 and native_pinch < NATIVE_PINCH_END \
				and d > PINCH_START
			if fist or d > PINCH_END or native_released:
				pinch = Pinch.NONE
			return
		if fist:
			return
		var clearance := PINCH_FIST_CLEARANCE * size
		if (index < PINCH_START or native_pinch > NATIVE_PINCH_START) and index <= middle \
				and joints[INDEX_TIP].distance_to(palm) > clearance:
			pinch = Pinch.INDEX
		elif middle < PINCH_START and middle < index and joints[MIDDLE_TIP].distance_to(palm) > clearance:
			pinch = Pinch.MIDDLE
		pinch_started = pinch != Pinch.NONE


# Charge-and-release spell signs for one hand.
class SignCaster:
	var sign := ""
	var held := 0.0
	var just_armed := false
	var _grace := 0.0
	var _cooldown := 0.0
	var _spent := false # a healing sign casts once per hold

	func reset() -> void:
		sign = ""
		held = 0.0
		_grace = 0.0
		_spent = false

	func charge() -> float:
		if sign == "" or _spent:
			return 0.0
		return clampf(held / (HEAL_CHARGE if sign == "heart" else SIGN_CHARGE), 0.0, 1.0)

	# Returns the sign being cast this frame, or "".
	func step(hand: Hand, head: Transform3D, allowed: bool, delta: float) -> String:
		just_armed = false
		_cooldown = maxf(0.0, _cooldown - delta)
		if not allowed or _cooldown > 0.0 or hand.pinch != Pinch.NONE:
			reset()
			return ""
		var seen := HandGestures.classify_sign(hand, head) if hand.tracked else ""
		var before := charge()
		if seen != "" and seen == sign:
			held += delta
			_grace = SIGN_GRACE if charge() >= 1.0 else SIGN_FLICKER
		elif sign != "" and _grace > 0.0:
			_grace -= delta
		else:
			reset()
			sign = seen
			_grace = SIGN_FLICKER
			return ""
		if charge() < 1.0:
			return ""
		just_armed = before < 1.0
		var push := hand.velocity.dot(HandGestures.arm_direction(hand, head))
		if sign != "heart" and push < SIGN_PUSH_SPEED:
			return ""
		var cast := sign
		if sign == "heart":
			_spent = true
		else:
			reset()
			_cooldown = SIGN_COOLDOWN
		return cast


var left := Hand.new(false)
var right := Hand.new(true)
var left_sign := SignCaster.new()
var right_sign := SignCaster.new()
var left_mode := LeftMode.NONE
var stick_anchor := Vector3.ZERO # tracking space, metres
var stick_offset := Vector2.ZERO # x right, y forward, relative to where the player looks
var auto_walk := false

var _sprinting := false
var _mode_time := 0.0
var _menu_sent := false
var _scrolling := false
var _scroll_anchor := Vector3.ZERO
var _scroll_steps := 0
var _scroll_time := 0.0
var _jump_travel := 0.0
var _jump_cooldown := 0.0
var _cast_cooldown := 0.0


func reset() -> void:
	for h: Hand in [left, right]:
		h.tracked = false
		h.lost_time = INF
		h.reset()
	release_actions()


# Drops everything in progress without forgetting the hands (menu opened, focus lost).
func release_actions() -> void:
	left_sign.reset()
	right_sign.reset()
	left_mode = LeftMode.NONE
	stick_offset = Vector2.ZERO
	auto_walk = false
	_sprinting = false
	_scrolling = false
	_jump_travel = 0.0


# Advances every gesture. head: head pose in tracking space (metres). Call after updating both hands.
# ctx: menu (bool), spell_in_hand (bool), signs (bool), micro_left / micro_right (native thumb microgesture
# that fired this frame, or "").
# Returns {move: Vector2 (x right, y forward), sprint, turn, snap_turn (radians, + right), cycle, jump, attack,
# menu, grab ("", "left", "right"), sign ("" or a SIGN_SPELLS key)}.
func step(head: Transform3D, ctx: Dictionary, delta: float) -> Dictionary:
	var out := {"move": Vector2.ZERO, "sprint": false, "turn": 0.0, "snap_turn": 0.0, "cycle": 0, "jump": false,
		"attack": false, "menu": false, "grab": "", "sign": ""}
	_cast_cooldown = maxf(0.0, _cast_cooldown - delta)
	var in_menu: bool = ctx.get("menu", false)
	if in_menu:
		release_actions_except_menu()
	_step_left_pinch(head, in_menu, out, delta)
	if in_menu:
		return out
	_step_micro(ctx, out)
	_step_weapon_scroll(head, out, delta)
	_step_jump(out, delta)

	var spell_in_hand: bool = ctx.get("spell_in_hand", false)
	var cast := left_sign.step(left, head, ctx.get("signs", true) and left_mode == LeftMode.NONE, delta)
	if cast != "":
		out.sign = cast
	# The right hand holds the weapon, so there only a palm push counts, and only with a spell equipped.
	if right_sign.step(right, head, spell_in_hand and ctx.get("signs", true), delta) == "palm":
		out.attack = true
	if spell_in_hand and right.pinch_started and right.pinch == Pinch.INDEX and not right.faces(head.origin):
		out.attack = true
	if out.attack:
		out.attack = _cast_cooldown <= 0.0
		_cast_cooldown = CAST_COOLDOWN

	if left.fist_started and left.open_age < GRAB_WINDOW and left_mode == LeftMode.NONE:
		out.grab = "left"
	elif spell_in_hand and right.fist_started and right.open_age < GRAB_WINDOW:
		out.grab = "right"
	return out


func release_actions_except_menu() -> void:
	var mode := left_mode
	release_actions()
	if mode == LeftMode.MENU:
		left_mode = mode


func _step_left_pinch(head: Transform3D, in_menu: bool, out: Dictionary, delta: float) -> void:
	if left.pinch == Pinch.NONE:
		left_mode = LeftMode.NONE
		_sprinting = false
		stick_offset = Vector2.ZERO
	elif left.pinch_started:
		_mode_time = 0.0
		_menu_sent = false
		if left.pinch == Pinch.INDEX and left.faces(head.origin):
			left_mode = LeftMode.MENU
		elif not in_menu:
			left_mode = LeftMode.MOVE if left.pinch == Pinch.INDEX else LeftMode.TURN
			stick_anchor = left.pinch_point()
			auto_walk = false
	if left_mode == LeftMode.MENU:
		_mode_time += delta
		if _mode_time >= MENU_HOLD and not _menu_sent:
			_menu_sent = true
			out.menu = true
		return
	if auto_walk:
		out.move = Vector2(0.0, 1.0)
	if left_mode == LeftMode.NONE or left.joints.is_empty():
		return

	var point := left.pinch_point()
	var drag := point - stick_anchor
	drag.y = 0.0
	if drag.length() > STICK_LEASH:
		stick_anchor += drag - drag.normalized() * STICK_LEASH
		drag = drag.normalized() * STICK_LEASH
	stick_offset = Vector2(drag.dot(_flat_right(head)), drag.dot(_flat_forward(head)))
	if left_mode == LeftMode.TURN:
		out.turn = signf(stick_offset.x) * _ramp(absf(stick_offset.x), TURN_DEADZONE, TURN_FULL)
		return
	var reach := stick_offset.length()
	out.move = stick_offset.normalized() * _ramp(reach, STICK_DEADZONE, STICK_FULL)
	_sprinting = reach > (SPRINT_END if _sprinting else SPRINT_START)
	out.sprint = _sprinting


static func _ramp(v: float, dead: float, full: float) -> float:
	return clampf((v - dead) / (full - dead), 0.0, 1.0)


func _step_micro(ctx: Dictionary, out: Dictionary) -> void:
	if _micro_ready(left):
		match ctx.get("micro_left", ""):
			"swipe_left": out.snap_turn = -SNAP_TURN
			"swipe_right": out.snap_turn = SNAP_TURN
			"swipe_forward":
				auto_walk = true
			"swipe_backward":
				auto_walk = false
			"thumb_tap": out.grab = "left"
	if _micro_ready(right):
		match ctx.get("micro_right", ""):
			"swipe_left": out.cycle = -1
			"swipe_right": out.cycle = 1
			"swipe_forward": out.jump = true
			"thumb_tap": out.grab = "right"


# A thumb resting on a clenched or swinging fist would otherwise fire swipes in the middle of a fight.
static func _micro_ready(hand: Hand) -> bool:
	return hand.tracked and hand.pinch == Pinch.NONE and not hand.fist and hand.velocity.length() < MICRO_MAX_SPEED


func _step_weapon_scroll(head: Transform3D, out: Dictionary, delta: float) -> void:
	if right.pinch != Pinch.MIDDLE:
		if _scrolling and _scroll_steps == 0 and _scroll_time < WEAPON_TAP_TIME and right.tracked:
			out.cycle = 1
		_scrolling = false
		return
	if not right.tracked:
		return
	if not _scrolling:
		_scrolling = true
		_scroll_anchor = right.pinch_point()
		_scroll_steps = 0
		_scroll_time = 0.0
	_scroll_time += delta
	var steps := int((right.pinch_point() - _scroll_anchor).dot(_flat_right(head)) / WEAPON_STEP)
	if steps != _scroll_steps:
		out.cycle = signi(steps - _scroll_steps)
		_scroll_steps += out.cycle


func _step_jump(out: Dictionary, delta: float) -> void:
	_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	var up := minf(left.velocity.y, right.velocity.y)
	if not (left.tracked and right.tracked) or up < JUMP_SPEED:
		_jump_travel = 0.0
		return
	_jump_travel += up * delta
	if _jump_travel >= JUMP_TRAVEL and _jump_cooldown <= 0.0:
		_jump_cooldown = JUMP_COOLDOWN
		out.jump = true


# ---------------------------------------------------------------- Geometry

static func _flat_forward(head: Transform3D) -> Vector3:
	var f := -head.basis.z
	# Looking straight up or down, the top of the head still says which way the body faces.
	if Vector2(f.x, f.z).length_squared() < 0.04:
		f = head.basis.y * (1.0 if f.y < 0.0 else -1.0)
	f.y = 0.0
	return f.normalized()


static func _flat_right(head: Transform3D) -> Vector3:
	return _flat_forward(head).cross(Vector3.UP)


static func shoulder(is_right: bool, head: Transform3D) -> Vector3:
	return head.origin + _flat_right(head) * (SHOULDER.x if is_right else -SHOULDER.x) + Vector3.UP * SHOULDER.y


# Shoulder -> palm: steadier than any single joint, and the direction a push travels in.
static func arm_direction(hand: Hand, head: Transform3D) -> Vector3:
	return (hand.palm - shoulder(hand.is_right, head)).normalized()


static func classify_sign(hand: Hand, head: Transform3D) -> String:
	var c := hand.curl
	if c[0] >= EXTENDED:
		return ""
	if c[1] < EXTENDED and c[2] < EXTENDED and c[3] < EXTENDED:
		var chest := head.origin + CHEST
		if hand.palm.distance_to(chest) < CHEST_RADIUS:
			return "heart" if hand.normal.dot((chest - hand.palm).normalized()) > 0.5 else ""
		return "palm" if hand.normal.dot(arm_direction(hand, head)) > 0.55 else ""
	if c[1] < EXTENDED and c[2] > FOLDED and c[3] > FOLDED:
		return "two"
	if c[1] > FOLDED and c[2] > FOLDED and c[3] < EXTENDED:
		return "horns"
	return ""


# Where a handle sits in the closed hand, in the same axes as the OpenXR grip pose (-Z out of the thumb side,
# +X out of the back of the right hand). tilt leans the blade from straight up towards the knuckles.
static func grip_transform(hand: Hand, tilt: float) -> Transform3D:
	var x := -hand.normal if hand.is_right else hand.normal
	var along := (hand.across - x * hand.across.dot(x)).normalized()
	var ahead := x.cross(along) if hand.is_right else along.cross(x)
	if ahead.dot(hand.fingers) < 0.0:
		ahead = -ahead
	var z := -(along * cos(tilt) + ahead * sin(tilt)).normalized()
	var pos := hand.palm + (hand.normal * 0.028 + hand.fingers * 0.03) * hand.size
	return Transform3D(Basis(x, z.cross(x), z), pos)


# Pointing ray through the index knuckle, which stays put while the fingertips pinch.
static func aim_transform(hand: Hand, head: Transform3D) -> Transform3D:
	var knuckle := hand.joints[INDEX_KNUCKLE]
	var dir := (knuckle - shoulder(hand.is_right, head)).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.98 else head.basis.y
	return Transform3D(Basis.looking_at(dir, up), knuckle + dir * 0.05)
