extends CharacterBody3D
class_name MahdiaNPC

@export var display_name := "Resident"
@export var walk_speed := 1.15
@export var wander_radius := 7.0
@export var personality := "friendly"
@export var occupation := "resident"
@export_enum("male", "female") var gender := "male"
var is_adult := false
@export var build_visuals := true

var player: CharacterBody3D
var world_clock: Node
var memory_manager: Node
var ai_service: Node
var ai_think_elapsed := 0.0
var ai_think_interval := 90.0
var ai_request_cooldown := 0.0
var ai_thought := "أراقب ما يحدث حولي"
var memory_id := ""
var home_position := Vector3.ZERO
var work_position := Vector3.ZERO
var rest_position := Vector3.ZERO
var target_position := Vector3.ZERO
var wait_time := 0.0
var decision_elapsed := 0.0
var player_scan_elapsed := 0.0
var goal_refresh_elapsed := 0.0
var memory_meetings := 0
var last_player_interaction := -1000.0
var mood := 0.5
var trust := 0.0
var hunger := 0.18
var energy := 0.82
var social_need := 0.45
var curiosity := 0.55
var decision_reason := "أبحث عن شيء أفعله"
var need_update_elapsed := 0.0
var social_scan_elapsed := 0.0
var resident_relationships: Dictionary = {}
# Prevent two nearby residents from rapidly maxing out familiarity every scan.
var social_encounter_cooldowns: Dictionary = {}
var ai_state := "wander"
var personal_seed := 0
var turn_bias := 1.0
var obstacle_check_elapsed := 0.0
var obstacle_steering := Vector3.ZERO
var crowd_check_elapsed := 0.0
var crowd_steering := Vector3.ZERO
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_elbow: Node3D
var right_elbow: Node3D
var left_knee: Node3D
var right_knee: Node3D
var visual_root: Node3D
var imported_animation_player: AnimationPlayer
var imported_skeleton: Skeleton3D
var imported_bones: Dictionary = {}
var imported_model_loaded := false
var imported_animation_key := ""
var imported_gait_verified := false

func _build_imported_character() -> bool:
	var model_paths := [
		"res://assets/characters/male-adult-01.glb",
		"res://assets/characters/male-adult-02.glb",
		"res://assets/characters/female-adult-02.glb",
		"res://assets/characters/female-party-01.glb"
	]
	var first_index := posmod(personal_seed, model_paths.size())
	for offset in range(model_paths.size()):
		var model_path: String = model_paths[(first_index + offset) % model_paths.size()]
		if not ResourceLoader.exists(model_path):
			continue
		var packed_model := ResourceLoader.load(model_path) as PackedScene
		if packed_model == null:
			push_warning("Could not load resident model: " + model_path)
			continue
		visual_root = Node3D.new()
		visual_root.name = "ResidentVisual"
		add_child(visual_root)
		var model_instance := packed_model.instantiate()
		model_instance.name = "ImportedHuman"
		visual_root.add_child(model_instance)
		var skeleton_nodes := model_instance.find_children("*", "Skeleton3D", true, false)
		if skeleton_nodes.is_empty():
			push_warning("Resident model has no Skeleton3D; trying the next character asset: " + model_path)
			visual_root.queue_free()
			visual_root = null
			continue
		imported_skeleton = skeleton_nodes[0] as Skeleton3D
		_cache_imported_bones()
		if not _correct_imported_model_orientation(model_instance):
			push_warning("Resident rig orientation could not be verified; using procedural fallback: " + model_path)
			visual_root.queue_free()
			visual_root = null
			imported_skeleton = null
			imported_bones.clear()
			continue
		# The resident GLBs use +Z as authored forward; the game uses -Z.
		# Rotate only the visual instance so AI movement and collision stay unchanged.
		model_instance.rotation.y += PI
		# Fit each imported character to the same 1.72 m resident capsule and
		# ground its feet. The four source files have different origins/scales.
		if not _fit_imported_character_model(model_instance):
			push_warning("Resident model has invalid mesh bounds; trying the next asset: " + model_path)
			visual_root.queue_free()
			visual_root = null
			imported_skeleton = null
			imported_bones.clear()
			continue
		visual_root.scale = Vector3.ONE
		# Mark the imported rig active only after its skeleton and mesh bounds pass validation.
		# _animate() uses this flag to route updates to the imported Skeleton3D gait.
		imported_model_loaded = true
		var animation_names: Array[String] = []
		if is_instance_valid(imported_animation_player):
			for animation_name in imported_animation_player.get_animation_list():
				animation_names.append(str(animation_name))
		var rig_names: Array[String] = []
		if is_instance_valid(imported_skeleton):
			for bone_index in range(imported_skeleton.get_bone_count()):
				rig_names.append(imported_skeleton.get_bone_name(bone_index))
		print("MAHDIA_IMPORTED_MODEL: ", model_path, " animations=", animation_names, " mapped_bones=", imported_bones.size(), " bone_names=", rig_names)
		_play_imported_animation("idle")
		return true
	return false


func _play_imported_animation(key: String) -> bool:
	if not is_instance_valid(imported_animation_player):
		return false
	var animations := imported_animation_player.get_animation_list()
	if animations.is_empty():
		return false
	# Only select clips whose names actually describe the requested action.
	# Playing an arbitrary first clip as "idle" made some rigs loop a walk,
	# dance or bind-pose animation while standing still.
	var aliases := {
		"idle": ["idle", "stand", "breath", "rest"],
		"walk": ["walk", "walking", "locomotion", "run"],
		"talk": ["talk", "conversation", "gesture", "speak"]
	}
	var selected_animation := ""
	for alias in aliases.get(key, [key]):
		for animation_name in animations:
			var normalized_name := str(animation_name).to_lower().replace(" ", "_")
			if normalized_name.contains(str(alias)):
				selected_animation = str(animation_name)
				break
		if not selected_animation.is_empty():
			break
	if selected_animation.is_empty():
		return false
	if imported_animation_key != selected_animation:
		imported_animation_key = selected_animation
		imported_animation_player.play(imported_animation_key, 0.22)
	return true
var head_visual: Node3D
var body_visual: Node3D
var character_skin := Color(0.62, 0.39, 0.28)
var eye_left: MeshInstance3D
var eye_right: MeshInstance3D
var eye_white_left: MeshInstance3D
var eye_white_right: MeshInstance3D
var mouth_visual: MeshInstance3D
var brow_left: MeshInstance3D
var brow_right: MeshInstance3D
var blink_timer := 2.5
var expression_phase := 0.0
var idle_phase := 0.0
var clock := 0.0
# Cognitive simulation: persistent episodic memories, learned preferences and self-review.
var long_term_memories: Array[Dictionary] = []
var learned_preferences: Dictionary = {}
var stress := 0.0
var confidence := 0.5
var current_goal := "استكشاف الحي"
var reflection_elapsed := 0.0
var memory_save_elapsed := 0.0
var memory_dirty := false
var autonomy_cycles := 0
var last_experience_tag := ""
var last_experience_time := -1000.0
var conversation_gesture_elapsed := 0.0
var conversation_gesture_side := 1.0

func set_ai_context(player_node: CharacterBody3D, clock_node: Node, work_spot: Vector3, identity: int, saver: Node = null) -> void:
	player = player_node
	world_clock = clock_node
	memory_manager = saver
	memory_id = "resident_%02d" % identity
	_load_memory()
	work_position = work_spot
	personal_seed = identity
	# Stagger periodic disk writes so residents never save on the same frame.
	memory_save_elapsed = float(posmod(identity, 8)) * 5.0
	rest_position = work_spot + Vector3(3.0, 0, 2.5)
	turn_bias = -1.0 if identity % 2 == 0 else 1.0


func set_ai_service(service: Node) -> void:
	ai_service = service
	if is_instance_valid(ai_service) and ai_service.has_signal("npc_thought"):
		var callback := Callable(self, "_on_ai_thought")
		if not ai_service.is_connected("npc_thought", callback):
			ai_service.connect("npc_thought", callback)
	ai_think_elapsed = float(posmod(personal_seed, 8)) * 11.0

func get_world_observation() -> Dictionary:
	var nearby_people: Array[Dictionary] = []
	for person in get_tree().get_nodes_in_group("mahdia_residents"):
		if person == self or not is_instance_valid(person) or not person.is_inside_tree() or person.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(person.global_position)
		if distance <= 14.0:
			nearby_people.append({"name": str(person.get("display_name")), "distance_m": snappedf(distance, 0.1), "activity": str(person.get("ai_state")), "mood": snappedf(float(person.get("mood")), 0.05)})
	var nearby_traffic := 0
	for car in get_tree().get_nodes_in_group("mahdia_traffic"):
		if is_instance_valid(car) and car.is_inside_tree() and not car.is_queued_for_deletion() and global_position.distance_to(car.global_position) <= 18.0:
			nearby_traffic += 1
	var player_distance := -1.0
	var player_activity := "غير موجود"
	if is_instance_valid(player) and player.is_inside_tree() and not player.is_queued_for_deletion():
		player_distance = snappedf(global_position.distance_to(player.global_position), 0.1)
		player_activity = "قريب" if player_distance <= 8.0 else "بعيد"
	var weather := "غير معروف"
	if is_instance_valid(world_clock):
		weather = str(world_clock.get("weather"))
	return {"time_hour": snappedf(_current_hour(), 0.1), "weather": weather, "player": {"presence": player_activity, "distance_m": player_distance}, "nearby_residents": nearby_people, "nearby_traffic_count": nearby_traffic, "my_activity": ai_state, "my_goal": current_goal, "position": [snappedf(global_position.x, 0.5), snappedf(global_position.z, 0.5)]}

func _request_ai_thought() -> void:
	if not is_instance_valid(ai_service) or not ai_service.has_method("request_npc_thought"):
		return
	if not bool(ai_service.call("is_configured")):
		return
	if ai_request_cooldown > 0.0:
		return
	if bool(ai_service.call("request_npc_thought", self, get_world_observation())):
		ai_request_cooldown = 45.0

