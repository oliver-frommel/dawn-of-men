extends Node3D

const SKIN_SHADER: Shader = preload("res://assets/hominin_skin.gdshader")
const FUR_SHADER: Shader = preload("res://assets/hominin_fur.gdshader")

var species_stage := 0
var body_variant := 0
var is_robust := false
var wears_wrap := false
var clan_color := Color.WHITE

var figure: Node3D
var upper_body: Node3D
var head: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_forearm: Node3D
var right_forearm: Node3D
var left_shin: Node3D
var right_shin: Node3D
var left_ankle: Node3D
var right_ankle: Node3D

var gait_weight := 0.0
var pose_initialized := false
var last_heading := Vector2.ZERO
var model_opacity := 1.0

var textured_materials: Array[ShaderMaterial] = []
var detail_materials: Array[StandardMaterial3D] = []
var _mesh_batches: Dictionary = {}
var _skin_mat: ShaderMaterial
var _detail_mat: StandardMaterial3D

var _hip_y := 0.68
var _head_pivot := Vector3(0.0, 1.24, 0.02)
var _shin_length := 0.30
var _thigh_length := 0.34

const STANCE_FRACTION := 0.60
const FOOT_SOLE_Y := 0.042
const FOOT_CENTER := 0.055
const FOOT_HALF_SEGMENT := 0.068


func configure(stage: int, variant: int, robust: bool, wrap: bool, group_color: Color) -> void:
	species_stage = stage
	body_variant = variant
	is_robust = robust
	wears_wrap = wrap
	clan_color = group_color


func _ready() -> void:
	_build_body()


func set_opacity(opacity: float) -> void:
	if opacity == model_opacity:
		return
	model_opacity = opacity
	visible = opacity > 0.0
	if not visible:
		return
	for material in textured_materials:
		material.set_shader_parameter("model_opacity", opacity)
	var transparency := BaseMaterial3D.TRANSPARENCY_DISABLED if opacity >= 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	for material in detail_materials:
		if material.transparency != transparency:
			material.transparency = transparency
		var tint := material.albedo_color
		tint.a = opacity
		material.albedo_color = tint


func set_pose(walking: bool, phase: float, heading: Vector2, delta: float) -> void:
	if not is_instance_valid(figure) or not is_instance_valid(upper_body):
		return
	if pose_initialized and not walking and gait_weight <= 0.0005 and heading.distance_squared_to(last_heading) < 0.0001:
		return
	last_heading = heading

	var ape_like := species_stage == 0 or is_robust
	# Realistic evolutionary stature: A. afarensis <= 1.40m (Lucy ~1.15-1.20m), Paranthropus stocky ~1.30-1.44m, Homo ~1.65-1.80m.
	var width_scale := 1.06 if is_robust else (0.98 if species_stage == 0 else 1.00)
	var height_scale := 0.93 if is_robust else (0.90 if species_stage == 0 else 1.02)
	var depth_scale := 1.05 if is_robust else (0.98 if species_stage == 0 else 1.00)
	var female := body_variant % 3 == 1
	if female:
		var dimorphism := 0.88 if ape_like else 0.94
		width_scale *= dimorphism
		height_scale *= 0.88 if ape_like else 0.95
		depth_scale *= 0.90 if ape_like else 0.95
	elif body_variant % 3 == 2:
		width_scale *= 1.05
		height_scale *= 1.04
		depth_scale *= 1.04
	figure.scale = Vector3(width_scale, height_scale, depth_scale)

	if heading.length_squared() > 0.0001:
		var yaw_blend := 1.0 if delta <= 0.0 else (1.0 - exp(-14.0 * delta))
		figure.rotation.y = lerp_angle(figure.rotation.y, atan2(heading.x, heading.y), yaw_blend)

	var pose_blend := 1.0 if delta <= 0.0 else (1.0 - exp(-12.0 * delta))
	gait_weight = lerpf(gait_weight, float(walking), pose_blend)
	if not walking and gait_weight < 0.0005:
		gait_weight = 0.0
	pose_initialized = true

	var stoop := 1.0 if species_stage == 0 else (0.88 if is_robust else 0.0)
	var extra_lean := stoop * lerpf(0.07, 0.18, gait_weight)
	var cycle := fposmod(phase / TAU, 1.0)
	var weight_shift := -sin(TAU * (cycle - 0.05)) * gait_weight
	var sideways := Vector3.RIGHT.rotated(Vector3.UP, figure.rotation.y)
	var hip_sway := weight_shift * (0.036 if ape_like else 0.026)

	var thigh_length := -left_shin.position.y
	var shin_length := -left_ankle.position.y
	var knee_softness := 0.044 if ape_like else 0.016
	var standing_height := thigh_length + shin_length - left_leg.position.y + FOOT_SOLE_Y - knee_softness
	standing_height -= stoop * lerpf(0.012, 0.040, gait_weight)
	var rise := -cos(TAU * 2.0 * (cycle - 0.05)) * 0.014 * gait_weight
	figure.position = sideways * hip_sway * width_scale + Vector3.UP * (standing_height + rise) * height_scale

	_pose_leg(left_leg, left_shin, left_ankle, cycle, standing_height + rise, hip_sway, stoop)
	_pose_leg(right_leg, right_shin, right_ankle, fposmod(cycle + 0.5, 1.0), standing_height + rise, hip_sway, stoop)

	# Natural ape/hominin arm carriage: bowed slightly outward at upper arm, curved inward at forearm.
	var arm_swing := cos(TAU * (cycle - 0.09)) * (0.28 + float(body_variant) * 0.02) * gait_weight
	var forward_lean := 0.14 if is_robust else (0.11 if species_stage == 0 else 0.02)
	var torso_pitch := forward_lean + extra_lean + gait_weight * (0.042 + rise * 0.75)
	var arm_rest_x := -torso_pitch * 0.68 + (0.05 if ape_like else 0.02)
	var arm_abduct := 0.075 if is_robust else (0.065 if species_stage == 0 else 0.035)
	var elbow_rest := -0.34 if ape_like else -0.17

	left_arm.rotation.x = lerpf(left_arm.rotation.x, arm_rest_x + arm_swing, pose_blend)
	right_arm.rotation.x = lerpf(right_arm.rotation.x, arm_rest_x - arm_swing, pose_blend)
	left_arm.rotation.z = -arm_abduct
	right_arm.rotation.z = arm_abduct

	left_forearm.rotation.x = elbow_rest - maxf(0.0, -left_arm.rotation.x) * 0.55
	right_forearm.rotation.x = elbow_rest - maxf(0.0, -right_arm.rotation.x) * 0.55
	left_forearm.rotation.z = arm_abduct * 1.15
	right_forearm.rotation.z = -arm_abduct * 1.15

	upper_body.rotation.x = torso_pitch
	upper_body.rotation.y = -arm_swing * 0.34
	upper_body.rotation.z = weight_shift * (0.050 if ape_like else 0.034)
	var torso_pivot := Vector3(0.0, _hip_y, 0.0)
	upper_body.position = torso_pivot - upper_body.basis * torso_pivot

	# Counter-pitch head to keep gaze level forward under the brow ridge (never sniffing the sky!).
	var head_level := -torso_pitch * (0.58 if ape_like else 0.75) + (0.04 if ape_like else 0.0)
	head.rotation.x = head_level
	head.position = _head_pivot - head.basis * _head_pivot


