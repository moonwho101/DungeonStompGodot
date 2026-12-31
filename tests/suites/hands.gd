# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Quest hand tracking: gesture recognition from joints, and how the XR rig uses it.
# Recorded curls come from real play sessions; add new ones when a gesture misfires on the headset.
extends "res://tests/support/suite.gd"

const HAND_DT := 1.0 / 72.0
const HAND_HEAD := Vector3(0, 1.667, 0)
const LEFT_REST := Vector3(-0.2, 1.3, -0.4)
const RIGHT_REST := Vector3(0.2, 1.3, -0.4)


# Plays hand poses into a recogniser and adds up what comes out.
class GestureScript:
	var g := HandGestures.new()
	var head := Transform3D(Basis.IDENTITY, HAND_HEAD)
	var ctx := {"signs": true}
	var body := Transform3D.IDENTITY # moves head and hands together
	var left := ["relaxed", "flat", LEFT_REST]
	var right := ["fist", "side", RIGHT_REST]
	var signs: Array[String] = []
	var grabs: Array[String] = []
	var cycles: Array[int] = []
	var attacks := 0
	var menus := 0
	var jumps := 0
	var last := {}

	func points(is_right: bool) -> PackedVector3Array:
		var h: Array = right if is_right else left
		return HandPoseSim.joints(is_right, body * HandPoseSim.wrist(is_right, h[2], h[1]), h[0]) if h[0] is Array or h[0] != "" else PackedVector3Array()

	func frame() -> Dictionary:
		var h := body * head
		g.left.update(points(false), h.origin, -1.0, HAND_DT)
		g.right.update(points(true), h.origin, -1.0, HAND_DT)
		last = g.step(h, ctx, HAND_DT)
		if last.sign != "":
			signs.append(last.sign)
		if last.grab != "":
			grabs.append(last.grab)
		if last.cycle != 0:
			cycles.append(last.cycle)
		attacks += int(last.attack)
		menus += int(last.menu)
		jumps += int(last.jump)
		return last

	func hold(seconds: float) -> GestureScript:
		for i in roundi(seconds / HAND_DT):
			frame()
		return self

	# Moves a hand (or both) by offset over the given time.
	func move(hands: Array, offset: Vector3, seconds: float) -> GestureScript:
		var n := maxi(1, roundi(seconds / HAND_DT))
		for i in n:
			for h: Array in hands:
				h[2] += offset / n
			frame()
		return self


func test_poses_are_told_apart_on_both_hands() -> void:
	for is_right in [false, true]:
		var side := "right" if is_right else "left"
		var hand := HandGestures.Hand.new(is_right)
		var at := HandPoseSim.wrist(is_right, RIGHT_REST if is_right else LEFT_REST, "flat")
		var read := {}
		for pose: String in HandPoseSim.FINGER_CURLS:
			hand.reset()
			for i in 8:
				hand.update(HandPoseSim.joints(is_right, at, pose), HAND_HEAD, -1.0, HAND_DT)
			read[pose] = [hand.pinch, hand.fist]
		check(hand.normal.dot(Vector3.DOWN) > 0.95, "%s palm direction is found from the joints" % side)
		check(read.fist == [HandGestures.Pinch.NONE, true] and read.pinch == [HandGestures.Pinch.INDEX, false]
			and read.middle_pinch == [HandGestures.Pinch.MIDDLE, false] and read.relaxed == [HandGestures.Pinch.NONE, false]
			and read.open == [HandGestures.Pinch.NONE, false], "%s fist, index and middle pinch are told apart (%s)" % [side, read])
		check(read.pinch_curled == read.pinch and read.pinch_three == read.pinch, "%s index pinch works with curled fingers or the middle finger joining in" % side)
		check(read.horns_loose == [HandGestures.Pinch.NONE, false] and read.two_loose == read.horns_loose and read.open_loose == read.horns_loose,
			"%s signs with the thumb pinning fingers down are neither pinch nor fist" % side)
		hand.reset()
		hand.update(HandPoseSim.joints(is_right, HandPoseSim.wrist(is_right, at.origin, "side"), "fist"), HAND_HEAD, 1.0, HAND_DT)
		check(hand.pinch == HandGestures.Pinch.NONE, "%s fist is never a pinch, even if the runtime reports one" % side)
		var grip := HandGestures.grip_transform(hand, 0.0)
		check((-grip.basis.z).dot(Vector3.UP) > 0.95 and is_equal_approx(grip.basis.determinant(), 1.0)
			and grip.basis.x.dot(Vector3.RIGHT) > 0.95, "%s fist holds a blade out of its thumb side" % side)