func _on_ai_thought(resident: Node3D, thought: String, decision: Dictionary, success: bool) -> void:
	if resident != self or not success or thought.strip_edges().is_empty():
		return
	ai_thought = thought.strip_edges().substr(0, 220)
	var reason := str(decision.get("reason", ai_thought)).strip_edges()
	if not reason.is_empty():
		decision_reason = reason.substr(0, 180)
	var goal := str(decision.get("goal", current_goal)).strip_edges()
	if not goal.is_empty():
		current_goal = goal.substr(0, 80)
	var action := str(decision.get("action", "observe")).to_lower()
	if is_instance_valid(player) and global_position.distance_to(player.global_position) < 3.5 and ai_state in ["greeting", "socializing", "acknowledging"]:
		memory_dirty = true
		return
	match action:
		"rest":
			ai_state = "resting"
			target_position = rest_position
		"work":
			ai_state = "commuting"
			target_position = work_position
		"eat":
			var station := _nearest_food_station()
			if is_instance_valid(station):
				ai_state = "seeking_food"
				target_position = station.global_position + Vector3(0, 0, 2.7)
		"socialize":
			var partner := _best_social_partner(12.0)
			if is_instance_valid(partner) and partner.is_inside_tree() and not partner.is_queued_for_deletion():
				ai_state = "socializing"
				target_position = partner.global_position + Vector3(1.2, 0, 0.8)
		"explore":
			ai_state = "wandering"
			target_position = _random_near(global_position)
		"greet":
			if is_instance_valid(player) and global_position.distance_to(player.global_position) <= 8.0:
				ai_state = "greeting"
				target_position = player.global_position + (global_position - player.global_position).normalized() * 1.7
			else:
				ai_state = "wandering"
		"observe":
			pass
		_:
			return
	wait_time = maxf(wait_time, 0.4)
	_record_experience("ai_reflection", ai_thought, 0.015)
	memory_dirty = true

func _ready() -> void:
	add_to_group("mahdia_residents")
	home_position = global_position
	if work_position == Vector3.ZERO:
		work_position = home_position + Vector3(5, 0, 0)
	rest_position = home_position + Vector3(-3, 0, 3)
	_choose_target()
	if build_visuals:
		_build_character()
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.29
	shape.height = 1.72
	collider.shape = shape
	collider.position.y = 0.86
	add_child(collider)
	_choose_daily_goal(_current_hour())

func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.86
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return material

func _build_character() -> void:
	# Prefer textured, rigged human GLBs when the Android build pipeline has
	# supplied them. Keep the procedural resident as a safe offline fallback.
	# Beach residents use the procedural rig so their swimwear is visible;
	# imported street outfits remain unchanged for other residents.
	if occupation != "beachgoer" and occupation != "swimmer" and _build_imported_character():
		return
	visual_root = Node3D.new()
	visual_root.name = "ResidentVisual"
	add_child(visual_root)
	var palette := [Color(0.72, 0.25, 0.16), Color(0.12, 0.42, 0.36), Color(0.82, 0.62, 0.18), Color(0.24, 0.34, 0.62), Color(0.62, 0.35, 0.22), Color(0.42, 0.30, 0.58), Color(0.78, 0.72, 0.58), Color(0.12, 0.22, 0.28)]
	var skin_palette := [Color(0.48, 0.30, 0.21), Color(0.60, 0.39, 0.28), Color(0.69, 0.48, 0.35), Color(0.76, 0.56, 0.42), Color(0.55, 0.35, 0.25)]
	var hair_palette := [Color(0.045, 0.035, 0.03), Color(0.13, 0.075, 0.045), Color(0.22, 0.15, 0.09), Color(0.34, 0.25, 0.16)]
	# Only explicitly adult beachgoers receive swimwear variants.
	var is_beachgoer := (occupation == "beachgoer" or occupation == "swimmer") and is_adult
	var shirt: Color = palette[posmod(personal_seed, palette.size())]
	if is_beachgoer:
		shirt = [Color(0.04, 0.32, 0.58), Color(0.78, 0.18, 0.30), Color(0.92, 0.72, 0.16), Color(0.08, 0.42, 0.34)][posmod(personal_seed, 4)]
	var skin: Color = skin_palette[posmod(personal_seed * 3 + 1, skin_palette.size())]
	character_skin = skin
	var hair: Color = hair_palette[posmod(personal_seed * 5 + 2, hair_palette.size())]
	var height_variation := 0.94 + float(posmod(personal_seed * 7, 13)) * 0.01
	visual_root.scale = Vector3(1.0, height_variation, 1.0)
	# Smooth, high-resolution ellipsoid torso replaces the visibly faceted cylinder.
	# The mesh is shared in silhouette but scaled per resident for natural variation.
	var torso := SphereMesh.new()
	var body_width := 0.94 + float(posmod(personal_seed * 11, 7)) * 0.02
	torso.radius = 0.34
	torso.height = 0.92
	torso.radial_segments = 24
	torso.rings = 16
	# Beach residents wear a fully opaque short-sleeve rash guard.
	# The same low-poly body remains lightweight for entry-level Android devices.
	body_visual = _part(torso, Vector3(0, 1.18, 0), shirt if is_beachgoer else shirt)
	body_visual.scale = Vector3(body_width, 1.0, 0.76)
	var shoulders := _sphere(0.285, 0.30)
	var shoulder_mesh := _part(shoulders, Vector3(0, 1.48, 0), shirt)
	shoulder_mesh.scale = Vector3(1.22, 0.78, 0.92)
	if is_beachgoer:
		# Opaque swim top covers the torso from shoulders to waist.
		var rash_guard := _part(_sphere(0.285, 0.62), Vector3(0, 1.30, 0), shirt)
		rash_guard.scale = Vector3(1.12, 0.92, 0.90)
		# Short sleeves provide a practical, beach-ready silhouette.
		var left_sleeve := _part(_capsule(0.085, 0.25), Vector3(-0.315, 1.40, 0), shirt.darkened(0.04))
		left_sleeve.rotation.z = -0.30
		var right_sleeve := _part(_capsule(0.085, 0.25), Vector3(0.315, 1.40, 0), shirt.darkened(0.04))
		right_sleeve.rotation.z = 0.30
		# Smooth adult lower-torso volume under the swimwear: hips and upper-pelvis
		# are modeled as a single neutral anatomical mass, fully hidden by opaque fabric.
		var concealed_pelvis := _part(_sphere(0.205, 0.30), Vector3(0, 0.84, 0), skin)
		concealed_pelvis.scale = Vector3(1.10, 0.72, 0.88)
		# Subtle left/right hip transitions avoid a box-shaped silhouette.
		var left_hip := _part(_sphere(0.105, 0.19), Vector3(-0.145, 0.80, 0.005), skin)
		left_hip.scale = Vector3(0.92, 0.82, 0.90)
		var right_hip := _part(_sphere(0.105, 0.19), Vector3(0.145, 0.80, 0.005), skin)
		right_hip.scale = Vector3(0.92, 0.82, 0.90)
		# Simplified, non-explicit lower-body anatomy under the opaque garment:
		# one smooth central volume blends into the pelvis; it has no genital detail.
		var concealed_lower_form := _part(_sphere(0.095, 0.16), Vector3(0, 0.79, -0.012), skin)
		concealed_lower_form.scale = Vector3(0.82, 0.78, 0.70)
		# Opaque swim shorts fully cover the complete underlayer from the gameplay camera.
		# Swim shorts follow the hip contour instead of using a single box primitive.
		var swim_waist := _part(_torus(0.145, 0.025), Vector3(0, 0.94, 0), shirt.darkened(0.10))
		swim_waist.scale = Vector3(1.52, 1.0, 1.18)
		var left_short_leg := _part(_capsule(0.105, 0.30), Vector3(-0.115, 0.76, 0), shirt.darkened(0.08))
		left_short_leg.scale = Vector3(1.0, 0.82, 1.12)
		var right_short_leg := _part(_capsule(0.105, 0.30), Vector3(0.115, 0.76, 0), shirt.darkened(0.08))
		right_short_leg.scale = Vector3(1.0, 0.82, 1.12)
	else:
		# Layered everyday clothing: collar, placket, hem, seams and pockets.
		_part(_torus(0.205, 0.018), Vector3(0, 1.55, 0), shirt.lightened(0.24))
		_part(_capsule(0.012, 0.30), Vector3(0, 1.25, -0.245), shirt.darkened(0.12))
		for button_index in range(3):
			_part(_sphere(0.009, 0.009), Vector3(0, 1.34 - float(button_index) * 0.075, -0.257), Color(0.78, 0.70, 0.52))
		_part(_box_mesh(Vector3(0.105, 0.12, 0.012)), Vector3(-0.15, 1.29, -0.245), shirt.darkened(0.10))
		_part(_box_mesh(Vector3(0.105, 0.12, 0.012)), Vector3(0.15, 1.29, -0.245), shirt.darkened(0.10))
	head_visual = get_node_or_null("ResidentVisual/HeadPivot") as Node3D
	if not is_instance_valid(head_visual):
		head_visual = Node3D.new()
		head_visual.name = "HeadPivot"
		head_visual.position = Vector3(0, 1.84, 0)
		visual_root.add_child(head_visual)
		var head := MeshInstance3D.new()
		head.mesh = _sphere(0.175, 0.34)
		head.material_override = _mat(skin)
		head_visual.add_child(head)
	# A slightly smaller head-to-body ratio reads much closer to adult human proportions.
	head_visual.scale = Vector3(0.88, 0.88, 0.88)
	# Hair cap, side locks, ears, nose, brows and eyes give faces readable depth.
	var cap := _head_part(_sphere(0.195, 0.22), Vector3(0, 0.145, 0.015), hair)
	cap.scale = Vector3(1.0 + float(posmod(personal_seed, 4)) * 0.025, 0.62, 1.0)
	if posmod(personal_seed, 4) == 1:
		# Short textured curls / close-cut hair silhouette.
		_head_part(_sphere(0.105, 0.14), Vector3(0, 0.105, 0.12), hair.darkened(0.06))
		for curl_index in range(5):
			var angle := TAU * float(curl_index) / 5.0
			_head_part(_sphere(0.045, 0.055), Vector3(cos(angle) * 0.13, 0.17, sin(angle) * 0.11), hair)
	elif posmod(personal_seed, 4) == 2:
		# Longer back hair, kept close to the neck for mobile readability.
		_head_part(_capsule(0.055, 0.18), Vector3(0, 0.12, 0.04), hair)
		_head_part(_capsule(0.045, 0.22), Vector3(-0.145, -0.07, 0.015), hair)
		_head_part(_capsule(0.045, 0.22), Vector3(0.145, -0.07, 0.015), hair)
	elif posmod(personal_seed, 4) == 3:
		var side_part := _head_part(_sphere(0.10, 0.16), Vector3(0.10, 0.10, 0.015), hair)
		side_part.scale = Vector3(0.8, 0.65, 1.0)
	if gender == "female":
		# Distinct, low-cost long hairstyle so the beach resident reads clearly as a woman.
		var female_hair := Node3D.new()
		female_hair.name = "FemaleHair"
		head_visual.add_child(female_hair)
		var back_hair := MeshInstance3D.new()
		back_hair.mesh = _capsule(0.075, 0.38)
		back_hair.position = Vector3(0, -0.105, 0.045)
		back_hair.material_override = _mat(hair)
		female_hair.add_child(back_hair)
		for side in [-1.0, 1.0]:
			var side_lock := MeshInstance3D.new()
			side_lock.mesh = _capsule(0.038, 0.30)
			side_lock.position = Vector3(side * 0.145, -0.055, -0.005)
			side_lock.material_override = _mat(hair)
			female_hair.add_child(side_lock)
	_head_part(_sphere(0.055, 0.16), Vector3(-0.174, 0, 0), hair)
	_head_part(_sphere(0.055, 0.16), Vector3(0.174, 0, 0), hair)
	_head_part(_sphere(0.035, 0.055), Vector3(-0.184, -0.02, 0), skin)
	_head_part(_sphere(0.035, 0.055), Vector3(0.184, -0.02, 0), skin)
	# Layered eyes: sclera, iris and pupil remain readable on small screens.
	eye_white_left = _head_part(_sphere(0.034, 0.045), Vector3(-0.068, 0.018, -0.169), Color(0.94, 0.91, 0.83))
	eye_white_right = _head_part(_sphere(0.034, 0.045), Vector3(0.068, 0.018, -0.169), Color(0.94, 0.91, 0.83))
	eye_left = _head_part(_sphere(0.016, 0.024), Vector3(-0.068, 0.018, -0.199), Color(0.12, 0.075, 0.045))
	eye_right = _head_part(_sphere(0.016, 0.024), Vector3(0.068, 0.018, -0.199), Color(0.12, 0.075, 0.045))
	_head_part(_sphere(0.007, 0.012), Vector3(-0.072, 0.024, -0.216), Color(0.025, 0.02, 0.018))
	_head_part(_sphere(0.007, 0.012), Vector3(0.064, 0.024, -0.216), Color(0.025, 0.02, 0.018))
	brow_left = _head_part(_capsule(0.012, 0.075), Vector3(-0.068, 0.073, -0.177), hair.darkened(0.08))
	brow_right = _head_part(_capsule(0.012, 0.075), Vector3(0.068, 0.073, -0.177), hair.darkened(0.08))
	brow_left.rotation.z = deg_to_rad(-7.0)
	brow_right.rotation.z = deg_to_rad(7.0)
	_head_part(_sphere(0.026, 0.045), Vector3(0, -0.02, -0.187), skin.lightened(0.04))
	mouth_visual = _head_part(_capsule(0.008, 0.052), Vector3(0, -0.105, -0.174), Color(0.22, 0.075, 0.065))
	mouth_visual.rotation.z = deg_to_rad(90.0)
	# Some adult residents have subtle moustaches or short beards for identity variety.
	if gender == "male" and posmod(personal_seed * 7, 5) == 0:
		var moustache := _head_part(_capsule(0.012, 0.085), Vector3(0, -0.065, -0.188), hair)
		moustache.rotation.z = deg_to_rad(90.0)
	elif gender == "male" and posmod(personal_seed * 7, 5) == 1:
		var beard := _head_part(_sphere(0.105, 0.13), Vector3(0, -0.145, -0.075), hair)
		beard.scale = Vector3(1.0, 0.72, 0.62)
	_head_part(_sphere(0.026, 0.018), Vector3(-0.115, -0.055, -0.15), skin.darkened(0.04))
	_head_part(_sphere(0.026, 0.018), Vector3(0.115, -0.055, -0.15), skin.darkened(0.04))
	# Clothing details and individual face expression without expensive shaders.
	_part(_capsule(0.075, 0.22), Vector3(0, 1.63, 0), skin)
	_part(_torus(0.205, 0.025), Vector3(0, 0.82, 0), Color(0.12, 0.085, 0.055))
	_part(_sphere(0.035, 0.035), Vector3(0, 0.82, -0.225), Color(0.72, 0.58, 0.28))
	# Wrist/hand skin and footwear are separate from the cloth meshes.
	_part(_sphere(0.055, 0.10), Vector3(-0.30, 1.02, 0), skin)
	_part(_sphere(0.055, 0.10), Vector3(0.30, 1.02, 0), skin)
	# Street residents wear shoes; adult beachgoers remain barefoot on the sand.
	if not is_beachgoer:
		for foot_x in [-0.14, 0.14]:
			_part(_box_mesh(Vector3(0.22, 0.055, 0.34)), Vector3(foot_x, 0.045, -0.105), Color(0.035, 0.038, 0.042))
			_part(_capsule(0.085, 0.22), Vector3(foot_x, 0.12, -0.035), Color(0.075, 0.072, 0.068))
			_part(_sphere(0.082, 0.12), Vector3(foot_x, 0.12, -0.135), Color(0.075, 0.072, 0.068))
	_part(_torus(0.105, 0.012), Vector3(0, 0.82, 0), Color(0.42, 0.34, 0.22))
	_build_occupation_details()
	var arm_color := character_skin if is_beachgoer else shirt
	var leg_color := character_skin if is_beachgoer else Color(0.12, 0.14, 0.18)
	left_arm = _limb(Vector3(-0.30, 1.43, 0), arm_color, 0.62, 0.10)
	right_arm = _limb(Vector3(0.30, 1.43, 0), arm_color, 0.62, 0.10)
	left_leg = _limb(Vector3(-0.14, 0.76, 0), leg_color, 0.72, 0.12)
	right_leg = _limb(Vector3(0.14, 0.76, 0), leg_color, 0.72, 0.12)