func _pose_leg(hip: Node3D, knee: Node3D, ankle: Node3D, cycle: float, height: float, sway: float, stoop: float) -> void:
	var half_stride := (0.215 + float(body_variant) * 0.008) * gait_weight * (1.0 - stoop * 0.16)
	var forward: float
	var lift := 0.0
	var pitch: float
	if cycle < STANCE_FRACTION:
		var stance := cycle / STANCE_FRACTION
		forward = lerpf(half_stride, -half_stride, stance)
		pitch = -0.22 * (1.0 - smoothstep(0.0, 0.22, stance)) + 0.38 * smoothstep(0.72, 1.0, stance)
	else:
		var swing := (cycle - STANCE_FRACTION) / (1.0 - STANCE_FRACTION)
		forward = lerpf(-half_stride, half_stride, smoothstep(0.0, 1.0, swing))
		lift = sin(PI * swing) * 0.115 * gait_weight
		pitch = lerpf(0.38, -0.22, smoothstep(0.0, 0.83, swing))
	pitch *= gait_weight

	var sole_clearance := FOOT_SOLE_Y + sin(pitch) * FOOT_CENTER + absf(sin(pitch)) * FOOT_HALF_SEGMENT
	var target := Vector3(-sway, sole_clearance + lift - height - hip.position.y, forward)

	var thigh := -knee.position.y
	var shin := -ankle.position.y
	var reach := clampf(target.length(), absf(thigh - shin) + 0.001, thigh + shin - 0.001)
	var roll := atan2(target.x, -target.y)
	var aim := atan2(target.z, Vector2(target.x, target.y).length())
	var hip_bend := acos(clampf((thigh * thigh + reach * reach - shin * shin) / (2.0 * thigh * reach), -1.0, 1.0))
	var knee_bend := PI - acos(clampf((thigh * thigh + shin * shin - reach * reach) / (2.0 * thigh * shin), -1.0, 1.0))
	hip.basis = Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, -aim - hip_bend)
	knee.rotation.x = knee_bend
	ankle.basis = (hip.basis * knee.basis).transposed() * Basis(Vector3.RIGHT, pitch)


func _build_body() -> void:
	figure = Node3D.new()
	figure.name = "AnatomicalFigure"
	add_child(figure)
	upper_body = Node3D.new()
	upper_body.name = "GaitSynchronizedTorso"
	figure.add_child(upper_body)

	var ape_like := species_stage == 0 or is_robust
	var female := body_variant % 3 == 1

	var pigments := [Color("#533524"), Color("#64402c"), Color("#734a34")]
	var base_tone: Color = pigments[body_variant % pigments.size()]
	if species_stage == 0:
		base_tone = [Color("#3b281f"), Color("#452f24"), Color("#4d3427")][body_variant % 3]
	elif is_robust:
		base_tone = [Color("#2b201b"), Color("#34251e"), Color("#3b2a22")][body_variant % 3]

	_skin_mat = ShaderMaterial.new()
	_skin_mat.shader = SKIN_SHADER
	_skin_mat.set_shader_parameter("skin_tone", base_tone)
	textured_materials.assign([_skin_mat])

	var skin := {"mat": _skin_mat, "color": Color.WHITE}
	var face_skin := {"mat": _skin_mat, "color": Color(1.06, 1.03, 1.00)}
	var shadow_skin := {"mat": _skin_mat, "color": Color(0.72, 0.69, 0.66)}

	var body_surface: Dictionary = skin
	var coat_dark: Dictionary = shadow_skin
	var coat_light: Dictionary = face_skin
	if ape_like:
		var fur := ShaderMaterial.new()
		fur.shader = FUR_SHADER
		var fur_tones: Array[Color]
		if is_robust:
			fur_tones = [Color("#352822"), Color("#3e2f27"), Color("#2f2420")]
		else:
			fur_tones = [Color("#5b3d2a"), Color("#684631"), Color("#513626")]
		fur.set_shader_parameter("fur_tone", fur_tones[body_variant % fur_tones.size()])
		textured_materials.append(fur)
		body_surface = {"mat": fur, "color": Color.WHITE}
		coat_dark = {"mat": fur, "color": Color(0.84, 0.82, 0.80)}
		coat_light = {"mat": fur, "color": Color(1.12, 1.09, 1.06) if (is_robust and body_variant % 3 == 2) else Color(1.05, 1.03, 1.01)}

	_detail_mat = StandardMaterial3D.new()
	_detail_mat.albedo_color = Color.WHITE
	_detail_mat.roughness = 0.94
	_detail_mat.vertex_color_use_as_albedo = true
	detail_materials.assign([_detail_mat])

	var hair_col := Color("#1e1510").lightened(float(body_variant) * 0.03)
	var hair := {"mat": _detail_mat, "color": hair_col}
	var eye := {"mat": _detail_mat, "color": Color("#110e0c")}
	var hide_base := clan_color.lerp(Color("#6b4c32"), 0.55).darkened(0.18)
	var cloth := {"mat": _detail_mat, "color": hide_base}
	var cloth_edge := {"mat": _detail_mat, "color": hide_base.darkened(0.28)}

	# Anatomical proportions by evolutionary stage.
	if species_stage == 0:
		_thigh_length = 0.34
		_shin_length = 0.30
		_hip_y = 0.67
	elif is_robust:
		_thigh_length = 0.35
		_shin_length = 0.30
		_hip_y = 0.68
	else:
		_thigh_length = 0.42
		_shin_length = 0.37
		_hip_y = 0.80

	var torso_h := 0.54 if species_stage == 0 else (0.57 if is_robust else 0.55)
	var shoulder_y := _hip_y + torso_h * (0.81 if ape_like else 0.87)
	var neck_base_y := _hip_y + torso_h
	var neck_h := 0.068 if is_robust else (0.074 if species_stage == 0 else 0.072)
	var head_base_y := neck_base_y + neck_h

	var shoulder_w := 0.215 if species_stage == 0 else (0.242 if is_robust else 0.212)
	var hip_w := 0.154 if species_stage == 0 else (0.168 if is_robust else 0.148)
	if female:
		shoulder_w *= 0.89
		hip_w *= 1.05
	else:
		shoulder_w *= 1.03

	# 1. CONTINUOUS SCULPTED TORSO (Pelvis -> Belly/Ribcage -> Chest -> Sloping Shoulders/Trapezius -> Neck).
	_build_torso(
		_hip_y, torso_h, neck_h, shoulder_w, hip_w,
		ape_like, female, body_surface, coat_dark, coat_light, skin
	)

	# 2. LEGS (Muscular thighs seamlessly emerging from hips + rounded knees + calves + sculpted feet).
	var leg_spread := hip_w * 0.58
	var thigh_r := (0.084 if is_robust else (0.077 if species_stage == 0 else 0.074)) * (0.95 if female else 1.02)
	var knee_r := thigh_r * 0.65
	var calf_r := thigh_r * 0.66
	var ankle_r := 0.034 if is_robust else 0.031

	left_leg = _make_pivot(figure, Vector3(-leg_spread, _hip_y, 0.0), "LeftLeg")
	right_leg = _make_pivot(figure, Vector3(leg_spread, _hip_y, 0.0), "RightLeg")
	left_shin = _make_pivot(left_leg, Vector3(0.0, -_thigh_length, 0.0), "LeftShin")
	right_shin = _make_pivot(right_leg, Vector3(0.0, -_thigh_length, 0.0), "RightShin")

	for side in [-1.0, 1.0]:
		var leg_node: Node3D = left_leg if side < 0.0 else right_leg
		var shin_node: Node3D = left_shin if side < 0.0 else right_shin
		_build_leg(leg_node, shin_node, side, thigh_r, knee_r, calf_r, ankle_r, ape_like, body_surface, coat_dark)

	left_ankle = _build_foot(left_shin, -1.0, ape_like, skin)
	right_ankle = _build_foot(right_shin, 1.0, ape_like, skin)

	# 3. ARMS (Tucked seamlessly INSIDE sloping shoulder yoke — NO ball shoulder, smooth curved silhouette).
	var arm_length := 0.66 if species_stage == 0 else (0.70 if is_robust else 0.57)
	var upper_arm_len := arm_length * 0.49
	var forearm_len := arm_length * 0.51
	var arm_mass := (1.14 if is_robust else (1.05 if species_stage == 0 else 0.94)) * (0.90 if female else 1.03)

	var arm_pivot_x := shoulder_w * 0.72
	var arm_pivot_z := 0.016 if ape_like else 0.002
	left_arm = _make_pivot(upper_body, Vector3(-arm_pivot_x, shoulder_y, arm_pivot_z), "LeftArm")
	right_arm = _make_pivot(upper_body, Vector3(arm_pivot_x, shoulder_y, arm_pivot_z), "RightArm")

	var elbow_flare := 0.044 if ape_like else 0.026
	var left_elbow_pos := Vector3(-elbow_flare, -upper_arm_len, 0.018)
	var right_elbow_pos := Vector3(elbow_flare, -upper_arm_len, 0.018)
	left_forearm = _make_pivot(left_arm, left_elbow_pos, "LeftForearm")
	right_forearm = _make_pivot(right_arm, right_elbow_pos, "RightForearm")

	_build_arm(left_arm, left_forearm, left_elbow_pos, forearm_len, -1.0, arm_mass, ape_like, body_surface, coat_dark, skin)
	_build_arm(right_arm, right_forearm, right_elbow_pos, forearm_len, 1.0, arm_mass, ape_like, body_surface, coat_dark, skin)

	# 4. HEAD (Compact wide primate/hominin cranium, integrated brow ridge, prognathic muzzle/jaw).
	var head_z := 0.056 if is_robust else (0.048 if species_stage == 0 else 0.008)
	_head_pivot = Vector3(0.0, head_base_y - 0.015, head_z - 0.015)
	head = _make_pivot(upper_body, Vector3.ZERO, "Head")
	_build_head(head, head_base_y, head_z, ape_like, female, body_surface, skin, face_skin, shadow_skin, hair, eye)

	# 5. OPTIONAL DRAPED HIDE WRAP (with generous clearance so glutes/thighs never clip).
	if wears_wrap:
		_build_hide_wrap(upper_body, _hip_y, hip_w, cloth, cloth_edge)

	_flush_batches()