func test_left_hand_is_one_joystick() -> void:
	var g: GestureScript
	for grip in ["pinch", "pinch_curled", "fist"]:
		for facing in ["flat", "side", "face"]:
			g = GestureScript.new()
			g.left[1] = facing
			g.hold(0.1)
			g.left[0] = grip
			g.hold(0.1)
			var idle: bool = g.last.move == Vector2.ZERO and g.last.turn == 0.0
			g.move([g.left], Vector3(0, 0, -0.04), 0.15)
			var walked: Vector2 = g.last.move
			var straight: bool = g.last.turn == 0.0
			g.move([g.left], Vector3(0.05, 0, 0), 0.15)
			check(idle and walked.y > 0.4 and walked.y < 0.9 and straight and g.last.move.y > 0.3 and g.last.turn > 0.2
				and g.menus == 0, "%s (%s) is one joystick: walk, then walk and turn together, never the menu" % [grip, facing])
	g = GestureScript.new()
	g.hold(0.1)
	g.left[0] = "pinch"
	g.hold(0.1).move([g.left], Vector3(0.012, 0, -0.11), 0.2)
	check(g.last.move.y == 1.0 and g.last.sprint and g.last.turn == 0.0, "a full push that drifts sideways sprints straight")
	g.left[0] = "fist"
	g.hold(0.1)
	check(g.last.move.y == 1.0 and g.grabs.is_empty(), "tightening a pinch into a fist keeps walking")
	g.head.basis = Basis(Vector3.UP, PI / 3.0)
	g.hold(0.2)
	check(g.last.move.y == 1.0 and g.last.turn == 0.0, "looking around while walking doesn't push the stick")
	g.head.basis = Basis.IDENTITY
	g.left[0] = ""
	check(g.hold(0.1).last.move.y > 0.9 and g.hold(0.3).last.move == Vector2.ZERO,
		"walking survives a brief tracking dropout and stops after a longer one")
	g.left[0] = "fist"
	check(g.hold(0.1).last.move.y == 1.0, "a hand that comes back still gripping resumes")
	g.ctx.micro_left = "swipe_left"
	g.left[0] = "relaxed"
	g.hold(0.3)
	check(g.last.move == Vector2.ZERO and g.last.snap_turn == 0.0, "letting go stops, and the thumb sliding off isn't a swipe")
	g.hold(0.3)
	check(g.last.snap_turn != 0.0, "thumb swipes work again shortly afterwards")


func test_joystick_turns_on_the_spot() -> void:
	var g := GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(-0.09, 0, 0.008), 0.2)
	check(g.last.turn < -0.95 and g.last.move == Vector2.ZERO, "pushing sideways turns on the spot without creeping")
	g.head.basis = Basis(Vector3.UP, 0.7)
	g.hold(0.2)
	check(g.last.turn < -0.95, "looking into the turn doesn't cancel it")


func test_joystick_ignores_physical_turning() -> void:
	var g := GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(0, 0, -0.05), 0.15)
	var speed: float = g.last.move.y
	for i in 72:
		g.body = Transform3D(Basis(Vector3.UP, PI * (i + 1) / 72.0), Vector3(0.4, 0, 0.2) * (i + 1) / 72.0)
		g.frame()
	check(absf(g.last.move.y - speed) < 0.15 and absf(g.last.turn) < 0.1,
		"stepping and physically turning round leaves the stick where it was (%s, turn %.2f)" % [g.last.move, g.last.turn])


func test_strafe_option_moves_turning_to_the_right_hand() -> void:
	var g := GestureScript.new()
	g.ctx.strafe = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.1)
	g.left[0] = "fist"
	g.right[0] = "pinch"
	g.hold(0.1).move([g.left, g.right], Vector3(0.05, 0, 0), 0.15)
	check(g.last.move.x > 0.6 and g.last.turn > 0.2, "with strafing on, the left hand strafes and a right pinch turns")


