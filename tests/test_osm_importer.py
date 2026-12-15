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
        self.assertEqual(road["width_m"], 6.0)
    def test_unknown_tags_are_not_copied(self):
        result = MODULE.convert_overpass(self.payload)
        building = next(f for f in result["features"] if f["kind"] == "building")
        self.assertNotIn("secret", building["tags"])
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

if __name__ == "__main__": unittest.main()