func _build_torso(
	hip_y: float, torso_h: float, neck_h: float, shoulder_w: float, hip_w: float,
	ape_like: bool, female: bool,
	body_surface: Dictionary, coat_dark: Dictionary, coat_light: Dictionary, skin: Dictionary
) -> void:
	var belly_rx := hip_w * (1.06 if ape_like else 0.90)
	var belly_front := 0.132 if is_robust else (0.122 if species_stage == 0 else 0.094)
	var belly_back := 0.104 if ape_like else 0.092
	var chest_rx := shoulder_w * (0.88 if ape_like else 0.89)
	var chest_front := 0.138 if is_robust else (0.126 if species_stage == 0 else 0.114)
	var chest_back := 0.130 if is_robust else (0.120 if species_stage == 0 else 0.105)
	var neck_rx := 0.084 if is_robust else (0.072 if species_stage == 0 else 0.064)
	var neck_rz := 0.078 if is_robust else (0.068 if species_stage == 0 else 0.062)
	if female:
		neck_rx *= 0.89
		neck_rz *= 0.90
		belly_front *= 0.94

	var hunch := 0.044 if is_robust else (0.036 if species_stage == 0 else 0.006)
	var base_c: Color = body_surface["color"]
	var dark_c: Color = coat_dark["color"]
	var light_c: Color = coat_light["color"]
	var mid_c := base_c.lerp(dark_c, 0.30)

	var rings: Array[Dictionary]
	if ape_like:
		rings = [
			# Compact pelvic floor with subtle natural gluteal fullness (tucked so forward stoop never pokes behind legs)
			{"y": hip_y - 0.054, "z": 0.014, "rx": hip_w * 0.58, "rz_f": 0.064, "rz_b": 0.056, "shape": "pelvis", "col": dark_c},
			{"y": hip_y - 0.012, "z": 0.008, "rx": hip_w * 0.98, "rz_f": 0.096, "rz_b": 0.090, "shape": "glute", "col": mid_c},
			{"y": hip_y + 0.045, "z": 0.008, "rx": hip_w * 1.03, "rz_f": 0.108, "rz_b": 0.098, "shape": "glute", "col": base_c},
			# Funnel-shaped ape abdomen & deep ribcage
			{"y": hip_y + torso_h * 0.24, "z": 0.012, "rx": belly_rx, "rz_f": belly_front, "rz_b": belly_back, "shape": "belly", "col": base_c},
			{"y": hip_y + torso_h * 0.44, "z": 0.016, "rx": lerpf(belly_rx, chest_rx, 0.56), "rz_f": lerpf(belly_front, chest_front, 0.62), "rz_b": lerpf(belly_back, chest_back, 0.58), "shape": "ribcage", "col": base_c},
			{"y": hip_y + torso_h * 0.64, "z": hunch * 0.45, "rx": chest_rx, "rz_f": chest_front, "rz_b": chest_back, "shape": "chest", "col": base_c},
			# Broad sloping ape shoulder girdle wrapping cleanly over the upper arm socket
			{"y": hip_y + torso_h * 0.80, "z": hunch * 0.68, "rx": shoulder_w * 1.00, "rz_f": chest_front * 0.94, "rz_b": chest_back * 1.02, "shape": "shoulder", "col": light_c},
			{"y": hip_y + torso_h * 0.90, "z": hunch * 0.80, "rx": shoulder_w * 0.86, "rz_f": chest_front * 0.80, "rz_b": chest_back * 0.94, "shape": "trap", "col": light_c},
			# Powerful triangular trapezius sloping seamlessly into thick neck
			{"y": hip_y + torso_h * 1.00, "z": hunch * 0.95, "rx": lerpf(shoulder_w * 0.58, neck_rx * 1.28, 0.50), "rz_f": neck_rz * 1.14, "rz_b": neck_rz * 1.38, "shape": "trap", "col": base_c},
			{"y": hip_y + torso_h + neck_h * 0.55, "z": hunch * 1.14, "rx": neck_rx * 1.08, "rz_f": neck_rz * 1.00, "rz_b": neck_rz * 1.16, "shape": "neck", "col": base_c},
			{"y": hip_y + torso_h + neck_h * 1.12, "z": hunch * 1.24, "rx": neck_rx * 0.98, "rz_f": neck_rz * 0.92, "rz_b": neck_rz * 1.06, "shape": "neck", "col": base_c},
		]
	else:
		# Athletic Homo torso: leaner waist, broad squared-off human shoulders, crisp clavicle/trapezius, proportional neck.
		rings = [
			{"y": hip_y - 0.056, "z": 0.008, "rx": hip_w * 0.59, "rz_f": 0.066, "rz_b": 0.068, "shape": "pelvis", "col": dark_c},
			{"y": hip_y - 0.014, "z": 0.002, "rx": hip_w * 0.99, "rz_f": 0.095, "rz_b": 0.103, "shape": "glute", "col": mid_c},
			{"y": hip_y + 0.045, "z": 0.005, "rx": hip_w * 1.02, "rz_f": 0.102, "rz_b": 0.104, "shape": "glute", "col": base_c},
			{"y": hip_y + torso_h * 0.26, "z": 0.004, "rx": belly_rx, "rz_f": belly_front, "rz_b": belly_back, "shape": "belly", "col": base_c},
			{"y": hip_y + torso_h * 0.48, "z": 0.006, "rx": lerpf(belly_rx, chest_rx, 0.64), "rz_f": lerpf(belly_front, chest_front, 0.68), "rz_b": lerpf(belly_back, chest_back, 0.64), "shape": "ribcage", "col": base_c},
			{"y": hip_y + torso_h * 0.70, "z": 0.004, "rx": chest_rx * 1.02, "rz_f": chest_front, "rz_b": chest_back, "shape": "chest", "col": base_c},
			# Broader, higher human shoulders with clean clavicle shelf (no bowling-pin cone!)
			{"y": hip_y + torso_h * 0.87, "z": 0.002, "rx": shoulder_w * 1.02, "rz_f": chest_front * 0.88, "rz_b": chest_back * 0.94, "shape": "shoulder", "col": light_c},
			{"y": hip_y + torso_h * 0.95, "z": 0.002, "rx": shoulder_w * 0.78, "rz_f": chest_front * 0.70, "rz_b": chest_back * 0.78, "shape": "trap", "col": light_c},
			{"y": hip_y + torso_h * 1.01, "z": 0.004, "rx": neck_rx * 1.18, "rz_f": neck_rz * 1.04, "rz_b": neck_rz * 1.08, "shape": "neck", "col": base_c},
			{"y": hip_y + torso_h + neck_h * 0.55, "z": 0.006, "rx": neck_rx * 1.02, "rz_f": neck_rz * 0.96, "rz_b": neck_rz * 1.00, "shape": "neck", "col": base_c},
			{"y": hip_y + torso_h + neck_h * 1.12, "z": 0.008, "rx": neck_rx * 0.98, "rz_f": neck_rz * 0.92, "rz_b": neck_rz * 0.98, "shape": "neck", "col": base_c},
		]

	_add_sculpted_torso_loft(upper_body, rings, body_surface["mat"], 12, ape_like, female)

	# Soft, natural female chest contour blended smoothly into the torso.
	if female:
		var b_y := hip_y + torso_h * 0.59
		var b_x := chest_rx * 0.39
		var b_z := hunch * 0.40 + chest_front * 0.66
		var b_w := 0.056 if ape_like else 0.060
		var b_h := 0.054 if ape_like else 0.058
		var b_d := 0.032 if ape_like else 0.040
		for side in [-1.0, 1.0]:
			_add_ellipsoid(
				upper_body, "ChestContour",
				Vector3(side * b_x, b_y, b_z),
				Vector3(b_w, b_h, b_d),
				body_surface
			)


