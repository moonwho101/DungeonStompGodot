# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Turns tracked hand joints (Meta Quest hand tracking through OpenXR or WebXR) into dungeon actions.
#
# Works purely on joint positions in tracking space (metres, 26 joints in XRHandTracker order), so the same
# recognition runs on native Quest, Quest Browser and PCVR, and can be tested without a headset. XRRig feeds it
# once per frame and applies the result; Meta's native thumb microgestures arrive through step()'s context.
#
#   Left hand   fist or pinch          grabs a joystick: push to walk (further to sprint), sideways to turn
#               open palm to face      menu, held for a moment; never a pinch, which walking would trigger
#   Right hand  fist                   swings the melee weapon (XRRig), or
#               pinch                  casts the equipped spell; also clicks in menus
#               pinch + drag           turns, as a second joystick, with the other fingers open (with a weapon, or
#                                      when the left one strafes)
#               middle pinch           next weapon; drag sideways to scroll through them
#               sign + push            casts without putting the weapon away: open palm = Fireball (or the equipped
#                                      spell), two fingers = Magic Missile, horns = Lightning
#               palm over the heart    Healing
#   Either      open hand -> fist      grab: open a door or chest, or pull loot closer
#   Both        flick up together      jump
class_name HandGestures
extends RefCounted

enum Pinch { NONE, INDEX, MIDDLE }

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
const FIST_START := 0.62
const FIST_END := 0.48
# Index fingertip to palm in metres. The index finger often lies loosely on a handle, so it only has to be curled in
# further when the thumb touches it, which could be a pinch with curled fingers.
const FIST_INDEX_START := 0.068
const FIST_INDEX_END := 0.076
const FIST_INDEX_LOOSE_START := 0.090
const FIST_INDEX_LOOSE_END := 0.098
const OPEN_HAND := 0.35

# Fingertip distances in metres for an average hand; scaled by the player's measured hand size.
const REFERENCE_HAND := 0.095 # wrist -> middle knuckle
const PINCH_START := 0.024
const PINCH_END := 0.040
const PINCH_TIE := 0.012 # when thumb, index and middle all touch it is an index pinch
const MIDDLE_PINCH_CLEAR := 0.036 # so a middle pinch needs the index finger clearly away from the thumb
const MIDDLE_PINCH_TIME := 0.05
const PINCH_FIST_CLEARANCE := 0.055 # in a fist the thumb also touches the fingers, but the tips sit on the palm
const PINCH_OPEN := 0.05 # a deliberate pinch closes from at least this far apart
const PINCH_HOLD := 0.08 # a hand closing into a fist passes through a pinch for less than this
const PINCH_HOLD_CHARGED := 0.2 # and winding up a charged spell can look like one for longer
const PINCH_MAX_SPEED := 0.7
const PINCH_FINGERS_OPEN := 0.38 # ring and little finger curl; a hand resting on a weapon has them bent
# Quest reports a pinch strength of only about 0.3 while thumb and finger touch, so it can start a pinch, not end one.
const NATIVE_PINCH_START := 0.85
const NATIVE_PINCH_REACH := 0.05

const PALM_FACING := 0.8 # cosine; the right palm looks at the face, which is Quest's own system gesture
const MENU_FACING := 0.8 # cosines for the menu palm: it faces the player, who is looking at it
const MENU_GAZE := 0.8
const MENU_OPEN := 0.3
const MENU_MAX_SPEED := 0.4
const MENU_HOLD := 0.7

# Joystick throw in metres, small enough to work from the wrist with the elbow resting.
const STICK_DEADZONE := 0.012
const STICK_FULL := 0.06
const SPRINT_START := 0.10
const SPRINT_END := 0.08
const STICK_LEASH := 0.12 # the stick's centre follows the hand beyond this, so reversing stays quick
const TURN_DEADZONE := 0.018
const TURN_FULL := 0.075
const TURN_CURVE := 1.4 # gentle corrections near the centre, full speed at the edge
const CROSS_AXIS := 0.3 # share of one axis ignored on the other, so walking doesn't veer and turning doesn't creep
const STICK_RELEASE := 0.1 # rides out flicker in the grip
const STICK_RESUME := 1.5 # a gripping hand that left the cameras' view this recently keeps its stick centre
const STICK_REGRAB := 0.25 # letting go for less than this keeps the stick centre as well
const STICK_GRAB_TIME := 0.25 # closing the hand also counts as a grab this long after the stick starts
const NECK := Vector3(0.0, -0.08, 0.09) # from the eyes; barely moves when the head turns or nods
const MAX_HEAD_TURN := deg_to_rad(75.0)
const MICRO_BLOCK := 0.4 # letting go of the stick slides the thumb just like a swipe
const SNAP_TURN := deg_to_rad(45.0)
const WEAPON_STEP := 0.05 # sideways drag per weapon
const WEAPON_TAP_MIN := 0.04
const WEAPON_TAP_TIME := 0.4

