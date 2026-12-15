#!/usr/bin/env python3
"""Fetch and normalize OpenStreetMap ways around Mahdia for the game world.

Output coordinates are local metres: +X east, +north in the second component.
Godot's world convention is +X east and -Z north, so map [east, north] to
Vector3(east, elevation, -north). OSM data is ODbL and requires attribution.
"""
from __future__ import annotations
import argparse, json, math, time, urllib.parse, urllib.request
from pathlib import Path
from typing import Any

ORIGIN_LAT = 35.5047
ORIGIN_LON = 11.0622
DEFAULT_BBOX = (35.4900, 11.0200, 35.5300, 11.1000)
OVERPASS_ENDPOINTS = (
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
    "https://overpass.nchc.org.tw/api/interpreter",
)
USER_AGENT = "REAL-LIFE-MAHDIA-world-data-importer/1.0 (game prototype; OSM attribution in output)"
ALLOWED_TAGS = {
    "building", "building:levels", "building:colour", "building:color", "building:material",
    "height", "min_height", "roof:shape", "roof:height", "roof:colour", "roof:color", "roof:material",
    "addr:housenumber", "addr:street", "addr:city", "addr:postcode",
    "highway", "surface", "lanes", "maxspeed", "name", "name:ar",
    "amenity", "shop", "leisure", "landuse", "natural", "water",
    "waterway", "barrier", "bridge", "tunnel", "lit",
}

def local_metres(lat: float, lon: float, origin_lat: float, origin_lon: float) -> list[float]:
    mean_lat = math.radians((lat + origin_lat) * 0.5)
    east = math.radians(lon - origin_lon) * 6378137.0 * math.cos(mean_lat)
    north = math.radians(lat - origin_lat) * 6378137.0
    return [round(east, 3), round(north, 3)]

def classify(tags: dict[str, str], closed: bool) -> tuple[str, str] | None:
    building = tags.get("building", "")
    if building and building != "no" and closed:
        return "building", "Polygon"
    if tags.get("highway"):
        return "road", "LineString"
    if closed and (tags.get("natural") == "water" or tags.get("water")):
        return "water", "Polygon"
    if closed and (tags.get("leisure") in {"park", "garden", "playground"} or tags.get("landuse") in {"grass", "recreation_ground", "forest"}):
        return "green_space", "Polygon"
    if tags.get("waterway"):
        return "waterway", "LineString"
    return None

def convert_overpass(payload: dict[str, Any], origin_lat: float = ORIGIN_LAT, origin_lon: float = ORIGIN_LON) -> dict[str, Any]:
    elements = payload.get("elements")
    if not isinstance(elements, list):
        raise ValueError("Overpass response must contain an elements array")
    features: list[dict[str, Any]] = []
    seen: set[str] = set()
    for element in elements:
        if not isinstance(element, dict) or element.get("type") != "way":
            continue
        tags, geometry = element.get("tags", {}), element.get("geometry", [])
        if not isinstance(tags, dict) or not isinstance(geometry, list) or len(geometry) < 2:
            continue
        clean_tags = {key: str(value) for key, value in tags.items() if key in ALLOWED_TAGS}
        try:
            closed = len(geometry) >= 4 and float(geometry[0]["lat"]) == float(geometry[-1]["lat"]) and float(geometry[0]["lon"]) == float(geometry[-1]["lon"])
        except (KeyError, TypeError, ValueError):
            continue
        classified = classify(clean_tags, closed)
        if classified is None:
            continue
        kind, geometry_type = classified
        feature_id = f"way/{element.get('id', '')}"
        if feature_id in seen:
            continue
        coordinates = []
        valid = True
        for point in geometry:
            try:
                lat, lon = float(point["lat"]), float(point["lon"])
                if not (-90 <= lat <= 90 and -180 <= lon <= 180):
                    valid = False
                    break
                coordinates.append(local_metres(lat, lon, origin_lat, origin_lon))
            except (KeyError, TypeError, ValueError):
                valid = False
                break
        if not valid or len(coordinates) < 2:
            continue
        seen.add(feature_id)
        feature: dict[str, Any] = {"id": feature_id, "kind": kind, "geometry_type": geometry_type, "coordinates_m": coordinates, "tags": clean_tags}
        if kind == "building":
            try: levels = float(clean_tags.get("building:levels", "2"))
            except ValueError: levels = 2.0
            try: height = float(clean_tags.get("height", str(levels * 3.0)))
            except ValueError: height = levels * 3.0
            feature["height_m"] = round(min(120.0, max(2.5, height)), 2)
        elif kind == "road":
            try: lanes = int(clean_tags.get("lanes", "2"))
            except ValueError: lanes = 2
            feature["width_m"] = round(min(24.0, max(1.5, lanes * 3.0)), 2)
        features.append(feature)
    features.sort(key=lambda item: (item["kind"], item["id"]))
    return {
        "schema": "mahdia-osm-world", "schema_version": 1,
        "origin": {"latitude": origin_lat, "longitude": origin_lon},
        "coordinate_system": "local metres; coordinates_m=[east,north]; Godot Z=-north",
        "source": {"name": "OpenStreetMap", "license": "Open Database License (ODbL) 1.0", "attribution": "© OpenStreetMap contributors", "retrieval": "Overpass API"},
        "feature_count": len(features), "features": features,
    }