func _build_leg(
	leg_node: Node3D, shin_node: Node3D, side: float,
	thigh_r: float, knee_r: float, calf_r: float, ankle_r: float,
	ape_like: bool, body_surface: Dictionary, coat_dark: Dictionary
) -> void:
	var tl := _thigh_length
	var inward := -side * (0.010 if ape_like else 0.016)
	var base_c: Color = body_surface["color"]
	var dark_c: Color = coat_dark["color"]

	# Thigh starts cleanly inside the hip socket (low enough that hip flexion never pokes it out the back).
	var thigh_rings: Array[Dictionary] = [
		{"c": Vector3(-side * 0.010, 0.026, 0.004), "rx": thigh_r * 0.94, "rz_f": thigh_r * 0.96, "rz_b": thigh_r * 0.88, "col": base_c},
		{"c": Vector3(side * 0.002, -0.012, 0.004), "rx": thigh_r * 1.00, "rz_f": thigh_r * 1.04, "rz_b": thigh_r * 0.96, "col": base_c},
		{"c": Vector3(inward * 0.25, -tl * 0.24, 0.006), "rx": thigh_r * 0.96, "rz_f": thigh_r * 1.04, "rz_b": thigh_r * 1.02, "col": base_c},
		{"c": Vector3(inward * 0.65, -tl * 0.58, 0.008), "rx": thigh_r * 0.84, "rz_f": thigh_r * 0.92, "rz_b": thigh_r * 0.86, "col": base_c},
		{"c": Vector3(inward * 0.90, -tl * 0.84, 0.004), "rx": lerpf(thigh_r * 0.78, knee_r, 0.62), "rz_f": lerpf(thigh_r * 0.84, knee_r * 1.05, 0.62), "rz_b": lerpf(thigh_r * 0.80, knee_r * 0.98, 0.62), "col": base_c},
		{"c": Vector3(0.0, -tl, 0.002), "rx": knee_r, "rz_f": knee_r * 1.06, "rz_b": knee_r * 0.98, "col": base_c},
	]
	_add_tube_loft(leg_node, thigh_rings, body_surface, 8, true, true, false, true)

	# Shin + gastrocnemius calf: overlaps smoothly at knee with matching radius + rounded dome cap.
	var sl := _shin_length
	var shin_rings: Array[Dictionary] = [
		{"c": Vector3(0.0, 0.016, 0.004), "rx": knee_r * 0.98, "rz_f": knee_r * 1.04, "rz_b": knee_r * 0.96, "col": base_c},
		{"c": Vector3(0.0, -sl * 0.16, -0.004), "rx": calf_r * 0.98, "rz_f": calf_r * 0.94, "rz_b": calf_r * 1.14, "col": base_c},
		{"c": Vector3(0.0, -sl * 0.38, -0.011), "rx": calf_r * 1.02, "rz_f": calf_r * 0.88, "rz_b": calf_r * 1.22, "col": base_c},
		{"c": Vector3(0.0, -sl * 0.70, -0.006), "rx": lerpf(calf_r, ankle_r, 0.62), "rz_f": lerpf(calf_r, ankle_r, 0.58), "rz_b": lerpf(calf_r * 1.04, ankle_r * 1.16, 0.62), "col": base_c},
		{"c": Vector3(0.0, -sl - 0.012, -0.002), "rx": ankle_r, "rz_f": ankle_r * 1.08, "rz_b": ankle_r * 1.15, "col": dark_c},
	]
	_add_tube_loft(shin_node, shin_rings, body_surface, 8, true, true, true, false)


func _build_foot(parent: Node3D, side: float, ape_like: bool, skin: Dictionary) -> Node3D:
	var ankle := _make_pivot(parent, Vector3(0.0, -_shin_length, 0.0), "Ankle")
	var foot_w := 0.048 if ape_like else 0.043
	var foot_len := 0.148 if ape_like else 0.142
	var sole := -FOOT_SOLE_Y
	var sections: Array[Dictionary] = [
		{"z": -0.048, "y_bot": sole + 0.009, "y_top": 0.016, "rx": foot_w * 0.66, "cx": 0.0},
		{"z": -0.020, "y_bot": sole, "y_top": 0.032, "rx": foot_w * 0.82, "cx": 0.0},
		{"z": 0.024, "y_bot": sole + (0.002 if ape_like else 0.005), "y_top": 0.028, "rx": foot_w * 0.84, "cx": -side * 0.002},
		{"z": 0.078, "y_bot": sole, "y_top": 0.008, "rx": foot_w * 1.04, "cx": -side * 0.004},
		{"z": foot_len - 0.024, "y_bot": sole, "y_top": -0.005, "rx": foot_w * 0.96, "cx": -side * 0.005},
		{"z": foot_len, "y_bot": sole + 0.008, "y_top": -0.014, "rx": foot_w * 0.54, "cx": -side * 0.006},
	]
	_add_horizontal_loft(ankle, sections, skin, 6)
	return ankle


