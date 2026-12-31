# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# XR support (OpenXR on desktop/Quest, WebXR in the browser): head-tracked view, controller locomotion, a
# controller-held player weapon rendered in a fixed MD2 pose (frame 0, never animated - the controller supplies
# all motion), physical swing melee and a world-space panel for the 2D UI. Only created while an XR session is
# active (OpenXR at startup, WebXR when the menu's VR button starts a session); otherwise the desktop camera
# path is used unchanged.
#
# With hand tracking the same rig is driven by bare hands: HandGestures recognises the gestures, the closed fist
# holds the weapon, HandVisual draws the hands, and poll() returns the same actions the controllers would.
#
# The game's existing `camera` keeps acting as the player body/head proxy (collision, saves, minimap and AI all
# read it). Each frame the rig moves the XR origin so the tracked head sits on that proxy, and copies the head
# orientation back onto it.
class_name XRRig
extends Node3D

const UNITS_PER_METER := 60.0 # CollisionWorld.EYE_HEIGHT (100 units) ~ 1.7 m
const STICK_DEADZONE := 0.15
const TURN_SPEED := 2.4 # rad/s, smooth turn on the right stick
# Swing detection uses the hand's speed relative to the head (m/s × UNITS_PER_METER).
const SWING_START_SPEED := 1.8 * UNITS_PER_METER # hand speed needed to start a swing
const SWING_END_SPEED := 0.8 * UNITS_PER_METER # swing ends when the hand slows below this
const SWING_MIN_TRAVEL := 0.2 * UNITS_PER_METER # hand must travel this far above start speed before it counts
const SWING_MAX_WINDUP := 0.3 # seconds; slower build-ups than this aren't a swing
const SWING_SPEED_SMOOTHING := 0.035 # seconds; filters tracking jitter / one-frame spikes
const SWING_COOLDOWN := 0.3 # seconds after a swing ends before another can start
const HIT_PADDING := 6.0 # inflates monster boxes for blade hit tests
const LASER_LENGTH := 4.0 * UNITS_PER_METER

# Hand tracking
const HAND_SWITCH_TIME := 0.5 # seconds without hands before tracked controllers take over again
const HAND_WEAPON_LINGER := 0.5 # keep the weapon in place this long after the hand leaves the cameras' view
const HAND_WEAPON_TILT := deg_to_rad(28.0) # a fist holds a blade straighter up than the controller grip does
const HAND_ROT_SMOOTHING := 0.045 # seconds at rest; fades out with speed so swings stay immediate
const HAND_POS_SMOOTHING := 0.02
const HAND_FAST := 1.5 # m/s
const HAND_PROFILE := "/interaction_profiles/ext/hand_interaction_ext"
const NO_PROFILE := "/interaction_profiles/none"
const MICROGESTURES := ["swipe_left", "swipe_right", "swipe_forward", "swipe_backward", "thumb_tap"]
const AIM_ASSIST_ANGLE := deg_to_rad(11.0) # hand-aimed spells bend towards a monster this close to the aim line
const AIM_ASSIST_RANGE := 1800.0
const SPELL_COLORS := {"MAGIC MISSILE": Color("#38bdf8"), "FIREBALL": Color("#ff6a1a"), "LIGHTNING": Color("#7df9ff"), "HEALING": Color("#4ade80")}
const MENU_GLOW := Color("#fbbf24")
const HAND_GLOW := Color("#8fd3ff")

# Weapon fit in the hand. The MD2 frame-0 pose is measured to find the pommel -> tip axis, which is aligned with
# the controller grip pose -Z (through the closed fist); the blade's flat faces the palm (+X).
const WEAPON_SCALE := 0.85 # multiplier on the modellist scale
const WEAPON_GRIP_FRACTION := 0.18 # where along pommel -> tip the hand holds the weapon
const WEAPON_GRIP_FRACTION_OVERRIDES := {"weaponsorcerer": 0.4}
const WEAPON_OFFSET := Vector3.ZERO # extra anchor offset in grip space (units)
const WEAPON_ROT_DEG := Vector3.ZERO # extra anchor rotation in grip space (degrees)

const REFRESH_RATE := 90.0 # Hz; used when the headset offers it (Quest 3: 72/80/90/120)
const RENDER_SCALE := 0.85 # multiplier on the runtime-recommended per-eye resolution

const UI_SIZE := Vector2i(1920, 1080)
const UI_BASE_SIZE := Vector2i(1280, 720) # smaller layout canvas than desktop so text is readable on the panel
const UI_WIDTH := 1.6 * UNITS_PER_METER
const UI_DISTANCE := 1.5 * UNITS_PER_METER
const UI_FOLLOW_ANGLE := 0.6 # radians the head may turn away before the panels recentre
const UI_FOLLOW_SPEED := 4.0

# HUD overlays (stat bar, minimap, debug panel) each get their own panel placed at a fixed angle from where the
# player faces, like a VR dungeon crawler: info in the upper corners of view, stat bar low. Angles in degrees
# (yaw: + is right; pitch: + is up). The anchor is the quad corner/edge that sits at that angle.
const OVERLAY_DISTANCE := 1.4 * UNITS_PER_METER
const OVERLAY_PIXEL := UI_WIDTH / 1280.0 # world size of one overlay pixel (GameUI.HUD_SCALE sets the stat bar's pixels)
const OVERLAY_SUPERSAMPLE := 2 # render overlays at this multiple of their pixel size for sharp text
const OVERLAY_REFRESH_INTERVAL := 0.5
const DEBUG_PANEL_ANGLES := Vector2(-38.0, 20.0) # top-left corner of the debug panel
const MINIMAP_ANGLES := Vector2(38.0, 20.0) # top-right corner of the minimap
const STAT_BAR_ANGLES := Vector2(0.0, -30.0) # top edge (centre) of the stat bar

var game # Game (untyped to avoid a class cycle)
var simulated := false # --xr-simulate: build the rig without a runtime, using fixed head/hand poses
var webxr := false # created for a browser WebXR session (see Game._webxr_started) rather than OpenXR
var render_scale := RENDER_SCALE
var refresh_rate := REFRESH_RATE
var origin: XROrigin3D
var head: XRCamera3D
var left_hand: XRController3D
var right_grip: XRController3D
var right_aim: XRController3D
var weapon_anchor: Node3D
var ui_viewport: SubViewport
var ui_panel: MeshInstance3D
var overlays: Array = [] # {control, viewport, quad, angles, anchor}
var laser: MeshInstance3D

var weapon_tip_local := Vector3.ZERO
var weapon_pommel_local := Vector3.ZERO
var swing_state := new_swing_state()

