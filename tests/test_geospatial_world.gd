extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var navigation := Node.new()
	navigation.set_script(load("res://scripts/planet_navigation.gd"))
	root.add_child(navigation)

	var player := Node3D.new()
	root.add_child(player)
	player.global_position = Vector3(68.0, 0.03, -46.0)
	navigation.call("attach_player", player)

	var origin: Vector3 = navigation.get("origin_world_position")
	assert(origin.distance_to(Vector3.ZERO) < 0.001, "geospatial origin must match the OSM world origin")
	navigation.call("update_from_player", player.global_position)

	var earth_radius := 6378137.0
	var start_latitude := 35.5047
	var start_longitude := 11.0622
	var expected_latitude := start_latitude + rad_to_deg(46.0 / earth_radius)
	var expected_longitude := start_longitude + rad_to_deg(68.0 / (earth_radius * cos(deg_to_rad(start_latitude))))
	assert(absf(float(navigation.get("latitude")) - expected_latitude) < 0.000001, "player latitude must include the northing from the map origin")
	assert(absf(float(navigation.get("longitude")) - expected_longitude) < 0.000001, "player longitude must include the easting from the map origin")

	var target_latitude := start_latitude + rad_to_deg(120.0 / earth_radius)
	var target_longitude := start_longitude + rad_to_deg(100.0 / (earth_radius * cos(deg_to_rad(start_latitude))))
	var moved: bool = navigation.call("set_coordinates", target_latitude, target_longitude, player)
	assert(moved, "valid map coordinates should move the player")
	assert(player.global_position.distance_to(Vector3(100.0, 0.0, -120.0)) < 0.1, "coordinate navigation must use the same world origin as OSM")

	var streamer := Node3D.new()
	streamer.set_script(load("res://scripts/osm_world_chunk_streamer.gd"))
	root.add_child(streamer)
	var loaded: bool = streamer.call("load_dataset", "res://world/mahdia_osm.json")
	assert(loaded, "committed Mahdia OSM dataset should load")
	var status: Dictionary = streamer.call("get_stream_status")
	assert(int(status.get("total_features", 0)) >= 7000, "committed Mahdia dataset should contain thousands of real-world features")

	var chunk_features: Dictionary = streamer.get("chunk_features")
	var nearby_features := 0
	for north_cell in range(-1, 2):
		for east_cell in range(-1, 2):
			var key := "%d:%d" % [east_cell, north_cell]
			var cell_values: Array = chunk_features.get(key, [])
			nearby_features += cell_values.size()
	assert(nearby_features >= 500, "the playable spawn area should have substantial OSM coverage")

	print("GEOSPATIAL_WORLD_TESTS_PASSED")
	streamer.queue_free()
	navigation.queue_free()
	player.queue_free()
	await process_frame
	quit(0)