func _build_arm(
	arm_node: Node3D, forearm_node: Node3D, elbow_pos: Vector3, forearm_len: float,
	side: float, arm_mass: float, ape_like: bool,
	body_surface: Dictionary, coat_dark: Dictionary, skin: Dictionary
) -> void:
	var deltoid_r := 0.068 * arm_mass
	var bicep_r := 0.056 * arm_mass
	var elbow_r := 0.045 * arm_mass
	var forearm_r := (0.049 if ape_like else 0.044) * arm_mass
	var wrist_r := 0.029 * arm_mass

	var base_c: Color = body_surface["color"]
	var dark_c: Color = coat_dark["color"]

	# Upper arm starts tucked INSIDE the sloping shoulder contour (y=+0.018, inward x=-side*0.032)
	# and sweeps smoothly outward into a tapered deltoid -> muscular bicep -> smooth elbow.
	var upper_rings: Array[Dictionary] = [
		{"c": Vector3(-side * 0.034, 0.018, -0.004), "rx": deltoid_r * 0.72, "rz_f": deltoid_r * 0.86, "rz_b": deltoid_r * 0.92, "col": base_c},
		{"c": Vector3(side * 0.006, -0.024, 0.0), "rx": deltoid_r * 0.98, "rz_f": deltoid_r * 1.02, "rz_b": deltoid_r * 1.04, "col": base_c},
		{"c": elbow_pos * 0.28 + Vector3(side * 0.014, 0.0, 0.003), "rx": deltoid_r * 0.92, "rz_f": deltoid_r * 0.96, "rz_b": deltoid_r * 0.98, "col": base_c},
		{"c": elbow_pos * 0.58 + Vector3(side * 0.010, 0.0, 0.005), "rx": bicep_r * 0.94, "rz_f": bicep_r * 1.12, "rz_b": bicep_r * 1.06, "col": base_c},
		{"c": elbow_pos * 0.84 + Vector3(side * 0.003, 0.0, 0.002), "rx": lerpf(bicep_r, elbow_r, 0.65), "rz_f": lerpf(bicep_r * 1.04, elbow_r * 1.04, 0.65), "rz_b": lerpf(bicep_r, elbow_r * 1.06, 0.65), "col": base_c},
		{"c": elbow_pos, "rx": elbow_r, "rz_f": elbow_r * 1.04, "rz_b": elbow_r * 1.06, "col": base_c},
	]
	_add_tube_loft(arm_node, upper_rings, body_surface, 8, true, true, false, true)

	# Forearm starts at exact matching elbow radius with smooth rounded dome overlap so bend has ZERO seam!
	var wrist := Vector3(-side * 0.030, -forearm_len, 0.026)
	var fore_rings: Array[Dictionary] = [
		{"c": Vector3(0.0, 0.012, -0.002), "rx": elbow_r * 0.98, "rz_f": elbow_r * 1.02, "rz_b": elbow_r * 1.04, "col": base_c},
		{"c": wrist * 0.22 + Vector3(side * 0.002, 0.0, 0.006), "rx": forearm_r * 0.98, "rz_f": forearm_r * 1.12, "rz_b": forearm_r * 1.02, "col": base_c},
		{"c": wrist * 0.54 + Vector3(0.0, 0.0, 0.005), "rx": forearm_r * 0.80, "rz_f": forearm_r * 0.92, "rz_b": forearm_r * 0.84, "col": base_c},
		{"c": wrist * 0.84, "rx": lerpf(forearm_r * 0.72, wrist_r, 0.72), "rz_f": lerpf(forearm_r * 0.82, wrist_r * 1.10, 0.72), "rz_b": lerpf(forearm_r * 0.76, wrist_r * 1.04, 0.72), "col": base_c},
		{"c": wrist, "rx": wrist_r * 0.84, "rz_f": wrist_r * 1.10, "rz_b": wrist_r * 1.02, "col": dark_c},
	]
	_add_tube_loft(forearm_node, fore_rings, body_surface, 8, true, true, true, false)

	_build_hand(forearm_node, wrist, side, ape_like, skin)


func _build_hand(parent: Node3D, wrist: Vector3, side: float, ape_like: bool, skin: Dictionary) -> void:
	# Continuous sculpted palm + naturally curled finger-cluster loft (saves ~700 tris vs 16 finger cylinders).
	var palm_len := 0.064 if ape_like else 0.054
	var finger_len := 0.058 if ape_like else 0.046
	var palm_mid := wrist + Vector3(-side * 0.006, -palm_len * 0.55, 0.011)
	var knuckle := wrist + Vector3(-side * 0.013, -palm_len, 0.017)
	var finger_mid := knuckle + Vector3(-side * 0.016, -finger_len * 0.52, 0.007)
	var finger_tip := finger_mid + Vector3(-side * 0.022, -finger_len * 0.48, 0.003)
	var hand_rings: Array[Dictionary] = [
		{"c": wrist + Vector3(0.0, 0.008, 0.0), "rx": 0.021, "rz_f": 0.028, "rz_b": 0.026},
		{"c": palm_mid, "rx": 0.020, "rz_f": 0.037, "rz_b": 0.033},
		{"c": knuckle, "rx": 0.017, "rz_f": 0.036, "rz_b": 0.031},
		{"c": finger_mid, "rx": 0.013, "rz_f": 0.032, "rz_b": 0.027},
		{"c": finger_tip, "rx": 0.009, "rz_f": 0.022, "rz_b": 0.018},
	]
	_add_tube_loft(parent, hand_rings, skin, 6, true, true, false, false)

	# Opposable thumb along anterior/medial (+Z, -side) palm edge.
	var thumb_start := palm_mid + Vector3(-side * 0.007, 0.004, 0.024)
	var thumb_mid := thumb_start + Vector3(-side * 0.013, -0.020, 0.018)
	var thumb_tip := thumb_mid + Vector3(-side * 0.013, -0.016, 0.005)
	_add_segment(parent, thumb_start, thumb_mid, 0.0095, 0.0078, skin)
	_add_segment(parent, thumb_mid, thumb_tip, 0.0078, 0.0058, skin)