var _written_yaw := INF
var _last_local_head := Vector3.ZERO
var _has_last_head := false
var _prev_buttons: Dictionary = {}
var _sprint_toggle := false
var _panel_yaw := INF
var _panel_following := true
var _panel_was_menu := false
var _hud_yaw := INF
var _overlay_refresh_timer := 0.0
var _hud_following := true
var _prev_tip_origin := Vector3.ZERO
var _prev_hand_rel := Vector3.ZERO
var _hand_speed := 0.0
var _has_prev_tip := false
var _pointer_pressed := false
var _hit_this_swing: Array = []
var has_input_focus := true
var _was_focused := false

var gestures_enabled := true # options: Hand Gestures / Spell Signs
var spell_signs_enabled := true
var stick_strafes := false
var always_show_hands := true # also draw the hands while gestures aren't driving the rig
var microgestures_enabled := false # Meta thumb swipes: snap turn, weapon switch, jump, grab; off while the main gestures are tuned
var _last_hand_log := ["", ""]
var hand_mode := false # bare hands are driving the rig instead of controllers
var gestures := HandGestures.new()
var hand_visuals: Array[HandVisual] = [] # left, right
var _hand_radii: Array[PackedFloat32Array] = []
var _shown_hands: Array[HandGestures.Hand] = [HandGestures.Hand.new(false), HandGestures.Hand.new(true)] # for always_show_hands; never read for gestures
var _holding_joints: Array[PackedVector3Array] = [] # a hand around each controller, relative to its grip pose
var _hands_lost_time := 0.0
var _hands_announced := false
var _swing_gap := 0.0
var _stick_ring: MeshInstance3D
var _stick_knob: MeshInstance3D
var _sim_trackers: Array[XRHandTracker] = []


# Returns a ready rig, or null when no OpenXR runtime/headset is available.
static func try_create(p_game) -> XRRig:
	var args := OS.get_cmdline_user_args()
	if "--no-xr" in args:
		return null
	var simulate := "--xr-simulate" in args
	if not simulate:
		var xr := XRServer.find_interface("OpenXR")
		if xr == null:
			return null
		if not xr.is_initialized() and not xr.initialize():
			return null
	var rig := XRRig.new()
	rig.name = "XRRig"
	rig.game = p_game
	rig.simulated = simulate
	print("XR rig simulated without a headset" if simulate else "OpenXR initialized: running in VR mode")
	return rig


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not simulated:
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if not simulated and not webxr:
		# Lets the runtime's fixed/dynamic foveation (xr/openxr/foveation_*) apply on the Mobile renderer.
		get_viewport().vrs_mode = Viewport.VRS_XR
		# Untyped: the OpenXRInterface class doesn't exist in web export templates, so naming it breaks parsing there.
		var xr = XRServer.find_interface("OpenXR")
		if xr != null:
			xr.render_target_size_multiplier = render_scale
			xr.session_begun.connect(_apply_refresh_rate.bind(xr))
			_apply_refresh_rate(xr)
			# VISIBLE follows FOCUSED when a system overlay (Universal Menu, notifications) takes input focus.
			xr.session_visible.connect(_set_input_focus.bind(false))
			xr.session_focussed.connect(_set_input_focus.bind(true))

	origin = XROrigin3D.new()
	origin.name = "XROrigin"
	origin.world_scale = UNITS_PER_METER
	add_child(origin)
	origin.current = true

	head = XRCamera3D.new()
	head.name = "XRHead"
	head.near = 1.0
	head.far = 3600.0
	origin.add_child(head)
	head.current = true

	left_hand = _controller("LeftHand", &"left_hand", &"grip")
	right_grip = _controller("RightHandGrip", &"right_hand", &"grip")
	right_aim = _controller("RightHandAim", &"right_hand", &"aim")

	weapon_anchor = Node3D.new()
	weapon_anchor.name = "WeaponAnchor"
	weapon_anchor.position = WEAPON_OFFSET
	weapon_anchor.rotation_degrees = WEAPON_ROT_DEG
	right_grip.add_child(weapon_anchor)

	_build_ui_panel()
	_build_laser()
	_build_hands()
	if simulated:
		# Standing head and a right hand held forward with the weapon raised.
		head.position = Vector3(0, CollisionWorld.EYE_HEIGHT, 0)
		right_grip.position = Vector3(18, CollisionWorld.EYE_HEIGHT - 35, -30)
		right_grip.rotation_degrees = Vector3(35, 10, 0)
		right_aim.transform = right_grip.transform
		left_hand.position = Vector3(-18, CollisionWorld.EYE_HEIGHT - 35, -30)
		_simulate_hands()


func _exit_tree() -> void:
	for t in _sim_trackers:
		XRServer.remove_tracker(t)
	_sim_trackers.clear()


# Picks the requested rate or the fastest offered rate below it.
func _apply_refresh_rate(xr) -> void:
	var rates: Array = xr.get_available_display_refresh_rates()
	if rates.is_empty():
		return
	var best := 0.0
	for r: float in rates:
		if r <= refresh_rate + 0.5 and r > best:
			best = r
	if best == 0.0:
		push_warning("OpenXR: no supported refresh rate at or below %.0f Hz; keeping runtime rate" % refresh_rate)
		return
	if not is_equal_approx(best, refresh_rate):
		push_warning("OpenXR: %.0f Hz unavailable; requesting %.0f Hz" % [refresh_rate, best])
	if best > 0.0 and not is_equal_approx(xr.display_refresh_rate, best):
		xr.display_refresh_rate = best
	if best > 0.0:
		var size: Vector2 = xr.get_render_target_size()
		print("OpenXR: %.0f Hz, render scale %.2f, %dx%d per eye" % [xr.display_refresh_rate,
			xr.render_target_size_multiplier, size.x, size.y])


# Focus awareness (Meta VRC.Quest.Input.4): while another app or the Universal Menu has input focus, keep
# rendering but hide the hands, weapon and pointer, ignore controller input and pause the game.
func _set_input_focus(focused: bool) -> void:
	if focused == has_input_focus and (focused or _was_focused):
		return
	has_input_focus = focused
	for c: XRController3D in [left_hand, right_grip, right_aim]:
		c.visible = focused
	if not focused:
		_hide_hands()
	if focused:
		_was_focused = true
		return
	_release_pointer()
	gestures.reset()
	_has_prev_tip = false
	swing_state = new_swing_state()
	# The session also passes through VISIBLE on its way to FOCUSED at startup; only pause after real focus loss.
	if _was_focused:
		game.on_xr_focus_lost()


func _controller(node_name: String, tracker: StringName, pose: StringName) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = pose
	origin.add_child(c)
	return c