func _torus(inner_radius: float, outer_radius: float) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner_radius
	mesh.outer_radius = outer_radius
	mesh.rings = 12
	mesh.ring_segments = 6
	return mesh

func _build_occupation_details() -> void:
	# Distinct, inexpensive silhouettes make residents identifiable at a glance.
	var details := Node3D.new()
	details.name = "OccupationDetails"
	visual_root.add_child(details)
	match occupation:
		"fisher":
			_detail_cylinder(details, 0.19, 0.12, Vector3(0, 2.08, 0), Color(0.12, 0.30, 0.42))
			_detail_box(details, Vector3(0.42, 0.07, 0.32), Vector3(0, 2.04, -0.02), Color(0.12, 0.30, 0.42))
			_detail_box(details, Vector3(0.40, 0.48, 0.06), Vector3(0, 1.18, 0.25), Color(0.42, 0.28, 0.16))
		"shopkeeper":
			_detail_box(details, Vector3(0.43, 0.60, 0.055), Vector3(0, 1.17, -0.245), Color(0.16, 0.31, 0.27))
			_detail_box(details, Vector3(0.08, 0.42, 0.06), Vector3(-0.17, 1.52, -0.245), Color(0.16, 0.31, 0.27))
		"mechanic":
			_detail_box(details, Vector3(0.55, 0.14, 0.32), Vector3(0, 0.91, 0), Color(0.20, 0.19, 0.16))
			_detail_box(details, Vector3(0.18, 0.16, 0.08), Vector3(0.17, 0.91, -0.20), Color(0.78, 0.55, 0.16))
		"student":
			_detail_box(details, Vector3(0.42, 0.56, 0.22), Vector3(0, 1.25, 0.25), Color(0.18, 0.24, 0.34))
			_detail_box(details, Vector3(0.08, 0.42, 0.08), Vector3(-0.22, 1.31, 0.05), Color(0.18, 0.24, 0.34))
		"cook":
			_detail_cylinder(details, 0.17, 0.22, Vector3(0, 2.12, 0), Color(0.93, 0.91, 0.84))
			_detail_box(details, Vector3(0.44, 0.62, 0.055), Vector3(0, 1.17, -0.245), Color(0.88, 0.84, 0.72))
		"driver":
			_detail_box(details, Vector3(0.38, 0.10, 0.32), Vector3(0, 2.05, 0), Color(0.16, 0.20, 0.25))
			_detail_box(details, Vector3(0.44, 0.06, 0.26), Vector3(0, 1.99, -0.06), Color(0.16, 0.20, 0.25))
		"beachgoer", "swimmer":
			# Swimwear is built from fitted meshes in _build_character().
			# Do not add box-shaped overlays that distort the body silhouette.
			pass
		_:
			_detail_box(details, Vector3(0.42, 0.12, 0.30), Vector3(0, 1.66, 0), Color(0.78, 0.68, 0.48))

func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

func _detail_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.position = pos
	item.material_override = _mat(color)
	parent.add_child(item)

func _detail_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, color: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.92
	mesh.bottom_radius = radius
	mesh.height = height
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.position = pos
	item.material_override = _mat(color)
	parent.add_child(item)

func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	return mesh

