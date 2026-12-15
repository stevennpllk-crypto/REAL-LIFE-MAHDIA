extends Node3D
class_name OSMWorldChunkStreamer

# Streams normalized OSM features around the player. Coordinates are local
# metres: east maps to Godot X and north maps to Godot -Z.
const IMPORTER_SCRIPT = preload("res://scripts/osm_world_importer.gd")
const EXPECTED_SCHEMA := "mahdia-osm-world"
const EXPECTED_VERSION := 1

@export_range(64, 1024, 64) var chunk_size_m := 256.0
@export_range(0, 4, 1) var chunk_radius := 1
@export var refresh_distance_m := 48.0

var target: Node3D
var chunk_features: Dictionary = {}
var active_chunks: Dictionary = {}
var last_center := Vector2i(-999999, -999999)
var last_refresh_position := Vector3.ZERO
var last_error := ""
var total_feature_count := 0

func configure(player: Node3D, json_path: String) -> bool:
	target = player
	if not load_dataset(json_path):
		return false
	refresh_now()
	return true

func load_dataset(json_path: String) -> bool:
	clear_streamed_chunks()
	chunk_features.clear()
	last_error = ""
	total_feature_count = 0
	if not FileAccess.file_exists(json_path):
		last_error = "OSM dataset not found: " + json_path
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not parsed is Dictionary:
		last_error = "OSM dataset root must be an object"
		return false
	var data: Dictionary = parsed
	if str(data.get("schema", "")) != EXPECTED_SCHEMA or int(data.get("schema_version", -1)) != EXPECTED_VERSION:
		last_error = "Unsupported OSM dataset schema"
		return false
	var features: Variant = data.get("features", [])
	if not features is Array:
		last_error = "OSM features must be an array"
		return false
	for value in features:
		if not value is Dictionary:
			continue
		var points: Variant = value.get("coordinates_m", [])
		if not points is Array or points.is_empty():
			continue
		var kind := str(value.get("kind", ""))
		if kind == "road" or kind == "waterway":
			_add_linear_feature_to_chunks(value, points)
		else:
			var sum := Vector2.ZERO
			var valid_count := 0
			for point in points:
				if not point is Array or point.size() < 2:
					continue
				var east := float(point[0])
				var north := float(point[1])
				if not is_finite(east) or not is_finite(north):
					continue
				sum += Vector2(east, north)
				valid_count += 1
			if valid_count == 0:
				continue
			var center := sum / float(valid_count)
			var cell := Vector2i(floori(center.x / chunk_size_m), floori(center.y / chunk_size_m))
			_append_feature_to_cell(value, cell)
		total_feature_count += 1
	return true


# Linear features are split at chunk boundaries so a long road or waterway
# remains visible as the player moves between cells. Polygon features stay
# assigned by centroid to avoid rendering duplicate buildings in adjacent cells.
func _add_linear_feature_to_chunks(feature: Dictionary, raw_points: Array) -> void:
	var points := PackedVector2Array()
	for point in raw_points:
		if point is Array and point.size() >= 2:
			var east := float(point[0])
			var north := float(point[1])
			if is_finite(east) and is_finite(north):
				points.append(Vector2(east, north))
	if points.size() < 2:
		return
	for segment_index in range(points.size() - 1):
		var a := points[segment_index]
		var b := points[segment_index + 1]
		var min_cell_x := floori(minf(a.x, b.x) / chunk_size_m)
		var max_cell_x := floori(maxf(a.x, b.x) / chunk_size_m)
		var min_cell_y := floori(minf(a.y, b.y) / chunk_size_m)
		var max_cell_y := floori(maxf(a.y, b.y) / chunk_size_m)
		for cell_y in range(min_cell_y, max_cell_y + 1):
			for cell_x in range(min_cell_x, max_cell_x + 1):
				var cell := Vector2i(cell_x, cell_y)
				var clipped := _clip_segment_to_cell(a, b, cell)
				if clipped.size() != 2:
					continue
				var piece := feature.duplicate(true)
				piece["coordinates_m"] = [
					[clipped[0].x, clipped[0].y],
					[clipped[1].x, clipped[1].y]
				]
				_append_feature_to_cell(piece, cell)