func _build_ui_panel() -> void:
	ui_viewport = SubViewport.new()
	ui_viewport.name = "UIViewport"
	ui_viewport.size = UI_SIZE
	ui_viewport.size_2d_override = UI_BASE_SIZE
	ui_viewport.size_2d_override_stretch = true
	ui_viewport.transparent_bg = true
	ui_viewport.disable_3d = true
	ui_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(ui_viewport)

	var quad := QuadMesh.new()
	quad.size = Vector2(UI_WIDTH, UI_WIDTH * float(UI_SIZE.y) / UI_SIZE.x)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.disable_fog = true
	mat.render_priority = 10
	mat.albedo_texture = ui_viewport.get_texture()
	ui_panel = MeshInstance3D.new()
	ui_panel.name = "UIPanel"
	ui_panel.mesh = quad
	ui_panel.material_override = mat
	ui_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ui_panel)


# Moves the game's HUD elements out of the full-screen UI onto their own world-space panels.
func attach_hud_overlays(ui) -> void:
	_add_overlay(ui.take_hud_panel(), STAT_BAR_ANGLES, Vector2(0.0, 1.0))
	_add_overlay(ui.take_minimap(), MINIMAP_ANGLES, Vector2(1.0, 1.0))
	_add_overlay(ui.take_info_panel(), DEBUG_PANEL_ANGLES, Vector2(-1.0, 1.0))


# Undoes attach_hud_overlays when a WebXR session ends; the caller then hands the controls back to the UI
# (GameUI.restore_hud_panels) before this rig, and the overlay viewports with it, are freed.
func detach_hud_overlays() -> void:
	for o: Dictionary in overlays:
		var control: Control = o.control
		control.resized.disconnect(_fit_overlay.bind(o))
		control.visibility_changed.disconnect(_sync_overlay_visibility.bind(o))
		for item: CanvasItem in o.watched:
			if is_instance_valid(item):
				item.draw.disconnect(_render_overlay.bind(o))
	overlays.clear()


# anchor: which point of the quad sits at the given angles, in quad half-extents (-1..1; x right, y up).
func _add_overlay(control: Control, angles: Vector2, anchor: Vector2) -> void:
	var vp := SubViewport.new()
	vp.name = "%sViewport" % control.name
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	vp.add_child(control)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.disable_fog = true
	mat.render_priority = 9 # below the menu panel
	mat.albedo_texture = vp.get_texture()
	var quad := MeshInstance3D.new()
	quad.name = "%sPanel" % control.name
	quad.mesh = QuadMesh.new()
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(quad)
	var o := {"control": control, "viewport": vp, "quad": quad, "angles": angles, "anchor": anchor, "watched": []}
	overlays.append(o)
	control.resized.connect(_fit_overlay.bind(o))
	control.visibility_changed.connect(_sync_overlay_visibility.bind(o))
	_watch_redraws(control, o)
	_sync_overlay_visibility(o)
	_fit_overlay(o)


func _watch_redraws(item: Node, o: Dictionary) -> void:
	if item is CanvasItem:
		(item as CanvasItem).draw.connect(_render_overlay.bind(o))
		o.watched.append(item)
	for child in item.get_children():
		_watch_redraws(child, o)


func _render_overlay(o: Dictionary) -> void:
	var shown: bool = (o.control as Control).visible
	(o.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE if shown else SubViewport.UPDATE_DISABLED


func _sync_overlay_visibility(o: Dictionary) -> void:
	(o.quad as MeshInstance3D).visible = (o.control as Control).visible
	_render_overlay(o)


func _fit_overlay(o: Dictionary) -> void:
	var control: Control = o.control
	var px := Vector2i(ceili(control.size.x), ceili(control.size.y))
	if px.x <= 0 or px.y <= 0:
		return
	control.position = Vector2.ZERO
	var vp: SubViewport = o.viewport
	var ss := mini(OVERLAY_SUPERSAMPLE, 16384 / maxi(px.x, px.y))
	vp.size = px * maxi(1, ss)
	vp.size_2d_override = px
	(o.quad.mesh as QuadMesh).size = Vector2(px) * OVERLAY_PIXEL
	_render_overlay(o)


# Body-locked placement: overlays share one lazily-following yaw and ignore the menu, so they never jump.
func _place_overlays(delta: float, head_yaw: float, hp: Vector3) -> void:
	if overlays.is_empty():
		return
	_overlay_refresh_timer += delta
	if _overlay_refresh_timer >= OVERLAY_REFRESH_INTERVAL:
		_overlay_refresh_timer = 0.0
		for o: Dictionary in overlays:
			_render_overlay(o)
	if is_inf(_hud_yaw):
		_hud_yaw = head_yaw
	var diff := angle_difference(_hud_yaw, head_yaw)
	if absf(diff) > UI_FOLLOW_ANGLE:
		_hud_following = true
	if _hud_following:
		_hud_yaw += diff * minf(1.0, UI_FOLLOW_SPEED * delta)
		if absf(angle_difference(_hud_yaw, head_yaw)) < 0.02:
			_hud_following = false
	for o: Dictionary in overlays:
		var quad: MeshInstance3D = o.quad
		var a: Vector2 = o.angles
		# Faces the head: the quad's +Z points back along the view ray.
		var b := Basis(Vector3.UP, _hud_yaw + deg_to_rad(-a.x)) * Basis(Vector3.RIGHT, deg_to_rad(a.y))
		var anchor_pos := hp + b * Vector3(0, 0, -OVERLAY_DISTANCE)
		var half: Vector2 = (quad.mesh as QuadMesh).size * 0.5
		var anchor: Vector2 = o.anchor
		quad.global_basis = b
		quad.global_position = anchor_pos - b * Vector3(anchor.x * half.x, anchor.y * half.y, 0.0)


func _build_laser() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.4, 0.4, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.8, 1.0)
	mat.no_depth_test = true
	mat.render_priority = 11
	laser = MeshInstance3D.new()
	laser.name = "PointerLaser"
	laser.mesh = box
	laser.material_override = mat
	laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	laser.visible = false
	right_aim.add_child(laser)

# ---------------------------------------------------------------- Weapon (fixed pose)

# Attaches the player's MD2 weapon to the right controller in a fixed pose. The MD2 is set to frame 0 once
# and never animated; all movement comes from the tracked controller.
func attach_weapon(mesh: MeshInstance3D, md2: MD2Model, def_name: String, def_scale: float) -> void:
	var fit := weapon_fit(md2, def_name, def_scale)
	mesh.transform = fit.transform
	md2.set_pose(mesh, [0], [1.0])
	weapon_anchor.add_child(mesh)
	weapon_tip_local = weapon_anchor.transform * fit.tip
	weapon_pommel_local = weapon_anchor.transform * fit.pommel
	_has_prev_tip = false
	swing_state = new_swing_state()