func test_open_palm_opens_the_menu() -> void:
	var g := GestureScript.new()
	g.left = ["open", "face", Vector3(-0.1, 1.5, -0.4)]
	g.hold(0.4)
	check(g.menus == 0 and g.g.menu_progress() > 0.4, "a glance at the palm doesn't open the menu yet")
	g.hold(1.5)
	check(g.menus == 1, "holding the open palm to the face opens the menu once")
	g.ctx.menu = true
	g.hold(1.0)
	check(g.menus == 1, "keeping it up doesn't close the menu again")
	g.left[0] = "relaxed"
	g.hold(0.1)
	g.left[0] = "open"
	g.hold(1.0)
	check(g.menus == 2, "showing the palm again goes back")
	g = GestureScript.new()
	g.left = ["open", "face", Vector3(-0.1, 1.5, -0.4)]
	g.hold(0.5)
	g.left[0] = ""
	g.hold(1.0)
	g.left[0] = "open"
	g.hold(0.5)
	check(g.menus == 0, "a palm that left view starts its hold over")
	g.hold(0.4)
	check(g.menus == 1, "and still opens the menu once held long enough")


func test_right_hand_signs_cast_once_when_pushed() -> void:
	var g: GestureScript
	for sign: Array in [["open", "palm"], ["open_loose", "palm"], ["two", "two"], ["two_loose", "two"], ["horns", "horns"], ["horns_loose", "horns"]]:
		# [start, push distance, seconds]: arm out, drawn back near the body, and a gentle push
		for way: Array in [[Vector3(0.2, 1.3, -0.35), 0.2, 0.2], [Vector3(0.17, 1.38, -0.17), 0.22, 0.25], [Vector3(0.2, 1.35, -0.32), 0.13, 0.3]]:
			g = GestureScript.new()
			g.hold(0.2) # people make these signs out of a closed hand
			g.right = [sign[0], "push", way[0]]
			g.hold(1.0)
			var early := g.signs.size()
			g.move([g.right], Vector3(0.02, 0, -way[1]), way[2]).hold(0.6)
			check(early == 0 and g.signs == [sign[1]], "%s sign pushed %d cm in %.2f s casts once, not before (%d, %s)" % [sign[0], way[1] * 100, way[2], early, g.signs])
			g = GestureScript.new()
			g.left = [sign[0], "push", way[0] * Vector3(-1, 1, 1)]
			g.hold(1.0).move([g.left], Vector3(-0.02, 0, -way[1]), way[2]).hold(0.6)
			check(g.signs.is_empty(), "the left hand never casts (%s)" % sign[0])
	g = GestureScript.new()
	g.right = ["two", "push", RIGHT_REST]
	g.hold(0.5)
	g.right[0] = "relaxed"
	g.move([g.right], Vector3(0.02, 0, -0.2), 0.14)
	check(g.signs == ["two"], "a charged sign survives the push blurring the fingers")
	g = GestureScript.new()
	g.right = ["open_loose", "heart", Vector3(0.1, 1.33, -0.25)]
	g.hold(0.4)
	check(g.signs.is_empty(), "a hand briefly on the chest doesn't heal")
	g.hold(2.0)
	check(g.signs == ["heart"], "holding the palm to the chest heals once (%s)" % [g.signs])
	g = GestureScript.new()
	g.ctx.signs = false
	g.right = ["open", "push", RIGHT_REST]
	g.hold(0.5).move([g.right], Vector3(0.02, 0, -0.2), 0.14)
	check(g.signs.is_empty(), "spell signs can be switched off")


func test_fists_grab_and_swing_without_side_effects() -> void:
	var g := GestureScript.new()
	g.left[0] = "open"
	g.hold(0.2)
	g.left[0] = "fist"
	g.hold(1.0)
	check(g.grabs == ["left"], "closing an open hand grabs once")
	g = GestureScript.new()
	g.hold(0.5)
	g.move([g.right], Vector3(-0.5, -0.2, 0), 0.2)
	check(g.grabs.is_empty() and g.attacks == 0 and g.cycles.is_empty() and g.jumps == 0,
		"swinging the weapon fist triggers nothing else")
	g.ctx.micro_right = "swipe_right"
	g.frame()
	check(g.cycles.is_empty(), "thumb movement on the weapon fist doesn't switch weapons")


func test_middle_pinch_switches_weapons() -> void:
	var g := GestureScript.new()
	g.right = ["middle_pinch", "flat", RIGHT_REST]
	g.hold(0.1)
	g.right[0] = "relaxed"
	g.hold(0.1)
	check(g.cycles == [1], "a middle pinch tap picks the next weapon")
	g.cycles.clear()
	g.right[0] = "middle_pinch"
	g.frame()
	g.move([g.right], Vector3(-0.12, 0, 0), 0.4)
	g.right[0] = "relaxed"
	g.hold(0.1)
	check(g.cycles == [-1, -1], "dragging a middle pinch scrolls weapons without an extra step (%s)" % [g.cycles])


