"""Verify the bundled World 2 artwork and clearance of the authored room traces."""
import argparse
import hashlib
import json
from pathlib import Path
from statistics import median

from PIL import Image
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union


SURVIVAL = {5, 11, 17}
FIXED = {
    10: "world2_demolition_yard",
    20: "world2_mutated_nest",
    29: "world2_tyrant_approach",
    30: "world2_acid_throne_room",
}
PILOT_HASH = "263858d8b7b5634bde8a422b6d4e018753dddf1f4b2bbc2d4febf67455024c83"


def verify_image(source, size, digest, bundle):
    assert hashlib.sha256(source.read_bytes()).hexdigest() == digest, source
    with Image.open(source) as image:
        assert image.format == "PNG" and image.size == size, source
        image.load()
    if bundle:
        copies = list(bundle.rglob(source.name))
        assert len(copies) == 1, (source, copies)
        assert hashlib.sha256(copies[0].read_bytes()).hexdigest() == digest, source


def inspect_map(trace, *, survival_floors=SURVIVAL, standard_height=675, survival_height=675 * 2.42):
    floor = trace["floor"]
    survival = floor in survival_floors
    height = survival_height if survival else standard_height
    width = height * trace["width"] / trace["height"]

    def position(pair):
        return pair[0] * width / 100, pair[1] * height / 100

    def polygon(points):
        outline = Polygon([position(pair) for pair in points])
        assert outline.is_valid and outline.area > 0, (floor, points)
        return outline

    solid = unary_union([polygon(points) for points in trace["solid"]])
    acid = unary_union([polygon(points) for points in trace["acid"]])
    bounds = box(12, 12, width - 12, height - 12)
    entry, gate = (Point(position(trace[key])) for key in ("entry", "exit"))
    clear = bounds.difference(solid.buffer(20)).difference(acid.buffer(12))
    components = list(clear.geoms) if clear.geom_type == "MultiPolygon" else [clear]
    reachable = next((component for component in components if component.contains(entry)), None)
    assert reachable is not None and reachable.contains(gate), (floor, "entry/exit")
    assert reachable.area / clear.area > .96, (floor, "disconnected ground")

    columns = range(13, 94, 8) if survival else [16, 28, 40, 50, 60, 72, 84]
    rows = range(20, 93, 8) if survival else [29, 40, 50, 60, 71, 82]
    points = trace["navigation"] + [[x, y] for y in rows for x in columns]
    anchors = [position(pair) for pair in points]
    anchors = [point for point in anchors if solid.distance(Point(point)) > 22
               and (acid.is_empty or acid.distance(Point(point)) > 14)]

    def routed_points(radius):
        # Use the same authored anchors as runtime, with continuous segments.
        blocked = solid.buffer(radius)
        start = (entry.x, entry.y)
        remaining = set(anchors + [(gate.x, gate.y)]) - {start}
        visited, queue = {start}, [start]
        while queue:
            origin = queue.pop()
            visible = {point for point in remaining
                       if not blocked.intersects(LineString([origin, point]))}
            visited.update(visible)
            remaining.difference_update(visible)
            queue.extend(visible)
        return visited

    assert (gate.x, gate.y) in routed_points(12), (floor, "portal routing")
    for radius in (14, 17, 23, 26, 37):
        valid_origin = reachable.difference(solid.buffer(radius + 8)).difference(acid.buffer(radius))
        spawns = [Point(point) for point in routed_points(radius).intersection(anchors)]
        spawns = [point for point in spawns if valid_origin.contains(point)
                  and point.distance(entry) >= radius + 75]
        assert len(spawns) >= 3, (floor, radius, "too few accessible spawns")
    return reachable.area


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", nargs="?", type=Path)
    bundle = parser.parse_args().bundle
    root = Path(__file__).resolve().parents[1] / "OutpostZero"
    for container in (root, bundle):
        if container:
            retired = [path for pattern in ("world2_ground_*.png", "world2_prop_*.png")
                       for path in container.rglob(pattern)]
            assert not retired, retired
    directory = root / "ToxicLandscapes"
    map_path = directory / "toxic_room_maps.json"
    traces = json.loads(map_path.read_text())
    assert [trace["floor"] for trace in traces] == list(range(2, 31))
    assert len({trace["asset"] for trace in traces}) == 29
    assert len({trace["sha256"] for trace in traces} | {PILOT_HASH}) == 30
    assert {trace["floor"]: trace["asset"] for trace in traces
            if trace["floor"] in FIXED} == FIXED
    verify_image(root / "world2_room01_authored.png", (1448, 1086), PILOT_HASH, bundle)
    if bundle:
        copies = list(bundle.rglob(map_path.name))
        assert len(copies) == 1 and copies[0].read_bytes() == map_path.read_bytes()
    areas = {}
    for trace in traces:
        verify_image(directory / (trace["asset"] + ".png"),
                     (trace["width"], trace["height"]), trace["sha256"], bundle)
        areas[trace["floor"]] = inspect_map(trace)
        print(f'Floor {trace["floor"]:02}: {trace["concept"]}, asset and clearance passed')
    typical = median(area for floor, area in areas.items() if floor not in SURVIVAL)
    for floor in sorted(SURVIVAL):
        ratio = areas[floor] / typical
        assert 4.8 <= ratio <= 7.2, (floor, "survival area ratio", ratio)
        print(f"Floor {floor:02}: {ratio:.2f}× median standard playable area")


if __name__ == "__main__":
    main()