func _build_head(
	parent: Node3D, base_y: float, head_z: float, ape_like: bool, female: bool,
	body_surface: Dictionary, skin: Dictionary, face_skin: Dictionary, shadow_skin: Dictionary,
	hair: Dictionary, eye: Dictionary
) -> void:
	# Compact Lucy-proportioned primate skull (~400-450cc low braincase on A. afarensis, larger on Homo).
	var skull_w := 0.086 if is_robust else (0.078 if species_stage == 0 else 0.084)
	var skull_h := 0.204 if is_robust else (0.192 if species_stage == 0 else 0.226)
	if female:
		skull_w *= 0.93
		skull_h *= 0.95

	var jaw_w := skull_w * (0.94 if is_robust else (0.86 if species_stage == 0 else 0.78))
	var muzzle_fwd := 0.046 if is_robust else (0.040 if species_stage == 0 else 0.011)
	var cranium_back := 0.098 if ape_like else 0.108
	var forehead_fwd := 0.072 if ape_like else 0.092

	# 1. Main Skull + Face Loft (compact braincase with natural brow and jaw).
	var skull_rings: Array[Dictionary] = [
		{"c": Vector3(0.0, base_y - 0.014, head_z + muzzle_fwd * 0.42), "rx": jaw_w * 0.66, "rz_f": 0.060 + muzzle_fwd * 0.48, "rz_b": 0.054},
		{"c": Vector3(0.0, base_y + skull_h * 0.18, head_z + muzzle_fwd * 0.54), "rx": jaw_w * 0.92, "rz_f": 0.072 + muzzle_fwd * 0.56, "rz_b": 0.072},
		{"c": Vector3(0.0, base_y + skull_h * 0.38, head_z + muzzle_fwd * 0.38), "rx": skull_w * (1.06 if is_robust else 0.99), "rz_f": 0.078 + muzzle_fwd * 0.42, "rz_b": cranium_back * 0.92},
		{"c": Vector3(0.0, base_y + skull_h * 0.60, head_z + 0.006), "rx": skull_w * 1.00, "rz_f": forehead_fwd + (0.014 if ape_like else 0.004), "rz_b": cranium_back},
		{"c": Vector3(0.0, base_y + skull_h * 0.80, head_z - 0.006), "rx": skull_w * (0.95 if ape_like else 0.99), "rz_f": forehead_fwd * (0.88 if ape_like else 0.96), "rz_b": cranium_back * 0.96},
		{"c": Vector3(0.0, base_y + skull_h * 0.94, head_z - 0.014), "rx": skull_w * (0.78 if ape_like else 0.84), "rz_f": forehead_fwd * 0.70, "rz_b": cranium_back * 0.82},
		{"c": Vector3(0.0, base_y + skull_h * 1.02, head_z - 0.018), "rx": skull_w * 0.44, "rz_f": 0.038, "rz_b": 0.046},
	]
	_add_tube_loft(parent, skull_rings, face_skin, 12, true, true, false, false)

	# 2. Cranial Fur Hood (apes) or Full Rounded Hair Cap (Homo).
	var scalp_spec := body_surface if ape_like else hair
	if ape_like:
		var hood_rings: Array[Dictionary] = [
			{"c": Vector3(0.0, base_y - 0.032, head_z - 0.028), "rx": skull_w * 0.94, "rz_f": 0.028, "rz_b": cranium_back * 0.86},
			{"c": Vector3(0.0, base_y + skull_h * 0.26, head_z - 0.020), "rx": skull_w * 1.06, "rz_f": 0.044, "rz_b": cranium_back * 0.98},
			{"c": Vector3(0.0, base_y + skull_h * 0.56, head_z - 0.012), "rx": skull_w * 1.08, "rz_f": 0.064, "rz_b": cranium_back * 1.08},
			{"c": Vector3(0.0, base_y + skull_h * 0.80, head_z - 0.010), "rx": skull_w * 1.02, "rz_f": forehead_fwd * 0.90, "rz_b": cranium_back * 1.04},
			{"c": Vector3(0.0, base_y + skull_h * 0.95, head_z - 0.016), "rx": skull_w * 0.82, "rz_f": forehead_fwd * 0.72, "rz_b": cranium_back * 0.86},
			{"c": Vector3(0.0, base_y + skull_h * 1.05, head_z - 0.020), "rx": skull_w * 0.46, "rz_f": 0.042, "rz_b": 0.050},
		]
		_add_tube_loft(parent, hood_rings, scalp_spec, 12, true, true, false, false)
		if is_robust:
			# Broad, low, smoothly integrated gorilla-like sagittal crest along cranial midline.
			var crest_rings: Array[Dictionary] = [
				{"c": Vector3(0.0, base_y + skull_h * 0.78, head_z - 0.020), "rx": 0.042, "rz_f": 0.050, "rz_b": 0.068},
				{"c": Vector3(0.0, base_y + skull_h * 0.98, head_z - 0.024), "rx": 0.030, "rz_f": 0.042, "rz_b": 0.060},
				{"c": Vector3(0.0, base_y + skull_h * 1.12, head_z - 0.028), "rx": 0.016, "rz_f": 0.030, "rz_b": 0.044},
			]
			_add_tube_loft(parent, crest_rings, scalp_spec, 6, true, true, false, false)
	else:
		var cap_rings: Array[Dictionary] = [
			{"c": Vector3(0.0, base_y + skull_h * 0.44, head_z - 0.032), "rx": skull_w * 0.98, "rz_f": 0.026, "rz_b": cranium_back * 0.94},
			{"c": Vector3(0.0, base_y + skull_h * 0.64, head_z - 0.018), "rx": skull_w * 1.05, "rz_f": 0.064, "rz_b": cranium_back * 1.06},
			{"c": Vector3(0.0, base_y + skull_h * 0.84, head_z - 0.010), "rx": skull_w * 1.04, "rz_f": forehead_fwd * 0.98, "rz_b": cranium_back * 1.04},
			{"c": Vector3(0.0, base_y + skull_h * 0.97, head_z - 0.014), "rx": skull_w * 0.88, "rz_f": forehead_fwd * 0.82, "rz_b": cranium_back * 0.86},
			{"c": Vector3(0.0, base_y + skull_h * 1.07, head_z - 0.018), "rx": skull_w * 0.48, "rz_f": 0.046, "rz_b": 0.052},
		]
		_add_tube_loft(parent, cap_rings, scalp_spec, 12, true, true, false, false)

	# 3. Facial Anatomy: Integrated Brow Ridge, Deep-Set Eyes, Cheekbones, Muzzle, Primate Nose, Ears.
	var brow_y := base_y + skull_h * 0.61
	var brow_z := head_z + forehead_fwd + (0.009 if ape_like else 0.002)
	var brow_h := 0.015 if is_robust else (0.012 if species_stage == 0 else 0.008)
	_add_ellipsoid(
		parent, "BrowRidge",
		Vector3(0.0, brow_y, brow_z),
		Vector3(skull_w * (0.86 if ape_like else 0.78), brow_h, brow_h * 1.15),
		skin if ape_like else face_skin
	)

	var eye_y := brow_y - brow_h * 1.25
	var eye_z := brow_z - (0.009 if ape_like else 0.005)
	var eye_x := skull_w * 0.39
	for side in [-1.0, 1.0]:
		_add_ellipsoid(parent, "EyeSocket", Vector3(side * eye_x, eye_y, eye_z), Vector3(0.018, 0.012, 0.010), shadow_skin)
		_add_ellipsoid(parent, "Eye", Vector3(side * eye_x, eye_y, eye_z + 0.007), Vector3(0.009, 0.008, 0.006), eye)
		if ape_like:
			_add_ellipsoid(
				parent, "Cheekbone",
				Vector3(side * skull_w * 0.76, base_y + skull_h * 0.38, head_z + 0.048),
				Vector3(0.024 if is_robust else 0.019, 0.022, 0.030),
				skin
			)
		_add_ellipsoid(
			parent, "Ear",
			Vector3(side * (skull_w * 0.98), base_y + skull_h * 0.48, head_z - 0.010),
			Vector3(0.013, 0.022, 0.016),
			skin
		)

	var muzzle_y := base_y + skull_h * 0.24
	var muzzle_z := head_z + 0.060 + muzzle_fwd * 0.66
	if ape_like:
		_add_ellipsoid(
			parent, "Muzzle",
			Vector3(0.0, muzzle_y, muzzle_z),
			Vector3(jaw_w * 0.64, 0.038, 0.040 if is_robust else 0.035),
			skin
		)
		_add_ellipsoid(
			parent, "ApeNose",
			Vector3(0.0, base_y + skull_h * 0.40, brow_z + 0.003),
			Vector3(0.021, 0.015, 0.014),
			shadow_skin
		)
	else:
		_add_ellipsoid(parent, "NoseBridge", Vector3(0.0, base_y + skull_h * 0.45, brow_z + 0.002), Vector3(0.012, 0.024, 0.015), face_skin)
		_add_ellipsoid(parent, "NoseTip", Vector3(0.0, base_y + skull_h * 0.37, brow_z + 0.012), Vector3(0.016, 0.012, 0.015), face_skin)

	var mouth_y := base_y + skull_h * 0.16
	var mouth_z := muzzle_z + (0.030 if ape_like else 0.017)
	_add_segment(parent, Vector3(-0.023, mouth_y, mouth_z), Vector3(0.023, mouth_y, mouth_z), 0.005, 0.005, shadow_skin)


func _build_hide_wrap(parent: Node3D, hip_y: float, hip_w: float, cloth: Dictionary, cloth_edge: Dictionary) -> void:
	# Contoured earth-toned hide wrap hugging the hips cleanly without clipping.
	var base_c: Color = cloth["color"]
	var edge_c: Color = cloth_edge["color"]
	var wrap_rings: Array[Dictionary] = [
		{"c": Vector3(0.0, hip_y - 0.17, -0.002), "rx": hip_w * 1.10, "rz_f": 0.112, "rz_b": 0.124, "col": edge_c},
		{"c": Vector3(0.0, hip_y - 0.06, -0.002), "rx": hip_w * 1.12, "rz_f": 0.116, "rz_b": 0.130, "col": base_c},
		{"c": Vector3(0.0, hip_y + 0.04, 0.002), "rx": hip_w * 1.10, "rz_f": 0.118, "rz_b": 0.126, "col": base_c},
		{"c": Vector3(0.0, hip_y + 0.11, 0.004), "rx": hip_w * 1.02, "rz_f": 0.110, "rz_b": 0.114, "col": edge_c},
	]
	_add_tube_loft(parent, wrap_rings, cloth, 12, false, false)