const GRAB_WINDOW := 0.6 # the hand must have been open this recently
const JUMP_SPEED := 1.1 # m/s, both hands
const JUMP_TRAVEL := 0.10
const JUMP_COOLDOWN := 0.7
const CAST_COOLDOWN := 0.25
const MICRO_MAX_SPEED := 0.6 # thumb swipes only count while the hand itself is calm

const SIGN_SPELLS := {"palm": "FIREBALL", "two": "MAGIC MISSILE", "horns": "LIGHTNING", "heart": "HEALING"}
const SIGN_CHARGE := 0.25
const HEAL_CHARGE := 0.6
const SIGN_GRACE := 0.35 # a charged sign survives this long while a fast push smears the finger pose
const SIGN_FLICKER := 0.15
const SIGN_COOLDOWN := 0.35
const SIGN_CHANGE := 0.12 # a different sign held this long replaces one that is fading
const WINDUP_START := 0.08 # an open palm shown this long keeps charging while the hand closes to wind up a throw
const WINDUP_TIME := 0.35
const SIGN_SLACK := 0.12 # a sign already being held may get this much sloppier
# A push is the hand moving away from the body: PUSH_TRAVEL metres more than drifting at PUSH_DRIFT m/s would.
const PUSH_TRAVEL := 0.05
const PUSH_DRIFT := 0.2
# Curls that count as a sign. Real fingers are never quite straight, and one folded finger drags its neighbours along.
const PALM_CURL := 0.44
const PALM_MEAN := 0.34
# Tapping thumb and middle finger to switch weapons also folds the ring finger about halfway, hence the wide gap.
const RAISED := 0.46
const FOLDED := 0.57
const RAISED_GAP := 0.3
const PALM_FORWARD := 0.4 # cosine
const PALM_UPRIGHT := 0.3
const HEART_FACING := 0.7
const HEART_TILT := 0.45 # an upturned palm at the waist is a resting hand
const HEART_MIN := Vector3(-0.28, -0.5, -0.12) # box in front of the chest, from the head: right, up, forward
const HEART_MAX := Vector3(0.28, -0.14, 0.32)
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
	var pinch_deliberate := false # closed from properly open, not a resting thumb brushing the finger
	var pinch_time := 0.0
	var fist := false
	var fist_started := false
	var open_age := INF # seconds since the hand was last open

	var _prev_palm := Vector3.ZERO
	var _gap := 0.0
	var _has_prev := false
	var _middle_time := 0.0
	var _was_open := true

	func _init(right := false) -> void:
		is_right = right

	func pinch_point() -> Vector3:
		return (joints[THUMB_TIP] + joints[MIDDLE_TIP if pinch == Pinch.MIDDLE else INDEX_TIP]) * 0.5

	# The top of an imaginary joystick in the hand. Follows the arm and the wrist but not the fingers, so
	# changing between pinch and fist doesn't move it.
	func handle() -> Vector3:
		return palm + (fingers * 0.05 + across * 0.04) * size

	func gripping() -> bool:
		return fist or pinch != Pinch.NONE

	func faces(point: Vector3, cosine := PALM_FACING) -> bool:
		return normal.dot((point - palm).normalized()) > cosine

	func fingers_open() -> bool:
		return (curl[2] + curl[3]) * 0.5 < PINCH_FINGERS_OPEN

	func reset() -> void:
		pinch = Pinch.NONE
		_was_open = true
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
		var seen_before := _has_prev
		_has_prev = true
		_gap = 0.0

		var mean := (curl[0] + curl[1] + curl[2] + curl[3]) * 0.25
		if mean < OPEN_HAND:
			open_age = 0.0
		var was_fist := fist
		var tip := joints[INDEX_TIP].distance_to(palm) / size
		var pinching := joints[THUMB_TIP].distance_to(joints[INDEX_TIP]) / size < (PINCH_END if pinch == Pinch.INDEX else PINCH_START)
		fist = mean > (FIST_END if fist else FIST_START) and (tip < (FIST_INDEX_END if fist else FIST_INDEX_START)
			or (not pinching and tip < (FIST_INDEX_LOOSE_END if fist else FIST_INDEX_LOOSE_START)))
		fist_started = fist and not was_fist and seen_before
		_update_pinch(native_pinch, delta)

	func _finger_curl(base: int) -> float:
		var a := joints[base + 1] - joints[base]
		var b := joints[base + 2] - joints[base + 1]
		var c := joints[base + 3] - joints[base + 2]
		var d := joints[base + 4] - joints[base + 3]
		return clampf((a.angle_to(b) + b.angle_to(c) + c.angle_to(d) - CURL_STRAIGHT) / (CURL_CLOSED - CURL_STRAIGHT), 0.0, 1.0)

	func _update_pinch(native_pinch: float, delta: float) -> void:
		var thumb := joints[THUMB_TIP]
		var index := thumb.distance_to(joints[INDEX_TIP]) / size
		var middle := thumb.distance_to(joints[MIDDLE_TIP]) / size
		_was_open = _was_open or index > PINCH_OPEN
		if pinch != Pinch.NONE:
			pinch_time += delta
			var d := index if pinch == Pinch.INDEX else middle
			if fist or d > PINCH_END:
				pinch = Pinch.NONE
			return
		var clearance := PINCH_FIST_CLEARANCE * size
		var on_middle := middle < PINCH_START and index > MIDDLE_PINCH_CLEAR and not _thumb_holds_fingers() \
			and joints[MIDDLE_TIP].distance_to(palm) > clearance
		_middle_time = _middle_time + delta if on_middle and not fist else 0.0
		if fist:
			return
		if (index < PINCH_START or (native_pinch > NATIVE_PINCH_START and index < NATIVE_PINCH_REACH)) \
				and index <= middle + PINCH_TIE and joints[INDEX_TIP].distance_to(palm) > clearance:
			pinch = Pinch.INDEX
			pinch_deliberate = _was_open
			_was_open = false
		elif _middle_time >= MIDDLE_PINCH_TIME:
			pinch = Pinch.MIDDLE
		pinch_started = pinch != Pinch.NONE
		pinch_time = 0.0

	# In the horns sign the thumb pins down the middle finger, which is not a pinch.
	func _thumb_holds_fingers() -> bool:
		return minf(curl[1], curl[2]) > FOLDED and minf(curl[1], curl[2]) - maxf(curl[0], curl[3]) > RAISED_GAP * 0.6