static func weapon_fit(md2: MD2Model, def_name: String, def_scale: float) -> Dictionary:
	var verts := PackedVector3Array()
	if md2.mesh != null and md2.mesh.get_surface_count() > 0:
		verts = md2.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var frac: float = WEAPON_GRIP_FRACTION_OVERRIDES.get(def_name.to_lower(), WEAPON_GRIP_FRACTION)
	return weapon_grip_transform(verts, frac, def_scale * WEAPON_SCALE)


# Measures a frame-0 weapon mesh and returns the model -> grip-space transform that puts the hand point at
# the origin and the blade along -Z. The tip is the end of the long axis furthest along +X+Y (MD2 weapons
# are modelled in the right hand of a standing character with the blade pointing out and up).
static func weapon_grip_transform(verts: PackedVector3Array, grip_fraction: float, scale: float) -> Dictionary:
	if verts.is_empty():
		return {"transform": Transform3D.IDENTITY.scaled(Vector3.ONE * scale), "tip": Vector3(0, 0, -scale), "pommel": Vector3.ZERO}
	var c := Vector3.ZERO
	for p in verts:
		c += p
	c /= verts.size()
	var end_a := c
	var best := -1.0
	for p in verts:
		var d := p.distance_squared_to(c)
		if d > best:
			best = d
			end_a = p
	var end_b := end_a
	best = -1.0
	for p in verts:
		var d := p.distance_squared_to(end_a)
		if d > best:
			best = d
			end_b = p
	var tip := end_a
	var pommel := end_b
	if end_b.x + end_b.y > end_a.x + end_a.y:
		tip = end_b
		pommel = end_a
	var axis := tip - pommel
	if axis.length_squared() < 1e-6:
		axis = Vector3(0, 0, -1)
	axis = axis.normalized()
	var side := Vector3(0, 0, 1) - axis * axis.z
	if side.length_squared() < 1e-4:
		side = Vector3(1, 0, 0) - axis * axis.x
	side = side.normalized()
	var z := -axis
	var y := z.cross(side).normalized()
	var rot := Basis(side, y, z).transposed() # model axis -> -Z, model side -> +X
	var b := rot.scaled(Vector3.ONE * scale)
	var grip := pommel.lerp(tip, grip_fraction)
	var xf := Transform3D(b, -(b * grip))
	return {"transform": xf, "tip": xf * tip, "pommel": xf * pommel}

# ---------------------------------------------------------------- Swing melee

enum SwingPhase { IDLE, WINDUP, SWING, COOLDOWN }

static func new_swing_state() -> Dictionary:
	return {"phase": SwingPhase.IDLE, "travel": 0.0, "time": 0.0, "cooldown": 0.0}


# Exponential smoothing of the measured speed so single-frame tracking spikes are ignored.
static func smooth_speed(current: float, raw: float, delta: float) -> float:
	return lerpf(current, raw, 1.0 - exp(-delta / SWING_SPEED_SMOOTHING))


# Advances the swing state machine for the current (smoothed) hand speed in units/s.
# A swing only counts once the hand is moving faster than SWING_START_SPEED and has kept that up long enough to
# cover SWING_MIN_TRAVEL; quick twitches, wrist turns and repositioning the weapon never qualify.
# Returns "start" when a real swing begins, "end" when it finishes, or "" otherwise.
static func swing_step(state: Dictionary, speed: float, delta: float) -> String:
	match state.phase:
		SwingPhase.COOLDOWN:
			state.cooldown -= delta
			if state.cooldown <= 0.0 and speed < SWING_END_SPEED:
				state.phase = SwingPhase.IDLE
		SwingPhase.IDLE:
			if speed >= SWING_START_SPEED:
				state.phase = SwingPhase.WINDUP
				state.travel = speed * delta
				state.time = delta
		SwingPhase.WINDUP:
			if speed < SWING_START_SPEED:
				state.phase = SwingPhase.IDLE
			else:
				state.travel += speed * delta
				state.time += delta
				if state.travel >= SWING_MIN_TRAVEL:
					state.phase = SwingPhase.SWING
					return "start"
				if state.time > SWING_MAX_WINDUP:
					state.phase = SwingPhase.IDLE
		SwingPhase.SWING:
			if speed < SWING_END_SPEED:
				state.phase = SwingPhase.COOLDOWN
				state.cooldown = SWING_COOLDOWN
				return "end"
	return ""


# True when the blade (pommel -> tip) or the tip's sweep since last frame touches the padded box.
static func blade_hits_box(box_min: Vector3, box_max: Vector3, pad: float, pommel: Vector3, tip: Vector3, prev_tip: Vector3) -> bool:
	if box_max.x < box_min.x or box_max.y < box_min.y or box_max.z < box_min.z:
		return false
	var box := AABB(box_min - Vector3.ONE * pad, box_max - box_min + Vector3.ONE * pad * 2.0)
	if box.has_point(tip) or box.has_point(pommel):
		return true
	return box.intersects_segment(pommel, tip) != null or box.intersects_segment(prev_tip, tip) != null


# Hand speed relative to the head, so leaning, stepping, smooth turning and locomotion don't count as swinging.
# Using the hand (not the blade tip, ~0.7 m out) means small wrist turns don't register.
func _hand_position_from_head() -> Vector3:
	var inv := origin.global_transform.affine_inverse()
	return inv * right_grip.global_position - head.position


# Controllers also swing spell staffs. Bare hands hold no staff, and pushing a spell out is not a swing.
func _can_swing(playing: bool) -> bool:
	if not playing or game.player_dead:
		return false
	return not hand_mode or (game.is_melee_weapon() and not gestures.caster.busy())


