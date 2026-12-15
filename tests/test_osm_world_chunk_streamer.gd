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
	print("OSM_WORLD_CHUNK_STREAMER_TESTS_PASSED")
	streamer.queue_free()
	target.queue_free()
	await process_frame
	quit(0)