# Charge-and-release spell signs for one hand: hold the sign until it is charged, then push it away from the body.
class SignCaster:
	var sign := ""
	var held := 0.0
	var just_armed := false
	var _grace := 0.0
	var _cooldown := 0.0
	var _cooling := false # charged up during the cooldown: announce it afterwards
	var _spent := false # a healing sign casts once per hold
	var _other := "" # a different sign seen while this one fades
	var _other_time := 0.0
	var _near := INF # how close to the body the hand was before the push

	func reset() -> void:
		sign = ""
		held = 0.0
		_grace = 0.0
		_spent = false
		_other_time = 0.0
		_near = INF

	func charge() -> float:
		if sign == "" or _spent:
			return 0.0
		return clampf(held / (HEAL_CHARGE if sign == "heart" else SIGN_CHARGE), 0.0, 1.0)

	# Charged, or following through after a cast.
	func busy() -> bool:
		return charge() >= 1.0 or _cooldown > 0.0

	# Returns the sign being cast this frame, or "".
	func step(hand: Hand, head: Transform3D, allowed: bool, delta: float) -> String:
		just_armed = false
		_cooldown = maxf(0.0, _cooldown - delta)
		if not allowed:
			reset()
			return ""
		var seen := HandGestures.classify_sign(hand, head, sign) if hand.tracked and hand.pinch == Pinch.NONE else ""
		_other_time = _other_time + delta if seen != "" and seen != sign and seen == _other else 0.0
		_other = seen
		var before := charge()
		if seen != "" and seen == sign:
			held += delta
			_grace = SIGN_GRACE if charge() >= 1.0 else SIGN_FLICKER
			if sign == "palm" and held >= WINDUP_START:
				_grace = WINDUP_TIME
		elif sign != "" and _grace > 0.0 and _other_time < SIGN_CHANGE:
			_grace -= delta
			if sign == "palm" and held >= WINDUP_START:
				held += delta
		else:
			reset()
			sign = seen
			_grace = SIGN_FLICKER
		_near += PUSH_DRIFT * delta
		var reach := (hand.palm - head * NECK).length() if hand.tracked else 0.0
		if hand.tracked:
			_near = minf(_near, reach) if _cooldown <= 0.0 else reach # following through is not another push
		if charge() < 1.0 or _cooldown > 0.0:
			return ""
		just_armed = before < 1.0 or _cooling
		_cooling = false
		if sign != "heart" and reach - _near < PUSH_TRAVEL:
			return ""
		var cast := sign
		if sign == "heart":
			_spent = true
		else:
			reset()
			_cooldown = SIGN_COOLDOWN
			_cooling = true
		return cast