# can_swing: swings are detected (and open doors/containers); can_hit: the blade also damages monsters.
func _update_swing(delta: float, can_swing: bool, can_hit: bool) -> void:
	if hand_mode:
		# Fast swings can outrun hand tracking for a few frames; the frame it returns then covers the whole gap,
		# so the swing keeps its speed and still hits what the blade passed through.
		if not gestures.right.tracked:
			_swing_gap += delta
			if _swing_gap > HandGestures.TRACKING_GRACE:
				_has_prev_tip = false
				swing_state = new_swing_state()
			return
		delta += _swing_gap
		_swing_gap = 0.0
	var hand_xf: Transform3D = (weapon_anchor.get_parent() as Node3D).global_transform
	var tip_world: Vector3 = hand_xf * weapon_tip_local
	var pommel_world: Vector3 = hand_xf * weapon_pommel_local
	var tip_o: Vector3 = origin.global_transform.affine_inverse() * tip_world
	var hand_rel := _hand_position_from_head()
	if not _has_prev_tip or delta <= 0.0:
		_prev_tip_origin = tip_o
		_prev_hand_rel = hand_rel
		_hand_speed = 0.0
		_has_prev_tip = true
		return
	var raw_speed: float = (hand_rel - _prev_hand_rel).length() / delta
	_hand_speed = smooth_speed(_hand_speed, raw_speed, delta)
	var prev_tip_world: Vector3 = origin.global_transform * _prev_tip_origin
	var ev := swing_step(swing_state, _hand_speed if can_swing else 0.0, delta)
	if ev == "start":
		_hit_this_swing.clear()
		haptic(40, 0.25)
		game.on_xr_swing_started(_hand_speed / SWING_START_SPEED)
	if swing_state.phase == SwingPhase.SWING and can_hit:
		var dir: Vector3 = tip_world - prev_tip_world
		dir = dir.normalized() if dir.length_squared() > 1e-6 else -head.global_basis.z
		for m in game.monsters:
			if m.dead or m.health <= 0.0 or m in _hit_this_swing:
				continue
			if blade_hits_box(m.bbox.min, m.bbox.max, HIT_PADDING, pommel_world, tip_world, prev_tip_world):
				_hit_this_swing.append(m)
				game.apply_melee_hit(m, dir)
				haptic(120, 0.9)
	_prev_tip_origin = tip_o
	_prev_hand_rel = hand_rel

# ---------------------------------------------------------------- Input

func _just(c: XRController3D, button: String) -> bool:
	var key := "%s:%s" % [c.name, button]
	var down := c.is_button_pressed(button)
	var was: bool = _prev_buttons.get(key, false)
	_prev_buttons[key] = down
	return down and not was


static func _stick(v: Vector2) -> Vector2:
	var mag := v.length()
	if mag <= STICK_DEADZONE or is_equal_approx(mag, STICK_DEADZONE):
		return Vector2.ZERO
	return v * (minf(1.0, (mag - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)) / mag)


# Reads the controllers into the same dictionary shape GamepadInput.poll returns. Also drives the UI pointer
# and the menu button, including while paused.
func poll(delta: float, paused: bool) -> Dictionary:
	if not has_input_focus:
		return {}
	if _update_hand_mode(delta):
		return _poll_hands(delta, paused)
	_show_passive_hands(delta)
	var trigger_down := right_aim.get_float("trigger") > 0.6
	var trigger_just: bool = trigger_down and not _prev_buttons.get("trigger", false)
	_prev_buttons["trigger"] = trigger_down
	var left_trigger_down := left_hand.get_float("trigger") > 0.6
	var left_trigger_just: bool = left_trigger_down and not _prev_buttons.get("left_trigger", false)
	_prev_buttons["left_trigger"] = left_trigger_down
	var menu := _just(left_hand, "menu_button") or left_trigger_just
	var a := _just(right_grip, "ax_button")
	var b := _just(right_grip, "by_button")
	var x := _just(left_hand, "ax_button")
	var y := _just(left_hand, "by_button")
	# WebXR exposes the standard gamepad names instead of the OpenXR action map's.
	var stick_click := "thumbstick_click" if webxr else "primary_click"
	var l3 := _just(left_hand, stick_click)
	var r3 := _just(right_grip, stick_click)
	_update_pointer(trigger_down)

	if paused:
		if game.ui.is_menu_visible() and game.world_ready:
			if menu:
				game.ui.on_back_or_resume()
			elif b:
				game.ui.on_back_or_resume()
		return {}

	var stick := "thumbstick" if webxr else "primary"
	var move := _stick(left_hand.get_vector2(stick))
	var look := _stick(right_grip.get_vector2(stick))
	if l3:
		_sprint_toggle = not _sprint_toggle
	if _sprint_toggle and move.length() < 0.05:
		_sprint_toggle = false
	var fly: bool = game.fly_mode
	var cycle := 0
	if y or r3:
		cycle = 1
	elif x:
		cycle = -1
	return {
		"move_x": move.x, "move_y": -move.y, "turn": look.x,
		"sprint": _sprint_toggle, "jump": a and not fly,
		"fly_up": fly and (right_grip.is_button_pressed("ax_button") or look.y > 0.5),
		"fly_down": fly and look.y < -0.5,
		"attack": trigger_just, "interact": b, "cycle_weapon": cycle, "pause_toggle": menu,
	}