func test_index_pinch_casts_the_equipped_spell() -> void:
	var g := GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.3)
	g.right[0] = "pinch"
	g.hold(0.6)
	check(g.attacks == 1, "with a spell equipped each pinch casts once")
	var rapid := GestureScript.new()
	rapid.ctx.spell_in_hand = true
	for i in 8:
		rapid.right = ["relaxed", "flat", RIGHT_REST]
		rapid.hold(0.07)
		rapid.right[0] = "pinch"
		rapid.hold(0.11)
	check(rapid.attacks >= 4, "pinching faster than the cooldown keeps casting (%d of 8)" % rapid.attacks)
	g.right = ["relaxed", "face", Vector3(0.1, 1.5, -0.4)]
	g.hold(0.3)
	g.right[0] = "pinch"
	g.hold(0.3)
	check(g.attacks == 1, "Quest's own palm-to-face system pinch never casts")
	g = GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = ["relaxed", "flat", RIGHT_REST]
	g.hold(0.3)
	for pose in ["pinch_curled", "pinch_three"]:
		g.right[0] = pose
		g.hold(0.3)
		g.right[0] = "relaxed"
		g.hold(0.3)
	check(g.attacks == 2 and g.cycles.is_empty(), "sloppy pinches cast and never switch the spell")


func test_everyday_movement_casts_nothing() -> void:
	# None of this may cast: everyday hand movement with loosened recognition
	var g := GestureScript.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for pose in ["relaxed", "fist", "open_loose", "open", "pinch"]:
		for facing in ["flat", "side", "face"]:
			for i in 12:
				g.left = [pose, facing, LEFT_REST]
				g.right = [pose, facing, RIGHT_REST]
				g.move([g.left, g.right], Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.25, 0.1), rng.randf_range(-0.2, 0.1)), rng.randf_range(0.15, 0.5))
	check(g.signs.is_empty(), "walking, swinging, reaching and resting hands cast nothing (%s)" % [g.signs])
	g = GestureScript.new()
	g.right = ["two_loose", "push", RIGHT_REST]
	g.hold(0.5)
	g.move([g.right], Vector3(-0.1, 0.05, -0.1), 1.2)
	g.head.basis = Basis(Vector3.UP, 0.8)
	g.hold(0.5)
	check(g.signs.is_empty(), "slowly aiming a charged sign and looking around keeps it charged")
	g.move([g.right], Vector3(0, 0, -0.14), 0.25)
	check(g.signs == ["two"], "and the push then casts it")


func test_flicking_both_hands_jumps() -> void:
	var g := GestureScript.new()
	g.hold(0.2)
	g.move([g.left, g.right], Vector3(0, 0.25, 0), 0.14).hold(0.1)
	check(g.jumps == 1, "flicking both hands up jumps once")
	g.hold(1.0)
	g.move([g.right], Vector3(0, 0.25, 0), 0.14)
	check(g.jumps == 1, "raising one hand doesn't jump")


func test_thumb_swipe_snap_turns() -> void:
	var g := GestureScript.new()
	g.hold(0.1)
	g.ctx.micro_left = "swipe_left"
	check(is_equal_approx(g.frame().snap_turn, -PI / 4.0), "a left thumb swipe snap-turns")