# A joystick that appears where a hand grips. Its centre and forward direction belong to the player's body:
# leaning, looking around and turning on the spot don't push it.
class Stick:
	var active := false
	var anchor := Vector3.ZERO # from the neck
	var forward := Vector3.FORWARD
	var offset := Vector2.ZERO # metres; x right, y forward
	var time := 0.0
	var _release := 0.0
	var _resume := 0.0

	func reset() -> void:
		active = false
		offset = Vector2.ZERO
		_resume = 0.0

	func step(hand: Hand, started: bool, allowed: bool, neck: Vector3, look: Vector3, body_turn: float, delta: float) -> void:
		_resume = maxf(0.0, _resume - delta)
		time += delta
		if active or _resume > 0.0:
			_rotate(body_turn)
			var twist := forward.signed_angle_to(look, Vector3.UP)
			if absf(twist) > MAX_HEAD_TURN:
				_rotate(twist - signf(twist) * MAX_HEAD_TURN)
		if not allowed:
			reset()
			return
		if not active:
			if _resume > 0.0 and hand.tracked and hand.gripping():
				active = true
			elif started:
				active = true
				anchor = hand.handle() - neck
				forward = look
				time = 0.0
			else:
				return
			_release = 0.0
		if not hand.gripping():
			_release += delta
			if not hand.tracked or _release > STICK_RELEASE:
				reset()
				_resume = STICK_REGRAB if hand.tracked else STICK_RESUME
			return
		_release = 0.0
		if not hand.tracked:
			return
		var drag := hand.handle() - neck - anchor
		drag.y = 0.0
		if drag.length() > STICK_LEASH:
			anchor += drag - drag.normalized() * STICK_LEASH
			drag = drag.normalized() * STICK_LEASH
		offset = Vector2(drag.dot(forward.cross(Vector3.UP)), drag.dot(forward))

	func _rotate(angle: float) -> void:
		anchor = anchor.rotated(Vector3.UP, angle)
		forward = forward.rotated(Vector3.UP, angle)

	func turn() -> float:
		var x := absf(offset.x)
		return signf(offset.x) * pow(HandGestures._ramp(x, maxf(TURN_DEADZONE, absf(offset.y) * CROSS_AXIS), TURN_FULL), TURN_CURVE)

	func walk() -> float:
		var y := absf(offset.y)
		return signf(offset.y) * HandGestures._ramp(y, maxf(STICK_DEADZONE, absf(offset.x) * CROSS_AXIS), STICK_FULL)


var left := Hand.new(false)
var right := Hand.new(true)
var caster := SignCaster.new() # right hand; the left one only moves the player
var stick := Stick.new() # left hand
var turn_stick := Stick.new() # right hand
var neck := Vector3.ZERO # tracking space, metres

var _sprinting := false
var _menu_time := 0.0
var _micro_block := 0.0
var _prev_look := Vector3.ZERO
var _prev_azimuth: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _pinch_waiting := false # a right index pinch that hasn't done anything yet
var _scrolling := false
var _scroll_blocked := false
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
	caster.reset()
	stick.reset()
	turn_stick.reset()
	_sprinting = false
	_pinch_waiting = false
	_scrolling = false
	_jump_travel = 0.0