# Combines gamepad and XR input dictionaries (axes add, flags OR) so both can be used together.
static func merge_input(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate()
	for k in b:
		var v = b[k]
		if not out.has(k):
			out[k] = v
		elif v is bool:
			out[k] = bool(out[k]) or v
		elif v is float or v is int:
			if k == "cycle_weapon":
				out[k] = out[k] if int(out[k]) != 0 else v
			else:
				out[k] = clampf(float(out[k]) + float(v), -1.0, 1.0)
	return out


func haptic(duration_ms: float, strength: float) -> void:
	if right_grip == null or not has_input_focus:
		return
	if hand_mode:
		hand_visuals[1].pulse(strength)
		return
	right_grip.trigger_haptic_pulse("haptic", 0.0, clampf(strength, 0.0, 1.0), clampf(duration_ms, 10.0, 2000.0) / 1000.0, 0.0)


# Spell origin/direction from the right controller's (or hand's) aim ray.
func aim_ray() -> Array:
	var from := right_aim.global_position
	var dir := -right_aim.global_basis.z.normalized()
	return [from, _assist_aim(from, dir) if hand_mode else dir]


# ---------------------------------------------------------------- Hand tracking

func _build_hands() -> void:
	for i in 2:
		var v := HandVisual.new()
		v.name = "LeftHandVisual" if i == 0 else "RightHandVisual"
		origin.add_child(v)
		hand_visuals.append(v)
		var radii := PackedFloat32Array()
		radii.resize(XRHandTracker.HAND_JOINT_MAX)
		_hand_radii.append(radii)
		_holding_joints.append(HandPoseSim.holding(i == 1, HAND_WEAPON_TILT))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(HAND_GLOW, 0.45)
	mat.disable_fog = true
	var ring := TorusMesh.new()
	ring.outer_radius = HandGestures.STICK_FULL * UNITS_PER_METER
	ring.inner_radius = ring.outer_radius - 0.3
	ring.rings = 32
	ring.ring_segments = 6
	_stick_ring = _stick_part("MoveStick", ring, mat)
	var ball := SphereMesh.new()
	ball.radius = 0.7
	ball.height = 1.4
	ball.radial_segments = 10
	ball.rings = 6
	_stick_knob = _stick_part("MoveStickKnob", ball, mat)


func _stick_part(node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = node_name
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	origin.add_child(m)
	return m


func _hide_hands() -> void:
	for v in hand_visuals:
		v.visible = false
	_stick_ring.visible = false
	_stick_knob.visible = false


# Head pose in tracking space, metres.
func _head_metres() -> Transform3D:
	return Transform3D(head.transform.basis.orthonormalized(), head.position / UNITS_PER_METER)


# Joint positions in tracking space (metres), or empty when bare hands aren't tracked there.
func _read_hand(i: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var tracker := XRServer.get_tracker(&"/user/hand_tracker/left" if i == 0 else &"/user/hand_tracker/right") as XRHandTracker
	if tracker == null or not tracker.has_tracking_data:
		return out
	match tracker.hand_tracking_source:
		XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
			pass
		XRHandTracker.HAND_TRACKING_SOURCE_UNKNOWN:
			# WebXR never names a source. Some PC runtimes don't either, and also report the fingers of a hand
			# holding a controller, which must stay a controller.
			if _holds_controller(i):
				return out
			# Godot's WebXR drops a lost hand's controller tracker but leaves its last finger pose marked as tracked.
			if webxr and XRServer.get_tracker((left_hand if i == 0 else right_grip).tracker) == null:
				return out
		_:
			return out
	var frame := XRServer.get_reference_frame()
	out.resize(XRHandTracker.HAND_JOINT_MAX)
	for j in XRHandTracker.HAND_JOINT_MAX:
		out[j] = frame * tracker.get_hand_joint_transform(j).origin
		_hand_radii[i][j] = tracker.get_hand_joint_radius(j)
	return out


func _holds_controller(i: int) -> bool:
	var tracker := XRServer.get_tracker((left_hand if i == 0 else right_grip).tracker) as XRPositionalTracker
	return tracker != null and tracker.profile not in ["", NO_PROFILE, HAND_PROFILE]


func _controllers_tracked() -> bool:
	for i in 2:
		if _controller_tracked(i):
			return true
	return false


func _controller_tracked(i: int) -> bool:
	var c := left_hand if i == 0 else right_grip
	return c.get_has_tracking_data() and (webxr or _holds_controller(i))


# Reads both hands and decides whether they or the controllers are in charge. Returns hand_mode.
func _update_hand_mode(delta: float) -> bool:
	if not gestures_enabled:
		_set_hand_mode(false)
		return false
	var head_pos := head.position / UNITS_PER_METER
	for i in 2:
		var c := left_hand if i == 0 else right_grip
		var hand := gestures.left if i == 0 else gestures.right
		# The runtime maps its own pinch detection onto the trigger action; it is only there to confirm ours.
		var native := c.get_float("trigger") if c.get_has_tracking_data() and not _holds_controller(i) else -1.0
		hand.update(_read_hand(i), head_pos, native, delta)
	if gestures.left.tracked or gestures.right.tracked:
		_hands_lost_time = 0.0
		_set_hand_mode(true)
	elif hand_mode:
		_hands_lost_time += delta
		if _hands_lost_time > HAND_SWITCH_TIME and _controllers_tracked():
			_set_hand_mode(false)
	return hand_mode


func _set_hand_mode(on: bool) -> void:
	if on == hand_mode:
		return
	hand_mode = on
	gestures.release_actions()
	_release_pointer()
	_prev_buttons.clear()
	# A pinch or trigger held through the switch must not count as a new press.
	_prev_buttons["trigger"] = true
	_prev_buttons["left_trigger"] = true
	_sprint_toggle = false
	_has_prev_tip = false
	_swing_gap = 0.0
	swing_state = new_swing_state()
	weapon_anchor.visible = true
	if not on:
		_hide_hands()


# The hand-tracking counterpart of the controller half of poll().
func _poll_hands(delta: float, paused: bool) -> Dictionary:
	var right := gestures.right
	var head_xf := _head_metres()
	var spell := "" if game.is_melee_weapon() else str(game.current_gun_name())
	_pose_right_hand(head_xf, spell, delta)
	if paused:
		weapon_anchor.visible = false # leave the hand free to point
	elif not _hands_announced:
		_hands_announced = true
		game.ui.toast("Hands ready: close your left hand to grab a joystick. Push to walk, sideways to turn.")
	var a := gestures.step(head_xf, {"menu": paused, "spell_in_hand": spell != "", "signs": spell_signs_enabled, "strafe": stick_strafes,
		"micro_left": _micro(left_hand) if microgestures_enabled else "",
		"micro_right": _micro(right_grip) if microgestures_enabled else ""}, delta)
	if OS.is_debug_build() and OS.has_feature("android"):
		_log_hands(a)
	_update_pointer(right.tracked and right.pinch == HandGestures.Pinch.INDEX and not right.faces(head_xf.origin))
	laser.visible = laser.visible and right.tracked
	_update_hand_visuals(spell, delta)
	if paused:
		if a.menu and game.ui.is_menu_visible() and game.world_ready:
			game.ui.on_back_or_resume()
		return {}
	if gestures.caster.just_armed:
		game.audio.play_sound("buttonselect111.wav", 0.3)
	var out := {
		"move_x": a.move.x, "move_y": -a.move.y, "turn": a.turn, "snap_turn": a.snap_turn, "sprint": a.sprint,
		"jump": a.jump and not game.fly_mode,
		"attack": a.attack, "cycle_weapon": a.cycle, "pause_toggle": a.menu,
	}
	if a.grab != "":
		var hand := gestures.left if a.grab == "left" else right
		out["grab_ray"] = _hand_ray(hand, head_xf)
		hand_visuals[0 if a.grab == "left" else 1].pulse(0.5)
	if a.sign != "":
		var ray := _hand_ray(right, head_xf)
		out["cast_spell"] = {"spell": _sign_spell(a.sign, spell), "ray": [ray[0], _assist_aim(ray[0], ray[1])]}
		hand_visuals[1].pulse(1.0)
	return out


# An open palm throws a Fireball, or whichever spell is equipped.
static func _sign_spell(sign: String, equipped: String) -> String:
	return equipped if sign == "palm" and equipped != "" else HandGestures.SIGN_SPELLS[sign]


# Debug builds on the headset: every change in what each hand is seen doing, for `adb logcat -s godot`.
func _log_hands(a: Dictionary) -> void:
	for i in 2:
		var hand := gestures.left if i == 0 else gestures.right
		var state := "lost"
		if hand.tracked:
			state = "fist" if hand.fist else ["free", "pinch", "middle pinch"][hand.pinch]
			if i == 0 and gestures.stick.active:
				state += " JOYSTICK"
			if i == 1 and gestures.caster.sign != "":
				state += " sign=" + gestures.caster.sign + (" CHARGED" if gestures.caster.charge() >= 1.0 else "")
		if i == 1 and (a.sign != "" or a.attack):
			state += " CAST " + (a.sign if a.sign != "" else "pinch")
		if state == _last_hand_log[i]:
			continue
		_last_hand_log[i] = state
		# Relative to where the player looks: right, up, forward.
		var head_xf := _head_metres()
		var look := Basis(HandGestures._flat_right(head_xf), Vector3.UP, HandGestures._flat_forward(head_xf))
		var at := (hand.palm - head_xf.origin) * look
		var facing := hand.normal * look
		print("HAND %s %s | curl %.2f %.2f %.2f %.2f | palm %.2f %.2f %.2f | facing %.2f %.2f %.2f | native %.2f" % ["L" if i == 0 else "R", state,
			hand.curl[0], hand.curl[1], hand.curl[2], hand.curl[3], at.x, at.y, at.z, facing.x, facing.y, facing.z,
			(left_hand if i == 0 else right_grip).get_float("trigger")])


func _micro(c: XRController3D) -> String:
	var fired := ""
	for name: String in MICROGESTURES:
		if _just(c, name):
			fired = name
	return fired


# Puts the weapon in the fist and, where the runtime has no pointing pose for hands, aims along the arm.
func _pose_right_hand(head_xf: Transform3D, spell: String, delta: float) -> void:
	var hand := gestures.right
	# Spells are cast from the bare hand (see HandVisual's orb), so the staff model is only for controllers.
	# It also makes way while the weapon hand casts.
	weapon_anchor.visible = spell == "" and not gestures.caster.busy() and hand.lost_time < HAND_WEAPON_LINGER
	if not hand.tracked:
		return
	var grip := HandGestures.grip_transform(hand, HAND_WEAPON_TILT)
	grip.origin *= UNITS_PER_METER
	if _has_prev_tip:
		var steady := clampf(1.0 - hand.velocity.length() / HAND_FAST, 0.0, 1.0)
		var prev := right_grip.transform
		grip.basis = Basis(prev.basis.get_rotation_quaternion().slerp(grip.basis.get_rotation_quaternion(), _blend(delta, HAND_ROT_SMOOTHING * steady)))
		grip.origin = prev.origin.lerp(grip.origin, _blend(delta, HAND_POS_SMOOTHING * steady))
	right_grip.transform = grip
	if not right_aim.get_has_tracking_data():
		var aim := HandGestures.aim_transform(hand, head_xf)
		aim.origin *= UNITS_PER_METER
		right_aim.transform = aim


static func _blend(delta: float, tau: float) -> float:
	return 1.0 if tau < 1e-4 else 1.0 - exp(-delta / tau)


func _update_hand_visuals(spell: String, delta: float) -> void:
	for i in 2:
		var hand := gestures.left if i == 0 else gestures.right
		var v := hand_visuals[i]
		v.visible = hand.lost_time < HandGestures.TRACKING_GRACE
		if not v.visible:
			continue
		var sign := gestures.caster.sign if i == 1 else ""
		var charge := gestures.caster.charge() if i == 1 else 0.0
		var color := HAND_GLOW
		if i == 1 and spell != "":
			color = SPELL_COLORS[_sign_spell(sign, spell) if charge > 0.0 else spell]
			charge = 0.0 if hand.fist else 0.6 + 0.4 * charge
		elif charge > 0.0:
			color = SPELL_COLORS[HandGestures.SIGN_SPELLS[sign]]
		elif i == 0 and gestures.menu_progress() > 0.15:
			color = MENU_GLOW
			charge = gestures.menu_progress()
		v.update_pose(hand, _hand_radii[i], UNITS_PER_METER, color, charge, delta)
	var dragging := gestures.stick.active and hand_visuals[0].visible
	_stick_ring.visible = dragging
	_stick_knob.visible = dragging
	if dragging:
		_stick_ring.position = (gestures.neck + gestures.stick.anchor) * UNITS_PER_METER
		_stick_knob.position = gestures.left.handle() * UNITS_PER_METER


# The Always Show Hands option: draws the hands while the controllers' half of poll() is in charge. Bare hands
# keep their tracked fingers; a held controller gets a fist closed around it.
func _show_passive_hands(delta: float) -> void:
	for i in 2:
		var v := hand_visuals[i]
		if not always_show_hands:
			v.visible = false
			continue
		var joints := _read_hand(i)
		if joints.is_empty() and (simulated or _controller_tracked(i)):
			var grip := (left_hand if i == 0 else right_grip).transform.orthonormalized()
			grip.origin /= UNITS_PER_METER
			joints = grip * _holding_joints[i]
			for j in joints.size():
				_hand_radii[i][j] = HandPoseSim.radius(j)
		var hand := _shown_hands[i]
		hand.update(joints, head.position / UNITS_PER_METER, -1.0, delta)
		v.visible = hand.lost_time < HandGestures.TRACKING_GRACE
		if v.visible:
			v.update_pose(hand, _hand_radii[i], UNITS_PER_METER, HAND_GLOW, 0.0, delta)


# World-space [origin, direction] for a push or grab: along the arm, pulled towards where the player looks.
func _hand_ray(hand: HandGestures.Hand, head_xf: Transform3D) -> Array:
	var dir := HandGestures.arm_direction(hand, head_xf) * 0.55 - head_xf.basis.z * 0.45
	return [origin.global_transform * (hand.palm * UNITS_PER_METER), (origin.global_basis * dir).normalized()]


# Bends a hand-aimed direction onto the monster nearest the aim line, if one is close to it and in clear view.
func _assist_aim(from: Vector3, dir: Vector3) -> Vector3:
	var best := dir
	var best_angle := AIM_ASSIST_ANGLE
	for m in game.monsters:
		if m.dead or m.health <= 0.0:
			continue
		var to: Vector3 = m.position - from
		if to.length_squared() > AIM_ASSIST_RANGE * AIM_ASSIST_RANGE:
			continue
		var angle := dir.angle_to(to)
		if angle < best_angle and game.collision.has_clear_attack_path(from, m.position):
			best_angle = angle
			best = to.normalized()
	return best


# --xr-simulate-hands=<left>,<right>: with --xr-simulate, shows hands holding fixed gestures (screenshot checks).
# Each is <finger pose>[@<facing>], see HandPoseSim; e.g. horns@push,fist@side
func _simulate_hands() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--xr-simulate-hands="):
			continue
		var specs := arg.get_slice("=", 1).split(",")
		for i in mini(2, specs.size()):
			var pose := specs[i].get_slice("@", 0)
			if not HandPoseSim.FINGER_CURLS.has(pose):
				push_error("Unknown simulated hand pose: " + specs[i])
				continue
			var facing := specs[i].get_slice("@", 1) if "@" in specs[i] else ("side" if pose == "fist" else "flat")
			var tracker := HandPoseSim.make_tracker(i == 1)
			var at := Vector3(-0.19 if i == 0 else 0.19, 1.42, -0.42)
			HandPoseSim.apply(tracker, HandPoseSim.joints(i == 1, HandPoseSim.wrist(i == 1, at, facing), pose))
			XRServer.add_tracker(tracker)
			_sim_trackers.append(tracker)

# ---------------------------------------------------------------- Body / head sync

static func _yaw_of(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)


func _rotate_origin_about_head(angle: float) -> void:
	if absf(angle) < 1e-6:
		return
	var pivot := head.global_position
	var t := origin.global_transform
	t.origin -= pivot
	t = t.rotated(Vector3.UP, angle)
	t.origin += pivot
	origin.global_transform = t


# The game sets camera yaw directly on level load, respawn and save restore; turn the play space to match.
func _apply_external_yaw() -> void:
	var cam: Camera3D = game.camera
	if is_inf(_written_yaw) or absf(angle_difference(cam.rotation.y, _written_yaw)) > 1e-3:
		_rotate_origin_about_head(angle_difference(_yaw_of(head.global_basis), cam.rotation.y))
		_written_yaw = cam.rotation.y


# Before movement: physical (room-scale) head motion and smooth turning move the player body.
func begin_frame(delta: float, input: Dictionary) -> void:
	_apply_external_yaw()
	var local_head := head.position
	if _has_last_head:
		var d := local_head - _last_local_head
		d.y = 0.0
		var world_d := origin.global_basis * d
		game.camera.position += Vector3(world_d.x, 0.0, world_d.z)
	_last_local_head = local_head
	_has_last_head = true
	var turn: float = input.get("turn", 0.0)
	if absf(turn) > 0.0:
		_rotate_origin_about_head(-turn * TURN_SPEED * delta)
	_rotate_origin_about_head(-float(input.get("snap_turn", 0.0)))


# After movement: put the tracked head on the collision-resolved body and copy its orientation back.
func sync_body(delta: float, playing: bool) -> void:
	_apply_external_yaw()
	var cam: Camera3D = game.camera
	var head_offset := head.global_position - origin.global_position
	var o := origin.global_position
	o.x = cam.position.x - head_offset.x
	o.z = cam.position.z - head_offset.z
	o.y = cam.position.y - CollisionWorld.EYE_HEIGHT
	origin.global_position = o
	cam.basis = head.global_basis.orthonormalized()
	_written_yaw = cam.rotation.y
	_place_ui_panel(delta)
	if weapon_anchor.get_child_count() > 0 and has_input_focus:
		var can_swing := _can_swing(playing)
		_update_swing(delta, can_swing, can_swing and game.is_melee_weapon())
	else:
		_has_prev_tip = false
		_swing_gap = 0.0

# ---------------------------------------------------------------- UI panel and pointer

func _place_ui_panel(delta: float) -> void:
	_sync_ui_panel_visibility()
	var menu: bool = game.ui.is_menu_visible()
	var head_yaw := _yaw_of(head.global_basis)
	if is_inf(_panel_yaw):
		_panel_yaw = head_yaw
	var diff := angle_difference(_panel_yaw, head_yaw)
	if absf(diff) > UI_FOLLOW_ANGLE or menu != _panel_was_menu:
		_panel_following = true
	_panel_was_menu = menu
	if _panel_following:
		_panel_yaw += diff * minf(1.0, UI_FOLLOW_SPEED * delta)
		if absf(angle_difference(_panel_yaw, head_yaw)) < 0.02:
			_panel_following = false
	var fwd := Vector3(-sin(_panel_yaw), 0.0, -cos(_panel_yaw))
	var hp := head.global_position
	ui_panel.global_position = hp + fwd * UI_DISTANCE
	ui_panel.global_basis = Basis(Vector3.UP, _panel_yaw)
	_place_overlays(delta, head_yaw, hp)


# The full-screen UI panel is usually empty during play; hiding it skips its 1920x1080 viewport render and a
# large alpha-blended quad in both eyes.
func _sync_ui_panel_visibility() -> void:
	var shown: bool = game.ui.has_screen_content()
	if shown == ui_panel.visible:
		return
	ui_panel.visible = shown
	ui_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown else SubViewport.UPDATE_DISABLED


func _update_pointer(trigger_down: bool) -> void:
	var active: bool = game.ui.is_menu_visible()
	var hit = _pointer_hit() if active else null
	laser.visible = active
	if not active:
		_release_pointer()
		return
	var length := LASER_LENGTH
	if hit != null:
		length = hit[1]
		var pos: Vector2 = hit[0]
		var motion := InputEventMouseMotion.new()
		motion.position = pos
		motion.global_position = pos
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT if _pointer_pressed else 0
		ui_viewport.push_input(motion)
		if trigger_down != _pointer_pressed:
			_pointer_pressed = trigger_down
			var btn := InputEventMouseButton.new()
			btn.button_index = MOUSE_BUTTON_LEFT
			btn.pressed = trigger_down
			btn.position = pos
			btn.global_position = pos
			btn.button_mask = MOUSE_BUTTON_MASK_LEFT if trigger_down else 0
			ui_viewport.push_input(btn)
	elif not trigger_down:
		_release_pointer()
	laser.scale = Vector3(1.0, 1.0, length)
	laser.position = Vector3(0, 0, -length * 0.5)


func _release_pointer() -> void:
	if not _pointer_pressed:
		return
	_pointer_pressed = false
	var btn := InputEventMouseButton.new()
	btn.button_index = MOUSE_BUTTON_LEFT
	btn.pressed = false
	ui_viewport.push_input(btn)


# Returns [pixel position in the UI viewport, ray distance] or null.
func _pointer_hit():
	var inv := ui_panel.global_transform.affine_inverse()
	var p0 := inv * right_aim.global_position
	var d := inv.basis * (-right_aim.global_basis.z)
	if absf(d.z) < 1e-6:
		return null
	var t := -p0.z / d.z
	if t <= 0.0:
		return null
	var local := p0 + d * t
	var size: Vector2 = (ui_panel.mesh as QuadMesh).size
	var uv := Vector2(local.x / size.x + 0.5, 0.5 - local.y / size.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return null
	var world_dist := (ui_panel.global_transform * local).distance_to(right_aim.global_position)
	return [uv * Vector2(UI_SIZE), world_dist]