func _sphere(radius: float, height: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	return mesh

func _head_part(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.position = pos
	item.material_override = _mat(color)
	head_visual.add_child(item)
	return item

func _part(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.position = pos
	item.material_override = _mat(color)
	visual_root.add_child(item)
	return item

func _limb(pos: Vector3, color: Color, length: float, radius: float) -> Node3D:
	# Two articulated segments instead of one rigid capsule: shoulder/hip,
	# elbow/knee, forearm/shin and a distinct hand or shoe.
	var pivot := Node3D.new()
	pivot.position = pos
	visual_root.add_child(pivot)
	var is_arm := length < 0.7
	var upper_length := length * (0.56 if is_arm else 0.53)
	var lower_length := length - upper_length
	var upper := MeshInstance3D.new()
	upper.mesh = _capsule(radius, upper_length)
	upper.position = Vector3(0, -upper_length * 0.48, 0)
	upper.material_override = _mat(color)
	pivot.add_child(upper)
	var joint := Node3D.new()
	joint.position = Vector3(0, -upper_length * 0.92, 0)
	pivot.add_child(joint)
	var joint_mesh := MeshInstance3D.new()
	joint_mesh.mesh = _sphere(radius * 0.94, radius * 1.9)
	joint_mesh.material_override = _mat(color.darkened(0.035))
	joint.add_child(joint_mesh)
	var lower := MeshInstance3D.new()
	lower.mesh = _capsule(radius * (0.82 if is_arm else 0.88), lower_length)
	lower.position = Vector3(0, -lower_length * 0.48, 0)
	lower.material_override = _mat(color)
	joint.add_child(lower)
	if is_arm:
		var hand := MeshInstance3D.new()
		hand.mesh = _sphere(0.065, 0.12)
		hand.position = Vector3(0, -lower_length * 0.92, -0.008)
		hand.material_override = _mat(character_skin)
		joint.add_child(hand)
		if pos.x < 0.0:
			left_elbow = joint
		else:
			right_elbow = joint
	else:
		var shoe := MeshInstance3D.new()
		shoe.mesh = _capsule(0.105, 0.30)
		shoe.position = Vector3(0, -lower_length * 0.94, -0.055)
		shoe.rotation.x = deg_to_rad(90.0)
		shoe.material_override = _mat(Color(0.045, 0.05, 0.06))
		joint.add_child(shoe)
		if pos.x < 0.0:
			left_knee = joint
		else:
			right_knee = joint
	return pivot

func _current_hour() -> float:
	if is_instance_valid(world_clock):
		return float(world_clock.get("hour"))
	return 12.0

func _choose_daily_goal(hour: float) -> void:
	# Utility-based autonomous decision: needs compete with routine and personality.
	# Residents follow staggered daily rhythms instead of all choosing randomly.
	# Night sleep and evening return-home priorities are deliberately stronger.
	var is_night := hour >= 22.0 or hour < 6.0
	var is_evening := hour >= 18.0 and hour < 22.0
	var is_work_hours := hour >= 7.0 and hour < 17.0
	var personal_schedule_offset := float(posmod(personal_seed, 5)) * 0.035
	var rest_score := (1.0 - energy) * 1.25
	if is_night:
		rest_score = maxf(rest_score, 1.45 + (1.0 - energy) * 0.35 + personal_schedule_offset)
	var social_score := social_need * (1.2 if personality in ["friendly", "curious"] else 0.8)
	var explore_score := curiosity * (1.25 if personality == "curious" else 0.75)
	var food_score := hunger * 1.45
	var work_score := 0.78 + personal_schedule_offset if occupation != "resident" and is_work_hours else 0.12
	var home_score := (0.92 + personal_schedule_offset if is_evening else 0.48 if is_night else 0.08)
	# Critical needs override ordinary preferences, while personality and routine
	# still decide behavior when needs are within a comfortable range.
	if hunger >= 0.82:
		food_score = maxf(food_score, 1.55 + (hunger - 0.82) * 2.0)
	if energy <= 0.16:
		rest_score = maxf(rest_score, 1.65 + (0.16 - energy) * 2.0)
	if social_need >= 0.90 and personality in ["friendly", "curious"]:
		social_score = maxf(social_score, 1.25 + (social_need - 0.90) * 1.5)
	# Past outcomes influence future choices; residents gradually develop individual habits.
	food_score *= 1.0 + float(learned_preferences.get("food", 0.0))
	rest_score *= 1.0 + float(learned_preferences.get("rest", 0.0))
	social_score *= 1.0 + float(learned_preferences.get("social", 0.0))
	explore_score *= 1.0 + float(learned_preferences.get("explore", 0.0))
	work_score *= 1.0 + float(learned_preferences.get("work", 0.0))
	var best_score := maxf(food_score, maxf(rest_score, maxf(social_score, maxf(explore_score, maxf(work_score, home_score)))))
	if best_score == food_score:
		current_goal = "الطعام"
		var food_station := _nearest_food_station()
		if is_instance_valid(food_station):
			ai_state = "seeking_food"
			# Approach the public entrance, not the building's centre.
			target_position = food_station.global_position + Vector3(0, 0, 2.7)
			decision_reason = "أتجه إلى مقهى الحي لأتناول الطعام"
		else:
			ai_state = "wandering"
			target_position = _random_near(home_position)
			decision_reason = "أبحث عن مكان يقدم الطعام"
	elif best_score == rest_score:
		current_goal = "الراحة"
		ai_state = "resting"
		target_position = rest_position
		decision_reason = "أحتاج إلى الراحة"
	elif best_score == social_score:
		current_goal = "التواصل"
		ai_state = "socializing"
		var known_resident := _best_social_partner(10.0)
		if is_instance_valid(known_resident) and known_resident.is_inside_tree() and not known_resident.is_queued_for_deletion():
			# Give each resident a distinct approach point around the conversation partner.
			# A shared fixed offset made both NPCs walk to exactly the same spot.
			var away_from_partner := global_position - known_resident.global_position
			away_from_partner.y = 0.0
			if away_from_partner.length_squared() < 0.01:
				var fallback_angle := float(posmod(personal_seed * 137, 360)) * PI / 180.0
				away_from_partner = Vector3(cos(fallback_angle), 0.0, sin(fallback_angle))
			var side_direction := Vector3(-away_from_partner.normalized().z, 0.0, away_from_partner.normalized().x)
			var approach_side := -1.0 if posmod(personal_seed, 2) == 0 else 1.0
			target_position = known_resident.global_position + away_from_partner.normalized() * 1.35 + side_direction * approach_side * 0.35
		else:
			target_position = rest_position + _random_near(Vector3.ZERO) * 0.35
		decision_reason = "أبحث عن رفقة وحديث"
	elif best_score == work_score:
		current_goal = "العمل"
		ai_state = "commuting"
		target_position = work_position
		decision_reason = "حان وقت العمل"
	elif best_score == home_score:
		current_goal = "العودة إلى المنزل"
		ai_state = "going_home"
		target_position = home_position
		decision_reason = "أريد العودة إلى المنزل"
	else:
		current_goal = "استكشاف الحي"
		ai_state = "wandering"
		target_position = _random_near(home_position)
		decision_reason = "أستكشف الحي"
	wait_time = randf_range(0.5, 2.0)


func _record_experience(tag: String, detail: String, emotional_weight: float) -> void:
	var now := Time.get_unix_time_from_system()
	if tag == last_experience_tag and now - last_experience_time < 45.0:
		return
	last_experience_tag = tag
	last_experience_time = now
	memory_dirty = true
	long_term_memories.append({
		"tag": tag,
		"detail": detail,
		"weight": clampf(emotional_weight, -1.0, 1.0),
		"hour": _current_hour(),
		"time": now
	})
	while long_term_memories.size() > 16:
		long_term_memories.pop_front()

func _reflect_on_experiences() -> void:
	# Periodic reflection turns repeated experiences into persistent preferences.
	if long_term_memories.is_empty():
		return
	var recent_count := mini(8, long_term_memories.size())
	var total_weight := 0.0
	var counts: Dictionary = {}
	for i in range(long_term_memories.size() - recent_count, long_term_memories.size()):
		var memory: Dictionary = long_term_memories[i]
		total_weight += float(memory.get("weight", 0.0))
		var tag := str(memory.get("tag", ""))
		if not tag.is_empty():
			counts[tag] = int(counts.get(tag, 0)) + 1
	mood = clampf(mood + total_weight * 0.025, 0.0, 1.0)
	for tag in counts:
		var preference := clampf(float(learned_preferences.get(tag, 0.0)), -0.25, 0.35)
		learned_preferences[tag] = clampf(preference + minf(float(counts[tag]) * 0.008, 0.025), -0.25, 0.35)
	confidence = clampf(confidence + 0.004, 0.0, 1.0)
	memory_dirty = true
	autonomy_cycles += 1
	if counts.has("social") and int(counts["social"]) >= 2:
		decision_reason = "أتذكر أن لقاء الجيران يجعل يومي أفضل"
	elif counts.has("explore") and int(counts["explore"]) >= 2:
		decision_reason = "أحب اكتشاف أماكن جديدة في الحي"
	elif stress > 0.7:
		decision_reason = "أشعر بالضغط وأحتاج إلى تغيير روتيني"

func _nearest_food_station() -> Node3D:
	var nearest: Node3D
	var best_distance := INF
	for station in get_tree().get_nodes_in_group("resident_food_stations"):
		if not is_instance_valid(station) or not station.is_inside_tree() or station.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(station.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = station as Node3D
	return nearest

func _nearest_resident(max_distance: float) -> MahdiaNPC:
	var nearest: MahdiaNPC
	var best_distance := max_distance
	for candidate in get_tree().get_nodes_in_group("mahdia_residents"):
		if candidate == self or not is_instance_valid(candidate) or not candidate.is_inside_tree() or candidate.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(candidate.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = candidate as MahdiaNPC
	return nearest

# Prefer residents the NPC already knows, while keeping distance as the main factor.
# A full familiarity score offsets at most three metres, preventing distant
# acquaintances from being selected over nearby residents.
func _best_social_partner(max_distance: float) -> MahdiaNPC:
	var best_partner: MahdiaNPC
	var best_score := max_distance
	for candidate in get_tree().get_nodes_in_group("mahdia_residents"):
		if candidate == self or not is_instance_valid(candidate) or not candidate.is_inside_tree() or candidate.is_queued_for_deletion():
			continue
		var distance := global_position.distance_to(candidate.global_position)
		if distance > max_distance:
			continue
		var candidate_id := str(candidate.get("memory_id"))
		if candidate_id.is_empty():
			candidate_id = str(candidate.get("display_name"))
		var familiarity := clampf(float(resident_relationships.get(candidate_id, 0.0)), 0.0, 1.0)
		var score := distance - familiarity * 3.0
		if score < best_score:
			best_score = score
			best_partner = candidate as MahdiaNPC
	return best_partner

func _update_social_awareness() -> void:
	var other := _best_social_partner(7.0)
	if not is_instance_valid(other):
		return
	var other_id := str(other.get("memory_id"))
	if other_id.is_empty():
		other_id = str(other.get("display_name"))
	if other_id.is_empty():
		return
	var familiarity := clampf(float(resident_relationships.get(other_id, 0.0)), 0.0, 1.0)
	var distance := global_position.distance_to(other.global_position)
	if distance <= 2.4:
		var now_msec := Time.get_ticks_msec()
		var last_encounter := int(social_encounter_cooldowns.get(other_id, -20000))
		# A pair can deepen its relationship at most once every 20 seconds.
		if now_msec - last_encounter >= 20000:
			social_encounter_cooldowns[other_id] = now_msec
			# Store the encounter on both sides: relationships are reciprocal.
			var other_cooldowns: Dictionary = other.get("social_encounter_cooldowns")
			other_cooldowns[memory_id] = now_msec
			other.set("social_encounter_cooldowns", other_cooldowns)
			_record_experience("social", "قضيت وقتاً مع %s" % str(other.get("display_name")), 0.04)
			familiarity = clampf(familiarity + 0.004, 0.0, 1.0)
			resident_relationships[other_id] = familiarity
			var other_relationships: Dictionary = other.get("resident_relationships").duplicate(true)
			var my_id := memory_id if not memory_id.is_empty() else str(display_name)
			var reverse_familiarity := clampf(float(other_relationships.get(my_id, 0.0)) + 0.004, 0.0, 1.0)
			other_relationships[my_id] = reverse_familiarity
			other.set("resident_relationships", other_relationships)
			memory_dirty = true
			if ai_state == "socializing" or social_need > 0.72:
				social_need = clampf(social_need - 0.035, 0.0, 1.0)
				other.set("social_need", clampf(float(other.get("social_need")) - 0.02, 0.0, 1.0))
				other.set("memory_dirty", true)
				decision_reason = "أتحدث مع %s وأتعرف إليه أكثر" % str(other.get("display_name"))
				_request_ai_thought()
				if ai_state != "working" and ai_state != "resting":
					ai_state = "socializing"
					wait_time = maxf(wait_time, 1.0)

func _update_needs(delta: float) -> void:
	# Emotional state is simulated as a changing internal variable, not a claim of sentience.
	stress = clampf(stress + (0.00008 if hunger > 0.75 or energy < 0.2 else -0.00004) * delta, 0.0, 1.0)
	hunger = clampf(hunger + delta * 0.00032, 0.0, 1.0)
	energy = clampf(energy - delta * (0.00020 if ai_state != "resting" else -0.00085), 0.0, 1.0)
	social_need = clampf(social_need + delta * 0.00024, 0.0, 1.0)
	curiosity = clampf(curiosity + delta * 0.00012, 0.0, 1.0)
	if ai_state == "resting":
		energy = clampf(energy + delta * 0.0010, 0.0, 1.0)
		social_need = clampf(social_need - delta * 0.00012, 0.0, 1.0)
	elif ai_state == "socializing":
		social_need = clampf(social_need - delta * 0.0009, 0.0, 1.0)
	elif ai_state == "working":
		curiosity = clampf(curiosity - delta * 0.00015, 0.0, 1.0)

func _random_near(center: Vector3) -> Vector3:
	var angle := randf() * TAU
	var distance := randf_range(2.0, wander_radius)
	return center + Vector3(cos(angle) * distance, 0, sin(angle) * distance)

func _choose_target() -> void:
	target_position = _random_near(home_position)
	wait_time = randf_range(1.0, 3.0)
	ai_state = "wander"

func on_player_interacted() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	# Ignore repeated interaction callbacks from a held/tapped button.
	if last_player_interaction > 0.0 and now - last_player_interaction < 2.5:
		return
	last_player_interaction = now
	_record_experience("player", "التقيت باللاعب وتحدثت معه", 0.10)
	memory_meetings += 1
	mood = clampf(mood + 0.12, 0.0, 1.0)
	trust = clampf(trust + (0.10 if personality != "shy" else 0.045), 0.0, 1.0)
	social_need = clampf(social_need - 0.28, 0.0, 1.0)
	curiosity = clampf(curiosity + 0.08, 0.0, 1.0)
	decision_reason = "تحدثت مع اللاعب وأتذكر اللقاء"
	memory_dirty = true
	_save_memory()
	_request_ai_thought()

func get_relationship_status() -> String:
	if memory_meetings <= 0:
		return "غريب"
	if trust >= 0.75:
		return "صديق مقرّب"
	if trust >= 0.45:
		return "صديق"
	if trust >= 0.18:
		return "معروف"
	return "وجه مألوف"

func _load_memory() -> void:
	if not is_instance_valid(memory_manager) or memory_id.is_empty():
		return
	var all_data: Dictionary = memory_manager.load_progress()
	var memories: Dictionary = all_data.get("mahdia_npc_memory", {})
	var memory: Dictionary = memories.get(memory_id, {})
	memory_meetings = maxi(0, int(memory.get("meetings", 0)))
	long_term_memories.clear()
	for entry in memory.get("episodic_memories", []):
		if entry is Dictionary:
			long_term_memories.append(entry.duplicate(true))
	learned_preferences = memory.get("preferences", {}).duplicate(true)
	stress = clampf(float(memory.get("stress", 0.0)), 0.0, 1.0)
	current_goal = str(memory.get("current_goal", "استكشاف الحي"))
	ai_thought = str(memory.get("ai_thought", "أراقب ما يحدث حولي"))
	confidence = clampf(float(memory.get("confidence", 0.5)), 0.0, 1.0)
	mood = clampf(float(memory.get("mood", 0.5)), 0.0, 1.0)
	trust = clampf(float(memory.get("trust", 0.0)), 0.0, 1.0)
	hunger = clampf(float(memory.get("hunger", 0.18)), 0.0, 1.0)
	energy = clampf(float(memory.get("energy", 0.82)), 0.0, 1.0)
	social_need = clampf(float(memory.get("social_need", 0.45)), 0.0, 1.0)
	curiosity = clampf(float(memory.get("curiosity", 0.55)), 0.0, 1.0)
	resident_relationships = memory.get("relationships", {}).duplicate(true)

func _save_memory() -> void:
	if not is_instance_valid(memory_manager) or memory_id.is_empty():
		return
	var all_data: Dictionary = memory_manager.load_progress()
	var memories: Dictionary = all_data.get("mahdia_npc_memory", {})
	memories[memory_id] = {"meetings": memory_meetings, "mood": mood, "trust": trust, "hunger": hunger, "energy": energy, "social_need": social_need, "curiosity": curiosity, "relationships": resident_relationships, "episodic_memories": long_term_memories, "preferences": learned_preferences, "stress": stress, "confidence": confidence, "current_goal": current_goal, "ai_thought": ai_thought}
	all_data["mahdia_npc_memory"] = memories
	var result: Error = memory_manager.save_progress(all_data)
	if result == OK:
		memory_dirty = false
	else:
		push_warning("Could not save resident memory: %s" % error_string(result))

func get_ai_context() -> Dictionary:
	return {
		"id": memory_id,
		"name": display_name,
		"personality": personality,
		"occupation": occupation,
		"mood": mood,
		"trust": trust,
		"hunger": hunger,
		"energy": energy,
		"social_need": social_need,
		"curiosity": curiosity,
		"relationships": resident_relationships.duplicate(true),
		"meetings": memory_meetings,
		"memories": long_term_memories.duplicate(true),
		"stress": stress,
		"confidence": confidence,
		"goal": current_goal,
		"reason": decision_reason,
		"last_thought": ai_thought
	}

func get_dialogue() -> String:
	var remembered := "أهلاً بك، لا أظن أننا التقينا من قبل."
	match get_relationship_status():
		"وجه مألوف":
			remembered = "أهلاً بعودتك، أراك مألوفاً وأتذكر لقاءنا."
		"معروف":
			remembered = "سعيد برؤيتك مجدداً، أتذكر لقاءاتنا السابقة."
		"صديق":
			remembered = "أهلاً بصديقي، يسعدني أن نلتقي من جديد."
		"صديق مقرّب":
			remembered = "يا لها من مفاجأة جميلة! من الرائع رؤيتك مجدداً."
	var hour := _current_hour()
	var greeting := "صباح الخير" if hour >= 5.0 and hour < 12.0 else "مساء الخير" if hour >= 17.0 else "أهلاً بك"
	if energy < 0.2:
		return greeting + "، " + remembered + " أشعر بالتعب وأحتاج إلى الراحة."
	if hunger > 0.78:
		return greeting + "، " + remembered + " أشعر بالجوع، سأبحث عن طعام."
	if stress > 0.72:
		return remembered + " يومي مزدحم قليلاً، أحتاج إلى استراحة."
	if ai_state == "working" or ai_state == "commuting":
		return greeting + "، " + remembered + " أنا في طريقي إلى عملي كـ%s." % occupation
	if ai_state == "socializing" and memory_meetings > 0 and personality != "curious":
		return remembered + " كنت أتحدث مع الجيران. كيف حالك؟"
	match personality:
		"shy":
			return greeting + ". " + remembered + " أنا خجول قليلاً، لكن تفضل."
		"busy":
			return greeting + "، أنا مشغول قليلاً بعملي، لكن يسعدني لقاؤك."
		"curious":
			return remembered + " هل سمعت آخر أخبار المهدية؟ أحب معرفة ما يحدث حولي."
		"grumpy":
			return remembered + " الشوارع مزدحمة اليوم، أتمنى أن يهدأ الجو قليلاً."
		_:
			return greeting + "! " + remembered + " يعطيك الصحة!"

func _player_decision() -> bool:
	if not is_instance_valid(player) or not player.is_inside_tree() or player.is_queued_for_deletion():
		return false
	var distance := global_position.distance_to(player.global_position)
	if distance > 8.0:
		return false
	match personality:
		"shy":
			if distance < 4.0:
				ai_state = "avoiding"
				target_position = global_position + (global_position - player.global_position).normalized() * 5.0
				return true
		"busy":
			if distance < 2.8:
				ai_state = "acknowledging"
				target_position = global_position
				return true
		_:
			if distance < 5.5:
				ai_state = "greeting"
				target_position = player.global_position + (global_position - player.global_position).normalized() * 1.7
				return true
	return false

func _avoid_obstacle(direction: Vector3, delta: float) -> Vector3:
	if direction.length_squared() < 0.01:
		return direction
	# Eight residents do not need eight raycasts every rendered frame.
	# Reuse the last steering result and refresh it four times per second.
	obstacle_check_elapsed += delta
	if obstacle_check_elapsed < 0.25:
		return obstacle_steering if obstacle_steering.length_squared() > 0.01 else direction
	obstacle_check_elapsed -= 0.25
	var origin := global_position + Vector3.UP * 0.8
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * 1.6)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		obstacle_steering = direction
		return direction
	var side := Vector3(-direction.z, 0, direction.x) * turn_bias
	obstacle_steering = (direction + side * 1.8).normalized()
	return obstacle_steering

func _avoid_resident_crowding(direction: Vector3) -> Vector3:
	if direction.length_squared() < 0.01:
		return direction
	# Spread resident scans across time to avoid synchronized group queries.
	crowd_check_elapsed += get_physics_process_delta_time()
	var scan_interval := 0.30 + float(posmod(personal_seed, 6)) * 0.035
	if crowd_check_elapsed < scan_interval:
		return direction
	crowd_check_elapsed -= scan_interval
	var separation := Vector3.ZERO
	var nearby_count := 0
	for resident in get_tree().get_nodes_in_group("mahdia_residents"):
		var resident_node := resident as Node3D
		if resident_node == null or resident_node == self or not is_instance_valid(resident_node):
			continue
		var offset: Vector3 = global_position - resident_node.global_position
		offset.y = 0.0
		var distance: float = offset.length()
		if distance > 0.05 and distance < 1.9:
			# Maintain a visible personal-space gap and increase repulsion at close range.
			var strength: float = pow((1.9 - distance) / 1.9, 1.35)
			separation += offset.normalized() * strength
			nearby_count += 1
	if nearby_count == 0 or separation.length_squared() < 0.001:
		crowd_steering = direction.normalized()
		return direction
	crowd_steering = (direction.normalized() + separation * 2.2).normalized()
	return crowd_steering

func _update_autonomous_decisions(delta: float) -> void:
	# Keep player reactions responsive while allowing residents enough time to
	# actually reach destinations before selecting a new daily goal.
	player_scan_elapsed += delta
	if player_scan_elapsed >= 0.75:
		player_scan_elapsed -= 0.75
		_player_decision()
	goal_refresh_elapsed += delta
	if goal_refresh_elapsed >= 30.0:
		goal_refresh_elapsed -= 30.0
		var player_nearby := is_instance_valid(player) and not player.is_queued_for_deletion() and global_position.distance_to(player.global_position) <= 8.0
		if not player_nearby:
			_choose_daily_goal(_current_hour())

# Distance-based simulation LOD: nearby residents stay responsive while
# distant residents use fewer physics/AI updates to protect mobile frame time.
var simulation_accumulator := 0.0
var simulation_interval := 0.033

func _physics_process(delta: float) -> void:
	var player_distance := INF
	if is_instance_valid(player) and player.is_inside_tree() and not player.is_queued_for_deletion():
		player_distance = global_position.distance_to(player.global_position)
	# 30 Hz near the player, 15 Hz in the mid-field, 10 Hz in the distance.
	# AI timers receive accumulated time, so daily needs and decisions do not slow down.
	if player_distance <= 18.0:
		simulation_interval = 0.033
	elif player_distance <= 45.0:
		simulation_interval = 0.066
	else:
		simulation_interval = 0.10
	simulation_accumulator += delta
	if simulation_accumulator < simulation_interval:
		return
	# Preserve elapsed simulation time instead of discarding it on slow frames.
	# Limit each catch-up step to avoid a large one-frame movement/physics spike.
	var step_delta := minf(simulation_accumulator, 0.25)
	simulation_accumulator -= step_delta
	_simulate_resident(step_delta)

func _simulate_resident(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	need_update_elapsed += delta
	if need_update_elapsed >= 1.0:
		need_update_elapsed -= 1.0
		_update_needs(1.0)
	social_scan_elapsed += delta
	if social_scan_elapsed >= 2.0:
		social_scan_elapsed -= 2.0
		_update_social_awareness()
	ai_think_elapsed += delta
	ai_request_cooldown = maxf(0.0, ai_request_cooldown - delta)
	if ai_think_elapsed >= ai_think_interval:
		ai_think_elapsed -= ai_think_interval
		_request_ai_thought()
	reflection_elapsed += delta
	memory_save_elapsed += delta
	if reflection_elapsed >= 15.0:
		reflection_elapsed -= 15.0
		_reflect_on_experiences()
	if memory_save_elapsed >= 45.0:
		memory_save_elapsed -= 45.0
		if memory_dirty:
			_save_memory()
	_update_autonomous_decisions(delta)
	if wait_time > 0.0:
		wait_time -= delta
		velocity.x = move_toward(velocity.x, 0.0, walk_speed * delta * 4.0)
		velocity.z = move_toward(velocity.z, 0.0, walk_speed * delta * 4.0)
		move_and_slide()
		_animate(delta, false)
		return
	var direction := target_position - global_position
	direction.y = 0
	if direction.length() < 0.65:
		if ai_state == "greeting" or ai_state == "acknowledging":
			ai_state = "socializing"
			wait_time = randf_range(2.0, 5.0)
		elif ai_state == "seeking_food":
			ai_state = "eating"
			decision_reason = "وصلت إلى مكان الطعام وأتناول وجبتي"
			wait_time = randf_range(5.0, 9.0)
		elif ai_state == "eating":
			_record_experience("food", "تناولت الطعام وشعرت بتحسن", 0.08)
			hunger = maxf(0.08, hunger - 0.68)
			decision_reason = "أنهيت وجبتي وأشعر بتحسن"
			_choose_daily_goal(_current_hour())
		elif ai_state == "commuting":
			_record_experience("work", "وصلت إلى عملي", 0.025)
			ai_state = "working"
			wait_time = randf_range(8.0, 16.0)
		elif ai_state == "going_home":
			ai_state = "resting"
			wait_time = randf_range(5.0, 12.0)
		else:
			if ai_state == "wandering":
				_record_experience("explore", "استكشفت جزءاً جديداً من الحي", 0.035)
			_choose_target()
		velocity.x = move_toward(velocity.x, 0.0, walk_speed * delta * 4.0)
		velocity.z = move_toward(velocity.z, 0.0, walk_speed * delta * 4.0)
		move_and_slide()
		_animate(delta, false)
		return
	direction = _avoid_obstacle(direction.normalized(), delta)
	direction = _avoid_resident_crowding(direction)
	var pace := walk_speed * (0.72 if ai_state == "avoiding" else 1.0)
	# Residents accelerate and brake like people instead of snapping to a fixed velocity.
	velocity.x = move_toward(velocity.x, direction.x * pace, delta * 3.2)
	velocity.z = move_toward(velocity.z, direction.z * pace, delta * 3.2)
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), 1.0 - exp(-4.2 * delta))
	move_and_slide()
	_animate(delta, true, pace)

func _cache_imported_bones() -> void:
	imported_bones.clear()
	if not is_instance_valid(imported_skeleton):
		return
	var skeleton := imported_skeleton
	for bone_index in range(skeleton.get_bone_count()):
		var bone_name := skeleton.get_bone_name(bone_index).to_lower().replace("mixamorig:", "").replace("_", "").replace(" ", "")
		# Support both Mixamo-style names and the Bip01 naming used by the shipped GLBs.
		if bone_name.contains("lupperarm") or bone_name.ends_with("leftarm") and not bone_name.contains("fore"):
			imported_bones["left_arm"] = bone_index
		elif bone_name.contains("rupperarm") or bone_name.ends_with("rightarm") and not bone_name.contains("fore"):
			imported_bones["right_arm"] = bone_index
		elif bone_name.contains("lforearm") or bone_name.ends_with("leftforearm"):
			imported_bones["left_forearm"] = bone_index
		elif bone_name.contains("rforearm") or bone_name.ends_with("rightforearm"):
			imported_bones["right_forearm"] = bone_index
		elif bone_name.contains("lthigh") or bone_name.ends_with("leftupleg"):
			imported_bones["left_leg"] = bone_index
		elif bone_name.contains("rthigh") or bone_name.ends_with("rightupleg"):
			imported_bones["right_leg"] = bone_index
		elif bone_name.contains("lcalf") or bone_name.ends_with("leftleg"):
			imported_bones["left_knee"] = bone_index
		elif bone_name.contains("rcalf") or bone_name.ends_with("rightleg"):
			imported_bones["right_knee"] = bone_index
		elif bone_name.contains("lclavicle"):
			imported_bones["left_clavicle"] = bone_index
		elif bone_name.contains("rclavicle"):
			imported_bones["right_clavicle"] = bone_index
		elif bone_name.contains("lhand") or bone_name.ends_with("lefthand"):
			imported_bones["left_hand"] = bone_index
		elif bone_name.contains("rhand") or bone_name.ends_with("righthand"):
			imported_bones["right_hand"] = bone_index
		elif bone_name.contains("lfoot") or bone_name.ends_with("leftfoot"):
			imported_bones["left_foot"] = bone_index
		elif bone_name.contains("rfoot") or bone_name.ends_with("rightfoot"):
			imported_bones["right_foot"] = bone_index
		elif bone_name == "hips" or bone_name.ends_with("pelvis") or bone_name.ends_with("hip"):
			imported_bones["hips"] = bone_index
		elif bone_name.ends_with("spine1") or bone_name.ends_with("spine2"):
			if not imported_bones.has("spine"):
				imported_bones["spine"] = bone_index
		elif bone_name.ends_with("neck"):
			imported_bones["neck"] = bone_index
		elif bone_name.ends_with("head"):
			imported_bones["head"] = bone_index


func _fit_imported_character_model(model_instance: Node3D) -> bool:
	# Measure every mesh in model-local space so nested GLB transforms,
	# root rotation and non-zero authoring origins are included.
	var mesh_nodes := model_instance.find_children("*", "MeshInstance3D", true, false)
	var model_bounds := AABB()
	var has_bounds := false
	var inverse_root := model_instance.global_transform.affine_inverse()
	for node in mesh_nodes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var local_bounds := mesh_instance.get_aabb()
		if local_bounds.size.length_squared() < 0.0001:
			continue
		var relative_transform := inverse_root * mesh_instance.global_transform
		for corner_index in range(8):
			var corner := local_bounds.position + Vector3(
				local_bounds.size.x if (corner_index & 1) != 0 else 0.0,
				local_bounds.size.y if (corner_index & 2) != 0 else 0.0,
				local_bounds.size.z if (corner_index & 4) != 0 else 0.0
			)
			var point_in_model := relative_transform * corner
			if not has_bounds:
				model_bounds = AABB(point_in_model, Vector3.ZERO)
				has_bounds = true
			else:
				model_bounds = model_bounds.expand(point_in_model)
	if not has_bounds or model_bounds.size.y < 0.25:
		return false
	var fit_scale := 1.72 / model_bounds.size.y
	model_instance.scale = model_instance.scale * fit_scale
	model_instance.position.y -= model_bounds.position.y * fit_scale
	print("MAHDIA_RESIDENT_FIT height=", snappedf(model_bounds.size.y, 0.01), " scale=", snappedf(fit_scale, 0.001), " floor_offset=", snappedf(model_instance.position.y, 0.01))
	return true


func _correct_imported_model_orientation(model_instance: Node3D) -> bool:
	# Some third-party GLB rigs are authored with their local vertical axis
	# inverted. Detect this from the skeleton rest pose instead of applying a
	# blind 180-degree rotation to every resident model.
	if not is_instance_valid(imported_skeleton):
		return false
	if not imported_bones.has("head") or not imported_bones.has("hips"):
		push_warning("Resident rig has no head/hips pair; rejecting unverified imported model.")
		return false
	var head_index := int(imported_bones["head"])
	var hips_index := int(imported_bones["hips"])
	# Rebuild skeleton-space rest transforms from local bone rests. Some GLB
	# imports expose zeroed global-rest origins, which would silently skip a
	# required correction for an upside-down resident.
	var head_rest := Transform3D.IDENTITY
	var parent_index := head_index
	while parent_index >= 0:
		head_rest = imported_skeleton.get_bone_rest(parent_index) * head_rest
		parent_index = imported_skeleton.get_bone_parent(parent_index)
	var hips_rest := Transform3D.IDENTITY
	parent_index = hips_index
	while parent_index >= 0:
		hips_rest = imported_skeleton.get_bone_rest(parent_index) * hips_rest
		parent_index = imported_skeleton.get_bone_parent(parent_index)
	# Bone rest positions are expressed in Skeleton3D-local space. Convert them
	# through the complete imported node hierarchy before comparing vertical axes;
	# ignoring a rotated/scaled Skeleton3D parent can misclassify an upright rig.
	var skeleton_to_model := model_instance.global_transform.affine_inverse() * imported_skeleton.global_transform
	var head_model_position: Vector3 = skeleton_to_model * head_rest.origin
	var hips_model_position: Vector3 = skeleton_to_model * hips_rest.origin
	var head_height := head_model_position.y
	var hips_height := hips_model_position.y
	if absf(head_height - hips_height) <= 0.05:
		push_warning("Resident rig orientation is ambiguous; rejecting imported model.")
		return false
	if head_height + 0.15 < hips_height:
		# Rotate around the hips in model-local space, keeping the feet near ground.
		var hip_pivot := hips_model_position
		var flip_basis := Basis(Vector3.BACK, PI)
		model_instance.position += hip_pivot - flip_basis * hip_pivot
		model_instance.rotation.z += PI
		print("MAHDIA_IMPORTED_ORIENTATION_CORRECTED head_y=", snappedf(head_height, 0.01), " hips_y=", snappedf(hips_height, 0.01), " pivot=", hip_pivot)
	else:
		print("MAHDIA_IMPORTED_ORIENTATION_OK head_y=", snappedf(head_height, 0.01), " hips_y=", snappedf(hips_height, 0.01))
	return true


func _pose_imported_bone(key: String, angle: float) -> void:
	if not is_instance_valid(imported_skeleton) or not imported_bones.has(key):
		return
	var bone_index := int(imported_bones[key])
	var inverse_rest := imported_skeleton.get_bone_global_rest(bone_index).basis.inverse()
	var pose_rotation := Quaternion.IDENTITY
	if key == "left_arm" or key == "right_arm":
		# Bip01 resident models are exported in a T-pose. Rest the upper arms
		# beside the torso, then layer gait/talking gestures over that pose.
		var drop_axis := (inverse_rest * Vector3.BACK).normalized()
		var swing_axis := (inverse_rest * Vector3.UP).normalized()
		# Correct the Bip01 shoulder-roll direction so residents rest their
		# arms naturally beside the torso instead of holding a raised V-pose.
		var drop_angle := -1.20 if key == "left_arm" else 1.20
		pose_rotation = Quaternion(drop_axis, drop_angle) * Quaternion(swing_axis, angle)
	elif key == "head" or key == "neck":
		var head_axis := (inverse_rest * Vector3.UP).normalized()
		pose_rotation = Quaternion(head_axis, angle)
	elif key == "spine":
		var spine_axis := (inverse_rest * Vector3.FORWARD).normalized()
		pose_rotation = Quaternion(spine_axis, angle)
	elif key.ends_with("clavicle"):
		var clavicle_axis := (inverse_rest * Vector3.BACK).normalized()
		pose_rotation = Quaternion(clavicle_axis, angle)
	else:
		var limb_axis := (inverse_rest * Vector3.RIGHT).normalized()
		pose_rotation = Quaternion(limb_axis, angle)
	imported_skeleton.set_bone_pose_rotation(bone_index, pose_rotation)


func _animate_imported_character(delta: float, moving: bool, pace: float, conversational: bool) -> void:
	idle_phase += delta
	# Imported rigs bypass the procedural fallback below, so advance their gait
	# clock here; otherwise sin(clock) stays frozen and residents never walk.
	if moving:
		clock += delta
	var requested_clip := "walk" if moving else "talk" if conversational else "idle"
	var clip_playing := _play_imported_animation(requested_clip)
	if clip_playing:
		imported_animation_player.speed_scale = clampf(pace / maxf(walk_speed, 0.1), 0.72, 1.28) if moving else 1.0
	elif is_instance_valid(imported_skeleton):
		# No matching authored clip? Stop any unrelated clip and use the
		# rig-aware gait below, so idle residents do not keep walking in place.
		if is_instance_valid(imported_animation_player) and imported_animation_player.is_playing():
			imported_animation_player.stop()
		var gait_rate := 4.8 + pace * 1.2
		var gait_phase := clock * gait_rate + float(personal_seed) * 0.11
		var gait := sin(gait_phase)
		var opposite_gait := sin(gait_phase + PI)
		# Slightly soften the swing at slow speeds to avoid a mechanical march.
		var pace_factor := clampf(pace / maxf(walk_speed, 0.1), 0.55, 1.25) if moving else 0.0
		var stride := 0.42 * pace_factor if moving else 0.0
		var arm_swing := 0.24 * pace_factor if moving else 0.0
		var personal_phase := float(personal_seed) * 0.73
		var talk := sin(idle_phase * 3.4 + personal_phase) * (0.13 if conversational else 0.025)
		var breathing := sin(idle_phase * 1.65 + personal_phase) * 0.018
		var shoulder_sway := sin(clock * 0.5 + personal_phase) * (0.035 if moving else 0.012)
		_pose_imported_bone("left_clavicle", shoulder_sway + talk * 0.16)
		_pose_imported_bone("right_clavicle", -shoulder_sway - talk * 0.16)
		_pose_imported_bone("spine", breathing + (sin(clock) * 0.035 if moving else 0.0))
		_pose_imported_bone("neck", sin(idle_phase * 0.62 + personal_phase) * 0.018)
		_pose_imported_bone("left_arm", gait * arm_swing + talk + shoulder_sway)
		_pose_imported_bone("right_arm", -gait * arm_swing - talk - shoulder_sway)
		_pose_imported_bone("left_forearm", -0.10 - maxf(0.0, gait * arm_swing) * 0.16 + (0.12 if conversational else 0.0))
		_pose_imported_bone("right_forearm", -0.10 - maxf(0.0, -gait * arm_swing) * 0.16 - (0.12 if conversational else 0.0))
		_pose_imported_bone("left_hand", sin(clock * 1.1 + personal_phase) * (0.08 if moving else 0.025))
		_pose_imported_bone("right_hand", -sin(clock * 1.1 + personal_phase) * (0.08 if moving else 0.025))
		_pose_imported_bone("left_leg", -gait * stride * 1.08)
		_pose_imported_bone("right_leg", -opposite_gait * stride * 1.08)
		# Knees flex during swing and relax during stance for a less rigid gait.
		_pose_imported_bone("left_knee", maxf(0.0, gait) * stride * 0.95)
		_pose_imported_bone("right_knee", maxf(0.0, opposite_gait) * stride * 0.95)
		# Gentle toe-off and landing counter-rotation at the ankles.
		_pose_imported_bone("left_foot", -gait * stride * 0.22)
		_pose_imported_bone("right_foot", -opposite_gait * stride * 0.22)
		# Counter-rotate the upper body slightly to balance the alternating hips.
		_pose_imported_bone("spine", breathing - gait * (0.025 if moving else 0.0))
		_pose_imported_bone("head", sin(idle_phase * 0.7 + personal_phase) * 0.025)
	if moving and not imported_gait_verified and clock >= 0.35:
		imported_gait_verified = true
		var gait_mode := "animation_player" if clip_playing else "procedural_bones"
		var left_leg_pose := imported_skeleton.get_bone_pose_rotation(int(imported_bones["left_leg"])) if is_instance_valid(imported_skeleton) and imported_bones.has("left_leg") else Quaternion.IDENTITY
		var right_leg_pose := imported_skeleton.get_bone_pose_rotation(int(imported_bones["right_leg"])) if is_instance_valid(imported_skeleton) and imported_bones.has("right_leg") else Quaternion.IDENTITY
		print("MAHDIA_IMPORTED_GAIT_ACTIVE mode=", gait_mode, " clock=", snappedf(clock, 0.01), " left_leg_pose=", left_leg_pose, " right_leg_pose=", right_leg_pose)
	if is_instance_valid(visual_root):
		var bob := absf(sin(clock)) * 0.012 if moving else sin(idle_phase * 1.35 + float(personal_seed)) * 0.004
		visual_root.position.y = lerpf(visual_root.position.y, bob, delta * 4.0)


func _animate(delta: float, moving: bool, pace: float = 0.0) -> void:
	var conversational := ai_state == "socializing" or ai_state == "greeting" or ai_state == "acknowledging"
	if imported_model_loaded:
		_animate_imported_character(delta, moving, pace, conversational)
		return
	if not is_instance_valid(left_arm) or not is_instance_valid(right_arm) or not is_instance_valid(left_leg) or not is_instance_valid(right_leg):
		return
	if moving:
		# Individual stride rhythm and gait amplitude for each resident.
		var gait_rate := 4.8 + pace * 1.35 + float(posmod(personal_seed, 5)) * 0.11
		clock += delta * gait_rate
		var stride := 0.27 + float(posmod(personal_seed * 3, 6)) * 0.018
		var swing := sin(clock) * stride
		left_arm.rotation.x = swing
		right_arm.rotation.x = -swing * (0.92 + turn_bias * 0.035)
		left_leg.rotation.x = -swing * 1.12
		right_leg.rotation.x = swing * 1.12
		if is_instance_valid(left_elbow): left_elbow.rotation.x = -0.12 - maxf(0.0, swing) * 0.30
		if is_instance_valid(right_elbow): right_elbow.rotation.x = -0.12 + minf(0.0, swing) * 0.30
		if is_instance_valid(left_knee): left_knee.rotation.x = maxf(0.0, swing) * 0.48
		if is_instance_valid(right_knee): right_knee.rotation.x = maxf(0.0, -swing) * 0.48
		left_arm.rotation.z = lerpf(left_arm.rotation.z, -0.035, delta * 2.5)
		right_arm.rotation.z = lerpf(right_arm.rotation.z, 0.035, delta * 2.5)
	else:
		idle_phase += delta
		var working := ai_state == "working"
		var eating := ai_state == "eating"
		var resting := ai_state == "resting"
		var gesture := sin(idle_phase * 2.1 + float(personal_seed)) * (0.10 if conversational else 0.025)
		var work_motion := sin(idle_phase * 3.2 + float(personal_seed)) * 0.11 if working else 0.0
		var talk_left := 0.0
		var talk_right := 0.0
		if conversational:
			conversation_gesture_elapsed += delta
			if conversation_gesture_elapsed >= 1.35:
				conversation_gesture_elapsed = 0.0
				conversation_gesture_side *= -1.0
			var talk_amount := sin(idle_phase * 3.8 + float(personal_seed)) * 0.12
			talk_left = maxf(0.0, conversation_gesture_side) * (0.42 + talk_amount)
			talk_right = maxf(0.0, -conversation_gesture_side) * (0.42 + talk_amount)
		left_arm.rotation.x = lerpf(left_arm.rotation.x, gesture + work_motion - talk_left, delta * (4.2 if conversational else 3.0))
		var right_pose := -gesture * 0.7 - 0.62 if eating else -gesture * 0.7 + work_motion - talk_right
		right_arm.rotation.x = lerpf(right_arm.rotation.x, right_pose, delta * (4.0 if conversational or working or eating else 3.0))
		left_arm.rotation.z = lerpf(left_arm.rotation.z, -0.10 if conversational else -0.035 if working else 0.0, delta * 2.5)
		right_arm.rotation.z = lerpf(right_arm.rotation.z, 0.10 if conversational else 0.035 if working else 0.0, delta * 2.5)
		if is_instance_valid(left_elbow):
			left_elbow.rotation.x = lerpf(left_elbow.rotation.x, -0.12 if working else 0.0, delta * 3.0)
		if is_instance_valid(right_elbow):
			right_elbow.rotation.x = lerpf(right_elbow.rotation.x, -0.38 if eating else -0.12 if working else 0.0, delta * 3.0)
		if is_instance_valid(body_visual):
			var posture := 0.055 if resting else -0.025 if working else 0.0
			body_visual.rotation.x = lerpf(body_visual.rotation.x, posture + sin(idle_phase * 0.8 + float(personal_seed)) * 0.008, delta * 2.0)
		left_leg.rotation.x = lerpf(left_leg.rotation.x, 0.0, delta * 5.0)
		right_leg.rotation.x = lerpf(right_leg.rotation.x, 0.0, delta * 5.0)
		if is_instance_valid(left_elbow): left_elbow.rotation.x = lerpf(left_elbow.rotation.x, -0.08 if conversational else 0.0, delta * 3.0)
		if is_instance_valid(right_elbow): right_elbow.rotation.x = lerpf(right_elbow.rotation.x, -0.08 if conversational else 0.0, delta * 3.0)
		if is_instance_valid(left_knee): left_knee.rotation.x = lerpf(left_knee.rotation.x, 0.0, delta * 5.0)
		if is_instance_valid(right_knee): right_knee.rotation.x = lerpf(right_knee.rotation.x, 0.0, delta * 5.0)
	# Subtle breathing keeps a standing resident from looking frozen.
	if is_instance_valid(body_visual):
		body_visual.scale.y = 1.0 + sin(idle_phase * 1.65 + float(personal_seed)) * 0.012
	if is_instance_valid(head_visual):
		var look_target := Vector3.ZERO
		if is_instance_valid(player) and global_position.distance_to(player.global_position) < 6.0:
			var toward_player := (player.global_position - global_position).normalized()
			look_target.y = clampf(atan2(-toward_player.x, -toward_player.z) - rotation.y, -0.42, 0.42)
		elif ai_state == "socializing":
			var conversation_partner := _nearest_resident(5.5)
			if is_instance_valid(conversation_partner):
				var toward_partner := (conversation_partner.global_position - global_position).normalized()
				look_target.y = clampf(atan2(-toward_partner.x, -toward_partner.z) - rotation.y, -0.48, 0.48)
			else:
				look_target.y = sin(idle_phase * 0.34 + float(personal_seed)) * 0.10
		else:
			look_target.y = sin(idle_phase * 0.34 + float(personal_seed)) * 0.10
		expression_phase += delta
		var curious_look := sin(expression_phase * 0.73 + float(personal_seed)) * 0.035
		head_visual.rotation.y = lerp_angle(head_visual.rotation.y, look_target.y + curious_look, 1.0 - exp(-2.2 * delta))
		var head_tilt := 0.035 if personality == "curious" else -0.018 if personality == "shy" else 0.0
		head_visual.rotation.x = lerpf(head_visual.rotation.x, sin(idle_phase * 0.55) * 0.025 + head_tilt, delta * 2.0)
		if is_instance_valid(brow_left) and is_instance_valid(brow_right):
			var concern := clampf(stress * 0.12, 0.0, 0.09)
			var friendly_lift := 0.025 if personality == "friendly" and mood > 0.55 else 0.0
			brow_left.rotation.z = lerpf(brow_left.rotation.z, deg_to_rad(-7.0) - concern + friendly_lift, delta * 2.4)
			brow_right.rotation.z = lerpf(brow_right.rotation.z, deg_to_rad(7.0) + concern - friendly_lift, delta * 2.4)
		if is_instance_valid(mouth_visual):
			var smile := clampf((mood - 0.45) * 0.07, -0.025, 0.025)
			var fatigue_drop := 0.012 if energy < 0.2 else 0.0
			mouth_visual.position.y = lerpf(mouth_visual.position.y, -0.105 + smile - fatigue_drop, delta * 2.0)
			mouth_visual.scale.x = lerpf(mouth_visual.scale.x, 1.0 + (0.16 if conversational else 0.0), delta * 3.0)
		var eye_tension := clampf(stress * 0.12 + (0.06 if energy < 0.18 else 0.0), 0.0, 0.16)
		for eye in [eye_white_left, eye_white_right, eye_left, eye_right]:
			if is_instance_valid(eye):
				eye.scale.y = lerpf(eye.scale.y, 1.0 - eye_tension, delta * 2.5)
	if is_instance_valid(visual_root):
		var bob := (absf(sin(clock)) * 0.025) if moving else sin(idle_phase * 1.35 + float(personal_seed)) * 0.008
		visual_root.position.y = lerpf(visual_root.position.y, bob, delta * 5.0)
		var lean := 0.035 if ai_state == "socializing" or ai_state == "greeting" else -0.025 if ai_state == "resting" else 0.0
		visual_root.rotation.x = lerpf(visual_root.rotation.x, lean + (sin(clock) * 0.018 if moving else 0.0), delta * 3.0)
		if ai_state == "socializing":
			var partner := _nearest_resident(5.5)
			if is_instance_valid(partner):
				var to_partner := partner.global_position - global_position
				to_partner.y = 0.0
				if to_partner.length_squared() > 0.01:
					var desired_yaw := atan2(-to_partner.x, -to_partner.z) - rotation.y
					visual_root.rotation.y = lerp_angle(visual_root.rotation.y, clampf(desired_yaw, -0.65, 0.65), 1.0 - exp(-2.8 * delta))
		else:
			visual_root.rotation.y = lerp_angle(visual_root.rotation.y, 0.0, 1.0 - exp(-2.0 * delta))
	# Residents blink at slightly different natural intervals rather than staring continuously.
	blink_timer -= delta
	if blink_timer <= 0.0:
		blink_timer = randf_range(2.1, 5.2)
		if is_instance_valid(eye_left) and is_instance_valid(eye_right):
			eye_left.scale.y = 0.12
			eye_right.scale.y = 0.12
		if is_instance_valid(eye_white_left): eye_white_left.scale.y = 0.12
		if is_instance_valid(eye_white_right): eye_white_right.scale.y = 0.12
	else:
		if is_instance_valid(eye_left): eye_left.scale.y = move_toward(eye_left.scale.y, 1.0, delta * 12.0)
		if is_instance_valid(eye_right): eye_right.scale.y = move_toward(eye_right.scale.y, 1.0, delta * 12.0)
		if is_instance_valid(eye_white_left): eye_white_left.scale.y = move_toward(eye_white_left.scale.y, 1.0, delta * 12.0)
		if is_instance_valid(eye_white_right): eye_white_right.scale.y = move_toward(eye_white_right.scale.y, 1.0, delta * 12.0)