# Advances every gesture. head: head pose in tracking space (metres). Call after updating both hands.
# ctx: menu (bool), spell_in_hand (bool), signs (bool), strafe (bool: the left stick strafes instead of turning),
# micro_left / micro_right (native thumb microgesture that fired this frame, or "").
# Returns {move: Vector2 (x right, y forward), sprint, turn, snap_turn (radians, + right), cycle, jump, attack,
# menu, grab ("", "left", "right"), sign ("" or the SIGN_SPELLS key the right hand cast)}.
func step(head: Transform3D, ctx: Dictionary, delta: float) -> Dictionary:
	var out := {"move": Vector2.ZERO, "sprint": false, "turn": 0.0, "snap_turn": 0.0, "cycle": 0, "jump": false,
		"attack": false, "menu": false, "grab": "", "sign": ""}
	_cast_cooldown = maxf(0.0, _cast_cooldown - delta)
	var in_menu: bool = ctx.get("menu", false)
	var body_turn := _measure_body_turn(head)
	_step_menu(head, out, delta)
	if in_menu:
		release_actions()
		return out
	var pinched := _right_pinched(head)
	_step_sticks(head, ctx, body_turn, pinched, out, delta)
	_step_micro(ctx, out)
	_step_weapon_scroll(head, out, delta)
	_step_jump(out, delta)

	var spell_in_hand: bool = ctx.get("spell_in_hand", false)
	out.sign = caster.step(right, head, ctx.get("signs", true) and not turn_stick.active, delta)
	if out.sign != "":
		_pinch_waiting = false
	elif spell_in_hand and pinched:
		if _cast_cooldown <= 0.0:
			out.attack = true
			_cast_cooldown = CAST_COOLDOWN
		caster.reset()

	if left.fist_started and left.open_age < GRAB_WINDOW and stick.time < STICK_GRAB_TIME:
		out.grab = "left"
	elif spell_in_hand and right.fist_started and right.open_age < GRAB_WINDOW:
		out.grab = "right"
	return out


# True for one frame once a right index pinch has proved to be meant as one: closed from open, held for a moment and
# steady. Closing the hand into a fist or winding up a throw passes through the same finger positions.
func _right_pinched(head: Transform3D) -> bool:
	if right.pinch_started:
		_pinch_waiting = right.pinch == Pinch.INDEX and right.pinch_deliberate and not right.faces(head.origin)
	if right.pinch != Pinch.INDEX:
		_pinch_waiting = false
	if not _pinch_waiting or not right.tracked or right.velocity.length() > PINCH_MAX_SPEED \
			or right.pinch_time < (PINCH_HOLD_CHARGED if caster.charge() >= 1.0 else PINCH_HOLD):
		return false
	_pinch_waiting = false
	return true


# How far the player's whole body turned this frame: only when the head and both hands swing round together.
# Looking into a turn moves the head and at most one hand.
func _measure_body_turn(head: Transform3D) -> float:
	neck = head * NECK
	var look := _flat_forward(head)
	var turned := _prev_look.signed_angle_to(look, Vector3.UP) if _prev_look != Vector3.ZERO else 0.0
	_prev_look = look
	for i in 2:
		var hand := left if i == 0 else right
		var azimuth := Vector3.ZERO
		if hand.tracked:
			azimuth = hand.palm - neck
			azimuth.y = 0.0
		var prev := _prev_azimuth[i]
		_prev_azimuth[i] = azimuth
		if azimuth.length_squared() < 0.0025 or prev.length_squared() < 0.0025:
			turned = 0.0
			continue
		var swung := prev.signed_angle_to(azimuth, Vector3.UP)
		turned = 0.0 if swung * turned <= 0.0 else signf(turned) * minf(absf(turned), absf(swung))
	return turned


func menu_progress() -> float:
	return clampf(_menu_time / MENU_HOLD, 0.0, 1.0) if _menu_time < MENU_HOLD else 0.0


# Showing yourself an open left palm. Fires once, then waits for the hand to leave the pose.
func _step_menu(head: Transform3D, out: Dictionary, delta: float) -> void:
	var showing: bool = left.tracked and not stick.active and not left.gripping() and left.velocity.length() < MENU_MAX_SPEED \
		and left.curl.max() < MENU_OPEN and left.faces(head.origin, MENU_FACING) \
		and (-head.basis.z).dot((left.palm - head.origin).normalized()) > MENU_GAZE
	if not showing:
		if left.tracked or left.lost_time > TRACKING_GRACE:
			_menu_time = 0.0
		return
	var before := _menu_time
	_menu_time += delta
	out.menu = before < MENU_HOLD and _menu_time >= MENU_HOLD


