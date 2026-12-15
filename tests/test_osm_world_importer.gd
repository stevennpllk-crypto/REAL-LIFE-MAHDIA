extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var importer := Node3D.new()
	importer.set_script(load("res://scripts/osm_world_importer.gd"))
	root.add_child(importer)
	await process_frame
	var loaded: bool = importer.call("load_world", "res://tests/fixtures/mahdia_osm_sample.json")
	assert(loaded, "OSM fixture should load")
	var stats: Dictionary = importer.call("get_stats")
	assert(int(stats.get("buildings", 0)) == 1, "one building should be imported")
	assert(int(stats.get("roads", 0)) == 1, "one road should be imported")
	assert(int(stats.get("green_spaces", 0)) == 1, "one green space should be imported")
	assert(importer.get_child_count() == 3, "three batched render meshes should be created")
	assert(importer.call("get_attribution").contains("OpenStreetMap contributors"), "OSM attribution should be available")
	var failed: bool = importer.call("load_world", "res://tests/fixtures/missing.json")
	assert(not failed, "missing data should fail safely")
	assert(importer.get_child_count() == 0, "failed load should leave no stale meshes")
	print("OSM_WORLD_IMPORTER_TESTS_PASSED")
	importer.queue_free()
	await process_frame
	quit(0)