func test_recorded_hands_are_read_correctly() -> void:
	var hand := HandGestures.Hand.new(true)
	var head := Transform3D(Basis.IDENTITY, HAND_HEAD)
	var seen := func(c: Array, facing := "push", at := RIGHT_REST) -> String:
		hand.reset()
		hand.update(HandPoseSim.joints(true, HandPoseSim.wrist(true, at, facing), HandPoseSim.measured(c[0], c[1], c[2], c[3], "rest")), HAND_HEAD, -1.0, HAND_DT)
		return "fist" if hand.fist else HandGestures.classify_sign(hand, head)
	var wrong := []
	for sample: Array in [["two", [0.0, 0.0, 0.61, 0.64]], ["two", [0.0, 0.01, 0.85, 0.84]], ["two", [0.0, 0.43, 0.91, 1.0]],
			["horns", [0.04, 1.0, 1.0, 0.0]], ["horns", [0.0, 0.82, 0.87, 0.0]], ["horns", [0.0, 0.81, 0.93, 0.0]],
			["palm", [0.4, 0.42, 0.32, 0.13]], ["palm", [0.24, 0.18, 0.28, 0.35]],
			# tapping thumb and middle finger to switch weapons
			["", [0.22, 0.59, 0.5, 0.2]], ["", [0.27, 0.66, 0.51, 0.06]], ["", [0.26, 0.61, 0.54, 0.25]], ["", [0.17, 0.55, 0.48, 0.22]],
			["", [0.22, 0.36, 0.6, 0.58]], ["", [0.3, 0.43, 0.7, 0.66]], ["", [0.36, 0.35, 0.61, 0.62]],
			# a loose index finger on a weapon or joystick
			["fist", [0.57, 0.86, 0.91, 0.91]], ["fist", [0.55, 0.91, 0.97, 0.96]], ["fist", [0.54, 0.74, 0.68, 0.72]]]:
		var got: String = seen.call(sample[1])
		if got != sample[0]:
			wrong.append([sample, got])
	check(wrong.is_empty(), "recorded hands are read correctly (%s)" % [wrong])


func test_loosening_grip_keeps_the_joystick() -> void:
	# Joystick: the index finger loosens and tightens while walking
	var g := GestureScript.new()
	g.hold(0.1)
	g.left[0] = "fist"
	g.hold(0.1).move([g.left], Vector3(0, 0, -0.06), 0.15)
	g.grabs.clear()
	var steady := true
	for c: Array in [[0.55, 0.91, 0.97, 0.96, "fold"], [0.46, 0.76, 0.84, 0.78, "index"], [0.52, 0.77, 0.83, 0.8, "rest"], [0.7, 0.95, 0.98, 0.96, "fold"], [0.54, 0.74, 0.68, 0.72, "rest"]]:
		g.left[0] = HandPoseSim.measured(c[0], c[1], c[2], c[3], c[4])
		for i in 20:
			steady = steady and g.frame().move.y > 0.9
	check(steady and g.grabs.is_empty(), "a loosening grip neither drops the joystick nor grabs again")
	g.left[0] = HandPoseSim.measured(0.0, 0.1, 0.35, 0.43, "rest")
	check(g.hold(0.15).last.move == Vector2.ZERO, "opening the hand still stops promptly")


func test_wound_up_throws_cast_once() -> void:
	var g: GestureScript
	# Winding up a throw: palm, hand closes through a pinch and a fist while drawing back, opens while pushing
	for equipped in [false, true]:
		g = GestureScript.new()
		g.ctx.spell_in_hand = equipped
		g.right = ["open", "push", RIGHT_REST]
		g.hold(0.12)
		g.right[0] = HandPoseSim.measured(0.68, 0.58, 0.54, 0.42, "index")
		g.move([g.right], Vector3(0, 0, 0.05), 0.06)
		g.right[0] = "fist"
		g.move([g.right], Vector3(0, 0, 0.09), 0.1)
		g.right[0] = "open"
		g.move([g.right], Vector3(0, 0, -0.25), 0.2).hold(0.5)
		check(g.signs == ["palm"] and g.attacks == 0 and g.last.turn == 0.0, "a wound-up throw casts once, not as a pinch (%s, %d)" % [g.signs, g.attacks])
	# A second throw right after the first
	g.move([g.right], Vector3(0, 0, 0.2), 0.3).move([g.right], Vector3(0, 0, -0.2), 0.2)
	check(g.signs.size() == 2, "throws can follow each other quickly")


func test_closing_the_hand_after_a_sign_casts_nothing() -> void:
	var g := GestureScript.new()
	g.ctx.spell_in_hand = true
	g.right = [HandPoseSim.measured(0.0, 0.01, 0.96, 0.94, "fold"), "push", RIGHT_REST]
	g.hold(0.5)
	g.right[0] = HandPoseSim.measured(0.43, 0.5, 0.88, 0.88, "index")
	g.hold(0.04)
	g.right[0] = "fist"
	g.hold(0.6)
	check(g.attacks == 0 and g.signs.is_empty() and g.cycles.is_empty(), "closing the hand after a sign doesn't cast or switch")


