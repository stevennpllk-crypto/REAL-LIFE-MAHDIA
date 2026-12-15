extends Node3D
class_name OSMWorldImporter

# Renders normalized OpenStreetMap features from tools/fetch_mahdia_osm.py.
# This is a visual import layer. Chunk streaming and collision generation are
# intentionally separate so large datasets do not create thousands of bodies.

const EXPECTED_SCHEMA := "mahdia-osm-world"
const EXPECTED_VERSION := 1

var last_error := ""
var stats := {"buildings": 0, "roads": 0, "green_spaces": 0, "water": 0, "waterways": 0, "ignored": 0}
var imported_meshes: Array[MeshInstance3D] = []
var imported_colliders: Array[StaticBody3D] = []
@export var generate_static_collision := true
var vertex_counts := {"buildings": 0, "roads": 0, "green_spaces": 0, "water": 0, "waterways": 0}

func load_world(path: String) -> bool:
	clear_world()
	last_error = ""
	if not FileAccess.file_exists(path):
		last_error = "World data file does not exist: " + path
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		last_error = "World data root must be a JSON object"
		return false
	var data: Dictionary = parsed
	if str(data.get("schema", "")) != EXPECTED_SCHEMA or int(data.get("schema_version", -1)) != EXPECTED_VERSION:
		last_error = "Unsupported world data schema or version"
		return false
	var features: Variant = data.get("features", [])
	if not features is Array:
		last_error = "World data features must be an array"
		return false

	return load_features(features)

func load_features(features: Array) -> bool:
	clear_world()
	last_error = ""
	var building_tool := SurfaceTool.new()
	var road_tool := SurfaceTool.new()
	var green_tool := SurfaceTool.new()
	var water_tool := SurfaceTool.new()
	var waterway_tool := SurfaceTool.new()
	building_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	road_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	green_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	water_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	waterway_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for key in stats.keys():
		stats[key] = 0
	for key in vertex_counts.keys():
		vertex_counts[key] = 0

	for feature_value in features:
		if not feature_value is Dictionary:
			stats["ignored"] += 1
			continue
		var feature: Dictionary = feature_value
		var points := _read_points(feature.get("coordinates_m", []))
		var kind := str(feature.get("kind", ""))
		match kind:
			"building":
				if points.size() < 3:
					stats["ignored"] += 1
					continue
				var height := clampf(float(feature.get("height_m", 6.0)), 2.5, 120.0)
				_append_building(building_tool, points, height, _building_color(feature.get("tags", {})))
				stats["buildings"] += 1
			"road":
				if points.size() < 2:
					stats["ignored"] += 1
					continue
				var width := clampf(float(feature.get("width_m", 6.0)), 1.5, 24.0)
				_append_road(road_tool, points, width, Color(0.105, 0.115, 0.12), "roads")
				stats["roads"] += 1
			"green_space":
				if points.size() < 3:
					stats["ignored"] += 1
					continue
				_append_flat_polygon(green_tool, points, 0.035, Color(0.24, 0.38, 0.20), "green_spaces")
				stats["green_spaces"] += 1
			"water":
				if points.size() < 3:
					stats["ignored"] += 1
					continue
				_append_flat_polygon(water_tool, points, -0.08, Color(0.12, 0.38, 0.56, 0.78), "water")
				stats["water"] += 1
			"waterway":
				if points.size() < 2:
					stats["ignored"] += 1
					continue
				_append_road(waterway_tool, points, 2.0, Color(0.12, 0.38, 0.56, 0.78), "waterways")
				stats["waterways"] += 1
			_:
				stats["ignored"] += 1

	_add_surface(building_tool, "OSM_Buildings", _make_material(Color.WHITE, 0.94), vertex_counts["buildings"])
	_add_surface(road_tool, "OSM_Roads", _make_material(Color(0.105, 0.115, 0.12), 0.98), vertex_counts["roads"])
	_add_surface(green_tool, "OSM_GreenSpaces", _make_material(Color(0.24, 0.38, 0.20), 0.92), vertex_counts["green_spaces"])
	_add_surface(water_tool, "OSM_Water", _make_water_material(), vertex_counts["water"])
	_add_surface(waterway_tool, "OSM_Waterways", _make_water_material(), vertex_counts["waterways"])
	return true

func clear_world() -> void:
	for mesh_instance in imported_meshes:
		if is_instance_valid(mesh_instance):
			remove_child(mesh_instance)
			mesh_instance.queue_free()
	imported_meshes.clear()
	for body in imported_colliders:
		if is_instance_valid(body):
			remove_child(body)
			body.queue_free()
	imported_colliders.clear()

func get_stats() -> Dictionary:
	return stats.duplicate(true)

func get_attribution() -> String:
	return "© OpenStreetMap contributors — ODbL 1.0"

