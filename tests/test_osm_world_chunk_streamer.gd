extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var target := Node3D.new()
	root.add_child(target)
	var streamer := Node3D.new()
	streamer.set_script(load("res://scripts/osm_world_chunk_streamer.gd"))
	streamer.set("chunk_size_m", 128.0)
	streamer.set("chunk_radius", 0)
	root.add_child(streamer)
	var configured: bool = streamer.call("configure", target, "res://tests/fixtures/mahdia_osm_sample.json")
	assert(configured, "OSM chunk streamer should load the fixture")
	await process_frame
	var status: Dictionary = streamer.call("get_stream_status")
	assert(int(status.get("active_chunks", 0)) == 1, "nearby features should form one active chunk")
	assert(int(status.get("loaded_features", 0)) == 3, "the active chunk should contain all three fixture features")
	target.position = Vector3(400.0, 0.0, 0.0)
	streamer.call("refresh_now")
	await process_frame
	status = streamer.call("get_stream_status")
	assert(int(status.get("active_chunks", 0)) == 0, "distant chunks should unload")
	assert(int(status.get("loaded_features", 0)) == 0, "unloaded feature meshes should no longer be active")
	# Long roads must be split into every crossed cell, not assigned only
	# to the cell containing their geometric centre.
	var line_target := Node3D.new()
	root.add_child(line_target)
	var line_streamer := Node3D.new()
	line_streamer.set_script(load("res://scripts/osm_world_chunk_streamer.gd"))
	line_streamer.set("chunk_size_m", 16.0)
	line_streamer.set("chunk_radius", 0)
	root.add_child(line_streamer)
	var line_loaded: bool = line_streamer.call("load_dataset", "res://tests/fixtures/mahdia_osm_sample.json")
	assert(line_loaded, "small-cell dataset should load")
	var indexed_chunks: Dictionary = line_streamer.get("chunk_features")
	assert(indexed_chunks.has("1:0"), "road segment must be indexed in the neighbouring eastern chunk")
	var eastern_features: Array = indexed_chunks["1:0"]
	var found_clipped_road := false
	for feature in eastern_features:
		if str(feature.get("kind", "")) == "road":
			var clipped_points: Array = feature.get("coordinates_m", [])
			assert(clipped_points.size() == 2, "road chunk piece should contain one clipped segment")
			assert(is_equal_approx(float(clipped_points[0][0]), 16.0), "road piece should begin at the eastern chunk boundary")
			assert(is_equal_approx(float(clipped_points[1][0]), 20.0), "road piece should end at the original segment endpoint")
			found_clipped_road = true
	assert(found_clipped_road, "neighbouring chunk should contain a clipped road piece")
	line_streamer.queue_free()
	line_target.queue_free()
	await process_frame
	print("OSM_WORLD_CHUNK_STREAMER_TESTS_PASSED")
	streamer.queue_free()
	target.queue_free()
	await process_frame
	quit(0)