func test_resting_hands_do_nothing() -> void:
	# A hand resting on its weapon: thumb brushing a bent index finger
	var g := GestureScript.new()
	for i in 6:
		g.right = [HandPoseSim.measured(0.41, 0.51, 0.57, 0.54, "index"), "side", RIGHT_REST]
		g.hold(0.2).move([g.right], Vector3(0.1, 0, 0), 0.2)
		if g.last.turn != 0.0:
			break
	check(g.last.turn == 0.0, "a relaxed weapon hand doesn't turn the player")
	g = GestureScript.new()
	g.right = [HandPoseSim.measured(0.02, 0.25, 0.21, 0.1, "rest"), "lap", Vector3(0.1, 1.22, -0.25)]
	g.hold(1.5)
	check(g.g.right.normal.y > 0.5 and g.g.right.normal.z > 0.5 and g.signs.is_empty(), "an upturned palm at the waist doesn't heal")


class HandTestUI:
	var menu := false
	var backs := 0
	func is_menu_visible() -> bool:
		return menu
	func toast(_message: String) -> void:
		pass
	func on_back_or_resume() -> void:
		backs += 1


class HandTestAudio:
	func play_sound(_filename: String, _volume: float = 1.0) -> void:
		pass


class HandTestMonster:
	var dead := false
	var health := 10.0
	var position := Vector3.ZERO
	var bbox := {"min": Vector3.ZERO, "max": Vector3.ZERO}


class HandTestGame:
	var ui := HandTestUI.new()
	var audio := HandTestAudio.new()
	var collision := CollisionWorld.new()
	var camera := Camera3D.new()
	var monsters: Array = []
	var world_ready := true
	var fly_mode := false
	var player_dead := false
	var gun := "AXE"
	var swings := 0
	var hits := 0
	func is_melee_weapon() -> bool:
		return gun == "AXE"
	func current_gun_name() -> String:
		return gun
	func on_xr_swing_started(_strength: float) -> void:
		swings += 1
	func apply_melee_hit(_m, _dir: Vector3) -> void:
		hits += 1


# The same path a headset uses: XRServer hand trackers -> XRRig.poll() / swing.
class HandRig:
	var rig := XRRig.new()
	var game := HandTestGame.new()
	var trackers := [HandPoseSim.make_tracker(false), HandPoseSim.make_tracker(true)]
	var controller := XRControllerTracker.new()

	func _init(root: Node) -> void:
		for tracker: XRHandTracker in trackers:
			XRServer.add_tracker(tracker)
		controller.type = XRServer.TRACKER_CONTROLLER
		controller.name = &"right_hand"
		controller.profile = "/interaction_profiles/oculus/touch_controller"
		rig.simulated = true
		rig.game = game
		root.add_child(rig)
		rig.weapon_anchor.add_child(Node3D.new())
		rig.weapon_tip_local = Vector3(0, 0, -45)

	func show(i: int, pose: String, facing: String, at: Vector3) -> void:
		HandPoseSim.apply(trackers[i], HandPoseSim.joints(i == 1, HandPoseSim.wrist(i == 1, at, facing), pose))

	func hide() -> void:
		for tracker: XRHandTracker in trackers:
			HandPoseSim.apply(tracker, PackedVector3Array())

	func pick_up_controller() -> void:
		XRServer.add_tracker(controller)
		controller.set_pose("grip", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)

	func frame() -> void:
		rig.poll(HAND_DT, false)
		rig._update_swing(HAND_DT, rig._can_swing(true), rig._can_swing(true))

	func free_all() -> void:
		rig.free()
		game.camera.free()
		for tracker: XRTracker in trackers + [controller]:
			if XRServer.get_tracker(tracker.name) == tracker:
				XRServer.remove_tracker(tracker)


func test_tracked_hands_hold_the_weapon() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	hands.show(0, "relaxed", "flat", LEFT_REST)
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	check(rig.hand_mode and rig.hand_visuals[1].visible and rig.weapon_anchor.visible,
		"tracked hands take over from the controllers")
	check(rig.right_grip.position.distance_to(rig.gestures.right.palm * XRRig.UNITS_PER_METER) < 0.08 * XRRig.UNITS_PER_METER,
		"the weapon sits in the fist")
	hands.free_all()