def build_query(bbox: tuple[float, float, float, float]) -> str:
    south, west, north, east = bbox
    box = f"{south},{west},{north},{east}"
    return ("[out:json][timeout:90];("
        f'way["building"]({box});way["highway"]({box});'
        f'way["natural"="water"]({box});way["water"]({box});way["waterway"]({box});'
        f'way["leisure"~"park|garden|playground"]({box});'
        f'way["landuse"~"grass|recreation_ground|forest"]({box});'
        ");out geom;")

def _request_overpass(endpoint: str, method: str, body: bytes) -> dict[str, Any]:
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    if method == "POST":
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        request = urllib.request.Request(endpoint, data=body, headers=headers, method="POST")
    else:
        separator = "&" if "?" in endpoint else "?"
        request = urllib.request.Request(endpoint + separator + body.decode("ascii"), headers=headers, method="GET")
    with urllib.request.urlopen(request, timeout=150) as response:
        raw = response.read()
        content_type = response.headers.get("Content-Type", "unknown")
    try:
        payload = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        preview = raw[:120].decode("utf-8", errors="replace").replace("\\n", " ")
        raise ValueError(f"{method} {endpoint} returned non-JSON ({content_type}): {preview!r}") from exc
    if not isinstance(payload, dict) or not isinstance(payload.get("elements"), list):
        raise ValueError(f"{method} {endpoint} returned JSON without an elements array")
    return payload


def fetch_overpass(bbox: tuple[float, float, float, float]) -> dict[str, Any]:
    body = urllib.parse.urlencode({"data": build_query(bbox)}).encode("ascii")
    last_errors: list[str] = []
    for endpoint in OVERPASS_ENDPOINTS:
        # Try POST first, then GET for mirrors/proxies that reject form bodies.
        for method in ("POST", "GET"):
            for attempt in range(3):
                try:
                    return _request_overpass(endpoint, method, body)
                except Exception as exc:
                    last_errors.append(f"{method} {endpoint}: {type(exc).__name__}: {exc}")
                    if attempt < 2:
                        time.sleep(2 ** (attempt + 1))
    raise RuntimeError("Could not retrieve OSM data from public Overpass endpoints. " + " | ".join(last_errors[-8:]))

def parse_bbox(value: str) -> tuple[float, float, float, float]:
    try: parts = [float(part.strip()) for part in value.split(",")]
    except ValueError as exc: raise argparse.ArgumentTypeError("bbox values must be numeric") from exc
    if len(parts) != 4: raise argparse.ArgumentTypeError("bbox must be south,west,north,east")
    south, west, north, east = parts
    if not (-90 <= south < north <= 90 and -180 <= west < east <= 180):
        raise argparse.ArgumentTypeError("bbox coordinates are out of range or reversed")
    return south, west, north, east

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, help="Use saved Overpass JSON instead of network access")
    parser.add_argument("--output", type=Path, default=Path("world/mahdia_osm.json"))
    parser.add_argument("--bbox", type=parse_bbox, default=DEFAULT_BBOX, help="south,west,north,east; defaults to Mahdia prototype area")
    parser.add_argument("--origin-lat", type=float, default=ORIGIN_LAT)
    parser.add_argument("--origin-lon", type=float, default=ORIGIN_LON)
    args = parser.parse_args()
    payload = json.loads(args.input.read_text(encoding="utf-8")) if args.input else fetch_overpass(args.bbox)
    normalized = convert_overpass(payload, args.origin_lat, args.origin_lon)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(normalized, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {normalized['feature_count']} OSM features to {args.output}")
    print("Attribution required: © OpenStreetMap contributors; ODbL 1.0")

if __name__ == "__main__":
    main()