func _get_batch(parent: Node3D, material: Material) -> SurfaceTool:
	var key := "%d:%d" % [parent.get_instance_id(), material.get_instance_id()]
	if not _mesh_batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_mesh_batches[key] = {"parent": parent, "material": material, "st": st}
	return _mesh_batches[key]["st"]


func _append_colored_mesh(parent: Node3D, mesh: Mesh, xform: Transform3D, spec: Dictionary) -> void:
	var st := _get_batch(parent, spec["mat"])
	var tint: Color = spec["color"]
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var indices = arr[Mesh.ARRAY_INDEX]
	var normal_basis := xform.basis.inverse().transposed()
	if indices != null and indices.size() > 0:
		for idx in indices:
			st.set_color(cols[idx] if idx < cols.size() else tint)
			if idx < normals.size():
				st.set_normal((normal_basis * normals[idx]).normalized())
			st.add_vertex(xform * verts[idx])
	else:
		for i in range(verts.size()):
			st.set_color(cols[i] if i < cols.size() else tint)
			if i < normals.size():
				st.set_normal((normal_basis * normals[i]).normalized())
			st.add_vertex(xform * verts[i])


func _flush_batches() -> void:
	for entry in _mesh_batches.values():
		var st: SurfaceTool = entry["st"]
		st.index()
		var mesh := st.commit()
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = entry["material"]
		entry["parent"].add_child(instance)
	_mesh_batches.clear()


func _add_sculpted_torso_loft(
	parent: Node3D, rings: Array[Dictionary], material: Material,
	sides: int, ape_like: bool, female: bool
) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	var ring_verts: Array[PackedVector3Array] = []
	var ring_cols: Array[PackedColorArray] = []

	for r in rings:
		var y: float = r["y"]
		var cz: float = r["z"]
		var rx: float = r["rx"]
		var rz_f: float = r["rz_f"]
		var rz_b: float = r["rz_b"]
		var shape: String = r["shape"]
		var col: Color = r["col"]
		var pts := PackedVector3Array()
		var cols := PackedColorArray()
		for s in range(sides):
			var a := TAU * float(s) / float(sides)
			var ca := cos(a)
			var sa := sin(a)
			var lx := ca * rx
			var rz := rz_f if sa >= 0.0 else rz_b
			var lz := sa * rz
			var vy := y
			var vcol := col

			if shape == "glute":
				if sa < -0.15:
					var cheek := pow(sin(clampf(absf(ca), 0.0, 1.0) * PI), 1.4)
					lz -= (0.006 if ape_like else 0.009) * cheek * absf(sa)
					lz += 0.006 * pow(1.0 - absf(ca), 4.0) * absf(sa)
			elif shape == "chest":
				if sa > 0.15:
					var pec := sin(clampf(absf(ca), 0.0, 1.0) * PI)
					lz += (0.010 if not female else 0.005) * pec * sa
					lz -= 0.007 * pow(1.0 - absf(ca), 5.0) * sa
				elif sa < -0.15:
					var scap := sin(clampf(absf(ca), 0.0, 1.0) * PI)
					lz -= 0.010 * scap * absf(sa)
					lz += 0.008 * pow(1.0 - absf(ca), 4.0) * absf(sa)
			elif shape == "shoulder":
				# Gentle organic downward curve over outer shoulders so deltoid flows out seamlessly.
				vy -= 0.012 * pow(absf(ca), 2.0)
				if sa < -0.1:
					lz -= (0.018 if ape_like else 0.006) * absf(sa)
			elif shape == "trap":
				# Continuous sloping ape/hominin trapezius hood from nape down to shoulder caps.
				vy -= 0.024 * pow(absf(ca), 1.7)
				vy += (0.018 if ape_like else 0.008) * maxf(0.0, -sa)
				if sa > 0.2:
					vy -= 0.008 * sa

			if (shape == "pelvis" or shape == "glute") and absf(ca) < 0.35:
				vcol = vcol.darkened(0.06)
			elif shape == "chest" and absf(ca) > 0.85:
				vcol = vcol.darkened(0.06)

			pts.append(Vector3(lx, vy, cz + lz))
			cols.append(vcol)
		ring_verts.append(pts)
		ring_cols.append(cols)

	for r_idx in range(rings.size() - 1):
		var lower := ring_verts[r_idx]
		var upper := ring_verts[r_idx + 1]
		var l_col := ring_cols[r_idx]
		var u_col := ring_cols[r_idx + 1]
		for s in range(sides):
			var ns := (s + 1) % sides
			surface.set_color(l_col[s]); surface.add_vertex(lower[s])
			surface.set_color(l_col[ns]); surface.add_vertex(lower[ns])
			surface.set_color(u_col[s]); surface.add_vertex(upper[s])

			surface.set_color(l_col[ns]); surface.add_vertex(lower[ns])
			surface.set_color(u_col[ns]); surface.add_vertex(upper[ns])
			surface.set_color(u_col[s]); surface.add_vertex(upper[s])

	# Close bottom and top smoothly.
	var bot_r := rings[0]
	var bot_pole := Vector3(0.0, bot_r["y"] - 0.014, bot_r["z"])
	var bot_col: Color = bot_r["col"]
	for s in range(sides):
		var ns := (s + 1) % sides
		surface.set_color(bot_col); surface.add_vertex(bot_pole)
		surface.set_color(ring_cols[0][ns]); surface.add_vertex(ring_verts[0][ns])
		surface.set_color(ring_cols[0][s]); surface.add_vertex(ring_verts[0][s])

	var top_idx := rings.size() - 1
	var top_r := rings[top_idx]
	var top_pole := Vector3(0.0, top_r["y"] + 0.022, top_r["z"])
	var top_col: Color = top_r["col"]
	for s in range(sides):
		var ns := (s + 1) % sides
		surface.set_color(top_col); surface.add_vertex(top_pole)
		surface.set_color(ring_cols[top_idx][s]); surface.add_vertex(ring_verts[top_idx][s])
		surface.set_color(ring_cols[top_idx][ns]); surface.add_vertex(ring_verts[top_idx][ns])

	surface.index()
	surface.generate_normals()
	_append_colored_mesh(parent, surface.commit(), Transform3D.IDENTITY, {"mat": material, "color": Color.WHITE})