func _read_points(raw: Variant) -> PackedVector2Array:
	var points := PackedVector2Array()
	if not raw is Array:
		return points
	for value in raw:
		if not value is Array or value.size() < 2:
			continue
		var east := float(value[0])
		var north := float(value[1])
		if is_finite(east) and is_finite(north):
			points.append(Vector2(east, north))
	if points.size() >= 4 and points[0].distance_to(points[points.size() - 1]) < 0.01:
		points.remove_at(points.size() - 1)
	return points

func _world_point(point: Vector2, elevation: float) -> Vector3:
	return Vector3(point.x, elevation, -point.y)

func _append_building(tool: SurfaceTool, points: PackedVector2Array, height: float, color: Color) -> void:
	var triangles := Geometry2D.triangulate_polygon(points)
	for index in range(0, triangles.size(), 3):
		tool.set_color(color.lightened(0.035))
		tool.add_vertex(_world_point(points[triangles[index]], height))
		tool.add_vertex(_world_point(points[triangles[index + 1]], height))
		tool.add_vertex(_world_point(points[triangles[index + 2]], height))
	for index in range(points.size()):
		var next_index := (index + 1) % points.size()
		var a := _world_point(points[index], 0.0)
		var b := _world_point(points[next_index], 0.0)
		var c := _world_point(points[next_index], height)
		var d := _world_point(points[index], height)
		tool.set_color(color.darkened(0.08))
		tool.add_vertex(a)
		tool.add_vertex(c)
		tool.add_vertex(b)
		tool.add_vertex(a)
		tool.add_vertex(d)
		tool.add_vertex(c)
		vertex_counts["buildings"] += 6

func _append_flat_polygon(tool: SurfaceTool, points: PackedVector2Array, elevation: float, color: Color, counter_key: String) -> void:
	var triangles := Geometry2D.triangulate_polygon(points)
	for index in range(0, triangles.size(), 3):
		tool.set_color(color)
		tool.add_vertex(_world_point(points[triangles[index]], elevation))
		tool.add_vertex(_world_point(points[triangles[index + 1]], elevation))
		tool.add_vertex(_world_point(points[triangles[index + 2]], elevation))
		vertex_counts[counter_key] += 3

func _append_road(tool: SurfaceTool, points: PackedVector2Array, width: float, color: Color, counter_key: String) -> void:
	var half_width := width * 0.5
	for index in range(points.size() - 1):
		var start := points[index]
		var finish := points[index + 1]
		var direction := finish - start
		if direction.length_squared() < 0.0001:
			continue
		var side := Vector2(-direction.y, direction.x).normalized() * half_width
		var a := _world_point(start + side, 0.045)
		var b := _world_point(start - side, 0.045)
		var c := _world_point(finish - side, 0.045)
		var d := _world_point(finish + side, 0.045)
		tool.set_color(color)
		tool.add_vertex(a)
		tool.add_vertex(b)
		tool.add_vertex(c)
		tool.add_vertex(a)
		tool.add_vertex(c)
		tool.add_vertex(d)
		vertex_counts[counter_key] += 6

func _add_surface(tool: SurfaceTool, node_name: String, material: Material, vertex_count: int) -> void:
	if vertex_count <= 0:
		return
	tool.generate_normals()
	var mesh := tool.commit()
	if mesh == null:
		return
	if mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.material_override = material
	add_child(instance)
	imported_meshes.append(instance)
	# Buildings and roads are static world geometry. One concave collider per
	# batched mesh avoids creating a physics body for every OSM feature.
	if generate_static_collision and (node_name == "OSM_Buildings" or node_name == "OSM_Roads"):
		var collision_shape := mesh.create_trimesh_shape()
		if collision_shape != null:
			var body := StaticBody3D.new()
			body.name = node_name + "_Collision"
			var shape_node := CollisionShape3D.new()
			shape_node.shape = collision_shape
			body.add_child(shape_node)
			add_child(body)
			imported_colliders.append(body)

func _make_material(tint: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.vertex_color_use_as_albedo = true
	material.roughness = roughness
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _make_water_material() -> StandardMaterial3D:
	var material := _make_material(Color.WHITE, 0.24)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 1.0, 1.0, 0.78)
	return material

func _building_color(raw_tags: Variant) -> Color:
	# Apply only explicit valid OSM hex facade colours; otherwise use a neutral fallback.
	if raw_tags is Dictionary:
		var tags: Dictionary = raw_tags
		var value := str(tags.get("building:colour", tags.get("building:color", ""))).strip_edges()
		if value.begins_with("#") and (value.length() == 7 or value.length() == 9):
			return Color.from_string(value, Color(0.82, 0.79, 0.72))
	return Color(0.82, 0.79, 0.72)