func test_swing_survives_a_tracking_dropout() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	# A fast sideways swing that loses tracking in the middle, through a monster in front of the player.
	var monster := HandTestMonster.new()
	monster.bbox = {"min": Vector3(-12, 60, -90), "max": Vector3(12, 140, -40)}
	game.monsters = [monster]
	for i in 10:
		hands.frame()
	for i in 14:
		var at := RIGHT_REST + Vector3(-0.7 * i / 13.0, 0, -0.1)
		if i in [5, 6, 7, 8]:
			hands.hide()
		else:
			hands.show(1, "fist", "side", at)
		hands.frame()
	check(game.swings == 1 and game.hits == 1, "a swing survives a tracking dropout and hits once (%d swings, %d hits)" % [game.swings, game.hits])
	hands.free_all()


func test_slow_hand_movement_does_not_become_a_swing_after_a_frame_hitch() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	rig._update_swing(HAND_DT, rig._can_swing(true), rig._can_swing(true))
	hands.show(1, "fist", "side", RIGHT_REST + Vector3(0.25, 0, 0))
	rig.poll(0.25, false)
	rig._update_swing(0.25, rig._can_swing(true), rig._can_swing(true))
	check(game.swings == 0, "frame hitch timing doesn't turn slow hand movement into a swing")
	hands.free_all()


func test_hand_joystick_walks() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	hands.show(0, "pinch", "flat", LEFT_REST)
	rig.poll(HAND_DT, false)
	hands.show(0, "pinch", "flat", LEFT_REST + Vector3(0, 0, -0.1))
	var walking := rig.poll(HAND_DT, false)
	check(walking.move_y < -0.9 and not walking.pause_toggle and rig._stick_ring.visible,
		"the hand joystick reaches the game as forward movement, not as the controller's menu trigger")
	hands.free_all()


func test_aim_assist_bends_towards_near_misses() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	var far := HandTestMonster.new()
	far.position = Vector3(60, 100, -600)
	game.monsters = [far]
	check(rig._assist_aim(Vector3(0, 100, 0), Vector3.FORWARD).is_equal_approx(Vector3(60, 0, -600).normalized()),
		"hand-aimed spells bend onto a nearby monster")
	far.position = Vector3(300, 100, -600)
	check(rig._assist_aim(Vector3(0, 100, 0), Vector3.FORWARD) == Vector3.FORWARD, "aim assist ignores monsters well off the line")
	hands.free_all()


func test_throwing_spells_with_the_weapon_hand() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	var thrown := {}
	for equipped in ["AXE", "LIGHTNING"]:
		game.gun = equipped
		for i in 60:
			hands.show(1, "open_loose", "push", RIGHT_REST + Vector3(0, 0, 0.12))
			hands.frame()
		if equipped == "AXE":
			check(not rig.weapon_anchor.visible, "the weapon makes way for a spell charging in its hand")
			check(not rig._can_swing(true), "pushing out a charged spell is not a swing that opens things")
		for i in 20:
			hands.show(1, "open_loose", "push", RIGHT_REST + Vector3(0, 0, 0.12 - 0.01 * i))
			var polled := rig.poll(HAND_DT, false)
			if polled.has("cast_spell"):
				thrown[equipped] = polled.cast_spell
	check(thrown.size() == 2 and thrown.AXE.spell == "FIREBALL" and thrown.LIGHTNING.spell == "LIGHTNING" and thrown.AXE.ray[1].z < -0.8,
		"a right palm throws a Fireball, or the equipped spell, where it is pushed")
	rig.gestures.reset()
	for i in 60:
		hands.show(1, "fist", "side", RIGHT_REST)
		rig.poll(HAND_DT, false)
	check(not rig._can_swing(true), "bare hands with a spell equipped have no staff to swing")
	game.gun = "AXE"
	check(rig._can_swing(true), "a fist holding a weapon can swing again after casting")
	hands.free_all()


func test_open_palm_resumes_from_the_menu() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	game.ui.menu = true
	hands.show(0, "relaxed", "flat", LEFT_REST)
	rig.poll(HAND_DT, true)
	hands.show(0, "open", "face", Vector3(-0.1, 1.5, -0.4))
	for i in 70:
		rig.poll(HAND_DT, true)
	check(game.ui.backs == 1, "the open palm goes back / resumes from the menu")
	hands.free_all()