func _step_sticks(head: Transform3D, ctx: Dictionary, body_turn: float, right_pinched: bool, out: Dictionary, delta: float) -> void:
	var look := _flat_forward(head)
	var strafe: bool = ctx.get("strafe", false)
	stick.step(left, left.fist_started or (left.pinch_started and left.pinch == Pinch.INDEX and left.pinch_deliberate), true, neck, look, body_turn, delta)
	# With a spell in hand the right pinch casts, so there it only turns when nothing else can.
	turn_stick.step(right, right_pinched and right.fingers_open(),
		right.pinch != Pinch.MIDDLE and not right.fist and (strafe or not ctx.get("spell_in_hand", false)), neck, look, body_turn, delta)
	_micro_block = MICRO_BLOCK if stick.active or turn_stick.active else maxf(0.0, _micro_block - delta)
	out.turn = turn_stick.turn() if turn_stick.active else 0.0
	if not stick.active:
		_sprinting = false
		return
	var reach := stick.offset.y
	if strafe:
		reach = stick.offset.length()
		out.move = stick.offset.normalized() * _ramp(reach, STICK_DEADZONE, STICK_FULL)
	else:
		out.move = Vector2(0.0, stick.walk())
		out.turn = clampf(out.turn + stick.turn(), -1.0, 1.0)
	_sprinting = reach > (SPRINT_END if _sprinting else SPRINT_START)
	out.sprint = _sprinting


static func _ramp(v: float, dead: float, full: float) -> float:
	return clampf((v - dead) / (full - dead), 0.0, 1.0)


func _step_micro(ctx: Dictionary, out: Dictionary) -> void:
	if _micro_block > 0.0:
		return
	if _micro_ready(left):
		match ctx.get("micro_left", ""):
			"swipe_left": out.snap_turn = -SNAP_TURN
			"swipe_right": out.snap_turn = SNAP_TURN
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
		if _scrolling and not _scroll_blocked and _scroll_steps == 0 and _scroll_time > WEAPON_TAP_MIN and _scroll_time < WEAPON_TAP_TIME and right.tracked:
			out.cycle = 1
		_scrolling = false
		return
	if not right.tracked:
		return
	if not _scrolling:
		_scrolling = true
		# Going from one finger sign to another can brush thumb and middle finger together.
		_scroll_blocked = caster.charge() >= 1.0 and caster.sign in ["two", "horns"]
		_scroll_anchor = right.pinch_point()
		_scroll_steps = 0
		_scroll_time = 0.0
	_scroll_time += delta
	var steps := int((right.pinch_point() - _scroll_anchor).dot(_flat_right(head)) / WEAPON_STEP)
	if steps != _scroll_steps and not _scroll_blocked:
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


# current: the sign being held, which is recognised a little more generously than a new one.
static func classify_sign(hand: Hand, head: Transform3D, current := "") -> String:
	if current != "" and _is_sign(current, hand, head, SIGN_SLACK):
		return current
	for name: String in ["heart", "palm", "two", "horns"]:
		if _is_sign(name, hand, head, 0.0):
			return name
	return ""


static func _is_sign(name: String, hand: Hand, head: Transform3D, slack: float) -> bool:
	var c := hand.curl
	match name:
		"two":
			return _raised(maxf(c[0], c[1]), minf(c[2], c[3]), slack)
		"horns":
			return _raised(maxf(c[0], c[3]), minf(c[1], c[2]), slack)
	if maxf(maxf(c[0], c[1]), maxf(c[2], c[3])) > PALM_CURL + slack or (c[0] + c[1] + c[2] + c[3]) * 0.25 > PALM_MEAN + slack:
		return false
	var look := _flat_forward(head)
	if name == "palm":
		var ahead := maxf(hand.normal.dot(look), hand.normal.dot(arm_direction(hand, head)))
		return hand.fingers.y > PALM_UPRIGHT - slack and ahead > PALM_FORWARD - slack
	var from_head := hand.palm - head.origin
	var at := Vector3(from_head.dot(_flat_right(head)), from_head.y, from_head.dot(look))
	return hand.normal.dot(-look) > HEART_FACING - slack and absf(hand.normal.y) < HEART_TILT + slack and absf(hand.fingers.y) < 0.6 + slack \
		and AABB(HEART_MIN, HEART_MAX - HEART_MIN).grow(slack * 0.5).has_point(at)


static func _raised(up: float, down: float, slack: float) -> bool:
	return up < RAISED + slack and down > FOLDED - slack and down - up > RAISED_GAP - slack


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