func _append_feature_to_cell(feature: Dictionary, cell: Vector2i) -> void:
	var key := _cell_key(cell)
	if not chunk_features.has(key):
		chunk_features[key] = []
	chunk_features[key].append(feature)

# Liang-Barsky segment/rectangle clipping in local east/north metres.
func _clip_segment_to_cell(a: Vector2, b: Vector2, cell: Vector2i) -> Array:
	var min_x := float(cell.x) * chunk_size_m
	var max_x := min_x + chunk_size_m
	var min_y := float(cell.y) * chunk_size_m
	var max_y := min_y + chunk_size_m
	var delta := b - a
	var p_values := [-delta.x, delta.x, -delta.y, delta.y]
	var q_values := [a.x - min_x, max_x - a.x, a.y - min_y, max_y - a.y]
	var t_min := 0.0
	var t_max := 1.0
	for index in range(4):
		var p := float(p_values[index])
		var q := float(q_values[index])
		if absf(p) < 0.000001:
			if q < 0.0:
				return []
			continue
		var ratio := q / p
		if p < 0.0:
			t_min = maxf(t_min, ratio)
		else:
			t_max = minf(t_max, ratio)
		if t_min > t_max:
			return []
	if (t_max - t_min) * delta.length() < 0.001:
		return []
	return [a + delta * t_min, a + delta * t_max]

func _process(_delta: float) -> void:
	if not is_instance_valid(target):
		return
	if target.global_position.distance_to(last_refresh_position) >= refresh_distance_m:
		refresh_now()

func refresh_now() -> void:
	if not is_instance_valid(target):
		return
	var position := target.global_position
	var center := Vector2i(floori(position.x / chunk_size_m), floori(-position.z / chunk_size_m))
	if center == last_center and position.distance_to(last_refresh_position) < refresh_distance_m:
		return
	last_center = center
	last_refresh_position = position
	var wanted: Dictionary = {}
	for north_offset in range(-chunk_radius, chunk_radius + 1):
		for east_offset in range(-chunk_radius, chunk_radius + 1):
			var cell := center + Vector2i(east_offset, north_offset)
			var key := _cell_key(cell)
			if chunk_features.has(key):
				wanted[key] = true
	for key in active_chunks.keys():
		if not wanted.has(key):
			var old_importer: Node = active_chunks[key]
			if is_instance_valid(old_importer):
				old_importer.queue_free()
			active_chunks.erase(key)
	for key in wanted.keys():
		if active_chunks.has(key):
			continue
		var importer := Node3D.new()
		importer.set_script(IMPORTER_SCRIPT)
		add_child(importer)
		var loaded: bool = importer.call("load_features", chunk_features[key])
		if loaded:
			active_chunks[key] = importer
		else:
			importer.queue_free()

func clear_streamed_chunks() -> void:
	for key in active_chunks.keys():
		var importer: Node = active_chunks[key]
		if is_instance_valid(importer):
			importer.queue_free()
	active_chunks.clear()
	last_center = Vector2i(-999999, -999999)

func get_stream_status() -> Dictionary:
	return {
		"active_chunks": active_chunks.size(),
		"available_chunks": chunk_features.size(),
		"loaded_features": _active_feature_count(),
		"total_features": total_feature_count,
		"attribution": "© OpenStreetMap contributors — ODbL 1.0"
	}

func _active_feature_count() -> int:
	var count := 0
	for key in active_chunks.keys():
		count += (chunk_features.get(key, []) as Array).size()
	return count

func _cell_key(cell: Vector2i) -> String:
	return "%d:%d" % [cell.x, cell.y]