func test_switching_between_hands_and_controllers() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	var game := hands.game
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.poll(HAND_DT, false)
	hands.hide()
	for i in 60:
		rig.poll(HAND_DT, false)
	check(rig.hand_mode and not rig.hand_visuals[0].visible and not rig.weapon_anchor.visible,
		"hands out of view hide until they return")
	hands.pick_up_controller()
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode and rig.weapon_anchor.visible, "picking a controller up switches back to it")
	game.gun = "LIGHTNING"
	check(rig._can_swing(true), "a controller can swing a spell staff")
	game.gun = "AXE"
	hands.show(1, "fist", "side", RIGHT_REST)
	(hands.trackers[1] as XRHandTracker).hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNKNOWN
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode, "finger data from a held controller isn't mistaken for a bare hand")
	hands.free_all()


# Godot's WebXR never names a tracking source, and only removes the controller tracker when a hand is lost.
func test_webxr_hand_stops_walking_when_lost() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	rig.webxr = true
	var source := XRControllerTracker.new()
	source.name = &"left_hand"
	XRServer.add_tracker(source)
	for z: float in [0.0, -0.1]:
		hands.show(0, "pinch", "flat", LEFT_REST + Vector3(0, 0, z))
		(hands.trackers[0] as XRHandTracker).hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNKNOWN
		rig.poll(HAND_DT, false)
	check(rig.hand_mode and rig.gestures.stick.active, "WebXR hands drive the joystick")
	XRServer.remove_tracker(source)
	var lost := {}
	for i in 60:
		lost = rig.poll(HAND_DT, false)
	check(is_zero_approx(lost.move_y) and not rig.hand_visuals[0].visible, "a lost WebXR hand stops walking and hides")
	hands.free_all()


func test_hand_gestures_option() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	hands.show(1, "fist", "side", RIGHT_REST)
	rig.gestures_enabled = false
	rig.poll(HAND_DT, false)
	check(not rig.hand_mode, "switching gestures off leaves the controllers in charge")
	hands.free_all()


func test_always_show_hands_only_draws_them() -> void:
	var hands := HandRig.new(root)
	var rig := hands.rig
	rig.simulated = false
	rig.gestures_enabled = false
	hands.show(1, "fist", "side", RIGHT_REST)
	for i in 30:
		rig.poll(HAND_DT, false)
	check(rig.hand_visuals[1].visible, "hands are shown without gestures by default")
	hands.show(1, "pinch", "flat", RIGHT_REST)
	var idle := rig.poll(HAND_DT, false)
	check(rig.hand_visuals[1].visible and not rig.hand_visuals[0].visible and not rig.hand_mode
		and not idle.attack and rig.gestures.right.pinch == HandGestures.Pinch.NONE,
		"Always Show Hands draws tracked hands without acting on their gestures")
	hands.hide()
	for i in 30:
		rig.poll(HAND_DT, false)
	check(not rig.hand_visuals[1].visible, "a shown hand hides when tracking is lost")
	hands.pick_up_controller()
	for gestures_on in [false, true]:
		rig.gestures_enabled = gestures_on
		var held := Transform3D(Basis.from_euler(Vector3(0.5, 0.3, -0.2)), Vector3(0.3, 1.1, -0.5) * XRRig.UNITS_PER_METER)
		rig.right_grip.transform = held
		rig.poll(HAND_DT, false)
		var fit := HandGestures.grip_transform(rig._shown_hands[1], XRRig.HAND_WEAPON_TILT)
		fit.origin *= XRRig.UNITS_PER_METER
		check(rig.hand_visuals[1].visible and rig._shown_hands[1].fist and not rig.hand_mode and fit.is_equal_approx(held),
			"a fist closes around a held controller (gestures %s)" % ("on" if gestures_on else "off"))
	rig.always_show_hands = false
	rig.poll(HAND_DT, false)
	check(not rig.hand_visuals[1].visible, "turning Always Show Hands off hides them again")
	hands.free_all()


func test_microgestures_are_bound_for_both_hands() -> void:
	var map: OpenXRActionMap = load("res://openxr_action_map.tres")
	var bound := {}
	for profile: OpenXRInteractionProfile in map.interaction_profiles:
		if profile.interaction_profile_path == XRRig.HAND_PROFILE:
			for b: OpenXRIPBinding in profile.bindings:
				bound[b.binding_path] = b.action.resource_name
	var complete := true
	for name: String in XRRig.MICROGESTURES:
		var input: String = "tap_thumb" if name == "thumb_tap" else name
		for side in ["left", "right"]:
			complete = complete and bound.get("/user/hand/%s/input/%s_meta/click" % [side, input]) == name
	check(complete, "Meta microgestures are bound for both hands")
