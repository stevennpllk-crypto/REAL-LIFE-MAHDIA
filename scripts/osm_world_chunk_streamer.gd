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
		elif kind == "green_space" or kind == "water":
			_add_polygon_feature_to_chunks(value, points)
		else:
			# Buildings remain whole in one cell: clipping their shells would
			# create artificial walls along internal chunk boundaries.
			var polygon := _read_polygon_points(points)
			if polygon.size() < 3:
				continue
			var center := Vector2.ZERO
			for point in polygon:
				center += point
			center /= float(polygon.size())
			var cell := Vector2i(floori(center.x / chunk_size_m), floori(center.y / chunk_size_m))
			_append_feature_to_cell(value, cell)
		total_feature_count += 1
	return true


# Linear features are split at chunk boundaries so a long road or waterway
# remains visible as the player moves between cells. Building shells stay assigned by centroid; open-area polygons are clipped into each cell.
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


# Open areas (parks, grass and water) are clipped to each intersected chunk.
# Unlike buildings, these surfaces have no vertical shell, so clipping them
# does not introduce artificial walls and prevents large polygons disappearing
# when their centroid is outside the player's active chunk window.
func _add_polygon_feature_to_chunks(feature: Dictionary, raw_points: Array) -> void:
	var polygon := _read_polygon_points(raw_points)
	if polygon.size() < 3:
		return
	var min_x := polygon[0].x
	var max_x := polygon[0].x
	var min_y := polygon[0].y
	var max_y := polygon[0].y
	for point in polygon:
		min_x = minf(min_x, point.x)
		max_x = maxf(max_x, point.x)
		min_y = minf(min_y, point.y)
		max_y = maxf(max_y, point.y)
	var min_cell_x := floori(min_x / chunk_size_m)
	var max_cell_x := floori(max_x / chunk_size_m)
	var min_cell_y := floori(min_y / chunk_size_m)
	var max_cell_y := floori(max_y / chunk_size_m)
	for cell_y in range(min_cell_y, max_cell_y + 1):
		for cell_x in range(min_cell_x, max_cell_x + 1):
			var cell := Vector2i(cell_x, cell_y)
			var clipped := _clip_polygon_to_cell(polygon, cell)
			if clipped.size() < 3 or _polygon_area(clipped) < 0.01:
				continue
			var piece := feature.duplicate(true)
			var coordinates: Array = []
			for point in clipped:
				coordinates.append([point.x, point.y])
			piece["coordinates_m"] = coordinates
			_append_feature_to_cell(piece, cell)


func _read_polygon_points(raw_points: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in raw_points:
		if not point is Array or point.size() < 2:
			continue
		var east := float(point[0])
		var north := float(point[1])
		if not is_finite(east) or not is_finite(north):
			continue
		points.append(Vector2(east, north))
	if points.size() > 2 and points[0].distance_to(points[points.size() - 1]) < 0.001:
		points.remove_at(points.size() - 1)
	return points


func _clip_polygon_to_cell(polygon: PackedVector2Array, cell: Vector2i) -> PackedVector2Array:
	var min_x := float(cell.x) * chunk_size_m
	var max_x := min_x + chunk_size_m
	var min_y := float(cell.y) * chunk_size_m
	var max_y := min_y + chunk_size_m
	var clipped := _clip_polygon_boundary(polygon, 0, min_x, true)
	clipped = _clip_polygon_boundary(clipped, 0, max_x, false)
	clipped = _clip_polygon_boundary(clipped, 1, min_y, true)
	clipped = _clip_polygon_boundary(clipped, 1, max_y, false)
	return clipped


# Sutherland-Hodgman clipping against one axis-aligned rectangle edge.
func _clip_polygon_boundary(polygon: PackedVector2Array, axis: int, boundary: float, keep_greater: bool) -> PackedVector2Array:
	var result := PackedVector2Array()
	if polygon.size() < 3:
		return result
	var previous := polygon[polygon.size() - 1]
	var previous_coordinate := previous.x if axis == 0 else previous.y
	var previous_inside := previous_coordinate >= boundary - 0.0001 if keep_greater else previous_coordinate <= boundary + 0.0001
	for current in polygon:
		var current_coordinate := current.x if axis == 0 else current.y
		var current_inside := current_coordinate >= boundary - 0.0001 if keep_greater else current_coordinate <= boundary + 0.0001
		if current_inside != previous_inside:
			var denominator := current_coordinate - previous_coordinate
			if absf(denominator) > 0.000001:
				var weight := clampf((boundary - previous_coordinate) / denominator, 0.0, 1.0)
				var intersection := previous.lerp(current, weight)
				if axis == 0:
					intersection.x = boundary
				else:
					intersection.y = boundary
				result.append(intersection)
		if current_inside:
			result.append(current)
		previous = current
		previous_coordinate = current_coordinate
		previous_inside = current_inside
	return result


func _polygon_area(polygon: PackedVector2Array) -> float:
	var twice_area := 0.0
	for index in range(polygon.size()):
		var next_index := (index + 1) % polygon.size()
		twice_area += polygon[index].x * polygon[next_index].y - polygon[next_index].x * polygon[index].y
	return absf(twice_area) * 0.5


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
