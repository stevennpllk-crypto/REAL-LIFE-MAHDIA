import importlib.util, json, math, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("fetch_mahdia_osm", ROOT / "tools" / "fetch_mahdia_osm.py")
MODULE = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MODULE)

class OSMImporterTests(unittest.TestCase):
    def setUp(self):
        self.payload = json.loads((ROOT / "tests" / "fixtures" / "overpass_sample.json").read_text(encoding="utf-8"))
    def test_converts_buildings_roads_and_green_spaces(self):
        result = MODULE.convert_overpass(self.payload)
        self.assertEqual(result["schema"], "mahdia-osm-world")
        self.assertEqual(result["schema_version"], 1)
        self.assertEqual(result["feature_count"], 3)
        self.assertEqual({f["kind"] for f in result["features"]}, {"building", "road", "green_space"})
    def test_local_origin_is_zero(self):
        result = MODULE.convert_overpass(self.payload)
        building = next(f for f in result["features"] if f["kind"] == "building")
        self.assertEqual(building["coordinates_m"][0], [0.0, 0.0])
    def test_building_height_and_road_width_are_bounded(self):
        result = MODULE.convert_overpass(self.payload)
        building = next(f for f in result["features"] if f["kind"] == "building")
        road = next(f for f in result["features"] if f["kind"] == "road")
        self.assertEqual(building["height_m"], 9.0)
        self.assertEqual(building["tags"]["building:colour"], "#d8c4a2")
        self.assertEqual(building["tags"]["building:material"], "plaster")
        self.assertEqual(building["tags"]["roof:colour"], "#9b6248")
        self.assertEqual(building["tags"]["addr:street"], "Sample Street")
        self.assertEqual(road["width_m"], 6.0)
    def test_unknown_tags_are_not_copied(self):
        result = MODULE.convert_overpass(self.payload)
        building = next(f for f in result["features"] if f["kind"] == "building")
        self.assertNotIn("secret", building["tags"])
        self.assertIn("building:colour", MODULE.ALLOWED_TAGS)
        self.assertIn("roof:material", MODULE.ALLOWED_TAGS)
        self.assertIn("addr:housenumber", MODULE.ALLOWED_TAGS)
    def test_duplicate_ways_are_ignored(self):
        duplicate = dict(self.payload)
        duplicate["elements"] = self.payload["elements"] + [self.payload["elements"][0]]
        self.assertEqual(MODULE.convert_overpass(duplicate)["feature_count"], 3)
    def test_invalid_overpass_shape_is_rejected(self):
        with self.assertRaises(ValueError): MODULE.convert_overpass({"elements": None})
    def test_bbox_parser_rejects_reversed_bounds(self):
        with self.assertRaises(Exception): MODULE.parse_bbox("35.6,11.1,35.4,11.0")
    def test_projection_is_local_and_finite(self):
        east, north = MODULE.local_metres(35.5057, 11.0632, 35.5047, 11.0622)
        self.assertTrue(math.isfinite(east) and math.isfinite(north))
        self.assertGreater(east, 0)
        self.assertGreater(north, 0)
    def test_attribution_is_preserved(self):
        result = MODULE.convert_overpass(self.payload)
        self.assertIn("OpenStreetMap contributors", result["source"]["attribution"])
        self.assertEqual(result["source"]["license"], "Open Database License (ODbL) 1.0")


    def test_committed_mahdia_dataset_metadata_and_license(self):
        dataset = json.loads((ROOT / "world" / "mahdia_osm.json").read_text(encoding="utf-8"))
        self.assertEqual(dataset["schema"], "mahdia-osm-world")
        self.assertEqual(dataset["schema_version"], 1)
        self.assertEqual(dataset["feature_count"], len(dataset["features"]))
        self.assertEqual(dataset["source"]["name"], "OpenStreetMap")
        self.assertEqual(dataset["source"]["license"], "Open Database License (ODbL) 1.0")
        self.assertIn("OpenStreetMap contributors", dataset["source"]["attribution"])
        self.assertAlmostEqual(dataset["origin"]["latitude"], 35.5047, places=4)
        self.assertAlmostEqual(dataset["origin"]["longitude"], 11.0622, places=4)

    def test_committed_mahdia_dataset_has_valid_local_geometry(self):
        dataset = json.loads((ROOT / "world" / "mahdia_osm.json").read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(dataset["features"]), 1000)
        valid_kinds = {"building", "road", "green_space", "water", "waterway"}
        nearby_features = 0
        nearby_buildings = 0
        for feature in dataset["features"]:
            self.assertIn(feature["kind"], valid_kinds)
            points = feature.get("coordinates_m", [])
            self.assertGreaterEqual(len(points), 2)
            east_values, north_values = [], []
            for point in points:
                self.assertIsInstance(point, list)
                self.assertGreaterEqual(len(point), 2)
                east, north = float(point[0]), float(point[1])
                self.assertTrue(math.isfinite(east) and math.isfinite(north))
                self.assertLess(abs(east), 20000)
                self.assertLess(abs(north), 20000)
                east_values.append(east)
                north_values.append(north)
            center_east = sum(east_values) / len(east_values)
            center_north = sum(north_values) / len(north_values)
            # The playable spawn is approximately (east=68m, north=46m).
            if math.hypot(center_east - 68.0, center_north - 46.0) <= 512.0:
                nearby_features += 1
                if feature["kind"] == "building":
                    nearby_buildings += 1
        self.assertGreaterEqual(nearby_features, 100)
        self.assertGreaterEqual(nearby_buildings, 50)


    def test_game_hud_displays_osm_attribution_only_when_layer_is_active(self):
        main_script = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
        self.assertIn('var osm_streaming_active := false', main_script)
        self.assertIn('osm_streaming_active = true', main_script)
        self.assertIn('if osm_streaming_active:', main_script)
        self.assertIn('© OpenStreetMap contributors · ODbL 1.0', main_script)

if __name__ == "__main__": unittest.main()