func _add_tube_loft(
	parent: Node3D, rings: Array[Dictionary], spec: Dictionary,
	sides: int, cap_start: bool, cap_end: bool,
	dome_start := true, dome_end := true
) -> void:
	# Multi-ring organic tube with optional 2-ring smooth hemispherical joint caps on visible joints.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var default_col: Color = spec["color"]
	var going_up: bool = (rings[rings.size() - 1]["c"].y >= rings[0]["c"].y)

	var all_rings: Array[Dictionary] = []
	if cap_start and dome_start:
		var r0 := rings[0]
		var cap_r := minf(r0["rx"], 0.5 * (r0["rz_f"] + r0["rz_b"])) * 0.72
		var dir_y := -1.0 if going_up else 1.0
		all_rings.append({
			"c": r0["c"] + Vector3(0.0, dir_y * cap_r * 0.65, 0.0),
			"rx": r0["rx"] * 0.68, "rz_f": r0["rz_f"] * 0.68, "rz_b": r0["rz_b"] * 0.68,
			"col": r0.get("col", default_col)
		})
	for r in rings:
		all_rings.append(r)
	if cap_end and dome_end:
		var rn := rings[rings.size() - 1]
		var cap_r := minf(rn["rx"], 0.5 * (rn["rz_f"] + rn["rz_b"])) * 0.72
		var dir_y := 1.0 if going_up else -1.0
		all_rings.append({
			"c": rn["c"] + Vector3(0.0, dir_y * cap_r * 0.65, 0.0),
			"rx": rn["rx"] * 0.68, "rz_f": rn["rz_f"] * 0.68, "rz_b": rn["rz_b"] * 0.68,
			"col": rn.get("col", default_col)
		})

	var ring_verts: Array[PackedVector3Array] = []
	var ring_cols: Array[Color] = []
	for r in all_rings:
		var c: Vector3 = r["c"]
		var rx: float = r["rx"]
		var rz_f: float = r["rz_f"]
		var rz_b: float = r["rz_b"]
		var col: Color = r.get("col", default_col)
		var pts := PackedVector3Array()
		for s in range(sides):
			var a := TAU * float(s) / float(sides)
			var ca := cos(a)
			var sa := sin(a)
			var rz := rz_f if sa >= 0.0 else rz_b
			pts.append(Vector3(c.x + ca * rx, c.y, c.z + sa * rz))
		ring_verts.append(pts)
		ring_cols.append(col)

	for i in range(all_rings.size() - 1):
		var r0 := ring_verts[i]
		var r1 := ring_verts[i + 1]
		var c0 := ring_cols[i]
		var c1 := ring_cols[i + 1]
		for s in range(sides):
			var ns := (s + 1) % sides
			if going_up:
				surface.set_color(c0); surface.add_vertex(r0[s])
				surface.set_color(c0); surface.add_vertex(r0[ns])
				surface.set_color(c1); surface.add_vertex(r1[s])

				surface.set_color(c0); surface.add_vertex(r0[ns])
				surface.set_color(c1); surface.add_vertex(r1[ns])
				surface.set_color(c1); surface.add_vertex(r1[s])
			else:
				surface.set_color(c0); surface.add_vertex(r0[s])
				surface.set_color(c1); surface.add_vertex(r1[s])
				surface.set_color(c0); surface.add_vertex(r0[ns])

				surface.set_color(c0); surface.add_vertex(r0[ns])
				surface.set_color(c1); surface.add_vertex(r1[s])
				surface.set_color(c1); surface.add_vertex(r1[ns])

	if cap_start:
		var r0 := rings[0]
		var cap_r := minf(r0["rx"], 0.5 * (r0["rz_f"] + r0["rz_b"])) * (0.72 if dome_start else 0.36)
		var dir_y := -1.0 if going_up else 1.0
		var pole: Vector3 = r0["c"] + Vector3(0.0, dir_y * cap_r, 0.0)
		var c0 := ring_cols[0]
		for s in range(sides):
			var ns := (s + 1) % sides
			surface.set_color(c0); surface.add_vertex(pole)
			if going_up:
				surface.set_color(c0); surface.add_vertex(ring_verts[0][ns])
				surface.set_color(c0); surface.add_vertex(ring_verts[0][s])
			else:
				surface.set_color(c0); surface.add_vertex(ring_verts[0][s])
				surface.set_color(c0); surface.add_vertex(ring_verts[0][ns])

	if cap_end:
		var last := all_rings.size() - 1
		var rn := rings[rings.size() - 1]
		var cap_r := minf(rn["rx"], 0.5 * (rn["rz_f"] + rn["rz_b"])) * (0.72 if dome_end else 0.36)
		var dir_y := 1.0 if going_up else -1.0
		var pole: Vector3 = rn["c"] + Vector3(0.0, dir_y * cap_r, 0.0)
		var cn := ring_cols[last]
		for s in range(sides):
			var ns := (s + 1) % sides
			surface.set_color(cn); surface.add_vertex(pole)
			if going_up:
				surface.set_color(cn); surface.add_vertex(ring_verts[last][s])
				surface.set_color(cn); surface.add_vertex(ring_verts[last][ns])
			else:
				surface.set_color(cn); surface.add_vertex(ring_verts[last][ns])
				surface.set_color(cn); surface.add_vertex(ring_verts[last][s])

	surface.index()
	surface.generate_normals()
	_append_colored_mesh(parent, surface.commit(), Transform3D.IDENTITY, spec)


func _add_horizontal_loft(parent: Node3D, sections: Array[Dictionary], spec: Dictionary, sides: int) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col: Color = spec["color"]

	var ring_verts: Array[PackedVector3Array] = []
	for sec in sections:
		var z: float = sec["z"]
		var yb: float = sec["y_bot"]
		var yt: float = sec["y_top"]
		var cy := 0.5 * (yb + yt)
		var ry := maxf(0.004, 0.5 * (yt - yb))
		var rx: float = sec["rx"]
		var cx: float = sec["cx"]
		var pts := PackedVector3Array()
		for s in range(sides):
			var a := TAU * float(s) / float(sides)
			var ca := cos(a)
			var sa := sin(a)
			var vy := cy + sa * ry if sa >= 0.0 else lerpf(cy + sa * ry, yb, 0.45 * absf(sa))
			pts.append(Vector3(cx + ca * rx, vy, z))
		ring_verts.append(pts)

	for i in range(sections.size() - 1):
		var r0 := ring_verts[i]
		var r1 := ring_verts[i + 1]
		for s in range(sides):
			var ns := (s + 1) % sides
			surface.set_color(col); surface.add_vertex(r0[s])
			surface.set_color(col); surface.add_vertex(r1[s])
			surface.set_color(col); surface.add_vertex(r0[ns])

			surface.set_color(col); surface.add_vertex(r1[s])
			surface.set_color(col); surface.add_vertex(r1[ns])
			surface.set_color(col); surface.add_vertex(r0[ns])

	var s0 := sections[0]
	var heel_pole := Vector3(s0["cx"], 0.5 * (s0["y_bot"] + s0["y_top"]), s0["z"] - 0.014)
	for s in range(sides):
		var ns := (s + 1) % sides
		surface.set_color(col); surface.add_vertex(heel_pole)
		surface.set_color(col); surface.add_vertex(ring_verts[0][s])
		surface.set_color(col); surface.add_vertex(ring_verts[0][ns])

	var last := sections.size() - 1
	var sn := sections[last]
	var toe_pole := Vector3(sn["cx"], 0.5 * (sn["y_bot"] + sn["y_top"]), sn["z"] + 0.014)
	for s in range(sides):
		var ns := (s + 1) % sides
		surface.set_color(col); surface.add_vertex(toe_pole)
		surface.set_color(col); surface.add_vertex(ring_verts[last][ns])
		surface.set_color(col); surface.add_vertex(ring_verts[last][s])

	surface.index()
	surface.generate_normals()
	_append_colored_mesh(parent, surface.commit(), Transform3D.IDENTITY, spec)


func _add_segment(parent: Node3D, start: Vector3, finish: Vector3, radius_start: float, radius_finish: float, spec: Dictionary) -> void:
	var direction := finish - start
	if direction.length_squared() < 0.000001:
		return
	var cylinder := CylinderMesh.new()
	cylinder.bottom_radius = radius_start
	cylinder.top_radius = radius_finish
	cylinder.height = direction.length()
	cylinder.radial_segments = 5 if maxf(radius_start, radius_finish) < 0.015 else 6
	cylinder.rings = 1
	var xform := Transform3D(Basis(Quaternion(Vector3.UP, direction.normalized())), (start + finish) * 0.5)
	_append_colored_mesh(parent, cylinder, xform, spec)


func _add_ellipsoid(parent: Node3D, _label: String, center: Vector3, radii: Vector3, spec: Dictionary) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	var max_r := maxf(radii.x, maxf(radii.y, radii.z))
	if max_r < 0.028:
		sphere.radial_segments = 6
		sphere.rings = 3
	elif max_r < 0.055:
		sphere.radial_segments = 7
		sphere.rings = 4
	else:
		sphere.radial_segments = 8
		sphere.rings = 4
	var xform := Transform3D(Basis.from_scale(radii), center)
	_append_colored_mesh(parent, sphere, xform, spec)


func _make_pivot(parent: Node3D, local_position: Vector3, label: String) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = label
	pivot.position = local_position
	parent.add_child(pivot)
	return pivot
